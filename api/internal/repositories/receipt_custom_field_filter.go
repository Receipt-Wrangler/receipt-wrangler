package repositories

import (
	"fmt"
	"math"
	"receipt-wrangler/api/internal/commands"
	"receipt-wrangler/api/internal/models"
	"slices"
	"strings"
	"time"
	"unicode/utf8"

	"github.com/shopspring/decimal"
	"gorm.io/gorm"
)

// The limits a custom field filter value is held to. Each keeps the value inside
// what the DECIMAL(20,6) it is compared as can hold without rounding.
const (
	// maxCustomFieldFilterTextLength caps a TEXT search term, in characters.
	maxCustomFieldFilterTextLength = 255
	// maxCustomFieldFilterCurrencyPlaces matches the DECIMAL(20,6) a CURRENCY
	// value is compared as. SQLite would compare an unrounded value while MySQL
	// and Postgres round it, so a seventh place is rejected rather than rounded.
	maxCustomFieldFilterCurrencyPlaces = 6
	// maxCustomFieldFilterCurrencyExponent bounds a CURRENCY value's positive
	// exponent. decimal.NewFromString accepts exponent form, and comparing
	// "1e1000000000" with anything builds a power of ten that many digits long.
	// It is checked before any comparison, and is far past what the magnitude
	// bound admits. The negative side is bounded by the value's own digits
	// instead (see parseCustomFieldFilterAmount), because NewFromString keeps
	// trailing zeros: "1." and 33 zeros has exponent -33 and is 1.
	maxCustomFieldFilterCurrencyExponent = 32
)

// maxCustomFieldFilterCurrency is the exclusive bound on a CURRENCY value's
// magnitude: DECIMAL(20,6) holds 14 integer digits.
var maxCustomFieldFilterCurrency = decimal.New(1, 14)

// customFieldFilterOperations lists, per custom field type, the operations a
// filter on it may use. Anything else is rejected, so the SQL builder only ever
// sees a (type, operation) pair it has a literal predicate for.
var customFieldFilterOperations = map[models.CustomFieldType][]commands.FilterOperation{
	models.TEXT:     {commands.CONTAINS, commands.EQUALS},
	models.SELECT:   {commands.CONTAINS},
	models.CURRENCY: {commands.EQUALS, commands.GREATER_THAN, commands.LESS_THAN, commands.BETWEEN},
	models.DATE: {
		commands.EQUALS, commands.GREATER_THAN, commands.LESS_THAN, commands.BETWEEN, commands.WITHIN_CURRENT_MONTH,
	},
	models.BOOLEAN: {commands.EQUALS},
}

// The keys a CustomFieldFilterError names, relative to its filter entry.
const (
	CustomFieldFilterKeyOperation = "operation"
	CustomFieldFilterKeyValue     = "value"
)

// CustomFieldFilterError says which part of a custom field filter is invalid
// and why. Key is CustomFieldFilterKeyOperation or CustomFieldFilterKeyValue.
type CustomFieldFilterError struct {
	Key     string
	Message string
}

func (err *CustomFieldFilterError) Error() string {
	return err.Key + ": " + err.Message
}

// ParsedCustomFieldFilter is a ReceiptCustomFieldFilter checked against its
// field and reduced to typed values. Only the fields for its type are set.
type ParsedCustomFieldFilter struct {
	CustomFieldId uint
	Type          models.CustomFieldType
	Operation     commands.FilterOperation
	// Text is the TEXT search term.
	Text string
	// Bool is the BOOLEAN value.
	Bool bool
	// OptionIds are the SELECT option ids, deduplicated, each one of the field's.
	OptionIds []uint
	// Amounts holds one CURRENCY value, or two for BETWEEN (low, high).
	Amounts []decimal.Decimal
	// Days holds canonical "yyyy-MM-dd" calendar days: one, two for BETWEEN
	// (start, end), or none for WITHIN_CURRENT_MONTH.
	Days []string
}

// DayValue returns Days in the form BuildDayFilterQuery reads: a string, a
// []interface{} of two for BETWEEN, or nil for WITHIN_CURRENT_MONTH. The shapes
// matter: BuildDayFilterQuery adds no predicate at all for a value it cannot
// read, which inside a custom field condition would mean "has any value".
func (filter ParsedCustomFieldFilter) DayValue() interface{} {
	switch len(filter.Days) {
	case 1:
		return filter.Days[0]
	case 2:
		return []interface{}{filter.Days[0], filter.Days[1]}
	default:
		return nil
	}
}

