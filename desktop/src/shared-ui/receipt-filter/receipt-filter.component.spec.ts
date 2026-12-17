import { provideHttpClient, withInterceptorsFromDi, withXhr } from "@angular/common/http";
import { provideHttpClientTesting } from "@angular/common/http/testing";
import { CUSTOM_ELEMENTS_SCHEMA, Component, DestroyRef, ChangeDetectionStrategy } from "@angular/core";
import { ComponentFixture, TestBed } from "@angular/core/testing";
import { By } from "@angular/platform-browser";
import { FormArray, FormGroup, ReactiveFormsModule } from "@angular/forms";
import { MatDialogModule, MatDialogRef, } from "@angular/material/dialog";
import { Store } from "@ngxs/store";
import { of } from "rxjs";
import { SetReceiptFilter } from "src/store/receipt-table.actions";
import { defaultReceiptFilter, } from "src/store/receipt-table.state";
import { Category, CustomField, CustomFieldType, FilterOperation, ReceiptCustomFieldFilter, ReceiptStatus, Tag } from "../../open-api";
import { provideTestStore } from "../../store/test-store";
import { applyFormCommand } from "../../utils/index";
import { buildCustomFieldFilterArray, buildCustomFieldFilterRow } from "../../utils/custom-field-filter-form";
import { buildReceiptFilterForm } from "../../utils/receipt-filter";
import { CustomFieldFiltersComponent } from "./custom-field-filters/custom-field-filters.component";
import { OperationsPipe } from "./operations.pipe";
import { ReceiptFilterComponent } from "./receipt-filter.component";
import { provideRouter } from "@angular/router";
import { provideNgxMask } from "ngx-mask";

// The dashboard widgets embed the filter with a footer of their own.
@Component({
  template: `
    <app-receipt-filter [footerTemplate]="footer"></app-receipt-filter>
    <ng-template #footer><span>widget footer</span></ng-template>
  `,
  changeDetection: ChangeDetectionStrategy.Eager,
  imports: [ReceiptFilterComponent],
})
class FooterHostComponent {}

