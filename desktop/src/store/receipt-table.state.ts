import { Injectable } from "@angular/core";
import { SortDirection } from "@angular/material/sort";
import { Action, Selector, State, StateContext } from "@ngxs/store";
import { DEFAULT_QUICK_DATE_FIELD, ReceiptDateFilterFieldKey } from "../constants/receipt-filter-fields.constant";
import { ReceiptTableInterface } from "../interfaces";
import { DEFAULT_RECEIPT_TABLE_COLUMNS, ReceiptTableColumnConfig } from "../interfaces/receipt-table-column-config.interface";
import { ReceiptCustomFieldFilter, ReceiptPagedRequestFilter } from "../open-api";
import { countActiveReceiptFilterEntries } from "../utils/receipt-custom-field-filter";
import { ResetReceiptFilter, SetColumnConfig, SetPage, SetPageSize, SetQuickDateField, SetReceiptCustomFieldFilters, SetReceiptFilter, SetReceiptFilterData, SetReceiptFilterField, SetSummaryConfigGroupId } from "./receipt-table.actions";

/**
 * A pristine filter. This is a factory rather than a shared constant because
 * the value is written straight into state on reset — handing out the same
 * object every time would let a later in-place edit corrupt the default for the
 * rest of the session.
 */
export function buildDefaultReceiptFilter(): ReceiptPagedRequestFilter {
  return {
    date: {
      operation: null,
      value: null
    },
    amount: {
      operation: null,
      value: null,
    },
    name: {
      operation: null,
      value: null,
    },
    paidBy: {
      operation: null,
      value: [],
    },
    categories: {
      operation: null,
      value: [],
    },
    tags: {
      operation: null,
      value: [],
    },
    status: {
      operation: null,
      value: [],
    },
    group: {
      operation: null,
      value: [],
    },
    resolvedDate: {
      operation: null,
      value: null,
    },
    createdAt: {
      operation: null,
      value: null,
    },
  } as ReceiptPagedRequestFilter;
}

export const defaultReceiptFilter = buildDefaultReceiptFilter();

/**
 * The ordering the table falls back to: the state default, and what a sort on a
 * column that no longer exists is reset to.
 */
export const DEFAULT_RECEIPT_ORDER_BY = "created_at";
export const DEFAULT_RECEIPT_SORT_DIRECTION: SortDirection = "desc";

// One frozen empty list, so a filter with no conditions selects the same
// reference every time and a signal over it does not re-notify.
const NO_CUSTOM_FIELD_FILTERS: ReceiptCustomFieldFilter[] = Object.freeze([]) as unknown as ReceiptCustomFieldFilter[];

// TODO: look into fixing date equals
@State<ReceiptTableInterface>({
  name: "receiptTable",
  defaults: {
    page: 1,
    pageSize: 50,
    orderBy: DEFAULT_RECEIPT_ORDER_BY,
    sortDirection: DEFAULT_RECEIPT_SORT_DIRECTION,
    filter: buildDefaultReceiptFilter(),
    quickDateField: DEFAULT_QUICK_DATE_FIELD,
    columnConfig: DEFAULT_RECEIPT_TABLE_COLUMNS,
  },
})
@Injectable()
export class ReceiptTableState {
  @Selector()
  static page(state: ReceiptTableInterface): number {
    return state.page;
  }

  @Selector()
  static pageSize(state: ReceiptTableInterface): number {
    return state.pageSize;
  }

  @Selector()
  static filterData(state: ReceiptTableInterface): ReceiptTableInterface {
    return state;
  }

  /**
   * How many of the ten built-in fields narrow the table. Shares
   * isFilterEntryActive with the filter chips, so the badge count and the chips
   * can never disagree about what counts as a condition.
   *
   * Custom field conditions are not counted here: whether they apply depends on
   * the user's `app.custom-fields.read` (they are stripped from the request
   * without it), which this slice does not know. The receipts table adds them.
   */
  @Selector()
  static numFiltersApplied(state: ReceiptTableInterface): number {
    return countActiveReceiptFilterEntries(state.filter);
  }

  /**
   * The custom field conditions, in wire form. Absent on every filter saved
   * before they existed (and on a fresh default), which reads as none.
   */
  @Selector()
  static customFieldFilters(state: ReceiptTableInterface): ReceiptCustomFieldFilter[] {
    return state.filter?.customFields ?? NO_CUSTOM_FIELD_FILTERS;
  }