// ParseCustomFieldFilter checks a custom field filter against the stored field
// it names and returns its typed values. field must be loaded with its Options
// for a SELECT, since each requested option must be one of them.
//
// It is the one place that decides what a custom field filter may say: both the
// request validator and the SQL builder call it, so a filter the validator
// accepts is exactly one the builder can express. Every unwrap is comma-ok, so a
// wrong-typed value is an error and never a panic.
func ParseCustomFieldFilter(
	field models.CustomField,
	filter commands.ReceiptCustomFieldFilter,
) (ParsedCustomFieldFilter, *CustomFieldFilterError) {
	parsed := ParsedCustomFieldFilter{
		CustomFieldId: field.ID,
		Type:          field.Type,
		Operation:     filter.Operation,
	}

	allowed, ok := customFieldFilterOperations[field.Type]
	if !ok {
		return parsed, customFieldOperationError(fmt.Sprintf("Custom fields of type %q cannot be filtered on", field.Type))
	}
	if !slices.Contains(allowed, filter.Operation) {
		return parsed, customFieldOperationError(fmt.Sprintf(
			"Operation %q is not supported for %s custom fields", filter.Operation, field.Type))
	}

	var err *CustomFieldFilterError
	switch field.Type {
	case models.TEXT:
		parsed.Text, err = parseCustomFieldFilterText(filter.Value)
	case models.BOOLEAN:
		parsed.Bool, err = parseCustomFieldFilterBool(filter.Value)
	case models.SELECT:
		parsed.OptionIds, err = parseCustomFieldFilterOptions(field, filter.Value)
	case models.CURRENCY:
		parsed.Amounts, err = parseCustomFieldFilterAmounts(filter.Operation, filter.Value)
	case models.DATE:
		parsed.Days, err = parseCustomFieldFilterDays(filter.Operation, filter.Value)
	}

	return parsed, err
}

func parseCustomFieldFilterText(value interface{}) (string, *CustomFieldFilterError) {
	text, ok := value.(string)
	if !ok {
		return "", customFieldValueError("Value must be text")
	}
	if len(text) == 0 {
		return "", customFieldValueError("Value is required")
	}
	if utf8.RuneCountInString(text) > maxCustomFieldFilterTextLength {
		return "", customFieldValueError(fmt.Sprintf("Value must be at most %d characters", maxCustomFieldFilterTextLength))
	}
	return text, nil
}

func parseCustomFieldFilterBool(value interface{}) (bool, *CustomFieldFilterError) {
	boolean, ok := value.(bool)
	if !ok {
		return false, customFieldValueError("Value must be true or false")
	}
	return boolean, nil
}

// parseCustomFieldFilterOptions reads a SELECT filter's option ids. An id must
// be a whole positive JSON number that fits a uint on every build, and one of
// the field's own options.
//
// utils.FilterValueToUint is deliberately not used: it truncates 1.5 to 1 and
// wraps -1 to a huge id, and an id here is checked against real options, so a
// value that silently became a different id would be worse than an error.
func parseCustomFieldFilterOptions(field models.CustomField, value interface{}) ([]uint, *CustomFieldFilterError) {
	values, ok := value.([]interface{})
	if !ok || len(values) == 0 {
		return nil, customFieldValueError("Value must be a list of at least one option")
	}

	options := make(map[uint]struct{}, len(field.Options))
	for _, option := range field.Options {
		options[option.ID] = struct{}{}
	}

	optionIds := make([]uint, 0, len(values))
	seen := make(map[uint]struct{}, len(values))
	for _, raw := range values {
		number, ok := raw.(float64)
		if !ok || number != math.Trunc(number) || number < 1 || number > math.MaxUint32 {
			return nil, customFieldValueError("Each option must be an option id")
		}

		optionId := uint(number)
		if _, isOption := options[optionId]; !isOption {
			return nil, customFieldValueError(fmt.Sprintf("Option %d is not an option of this custom field", optionId))
		}
		if _, duplicate := seen[optionId]; duplicate {
			continue
		}
		seen[optionId] = struct{}{}
		optionIds = append(optionIds, optionId)
	}

	return optionIds, nil
}

