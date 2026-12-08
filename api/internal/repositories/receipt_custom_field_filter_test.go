package repositories

import (
	"slices"
	"strings"
	"testing"
	"time"

	"receipt-wrangler/api/internal/commands"
	"receipt-wrangler/api/internal/models"
	"receipt-wrangler/api/internal/testdb"
	"receipt-wrangler/api/internal/utils"

	"github.com/shopspring/decimal"
	"gorm.io/gorm"
)

// Filtering receipts by custom field values, against real rows. Every test runs
// on each engine internal/testdb provides: the LIKE escape, the CAST and the
// correlated subquery are exactly what differs between them.

type customFieldFilterFixture struct {
	text, selectField, otherSelect, currency, date, boolean models.CustomField
	// optionAlpha and optionBravo belong to selectField; optionAardvark to
	// otherSelect. Aardvark sorts first, which is what makes a cross-field
	// option visible in the sort.
	optionAlpha, optionBravo, optionAardvark uint
}

func setupCustomFieldFilterTest(t *testing.T) customFieldFilterFixture {
	t.Helper()
	setupReceiptTest()
	db := GetDB()

	create := func(field *models.CustomField) {
		if err := db.Create(field).Error; err != nil {
			t.Fatal(err)
		}
	}

	fixture := customFieldFilterFixture{
		text:     models.CustomField{Name: "Note", Type: models.TEXT},
		currency: models.CustomField{Name: "Deposit", Type: models.CURRENCY},
		date:     models.CustomField{Name: "Due", Type: models.DATE},
		boolean:  models.CustomField{Name: "Reimbursed", Type: models.BOOLEAN},
		selectField: models.CustomField{Name: "Kind", Type: models.SELECT, Options: []models.CustomFieldOption{
			{Value: "Alpha"}, {Value: "Bravo"},
		}},
		otherSelect: models.CustomField{Name: "Other", Type: models.SELECT, Options: []models.CustomFieldOption{
			{Value: "Aardvark"},
		}},
	}
	create(&fixture.text)
	create(&fixture.currency)
	create(&fixture.date)
	create(&fixture.boolean)
	create(&fixture.selectField)
	create(&fixture.otherSelect)

	fixture.optionAlpha = fixture.selectField.Options[0].ID
	fixture.optionBravo = fixture.selectField.Options[1].ID
	fixture.optionAardvark = fixture.otherSelect.Options[0].ID

	return fixture
}

// addCustomFieldValue attaches a value row to a receipt; set exactly one typed
// pointer on value.
func addCustomFieldValue(t *testing.T, receipt models.Receipt, field models.CustomField, value models.CustomFieldValue) {
	t.Helper()
	value.ReceiptId = receipt.ID
	value.CustomFieldId = field.ID
	if err := GetDB().Create(&value).Error; err != nil {
		t.Fatal(err)
	}
}

func textValue(text string) models.CustomFieldValue {
	return models.CustomFieldValue{StringValue: &text}
}

func optionValue(optionId uint) models.CustomFieldValue {
	return models.CustomFieldValue{SelectValue: &optionId}
}

func amountValue(amount string) models.CustomFieldValue {
	parsed := decimal.RequireFromString(amount)
	return models.CustomFieldValue{CurrencyValue: &parsed}
}

func dayValue(year int, month time.Month, day int) models.CustomFieldValue {
	date := time.Date(year, month, day, 0, 0, 0, 0, time.UTC)
	return models.CustomFieldValue{DateValue: &date}
}

func boolValue(value bool) models.CustomFieldValue {
	return models.CustomFieldValue{BooleanValue: &value}
}

func customFieldCondition(field models.CustomField, operation commands.FilterOperation, value interface{}) commands.ReceiptCustomFieldFilter {
	return commands.ReceiptCustomFieldFilter{CustomFieldId: field.ID, Operation: operation, Value: value}
}

func customFieldFilterRequest(filter commands.ReceiptPagedRequestFilter) commands.ReceiptPagedRequestCommand {
	request := pagedRequestAllReceipts()
	request.Filter = filter
	return request
}

