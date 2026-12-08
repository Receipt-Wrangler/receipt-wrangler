package handlers

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/go-chi/chi/v5"

	"receipt-wrangler/api/internal/models"
	"receipt-wrangler/api/internal/permissions"
	"receipt-wrangler/api/internal/repositories"
	"receipt-wrangler/api/internal/structs"

	jwtmiddleware "github.com/auth0/go-jwt-middleware/v2"
	"github.com/auth0/go-jwt-middleware/v2/validator"
)

// Every route that takes the shared receipt filter answers a custom field
// condition the same way: 403 without app.custom-fields.read, 400 for an
// invalid condition, 200 for a valid one, and no change at all for a request
// without conditions.

// customFieldFilterRoute is one route under test. grant gives user 1 everything
// the route needs except app.custom-fields.read, plus extraApp; call sends body
// (with the filter spliced in) and returns the response.
type customFieldFilterRoute struct {
	name  string
	grant func(t *testing.T, extraApp ...string)
	body  func(filter string) string
	call  func(t *testing.T, body string) *httptest.ResponseRecorder
}

func filterRouteRequest(method string, path string, body string, urlParams map[string]string) (*httptest.ResponseRecorder, *http.Request) {
	w := httptest.NewRecorder()
	r := httptest.NewRequest(method, path, strings.NewReader(body))
	routeContext := chi.NewRouteContext()
	for key, value := range urlParams {
		routeContext.URLParams.Add(key, value)
	}
	r = r.WithContext(context.WithValue(r.Context(), chi.RouteCtxKey, routeContext))
	r = r.WithContext(context.WithValue(r.Context(), jwtmiddleware.ContextKey{},
		&validator.ValidatedClaims{CustomClaims: &structs.Claims{UserId: 1}}))
	return w, r
}

func pagedFilterBody(filter string) string {
	return `{"page":1,"pageSize":50,"orderBy":"created_at","sortDirection":"desc","filter":` + filter + `}`
}

func reportFilterBody(filter string) string {
	return strings.Replace(recordsReportBody, `"formats": ["csv"]`, `"formats": ["csv"], "filter": `+filter, 1)
}

func groupRouteGrant(groupPerms ...string) func(t *testing.T, extraApp ...string) {
	return func(t *testing.T, extraApp ...string) {
		t.Helper()
		grantAppPerms(t, 1, extraApp...)
		grantGroupPerms(t, 1, 1, groupPerms...)
	}
}

func reportRouteGrant(appPerms ...string) func(t *testing.T, extraApp ...string) {
	return func(t *testing.T, extraApp ...string) {
		t.Helper()
		grantAppPerms(t, 1, append(append([]string{}, appPerms...), extraApp...)...)
		grantGroupPerms(t, 1, 1, permissions.GroupReportsRead)
	}
}

func groupOneCall(handler http.HandlerFunc, path string) func(t *testing.T, body string) *httptest.ResponseRecorder {
	return func(t *testing.T, body string) *httptest.ResponseRecorder {
		w, r := filterRouteRequest(http.MethodPost, path, body, map[string]string{"groupId": "1"})
		handler(w, r)
		return w
	}
}

func bodyOnlyCall(handler http.HandlerFunc) func(t *testing.T, body string) *httptest.ResponseRecorder {
	return func(t *testing.T, body string) *httptest.ResponseRecorder {
		w, r := filterRouteRequest(http.MethodPost, "/api/report", body, nil)
		handler(w, r)
		return w
	}
}

