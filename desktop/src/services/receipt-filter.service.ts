import { HttpClient } from "@angular/common/http";
import { Injectable } from "@angular/core";
import { SortDirection } from "@angular/material/sort";
import { Store } from "@ngxs/store";
import { Observable } from "rxjs";
import { ReceiptTableState } from "src/store/receipt-table.state";
import { RECEIPT_DATE_FILTER_KEYS } from "../constants/receipt-filter-fields.constant";
import { canReadCustomFieldCatalog } from "../resolvers/custom-field.resolver";
import { toDateWireFilter } from "../utils/date-wire-filter";
import { withPermittedCustomFieldFilters } from "../utils/receipt-custom-field-filter";
import { PagedData, ReceiptPagedRequestCommand, ReceiptService, ReceiptSummary } from "../open-api";

@Injectable({
  providedIn: "root",
})
export class ReceiptFilterService {
  constructor(
    private store: Store,
    private httpClient: HttpClient,
    private receiptService: ReceiptService,
  ) {}

  /**
   * The receipt summary for a group under the filter currently in state.
   *
   * It reuses `buildPagedRequestCommand` so the summary and the table can never
   * disagree about what is filtered — page, pageSize, orderBy and sortDirection
   * ride along and the server ignores them, because the summary covers the whole
   * result set rather than a page.
   *
   * `configurationGroupId` says whose settings shape the breakdown. It only
   * differs from `groupId` on the synthetic "All" group; the server authorizes it
   * either way.
   */
  public getReceiptSummaryForGroup(
    groupId: string,
    configurationGroupId: number
  ): Observable<ReceiptSummary> {
    const { filter } = this.buildPagedRequestCommand();

    return this.receiptService.getReceiptSummaryForGroup(Number(groupId), {
      filter,
      configurationGroupId,
    });
  }

  public getPagedReceiptsForGroups(
    groupId: string,
    page?: number,
    pageSize?: number,
    orderBy?: string,
    sortDirection?: SortDirection,
    pagedRequestCommand?: ReceiptPagedRequestCommand
  ): Observable<PagedData> {
    const filterData = this.buildPagedRequestCommand(
      page,
      pageSize,
      orderBy,
      sortDirection,
      pagedRequestCommand,
    );

    return this.httpClient.post<PagedData>(
      `/api/receipt/group/${groupId}`,
      filterData
    );
  }

  public buildPagedRequestCommand(
    page?: number,
    pageSize?: number,
    orderBy?: string,
    sortDirection?: SortDirection,
    pagedRequestCommand?: ReceiptPagedRequestCommand
  ): ReceiptPagedRequestCommand {
    let filterData: ReceiptPagedRequestCommand;

    if (pagedRequestCommand) {
      filterData = pagedRequestCommand;
    } else {
      const filter = this.store.selectSnapshot(ReceiptTableState.filterData);
      filterData = {
        page: page ?? filter.page,
        pageSize: pageSize ?? filter.pageSize,
        orderBy: orderBy ?? filter.orderBy,
        sortDirection: sortDirection ?? filter.sortDirection,
        filter: Object.assign(filter.filter, {}),
      };
    }

    if ((!filterData?.filter as any)?.date?.value && filterData?.filter?.date) {
      (filterData.filter as any).date.value = "";
    }

    if (
      (!filterData?.filter as any)?.resolvedDate?.value &&
      filterData?.filter?.resolvedDate
    ) {
      (filterData.filter as any).resolvedDate.value = "";
    }

    if ((!filterData?.filter as any)?.amount?.value && filterData?.filter?.amount) {
      (filterData.filter as any).amount.value = 0;
    }

    // Date values go out as the picked calendar day. Done on a copy, here at
    // the request, never in the persisted filter: see toDateWireFilter.
    // Custom field conditions only go out for a user who may filter by them:
    // the persisted filter is shared by every account on the browser, and one
    // condition from a user without app.custom-fields.read 403s the request.
    return {
      ...filterData,
      filter: withPermittedCustomFieldFilters(
        toDateWireFilter(filterData.filter, RECEIPT_DATE_FILTER_KEYS),
        canReadCustomFieldCatalog(this.store),
      ),
    };
  }
}
