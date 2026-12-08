package commands

import (
	"database/sql/driver"
	"encoding/json"
	"errors"
	"net/http"
	"receipt-wrangler/api/internal/structs"
	"receipt-wrangler/api/internal/utils"
)

type SortDirection string

const (
	ASCENDING  SortDirection = "asc"
	DESCENDING SortDirection = "desc"
	DEFAULT    SortDirection = ""
)

func GetValidSortDirections() []any {
	return []any{ASCENDING, DESCENDING, DEFAULT}
}

// IsValidSortDirection reports whether sortDirection is one a query may be
// ordered by. Callers that build an ORDER BY clause must check this before
// putting the direction into SQL - it is concatenated, not bound.
func IsValidSortDirection(sortDirection SortDirection) bool {
	return utils.Contains(GetValidSortDirections(), sortDirection)
}

func (sortDirection *SortDirection) Scan(value string) error {
	*sortDirection = SortDirection(value)
	return nil
}

func (sortDirection SortDirection) Value() (driver.Value, error) {
	if sortDirection != ASCENDING && sortDirection != DESCENDING && sortDirection != DEFAULT {
		return nil, errors.New("invalid sortDirection")
	}
	return string(sortDirection), nil
}

type PagedRequestCommand struct {
	Page          int           `json:"page"`
	PageSize      int           `json:"pageSize"`
	OrderBy       string        `json:"orderBy"`
	SortDirection SortDirection `json:"sortDirection"`
}

func (command *PagedRequestCommand) LoadDataFromRequest(w http.ResponseWriter, r *http.Request) error {
	pagedRequestCommand := PagedRequestCommand{}

	bytes, err := utils.GetBodyData(w, r)
	if err != nil {
		return err
	}

	err = json.Unmarshal(bytes, &pagedRequestCommand)
	if err != nil {
		return err
	}

	command.Page = pagedRequestCommand.Page
	command.PageSize = pagedRequestCommand.PageSize
	command.OrderBy = pagedRequestCommand.OrderBy
	command.SortDirection = pagedRequestCommand.SortDirection

	return nil
}

func (command *PagedRequestCommand) Validate() structs.ValidatorError {
	vErr := structs.ValidatorError{}
	errorMap := make(map[string]string)

	if command.Page < 1 {
		errorMap["page"] = "Page must be greater than or equal to 0"
	}

	if command.PageSize < 1 && command.PageSize != -1 {
		errorMap["pageSize"] = "PageSize must be greater than or equal to 1, or -1 for no limit"
	}

	if command.SortDirection != ASCENDING && command.SortDirection != DESCENDING && command.SortDirection != DEFAULT {
		errorMap["sortDirection"] = "Invalid sort direction"
	}

	vErr.Errors = errorMap
	return vErr
}

type ReceiptPagedRequestCommand struct {
	PagedRequestCommand
	Filter       ReceiptPagedRequestFilter `json:"filter"`
	FullReceipts bool                      `json:"fullReceipts"`
}

func (command *ReceiptPagedRequestCommand) LoadDataFromRequest(w http.ResponseWriter, r *http.Request) error {
	bytes, err := utils.GetBodyData(w, r)
	if err != nil {
		return err
	}

	err = json.Unmarshal(bytes, &command)
	if err != nil {
		return err
	}

	initReceiptFilterValues(&command.Filter)
	return nil
}

// initReceiptFilterValues seeds the non-nil defaults the receipt query and
// grant-narrowing rely on. Every command that carries a ReceiptPagedRequestFilter
// (paged receipts, pie chart, reports) runs it so the three paths stay in sync.
// Defaulting a field whose operation is unset is a query no-op (buildFilterQuery
// falls through on an empty operation, and the slice/name branches skip empties).
func initReceiptFilterValues(filter *ReceiptPagedRequestFilter) {
	if filter.Amount.Value == nil || filter.Amount.Value == "" {
		filter.Amount.Value = float64(0)
	}
	for _, field := range []*PagedRequestField{
		&filter.PaidBy, &filter.Categories, &filter.Tags, &filter.Status, &filter.Group,
	} {
		if field.Value == nil || field.Value == "" {
			field.Value = make([]interface{}, 0)
		}
	}
	for _, field := range []*PagedRequestField{
		&filter.Date, &filter.ResolvedDate, &filter.CreatedAt, &filter.Name,
	} {
		if field.Value == nil {
			field.Value = ""
		}
	}
}