  /**
   * The date field the quick date control targets. The fallback lives here
   * rather than only in the state defaults because `defaults` never runs for a
   * state hydrated from localStorage — every install that filtered before this
   * key existed would otherwise read `undefined` and index the filter with it.
   */
  @Selector()
  static quickDateField(state: ReceiptTableInterface): ReceiptDateFilterFieldKey {
    return state.quickDateField ?? DEFAULT_QUICK_DATE_FIELD;
  }

  @Selector()
  static columnConfig(state: ReceiptTableInterface): ReceiptTableColumnConfig[] {
    return state.columnConfig || DEFAULT_RECEIPT_TABLE_COLUMNS;
  }

  /**
   * The persisted summary configuration group, raw. There is deliberately no
   * fallback here: resolving one needs the user's groups and which of them have
   * the summary enabled, which this slice does not know. `resolveSummaryConfigGroup`
   * (`src/utils/receipt-summary.ts`) takes this value and does that, and tolerates
   * `undefined` — which is what a state hydrated from localStorage before this key
   * existed reads as.
   */
  @Selector()
  static summaryConfigGroupId(state: ReceiptTableInterface): number | undefined {
    return state.summaryConfigGroupId;
  }

  @Action(SetPage)
  setPage(
    { patchState }: StateContext<ReceiptTableInterface>,
    payload: SetPage
  ) {
    patchState({
      page: payload.page,
    });
  }

  @Action(SetPageSize)
  setPageSize(
    { patchState }: StateContext<ReceiptTableInterface>,
    payload: SetPageSize
  ) {
    patchState({
      pageSize: payload.pageSize,
    });
  }

  @Action(SetReceiptFilterData)
  setReceiptFilterData(
    { patchState }: StateContext<ReceiptTableInterface>,
    payload: SetReceiptFilterData
  ) {
    patchState(payload.data);
  }

  @Action(SetReceiptFilter)
  setReceiptFilter(
    { patchState }: StateContext<ReceiptTableInterface>,
    payload: SetReceiptFilter
  ) {
    patchState({
      filter: payload.data,
    });
  }

  @Action(SetReceiptFilterField)
  setReceiptFilterField(
    { getState, patchState }: StateContext<ReceiptTableInterface>,
    payload: SetReceiptFilterField
  ) {
    // A cleared field is rebuilt from a fresh default so the empty shape (list
    // fields go back to [], scalars to null) has one source of truth, and the
    // spread allocates a new container rather than writing through the current
    // filter — which may be shared with another reference.
    const clearedEntry = (buildDefaultReceiptFilter() as any)[payload.field];

    patchState({
      filter: {
        ...getState().filter,
        [payload.field]: payload.entry ?? clearedEntry,
      },
    });
  }

  @Action(SetReceiptCustomFieldFilters)
  setReceiptCustomFieldFilters(
    { getState, patchState }: StateContext<ReceiptTableInterface>,
    payload: SetReceiptCustomFieldFilters
  ) {
    patchState({
      filter: {
        ...getState().filter,
        customFields: [...payload.conditions],
      },
    });
  }

  @Action(SetQuickDateField)
  setQuickDateField(
    { patchState }: StateContext<ReceiptTableInterface>,
    payload: SetQuickDateField
  ) {
    patchState({
      quickDateField: payload.field,
    });
  }

  @Action(ResetReceiptFilter)
  resetFilter({ patchState }: StateContext<ReceiptTableInterface>) {
    // The targeted field is part of what the user configured, so a reset puts
    // the control back where a fresh install starts it.
    patchState({
      filter: buildDefaultReceiptFilter(),
      quickDateField: DEFAULT_QUICK_DATE_FIELD,
    });
  }

  @Action(SetSummaryConfigGroupId)
  setSummaryConfigGroupId(
    { patchState }: StateContext<ReceiptTableInterface>,
    payload: SetSummaryConfigGroupId
  ) {
    patchState({
      summaryConfigGroupId: payload.groupId,
    });
  }

  @Action(SetColumnConfig)
  setColumnConfig(
    { patchState }: StateContext<ReceiptTableInterface>,
    payload: SetColumnConfig
  ) {
    patchState({
      columnConfig: payload.columnConfig,
    });
  }
}
