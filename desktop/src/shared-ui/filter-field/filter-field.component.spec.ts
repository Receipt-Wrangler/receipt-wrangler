import { CUSTOM_ELEMENTS_SCHEMA, getDebugNode } from "@angular/core";
import { ComponentFixture, TestBed } from "@angular/core/testing";
import { FormControl, FormGroup, ReactiveFormsModule } from "@angular/forms";
import { NgxsModule, Store } from "@ngxs/store";
import { SystemSettingsState } from "src/store/system-settings.state";
import { SetTimeZone } from "src/store/system-settings.state.actions";
import { UserState } from "src/store/user.state";
import { FilterOperation } from "../../open-api";
import { OperationsPipe } from "../receipt-filter/operations.pipe";
import { FilterFieldComponent } from "./filter-field.component";
import { provideNgxMask } from "ngx-mask";

describe("FilterFieldComponent", () => {
  let fixture: ComponentFixture<FilterFieldComponent>;
  let component: FilterFieldComponent;

  const buildForm = (operation: FilterOperation | null, value: any = null): FormGroup =>
    new FormGroup({
      field: new FormGroup({
        operation: new FormControl(operation),
        value: Array.isArray(value)
          ? new FormGroup({
            0: new FormControl(value[0]),
            1: new FormControl(value[1]),
          })
          : new FormControl(value),
      }),
    });

  const render = (type: string, operation: FilterOperation | null, value: any = null) => {
    fixture = TestBed.createComponent(FilterFieldComponent);
    component = fixture.componentInstance;
    fixture.componentRef.setInput("parentForm", buildForm(operation, value));
    fixture.componentRef.setInput("fieldName", "field");
    fixture.componentRef.setInput("type", type);
    fixture.componentRef.setInput("label", "Started At");
    fixture.detectChanges();
    return fixture.nativeElement as HTMLElement;
  };

  beforeEach(async () => {
    await TestBed.configureTestingModule({
      imports: [ReactiveFormsModule, NgxsModule.forRoot([SystemSettingsState, UserState]), FilterFieldComponent, OperationsPipe],
      providers: [provideNgxMask()],
      schemas: [CUSTOM_ELEMENTS_SCHEMA],
    }).compileComponents();
  });

  it("should create", () => {
    render("text", null);
    expect(component).toBeTruthy();
  });

  it("renders the control matching the field type, plus an Operation select", () => {
    const cases: { type: string; selector: string }[] = [
      { type: "text", selector: "app-input" },
      { type: "number", selector: "app-input" },
      { type: "date", selector: "app-datepicker" },
      { type: "list", selector: "app-autocomlete" },
      { type: "users", selector: "app-user-autocomplete" },
    ];

    cases.forEach(({ type, selector }) => {
      const element = render(type, null);

      expect(element.querySelectorAll(selector).length).toBe(1);
      expect(element.querySelectorAll("app-select").length).toBe(1);
    });
  });

  it("renders a yes/no select for a boolean field", () => {
    const element = render("boolean", null);
    const selects = Array.from(element.querySelectorAll("app-select")).map(
      (select) => getDebugNode(select)!.componentInstance
    );

    expect(selects.length).toBe(2);
    expect(selects[0].label()).toBe("Started At");
    expect(selects[0].options()).toEqual([true, false]);
    expect(selects[0].optionsDisplayArray()).toEqual(["Yes", "No"]);
    expect(selects[1].options()).toEqual([FilterOperation.Equals]);
  });

  it("names the range slots after rangeLabel when one is given", () => {
    const element = render("date", FilterOperation.Between, [null, null]);
    const labels = () =>
      Array.from(element.querySelectorAll("app-datepicker")).map(
        (picker) => getDebugNode(picker)!.componentInstance.label()
      );

    expect(labels()).toEqual(["Start Started At", "End Started At"]);

    fixture.componentRef.setInput("rangeLabel", "Trip Date");
    fixture.detectChanges();

    expect(labels()).toEqual(["Start Trip Date", "End Trip Date"]);
  });

  it("renders a two-slot range for BETWEEN", () => {
    const element = render("date", FilterOperation.Between, [null, null]);

    expect(element.querySelectorAll("app-datepicker").length).toBe(2);
    expect(element.textContent).toContain("and");
  });

  // WITHIN_CURRENT_MONTH carries no value, so the two datepickers only show the
  // range it implies and must never be editable.
  it("renders the implied range read-only for WITHIN_CURRENT_MONTH", () => {
    const element = render("date", FilterOperation.WithinCurrentMonth);

    expect(element.querySelectorAll("app-datepicker").length).toBe(2);
    expect(component.startOfMonthFormControl.disabled).toBe(true);
    expect(component.endOfTodayFormControl.disabled).toBe(true);
  });

  // The server resolves WITHIN_CURRENT_MONTH in the app zone: at 9PM Sep 30 in
  // New York (Oct 1 UTC) the implied range is still September.
  it("shows the WITHIN_CURRENT_MONTH range from the app zone's today", () => {
    vi.useFakeTimers();
    vi.setSystemTime(new Date("2026-10-01T01:00:00Z"));
    try {
      TestBed.inject(Store).dispatch(new SetTimeZone("America/New_York"));
      render("date", FilterOperation.WithinCurrentMonth);

      expect(component.startOfMonthFormControl.value).toEqual(new Date(2026, 8, 1));
      expect(component.endOfTodayFormControl.value).toEqual(new Date(2026, 8, 30, 23, 59, 59, 999));
    } finally {
      vi.useRealTimers();
    }
  });
});
