package handlers

import (
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"receipt-wrangler/api/internal/models"
	"receipt-wrangler/api/internal/permissions"
	"receipt-wrangler/api/internal/repositories"
	"receipt-wrangler/api/internal/utils"
	"testing"
	"time"

	"github.com/shopspring/decimal"
)

// Each request route that decodes a decimal must refuse an out-of-range
// exponent before anything rescales it (see commands.MaxDecimalExponent). Each
// value below decodes in microseconds and takes minutes to rescale, so without
// the guard these tests time out rather than fail.
var outOfRangeAmounts = []string{"1e100000000", "1e-100000000", "0e100000000"}

// answerWithin serves a request, failing the test if it has not answered within
// a few seconds: a guarded value is refused in microseconds.
func answerWithin(t *testing.T, serve func() *httptest.ResponseRecorder) *httptest.ResponseRecorder {
	t.Helper()
	var w *httptest.ResponseRecorder
	utils.RequireFinishesWithin(t, 5*time.Second, func() { w = serve() })
	return w
}

func decodeReceipt(t *testing.T, w *httptest.ResponseRecorder) models.Receipt {
	t.Helper()
	var receipt models.Receipt
	if err := json.Unmarshal(w.Body.Bytes(), &receipt); err != nil {
		t.Fatalf("unmarshal %q: %v", w.Body.String(), err)
	}
	return receipt
}

func assertAmount(t *testing.T, got decimal.Decimal, want string) {
	t.Helper()
	if !got.Equal(decimal.RequireFromString(want)) {
		t.Errorf("amount = %s, want %s", got, want)
	}
}

// ---------- POST /receipt/ (JSON) ----------

func TestCreateReceipt_OutOfRangeAmountRejectedFast(t *testing.T) {
	defer repositories.TruncateTestDb()
	userId, groupId := seedRequirementGroup(t, "range-json", false, false)

	for _, amount := range outOfRangeAmounts {
		t.Run(amount, func(t *testing.T) {
			w := answerWithin(t, func() *httptest.ResponseRecorder {
				w, r := createReceiptRequest(userId, receiptJsonWithAmount(groupId, userId, amount, ""))
				CreateReceipt(w, r)
				return w
			})
			// The JSON create answers every validation failure with 500.
			assertValidatorKeyWithStatus(t, w, http.StatusInternalServerError, "amount")
		})
	}
	assertNothingWritten(t, groupId)

	w := answerWithin(t, func() *httptest.ResponseRecorder {
		w, r := createReceiptRequest(userId, receiptJsonWithAmount(groupId, userId, "1e2", ""))
		CreateReceipt(w, r)
		return w
	})
	if w.Result().StatusCode != http.StatusOK {
		t.Fatalf("1e2: status = %d, want 200 (body %s)", w.Result().StatusCode, w.Body.String())
	}
	assertAmount(t, decodeReceipt(t, w).Amount, "100")
}

// ---------- POST /receipt/withFiles ----------

func TestCreateReceiptWithFiles_OutOfRangeAmountRejectedFast(t *testing.T) {
	defer repositories.TruncateTestDb()
	userId, groupId := seedRequirementGroup(t, "range-files", false, false)

	for _, amount := range outOfRangeAmounts {
		t.Run(amount, func(t *testing.T) {
			w := answerWithin(t, func() *httptest.ResponseRecorder {
				return createWithFilesRequest(t, userId, receiptJsonWithAmount(groupId, userId, amount, ""), false)
			})
			assertValidatorKey(t, w, "amount")
		})
	}
	assertNothingWritten(t, groupId)

	w := answerWithin(t, func() *httptest.ResponseRecorder {
		return createWithFilesRequest(t, userId, receiptJsonWithAmount(groupId, userId, "1e2", ""), false)
	})
	if w.Result().StatusCode != http.StatusOK {
		t.Fatalf("1e2: status = %d, want 200 (body %s)", w.Result().StatusCode, w.Body.String())
	}
	assertAmount(t, decodeReceipt(t, w).Amount, "100")
}

