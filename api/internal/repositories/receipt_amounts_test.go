package repositories

import (
	"context"
	"receipt-wrangler/api/internal/commands"
	"receipt-wrangler/api/internal/models"
	"receipt-wrangler/api/internal/utils"
	"testing"
	"time"

	"github.com/shopspring/decimal"
)

func mustDecimal(t *testing.T, value string) decimal.Decimal {
	t.Helper()
	parsed, err := decimal.NewFromString(value)
	if err != nil {
		t.Fatalf("parse %q: %v", value, err)
	}
	return parsed
}

func decimalPointer(t *testing.T, value string) *decimal.Decimal {
	t.Helper()
	parsed := mustDecimal(t, value)
	return &parsed
}

// amountsReceipt has a cent-bearing value in every money field the rule covers,
// plus a non-currency custom field value, which carries no CurrencyValue.
func amountsReceipt(t *testing.T) models.Receipt {
	text := "PO-12.34"
	return models.Receipt{
		Amount: mustDecimal(t, "1200.99"),
		ReceiptItems: []models.Item{
			{
				Amount: mustDecimal(t, "-10.50"),
				LinkedItems: []models.Item{
					{Amount: mustDecimal(t, "3.33")},
				},
			},
			{Amount: mustDecimal(t, "7")},
		},
		CustomFields: []models.CustomFieldValue{
			{CurrencyValue: decimalPointer(t, "45.67")},
			{StringValue: &text},
		},
	}
}

func assertDecimal(t *testing.T, label string, got decimal.Decimal, want string) {
	t.Helper()
	if !got.Equal(mustDecimal(t, want)) {
		t.Errorf("%s = %s, want %s", label, got.String(), want)
	}
}

func TestNormalizeReceiptAmounts_LeavesAmountsAloneWhenDecimalsAreShown(t *testing.T) {
	receipt := amountsReceipt(t)

	NormalizeReceiptAmounts(&receipt, false)

	assertDecimal(t, "receipt amount", receipt.Amount, "1200.99")
	assertDecimal(t, "item amount", receipt.ReceiptItems[0].Amount, "-10.50")
	assertDecimal(t, "linked item amount", receipt.ReceiptItems[0].LinkedItems[0].Amount, "3.33")
	assertDecimal(t, "currency value", *receipt.CustomFields[0].CurrencyValue, "45.67")
}

// Truncation toward zero, as the desktop input mask does: 1200.99 is 1200, and
// -10.50 is -10, not -11.
func TestNormalizeReceiptAmounts_TruncatesEveryAmountTowardZero(t *testing.T) {
	receipt := amountsReceipt(t)
	originalCurrencyValue := receipt.CustomFields[0].CurrencyValue

	NormalizeReceiptAmounts(&receipt, true)

	assertDecimal(t, "receipt amount", receipt.Amount, "1200")
	assertDecimal(t, "negative item amount", receipt.ReceiptItems[0].Amount, "-10")
	assertDecimal(t, "linked item amount", receipt.ReceiptItems[0].LinkedItems[0].Amount, "3")
	assertDecimal(t, "whole item amount", receipt.ReceiptItems[1].Amount, "7")
	assertDecimal(t, "currency value", *receipt.CustomFields[0].CurrencyValue, "45")
	if receipt.CustomFields[1].CurrencyValue != nil {
		t.Errorf("a non-currency value gained a currency value: %s", receipt.CustomFields[1].CurrencyValue)
	}
	if *receipt.CustomFields[1].StringValue != "PO-12.34" {
		t.Errorf("text value = %q, want it unchanged", *receipt.CustomFields[1].StringValue)
	}
	// The value is replaced, not written through the pointer the caller passed in,
	// so a decimal shared with another struct is never changed behind its back.
	assertDecimal(t, "the caller's original currency value", *originalCurrencyValue, "45.67")
}

func createWithCents(t *testing.T) models.Receipt {
	t.Helper()
	db := GetDB()
	customField := models.CustomField{Name: "Deposit", Type: models.CURRENCY}
	if err := db.Create(&customField).Error; err != nil {
		t.Fatalf("create custom field: %v", err)
	}

	command := commands.UpsertReceiptCommand{
		Name:         "Yen Receipt",
		Amount:       mustDecimal(t, "1200.33"),
		Date:         time.Now(),
		PaidByUserID: 1,
		Status:       models.OPEN,
		GroupId:      1,
		Items: []commands.UpsertItemCommand{
			{
				Name:            "Item",
				Amount:          mustDecimal(t, "600.75"),
				ChargedToUserId: uintPtr(2),
				Status:          models.ITEM_OPEN,
				LinkedItems: []commands.UpsertItemCommand{
					{
						Name:            "Linked Item",
						Amount:          mustDecimal(t, "100.50"),
						ChargedToUserId: uintPtr(1),
						Status:          models.ITEM_OPEN,
					},
				},
			},
		},
		CustomFields: []commands.UpsertCustomFieldValueCommand{
			{CustomFieldId: customField.ID, CurrencyValue: decimalPointer(t, "45.67")},
		},
	}

	created, err := NewReceiptRepository(nil).CreateReceipt(command, 1, true)
	if err != nil {
		t.Fatalf("CreateReceipt: %v", err)
	}
	return created
}

