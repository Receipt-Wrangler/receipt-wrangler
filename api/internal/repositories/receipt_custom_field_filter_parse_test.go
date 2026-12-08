package repositories

import (
	"encoding/json"
	"math"
	"reflect"
	"slices"
	"strings"
	"testing"

	"receipt-wrangler/api/internal/commands"
	"receipt-wrangler/api/internal/models"
)

// ParseCustomFieldFilter is pure, so these run without a database. Values are
// decoded from JSON where it matters, because that is the shape a request
// delivers them in: numbers arrive as float64 and lists as []interface{}.

func parseTestField(fieldType models.CustomFieldType, optionIds ...uint) models.CustomField {
	field := models.CustomField{BaseModel: models.BaseModel{ID: 7}, Type: fieldType}
	for _, optionId := range optionIds {
		field.Options = append(field.Options, models.CustomFieldOption{
			BaseModel:     models.BaseModel{ID: optionId},
			CustomFieldId: field.ID,
		})
	}
	return field
}

// jsonValue decodes raw the way a request body would.
func jsonValue(t *testing.T, raw string) interface{} {
	t.Helper()
	var value interface{}
	if err := json.Unmarshal([]byte(raw), &value); err != nil {
		t.Fatalf("bad test JSON %q: %v", raw, err)
	}
	return value
}

func TestParseCustomFieldFilter_OperationsAreLimitedByType(t *testing.T) {
	allOperations := []commands.FilterOperation{
		commands.CONTAINS, commands.EQUALS, commands.GREATER_THAN, commands.LESS_THAN,
		commands.BETWEEN, commands.WITHIN_CURRENT_MONTH, "", "LIKE", "equals", "1=1",
	}
	allowed := map[models.CustomFieldType][]commands.FilterOperation{
		models.TEXT:     {commands.CONTAINS, commands.EQUALS},
		models.SELECT:   {commands.CONTAINS},
		models.CURRENCY: {commands.EQUALS, commands.GREATER_THAN, commands.LESS_THAN, commands.BETWEEN},
		models.DATE: {
			commands.EQUALS, commands.GREATER_THAN, commands.LESS_THAN, commands.BETWEEN,
			commands.WITHIN_CURRENT_MONTH,
		},
		models.BOOLEAN: {commands.EQUALS},
	}

	for fieldType, allowedOperations := range allowed {
		for _, operation := range allOperations {
			_, err := ParseCustomFieldFilter(parseTestField(fieldType, 1), commands.ReceiptCustomFieldFilter{
				CustomFieldId: 7,
				Operation:     operation,
			})

			isAllowed := false
			for _, candidate := range allowedOperations {
				if candidate == operation {
					isAllowed = true
				}
			}

			if !isAllowed {
				if err == nil || err.Key != CustomFieldFilterKeyOperation {
					t.Errorf("%s %q: got %v, want an operation error", fieldType, operation, err)
				}
				continue
			}
			// An allowed operation may still fail on its (absent) value, but
			// never on the operation.
			if err != nil && err.Key == CustomFieldFilterKeyOperation {
				t.Errorf("%s %q: rejected an allowed operation: %v", fieldType, operation, err)
			}
		}
	}
}

func TestParseCustomFieldFilter_UnknownTypeIsRejected(t *testing.T) {
	_, err := ParseCustomFieldFilter(parseTestField("WHATEVER"), commands.ReceiptCustomFieldFilter{
		Operation: commands.EQUALS,
		Value:     "a",
	})
	if err == nil || err.Key != CustomFieldFilterKeyOperation {
		t.Fatalf("got %v, want an operation error", err)
	}
}

// wantAmounts checks the parsed amounts as they reach the SQL, through String.
func wantAmounts(want ...string) func(t *testing.T, parsed ParsedCustomFieldFilter) {
	return func(t *testing.T, parsed ParsedCustomFieldFilter) {
		t.Helper()
		got := make([]string, len(parsed.Amounts))
		for i, amount := range parsed.Amounts {
			got[i] = amount.String()
		}
		if !slices.Equal(got, want) {
			t.Errorf("amounts = %v, want %v", got, want)
		}
	}
}

