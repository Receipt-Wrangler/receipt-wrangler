package services

import (
	"net/http"
	"net/http/httptest"
	"reflect"
	"strings"
	"testing"
	"time"

	"github.com/shopspring/decimal"

	"receipt-wrangler/api/internal/commands"
	"receipt-wrangler/api/internal/models"
	"receipt-wrangler/api/internal/permissions"
	"receipt-wrangler/api/internal/repositories"
	"receipt-wrangler/api/internal/utils"
)

// Every surface that takes the shared receipt filter must apply its custom
// field conditions: the summary, the pie chart and the reports read through the
// same query builder as the receipts table, and these pin that they still do.

func seedConsumerField(t *testing.T, field models.CustomField) models.CustomField {
	t.Helper()
	if err := repositories.GetDB().Create(&field).Error; err != nil {
		t.Fatalf("seed custom field: %v", err)
	}
	return field
}

func seedConsumerValue(t *testing.T, receiptId uint, fieldId uint, value models.CustomFieldValue) {
	t.Helper()
	value.ReceiptId = receiptId
	value.CustomFieldId = fieldId
	if err := repositories.GetDB().Create(&value).Error; err != nil {
		t.Fatalf("seed custom field value: %v", err)
	}
}

func consumerText(text string) models.CustomFieldValue {
	return models.CustomFieldValue{StringValue: &text}
}

func TestReceiptSummary_RespectsCustomFieldCondition(t *testing.T) {
	defer tearDownReceiptSummaryTest()
	setupReceiptSummaryTest()

	configureSummary(t, 1, true, []models.ReceiptStatus{models.OPEN}, nil)
	note := seedConsumerField(t, models.CustomField{Name: "Note", Type: models.TEXT})
	kept := seedSummaryReceipt(t, 1, models.OPEN, "10.00", nil)
	dropped := seedSummaryReceipt(t, 1, models.OPEN, "100.00", nil)
	seedConsumerValue(t, kept.ID, note.ID, consumerText("trip"))
	seedConsumerValue(t, dropped.ID, note.ID, consumerText("home"))

	command := summaryCommand(t, `{"filter":{"customFields":[{"customFieldId":`+utils.UintToString(note.ID)+
		`,"operation":"EQUALS","value":"trip"}]}}`)

	summary, err := NewReceiptSummaryService(nil).GetReceiptSummary(1, "1", command)
	if err != nil {
		t.Fatal(err)
	}
	if summary.Overall.ReceiptCount != 1 || !summary.Overall.Total.Equal(decimal.RequireFromString("10.00")) {
		t.Errorf("overall = %+v, want 1 receipt totalling 10.00", summary.Overall)
	}
}

func TestPieChart_RespectsCustomFieldCondition(t *testing.T) {
	defer tearDownPieChartTest()
	setupPieChartTest()

	var category models.Category
	repositories.GetDB().First(&category, 1)
	note := seedConsumerField(t, models.CustomField{Name: "Note", Type: models.TEXT})
	kept := createTestReceipt("kept", 30, 1, 1, []models.Category{category}, nil)
	dropped := createTestReceipt("dropped", 70, 1, 1, []models.Category{category}, nil)
	seedConsumerValue(t, kept.ID, note.ID, consumerText("trip"))
	seedConsumerValue(t, dropped.ID, note.ID, consumerText("home"))

	command := commands.PieChartDataCommand{}
	body := `{"chartGrouping":"CATEGORIES","filter":{"customFields":[{"customFieldId":` +
		utils.UintToString(note.ID) + `,"operation":"EQUALS","value":"trip"}]}}`
	request := httptest.NewRequest(http.MethodPost, "/api/widget/pieChart/1", strings.NewReader(body))
	if err := command.LoadDataFromRequest(httptest.NewRecorder(), request); err != nil {
		t.Fatal(err)
	}

	result, err := NewPieChartService(nil).GetPieChartData(1, "1", command)
	if err != nil {
		t.Fatal(err)
	}
	total := 0.0
	for _, point := range result.Data {
		total += point.Value
	}
	if total != 30 {
		t.Errorf("pie total = %v, want 30 (only the kept receipt)", total)
	}
}

// receiptIdByName looks a seeded receipt up, for helpers that do not return it.
func receiptIdByName(t *testing.T, name string) uint {
	t.Helper()
	var receipt models.Receipt
	if err := repositories.GetDB().Where("name = ?", name).First(&receipt).Error; err != nil {
		t.Fatalf("find receipt %q: %v", name, err)
	}
	return receipt.ID
}

func TestReport_PreviewAndReceiptsRespectCustomFieldCondition(t *testing.T) {
	defer repositories.TruncateTestDb()
	resetAuthzCaches()

	userId, groupIds := seedReportUserInGroups(t, "rpt-cf", "Household")
	note := seedConsumerField(t, models.CustomField{Name: "Note", Type: models.TEXT})
	kept := createReportReceipt(t, "kept", userId, groupIds[0], nil)
	dropped := createReportReceipt(t, "dropped", userId, groupIds[0], nil)
	createReportReceipt(t, "no value", userId, groupIds[0], nil)
	seedConsumerValue(t, kept.ID, note.ID, consumerText("trip"))
	seedConsumerValue(t, dropped.ID, note.ID, consumerText("home"))

	command := periodRecordsCommand(groupIds, commands.ReportPeriod{
		Preset: commands.ReportPeriodCustom, StartDate: "2026-05-01", EndDate: "2026-05-31",
	})
	command.Filter.CustomFields = []commands.ReceiptCustomFieldFilter{
		{CustomFieldId: note.ID, Operation: commands.EQUALS, Value: "trip"},
	}

	preview, err := NewReportService(nil).Preview(userId, command)
	if err != nil {
		t.Fatal(err)
	}
	if preview.ReceiptCount != 1 || !strings.Contains(preview.Html, "kept") || strings.Contains(preview.Html, "dropped") {
		t.Errorf("preview count %d, html:\n%s", preview.ReceiptCount, preview.Html)
	}

	names, total := listPeriodReceipts(t, userId, command, time.Now().UTC())
	if !reflect.DeepEqual(names, []string{"kept"}) || total != 1 {
		t.Errorf("drill-in = %v (total %d), want [kept]", names, total)
	}

	build, err := NewReportService(nil).buildModel(userId, command, time.Now().UTC(), 0)
	if err != nil {
		t.Fatal(err)
	}
	if got := reportRecordNames(build.model); !reflect.DeepEqual(got, []string{"kept"}) {
		t.Errorf("report rows = %v, want [kept]", got)
	}
}

