import {
  CUSTOM_FIELD_FILTER_FIELD_TYPES,
  CUSTOM_FIELD_TEXT_FILTER_MAX_LENGTH,
  MAX_CUSTOM_FIELD_FILTERS,
} from "../constants/custom-field-filter.constant";
import { RECEIPT_FILTER_FIELDS } from "../constants/receipt-filter-fields.constant";
import {
  CustomField,
  CustomFieldType,
  FilterOperation,
  ReceiptCustomFieldFilter,
  ReceiptPagedRequestFilter,
} from "../open-api";
import { OperationsPipe } from "../shared-ui/receipt-filter/operations.pipe";
import { codePointLength } from "../validators/text-validators";
import { toCalendarDay } from "./app-time-zone";
import { isFilterEntryActive } from "./receipt-filter-entry";

/**
 * Custom field conditions on the receipt filter
 * (`ReceiptPagedRequestFilter.customFields`).
 *
 * Unlike the ten built-in fields, these are **stored in wire form**: a DATE
 * value is already `yyyy-MM-dd`, a CURRENCY value a number, a SELECT value an
 * array of option ids. The request builders (table, summary, export) cannot
 * convert them at the request the way `toDateWireFilter` does for the built-in
 * dates, because a condition does not say what type its field is and they have
 * no catalog to ask. The dialog is the one place that knows, so it normalizes on
 * submit (`toCustomFieldFilterConditions`) and converts back for its datepickers
 * when it opens (`buildCustomFieldFilterRow`).
 */

/** One row of the dialog's `customFields` FormArray, as its `.value`. */
export interface CustomFieldFilterRowValue {
  customFieldId: number;
  type: CustomFieldType;
  condition?: {
    operation?: string | null;
    value?: unknown;
  } | null;
}

const operationsPipe = new OperationsPipe();

/** The operations the server accepts for a custom field of this type. */
export function customFieldFilterOperations(type: CustomFieldType): string[] {
  const filterType = CUSTOM_FIELD_FILTER_FIELD_TYPES[type];
  return filterType ? operationsPipe.transform(filterType, false) : [];
}

/**
 * The condition a dialog row sends, or `null` when the row does not describe a
 * complete one — no operation yet, an operation the type does not allow, or a
 * value that is empty or unusable. An incomplete row is omitted rather than
 * sent, as the API asks: it would only come back a 400.
 */
export function toCustomFieldFilterCondition(
  row: CustomFieldFilterRowValue | null | undefined,
): ReceiptCustomFieldFilter | null {
  const customFieldId = row?.customFieldId;
  const operation = row?.condition?.operation;

  if (!row || !customFieldId || !operation || !customFieldFilterOperations(row.type).includes(operation)) {
    return null;
  }

  // The server pins the range itself, so this operation carries no value at all
  // (the key is left off rather than sent as null).
  if (operation === FilterOperation.WithinCurrentMonth) {
    return { customFieldId, operation };
  }

  const value = toWireValue(row.type, operation, row.condition?.value);
  return value === null ? null : { customFieldId, operation, value };
}

/**
 * Every complete row as a condition, at most one per field and no more than the
 * server's cap, in the order the rows were added.
 */
export function toCustomFieldFilterConditions(
  rows: readonly (CustomFieldFilterRowValue | null | undefined)[] | null | undefined,
): ReceiptCustomFieldFilter[] {
  return dedupeAndCap(
    (rows ?? [])
      .map((row) => toCustomFieldFilterCondition(row))
      .filter((condition): condition is ReceiptCustomFieldFilter => condition !== null),
  );
}

/**
 * The stored conditions that still make sense against the catalog as it is now.
 *
 * A condition on a deleted field matches nothing, so left in place it silently
 * empties the table — and it cannot even be named on a chip. One whose operation
 * the field's type no longer allows would 400. Both are dropped.
 *
 * Only call this with the real catalog: an empty list for a user without
 * `app.custom-fields.read` means "may not look", not "none exist".
 */
export function reconcileCustomFieldFilters(
  conditions: readonly ReceiptCustomFieldFilter[] | null | undefined,
  catalog: readonly CustomField[],
): ReceiptCustomFieldFilter[] {
  const typeById = new Map(catalog.map((field) => [field.id, field.type]));

  return dedupeAndCap(
    (conditions ?? []).filter((condition) => {
      const type = typeById.get(condition?.customFieldId);
      return !!type && customFieldFilterOperations(type).includes(condition.operation);
    }),
  );
}