// ---------- PUT /receipt/{id} ----------

func TestUpdateReceipt_OutOfRangeAmountRejectedFast(t *testing.T) {
	defer repositories.TruncateTestDb()
	userId, groupId := seedGroupWithRole(t, "range-update",
		[]string{permissions.GroupReceiptsRead, permissions.GroupReceiptsUpdate})
	receiptId := seedReceipt(t, groupId, userId, 0)

	update := func(t *testing.T, amount string) *httptest.ResponseRecorder {
		return answerWithin(t, func() *httptest.ResponseRecorder {
			w, r := updateReceiptRequest(receiptId, userId, receiptJsonWithAmount(groupId, userId, amount, ""))
			UpdateReceipt(w, r)
			return w
		})
	}
	storedAmount := func() decimal.Decimal {
		var receipt models.Receipt
		if err := repositories.GetDB().First(&receipt, receiptId).Error; err != nil {
			t.Fatalf("load receipt: %v", err)
		}
		return receipt.Amount
	}

	for _, amount := range outOfRangeAmounts {
		t.Run(amount, func(t *testing.T) {
			// The update answers every validation failure with 500.
			assertValidatorKeyWithStatus(t, update(t, amount), http.StatusInternalServerError, "amount")
		})
	}
	assertAmount(t, storedAmount(), "5")

	if w := update(t, "1e2"); w.Result().StatusCode != http.StatusOK {
		t.Fatalf("1e2: status = %d, want 200 (body %s)", w.Result().StatusCode, w.Body.String())
	}
	assertAmount(t, storedAmount(), "100")
}

// ---------- Custom field currency value and item amount ----------

// A CURRENCY custom field's value and an item's amount ride inside the receipt
// body, so they are checked on every route above; withFiles stands in for all
// three here.
func TestCreateReceiptWithFiles_OutOfRangeCurrencyValueAndItemAmountRejectedFast(t *testing.T) {
	defer repositories.TruncateTestDb()
	userId, groupId := seedRequirementGroup(t, "range-nested", false, false)
	grantAppPerms(t, userId, permissions.AppCustomFieldsRead)
	field := models.CustomField{Name: "Total", Type: models.CURRENCY}
	if err := repositories.GetDB().Create(&field).Error; err != nil {
		t.Fatalf("seed custom field: %v", err)
	}

	customFieldWith := func(value string) string {
		return fmt.Sprintf(`,"customFields":[{"customFieldId":%d,"currencyValue":%q}]`, field.ID, value)
	}
	itemWith := func(amount string) string {
		return fmt.Sprintf(`,"receiptItems":[{"name":"Item","amount":%q,"status":"OPEN"}]`, amount)
	}

	locations := map[string]func(value string) string{
		"customFields.0.currencyValue": customFieldWith,
		"receiptItems.0.amount":        itemWith,
	}
	for key, extra := range locations {
		for _, value := range outOfRangeAmounts {
			t.Run(key+"="+value, func(t *testing.T) {
				w := answerWithin(t, func() *httptest.ResponseRecorder {
					return createWithFilesRequest(t, userId, receiptJsonWith(groupId, userId, extra(value)), false)
				})
				assertValidatorKey(t, w, key)
			})
		}
	}
	assertNothingWritten(t, groupId)

	w := answerWithin(t, func() *httptest.ResponseRecorder {
		return createWithFilesRequest(t, userId, receiptJsonWith(groupId, userId, customFieldWith("1e2")), false)
	})
	if w.Result().StatusCode != http.StatusOK {
		t.Fatalf("1e2: status = %d, want 200 (body %s)", w.Result().StatusCode, w.Body.String())
	}
	created := decodeReceipt(t, w)
	if len(created.CustomFields) != 1 || created.CustomFields[0].CurrencyValue == nil {
		t.Fatalf("custom fields = %+v, want one currency value", created.CustomFields)
	}
	assertAmount(t, *created.CustomFields[0].CurrencyValue, "100")
}
