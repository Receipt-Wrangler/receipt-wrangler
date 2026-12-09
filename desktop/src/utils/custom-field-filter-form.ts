import { DestroyRef } from "@angular/core";
import { AbstractControl, FormArray, FormControl, FormGroup, ValidationErrors } from "@angular/forms";
import {
  CUSTOM_FIELD_FILTER_FIELD_TYPES,
  CUSTOM_FIELD_TEXT_FILTER_MAX_LENGTH,
} from "../constants/custom-field-filter.constant";
import { CustomField, CustomFieldType, FilterOperation, ReceiptCustomFieldFilter } from "../open-api";
import { codePointLength } from "../validators/text-validators";
import { calendarDayToLocalDate } from "./app-time-zone";
import { buildFieldFormGroup, listenForBetweenOperation, setupAutoOperationSelection } from "./filter-form";

/**
 * One custom field row of the Filter Receipts dialog:
 *
 *   { customFieldId, type, condition: { operation, value } }
 *
 * The `{ operation, value }` pair sits in its own `condition` sub-group so the
 * row can be rendered and wired against **itself** — `app-filter-field
 * [parentForm]="row" fieldName="condition"` — rather than by an index into the
 * array. `listenForBetweenOperation` re-resolves its key on every operation
 * change, so an index path would swap the value control of whichever row
 * happens to sit at that index after an earlier row is removed.
 *
 * `customFieldId` and `type` are non-nullable so the dialog's Reset (a
 * `form.reset()` before the array is cleared) cannot null them, and `type`
 * makes a row self-describing: normalizing it needs no catalog.
 */
export type CustomFieldFilterRow = FormGroup<{
  customFieldId: FormControl<number>;
  type: FormControl<CustomFieldType>;
  condition: FormGroup;
}>;

export function buildCustomFieldFilterRow(
  field: CustomField,
  condition: ReceiptCustomFieldFilter | null,
  destroyRef: DestroyRef,
): CustomFieldFilterRow {
  const type = field.type;
  const operation = condition?.operation ?? undefined;
  const isSelect = type === CustomFieldType.Select;

  const conditionGroup = buildFieldFormGroup(
    toFormValue(type, operation, condition?.value),
    operation,
    destroyRef,
    isSelect,
  );

  if (type === CustomFieldType.Text) {
    conditionGroup.get("value")?.addValidators(textFilterLengthValidator);
  }

  const row: CustomFieldFilterRow = new FormGroup({
    customFieldId: new FormControl(field.id, { nonNullable: true }),
    type: new FormControl(type, { nonNullable: true }),
    condition: conditionGroup,
  });

  // The same wiring the built-in rows get, scoped to this row: a range swaps
  // in two slots for BETWEEN, and the first operation is picked as soon as a
  // value is entered. Torn down with whatever owns the form (the dialog).
  if (type === CustomFieldType.Date || type === CustomFieldType.Currency) {
    listenForBetweenOperation(row, "condition", destroyRef);
  }

  setupAutoOperationSelection(
    row,
    "",
    [{ key: "condition", label: field.name, type: CUSTOM_FIELD_FILTER_FIELD_TYPES[type] }],
    destroyRef,
  );

  return row;
}

/**
 * The dialog's `customFields` array, seeded from the stored conditions. A
 * condition whose field is not in the catalog has no row to render, so it is
 * left out (the table has already reconciled those away).
 */
export function buildCustomFieldFilterArray(
  conditions: readonly ReceiptCustomFieldFilter[] | null | undefined,
  catalog: readonly CustomField[],
  destroyRef: DestroyRef,
): FormArray<CustomFieldFilterRow> {
  const fieldsById = new Map(catalog.map((field) => [field.id, field]));
  const seen = new Set<number>();
  const rows: CustomFieldFilterRow[] = [];

  (conditions ?? []).forEach((condition) => {
    const field = fieldsById.get(condition?.customFieldId);
    if (!field || seen.has(field.id)) {
      return;
    }
    seen.add(field.id);
    rows.push(buildCustomFieldFilterRow(field, condition, destroyRef));
  });

  return new FormArray<CustomFieldFilterRow>(rows);
}

/**
 * A stored (wire-form) value as the row's editors need it. DATE values are
 * stored as bare `yyyy-MM-dd` days; a datepicker needs the local-midnight
 * `Date` of that day, or it would read the bare day as UTC midnight and show
 * the day before west of UTC.
 */
function toFormValue(type: CustomFieldType, operation: string | undefined, value: unknown): unknown {
  if (type === CustomFieldType.Select) {
    return Array.isArray(value) ? value : [];
  }

  if (type === CustomFieldType.Date) {
    if (operation === FilterOperation.Between && Array.isArray(value)) {
      return [toLocalDay(value[0]), toLocalDay(value[1])];
    }
    return operation === FilterOperation.WithinCurrentMonth ? null : toLocalDay(value);
  }

  return value ?? null;
}

function toLocalDay(value: unknown): Date | null {
  return typeof value === "string" ? calendarDayToLocalDate(value) : null;
}

// Not codePointMaxLengthValidator: its `maxlength` error has no message in
// base-input, so the field would turn red with nothing under it.
function textFilterLengthValidator(control: AbstractControl): ValidationErrors | null {
  const value = control.value;

  return typeof value === "string" && codePointLength(value) > CUSTOM_FIELD_TEXT_FILTER_MAX_LENGTH
    ? { maxLength: `Must be ${CUSTOM_FIELD_TEXT_FILTER_MAX_LENGTH} characters or fewer.` }
    : null;
}