// storedAmounts reads the receipt back from the database, so a value that was
// only truncated in memory, after the write, fails here.
func storedAmounts(t *testing.T, id uint) models.Receipt {
	t.Helper()
	stored, err := NewReceiptRepository(nil).GetFullyLoadedReceiptById(utils.UintToString(id))
	if err != nil {
		t.Fatalf("GetFullyLoadedReceiptById: %v", err)
	}
	if len(stored.ReceiptItems) != 1 || len(stored.ReceiptItems[0].LinkedItems) != 1 || len(stored.CustomFields) != 1 {
		t.Fatalf("stored receipt has %d items and %d custom fields, want 1 item with 1 linked item and 1 custom field",
			len(stored.ReceiptItems), len(stored.CustomFields))
	}
	return stored
}

func assertStoredAmounts(t *testing.T, stored models.Receipt, receipt, item, linkedItem, currency string) {
	t.Helper()
	assertDecimal(t, "stored receipt amount", stored.Amount, receipt)
	assertDecimal(t, "stored item amount", stored.ReceiptItems[0].Amount, item)
	assertDecimal(t, "stored linked item amount", stored.ReceiptItems[0].LinkedItems[0].Amount, linkedItem)
	if stored.CustomFields[0].CurrencyValue == nil {
		t.Fatalf("stored currency value is nil")
	}
	assertDecimal(t, "stored currency value", *stored.CustomFields[0].CurrencyValue, currency)
}

func TestCreateReceipt_StoresWholeNumbersWhenDecimalsAreHidden(t *testing.T) {
	defer teardownReceiptTest()
	setupReceiptTest()
	if err := SetCurrencyHideDecimalPlacesForTests(true); err != nil {
		t.Fatalf("turn on Hide Decimal Places: %v", err)
	}

	created := createWithCents(t)

	assertStoredAmounts(t, storedAmounts(t, created.ID), "1200", "600", "100", "45")
}

func TestCreateReceipt_StoresCentsWhenDecimalsAreShown(t *testing.T) {
	defer teardownReceiptTest()
	setupReceiptTest()

	created := createWithCents(t)

	assertStoredAmounts(t, storedAmounts(t, created.ID), "1200.33", "600.75", "100.50", "45.67")
}

// A receipt saved with cents before the setting was turned on loses them on its
// next save, whatever that save changes.
func TestUpdateReceipt_StoresWholeNumbersWhenDecimalsAreHidden(t *testing.T) {
	defer teardownReceiptTest()
	setupReceiptTest()
	created := createWithCents(t)
	if err := SetCurrencyHideDecimalPlacesForTests(true); err != nil {
		t.Fatalf("turn on Hide Decimal Places: %v", err)
	}

	command := commands.UpsertReceiptCommand{
		Name:         "Renamed",
		Amount:       mustDecimal(t, "1500.80"),
		Date:         created.Date,
		PaidByUserID: 1,
		Status:       models.OPEN,
		GroupId:      1,
		Items: []commands.UpsertItemCommand{
			{
				Name:            "Item",
				Amount:          mustDecimal(t, "700.25"),
				ChargedToUserId: uintPtr(2),
				ReceiptId:       created.ID,
				Status:          models.ITEM_OPEN,
				LinkedItems: []commands.UpsertItemCommand{
					{
						Name:            "Linked Item",
						Amount:          mustDecimal(t, "200.99"),
						ChargedToUserId: uintPtr(1),
						ReceiptId:       created.ID,
						Status:          models.ITEM_OPEN,
					},
				},
			},
		},
		CustomFields: []commands.UpsertCustomFieldValueCommand{
			{CustomFieldId: created.CustomFields[0].CustomFieldId, CurrencyValue: decimalPointer(t, "55.55")},
		},
	}

	_, err := NewReceiptRepository(nil).UpdateReceipt(utils.UintToString(created.ID), command, 1)
	if err != nil {
		t.Fatalf("UpdateReceipt: %v", err)
	}

	assertStoredAmounts(t, storedAmounts(t, created.ID), "1500", "700", "200", "55")
}

// A settings read that fails stores amounts as sent: an outage must never
// change data. A canceled context makes the read fail without touching the
// stored setting, which is on.
func TestCurrencyHidesDecimalPlaces_FailsOpenWhenTheSettingsCannotBeRead(t *testing.T) {
	defer teardownReceiptTest()
	if err := SetCurrencyHideDecimalPlacesForTests(true); err != nil {
		t.Fatalf("turn on Hide Decimal Places: %v", err)
	}
	if !CurrencyHidesDecimalPlaces(GetDB()) {
		t.Fatal("expected the setting to read as on")
	}

	canceled, cancel := context.WithCancel(context.Background())
	cancel()
	if CurrencyHidesDecimalPlaces(GetDB().WithContext(canceled)) {
		t.Error("a failed settings read reported whole numbers; want amounts stored as sent")
	}
}
