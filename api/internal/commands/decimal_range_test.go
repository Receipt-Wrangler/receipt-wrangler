package commands

import (
	"encoding/json"
	"fmt"
	"github.com/shopspring/decimal"
	"receipt-wrangler/api/internal/structs"
	"receipt-wrangler/api/internal/utils"
	"testing"
	"time"
)

// outOfRangeDecimals are the values every guarded field must refuse. Each one
// decodes in microseconds and takes minutes to rescale. Zero is included
// because a zero coefficient rescales just as slowly.
var outOfRangeDecimals = []string{"1e100000000", "1e-100000000", "0e100000000"}

// rangeCheckLimit is how long a rejection may take. A guarded value is refused
// in microseconds; an unguarded one runs for minutes.
const rangeCheckLimit = 5 * time.Second

func TestDecimalExponentInRange(t *testing.T) {
	tests := map[string]bool{
		"25.50":        true,
		"1e2":          true,
		"1e32":         true,
		"1e-32":        true,
		"0":            true,
		"1e33":         false,
		"1e-33":        false,
		"1e100000000":  false,
		"1e-100000000": false,
		"0e100000000":  false,
	}

	for value, want := range tests {
		t.Run(value, func(t *testing.T) {
			if got := DecimalExponentInRange(decimal.RequireFromString(value)); got != want {
				t.Errorf("DecimalExponentInRange(%s) = %v, want %v", value, got, want)
			}
		})
	}

	if !DecimalExponentInRange(decimal.Decimal{}) {
		t.Error("the zero Decimal must be in range")
	}
}

// rangeTestBody is a valid receipt body with an ordinary item, a linked item
// two levels deep, and a custom field value. Each of the four amounts is
// formatted verbatim, so a test can put an out-of-range value in one of them
// and keep the comparisons Validate makes on the others.
func rangeTestBody(amount, itemAmount, linkedAmount, currencyValue string) string {
	return fmt.Sprintf(`{
		"name": "R",
		"amount": %s,
		"date": "2026-09-01T00:00:00Z",
		"groupId": 1,
		"paidByUserId": 1,
		"status": "OPEN",
		"receiptItems": [{
			"name": "Item",
			"amount": %s,
			"status": "OPEN",
			"linkedItems": [{"name": "Linked", "amount": "1", "status": "OPEN",
				"linkedItems": [{"name": "Nested", "amount": %s, "status": "OPEN"}]}]
		}],
		"customFields": [{"customFieldId": 1, "currencyValue": %s}]
	}`, amount, itemAmount, linkedAmount, currencyValue)
}

// validateDecoded decodes body the way the handlers do, then validates it
// within rangeCheckLimit.
func validateDecoded(t *testing.T, body string) structs.ValidatorError {
	t.Helper()
	var command UpsertReceiptCommand
	if err := json.Unmarshal([]byte(body), &command); err != nil {
		t.Fatalf("decode: %v", err)
	}

	var vErr structs.ValidatorError
	utils.RequireFinishesWithin(t, rangeCheckLimit, func() {
		vErr = command.Validate(1, true)
	})
	return vErr
}

func TestUpsertReceiptCommand_Validate_RejectsOutOfRangeDecimals(t *testing.T) {
	// Each location's error key, and the body with value in that location.
	locations := map[string]func(value string) string{
		"amount": func(value string) string {
			return rangeTestBody(value, `"5"`, `"1"`, `"2"`)
		},
		"receiptItems.0.amount": func(value string) string {
			return rangeTestBody(`"5"`, value, `"1"`, `"2"`)
		},
		"receiptItems.0.linkedItems.0.linkedItems.0.amount": func(value string) string {
			return rangeTestBody(`"5"`, `"5"`, value, `"2"`)
		},
		"customFields.0.currencyValue": func(value string) string {
			return rangeTestBody(`"5"`, `"5"`, `"1"`, value)
		},
	}

	for key, body := range locations {
		for _, value := range outOfRangeDecimals {
			// A quoted string and a bare JSON number decode the same way.
			for _, encoded := range []string{`"` + value + `"`, value} {
				t.Run(key+"="+encoded, func(t *testing.T) {
					vErr := validateDecoded(t, body(encoded))
					if vErr.Errors[key] != decimalOutOfRangeMessage {
						t.Errorf("errors[%q] = %q, want %q (all errors %v)",
							key, vErr.Errors[key], decimalOutOfRangeMessage, vErr.Errors)
					}
				})
			}
		}
	}
}

func TestUpsertReceiptCommand_Validate_AcceptsExponentFormInRange(t *testing.T) {
	vErr := validateDecoded(t, rangeTestBody(`"1e2"`, `"1e1"`, `"1e-2"`, `1e2`))
	if len(vErr.Errors) != 0 {
		t.Errorf("unexpected errors: %v", vErr.Errors)
	}
}

// An out-of-range amount still leaves every other check running.
func TestUpsertReceiptCommand_Validate_RangeErrorKeepsOtherErrors(t *testing.T) {
	vErr := validateDecoded(t, `{"amount": "1e100000000", "receiptItems": [{"amount": "5"}]}`)

	for _, key := range []string{"amount", "name", "date", "groupId", "receiptItems.0.name"} {
		if _, ok := vErr.Errors[key]; !ok {
			t.Errorf("missing %q error (all errors %v)", key, vErr.Errors)
		}
	}
	if _, ok := vErr.Errors["receiptItems.0.amount"]; ok {
		t.Errorf("the item amount was compared with an out-of-range receipt amount: %v", vErr.Errors)
	}
}

// The AI response reader calls ValidateNumberRanges on a partial receipt, so it
// must report only ranges, never the fields Validate requires.
func TestUpsertReceiptCommand_ValidateNumberRanges_ReportsOnlyRanges(t *testing.T) {
	var command UpsertReceiptCommand
	if err := json.Unmarshal([]byte(`{"amount": "0e100000000"}`), &command); err != nil {
		t.Fatalf("decode: %v", err)
	}

	errors := command.ValidateNumberRanges().Errors
	if len(errors) != 1 || errors["amount"] != decimalOutOfRangeMessage {
		t.Errorf("errors = %v, want only an amount range error", errors)
	}

	if errors := (&UpsertReceiptCommand{}).ValidateNumberRanges().Errors; len(errors) != 0 {
		t.Errorf("an empty command has range errors: %v", errors)
	}
}

func TestUpsertCustomFieldValueCommand_Validate(t *testing.T) {
	inRange := decimal.RequireFromString("1e2")
	outOfRange := decimal.RequireFromString("1e-100000000")

	tests := map[string]struct {
		currencyValue *decimal.Decimal
		wantError     bool
	}{
		"no currency value":     {nil, false},
		"in range":              {&inRange, false},
		"exponent out of range": {&outOfRange, true},
	}

	for name, test := range tests {
		t.Run(name, func(t *testing.T) {
			command := UpsertCustomFieldValueCommand{CustomFieldId: 1, CurrencyValue: test.currencyValue}
			_, hasError := command.Validate().Errors["currencyValue"]
			if hasError != test.wantError {
				t.Errorf("currencyValue error = %v, want %v", hasError, test.wantError)
			}
		})
	}
}
