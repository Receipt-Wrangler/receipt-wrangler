import {
  RECEIPT_FILTER_FIELDS,
  ReceiptFilterFieldKey,
} from "../constants/receipt-filter-fields.constant";
import { CUSTOM_FIELD_FILTER_FIELD_TYPES } from "../constants/custom-field-filter.constant";
import { FilterField } from "../constants/filter-fields.constant";
import { RECEIPT_STATUS_OPTIONS } from "../constants/receipt-status-options";
import {
  Category,
  CustomField,
  CustomFieldType,
  Group,
  ReceiptCustomFieldFilter,
  ReceiptPagedRequestFilter,
  Tag,
  User,
} from "../open-api";
import { calendarDayToLocalDate } from "./app-time-zone";
import { buildFilterChips, FilterChip } from "./filter-chips";
import { customFieldColumnDef } from "./receipt-table-columns";

export type ReceiptFilterChip = FilterChip<ReceiptFilterFieldKey>;

/**
 * Everything needed to turn stored ids into names. Passed in rather than looked
 * up here so the builder stays pure and testable — the same shape
 * `report-template-summary.ts` uses.
 */
export interface ReceiptFilterChipLookups {
  categories: readonly Category[];
  tags: readonly Tag[];
  groups: readonly Group[];
  users: readonly User[];
  formatDate: (value: unknown) => string;
  formatCurrency: (value: unknown) => string;
}

/**
 * One chip per receipt filter field that actually narrows the result set. See
 * `buildFilterChips` for the shared label rules; this wrapper only supplies the
 * receipt-specific id resolution.
 *
 * Exceptionless on purpose: the quick date control's own condition is chipped
 * too. It used to be suppressed while the month stepper named that month, but
 * the stepper's target field is now selectable, so this row is the only place
 * that says *which* date column is being filtered — and a condition with no
 * chip is one the user can neither see nor clear from here.
 */
export function buildReceiptFilterChips(
  filter: ReceiptPagedRequestFilter | undefined | null,
  lookups: ReceiptFilterChipLookups,
): ReceiptFilterChip[] {
  return buildFilterChips(
    RECEIPT_FILTER_FIELDS,
    filter as Record<string, unknown> | undefined | null,
    {
      formatDate: lookups.formatDate,
      formatCurrency: lookups.formatCurrency,
      resolveOptionName: (key, id) => resolveOptionName(key as ReceiptFilterFieldKey, id, lookups),
    },
  );
}

/**
 * An id the caller can no longer resolve — a category outside their grants, a
 * group they have left — falls back to the raw id rather than vanishing, so the
 * condition stays visible and clearable.
 */
function resolveOptionName(
  key: ReceiptFilterFieldKey,
  id: unknown,
  lookups: ReceiptFilterChipLookups,
): string {
  const rawId = String(id);

  switch (key) {
    case "categories":
      return findName(lookups.categories, rawId) ?? rawId;
    case "tags":
      return findName(lookups.tags, rawId) ?? rawId;
    case "group":
      return findName(lookups.groups, rawId) ?? rawId;
    case "paidBy":
      return lookups.users.find((user) => String(user.id) === rawId)?.displayName ?? rawId;
    case "status":
      return RECEIPT_STATUS_OPTIONS.find((option) => option.value === rawId)?.displayValue ?? rawId;
    default:
      return rawId;
  }
}

function findName(
  options: readonly { id?: number; name?: string }[],
  rawId: string,
): string | undefined {
  return options.find((option) => String(option.id) === rawId)?.name;
}

/**
 * One chip per custom field condition, keyed `custom_<id>` (the same key a
 * custom field's table column uses), through the same label rules as the
 * built-in fields: `"<Field name> <operation> <value>"`.
 *
 * The values are stored in wire form (see `receipt-custom-field-filter.ts`), so
 * a DATE day is turned back into the local-midnight `Date` of that day before
 * it is formatted, and SELECT option ids resolve to their option text. A field
 * or option the catalog no longer has falls back to its id rather than
 * vanishing, so the condition stays visible and clearable.
 */
export function buildReceiptCustomFieldFilterChips(
  conditions: readonly ReceiptCustomFieldFilter[] | null | undefined,
  catalog: readonly CustomField[],
  lookups: Pick<ReceiptFilterChipLookups, "formatDate" | "formatCurrency">,
): FilterChip<string>[] {
  const fieldsById = new Map(catalog.map((field) => [field.id, field]));
  const fields: FilterField<string>[] = [];
  const filter: Record<string, unknown> = {};
  const optionsByKey = new Map<string, CustomField["options"]>();

  (conditions ?? []).forEach((condition) => {
    const key = customFieldColumnDef(condition.customFieldId);
    const field = fieldsById.get(condition.customFieldId);

    optionsByKey.set(key, field?.options);
    fields.push({
      key,
      label: field?.name ?? `Custom field ${condition.customFieldId}`,
      type: CUSTOM_FIELD_FILTER_FIELD_TYPES[field?.type ?? CustomFieldType.Text],
    });
    filter[key] = { operation: condition.operation, value: condition.value };
  });

  return buildFilterChips(fields, filter, {
    formatDate: (value) => lookups.formatDate(calendarDayToLocalDate(value as string)),
    formatCurrency: lookups.formatCurrency,
    resolveOptionName: (key, id) =>
      optionsByKey.get(key)?.find((option) => String(option.id) === String(id))?.value ?? String(id),
  });
}
