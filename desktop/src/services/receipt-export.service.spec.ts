import { provideHttpClient, withInterceptorsFromDi, withXhr } from "@angular/common/http";
import { provideHttpClientTesting } from "@angular/common/http/testing";
import { TestBed } from "@angular/core/testing";
import { Store } from "@ngxs/store";
import { EMPTY } from "rxjs";
import { ExportService, FilterOperation, Permission, ReceiptPagedRequestCommand } from "../open-api";
import { SetPermissions } from "../store/auth.state.actions";
import { provideTestStore } from "../store/test-store";

import { ReceiptExportService } from "./receipt-export.service";

describe("ReceiptExportService", () => {
  let service: ReceiptExportService;
  let store: Store;

  beforeEach(() => {
    TestBed.configureTestingModule({
      providers: [
        provideHttpClient(withXhr(), withInterceptorsFromDi()),
        provideHttpClientTesting(),
        provideTestStore(),
      ]
    });
    service = TestBed.inject(ReceiptExportService);
    store = TestBed.inject(Store);
  });

  it("should be created", () => {
    expect(service).toBeTruthy();
  });

  // The export takes the same filter as the table, so it drops custom field
  // conditions for a user who may not filter by them: one would 403 the export.
  describe("custom field conditions on the wire", () => {
    const condition = { customFieldId: 4, operation: FilterOperation.Contains, value: "acme" };

    function exportWithCondition(): { sent: any; command: ReceiptPagedRequestCommand } {
      const spy = vi.spyOn(TestBed.inject(ExportService), "exportReceiptsForGroup").mockReturnValue(EMPTY);
      const command = { page: 3, pageSize: 25, filter: { customFields: [condition] } } as ReceiptPagedRequestCommand;

      service.exportReceiptsFromFilter("1", command);

      return { sent: spy.mock.calls[0][2], command };
    }

    it("sends them for a user who may read the catalog", () => {
      store.dispatch(new SetPermissions([Permission.AppCustomFieldsRead], {}));

      const { sent } = exportWithCondition();

      expect(sent.filter.customFields).toEqual([condition]);
      expect(sent.page).toBe(1);
      expect(sent.pageSize).toBe(-1);
    });

    it("drops them for a user who may not, and leaves the caller's filter alone", () => {
      store.dispatch(new SetPermissions([], {}));

      const { sent, command } = exportWithCondition();

      expect("customFields" in sent.filter).toBe(false);
      expect(command.filter?.customFields).toEqual([condition]);
    });
  });
});