// The report period and a DATE condition are two predicates on different
// columns, and both apply.
func TestReport_PeriodAndDateConditionBothApply(t *testing.T) {
	defer repositories.TruncateTestDb()
	resetAuthzCaches()

	userId, groupIds := seedReportUserInGroups(t, "rpt-cf-date", "Household")
	due := seedConsumerField(t, models.CustomField{Name: "Due", Type: models.DATE})

	june := time.Date(2026, 6, 15, 12, 0, 0, 0, time.UTC)
	july := time.Date(2026, 7, 15, 12, 0, 0, 0, time.UTC)
	seedReceiptOnDateField(t, "june, due early", userId, groupIds[0], commands.ReceiptFilterKeyDate, june)
	seedReceiptOnDateField(t, "june, due late", userId, groupIds[0], commands.ReceiptFilterKeyDate, june)
	seedReceiptOnDateField(t, "july, due early", userId, groupIds[0], commands.ReceiptFilterKeyDate, july)

	dueOn := func(name string, day time.Time) {
		seedConsumerValue(t, receiptIdByName(t, name), due.ID, models.CustomFieldValue{DateValue: &day})
	}
	early := time.Date(2026, 8, 1, 0, 0, 0, 0, time.UTC)
	late := time.Date(2026, 12, 1, 0, 0, 0, 0, time.UTC)
	dueOn("june, due early", early)
	dueOn("june, due late", late)
	dueOn("july, due early", early)

	command := periodRecordsCommand(groupIds, commands.ReportPeriod{
		Preset: commands.ReportPeriodCustom, StartDate: "2026-06-01", EndDate: "2026-06-30",
	})
	command.Filter.CustomFields = []commands.ReceiptCustomFieldFilter{
		{CustomFieldId: due.ID, Operation: commands.LESS_THAN, Value: "2026-09-01"},
	}

	names, count := buildPeriodReport(t, userId, command, time.Now().UTC())
	if !reflect.DeepEqual(names, []string{"june, due early"}) || count != 1 {
		t.Errorf("covered = %v (%d), want only the June receipt due early", names, count)
	}
}

// A stored template whose condition names a deleted field still renders - with
// no receipts - rather than failing the dashboard widget.
func TestReportService_RenderTemplateForUser_DeletedCustomFieldMatchesNothing(t *testing.T) {
	defer repositories.TruncateTestDb()
	resetAuthzCaches()

	userId := seedAppUser(t, "widget-cf", []string{permissions.AppReportsRead})
	groupId, _ := joinGroup(t, userId, "Household", []string{permissions.GroupReportsRead, permissions.GroupReceiptsRead})
	createReportReceipt(t, "h1", userId, groupId, nil)

	command := aggregateReportCommand("Widget", []uint{groupId}, nil)
	command.Filter.CustomFields = []commands.ReceiptCustomFieldFilter{
		{CustomFieldId: 999999, Operation: commands.EQUALS, Value: "gone"},
	}
	templateId := seedRenderableTemplate(t, "Widget", []uint{groupId}, command)

	preview, err := NewReportService(nil).RenderTemplateForUser(userId, utils.UintToString(templateId))
	if err != nil {
		t.Fatalf("RenderTemplateForUser: %v", err)
	}
	if preview.ReceiptCount != 0 || !strings.Contains(preview.Html, "<h1>Widget</h1>") {
		t.Errorf("count %d, html:\n%s", preview.ReceiptCount, preview.Html)
	}
}

// A stored condition that no longer parses (its field's options changed, say)
// fails the render rather than being dropped, which would silently widen the
// report to every receipt.
func TestReportService_RenderTemplateForUser_InvalidStoredConditionFailsClosed(t *testing.T) {
	defer repositories.TruncateTestDb()
	resetAuthzCaches()

	userId := seedAppUser(t, "widget-cf-bad", []string{permissions.AppReportsRead})
	groupId, _ := joinGroup(t, userId, "Household", []string{permissions.GroupReportsRead, permissions.GroupReceiptsRead})
	createReportReceipt(t, "h1", userId, groupId, nil)
	note := seedConsumerField(t, models.CustomField{Name: "Note", Type: models.TEXT})

	command := aggregateReportCommand("Widget", []uint{groupId}, nil)
	command.Filter.CustomFields = []commands.ReceiptCustomFieldFilter{
		{CustomFieldId: note.ID, Operation: commands.GREATER_THAN, Value: "a"},
	}
	templateId := seedRenderableTemplate(t, "Widget", []uint{groupId}, command)

	preview, err := NewReportService(nil).RenderTemplateForUser(userId, utils.UintToString(templateId))
	if err == nil {
		t.Fatalf("rendered an unparseable condition: count %d", preview.ReceiptCount)
	}
}