// filteredNames runs a single-group paged read of group 1 with the filter and
// returns the receipt names, sorted. It also checks the count agrees with the
// rows, since a join-based filter would inflate one and not the other.
func filteredNames(t *testing.T, filter commands.ReceiptPagedRequestFilter) []string {
	t.Helper()
	receipts, count, err := NewReceiptRepository(nil).GetPagedReceiptsByGroupId(
		1, "1", customFieldFilterRequest(filter), nil, nil, nil, nil, nil,
	)
	if err != nil {
		t.Fatalf("unexpected error: %v", err)
	}
	if int(count) != len(receipts) {
		t.Errorf("count = %d, rows = %d", count, len(receipts))
	}

	names := make([]string, 0, len(receipts))
	for _, receipt := range receipts {
		names = append(names, receipt.Name)
	}
	slices.Sort(names)
	return names
}

func filteredByConditions(t *testing.T, conditions ...commands.ReceiptCustomFieldFilter) []string {
	t.Helper()
	return filteredNames(t, commands.ReceiptPagedRequestFilter{CustomFields: conditions})
}

func assertNames(t *testing.T, label string, got []string, want ...string) {
	t.Helper()
	if want == nil {
		want = []string{}
	}
	slices.Sort(want)
	if !slices.Equal(got, want) {
		t.Errorf("%s: got %v, want %v", label, got, want)
	}
}