func parseCustomFieldFilterAmounts(
	operation commands.FilterOperation,
	value interface{},
) ([]decimal.Decimal, *CustomFieldFilterError) {
	if operation != commands.BETWEEN {
		amount, err := parseCustomFieldFilterAmount(value)
		if err != nil {
			return nil, err
		}
		return []decimal.Decimal{amount}, nil
	}

	bounds, ok := value.([]interface{})
	if !ok || len(bounds) != 2 {
		return nil, customFieldValueError("Value must be a list of two amounts")
	}
	low, err := parseCustomFieldFilterAmount(bounds[0])
	if err != nil {
		return nil, err
	}
	high, err := parseCustomFieldFilterAmount(bounds[1])
	if err != nil {
		return nil, err
	}
	if low.GreaterThan(high) {
		return nil, customFieldValueError("The first amount must not be greater than the second")
	}

	return []decimal.Decimal{low, high}, nil
}

// parseCustomFieldFilterAmount reads one CURRENCY value from a JSON number or a
// numeric string, held to what DECIMAL(20,6) holds without rounding.
func parseCustomFieldFilterAmount(value interface{}) (decimal.Decimal, *CustomFieldFilterError) {
	var amount decimal.Decimal

	switch typed := value.(type) {
	case float64:
		// decimal.NewFromFloat panics on these; encoding/json never produces
		// them, but an internal caller could.
		if math.IsNaN(typed) || math.IsInf(typed, 0) {
			return amount, customFieldValueError("Value must be an amount")
		}
		amount = decimal.NewFromFloat(typed)
	case string:
		parsedAmount, err := decimal.NewFromString(typed)
		if err != nil {
			return amount, customFieldValueError("Value must be an amount")
		}
		amount = parsedAmount
	default:
		return amount, customFieldValueError("Value must be an amount")
	}

	// The exponent first: every comparison below rescales to a common exponent.
	// Zero is zero at any exponent, so it drops its exponent instead.
	if amount.IsZero() {
		amount = decimal.Zero
	}
	if amount.Exponent() > maxCustomFieldFilterCurrencyExponent {
		return amount, customFieldValueError("Value is too large")
	}
	// A nonzero coefficient of n digits is no multiple of 10^n, so past
	// -(places + n) the value has too many places whatever its digits are. Bounded
	// by the digits rather than a constant, trailing zeros stay amounts, and every
	// rescale below is bounded by the length of the value as written.
	if int64(amount.Exponent()) < -int64(maxCustomFieldFilterCurrencyPlaces+amount.NumDigits()) {
		return amount, customFieldValueError(fmt.Sprintf(
			"Value must have at most %d decimal places", maxCustomFieldFilterCurrencyPlaces))
	}
	if amount.Abs().GreaterThanOrEqual(maxCustomFieldFilterCurrency) {
		return amount, customFieldValueError("Value is too large")
	}
	if !amount.Equal(amount.Truncate(maxCustomFieldFilterCurrencyPlaces)) {
		return amount, customFieldValueError(fmt.Sprintf(
			"Value must have at most %d decimal places", maxCustomFieldFilterCurrencyPlaces))
	}

	return amount, nil
}

func parseCustomFieldFilterDays(
	operation commands.FilterOperation,
	value interface{},
) ([]string, *CustomFieldFilterError) {
	switch operation {
	case commands.WITHIN_CURRENT_MONTH:
		// The month is today's, so the value says nothing.
		return nil, nil
	case commands.BETWEEN:
		bounds, ok := value.([]interface{})
		if !ok || len(bounds) != 2 {
			return nil, customFieldValueError("Value must be a list of two dates")
		}
		start, ok := canonicalCalendarDay(bounds[0])
		if !ok {
			return nil, customFieldValueError("Value must be a list of two dates")
		}
		end, ok := canonicalCalendarDay(bounds[1])
		if !ok {
			return nil, customFieldValueError("Value must be a list of two dates")
		}
		// yyyy-MM-dd with a four-digit year orders as text exactly as it does
		// as a date.
		if start > end {
			return nil, customFieldValueError("The start date must not be after the end date")
		}
		return []string{start, end}, nil
	default:
		day, ok := canonicalCalendarDay(value)
		if !ok {
			return nil, customFieldValueError("Value must be a date")
		}
		return []string{day}, nil
	}
}

