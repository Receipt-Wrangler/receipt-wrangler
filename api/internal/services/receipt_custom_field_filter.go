package services

import (
	"errors"
	"fmt"
	"receipt-wrangler/api/internal/commands"
	"receipt-wrangler/api/internal/models"
	"receipt-wrangler/api/internal/permissions"
	"receipt-wrangler/api/internal/repositories"
	"receipt-wrangler/api/internal/structs"
)

// ErrCustomFieldFilterForbidden is returned when a receipt filter carries
// custom field conditions and the caller lacks app.custom-fields.read. The
// handler maps it to a 403; it is a sentinel so a genuine failure is never
// mistaken for a denial.
var ErrCustomFieldFilterForbidden = errors.New("no permission to filter by custom fields")

// MaxReceiptCustomFieldFilters caps how many custom field conditions one filter
// may carry. Each is a correlated subquery per candidate receipt, so the cap
// bounds the query's cost; a filter holds at most one condition per field.
const MaxReceiptCustomFieldFilters = 50

// receiptCustomFieldFiltersKey is the validation error key of the custom field
// conditions, relative to the request body. Every route that carries the shared
// receipt filter nests it under "filter".
const receiptCustomFieldFiltersKey = "filter.customFields"

// ValidateReceiptCustomFieldFilters authorizes and validates a receipt filter's
// custom field conditions. Every handler that accepts a ReceiptPagedRequestFilter
// calls it before querying. In order:
//
//  1. No conditions: nothing to check, whatever the caller's permissions.
//  2. app.custom-fields.read, else ErrCustomFieldFilterForbidden. This runs
//     before any validation so a caller without it learns nothing from the
//     errors about which fields or options exist.
//  3. The checks that do not need the field: the count, a zero id, a field
//     named twice.
//  4. Each condition against its stored field (repositories.ParseCustomFieldFilter).
//     A field that does not exist is not an error - it matches nothing, so a
//     saved filter naming a deleted field still loads - but its operation must
//     still be a known one.
//
// The returned ValidatorError is keyed filter.customFields[.<i>.<part>]; an
// empty one means the filter is valid.
func ValidateReceiptCustomFieldFilters(
	userId uint,
	filter commands.ReceiptPagedRequestFilter,
) (structs.ValidatorError, error) {
	vErr := structs.ValidatorError{Errors: map[string]string{}}
	filters := filter.CustomFields
	if len(filters) == 0 {
		return vErr, nil
	}

	canRead, err := NewPermissionService(nil).HasAppPermissions(userId, permissions.AppCustomFieldsRead)
	if err != nil {
		return vErr, err
	}
	if !canRead {
		return vErr, ErrCustomFieldFilterForbidden
	}

	if len(filters) > MaxReceiptCustomFieldFilters {
		vErr.Errors[receiptCustomFieldFiltersKey] = fmt.Sprintf(
			"At most %d custom fields may be filtered on", MaxReceiptCustomFieldFilters)
		return vErr, nil
	}

	ids := make([]uint, 0, len(filters))
	seen := make(map[uint]struct{}, len(filters))
	for i, customFieldFilter := range filters {
		key := receiptCustomFieldFilterKey(i, "customFieldId")
		if customFieldFilter.CustomFieldId == 0 {
			vErr.Errors[key] = "Custom field is required"
			continue
		}
		if _, duplicate := seen[customFieldFilter.CustomFieldId]; duplicate {
			vErr.Errors[key] = "Custom field may only be filtered on once"
			continue
		}
		seen[customFieldFilter.CustomFieldId] = struct{}{}
		ids = append(ids, customFieldFilter.CustomFieldId)
	}

	customFields, err := repositories.NewCustomFieldRepository(nil).GetCustomFieldsByIdsWithOptions(ids)
	if err != nil {
		return vErr, err
	}
	customFieldsById := make(map[uint]models.CustomField, len(customFields))
	for _, customField := range customFields {
		customFieldsById[customField.ID] = customField
	}

	for i, customFieldFilter := range filters {
		if _, invalidId := vErr.Errors[receiptCustomFieldFilterKey(i, "customFieldId")]; invalidId {
			continue
		}

		customField, exists := customFieldsById[customFieldFilter.CustomFieldId]
		if !exists {
			if !commands.IsKnownFilterOperation(customFieldFilter.Operation) {
				vErr.Errors[receiptCustomFieldFilterKey(i, repositories.CustomFieldFilterKeyOperation)] =
					"Operation is not supported"
			}
			continue
		}

		_, parseErr := repositories.ParseCustomFieldFilter(customField, customFieldFilter)
		if parseErr != nil {
			vErr.Errors[receiptCustomFieldFilterKey(i, parseErr.Key)] = parseErr.Message
		}
	}

	return vErr, nil
}

func receiptCustomFieldFilterKey(index int, part string) string {
	return fmt.Sprintf("%s.%d.%s", receiptCustomFieldFiltersKey, index, part)
}