type ReceiptPagedRequestFilter struct {
	Date         PagedRequestField `json:"date"`
	Amount       PagedRequestField `json:"amount"`
	Name         PagedRequestField `json:"name"`
	PaidBy       PagedRequestField `json:"paidBy"`
	Categories   PagedRequestField `json:"categories"`
	Tags         PagedRequestField `json:"tags"`
	Status       PagedRequestField `json:"status"`
	Group        PagedRequestField `json:"group"`
	ResolvedDate PagedRequestField `json:"resolvedDate"`
	CreatedAt    PagedRequestField `json:"createdAt"`
	// CustomFields are AND-ed conditions on a receipt's custom field values.
	// omitempty keeps an empty list off the wire: report templates store this
	// struct verbatim and serve it back to the generated Dart client, which has
	// no null guard. See ReceiptCustomFieldFilter.
	CustomFields []ReceiptCustomFieldFilter `json:"customFields,omitempty"`
}

// ReceiptCustomFieldFilter is one condition on a custom field's value. Which
// operations and value shapes are allowed depends on the field's type, so it is
// validated against the stored field (repositories.ParseCustomFieldFilter), never
// on its own. Using one requires app.custom-fields.read.
type ReceiptCustomFieldFilter struct {
	CustomFieldId uint            `json:"customFieldId"`
	Operation     FilterOperation `json:"operation"`
	Value         interface{}     `json:"value,omitempty"`
}

// The ReceiptPagedRequestFilter keys that hold a receipt date. A report period
// names one of these to say which date it covers.
const (
	ReceiptFilterKeyDate         = "date"
	ReceiptFilterKeyResolvedDate = "resolvedDate"
	ReceiptFilterKeyCreatedAt    = "createdAt"
)

// ReceiptDateFilterKeys lists the date keys in the order the desktop offers them
// (RECEIPT_DATE_FILTER_FIELDS in desktop/src/constants/receipt-filter-fields.constant.ts),
// which the receipts quick date filter and the Report Builder's period picker share.
// Adding a key there means adding it here and to DateFilterField.
func ReceiptDateFilterKeys() []string {
	return []string{ReceiptFilterKeyDate, ReceiptFilterKeyResolvedDate, ReceiptFilterKeyCreatedAt}
}

// DateFilterField returns the filter slot a receipt date key names, or nil when
// the key names no date slot.
func (filter *ReceiptPagedRequestFilter) DateFilterField(key string) *PagedRequestField {
	switch key {
	case ReceiptFilterKeyDate:
		return &filter.Date
	case ReceiptFilterKeyResolvedDate:
		return &filter.ResolvedDate
	case ReceiptFilterKeyCreatedAt:
		return &filter.CreatedAt
	default:
		return nil
	}
}

// IsReceiptDateFilterKey reports whether key names a receipt date slot.
func IsReceiptDateFilterKey(key string) bool {
	return (&ReceiptPagedRequestFilter{}).DateFilterField(key) != nil
}

type PagedRequestField struct {
	Operation FilterOperation `json:"operation"`
	Value     interface{}     `json:"value"`
}

type FilterOperation string

const (
	CONTAINS             FilterOperation = "CONTAINS"
	EQUALS               FilterOperation = "EQUALS"
	GREATER_THAN         FilterOperation = "GREATER_THAN"
	LESS_THAN            FilterOperation = "LESS_THAN"
	BETWEEN              FilterOperation = "BETWEEN"
	WITHIN_CURRENT_MONTH FilterOperation = "WITHIN_CURRENT_MONTH"
)

// IsKnownFilterOperation reports whether operation is one of the operations
// above. The empty operation, which the existing filter fields read as "no
// filter", is not one.
func IsKnownFilterOperation(operation FilterOperation) bool {
	switch operation {
	case CONTAINS, EQUALS, GREATER_THAN, LESS_THAN, BETWEEN, WITHIN_CURRENT_MONTH:
		return true
	default:
		return false
	}
}

func (self *FilterOperation) Scan(value string) error {
	*self = FilterOperation(value)
	return nil
}

func (self FilterOperation) Value() (driver.Value, error) {
	return string(self), nil
}
