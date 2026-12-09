import { OverlayContainer } from "@angular/cdk/overlay";
import { DestroyRef, provideZonelessChangeDetection } from "@angular/core";
import { ComponentFixture, TestBed } from "@angular/core/testing";
import { FormArray } from "@angular/forms";
import { MatDialog } from "@angular/material/dialog";
import { provideRouter } from "@angular/router";
import { Store } from "@ngxs/store";
import { provideNgxMask } from "ngx-mask";
import { of, throwError } from "rxjs";
import { MAX_CUSTOM_FIELD_FILTERS } from "../../../constants/custom-field-filter.constant";
import { CustomFieldFormComponent } from "../../../custom-fields/custom-field-form/custom-field-form.component";
import { FormMode } from "../../../enums/form-mode.enum";
import { CustomField, CustomFieldService, CustomFieldType, Permission } from "../../../open-api";
import { SetPermissions } from "../../../store/auth.state.actions";
import { provideTestStore } from "../../../store/test-store";
import { mockDialogRef } from "../../../testing/dialog-ref.testing";
import { CustomFieldFilterRow, buildCustomFieldFilterRow } from "../../../utils/custom-field-filter-form";
import { CustomFieldFiltersComponent } from "./custom-field-filters.component";

function field(id: number, name: string, type: CustomFieldType): CustomField {
  return { id, name, type, createdAt: "", options: [] };
}

const CATALOG = [
  field(1, "Project Code", CustomFieldType.Text),
  field(2, "Mileage Cost", CustomFieldType.Currency),
  field(5, "Reimbursed", CustomFieldType.Boolean),
];