func TestParseCustomFieldFilter_Values(t *testing.T) {
	type testCase struct {
		name      string
		fieldType models.CustomFieldType
		operation commands.FilterOperation
		value     string // JSON; "" means no value at all
		wantErr   bool
		check     func(t *testing.T, parsed ParsedCustomFieldFilter)
	}

	longText := `"` + strings.Repeat("é", maxCustomFieldFilterTextLength) + `"`
	tooLongText := `"` + strings.Repeat("é", maxCustomFieldFilterTextLength+1) + `"`

	cases := []testCase{
		// TEXT
		{name: "text", fieldType: models.TEXT, operation: commands.CONTAINS, value: `"coffee"`,
			check: func(t *testing.T, parsed ParsedCustomFieldFilter) {
				if parsed.Text != "coffee" {
					t.Errorf("text = %q", parsed.Text)
				}
			}},
		{name: "text keeps wildcards literally", fieldType: models.TEXT, operation: commands.EQUALS, value: `"50%_off!"`,
			check: func(t *testing.T, parsed ParsedCustomFieldFilter) {
				if parsed.Text != "50%_off!" {
					t.Errorf("text = %q", parsed.Text)
				}
			}},
		{name: "text at the length limit, counted in characters", fieldType: models.TEXT, operation: commands.CONTAINS, value: longText},
		{name: "text over the length limit", fieldType: models.TEXT, operation: commands.CONTAINS, value: tooLongText, wantErr: true},
		{name: "empty text", fieldType: models.TEXT, operation: commands.CONTAINS, value: `""`, wantErr: true},
		{name: "missing text", fieldType: models.TEXT, operation: commands.CONTAINS, value: "", wantErr: true},
		{name: "text given a number", fieldType: models.TEXT, operation: commands.EQUALS, value: `12`, wantErr: true},
		{name: "text given a list", fieldType: models.TEXT, operation: commands.EQUALS, value: `["a"]`, wantErr: true},

		// BOOLEAN
		{name: "true", fieldType: models.BOOLEAN, operation: commands.EQUALS, value: `true`,
			check: func(t *testing.T, parsed ParsedCustomFieldFilter) {
				if !parsed.Bool {
					t.Error("bool = false")
				}
			}},
		{name: "false", fieldType: models.BOOLEAN, operation: commands.EQUALS, value: `false`,
			check: func(t *testing.T, parsed ParsedCustomFieldFilter) {
				if parsed.Bool {
					t.Error("bool = true")
				}
			}},
		{name: "boolean given a string", fieldType: models.BOOLEAN, operation: commands.EQUALS, value: `"true"`, wantErr: true},
		{name: "boolean given a number", fieldType: models.BOOLEAN, operation: commands.EQUALS, value: `1`, wantErr: true},
		{name: "missing boolean", fieldType: models.BOOLEAN, operation: commands.EQUALS, value: "", wantErr: true},

		// SELECT (the field owns options 10 and 11)
		{name: "options, deduplicated in order", fieldType: models.SELECT, operation: commands.CONTAINS, value: `[11, 10, 11]`,
			check: func(t *testing.T, parsed ParsedCustomFieldFilter) {
				if !reflect.DeepEqual(parsed.OptionIds, []uint{11, 10}) {
					t.Errorf("options = %v", parsed.OptionIds)
				}
			}},
		{name: "empty option list", fieldType: models.SELECT, operation: commands.CONTAINS, value: `[]`, wantErr: true},
		{name: "a single option, not a list", fieldType: models.SELECT, operation: commands.CONTAINS, value: `10`, wantErr: true},
		{name: "fractional option id", fieldType: models.SELECT, operation: commands.CONTAINS, value: `[10.5]`, wantErr: true},
		{name: "negative option id", fieldType: models.SELECT, operation: commands.CONTAINS, value: `[-1]`, wantErr: true},
		{name: "zero option id", fieldType: models.SELECT, operation: commands.CONTAINS, value: `[0]`, wantErr: true},
		{name: "option id past uint32", fieldType: models.SELECT, operation: commands.CONTAINS, value: `[4294967306]`, wantErr: true},
		{name: "option id as a string", fieldType: models.SELECT, operation: commands.CONTAINS, value: `["10"]`, wantErr: true},
		{name: "another field's option", fieldType: models.SELECT, operation: commands.CONTAINS, value: `[10, 12]`, wantErr: true},

		// CURRENCY
		{name: "amount as a number", fieldType: models.CURRENCY, operation: commands.EQUALS, value: `12.5`,
			check: func(t *testing.T, parsed ParsedCustomFieldFilter) {
				if len(parsed.Amounts) != 1 || parsed.Amounts[0].String() != "12.5" {
					t.Errorf("amounts = %v", parsed.Amounts)
				}
			}},
		{name: "amount as a string", fieldType: models.CURRENCY, operation: commands.GREATER_THAN, value: `"-3.000001"`,
			check: func(t *testing.T, parsed ParsedCustomFieldFilter) {
				if len(parsed.Amounts) != 1 || parsed.Amounts[0].String() != "-3.000001" {
					t.Errorf("amounts = %v", parsed.Amounts)
				}
			}},
		{name: "amount just under the limit", fieldType: models.CURRENCY, operation: commands.LESS_THAN, value: `"99999999999999.999999"`},
		{name: "amount at the limit", fieldType: models.CURRENCY, operation: commands.LESS_THAN, value: `100000000000000`, wantErr: true},
		{name: "negative amount at the limit", fieldType: models.CURRENCY, operation: commands.LESS_THAN, value: `"-100000000000000"`, wantErr: true},
		{name: "seven decimal places", fieldType: models.CURRENCY, operation: commands.EQUALS, value: `"1.0000001"`, wantErr: true},
		{name: "trailing zeros are not places", fieldType: models.CURRENCY, operation: commands.EQUALS, value: `"1.50000000"`},
		// Comparing any of these would first build a power of ten a billion
		// digits long (gigabytes, seconds of CPU), so they must fail on the
		// exponent alone.
		{name: "huge exponent", fieldType: models.CURRENCY, operation: commands.EQUALS, value: `"1e1000000000"`, wantErr: true},
		{name: "huge negative exponent", fieldType: models.CURRENCY, operation: commands.EQUALS, value: `"1e-1000000000"`, wantErr: true},
		{name: "huge exponent in a between", fieldType: models.CURRENCY, operation: commands.BETWEEN, value: `[1, "1e1000000000"]`, wantErr: true},
		// Zero is zero at any exponent, so it is read as a plain 0 instead.
		{name: "zero with a huge exponent", fieldType: models.CURRENCY, operation: commands.EQUALS, value: `"0e1000000000"`,
			check: wantAmounts("0")},
		{name: "zero with a huge negative exponent", fieldType: models.CURRENCY, operation: commands.EQUALS, value: `"0e-1000000000"`,
			check: wantAmounts("0")},
		{name: "zero with many trailing zeros", fieldType: models.CURRENCY, operation: commands.EQUALS, value: `"0.0000000000000000000000000000000000"`,
			check: wantAmounts("0")},
		// decimal.NewFromString keeps trailing zeros, so these carry exponents
		// past any fixed bound and are still 1.
		{name: "33 trailing zeros are not places", fieldType: models.CURRENCY, operation: commands.EQUALS, value: `"1.000000000000000000000000000000000"`,
			check: wantAmounts("1")},
		{name: "40 trailing zeros are not places", fieldType: models.CURRENCY, operation: commands.EQUALS, value: `"1.0000000000000000000000000000000000000000"`,
			check: wantAmounts("1")},
		{name: "a seventh place followed by trailing zeros", fieldType: models.CURRENCY, operation: commands.EQUALS, value: `"1.0000001000000000000000000000000000000"`, wantErr: true},
		{name: "a seventh place in exponent form", fieldType: models.CURRENCY, operation: commands.EQUALS, value: `"1e-7"`, wantErr: true},
		{name: "small exponents are amounts", fieldType: models.CURRENCY, operation: commands.BETWEEN, value: `["1.5e-2", "1e2"]`,
			check: func(t *testing.T, parsed ParsedCustomFieldFilter) {
				if len(parsed.Amounts) != 2 || parsed.Amounts[0].String() != "0.015" || parsed.Amounts[1].String() != "100" {
					t.Errorf("amounts = %v", parsed.Amounts)
				}
			}},
		{name: "NaN string", fieldType: models.CURRENCY, operation: commands.EQUALS, value: `"NaN"`, wantErr: true},
		{name: "not a number", fieldType: models.CURRENCY, operation: commands.EQUALS, value: `"12 OR 1=1"`, wantErr: true},
		{name: "amount given a boolean", fieldType: models.CURRENCY, operation: commands.EQUALS, value: `true`, wantErr: true},
		{name: "missing amount", fieldType: models.CURRENCY, operation: commands.EQUALS, value: "", wantErr: true},
		{name: "between", fieldType: models.CURRENCY, operation: commands.BETWEEN, value: `[5, "10.25"]`,
			check: func(t *testing.T, parsed ParsedCustomFieldFilter) {
				if len(parsed.Amounts) != 2 || parsed.Amounts[0].String() != "5" || parsed.Amounts[1].String() != "10.25" {
					t.Errorf("amounts = %v", parsed.Amounts)
				}
			}},
		{name: "between one amount", fieldType: models.CURRENCY, operation: commands.BETWEEN, value: `[5]`, wantErr: true},
		{name: "between three amounts", fieldType: models.CURRENCY, operation: commands.BETWEEN, value: `[1, 2, 3]`, wantErr: true},
		{name: "between a single number", fieldType: models.CURRENCY, operation: commands.BETWEEN, value: `5`, wantErr: true},
		{name: "between reversed", fieldType: models.CURRENCY, operation: commands.BETWEEN, value: `[10, 5]`, wantErr: true},
		{name: "between equal bounds", fieldType: models.CURRENCY, operation: commands.BETWEEN, value: `[5, "5.00"]`},
		{name: "between with a bad bound", fieldType: models.CURRENCY, operation: commands.BETWEEN, value: `[1, "x"]`, wantErr: true},

		// DATE
		{name: "day", fieldType: models.DATE, operation: commands.EQUALS, value: `"2026-09-30"`,
			check: func(t *testing.T, parsed ParsedCustomFieldFilter) {
				if !reflect.DeepEqual(parsed.Days, []string{"2026-09-30"}) {
					t.Errorf("days = %v", parsed.Days)
				}
				if parsed.DayValue() != "2026-09-30" {
					t.Errorf("day value = %v", parsed.DayValue())
				}
			}},
		{name: "RFC 3339 is read as the day written", fieldType: models.DATE, operation: commands.GREATER_THAN, value: `"2026-09-30T23:30:00-04:00"`,
			check: func(t *testing.T, parsed ParsedCustomFieldFilter) {
				if !reflect.DeepEqual(parsed.Days, []string{"2026-09-30"}) {
					t.Errorf("days = %v", parsed.Days)
				}
			}},
		{name: "impossible month", fieldType: models.DATE, operation: commands.EQUALS, value: `"2026-13-01"`, wantErr: true},
		{name: "impossible day", fieldType: models.DATE, operation: commands.EQUALS, value: `"2026-02-30"`, wantErr: true},
		{name: "not a date", fieldType: models.DATE, operation: commands.LESS_THAN, value: `"yesterday"`, wantErr: true},
		{name: "empty date", fieldType: models.DATE, operation: commands.LESS_THAN, value: `""`, wantErr: true},
		{name: "date given a number", fieldType: models.DATE, operation: commands.LESS_THAN, value: `20260930`, wantErr: true},
		{name: "missing date", fieldType: models.DATE, operation: commands.EQUALS, value: "", wantErr: true},
		{name: "date range", fieldType: models.DATE, operation: commands.BETWEEN, value: `["2026-09-01", "2026-09-30T10:00:00Z"]`,
			check: func(t *testing.T, parsed ParsedCustomFieldFilter) {
				if !reflect.DeepEqual(parsed.Days, []string{"2026-09-01", "2026-09-30"}) {
					t.Errorf("days = %v", parsed.Days)
				}
				if !reflect.DeepEqual(parsed.DayValue(), []interface{}{"2026-09-01", "2026-09-30"}) {
					t.Errorf("day value = %v", parsed.DayValue())
				}
			}},
		{name: "date range of one day", fieldType: models.DATE, operation: commands.BETWEEN, value: `["2026-09-01", "2026-09-01"]`},
		{name: "date range reversed", fieldType: models.DATE, operation: commands.BETWEEN, value: `["2026-09-30", "2026-09-01"]`, wantErr: true},
		{name: "date range with one day", fieldType: models.DATE, operation: commands.BETWEEN, value: `["2026-09-30"]`, wantErr: true},
		{name: "date range with a bad day", fieldType: models.DATE, operation: commands.BETWEEN, value: `["2026-09-01", "nope"]`, wantErr: true},
		{name: "date range given one day", fieldType: models.DATE, operation: commands.BETWEEN, value: `"2026-09-01"`, wantErr: true},
		{name: "this month ignores the value", fieldType: models.DATE, operation: commands.WITHIN_CURRENT_MONTH, value: `"garbage"`,
			check: func(t *testing.T, parsed ParsedCustomFieldFilter) {
				if len(parsed.Days) != 0 || parsed.DayValue() != nil {
					t.Errorf("days = %v", parsed.Days)
				}
			}},
		{name: "this month with no value", fieldType: models.DATE, operation: commands.WITHIN_CURRENT_MONTH, value: ""},
	}

	for _, testCase := range cases {
		t.Run(testCase.name, func(t *testing.T) {
			var value interface{}
			if testCase.value != "" {
				value = jsonValue(t, testCase.value)
			}

			parsed, err := ParseCustomFieldFilter(parseTestField(testCase.fieldType, 10, 11), commands.ReceiptCustomFieldFilter{
				CustomFieldId: 7,
				Operation:     testCase.operation,
				Value:         value,
			})

			if testCase.wantErr {
				if err == nil {
					t.Fatalf("got %+v, want a value error", parsed)
				}
				if err.Key != CustomFieldFilterKeyValue {
					t.Fatalf("error key = %q, want %q (%v)", err.Key, CustomFieldFilterKeyValue, err)
				}
				return
			}
			if err != nil {
				t.Fatalf("unexpected error: %v", err)
			}
			if parsed.CustomFieldId != 7 || parsed.Type != testCase.fieldType || parsed.Operation != testCase.operation {
				t.Errorf("parsed header = %+v", parsed)
			}
			if testCase.check != nil {
				testCase.check(t, parsed)
			}
		})
	}
}

