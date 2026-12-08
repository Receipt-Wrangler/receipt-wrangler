import { Injectable } from "@angular/core";
import { Store } from "@ngxs/store";
import { take, tap } from "rxjs";
import { ExportFormat, ExportService, ReceiptPagedRequestCommand } from "../open-api/index";
import { RECEIPT_DATE_FILTER_KEYS } from "../constants/receipt-filter-fields.constant";
import { canReadCustomFieldCatalog } from "../resolvers/custom-field.resolver";
import { toDateWireFilter } from "../utils/date-wire-filter";
import { withPermittedCustomFieldFilters } from "../utils/receipt-custom-field-filter";
import { downloadFile } from "../utils/file";

@Injectable({
  providedIn: "root"
})
export class ReceiptExportService {

  constructor(
    private exportService: ExportService,
    private store: Store,
  ) { }

  public exportReceiptsFromFilter(groupId: string, filter: ReceiptPagedRequestCommand): void {
    const groupIdInt = Number.parseInt(groupId);
    this.exportService.exportReceiptsForGroup(
      ExportFormat.Csv,
      groupIdInt,
      {
        ...filter,
        // The picked calendar day, not a browser-local instant: see toDateWireFilter.
        // Custom field conditions are dropped for a user who may not filter by
        // them, exactly as for the table (ReceiptFilterService).
        filter: withPermittedCustomFieldFilters(
          toDateWireFilter(filter.filter, RECEIPT_DATE_FILTER_KEYS),
          canReadCustomFieldCatalog(this.store),
        ),
        page: 1,
        pageSize: -1,
      }
    )
      .pipe(
        take(1),
        tap((blob) => {
          downloadFile(blob, "data.zip");
        })
      )
      .subscribe();
  }

  public exportReceiptsById(receiptIds: number[]): void {
    this.exportService.exportReceiptsById(ExportFormat.Csv, receiptIds)
      .pipe(
        take(1),
        tap((blob) => {
          downloadFile(blob, "data.zip");
        })
      )
      .subscribe();
  }
}