describe("CustomFieldFiltersComponent", () => {
  let component: CustomFieldFiltersComponent;
  let fixture: ComponentFixture<CustomFieldFiltersComponent>;
  let formArray: FormArray<CustomFieldFilterRow>;
  let overlay: HTMLElement;
  let matDialog: { open: ReturnType<typeof vi.fn> };
  let customFieldService: { getPagedCustomFields: ReturnType<typeof vi.fn> };

  async function create(catalog: CustomField[], permissions: string[] = [Permission.AppCustomFieldsCreate]) {
    matDialog = { open: vi.fn() };
    customFieldService = { getPagedCustomFields: vi.fn() };

    await TestBed.configureTestingModule({
      imports: [CustomFieldFiltersComponent],
      providers: [
        provideZonelessChangeDetection(),
        provideRouter([]),
        provideNgxMask(),
        provideTestStore(),
        { provide: MatDialog, useValue: matDialog },
        { provide: CustomFieldService, useValue: customFieldService },
      ],
    }).compileComponents();

    TestBed.inject(Store).dispatch(new SetPermissions(permissions, {}));

    formArray = new FormArray<CustomFieldFilterRow>([]);
    fixture = TestBed.createComponent(CustomFieldFiltersComponent);
    component = fixture.componentInstance;
    fixture.componentRef.setInput("formArray", formArray);
    fixture.componentRef.setInput("catalog", catalog);
    overlay = TestBed.inject(OverlayContainer).getContainerElement();
    await fixture.whenStable();
  }

  const byTestId = (root: HTMLElement, testId: string): HTMLElement | null =>
    root.querySelector(`[data-testid="${testId}"]`);

  const allByTestId = (root: HTMLElement, testId: string): HTMLElement[] =>
    Array.from(root.querySelectorAll(`[data-testid="${testId}"]`));

  const host = () => fixture.nativeElement as HTMLElement;

  const trigger = () => byTestId(host(), "receipt-filter-custom-field-add")!.querySelector("button") as HTMLButtonElement;

  const subtitle = () => byTestId(host(), "receipt-filter-custom-fields")!.textContent ?? "";

  async function openPanel() {
    trigger().click();
    await fixture.whenStable();
  }

  async function toggle(target: CustomField, selected = true) {
    component.fieldToggled({ field: target, selected });
    await fixture.whenStable();
  }

  describe("with no custom fields in the app", () => {
    it("invites the user to create one", async () => {
      await create([]);

      expect(subtitle()).toContain("Track extra details on receipts, like Project Code, and filter by them");
      expect(byTestId(host(), "custom-field-filters-count")).toBeNull();
    });

    it("opens the empty state rather than the picker", async () => {
      await create([]);
      await openPanel();

      const empty = byTestId(overlay, "custom-field-filters-empty")!;
      expect(empty.getAttribute("role")).toBe("dialog");
      expect(empty.textContent).toContain("No custom fields yet");
      expect(byTestId(overlay, "custom-field-picker")).toBeNull();
      expect(trigger().getAttribute("aria-expanded")).toBe("true");
      expect(trigger().getAttribute("aria-haspopup")).toBe("dialog");
    });

    it("offers Create Custom Field only to a user who may create one", async () => {
      await create([], []);
      await openPanel();

      expect(byTestId(overlay, "custom-field-filters-create")).toBeNull();
      expect(byTestId(overlay, "custom-field-filters-empty")!.textContent).toContain(
        "Ask an administrator to create one."
      );
    });

    it("closes on Not Now", async () => {
      await create([]);
      await openPanel();

      (byTestId(overlay, "custom-field-filters-not-now")!.querySelector("button") as HTMLButtonElement).click();
      await fixture.whenStable();

      expect(byTestId(overlay, "custom-field-filters-empty")).toBeNull();
      expect(trigger().getAttribute("aria-expanded")).toBe("false");
    });

    it("creates a field in the Add Custom Field dialog and adds it as a row", async () => {
      await create([]);
      const created = field(9, "Vendor ID", CustomFieldType.Text);
      const dialogRef = mockDialogRef({ afterClosed: of(created) });
      matDialog.open.mockReturnValue(dialogRef);
      customFieldService.getPagedCustomFields.mockReturnValue(of({ data: [created] }));
      const emitted: CustomField[][] = [];
      component.catalogChange.subscribe((catalog) => emitted.push(catalog));

      await openPanel();
      (byTestId(overlay, "custom-field-filters-create")!.querySelector("button") as HTMLButtonElement).click();
      await fixture.whenStable();

      expect(matDialog.open).toHaveBeenCalledWith(CustomFieldFormComponent, expect.anything());
      expect(dialogRef.inputs).toEqual({ headerText: "Add Custom Field", mode: FormMode.add });
      expect(emitted).toEqual([[created]]);
      expect(formArray.getRawValue().map((row) => row.customFieldId)).toEqual([9]);
      expect(allByTestId(host(), "custom-field-filter-row")).toHaveLength(1);
      expect(byTestId(overlay, "custom-field-filters-empty")).toBeNull();
    });

    it("still adds the created field when refreshing the catalog fails", async () => {
      await create([]);
      const created = field(9, "Vendor ID", CustomFieldType.Text);
      matDialog.open.mockReturnValue(mockDialogRef({ afterClosed: of(created) }));
      customFieldService.getPagedCustomFields.mockReturnValue(throwError(() => new Error("offline")));
      const emitted: CustomField[][] = [];
      component.catalogChange.subscribe((catalog) => emitted.push(catalog));

      component.createCustomField();
      await fixture.whenStable();

      expect(emitted).toEqual([[created]]);
      expect(formArray.getRawValue().map((row) => row.customFieldId)).toEqual([9]);
    });

    it("adds nothing when the dialog is cancelled", async () => {
      await create([]);
      matDialog.open.mockReturnValue(mockDialogRef({ afterClosed: of(undefined) }));

      component.createCustomField();
      await fixture.whenStable();

      expect(customFieldService.getPagedCustomFields).not.toHaveBeenCalled();
      expect(formArray.length).toBe(0);
    });
  });

  describe("with custom fields", () => {
    beforeEach(async () => {
      await create(CATALOG);
    });

    it("says how many are available while none is added", () => {
      expect(subtitle()).toContain("3 available");
    });

    it("opens the picker over the catalog", async () => {
      await openPanel();

      expect(byTestId(overlay, "custom-field-picker")).not.toBeNull();
      expect(allByTestId(overlay, "custom-field-picker-option")).toHaveLength(3);
    });

    it("closes the picker and passes Manage on to its host", async () => {
      const manage = vi.fn();
      component.manageCustomFields.subscribe(manage);
      await openPanel();

      component.manageClicked();
      await fixture.whenStable();

      expect(manage).toHaveBeenCalledTimes(1);
      expect(byTestId(overlay, "custom-field-picker")).toBeNull();
    });

    it("adds a row per picked field, labelled with its name and type", async () => {
      const addButton = byTestId(host(), "receipt-filter-custom-field-add");

      await toggle(CATALOG[1]);
      await toggle(CATALOG[2]);

      expect(formArray.length).toBe(2);
      expect(subtitle()).toContain("Only the fields you add here are filtered on.");
      expect(byTestId(host(), "custom-field-filters-count")!.textContent).toContain("2");
      const labels = allByTestId(host(), "custom-field-filter-row").map((row) => row.textContent ?? "");
      expect(labels[0]).toContain("Mileage Cost · Currency");
      expect(labels[1]).toContain("Reimbursed · Yes/No");
      // The popover's anchor is the same element before and after the first row.
      expect(byTestId(host(), "receipt-filter-custom-field-add")).toBe(addButton);
    });

    it("does not add a field twice", async () => {
      await toggle(CATALOG[0]);
      await toggle(CATALOG[0]);

      expect(formArray.length).toBe(1);
    });

    it("removes the row of an unchecked field", async () => {
      await toggle(CATALOG[0]);
      await toggle(CATALOG[1]);
      await toggle(CATALOG[0], false);

      expect(formArray.getRawValue().map((row) => row.customFieldId)).toEqual([2]);
    });

    it("removes a row from its own remove button", async () => {
      await toggle(CATALOG[0]);
      await toggle(CATALOG[1]);

      const remove = allByTestId(host(), "custom-field-filter-remove")[0].querySelector("button") as HTMLButtonElement;
      expect(remove.getAttribute("aria-label")).toBe("Remove Project Code filter");
      remove.click();
      await fixture.whenStable();

      expect(formArray.getRawValue().map((row) => row.customFieldId)).toEqual([2]);
      expect(allByTestId(host(), "custom-field-filter-row")).toHaveLength(1);
    });

    it("clears every row", async () => {
      await toggle(CATALOG[0]);
      await toggle(CATALOG[1]);

      component.clearAll();
      await fixture.whenStable();

      expect(formArray.length).toBe(0);
      expect(byTestId(host(), "custom-field-filters-count")).toBeNull();
    });

    it("renders rows the host seeded", async () => {
      formArray.push(buildCustomFieldFilterRow(CATALOG[0], null, TestBed.inject(DestroyRef)));
      await fixture.whenStable();

      expect(allByTestId(host(), "custom-field-filter-row")).toHaveLength(1);
    });

    it("stops adding at the server's cap", async () => {
      const many = Array.from({ length: MAX_CUSTOM_FIELD_FILTERS + 1 }, (_, index) =>
        field(index + 100, `Field ${index}`, CustomFieldType.Text)
      );
      fixture.componentRef.setInput("catalog", many);
      await fixture.whenStable();

      for (const target of many) {
        component.fieldToggled({ field: target, selected: true });
      }
      await fixture.whenStable();

      expect(formArray.length).toBe(MAX_CUSTOM_FIELD_FILTERS);
      expect(component.atLimit()).toBe(true);
    });
  });
});
