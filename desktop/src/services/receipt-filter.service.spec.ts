import { provideHttpClientTesting } from "@angular/common/http/testing";
import { TestBed } from "@angular/core/testing";
import { NgxsModule, Store } from "@ngxs/store";
import { firstValueFrom, of } from "rxjs";
import { ApiModule, FilterOperation, Permission, ReceiptService, ReceiptSummary } from "../open-api";
import { AuthState } from "../store/auth.state";
import { SetPermissions } from "../store/auth.state.actions";
import { buildDefaultReceiptFilter, ReceiptTableState } from "../store/receipt-table.state";
import { SetReceiptCustomFieldFilters, SetReceiptFilterData } from "../store/receipt-table.actions";
import { ReceiptFilterService } from "./receipt-filter.service";
import { provideHttpClient, withInterceptorsFromDi, withXhr } from "@angular/common/http";

describe("ReceiptFilterService", () => {
  let service: ReceiptFilterService;
  let store: Store;
  let receiptService: ReceiptService;

  beforeEach(() => {
    TestBed.configureTestingModule({
    imports: [ApiModule, NgxsModule.forRoot([ReceiptTableState, AuthState])],
    providers: [provideHttpClient(withXhr(), withInterceptorsFromDi()), provideHttpClientTesting()]
});
    service = TestBed.inject(ReceiptFilterService);
    store = TestBed.inject(Store);
    receiptService = TestBed.inject(ReceiptService);
  });

  it("should be created", () => {
    expect(service).toBeTruthy();
  });

  describe("getReceiptSummaryForGroup", () => {
    /**
     * The summary's whole promise is that it describes the CURRENT filter. This adapter is the only
     * place that promise is kept - it reads the filter from the store rather than taking one - so a
     * regression here would silently report totals for the whole group while the table showed a
     * filtered page. The component specs mock this method, so nothing else covers it.
     */
    function seedStatusFilter(): void {
      const filter = buildDefaultReceiptFilter();
      filter.status = { operation: FilterOperation.Equals, value: ["OPEN"] };

      store.dispatch(
        new SetReceiptFilterData({
          page: 3,
          pageSize: 25,
          orderBy: "name",
          sortDirection: "asc" as any,
          filter,
        } as any)
      );
    }

    it("forwards the active filter from the store", () => {
      const spy = vi
        .spyOn(receiptService, "getReceiptSummaryForGroup")
        .mockReturnValue(of({} as ReceiptSummary) as any);

      seedStatusFilter();
      service.getReceiptSummaryForGroup("1", 1).subscribe();

      const command = spy.mock.calls[0][1] as any;
      expect(command.filter.status.value).toEqual(["OPEN"]);
      expect(command.filter.status.operation).toBe(FilterOperation.Equals);
    });

    it("converts the group id to a number", () => {
      const spy = vi
        .spyOn(receiptService, "getReceiptSummaryForGroup")
        .mockReturnValue(of({} as ReceiptSummary) as any);

      service.getReceiptSummaryForGroup("7", 7).subscribe();

      // The caller holds the group id as a route string; the generated client types it numeric, and
      // a string would serialize into the url as-is rather than failing loudly.
      expect(spy.mock.calls[0][0]).toBe(7);
      expect(typeof spy.mock.calls[0][0]).toBe("number");
    });

    it("preserves a configurationGroupId that differs from the group id", () => {
      const spy = vi
        .spyOn(receiptService, "getReceiptSummaryForGroup")
        .mockReturnValue(of({} as ReceiptSummary) as any);

      // The All-group case: the data spans every group, the configuration comes from one of them.
      service.getReceiptSummaryForGroup("1", 42).subscribe();

      expect((spy.mock.calls[0][1] as any).configurationGroupId).toBe(42);
    });

    it("returns the summary from the client untouched", async () => {
      const summary = { enabled: true, configurationGroupId: 1 } as ReceiptSummary;
      vi
        .spyOn(receiptService, "getReceiptSummaryForGroup")
        .mockReturnValue(of(summary) as any);

      const result = await firstValueFrom(service.getReceiptSummaryForGroup("1", 1));

      expect(result).toBe(summary);
    });
  });

  // Date filters go out as the calendar day picked; the server resolves the day
  // in the right zone. Converted on the request only - the persisted filter
  // keeps the datepickers' Dates.
  describe("date filter values on the wire", () => {
    function seedMonthFilter(): void {
      const filter = buildDefaultReceiptFilter();
      filter.createdAt = {
        operation: FilterOperation.Between,
        value: [new Date(2026, 8, 1), new Date(2026, 8, 30, 23, 59, 59)],
      } as any;
      filter.date = { operation: FilterOperation.Equals, value: new Date(2026, 8, 15) } as any;

      store.dispatch(
        new SetReceiptFilterData({ page: 1, pageSize: 25, orderBy: "date", sortDirection: "desc", filter } as any)
      );
    }

    it("sends date values as yyyy-MM-dd on the table request", () => {
      seedMonthFilter();

      const command = service.buildPagedRequestCommand() as any;

      expect(command.filter.createdAt.value).toEqual(["2026-09-01", "2026-09-30"]);
      expect(command.filter.date.value).toBe("2026-09-15");
      const stored = store.selectSnapshot(ReceiptTableState.filterData) as any;
      expect(stored.filter.createdAt.value[0]).toEqual(
        new Date(2026, 8, 1)
      );
    });

    it("sends the same days on the summary request", () => {
      const spy = vi
        .spyOn(receiptService, "getReceiptSummaryForGroup")
        .mockReturnValue(of({} as ReceiptSummary) as any);
      seedMonthFilter();

      service.getReceiptSummaryForGroup("1", 1).subscribe();

      expect((spy.mock.calls[0][1] as any).filter.createdAt.value).toEqual(["2026-09-01", "2026-09-30"]);
    });

    it("converts a widget's own filter too", () => {
      const command = service.buildPagedRequestCommand(undefined, undefined, undefined, undefined, {
        page: 1,
        pageSize: 10,
        filter: { resolvedDate: { operation: FilterOperation.GreaterThan, value: "2026-09-15" } },
      } as any) as any;

      expect(command.filter.resolvedDate.value).toBe("2026-09-15");
    });
  });

  // A custom field condition from a user without app.custom-fields.read 403s
  // the whole request, and the persisted filter is shared by every account on
  // the browser, so the request builders drop them for such a user.
  describe("custom field conditions on the wire", () => {
    const condition = { customFieldId: 4, operation: FilterOperation.Contains, value: "acme" };

    it("sends them for a user who may read the catalog", () => {
      store.dispatch(new SetPermissions([Permission.AppCustomFieldsRead], {}));
      store.dispatch(new SetReceiptCustomFieldFilters([condition]));

      const command = service.buildPagedRequestCommand() as any;

      expect(command.filter.customFields).toEqual([condition]);
    });

    it("drops them for a user who may not, and leaves the stored filter alone", () => {
      store.dispatch(new SetPermissions([], {}));
      store.dispatch(new SetReceiptCustomFieldFilters([condition]));

      const command = service.buildPagedRequestCommand() as any;

      expect("customFields" in command.filter).toBe(false);
      expect(store.selectSnapshot(ReceiptTableState.customFieldFilters)).toEqual([condition]);
    });

    it("drops them from the summary request too", () => {
      const spy = vi
        .spyOn(receiptService, "getReceiptSummaryForGroup")
        .mockReturnValue(of({} as ReceiptSummary) as any);
      store.dispatch(new SetPermissions([], {}));
      store.dispatch(new SetReceiptCustomFieldFilters([condition]));

      service.getReceiptSummaryForGroup("1", 1).subscribe();

      expect("customFields" in (spy.mock.calls[0][1] as any).filter).toBe(false);
    });
  });
});
