import { CustomFieldType } from "../open-api";
import { FilterFieldType } from "./filter-fields.constant";

/**
 * The operation bucket each custom field type filters with. The existing buckets
 * already match the server's per-type rules exactly (TEXT: Contains/Equals,
 * SELECT: Contains, CURRENCY: Equals/Greater/Less/Between, DATE: those plus
 * Within current month, BOOLEAN: Equals), so a custom field row renders through
 * the same `app-filter-field` as every built-in row.
 */
// Literal keys: the generated `CustomFieldType.Text` is typed as the whole
// union, so a computed key would not prove every type is mapped.
export const CUSTOM_FIELD_FILTER_FIELD_TYPES: Record<CustomFieldType, FilterFieldType> = {
  TEXT: "text",
  SELECT: "list",
  CURRENCY: "number",
  DATE: "date",
  BOOLEAN: "boolean",
};

/**
 * How the filter UI names a custom field's type. Deliberately separate from the
 * `customFieldType` pipe, which the Manage Custom Fields table reads: a filter
 * row reads "Reimbursed · Yes/No", not "Reimbursed · Boolean".
 */
export const CUSTOM_FIELD_TYPE_FILTER_LABELS: Record<CustomFieldType, string> = {
  TEXT: "Text",
  DATE: "Date",
  SELECT: "Select",
  CURRENCY: "Currency",
  BOOLEAN: "Yes/No",
};

/** The order the picker's type filter offers the types in. */
export const CUSTOM_FIELD_FILTER_TYPE_ORDER: readonly CustomFieldType[] = [
  CustomFieldType.Text,
  CustomFieldType.Date,
  CustomFieldType.Select,
  CustomFieldType.Currency,
  CustomFieldType.Boolean,
];

/** The server's cap on conditions per request (`ReceiptPagedRequestFilter.customFields`). */
export const MAX_CUSTOM_FIELD_FILTERS = 50;

/** The server's cap on a TEXT condition's value, in code points (`codePointLength`). */
export const CUSTOM_FIELD_TEXT_FILTER_MAX_LENGTH = 255;

/** The values and labels of a yes/no filter's select, index-aligned. */
export const BOOLEAN_FILTER_OPTIONS: readonly boolean[] = [true, false];
export const BOOLEAN_FILTER_OPTION_LABELS: readonly string[] = ["Yes", "No"];