// canonicalCalendarDay reads a value as a calendar day, in any form
// BuildDayFilterQuery accepts, and writes it back as "yyyy-MM-dd".
func canonicalCalendarDay(value interface{}) (string, bool) {
	year, month, day, ok := CalendarDayOf(value)
	if !ok || year < 1 || year > 9999 {
		return "", false
	}
	return time.Date(year, month, day, 0, 0, 0, 0, time.UTC).Format(time.DateOnly), true
}

func customFieldOperationError(message string) *CustomFieldFilterError {
	return &CustomFieldFilterError{Key: CustomFieldFilterKeyOperation, Message: message}
}

func customFieldValueError(message string) *CustomFieldFilterError {
	return &CustomFieldFilterError{Key: CustomFieldFilterKeyValue, Message: message}
}

// customFieldFilterLikeEscaper escapes a TEXT search term for LIKE ... ESCAPE
// '!', so % and _ match themselves rather than acting as wildcards. The escape
// character is '!' and not a backslash because a backslash cannot be written
// portably: MySQL needs ESCAPE '\\' where Postgres and SQLite take ESCAPE '\'.
// '!' itself is escaped first, in the same single pass.
var customFieldFilterLikeEscaper = strings.NewReplacer("!", "!!", "%", "!%", "_", "!_")

// A CURRENCY value is stored in a TEXT column (see customFieldSortExpressions),
// so both sides are cast for a numeric comparison. The bound side is cast too:
// MySQL compares a string with a DECIMAL as a double.
//
// Postgres and MySQL compare these exactly. SQLite has no DECIMAL type: the cast
// yields a REAL for any non-integer, exact to about 15 significant digits, the
// same as the receipt amount filter and the custom field sort. Two values that
// differ only past that compare equal there.
//
// The cast also applies to the STORED value, which nothing bounds (the column
// is untyped TEXT): on Postgres and MySQL a stored value with more than six
// places is rounded to six, and on Postgres one of 1e14 or more overflows and
// fails the query, as the sort by that field already does. Bounding it needs
// the column retyped, which is deferred (see api/CLAUDE.md).
const (
	customFieldFilterAmountColumn = "CAST(matched.currency_value AS DECIMAL(20,6))"
	customFieldFilterAmountParam  = "CAST(? AS DECIMAL(20,6))"
)

// applyCustomFieldFilters AND-s one condition per custom field filter onto
// query. It loads the fields itself and parses every filter again rather than
// trusting the caller: a stored report template reaches here without passing
// the request validator.
//
//   - A field that no longer exists matches nothing. No receipt has a value for
//     a deleted field, and a saved filter naming one must not fail the page.
//   - A filter that does not parse is an error, failing the query closed.
func (repository ReceiptRepository) applyCustomFieldFilters(
	query *gorm.DB,
	filters []commands.ReceiptCustomFieldFilter,
	appLocation *time.Location,
) (*gorm.DB, error) {
	if len(filters) == 0 {
		return query, nil
	}

	ids := make([]uint, 0, len(filters))
	for _, filter := range filters {
		ids = append(ids, filter.CustomFieldId)
	}

	customFields, err := NewCustomFieldRepository(repository.TX).GetCustomFieldsByIdsWithOptions(ids)
	if err != nil {
		return nil, err
	}
	customFieldsById := make(map[uint]models.CustomField, len(customFields))
	for _, customField := range customFields {
		customFieldsById[customField.ID] = customField
	}

	for _, filter := range filters {
		customField, exists := customFieldsById[filter.CustomFieldId]
		if !exists {
			query = query.Where("1 = 0")
			continue
		}

		parsed, parseErr := ParseCustomFieldFilter(customField, filter)
		if parseErr != nil {
			return nil, fmt.Errorf("invalid filter on custom field %d: %w", filter.CustomFieldId, parseErr)
		}

		query = query.Where("EXISTS (?)", repository.customFieldCondition(parsed, appLocation))
	}

	return query, nil
}

