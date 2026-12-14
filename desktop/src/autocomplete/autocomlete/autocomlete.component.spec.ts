import type { Mock } from "vitest";
import { CUSTOM_ELEMENTS_SCHEMA } from "@angular/core";
import { ComponentFixture, TestBed } from "@angular/core/testing";
import { FormArray, FormControl, FormGroup, ReactiveFormsModule, Validators, } from "@angular/forms";
import { MatAutocompleteModule, MatAutocompleteSelectedEvent, } from "@angular/material/autocomplete";
import { NgxsModule, Store } from "@ngxs/store";
import { BaseInputComponent } from "../../base-input";
import { AuthState } from "../../store/auth.state";
import { AutocomleteComponent } from "./autocomlete.component";

describe("AutocomleteComponent", () => {
  let component: AutocomleteComponent;
  let fixture: ComponentFixture<AutocomleteComponent>;
  vi.useFakeTimers();

  beforeEach(async () => {
    await TestBed.configureTestingModule({
      imports: [
        BaseInputComponent,
        NgxsModule.forRoot([AuthState]),
        MatAutocompleteModule,
        ReactiveFormsModule,
        AutocomleteComponent,
      ],
      schemas: [CUSTOM_ELEMENTS_SCHEMA],
    }).compileComponents();

    fixture = TestBed.createComponent(AutocomleteComponent);
    component = fixture.componentInstance;
    fixture.detectChanges();
  });

  it("should create", () => {
    expect(component).toBeTruthy();
  });

  it("should filter the options when multiple is false", () => {
    fixture.componentRef.setInput('options', [
      { id: 1, name: "Option 1" },
      { id: 2, name: "Option 2" },
      { id: 3, name: "Option 3" },
    ]);
    fixture.componentRef.setInput('optionFilterKey', "name");

    fixture.componentRef.setInput("multiple", false);
    const result = component._filter("Option 1");
    expect(result).toEqual([{ id: 1, name: "Option 1" }]);
  });

  // it('should filter the options when multiple is true and values are selected', () => {
  //   const service = TestBed.inject(FormBuilder);
  //   component.options = [
  //     { id: 1, name: 'Option 1' },
  //     { id: 2, name: 'Option 2' },
  //     { id: 3, name: 'Option 3' },
  //   ];
  //   component.optionFilterKey = 'name';

  //   fixture.componentRef.setInput("multiple", true);
  //   fixture.componentRef.setInput("inputFormControl", new FormArray([
  //     new FormGroup({
  //       id: new FormControl(2),
  //       name: new FormControl('Option 2'),
  //     }),
  //   ]) as any);

  //   const result = component._filter('Option');
  //   console.log(result);
  //   expect(result).toEqual([
  //     { id: 1, name: 'Option 1' },
  //     { id: 3, name: 'Option 3' },
  //   ]);
  // });

  it("should return an empty array when no options match the filter", () => {
    fixture.componentRef.setInput('options', [
      { id: 1, name: "Option 1" },
      { id: 2, name: "Option 2" },
      { id: 3, name: "Option 3" },
    ]);
    fixture.componentRef.setInput('optionFilterKey', "name");

    fixture.componentRef.setInput("multiple", false);
    const result = component._filter("Non-existing option");
    expect(result).toEqual([]);
  });

  it("re-seeds the single-select display from inputFormControl on syncSingleDisplay", () => {
    fixture.componentRef.setInput("multiple", false);
    component.inputFormControl().setValue(42);
    component.filterFormControl.setValue("");

    component.syncSingleDisplay();

    expect(component.filterFormControl.value).toEqual(42);
  });

  it("leaves the display untouched on syncSingleDisplay in multiple mode", () => {
    fixture.componentRef.setInput("multiple", true);
    fixture.componentRef.setInput("inputFormControl", new FormArray([new FormControl(1)]) as any);
    component.filterFormControl.setValue("stale");

    component.syncSingleDisplay();

    expect(component.filterFormControl.value).toEqual("stale");
  });

  it("should set the selected option value to the inputFormControl in single mode", () => {
    fixture.componentRef.setInput("multiple", false);
    fixture.componentRef.setInput("optionValueKey", "value");

    const event = {
      option: {
        id: "selected-option",
        value: "value",
      },
    } as MatAutocompleteSelectedEvent;

    component.optionSelected(event);

    expect(component.inputFormControl().value).toEqual("value");
  });

  it("should set the selected option value to the inputFormControl in single mode with full object as value", () => {
    fixture.componentRef.setInput("multiple", false);

    const event = {
      option: {
        id: "selected-option",
        value: { id: "id1", name: "Groceries" },
      },
    } as MatAutocompleteSelectedEvent;

    component.optionSelected(event);

    expect(component.inputFormControl().value).toEqual({
      id: "id1",
      name: "Groceries",
    });
  });

  it("should add the selected option value to the inputFormControl as a FormControl instance in multiple mode", () => {
    fixture.componentRef.setInput("multiple", true);
    fixture.componentRef.setInput("optionValueKey", "value");
    fixture.componentRef.setInput("inputFormControl", new FormArray([
      new FormControl("value 1"),
    ]) as any);

    const event = {
      option: {
        id: "selected-option",
        value: "value 2",
      },
    } as MatAutocompleteSelectedEvent;

    component.optionSelected(event);

    expect((component.inputFormControl() as any as FormArray).value).toEqual([
      "value 1",
      "value 2",
    ]);
  });

  it("should add the selected option value to the inputFormControl as a FormControl instance in multiple mode with full object", () => {
    fixture.componentRef.setInput("multiple", true);
    fixture.componentRef.setInput("optionValueKey", "value");
    fixture.componentRef.setInput("inputFormControl", new FormArray([
      new FormGroup({
        id: new FormControl("id0"),
        name: new FormControl("Utilities"),
      }),
    ]) as any);

    const event = {
      option: {
        id: "selected-option",
        value: {
          id: "id1",
          name: "Groceries",
        },
      },
    } as MatAutocompleteSelectedEvent;

    component.optionSelected(event);

    expect((component.inputFormControl() as any as FormArray).value).toEqual([
      {
        id: "id0",
        name: "Utilities",
      },
      {
        id: "id1",
        name: "Groceries",
      },
    ]);
  });

  it("should add a custom option value to the inputFormControl as a FormControl instance in multiple mode with no option value key", () => {
    component.creatableOptionId = "create-option";
    fixture.componentRef.setInput('defaultCreatableObject', { name: "Custom Option" });
    fixture.componentRef.setInput('creatableValueKey', "name");
    fixture.componentRef.setInput("multiple", true);
    fixture.componentRef.setInput("inputFormControl", new FormArray([
      new FormControl("value 1"),
    ]) as any);

    const event = {
      option: {
        id: component.creatableOptionId,
        value: "Custom Option",
      },
    } as MatAutocompleteSelectedEvent;

    component.filterFormControl.setValue("new value");

    component.optionSelected(event);

    expect((component.inputFormControl() as any as FormArray).value).toEqual([
      "value 1",
      {
        name: "new value",
      },
    ]);
  });

  it("should add a custom option value to the inputFormControl as a FormControl instance in multiple mode with option value key", () => {
    component.creatableOptionId = "create-option";
    fixture.componentRef.setInput("optionValueKey", "name");
    fixture.componentRef.setInput("multiple", true);
    fixture.componentRef.setInput("inputFormControl", new FormArray([
      new FormControl("value 1"),
    ]) as any);

    const event = {
      option: {
        id: component.creatableOptionId,
        value: "Custom Option",
      },
    } as MatAutocompleteSelectedEvent;

    component.filterFormControl.setValue("new value");

    component.optionSelected(event);

    expect((component.inputFormControl() as any as FormArray).value).toEqual([
      "value 1",
      "new value",
    ]);
  });

  // The panel handling runs in a setTimeout, so these are the only cases that
  // flush it - every other optionSelected case stops at the FormArray push.
  //
  // Both required viewChildren are stubbed rather than rendered: #inputMultiple
  // sits behind @if (multiple) and the real MatAutocompleteTrigger drives a
  // CDK overlay, neither of which this branch is about.
  // The parent owns the control and calls markAllAsTouched() on a blocked submit; the field must
  // turn red even though the user never touched its inner input (single) or there is no form
  // binding on the chip grid at all (multiple).
  describe("error state follows the bound control", () => {
    function render(control: FormControl | FormArray, multiple: boolean): ComponentFixture<AutocomleteComponent> {
      const errorFixture = TestBed.createComponent(AutocomleteComponent);
      errorFixture.componentRef.setInput("label", "Paid By");
      errorFixture.componentRef.setInput("multiple", multiple);
      errorFixture.componentRef.setInput("inputFormControl", control as FormControl);
      errorFixture.detectChanges();
      return errorFixture;
    }

    // Zoneless: detectChanges() only refreshes views marked dirty, and touching a control marks
    // nothing. In the app the parent's submit click is what schedules the check.
    function refresh(f: ComponentFixture<AutocomleteComponent>): void {
      f.componentRef.changeDetectorRef.markForCheck();
      f.detectChanges();
    }

    function formField(f: ComponentFixture<AutocomleteComponent>): HTMLElement {
      return f.nativeElement.querySelector("mat-form-field");
    }

    function errorText(f: ComponentFixture<AutocomleteComponent>): string {
      return f.nativeElement.querySelector("mat-error")?.textContent?.trim() ?? "";
    }

    it("single select shows the error only once the bound control is touched", () => {
      const control = new FormControl(null, Validators.required);
      const errorFixture = render(control, false);

      expect(formField(errorFixture).classList).not.toContain("mat-form-field-invalid");
      expect(errorText(errorFixture)).toEqual("");

      control.markAsTouched();
      refresh(errorFixture);

      expect(formField(errorFixture).classList).toContain("mat-form-field-invalid");
      expect(errorText(errorFixture)).toEqual("Paid By is required.");
    });

    it("multiple select shows the error once the bound FormArray is touched, and clears on a pick", () => {
      const control = new FormArray<FormControl>([], Validators.required);
      const errorFixture = render(control, true);

      expect(formField(errorFixture).classList).not.toContain("mat-form-field-invalid");

      control.markAsTouched();
      refresh(errorFixture);

      expect(formField(errorFixture).classList).toContain("mat-form-field-invalid");
      expect(errorText(errorFixture)).toEqual("Paid By is required.");

      control.push(new FormControl({ id: 1 }));
      refresh(errorFixture);

      expect(formField(errorFixture).classList).not.toContain("mat-form-field-invalid");
    });
  });

  describe("panel behavior after selecting in multiple mode", () => {
    function selectAnOption(): {
      openPanel: Mock;
      closePanel: Mock;
      blur: Mock;
    } {
      const openPanel = vi.fn();
      const closePanel = vi.fn();
      const blur = vi.fn();

      fixture.componentRef.setInput("multiple", true);
      fixture.componentRef.setInput("inputFormControl", new FormArray([]) as any);
      (component as any).matAutocompleteTrigger = () => ({ openPanel, closePanel });
      (component as any).inputMultiple = () => ({ nativeElement: { blur } });

      // vi.useFakeTimers() is describe-scoped and none of the other
      // optionSelected cases flush, so the queue is carrying their timers -
      // bound to components TestBed has since destroyed. Drop them, or
      // runAllTimers() fires those instead and throws NG0205.
      vi.clearAllTimers();

      component.optionSelected({
        option: { id: "selected-option", value: "value 1" },
      } as MatAutocompleteSelectedEvent);
      vi.runAllTimers();

      return { openPanel, closePanel, blur };
    }

    it("should re-open the panel when the preference is off", () => {
      const { openPanel, closePanel, blur } = selectAnOption();

      expect(openPanel).toHaveBeenCalled();
      expect(closePanel).not.toHaveBeenCalled();
      expect(blur).not.toHaveBeenCalled();
      expect(component.filterFormControl.value).toEqual("");
    });

    it("should close the panel and blur the field when the preference is on", () => {
      const store = TestBed.inject(Store);
      store.reset({
        ...store.snapshot(),
        auth: {
          ...store.snapshot().auth,
          userPreferences: { closeChipSelectOnSelect: true },
        },
      });

      const { openPanel, closePanel, blur } = selectAnOption();

      // Material closes the panel on selection by itself, so the blur is what
      // actually distinguishes this path - without it the trigger re-opens on
      // the focus the input still holds.
      expect(closePanel).toHaveBeenCalled();
      expect(blur).toHaveBeenCalled();
      expect(openPanel).not.toHaveBeenCalled();
      expect(component.filterFormControl.value).toEqual("");
    });
  });
});
