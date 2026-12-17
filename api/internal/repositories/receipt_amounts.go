package repositories

import (
	"receipt-wrangler/api/internal/logging"
	"receipt-wrangler/api/internal/models"

	"gorm.io/gorm"
)

// CurrencyHidesDecimalPlaces reports whether the Hide Decimal Places currency
// setting is on, read through tx so a write inside a transaction never opens a
// second connection for it. The setting is for currencies with no minor unit,
// such as the yen, so while it is on every amount is a whole number.
//
// It fails open: if the settings cannot be read, amounts are stored as sent,
// because a settings outage must never change data.
func CurrencyHidesDecimalPlaces(tx *gorm.DB) bool {
	settings, err := NewSystemSettingsRepository(tx).GetSystemSettings()
	if err != nil {
		logging.LogStd(logging.LOG_LEVEL_ERROR, "Could not read the currency settings, storing amounts as sent: "+err.Error())
		return false
	}

	return settings.CurrencyHideDecimalPlaces
}

// NormalizeReceiptAmounts truncates every money value on a receipt to a whole
// number when wholeNumbers is true: the receipt's amount, each item's and linked
// item's amount, and each CURRENCY custom field value. It truncates toward zero
// (1200.99 becomes 1200, -10.5 becomes -10), as the clients' whole-number amount
// inputs do. Truncating never increases a value, so an item that fit within the
// receipt's amount still does.
func NormalizeReceiptAmounts(receipt *models.Receipt, wholeNumbers bool) {
	if !wholeNumbers {
		return
	}

	receipt.Amount = receipt.Amount.Truncate(0)

	for itemIndex := range receipt.ReceiptItems {
		item := &receipt.ReceiptItems[itemIndex]
		item.Amount = item.Amount.Truncate(0)

		for linkedIndex := range item.LinkedItems {
			linkedItem := &item.LinkedItems[linkedIndex]
			linkedItem.Amount = linkedItem.Amount.Truncate(0)
		}
	}

	for index := range receipt.CustomFields {
		currencyValue := receipt.CustomFields[index].CurrencyValue
		if currencyValue == nil {
			continue
		}

		truncated := currencyValue.Truncate(0)
		receipt.CustomFields[index].CurrencyValue = &truncated
	}
}