func TestCustomFieldFilter_Text(t *testing.T) {
	testdb.ForEachEngine(t, engineTarget, func(t *testing.T) {
		defer teardownReceiptTest()
		fixture := setupCustomFieldFilterTest(t)

		for name, text := range map[string]string{
			"shop":      "Coffee Shop",
			"coffee":    "coffee",
			"tea":       "tea",
			"percent":   "100% juice",
			"under":     "a_b",
			"bang":      "a!b",
			"backslash": `back\slash`,
		} {
			addCustomFieldValue(t, createSortableReceipt(name), fixture.text, textValue(text))
		}
		createSortableReceipt("no value")

		assertNames(t, "contains", filteredByConditions(t, customFieldCondition(fixture.text, commands.CONTAINS, "offee")),
			"shop", "coffee")
		assertNames(t, "equals", filteredByConditions(t, customFieldCondition(fixture.text, commands.EQUALS, "tea")),
			"tea")
		assertNames(t, "equals is not contains", filteredByConditions(t, customFieldCondition(fixture.text, commands.EQUALS, "offee")))

		// The LIKE wildcards and the escape character match only themselves.
		assertNames(t, "percent", filteredByConditions(t, customFieldCondition(fixture.text, commands.CONTAINS, "%")),
			"percent")
		assertNames(t, "underscore", filteredByConditions(t, customFieldCondition(fixture.text, commands.CONTAINS, "_")),
			"under")
		assertNames(t, "bang", filteredByConditions(t, customFieldCondition(fixture.text, commands.CONTAINS, "!")),
			"bang")
		assertNames(t, "escaped run", filteredByConditions(t, customFieldCondition(fixture.text, commands.CONTAINS, "0% j")),
			"percent")
		assertNames(t, "backslash", filteredByConditions(t, customFieldCondition(fixture.text, commands.CONTAINS, `\`)),
			"backslash")
		assertNames(t, "equals with a wildcard", filteredByConditions(t, customFieldCondition(fixture.text, commands.EQUALS, "a_b")),
			"under")
	})
}

// Injection-shaped input only ever travels as a bind variable.
func TestCustomFieldFilter_InjectionStaysInBindVariables(t *testing.T) {
	testdb.ForEachEngine(t, engineTarget, func(t *testing.T) {
		defer teardownReceiptTest()
		fixture := setupCustomFieldFilterTest(t)

		stored := "x' OR '1'='1"
		addCustomFieldValue(t, createSortableReceipt("quoted"), fixture.text, textValue(stored))
		createSortableReceipt("plain")

		for _, attack := range []string{"'; DROP TABLE receipts; --", "' OR 1=1 --", `") OR ("1"="1`} {
			for _, operation := range []commands.FilterOperation{commands.CONTAINS, commands.EQUALS} {
				condition := customFieldCondition(fixture.text, operation, attack)
				assertNames(t, attack, filteredByConditions(t, condition))

				query, err := NewReceiptRepository(nil).BuildGormFilterQuery(customFieldFilterRequest(
					commands.ReceiptPagedRequestFilter{CustomFields: []commands.ReceiptCustomFieldFilter{condition}},
				))
				if err != nil {
					t.Fatal(err)
				}
				var receipts []models.Receipt
				statement := query.Session(&gorm.Session{DryRun: true}).Find(&receipts).Statement
				if strings.Contains(statement.SQL.String(), attack) {
					t.Errorf("attack reached the SQL text: %s", statement.SQL.String())
				}
				bound := false
				for _, variable := range statement.Vars {
					if text, ok := variable.(string); ok && strings.Contains(text, attack) {
						bound = true
					}
				}
				if !bound {
					t.Errorf("attack %q is not among the bind variables %v", attack, statement.Vars)
				}
			}
		}

		var receiptCount int64
		if err := GetDB().Model(&models.Receipt{}).Count(&receiptCount).Error; err != nil || receiptCount != 2 {
			t.Fatalf("receipts table damaged: count %d, err %v", receiptCount, err)
		}

		// A stored value that looks like an injection is just text.
		assertNames(t, "stored quote", filteredByConditions(t, customFieldCondition(fixture.text, commands.EQUALS, stored)),
			"quoted")
	})
}

func TestCustomFieldFilter_Select(t *testing.T) {
	testdb.ForEachEngine(t, engineTarget, func(t *testing.T) {
		defer teardownReceiptTest()
		fixture := setupCustomFieldFilterTest(t)

		addCustomFieldValue(t, createSortableReceipt("alpha"), fixture.selectField, optionValue(fixture.optionAlpha))
		addCustomFieldValue(t, createSortableReceipt("bravo"), fixture.selectField, optionValue(fixture.optionBravo))
		createSortableReceipt("no value")

		assertNames(t, "one option",
			filteredByConditions(t, customFieldCondition(fixture.selectField, commands.CONTAINS, []interface{}{float64(fixture.optionAlpha)})),
			"alpha")
		assertNames(t, "either option",
			filteredByConditions(t, customFieldCondition(fixture.selectField, commands.CONTAINS,
				[]interface{}{float64(fixture.optionAlpha), float64(fixture.optionBravo)})),
			"alpha", "bravo")
	})
}

// currency_value is a text column; the comparison must be numeric.
func TestCustomFieldFilter_CurrencyComparesNumerically(t *testing.T) {
	testdb.ForEachEngine(t, engineTarget, func(t *testing.T) {
		defer teardownReceiptTest()
		fixture := setupCustomFieldFilterTest(t)

		for name, amount := range map[string]string{"hundred": "100", "twenty": "20", "twelve fifty": "12.5", "minus five": "-5"} {
			addCustomFieldValue(t, createSortableReceipt(name), fixture.currency, amountValue(amount))
		}
		createSortableReceipt("no value")

		assertNames(t, "greater than", filteredByConditions(t, customFieldCondition(fixture.currency, commands.GREATER_THAN, float64(20))),
			"hundred")
		assertNames(t, "less than", filteredByConditions(t, customFieldCondition(fixture.currency, commands.LESS_THAN, "20")),
			"twelve fifty", "minus five")
		assertNames(t, "equals with trailing zero", filteredByConditions(t, customFieldCondition(fixture.currency, commands.EQUALS, "12.50")),
			"twelve fifty")
		assertNames(t, "between is inclusive",
			filteredByConditions(t, customFieldCondition(fixture.currency, commands.BETWEEN, []interface{}{"12.5", float64(100)})),
			"twelve fifty", "twenty", "hundred")
		assertNames(t, "negative", filteredByConditions(t, customFieldCondition(fixture.currency, commands.LESS_THAN, float64(0))),
			"minus five")
	})
}

func TestCustomFieldFilter_Date(t *testing.T) {
	testdb.ForEachEngine(t, engineTarget, func(t *testing.T) {
		defer teardownReceiptTest()
		fixture := setupCustomFieldFilterTest(t)

		addCustomFieldValue(t, createSortableReceipt("first"), fixture.date, dayValue(2020, 9, 1))
		addCustomFieldValue(t, createSortableReceipt("middle"), fixture.date, dayValue(2020, 9, 15))
		addCustomFieldValue(t, createSortableReceipt("last"), fixture.date, dayValue(2020, 9, 30))
		now := time.Now().UTC()
		addCustomFieldValue(t, createSortableReceipt("today"), fixture.date, dayValue(now.Year(), now.Month(), now.Day()))
		createSortableReceipt("no value")

		assertNames(t, "equals", filteredByConditions(t, customFieldCondition(fixture.date, commands.EQUALS, "2020-09-15")),
			"middle")
		assertNames(t, "equals RFC 3339", filteredByConditions(t, customFieldCondition(fixture.date, commands.EQUALS, "2020-09-15T22:00:00-04:00")),
			"middle")
		assertNames(t, "after", filteredByConditions(t, customFieldCondition(fixture.date, commands.GREATER_THAN, "2020-09-15")),
			"last", "today")
		assertNames(t, "before", filteredByConditions(t, customFieldCondition(fixture.date, commands.LESS_THAN, "2020-09-15")),
			"first")
		assertNames(t, "between is inclusive",
			filteredByConditions(t, customFieldCondition(fixture.date, commands.BETWEEN, []interface{}{"2020-09-01", "2020-09-15"})),
			"first", "middle")
		assertNames(t, "this month", filteredByConditions(t, customFieldCondition(fixture.date, commands.WITHIN_CURRENT_MONTH, nil)),
			"today")
	})
}

// 9999-12-31 is the last day the filter accepts, and the day after it is year
// 10000: SQLite, comparing as text, sorted that bound before every "9999-..."
// value, and MySQL's driver refused it outright.
func TestCustomFieldFilter_DateOnTheLastCalendarDay(t *testing.T) {
	testdb.ForEachEngine(t, engineTarget, func(t *testing.T) {
		defer teardownReceiptTest()
		fixture := setupCustomFieldFilterTest(t)

		addCustomFieldValue(t, createSortableReceipt("day before"), fixture.date, dayValue(9999, 12, 30))
		addCustomFieldValue(t, createSortableReceipt("last day"), fixture.date, dayValue(9999, 12, 31))

		assertNames(t, "equals", filteredByConditions(t, customFieldCondition(fixture.date, commands.EQUALS, "9999-12-31")),
			"last day")
		assertNames(t, "between",
			filteredByConditions(t, customFieldCondition(fixture.date, commands.BETWEEN, []interface{}{"9999-12-30", "9999-12-31"})),
			"day before", "last day")
		assertNames(t, "after", filteredByConditions(t, customFieldCondition(fixture.date, commands.GREATER_THAN, "9999-12-31")))
		assertNames(t, "before", filteredByConditions(t, customFieldCondition(fixture.date, commands.LESS_THAN, "9999-12-31")),
			"day before")
	})
}

// A DATE value is a calendar day stored as midnight UTC, so its bounds are UTC
// midnights whatever the app zone - the same rule as a receipt's own Date.
func TestCustomFieldFilter_DateBoundsAreUtcDays(t *testing.T) {
	testdb.ForEachEngine(t, engineTarget, func(t *testing.T) {
		defer teardownReceiptTest()
		fixture := setupCustomFieldFilterTest(t)

		if err := SetAppTimeZoneForTests("America/New_York"); err != nil {
			t.Fatal(err)
		}

		day := func(month time.Month, dayOfMonth int) time.Time {
			return time.Date(2026, month, dayOfMonth, 0, 0, 0, 0, time.UTC)
		}
		cases := []struct {
			operation commands.FilterOperation
			value     interface{}
			want      []time.Time
		}{
			{commands.EQUALS, "2026-09-30", []time.Time{day(9, 30), day(10, 1)}},
			{commands.GREATER_THAN, "2026-09-30", []time.Time{day(10, 1)}},
			{commands.LESS_THAN, "2026-09-30", []time.Time{day(9, 30)}},
			{commands.BETWEEN, []interface{}{"2026-09-01", "2026-09-30"}, []time.Time{day(9, 1), day(10, 1)}},
		}

		for _, testCase := range cases {
			bounds, sql := receiptFilterBounds(t, commands.ReceiptPagedRequestFilter{
				CustomFields: []commands.ReceiptCustomFieldFilter{customFieldCondition(fixture.date, testCase.operation, testCase.value)},
			})
			assertBounds(t, bounds, sql, testCase.want...)
			if !strings.Contains(sql, "matched.date_value") {
				t.Errorf("%s: no predicate on the value row -- SQL: %s", testCase.operation, sql)
			}
		}

		// This month is the app zone's month, as UTC calendar days.
		today := time.Now().In(mustLoadLocation(t, "America/New_York"))
		bounds, sql := receiptFilterBounds(t, commands.ReceiptPagedRequestFilter{
			CustomFields: []commands.ReceiptCustomFieldFilter{customFieldCondition(fixture.date, commands.WITHIN_CURRENT_MONTH, nil)},
		})
		assertBounds(t, bounds, sql,
			time.Date(today.Year(), today.Month(), 1, 0, 0, 0, 0, time.UTC),
			time.Date(today.Year(), today.Month(), today.Day()+1, 0, 0, 0, 0, time.UTC),
		)
	})
}

func TestCustomFieldFilter_BooleanNeverMatchesAMissingValue(t *testing.T) {
	testdb.ForEachEngine(t, engineTarget, func(t *testing.T) {
		defer teardownReceiptTest()
		fixture := setupCustomFieldFilterTest(t)

		addCustomFieldValue(t, createSortableReceipt("yes"), fixture.boolean, boolValue(true))
		addCustomFieldValue(t, createSortableReceipt("no"), fixture.boolean, boolValue(false))
		createSortableReceipt("no value")

		assertNames(t, "true", filteredByConditions(t, customFieldCondition(fixture.boolean, commands.EQUALS, true)), "yes")
		assertNames(t, "false", filteredByConditions(t, customFieldCondition(fixture.boolean, commands.EQUALS, false)), "no")
	})
}

// Each condition judges the same value row the sort and the reports use: the
// lowest id among the rows that resolve.
func TestCustomFieldFilter_JudgesTheReceiptsOneValueRow(t *testing.T) {
	testdb.ForEachEngine(t, engineTarget, func(t *testing.T) {
		defer teardownReceiptTest()
		fixture := setupCustomFieldFilterTest(t)

		// A null row with the lower id is not a value; the row after it is.
		nullFirst := createSortableReceipt("null first")
		addCustomFieldValue(t, nullFirst, fixture.text, models.CustomFieldValue{})
		addCustomFieldValue(t, nullFirst, fixture.text, textValue("kept"))

		// Two real values: the lower id is the value.
		twoValues := createSortableReceipt("two values")
		addCustomFieldValue(t, twoValues, fixture.text, textValue("first"))
		addCustomFieldValue(t, twoValues, fixture.text, textValue("second"))

		assertNames(t, "null row skipped", filteredByConditions(t, customFieldCondition(fixture.text, commands.EQUALS, "kept")),
			"null first")
		assertNames(t, "lower id wins", filteredByConditions(t, customFieldCondition(fixture.text, commands.EQUALS, "first")),
			"two values")
		assertNames(t, "a later row is not the value", filteredByConditions(t, customFieldCondition(fixture.text, commands.EQUALS, "second")))
	})
}

// An option of another field is no value of this one, in the filter and in the
// sort alike.
func TestCustomFieldFilter_CrossFieldOptionIsNotAValueAndTheSortAgrees(t *testing.T) {
	testdb.ForEachEngine(t, engineTarget, func(t *testing.T) {
		defer teardownReceiptTest()
		fixture := setupCustomFieldFilterTest(t)

		base := time.Now().Add(-time.Hour)
		alpha := createReceiptAt("alpha", base)
		addCustomFieldValue(t, alpha, fixture.selectField, optionValue(fixture.optionAlpha))

		bravo := createReceiptAt("bravo", base.Add(time.Minute))
		addCustomFieldValue(t, bravo, fixture.selectField, optionValue(fixture.optionBravo))

		// The lower-id row points at otherSelect's option; only the second row is a
		// value of selectField.
		crossed := createReceiptAt("crossed", base.Add(2*time.Minute))
		addCustomFieldValue(t, crossed, fixture.selectField, optionValue(fixture.optionAardvark))
		addCustomFieldValue(t, crossed, fixture.selectField, optionValue(fixture.optionBravo))

		assertNames(t, "foreign option never matches",
			filteredByConditions(t, customFieldCondition(fixture.selectField, commands.CONTAINS, []interface{}{float64(fixture.optionBravo)})),
			"bravo", "crossed")

		// Sorted by the field, "crossed" sorts as Bravo, not as Aardvark.
		order := sortedNames(t, sortByCustomField(fixture.selectField.ID, commands.ASCENDING))
		if len(order) != 3 || order[0] != "alpha" {
			t.Errorf("sort order = %v, want alpha first (crossed must not sort as Aardvark)", order)
		}
	})
}

// A condition on a field that no longer exists matches nothing, without an
// error, so a saved filter naming it still loads.
func TestCustomFieldFilter_DeletedFieldMatchesNothing(t *testing.T) {
	testdb.ForEachEngine(t, engineTarget, func(t *testing.T) {
		defer teardownReceiptTest()
		fixture := setupCustomFieldFilterTest(t)

		addCustomFieldValue(t, createSortableReceipt("has value"), fixture.text, textValue("a"))
		createSortableReceipt("no value")

		assertNames(t, "deleted field", filteredByConditions(t, commands.ReceiptCustomFieldFilter{
			CustomFieldId: 999999, Operation: commands.EQUALS, Value: "a",
		}))
		// Even a value that would not parse for any type: there is no field to judge
		// it by.
		assertNames(t, "deleted field, odd value", filteredByConditions(t, commands.ReceiptCustomFieldFilter{
			CustomFieldId: 999999, Operation: commands.CONTAINS, Value: map[string]interface{}{"x": 1},
		}))
	})
}

func TestCustomFieldFilter_ConditionsAndTogetherAndWithTheFilter(t *testing.T) {
	testdb.ForEachEngine(t, engineTarget, func(t *testing.T) {
		defer teardownReceiptTest()
		fixture := setupCustomFieldFilterTest(t)

		both := createSortableReceipt("both")
		addCustomFieldValue(t, both, fixture.text, textValue("trip"))
		addCustomFieldValue(t, both, fixture.boolean, boolValue(true))

		textOnly := createSortableReceipt("text only")
		addCustomFieldValue(t, textOnly, fixture.text, textValue("trip"))
		addCustomFieldValue(t, textOnly, fixture.boolean, boolValue(false))

		resolved := createSortableReceipt("resolved")
		addCustomFieldValue(t, resolved, fixture.text, textValue("trip"))
		addCustomFieldValue(t, resolved, fixture.boolean, boolValue(true))
		GetDB().Model(&resolved).Update("status", models.RESOLVED)

		// Duplicate matching rows must not duplicate the receipt or inflate count.
		duplicated := createSortableReceipt("duplicated")
		addCustomFieldValue(t, duplicated, fixture.text, textValue("trip"))
		addCustomFieldValue(t, duplicated, fixture.text, textValue("trip"))
		addCustomFieldValue(t, duplicated, fixture.boolean, boolValue(true))

		conditions := []commands.ReceiptCustomFieldFilter{
			customFieldCondition(fixture.text, commands.CONTAINS, "trip"),
			customFieldCondition(fixture.boolean, commands.EQUALS, true),
		}

		assertNames(t, "both conditions", filteredByConditions(t, conditions...), "both", "resolved", "duplicated")
		assertNames(t, "and the status filter", filteredNames(t, commands.ReceiptPagedRequestFilter{
			Status:       commands.PagedRequestField{Operation: commands.CONTAINS, Value: []interface{}{string(models.OPEN)}},
			CustomFields: conditions,
		}), "both", "duplicated")
	})
}

// Paid-by visibility still applies: a condition cannot reach a hidden receipt.
func TestCustomFieldFilter_RespectsPaidByVisibility(t *testing.T) {
	testdb.ForEachEngine(t, engineTarget, func(t *testing.T) {
		defer teardownReceiptTest()
		fixture := setupCustomFieldFilterTest(t)

		addCustomFieldValue(t, createSortableReceipt("mine"), fixture.text, textValue("x"))
		hidden := createSortableReceipt("hidden")
		GetDB().Model(&hidden).Update("paid_by_user_id", 2)
		addCustomFieldValue(t, hidden, fixture.text, textValue("x"))

		onlyUserOne := func(uint) ([]uint, bool, error) { return []uint{1}, false, nil }
		receipts, count, err := NewReceiptRepository(nil).GetPagedReceiptsByGroupId(
			1, "1",
			customFieldFilterRequest(commands.ReceiptPagedRequestFilter{
				CustomFields: []commands.ReceiptCustomFieldFilter{customFieldCondition(fixture.text, commands.EQUALS, "x")},
			}),
			nil, onlyUserOne, nil, nil, nil,
		)
		if err != nil {
			t.Fatal(err)
		}
		if count != 1 || len(receipts) != 1 || receipts[0].Name != "mine" {
			t.Errorf("got count %d, rows %v", count, receipts)
		}
	})
}

// The All view copies the filter for its per-group category/tag handling; the
// custom field conditions must survive that copy.
func TestCustomFieldFilter_AllGroup(t *testing.T) {
	testdb.ForEachEngine(t, engineTarget, func(t *testing.T) {
		defer teardownReceiptTest()
		fixture := setupCustomFieldFilterTest(t)
		db := GetDB()

		allGroup := models.Group{Name: "cf-all", IsAllGroup: true}
		db.Create(&allGroup)
		db.Create(&models.GroupMember{GroupID: allGroup.ID, UserID: 1})

		addCustomFieldValue(t, createSortableReceipt("match"), fixture.text, textValue("x"))
		addCustomFieldValue(t, createSortableReceipt("other value"), fixture.text, textValue("y"))
		// Group 2 matches too, but user 1 is not a member there.
		outside := createSortableReceipt("outside")
		db.Model(&outside).Update("group_id", 2)
		addCustomFieldValue(t, outside, fixture.text, textValue("x"))

		readable := func(uint) (bool, error) { return true, nil }
		catTagVis := func(uint) (CategoryTagVisibility, error) {
			return CategoryTagVisibility{CategoryUnrestricted: true, TagUnrestricted: true}, nil
		}

		receipts, count, err := NewReceiptRepository(nil).GetPagedReceiptsByGroupId(
			1, utils.UintToString(allGroup.ID),
			customFieldFilterRequest(commands.ReceiptPagedRequestFilter{
				CustomFields: []commands.ReceiptCustomFieldFilter{customFieldCondition(fixture.text, commands.EQUALS, "x")},
			}),
			nil, nil, nil, readable, catTagVis,
		)
		if err != nil {
			t.Fatal(err)
		}
		if count != 1 || len(receipts) != 1 || receipts[0].Name != "match" {
			t.Errorf("got count %d, rows %v", count, receipts)
		}
	})
}

// The builder re-parses every condition: one the validator would have refused
// fails the query rather than being dropped, which would widen the result.
func TestCustomFieldFilter_InvalidConditionFailsTheQuery(t *testing.T) {
	testdb.ForEachEngine(t, engineTarget, func(t *testing.T) {
		defer teardownReceiptTest()
		fixture := setupCustomFieldFilterTest(t)
		createSortableReceipt("any")

		invalid := []commands.ReceiptCustomFieldFilter{
			customFieldCondition(fixture.text, commands.EQUALS, float64(5)),
			customFieldCondition(fixture.text, commands.GREATER_THAN, "a"),
			customFieldCondition(fixture.selectField, commands.CONTAINS, []interface{}{float64(fixture.optionAardvark)}),
			customFieldCondition(fixture.date, commands.EQUALS, "not a day"),
		}

		for _, condition := range invalid {
			request := customFieldFilterRequest(commands.ReceiptPagedRequestFilter{
				CustomFields: []commands.ReceiptCustomFieldFilter{condition},
			})
			if _, err := NewReceiptRepository(nil).BuildGormFilterQuery(request); err == nil {
				t.Errorf("%+v: built a query", condition)
			}
			if _, _, err := NewReceiptRepository(nil).GetPagedReceiptsByGroupId(1, "1", request, nil, nil, nil, nil, nil); err == nil {
				t.Errorf("%+v: read receipts", condition)
			}
		}
	})
}
