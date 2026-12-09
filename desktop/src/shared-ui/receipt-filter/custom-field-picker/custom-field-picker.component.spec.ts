import { provideZonelessChangeDetection } from "@angular/core";
import { ComponentFixture, TestBed } from "@angular/core/testing";
import { Router, provideRouter } from "@angular/router";
import { provideNgxMask } from "ngx-mask";
import { CustomField, CustomFieldType } from "../../../open-api";
import { provideTestStore } from "../../../store/test-store";
import { CustomFieldPickerComponent, CustomFieldPickerToggle } from "./custom-field-picker.component";

function field(id: number, name: string, type: CustomFieldType): CustomField {
  return { id, name, type, createdAt: "", options: [] };
}

// Fetched newest-name-first, as the catalog request orders it.
const CATALOG = [
  field(5, "Reimbursed", CustomFieldType.Boolean),
  field(1, "Project Code", CustomFieldType.Text),
  field(2, "Mileage Cost", CustomFieldType.Currency),
  field(4, "Department", CustomFieldType.Select),
];

describe("CustomFieldPickerComponent", () => {
  let component: CustomFieldPickerComponent;
  let fixture: ComponentFixture<CustomFieldPickerComponent>;
  let toggles: CustomFieldPickerToggle[];
  let clears: number;

  beforeEach(async () => {
    await TestBed.configureTestingModule({
      imports: [CustomFieldPickerComponent],
      // app-input reads the currency settings and binds a mask; app-button binds
      // [routerLink].
      providers: [provideZonelessChangeDetection(), provideRouter([]), provideNgxMask(), provideTestStore()],
    }).compileComponents();

    fixture = TestBed.createComponent(CustomFieldPickerComponent);
    component = fixture.componentInstance;
    fixture.componentRef.setInput("catalog", CATALOG);
    fixture.componentRef.setInput("selectedIds", [2]);

    toggles = [];
    clears = 0;
    component.fieldToggled.subscribe((toggle) => toggles.push(toggle));
    component.clearAll.subscribe(() => (clears += 1));

    await fixture.whenStable();
  });

  const query = (testId: string): HTMLElement[] =>
    Array.from(fixture.nativeElement.querySelectorAll(`[data-testid="${testId}"]`));

  const optionNames = () => query("custom-field-picker-option").map((option) => option.textContent?.trim());

  const checkbox = (name: string): HTMLInputElement => {
    const option = query("custom-field-picker-option").find((el) => el.textContent?.trim() === name);
    return option!.querySelector("input[type=checkbox]") as HTMLInputElement;
  };

  it("is a labelled dialog", () => {
    const panel = query("custom-field-picker")[0];

    expect(panel.getAttribute("role")).toBe("dialog");
    expect(fixture.nativeElement.querySelector(`#${panel.getAttribute("aria-labelledby")}`).textContent).toContain(
      "Add Custom Field Filters"
    );
  });

  it("lists the catalog alphabetically, whatever order it was fetched in", () => {
    expect(optionNames()).toEqual(["Department", "Mileage Cost", "Project Code", "Reimbursed"]);
  });

  it("describes each option by its type, in the filter's own words", () => {
    const describedBy = checkbox("Reimbursed").getAttribute("aria-describedby");

    expect(fixture.nativeElement.querySelector(`#${describedBy}`).textContent.trim()).toBe("Yes/No");
  });

  it("checks the fields that already have a row and counts them", () => {
    expect(checkbox("Mileage Cost").checked).toBe(true);
    expect(checkbox("Department").checked).toBe(false);
    expect(query("custom-field-picker-count")[0].textContent?.trim()).toBe("1 of 4 selected");
  });

  it("reports a field checked or unchecked", async () => {
    checkbox("Department").click();
    checkbox("Mileage Cost").click();
    await fixture.whenStable();

    expect(toggles).toEqual([
      { field: CATALOG[3], selected: true },
      { field: CATALOG[2], selected: false },
    ]);
  });

  it("offers Clear all only when something is selected", async () => {
    const clear = () => query("custom-field-picker-clear")[0].querySelector("button") as HTMLButtonElement;

    clear().click();
    expect(clears).toBe(1);

    fixture.componentRef.setInput("selectedIds", []);
    await fixture.whenStable();

    expect(clear().disabled).toBe(true);
  });

  it("filters by name, ignoring case", async () => {
    component.search.setValue("  MILE ");
    await fixture.whenStable();

    expect(optionNames()).toEqual(["Mileage Cost"]);
  });

  it("says when a search matches nothing", async () => {
    component.search.setValue("zzz");
    await fixture.whenStable();

    expect(optionNames()).toEqual([]);
    expect(query("custom-field-picker-empty")[0].textContent?.trim()).toBe("No custom fields match “zzz”");
  });

  it("filters by type", async () => {
    component.typeFilter.set(CustomFieldType.Select);
    await fixture.whenStable();

    expect(optionNames()).toEqual(["Department"]);
  });

  it("says when a type has no fields", async () => {
    fixture.componentRef.setInput("catalog", [field(1, "Project Code", CustomFieldType.Text)]);
    component.typeFilter.set(CustomFieldType.Boolean);
    await fixture.whenStable();

    expect(query("custom-field-picker-empty")[0].textContent?.trim()).toBe("No Yes/No custom fields yet");
  });

  it("offers every type, plus All, as a tab", () => {
    expect(component.tabs.map((tab) => tab.label)).toEqual(["All", "Text", "Date", "Select", "Currency", "Yes/No"]);
  });

  it("at the limit, only lets the user uncheck", async () => {
    fixture.componentRef.setInput("atLimit", true);
    await fixture.whenStable();

    expect(checkbox("Mileage Cost").disabled).toBe(false);
    expect(checkbox("Department").disabled).toBe(true);
  });

  it("links to Manage Custom Fields", () => {
    const navigate = vi.spyOn(TestBed.inject(Router), "navigateByUrl").mockResolvedValue(true);

    (query("custom-field-picker-manage")[0].querySelector("button") as HTMLButtonElement).click();

    expect(navigate.mock.calls[0][0].toString()).toBe("/custom-fields");
  });

  it("tells the host Manage was clicked, so it can close what is open over the page", () => {
    vi.spyOn(TestBed.inject(Router), "navigateByUrl").mockResolvedValue(true);
    const manage = vi.fn();
    component.manage.subscribe(manage);

    (query("custom-field-picker-manage")[0].querySelector("button") as HTMLButtonElement).click();

    expect(manage).toHaveBeenCalledTimes(1);
  });
});