// customFieldCondition builds the subquery a receipt's EXISTS checks: its value
// for the field - the one row customFieldValueCandidates picks - satisfies the
// filter. A receipt with no value for the field never matches.
//
// The value row is picked first and the predicate applied to that row alone,
// rather than asking whether ANY value row matches, so a receipt holding several
// values for one field is judged by the same value its table column, its sort
// and its report show. The alias keeps the picked row apart from the candidate
// subquery's own custom_field_values.
//
// Every operator below is a literal chosen by switching on a parsed type and a
// validated operation constant; every value is a bind parameter. Nothing from the
// request is ever written into the SQL text. Anything unexpected falls through
// to 1 = 0.
func (repository ReceiptRepository) customFieldCondition(
	filter ParsedCustomFieldFilter,
	appLocation *time.Location,
) *gorm.DB {
	matched := repository.GetDB().
		Session(&gorm.Session{NewDB: true}).
		Table("custom_field_values AS matched").
		Select("matched.id")

	candidates, ok := repository.customFieldValueCandidates(filter.CustomFieldId, filter.Type)
	if !ok {
		return matched.Where("1 = 0")
	}
	matched = matched.Where("matched.id = (?)", candidates.Select("MIN(custom_field_values.id)"))

	switch filter.Type {
	case models.TEXT:
		switch filter.Operation {
		case commands.CONTAINS:
			return matched.Where(
				"matched.string_value LIKE ? ESCAPE '!'",
				"%"+customFieldFilterLikeEscaper.Replace(filter.Text)+"%",
			)
		case commands.EQUALS:
			return matched.Where("matched.string_value = ?", filter.Text)
		}
	case models.SELECT:
		if filter.Operation == commands.CONTAINS && len(filter.OptionIds) > 0 {
			return matched.Where("matched.select_value IN ?", filter.OptionIds)
		}
	case models.BOOLEAN:
		if filter.Operation == commands.EQUALS {
			return matched.Where("matched.boolean_value = ?", filter.Bool)
		}
	case models.CURRENCY:
		return customFieldAmountCondition(matched, filter)
	case models.DATE:
		if customFieldDaysFitOperation(filter) {
			return repository.BuildDayFilterQuery(
				matched,
				filter.DayValue(),
				filter.Operation,
				"matched.date_value",
				// A DATE value is a calendar day stored as midnight UTC, like a
				// receipt's Date, so its days are UTC days.
				time.UTC,
				appLocation,
			)
		}
	}

	return matched.Where("1 = 0")
}

// customFieldAmountCondition applies a CURRENCY filter's comparison. The bound
// values are decimal strings, which never use exponent form.
func customFieldAmountCondition(matched *gorm.DB, filter ParsedCustomFieldFilter) *gorm.DB {
	if filter.Operation == commands.BETWEEN {
		if len(filter.Amounts) != 2 {
			return matched.Where("1 = 0")
		}
		return matched.Where(
			customFieldFilterAmountColumn+" BETWEEN "+customFieldFilterAmountParam+" AND "+customFieldFilterAmountParam,
			filter.Amounts[0].String(),
			filter.Amounts[1].String(),
		)
	}

	if len(filter.Amounts) != 1 {
		return matched.Where("1 = 0")
	}

	var comparison string
	switch filter.Operation {
	case commands.EQUALS:
		comparison = " = "
	case commands.GREATER_THAN:
		comparison = " > "
	case commands.LESS_THAN:
		comparison = " < "
	default:
		return matched.Where("1 = 0")
	}

	return matched.Where(
		customFieldFilterAmountColumn+comparison+customFieldFilterAmountParam,
		filter.Amounts[0].String(),
	)
}

// customFieldDaysFitOperation reports whether a DATE filter carries exactly the
// days its operation reads. BuildDayFilterQuery adds no predicate at all for a
// value it cannot read, which here would turn the condition into "has any
// value", so a mismatch must never reach it.
func customFieldDaysFitOperation(filter ParsedCustomFieldFilter) bool {
	switch filter.Operation {
	case commands.WITHIN_CURRENT_MONTH:
		return len(filter.Days) == 0
	case commands.BETWEEN:
		return len(filter.Days) == 2
	case commands.EQUALS, commands.GREATER_THAN, commands.LESS_THAN:
		return len(filter.Days) == 1
	default:
		return false
	}
}
