import { ReceiptDateFilterFieldKey } from "../constants/receipt-filter-fields.constant";
import { FilterOperation, ReceiptCustomFieldFilter, ReceiptPagedRequestFilter } from "../open-api";
import { ReceiptTableInterface } from "../interfaces";
import { ReceiptTableColumnConfig } from "../interfaces/receipt-table-column-config.interface";

export class SetPage {
  static readonly type = "[ReceiptTable] Set Page";

  constructor(public page: number) {}
}

export class SetPageSize {
  static readonly type = "[ReceiptTable] Set Page Size";

  constructor(public pageSize: number) {}
}

export class SetReceiptFilterData {
  static readonly type = "[ReceiptTable] Set Filter Data";

  constructor(public data: ReceiptTableInterface) {}
}

export class SetReceiptFilter {
  static readonly type = "[ReceiptTable] Set Filter";

  constructor(public data: ReceiptPagedRequestFilter) {}
}

/**
 * A filter key holding one `{ operation, value }` entry. `customFields` is a
 * list of conditions instead, written through SetReceiptCustomFieldFilters.
 */
export type ReceiptFilterFieldName = Exclude<keyof ReceiptPagedRequestFilter, "customFields">;

export class SetReceiptFilterField {
  static readonly type = "[ReceiptTable] Set Filter Field";

  constructor(
    public field: ReceiptFilterFieldName,
    /** `null` clears the field back to its default empty shape. */
    public entry: { operation: FilterOperation | null; value: unknown } | null,
  ) {}
}

export class SetReceiptCustomFieldFilters {
  static readonly type = "[ReceiptTable] Set Custom Field Filters";

  /** Replaces every custom field condition; an empty list clears them. */
  constructor(public conditions: ReceiptCustomFieldFilter[]) {}
}

export class SetQuickDateField {
  static readonly type = "[ReceiptTable] Set Quick Date Field";

  /** Which date field the quick date control writes to from now on. */
  constructor(public field: ReceiptDateFilterFieldKey) {}
}

export class ResetReceiptFilter {
  static readonly type = "[ReceiptTable] Reset Filter";

  constructor() {}
}

export class SetColumnConfig {
  static readonly type = "[ReceiptTable] Set Column Config";

  constructor(public columnConfig: ReceiptTableColumnConfig[]) {}
}

export class SetSummaryConfigGroupId {
  static readonly type = "[ReceiptTable] Set Summary Config Group Id";

  /** Whose summary configuration to apply on the "All" group. */
  constructor(public groupId: number) {}
}
