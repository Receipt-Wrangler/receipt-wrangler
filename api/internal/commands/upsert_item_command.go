package commands

import (
	"fmt"
	"github.com/shopspring/decimal"
	"receipt-wrangler/api/internal/models"
	"receipt-wrangler/api/internal/structs"
)

type UpsertItemCommand struct {
	Amount          decimal.Decimal         `json:"amount"`
	ChargedToUserId *uint                   `json:"chargedToUserId"`
	IsTaxed         bool                    `json:"isTaxed"`
	Name            string                  `json:"name"`
	ReceiptId       uint                    `json:"receiptId"`
	Status          models.ItemStatus       `json:"status"`
	Categories      []UpsertCategoryCommand `json:"categories"`
	Tags            []UpsertTagCommand      `json:"tags"`
	LinkedItems     []UpsertItemCommand     `json:"linkedItems"`
}

func (item *UpsertItemCommand) Validate(receiptAmount decimal.Decimal, isCreate bool) structs.ValidatorError {
	errors := make(map[string]string)
	vErr := structs.ValidatorError{}

	// Comparing rescales, so an out-of-range amount on either side is never
	// compared. UpsertReceiptCommand.ValidateNumberRanges reports it instead.
	if DecimalExponentInRange(item.Amount) && DecimalExponentInRange(receiptAmount) &&
		item.Amount.Abs().GreaterThan(receiptAmount.Abs()) {
		errors["amount"] = "Amount cannot be greater than receipt amount"
	}

	if len(item.Name) == 0 {
		errors["name"] = "Name is required"
	}

	if !isCreate {
		if item.ReceiptId == 0 {
			errors["receiptId"] = "Receipt Id is required"
		}
	}

	if len(item.Status) == 0 {
		errors["status"] = "Status is required"
	}

	vErr.Errors = errors
	return vErr
}

// addAmountRangeErrors records an out-of-range amount on this item and on its
// linked items, at any depth, under basePath (see MaxDecimalExponent).
func (item *UpsertItemCommand) addAmountRangeErrors(errors map[string]string, basePath string) {
	if !DecimalExponentInRange(item.Amount) {
		errors[basePath+".amount"] = decimalOutOfRangeMessage
	}

	for i := range item.LinkedItems {
		item.LinkedItems[i].addAmountRangeErrors(errors, basePath+".linkedItems."+fmt.Sprintf("%d", i))
	}
}