func customFieldFilterRoutes() []customFieldFilterRoute {
	return []customFieldFilterRoute{
		{
			name:  "paged receipts",
			grant: groupRouteGrant(permissions.GroupReceiptsRead),
			body:  pagedFilterBody,
			call:  groupOneCall(GetPagedReceiptsForGroup, "/api/receipt/group/1"),
		},
		{
			name:  "export",
			grant: groupRouteGrant(permissions.GroupReceiptsRead),
			body:  pagedFilterBody,
			call:  groupOneCall(ExportAllReceiptsFromGroup, "/api/export/1?format=csv"),
		},
		{
			name:  "summary",
			grant: groupRouteGrant(permissions.GroupReceiptsRead),
			body:  func(filter string) string { return `{"filter":` + filter + `}` },
			call:  groupOneCall(GetReceiptSummaryForGroup, "/api/receipt/group/1/summary"),
		},
		{
			name:  "pie chart",
			grant: groupRouteGrant(permissions.GroupWidgetsRead),
			body:  func(filter string) string { return `{"chartGrouping":"CATEGORIES","filter":` + filter + `}` },
			call:  groupOneCall(GetPieChartData, "/api/widget/pieChart/1"),
		},
		{
			name:  "report generate",
			grant: reportRouteGrant(permissions.AppReportsGenerate),
			body:  reportFilterBody,
			call:  bodyOnlyCall(GenerateReport),
		},
		{
			name:  "report preview",
			grant: reportRouteGrant(permissions.AppReportsRead),
			body:  reportFilterBody,
			call:  bodyOnlyCall(PreviewReport),
		},
		{
			name:  "report receipts",
			grant: reportRouteGrant(permissions.AppReportsRead),
			body:  reportFilterBody,
			call:  bodyOnlyCall(GetReportReceipts),
		},
		{
			name:  "report template create",
			grant: reportRouteGrant(permissions.AppReportsCreate),
			body:  reportFilterBody,
			call:  bodyOnlyCall(CreateReportTemplate),
		},
		{
			name:  "report template update",
			grant: reportRouteGrant(permissions.AppReportsUpdate),
			body:  reportFilterBody,
			call: func(t *testing.T, body string) *httptest.ResponseRecorder {
				seeded := seedReportTemplate(t, 1, "Seeded")
				w, r := reportTemplateUpdateRequest(1, fmt.Sprint(seeded.ID), body)
				UpdateReportTemplate(w, r)
				return w
			},
		},
	}
}

func seedHandlerTextField(t *testing.T) uint {
	t.Helper()
	field := models.CustomField{Name: "Note", Type: models.TEXT}
	if err := repositories.GetDB().Create(&field).Error; err != nil {
		t.Fatal(err)
	}
	return field.ID
}

func textCondition(fieldId uint, value string) string {
	return fmt.Sprintf(`{"customFields":[{"customFieldId":%d,"operation":"EQUALS","value":%s}]}`, fieldId, value)
}

func TestCustomFieldFilterRoutes(t *testing.T) {
	type outcome struct {
		name       string
		withPerm   bool
		filter     func(fieldId uint) string
		wantStatus int
		check      func(t *testing.T, w *httptest.ResponseRecorder)
	}

	outcomes := []outcome{
		{
			name:       "no conditions need no permission",
			filter:     func(uint) string { return `{}` },
			wantStatus: http.StatusOK,
		},
		{
			name:       "an empty list needs no permission",
			filter:     func(uint) string { return `{"customFields":[]}` },
			wantStatus: http.StatusOK,
		},
		{
			name:       "a condition without the permission",
			filter:     func(fieldId uint) string { return textCondition(fieldId, `"trip"`) },
			wantStatus: http.StatusForbidden,
			check: func(t *testing.T, w *httptest.ResponseRecorder) {
				if !strings.Contains(w.Body.String(), "permission to filter by custom fields") {
					t.Errorf("body = %s", w.Body.String())
				}
			},
		},
		{
			name:       "an invalid condition without the permission is still 403",
			filter:     func(fieldId uint) string { return textCondition(fieldId, `5`) },
			wantStatus: http.StatusForbidden,
		},
		{
			name:       "a valid condition",
			withPerm:   true,
			filter:     func(fieldId uint) string { return textCondition(fieldId, `"trip"`) },
			wantStatus: http.StatusOK,
		},
		{
			name:       "an invalid condition",
			withPerm:   true,
			filter:     func(fieldId uint) string { return textCondition(fieldId, `5`) },
			wantStatus: http.StatusBadRequest,
			check: func(t *testing.T, w *httptest.ResponseRecorder) {
				var errs map[string]string
				if err := json.Unmarshal(w.Body.Bytes(), &errs); err != nil || errs["filter.customFields.0.value"] == "" {
					t.Errorf("body = %s, want an error under filter.customFields.0.value", w.Body.String())
				}
			},
		},
		{
			name:     "a string field id",
			withPerm: true,
			filter: func(uint) string {
				return `{"customFields":[{"customFieldId":"abc","operation":"EQUALS","value":"x"}]}`
			},
			wantStatus: http.StatusBadRequest,
		},
		{
			name:     "a negative field id",
			withPerm: true,
			filter: func(uint) string {
				return `{"customFields":[{"customFieldId":-1,"operation":"EQUALS","value":"x"}]}`
			},
			wantStatus: http.StatusBadRequest,
		},
	}

	for _, route := range customFieldFilterRoutes() {
		for _, testCase := range outcomes {
			t.Run(route.name+"/"+testCase.name, func(t *testing.T) {
				defer tearDownReportTest()
				repositories.CreateTestGroupWithUsers()
				seedReportReceipt(1, 1)
				fieldId := seedHandlerTextField(t)

				if testCase.withPerm {
					route.grant(t, permissions.AppCustomFieldsRead)
				} else {
					route.grant(t)
				}

				var templatesBefore int64
				repositories.GetDB().Model(&models.ReportTemplate{}).Count(&templatesBefore)

				w := route.call(t, route.body(testCase.filter(fieldId)))
				assertStatus(t, w, testCase.wantStatus)
				if testCase.check != nil {
					testCase.check(t, w)
				}

				// A refused template write stores nothing.
				if testCase.wantStatus != http.StatusOK && route.name == "report template create" {
					var templatesAfter int64
					repositories.GetDB().Model(&models.ReportTemplate{}).Count(&templatesAfter)
					if templatesAfter != templatesBefore {
						t.Errorf("templates %d -> %d on a refused create", templatesBefore, templatesAfter)
					}
				}
			})
		}
	}
}