// Values an internal caller could hand over but JSON never produces. None may
// panic.
func TestParseCustomFieldFilter_NonJsonValuesDoNotPanic(t *testing.T) {
	cases := []struct {
		fieldType models.CustomFieldType
		operation commands.FilterOperation
		value     interface{}
	}{
		{models.CURRENCY, commands.EQUALS, math.NaN()},
		{models.CURRENCY, commands.EQUALS, math.Inf(1)},
		{models.CURRENCY, commands.BETWEEN, []interface{}{math.Inf(-1), 1.0}},
		{models.CURRENCY, commands.EQUALS, 12},
		{models.SELECT, commands.CONTAINS, []uint{10}},
		{models.SELECT, commands.CONTAINS, []interface{}{math.NaN()}},
		{models.SELECT, commands.CONTAINS, []interface{}{math.Inf(1)}},
		{models.SELECT, commands.CONTAINS, []interface{}{nil}},
		{models.DATE, commands.BETWEEN, []string{"2026-01-01", "2026-01-02"}},
		{models.DATE, commands.EQUALS, map[string]interface{}{"a": 1}},
		{models.TEXT, commands.CONTAINS, []byte("abc")},
	}

	for _, testCase := range cases {
		_, err := ParseCustomFieldFilter(parseTestField(testCase.fieldType, 10), commands.ReceiptCustomFieldFilter{
			Operation: testCase.operation,
			Value:     testCase.value,
		})
		if err == nil || err.Key != CustomFieldFilterKeyValue {
			t.Errorf("%s %s %#v: got %v, want a value error", testCase.fieldType, testCase.operation, testCase.value, err)
		}
	}
}