describe("ReceiptFilterComponent", () => {
  let component: ReceiptFilterComponent;
  let fixture: ComponentFixture<ReceiptFilterComponent>;
  let store: Store;

  const filledFilter = {
    date: {
      operation: FilterOperation.Equals,
      value: "2023-01-06",
    },
    name: {
      operation: FilterOperation.Equals,
      value: "hello world",
    },
    amount: {
      operation: FilterOperation.GreaterThan,
      value: 12.05,
    },
    paidBy: {
      operation: FilterOperation.Contains,
      value: [1],
    },
    categories: {
      operation: FilterOperation.Contains,
      value: [2],
    },
    tags: {
      operation: FilterOperation.Contains,
      value: [3, 4],
    },
    status: {
      operation: FilterOperation.Contains,
      value: [ReceiptStatus.Open],
    },
    group: {
      operation: FilterOperation.Contains,
      value: [1],
    },
    resolvedDate: {
      operation: FilterOperation.GreaterThan,
      value: "2023-01-06",
    },
    createdAt: {
      operation: FilterOperation.GreaterThan,
      value: "2023-01-06",
    },
  };

  beforeEach(() => {
    TestBed.configureTestingModule({
      schemas: [CUSTOM_ELEMENTS_SCHEMA],
      imports: [
        MatDialogModule,
        ReactiveFormsModule, ReceiptFilterComponent, OperationsPipe],
      providers: [
        provideNgxMask(),
        provideTestStore(),
        provideRouter([]),
        {
          provide: MatDialogRef,
          useValue: {
            close: (value: any) => { },
          },
        },
        provideHttpClient(withXhr(), withInterceptorsFromDi()),
        provideHttpClientTesting(),
      ]
    });

    store = TestBed.inject(Store);
    fixture = TestBed.createComponent(ReceiptFilterComponent);
    component = fixture.componentInstance;
    fixture.detectChanges();
  });

  it("should create", () => {
    expect(component).toBeTruthy();
  });

  it("uses the category/tag options provided as inputs", () => {
    const categories = [{ id: 2, name: "Groceries" }] as Category[];
    const tags = [{ id: 3, name: "Reimbursable" }] as Tag[];

    fixture.componentRef.setInput("categories", categories);
    fixture.componentRef.setInput("tags", tags);
    component.ngOnInit();

    expect(component.categories()).toBe(categories);
    expect(component.tags()).toBe(tags);
  });

  it("should init form with no default initial data", () => {
    const destroyRef = TestBed.inject(DestroyRef);

    fixture.componentRef.setInput("parentForm", buildReceiptFilterForm({}, destroyRef));
    component.ngOnInit();

    expect(component.parentForm().value).toEqual(defaultReceiptFilter);
  });

  it("should init form with initial data", () => {
    store.reset({
      receiptTable: {
        filter: filledFilter,
      },
    });

    const destroyRef = TestBed.inject(DestroyRef);

    fixture.componentRef.setInput("parentForm", buildReceiptFilterForm(filledFilter, destroyRef));
    component.ngOnInit();

    expect(component.parentForm().value).toEqual(filledFilter);
  });

  it("should reset form", () => {
    store.reset({
      receiptTable: {
        filter: filledFilter,
      },
    });

    component.formCommand.subscribe((formCommand) => {
      applyFormCommand(component.parentForm(), formCommand);
    });

    const destroyRef = TestBed.inject(DestroyRef);

    fixture.componentRef.setInput("parentForm", buildReceiptFilterForm(filledFilter, destroyRef));
    component.ngOnInit();

    expect(component.parentForm().value).toEqual(filledFilter);

    component.resetFilter();
    expect(component.parentForm().value).toEqual(defaultReceiptFilter);
  });

  it("should set form in state and close dialog", () => {
    const dialogRefSpy = vi.spyOn(
      TestBed.inject(MatDialogRef<ReceiptFilterComponent>),
      "close"
    );
    const storeRefSpy = vi.spyOn(store, "dispatch").mockReturnValue(of(undefined));

    component.submitButtonClicked();

    expect(storeRefSpy).toHaveBeenCalledWith(
      new SetReceiptFilter({ ...component.parentForm().value, customFields: [] })
    );
    expect(dialogRefSpy).toHaveBeenCalledWith(true);
  });

  describe("custom fields", () => {
    const catalog: CustomField[] = [
      { id: 1, name: "Project Code", type: CustomFieldType.Text, createdAt: "" },
      { id: 5, name: "Reimbursed", type: CustomFieldType.Boolean, createdAt: "" },
    ];
    const stored: ReceiptCustomFieldFilter[] = [{ customFieldId: 1, operation: FilterOperation.Contains, value: "PRJ" }];

    /** The receipts table's form: the built-in rows plus the `customFields` array. */
    function buildTableForm(conditions = stored) {
      const destroyRef = TestBed.inject(DestroyRef);
      const form = buildReceiptFilterForm({}, destroyRef);
      form.addControl("customFields", buildCustomFieldFilterArray(conditions, catalog, destroyRef));
      return form;
    }

    function render(form: FormGroup, customFieldCatalog: CustomField[] | null) {
      const localFixture = TestBed.createComponent(ReceiptFilterComponent);
      localFixture.componentRef.setInput("parentForm", form);
      localFixture.componentRef.setInput("customFieldCatalog", customFieldCatalog);
      localFixture.detectChanges();
      return localFixture;
    }

    const appliedCount = (localFixture: ComponentFixture<ReceiptFilterComponent>) =>
      localFixture.nativeElement.querySelector('[data-testid="receipt-filter-applied-count"]')?.textContent?.trim();

    it("is hidden without a catalog, as on the dashboard widgets", () => {
      const localFixture = render(buildTableForm(), null);

      expect(localFixture.nativeElement.querySelector("app-custom-field-filters")).toBeNull();
      expect(localFixture.nativeElement.textContent).not.toContain("Receipt Fields");
    });

    it("is hidden when the form has no customFields array", () => {
      const localFixture = render(buildReceiptFilterForm({}, TestBed.inject(DestroyRef)), catalog);

      expect(localFixture.nativeElement.querySelector("app-custom-field-filters")).toBeNull();
    });

    // Manage Custom Fields navigates, and a router navigation leaves a dialog open.
    it("closes the dialog when the section's Manage link is used", () => {
      const close = vi.spyOn(TestBed.inject(MatDialogRef<ReceiptFilterComponent>), "close");
      const localFixture = render(buildTableForm(), catalog);

      localFixture.debugElement
        .query(By.directive(CustomFieldFiltersComponent))
        .componentInstance.manageCustomFields.emit();

      expect(close).toHaveBeenCalledWith(false);
    });

    it("shows beside the built-in rows, under their own heading", () => {
      const localFixture = render(buildTableForm(), catalog);

      expect(localFixture.nativeElement.querySelector("app-custom-field-filters")).not.toBeNull();
      expect(localFixture.nativeElement.textContent).toContain("Receipt Fields");
    });

    it("applies the complete rows in wire form and leaves out incomplete ones", () => {
      const form = buildTableForm([
        ...stored,
        { customFieldId: 5, operation: FilterOperation.Equals, value: null },
      ]);
      const localFixture = render(form, catalog);
      const dispatch = vi.spyOn(store, "dispatch").mockReturnValue(of(undefined));

      form.get("customFields")!.get([1, "condition", "value"])!.setValue(false);
      localFixture.componentInstance.submitButtonClicked();

      expect((dispatch.mock.calls[0][0] as SetReceiptFilter).data.customFields).toEqual([
        ...stored,
        { customFieldId: 5, operation: FilterOperation.Equals, value: false },
      ]);
    });

    it("carries the stored conditions across when the section is not shown", () => {
      store.reset({ ...store.snapshot(), receiptTable: { ...store.snapshot().receiptTable, filter: { customFields: stored } } });
      const dispatch = vi.spyOn(store, "dispatch").mockReturnValue(of(undefined));

      component.submitButtonClicked();

      expect((dispatch.mock.calls[0][0] as SetReceiptFilter).data.customFields).toEqual(stored);
    });

    it("counts what Apply would leave applied, as the table badge does", async () => {
      const form = buildTableForm([]);
      const localFixture = render(form, catalog);

      expect(appliedCount(localFixture)).toBe("No filters applied");

      form.get("name.value")!.setValue("Coffee");
      await localFixture.whenStable();
      expect(appliedCount(localFixture)).toBe("1 filter applied");

      (form.get("customFields") as FormArray).push(
        buildCustomFieldFilterRow(catalog[0], stored[0], TestBed.inject(DestroyRef))
      );
      await localFixture.whenStable();
      expect(appliedCount(localFixture)).toBe("2 filters applied");
    });

    it("does not show the count under a caller's own footer", () => {
      const localFixture = TestBed.createComponent(FooterHostComponent);
      localFixture.detectChanges();

      expect(
        localFixture.nativeElement.querySelector('[data-testid="receipt-filter-applied-count"]')
      ).toBeNull();
    });

    it("clears the custom rows on reset", () => {
      const form = buildTableForm();
      const localFixture = render(form, catalog);
      localFixture.componentInstance.formCommand.subscribe((command) => applyFormCommand(form, command));

      localFixture.componentInstance.resetFilter();

      expect((form.get("customFields") as FormArray).length).toBe(0);
      expect(form.value.name).toEqual(defaultReceiptFilter.name);
    });
  });

  it("renders the group field only when showGroupFilter is true", () => {
    const destroyRef = TestBed.inject(DestroyRef);

    const countListRows = (showGroupFilter: boolean): number => {
      const localFixture = TestBed.createComponent(ReceiptFilterComponent);
      localFixture.componentRef.setInput("parentForm", buildReceiptFilterForm({}, destroyRef));
      localFixture.componentRef.setInput("showGroupFilter", showGroupFilter);
      localFixture.detectChanges();
      // The rows are the shared app-filter-field; CUSTOM_ELEMENTS_SCHEMA keeps
      // it unrendered here, so the inner controls it projects are not in the DOM.
      return localFixture.nativeElement.querySelectorAll("app-filter-field[type='list']").length;
    };

    // The group field is the only additional list row gated on the flag.
    expect(countListRows(true)).toBe(countListRows(false) + 1);
  });

  // The form can outlive the filter component (dashboard widgets, reports), so
  // the auto-selection listener has to end with the component, not the form.
  it("stops auto-selecting an operation once the component is destroyed", () => {
    const form = buildReceiptFilterForm({}, TestBed.inject(DestroyRef));
    const localFixture = TestBed.createComponent(ReceiptFilterComponent);
    localFixture.componentRef.setInput("parentForm", form);
    localFixture.detectChanges();

    form.get("name.value")!.setValue("Coffee");
    expect(form.get("name.operation")!.value).toBeTruthy();

    localFixture.destroy();
    form.get("name.operation")!.setValue(null);
    form.get("name.value")!.setValue("Tea");

    expect(form.get("name.operation")!.value).toBeNull();
  });

  it("defaults showGroupFilter to false", () => {
    expect(component.showGroupFilter()).toBe(false);
  });

  it("should close dialog on cancel", () => {
    const dialogRefSpy = vi.spyOn(
      TestBed.inject(MatDialogRef<ReceiptFilterComponent>),
      "close"
    );
    component.cancelButtonClicked();

    expect(dialogRefSpy).toHaveBeenCalledWith(false);
  });
});
