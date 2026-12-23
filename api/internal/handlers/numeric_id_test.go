package handlers

import (
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"receipt-wrangler/api/internal/models"
	"receipt-wrangler/api/internal/repositories"
	"receipt-wrangler/api/internal/structs"
	"receipt-wrangler/api/internal/utils"
	"testing"

	jwtmiddleware "github.com/auth0/go-jwt-middleware/v2"
	"github.com/auth0/go-jwt-middleware/v2/validator"
	"github.com/go-chi/chi/v5"
)

// The endpoints below take a numeric id from the path. GORM reads a string that
// is not a number as a SQL condition, so the id must be converted or bound
// before it reaches a query.
var numericIdEndpoints = map[string]http.HandlerFunc{
	"delete prompt":                      DeletePromptById,
	"get receipt processing settings":    GetReceiptProcessingSettingsById,
	"delete receipt processing settings": DeleteReceiptProcessingSettingsById,
	"delete system email":                DeleteSystemEmail,
}

const numericIdDisplayName = "unchanged"

// setUpNumericIdTest creates two rows per table. Row 2 of each can be deleted:
// both settings use prompt 1.
func setUpNumericIdTest(t *testing.T) {
	t.Helper()
	db := repositories.GetDB()

	rows := []any{
		&models.Prompt{Name: "first"},
		&models.Prompt{Name: "second"},
		&models.ReceiptProcessingSettings{Name: "first", PromptId: 1},
		&models.ReceiptProcessingSettings{Name: "second", PromptId: 1},
		&models.SystemEmail{Host: "first"},
		&models.SystemEmail{Host: "second"},
	}
	for _, row := range rows {
		if err := db.Create(row).Error; err != nil {
			t.Fatal(err)
		}
	}

	grantAllAppPerms(t, 1)
	err := db.Model(&models.User{}).Where("id = ?", 1).Update("display_name", numericIdDisplayName).Error
	if err != nil {
		t.Fatal(err)
	}
}

func callWithId(handler http.HandlerFunc, id string) *httptest.ResponseRecorder {
	w := httptest.NewRecorder()
	r := httptest.NewRequest("POST", "/api", nil)

	chiContext := chi.NewRouteContext()
	chiContext.URLParams.Add("id", id)
	r = r.WithContext(context.WithValue(r.Context(), chi.RouteCtxKey, chiContext))
	r = r.WithContext(context.WithValue(r.Context(), jwtmiddleware.ContextKey{}, &validator.ValidatedClaims{CustomClaims: &structs.Claims{UserId: 1}}))

	handler(w, r)
	return w
}

// remainingIds returns the ids left in model's table.
func remainingIds(t *testing.T, model any) []uint {
	t.Helper()
	ids := []uint{}
	if err := repositories.GetDB().Model(model).Order("id").Pluck("id", &ids).Error; err != nil {
		t.Fatal(err)
	}
	return ids
}

func TestShouldNotRunNonNumericIdAsSql(t *testing.T) {
	ids := map[string]string{
		"condition": "id = 2 OR 1 = 2",
		"statement": "id = 0; UPDATE users SET display_name = 'changed' WHERE id = 1 --",
	}

	for endpoint, handler := range numericIdEndpoints {
		for name, id := range ids {
			t.Run(endpoint+" "+name, func(t *testing.T) {
				defer repositories.TruncateTestDb()
				setUpNumericIdTest(t)

				w := callWithId(handler, id)

				if w.Result().StatusCode != http.StatusInternalServerError {
					utils.PrintTestError(t, w.Result().StatusCode, http.StatusInternalServerError)
				}

				for _, model := range []any{&models.Prompt{}, &models.ReceiptProcessingSettings{}, &models.SystemEmail{}} {
					if remaining := remainingIds(t, model); len(remaining) != 2 {
						t.Errorf("%T: ids %v remain, expected both rows", model, remaining)
					}
				}

				var user models.User
				if err := repositories.GetDB().Where("id = ?", 1).First(&user).Error; err != nil {
					t.Fatal(err)
				}
				if user.DisplayName != numericIdDisplayName {
					utils.PrintTestError(t, user.DisplayName, numericIdDisplayName)
				}
			})
		}
	}
}

func TestShouldDeleteOnlyTheRowWithTheNumericId(t *testing.T) {
	tests := map[string]struct {
		handler http.HandlerFunc
		model   any
	}{
		"prompt":                      {DeletePromptById, &models.Prompt{}},
		"receipt processing settings": {DeleteReceiptProcessingSettingsById, &models.ReceiptProcessingSettings{}},
		"system email":                {DeleteSystemEmail, &models.SystemEmail{}},
	}

	for name, test := range tests {
		t.Run(name, func(t *testing.T) {
			defer repositories.TruncateTestDb()
			setUpNumericIdTest(t)

			w := callWithId(test.handler, "2")

			if w.Result().StatusCode != http.StatusOK {
				utils.PrintTestError(t, w.Result().StatusCode, http.StatusOK)
			}
			if remaining := remainingIds(t, test.model); len(remaining) != 1 || remaining[0] != 1 {
				t.Errorf("ids %v remain, expected only 1", remaining)
			}
		})
	}
}

func TestShouldGetTheReceiptProcessingSettingsWithTheNumericId(t *testing.T) {
	defer repositories.TruncateTestDb()
	setUpNumericIdTest(t)

	w := callWithId(GetReceiptProcessingSettingsById, "2")

	if w.Result().StatusCode != http.StatusOK {
		utils.PrintTestError(t, w.Result().StatusCode, http.StatusOK)
	}

	var settings models.ReceiptProcessingSettings
	if err := json.Unmarshal(w.Body.Bytes(), &settings); err != nil {
		t.Fatal(err)
	}
	if settings.ID != 2 || settings.Name != "second" {
		t.Errorf("got settings %d %q, expected 2 \"second\"", settings.ID, settings.Name)
	}
}