// A DATE filter must never reach BuildDayFilterQuery with a value it cannot
// read, because that adds no predicate at all.
func TestCustomFieldDaysFitOperation(t *testing.T) {
	cases := []struct {
		operation commands.FilterOperation
		days      []string
		want      bool
	}{
		{commands.EQUALS, []string{"2026-01-01"}, true},
		{commands.GREATER_THAN, []string{"2026-01-01"}, true},
		{commands.LESS_THAN, []string{"2026-01-01"}, true},
		{commands.BETWEEN, []string{"2026-01-01", "2026-01-02"}, true},
		{commands.WITHIN_CURRENT_MONTH, nil, true},
		{commands.EQUALS, nil, false},
		{commands.EQUALS, []string{"2026-01-01", "2026-01-02"}, false},
		{commands.BETWEEN, []string{"2026-01-01"}, false},
		{commands.WITHIN_CURRENT_MONTH, []string{"2026-01-01"}, false},
		{commands.CONTAINS, []string{"2026-01-01"}, false},
	}

	for _, testCase := range cases {
		got := customFieldDaysFitOperation(ParsedCustomFieldFilter{Operation: testCase.operation, Days: testCase.days})
		if got != testCase.want {
			t.Errorf("%s %v: got %v, want %v", testCase.operation, testCase.days, got, testCase.want)
		}
	}
}