// A refused update leaves the stored configuration alone.
func TestUpdateReportTemplate_RefusedConditionKeepsTheStoredConfiguration(t *testing.T) {
	defer tearDownReportTest()
	repositories.CreateTestGroupWithUsers()
	grantAppPerms(t, 1, permissions.AppReportsUpdate)
	grantGroupPerms(t, 1, 1, permissions.GroupReportsRead)
	fieldId := seedHandlerTextField(t)
	seeded := seedReportTemplate(t, 1, "Seeded")

	w, r := reportTemplateUpdateRequest(1, fmt.Sprint(seeded.ID), reportFilterBody(textCondition(fieldId, `"trip"`)))
	UpdateReportTemplate(w, r)
	assertStatus(t, w, http.StatusForbidden)

	stored, err := repositories.NewReportTemplateRepository(nil).GetReportTemplateById(fmt.Sprint(seeded.ID))
	if err != nil {
		t.Fatal(err)
	}
	if stored.Name != "Seeded" || strings.Contains(string(stored.Configuration), "customFields") {
		t.Errorf("stored template changed: %s %s", stored.Name, stored.Configuration)
	}
}

// Templates are served back verbatim inside ReportTemplate.configuration, which
// the mobile client deserializes with no null guard. Neither an absent list nor
// an absent value may be stored as null.
func TestCreateReportTemplate_StoresNoNullCustomFieldKeys(t *testing.T) {
	createTemplate := func(t *testing.T, filter string) map[string]interface{} {
		t.Helper()
		w, r := filterRouteRequest(http.MethodPost, "/api/report/template", reportFilterBody(filter), nil)
		CreateReportTemplate(w, r)
		assertStatus(t, w, http.StatusOK)

		var template models.ReportTemplate
		if err := json.Unmarshal(w.Body.Bytes(), &template); err != nil {
			t.Fatal(err)
		}
		stored, err := repositories.NewReportTemplateRepository(nil).GetReportTemplateById(fmt.Sprint(template.ID))
		if err != nil {
			t.Fatal(err)
		}
		if strings.Contains(string(stored.Configuration), `"customFields":null`) {
			t.Errorf("stored customFields as null: %s", stored.Configuration)
		}

		var configuration map[string]interface{}
		if err := json.Unmarshal(stored.Configuration, &configuration); err != nil {
			t.Fatal(err)
		}
		return configuration["filter"].(map[string]interface{})
	}

	t.Run("no conditions", func(t *testing.T) {
		defer tearDownReportTest()
		repositories.CreateTestGroupWithUsers()
		grantAppPerms(t, 1, permissions.AppReportsCreate)
		grantGroupPerms(t, 1, 1, permissions.GroupReportsRead)

		filter := createTemplate(t, `{}`)
		if _, present := filter["customFields"]; present {
			t.Errorf("customFields stored for a filter without conditions: %v", filter)
		}
	})

	t.Run("a condition without a value", func(t *testing.T) {
		defer tearDownReportTest()
		repositories.CreateTestGroupWithUsers()
		grantAppPerms(t, 1, permissions.AppReportsCreate, permissions.AppCustomFieldsRead)
		grantGroupPerms(t, 1, 1, permissions.GroupReportsRead)
		field := models.CustomField{Name: "Due", Type: models.DATE}
		repositories.GetDB().Create(&field)

		filter := createTemplate(t, fmt.Sprintf(
			`{"customFields":[{"customFieldId":%d,"operation":"WITHIN_CURRENT_MONTH"}]}`, field.ID))
		conditions, ok := filter["customFields"].([]interface{})
		if !ok || len(conditions) != 1 {
			t.Fatalf("customFields = %v", filter["customFields"])
		}
		condition := conditions[0].(map[string]interface{})
		if _, present := condition["value"]; present {
			t.Errorf("value stored for a condition that has none: %v", condition)
		}
	})
}