/**
 * The filter as a request may carry it. Any custom field condition from a user
 * without `app.custom-fields.read` makes the server reject the **whole**
 * request, and the persisted filter is shared by every account on the browser,
 * so a condition another account saved has to be dropped here rather than
 * 403-ing the page. Never mutates: the filter may be the state object itself.
 */
export function withPermittedCustomFieldFilters<T extends ReceiptPagedRequestFilter | undefined | null>(
  filter: T,
  canFilterByCustomFields: boolean,
): T {
  if (canFilterByCustomFields || !filter || !("customFields" in filter)) {
    return filter;
  }

  const { customFields: _dropped, ...rest } = filter as ReceiptPagedRequestFilter;
  return rest as T;
}

/**
 * How many of the ten built-in fields narrow the result set. Custom field
 * conditions are counted separately by the caller, which alone knows whether
 * they apply to this user.
 */
export function countActiveReceiptFilterEntries(
  filter: ReceiptPagedRequestFilter | Record<string, unknown> | undefined | null,
): number {
  const entries = (filter ?? {}) as Record<string, unknown>;
  return RECEIPT_FILTER_FIELDS.filter((field) => isFilterEntryActive(entries[field.key])).length;
}

function dedupeAndCap(conditions: ReceiptCustomFieldFilter[]): ReceiptCustomFieldFilter[] {
  const seen = new Set<number>();

  return conditions
    .filter((condition) => {
      if (seen.has(condition.customFieldId)) {
        return false;
      }
      seen.add(condition.customFieldId);
      return true;
    })
    .slice(0, MAX_CUSTOM_FIELD_FILTERS);
}

function toWireValue(type: CustomFieldType, operation: string, value: unknown): unknown {
  switch (type) {
    case CustomFieldType.Text:
      return typeof value === "string" &&
        value.trim().length > 0 &&
        codePointLength(value) <= CUSTOM_FIELD_TEXT_FILTER_MAX_LENGTH
        ? value
        : null;

    case CustomFieldType.Select: {
      if (!Array.isArray(value)) {
        return null;
      }
      const ids = [...new Set(value.map((id) => Number(id)))].filter(
        (id) => Number.isInteger(id) && id > 0,
      );
      return ids.length > 0 ? ids : null;
    }

    case CustomFieldType.Currency:
      return operation === FilterOperation.Between
        ? toOrderedPair(value, toAmount)
        : toAmount(value);

    case CustomFieldType.Date:
      return operation === FilterOperation.Between
        ? toOrderedPair(value, toDay)
        : toDay(value);

    case CustomFieldType.Boolean:
      return value === true || value === false ? value : null;

    default:
      return null;
  }
}

/** Both ends present and in order, or nothing: a reversed range would 400. */
function toOrderedPair<T extends number | string>(
  value: unknown,
  convert: (end: unknown) => T | null,
): [T, T] | null {
  if (!Array.isArray(value) || value.length !== 2) {
    return null;
  }

  const start = convert(value[0]);
  const end = convert(value[1]);

  if (start === null || end === null || start > end) {
    return null;
  }

  return [start, end];
}

// The server's own bound on an amount, so a value it would reject is dropped here.
const MAX_ABS_AMOUNT = 1e14;

/**
 * A currency value as a number. The currency input normally writes one, but a
 * string is tolerated — with a comma decimal marker read as a point when it is
 * the only separator — since a numeric string compared as text orders "9" after
 * "10".
 */
function toAmount(value: unknown): number | null {
  let amount: number;

  if (typeof value === "number") {
    amount = value;
  } else if (typeof value === "string" && value.trim().length > 0) {
    const text = value.trim();
    amount = Number(!text.includes(".") ? text.replace(",", ".") : text);
  } else {
    return null;
  }

  return Number.isFinite(amount) && Math.abs(amount) < MAX_ABS_AMOUNT ? amount : null;
}

/**
 * The picked calendar day as `yyyy-MM-dd`. A datepicker writes a local-midnight
 * `Date`; a stored value is already a bare day. An invalid `Date` would
 * otherwise format as "NaN-NaN-NaN".
 */
function toDay(value: unknown): string | null {
  if (value instanceof Date) {
    return Number.isNaN(value.getTime()) ? null : toCalendarDay(value);
  }

  if (typeof value === "string" && value.length > 0) {
    const day = toCalendarDay(value);
    return /^\d{4}-\d{2}-\d{2}$/.test(day) ? day : null;
  }

  return null;
}
