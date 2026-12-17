import type { Mock } from "vitest";
import { provideHttpClient, withInterceptorsFromDi, withXhr } from "@angular/common/http";
import { provideHttpClientTesting } from "@angular/common/http/testing";
import { CUSTOM_ELEMENTS_SCHEMA } from "@angular/core";
import { ComponentFixture, TestBed } from "@angular/core/testing";
import { ReactiveFormsModule } from "@angular/forms";
import { MatDialogModule, MatDialogRef } from "@angular/material/dialog";
import { MatSnackBarModule } from "@angular/material/snack-bar";
import { of } from "rxjs";
import { FormMode } from "../../enums/form-mode.enum";
import { CustomFieldOption, CustomFieldService, CustomFieldType } from "../../open-api";
import { SnackbarService } from "../../services";

import { CustomFieldFormComponent } from "./custom-field-form.component";
import { provideStore } from "@ngxs/store";
import { provideNgxMask } from "ngx-mask";
import { provideRouter } from "@angular/router";

describe("CustomFieldFormComponent", () => {
  let component: CustomFieldFormComponent;
  let fixture: ComponentFixture<CustomFieldFormComponent>;
  let customFieldService: CustomFieldService;
  let snackbarService: SnackbarService;
  let matDialogRef: MatDialogRef<CustomFieldFormComponent>;

  beforeEach(async () => {
    await TestBed.configureTestingModule({
      imports: [
        MatDialogModule,
        MatSnackBarModule,
        ReactiveFormsModule,
        CustomFieldFormComponent
      ],
      providers: [
        provideRouter([]),
        provideNgxMask(),
        provideStore([]),
        {
          provide: MatDialogRef,
          useValue: {
            close: vi.fn()
          }
        },
        {
          provide: CustomFieldService,
          useValue: {
            createCustomField: vi.fn().mockReturnValue(of({ id: 41, name: "Test Field" })),
            updateCustomField: vi.fn().mockReturnValue(of({ id: 7, name: "Renamed Field" }))
          }
        },
        {
          provide: SnackbarService,
          useValue: {
            success: vi.fn()
          }
        },
        provideHttpClient(withXhr(), withInterceptorsFromDi()),
        provideHttpClientTesting()
      ],
      schemas: [CUSTOM_ELEMENTS_SCHEMA]
    }).compileComponents();

    fixture = TestBed.createComponent(CustomFieldFormComponent);
    component = fixture.componentInstance;
    customFieldService = TestBed.inject(CustomFieldService);
    snackbarService = TestBed.inject(SnackbarService);
    matDialogRef = TestBed.inject(MatDialogRef);

    fixture.detectChanges();
  });

  it("should create", () => {
    expect(component).toBeTruthy();
  });

  it("should initialize form with default values", () => {
    component.ngOnInit();

    expect(component.form.value).toEqual({
      name: null,
      type: null,
      description: null,
      options: []
    });
  });

  it("should initialize form with customField values when provided", () => {
    const customField: any = {
      id: 1,
      name: "Test Field",
      type: CustomFieldType.Text,
      description: "This is a test field",
      options: []
    };

    fixture.componentRef.setInput("customField", customField);
    component.ngOnInit();

    expect(component.form.value).toEqual({
      name: "Test Field",
      type: CustomFieldType.Text,
      description: "This is a test field",
      options: []
    });
  });

  it("should initialize form with options when customField has options", () => {
    const options: CustomFieldOption[] = [
      { id: 1, value: "Option 1", customFieldId: 1 } as any,
      { id: 2, value: "Option 2", customFieldId: 1 } as any
    ];

    const customField: any = {
      id: 1,
      name: "Test Field",
      type: CustomFieldType.Select,
      description: "This is a select field",
      options: options
    };

    fixture.componentRef.setInput("customField", customField);
    component.ngOnInit();

    expect(component.form.get("options")?.value.length).toBe(2);
    expect(component.form.get("options")?.value[0].value).toBe("Option 1");
    expect(component.form.get("options")?.value[1].value).toBe("Option 2");
  });

  it("should add options array when type changes to Select", () => {
    component.ngOnInit();

    // Change type to Select
    component.form.get("type")?.setValue(CustomFieldType.Select);

    expect(component.form.get("options")?.value.length).toBe(1);
  });

  it("should clear options array when type changes from Select to another type", () => {
    component.ngOnInit();

    // First set to Select to add options
    component.form.get("type")?.setValue(CustomFieldType.Select);
    expect(component.form.get("options")?.value.length).toBe(1);

    // Then change to Text
    component.form.get("type")?.setValue(CustomFieldType.Text);

    expect(component.form.get("options")?.value.length).toBe(0);
  });

  it("should add a new option when addOption() is called", () => {
    component.ngOnInit();
    component.form.get("type")?.setValue(CustomFieldType.Select);
    const initialOptionsCount = component.form.get("options")?.value.length || 0;

    component.addOption();

    expect(component.form.get("options")?.value.length).toBe(initialOptionsCount + 1);
  });

  it("should delete an option when deleteOption() is called", () => {
    component.ngOnInit();
    component.form.get("type")?.setValue(CustomFieldType.Select);
    component.addOption(); // Now we have 2 options

    component.deleteOption(0);

    expect(component.form.get("options")?.value.length).toBe(1);
  });

  it("should call createCustomField when form is submitted", () => {
    component.ngOnInit();
    component.form.patchValue({
      name: "Test Field",
      type: CustomFieldType.Text,
      description: "Test description"
    });

    component.submit();

    expect(customFieldService.createCustomField).toHaveBeenCalledWith({
      name: "Test Field",
      type: CustomFieldType.Text,
      description: "Test description",
      options: []
    });
  });

  it("should show success message and close dialog with the created field when form is submitted successfully", () => {
    component.ngOnInit();
    component.form.patchValue({
      name: "Test Field",
      type: CustomFieldType.Text,
      description: "Test description"
    });

    component.submit();

    expect(snackbarService.success).toHaveBeenCalledWith("Custom field created");
    // The saved field, so a caller that opened the form to create one (the
    // receipt filter's empty state) knows which field is new.
    expect(matDialogRef.close).toHaveBeenCalledWith({ id: 41, name: "Test Field" });
  });

  it("should close dialog when closeDialog is called", () => {
    component.closeDialog();

    expect(matDialogRef.close).toHaveBeenCalledWith(false);
  });

  it("should not submit when form is invalid", () => {
    component.ngOnInit();
    // Name is required but not set

    component.submit();

    expect(customFieldService.createCustomField).not.toHaveBeenCalled();
    expect(snackbarService.success).not.toHaveBeenCalled();
    expect(matDialogRef.close).not.toHaveBeenCalled();
  });

  it("should set type options correctly", () => {
    expect(component.typeOptions.length).toBe(Object.keys(CustomFieldType).length);
    expect(component.typeOptions[0].displayValue).toBeTruthy();
    expect(component.typeOptions[0].value).toBeTruthy();
  });

  it("should add validators to options when type is Select", () => {
    component.ngOnInit();
    component.form.get("type")?.setValue(CustomFieldType.Select);

    expect(component.form.get("options")?.hasValidator).toBeTruthy();
  });

  it("should remove validators from options when type changes from Select", () => {
    component.ngOnInit();
    component.form.get("type")?.setValue(CustomFieldType.Select);
    component.form.get("type")?.setValue(CustomFieldType.Text);

    expect(component.form.get("options")?.validator).toBeNull();
  });
  describe("edit mode", () => {
    const selectCustomField: any = {
      id: 7,
      name: "Test Field",
      type: CustomFieldType.Select,
      description: "This is a select field",
      options: [
        { id: 1, value: "Option 1", customFieldId: 7 },
        { id: 2, value: "Option 2", customFieldId: 7 }
      ]
    };

    it("should call updateCustomField with the field id when submitted", () => {
      fixture.componentRef.setInput("customField", {
        id: 7,
        name: "Test Field",
        type: CustomFieldType.Text,
        description: "This is a test field",
        options: []
      } as any);
      fixture.componentRef.setInput("mode", FormMode.edit);
      component.ngOnInit();

      component.form.patchValue({ name: "Renamed Field", description: "Updated" });
      component.submit();

      expect(customFieldService.updateCustomField).toHaveBeenCalledWith(7, {
        name: "Renamed Field",
        type: CustomFieldType.Text,
        description: "Updated",
        options: []
      });
      expect(customFieldService.createCustomField).not.toHaveBeenCalled();
      expect(snackbarService.success).toHaveBeenCalledWith("Custom field updated");
      expect(matDialogRef.close).toHaveBeenCalledWith({ id: 7, name: "Renamed Field" });
    });

    it("should carry real option ids so a rename cannot orphan a stored value", () => {
      fixture.componentRef.setInput("customField", selectCustomField);
      fixture.componentRef.setInput("mode", FormMode.edit);
      component.ngOnInit();

      (component.form.get("options") as any).at(0).patchValue({ value: "Renamed Option" });
      component.submit();

      expect(customFieldService.updateCustomField).toHaveBeenCalledWith(7, {
        name: "Test Field",
        type: CustomFieldType.Select,
        description: "This is a select field",
        options: [
          { id: 1, value: "Renamed Option", customFieldId: 7 },
          { id: 2, value: "Option 2", customFieldId: 7 }
        ]
      });
    });

    it("should send a newly added option without an id so the server appends it", () => {
      fixture.componentRef.setInput("customField", selectCustomField);
      fixture.componentRef.setInput("mode", FormMode.edit);
      component.ngOnInit();

      component.addOption();
      (component.form.get("options") as any).at(2).patchValue({ value: "Option 3" });
      component.submit();

      const command = (customFieldService.updateCustomField as Mock).mock.calls[0][1];
      expect(command.options[2]).toEqual({ id: undefined, value: "Option 3", customFieldId: 7 });
    });

    it("should not allow deleting a persisted option", () => {
      fixture.componentRef.setInput("customField", selectCustomField);
      fixture.componentRef.setInput("mode", FormMode.edit);
      component.ngOnInit();

      expect(component.canDeleteOption(0)).toBe(false);
      expect(component.canDeleteOption(1)).toBe(false);
    });

    it("should allow deleting an option added in this session", () => {
      fixture.componentRef.setInput("customField", selectCustomField);
      fixture.componentRef.setInput("mode", FormMode.edit);
      component.ngOnInit();

      component.addOption();

      expect(component.canDeleteOption(2)).toBe(true);
    });

    it("should lock the type", () => {
      fixture.componentRef.setInput("customField", selectCustomField);
      fixture.componentRef.setInput("mode", FormMode.edit);
      component.ngOnInit();

      expect(component.typeReadonly).toBe(true);
    });
  });

  describe("view mode", () => {
    it("should lock the type and allow no option deletion", () => {
      fixture.componentRef.setInput("customField", {
        id: 7,
        name: "Test Field",
        type: CustomFieldType.Select,
        description: "",
        options: [
          { id: 1, value: "Option 1", customFieldId: 7 },
          { id: 2, value: "Option 2", customFieldId: 7 }
        ]
      } as any);
      fixture.componentRef.setInput("mode", FormMode.view);
      component.ngOnInit();

      expect(component.typeReadonly).toBe(true);
      expect(component.canDeleteOption(0)).toBe(false);
    });

    it("should not render the dialog footer", () => {
      fixture.componentRef.setInput("customField", {
        id: 7,
        name: "Test Field",
        type: CustomFieldType.Text,
        description: "",
        options: []
      } as any);
      fixture.componentRef.setInput("mode", FormMode.view);
      fixture.detectChanges();

      expect(
        fixture.nativeElement.querySelector("app-dialog-footer")
      ).toBeNull();
    });
  });

  describe("add mode", () => {
    it("should leave the type editable", () => {
      component.ngOnInit();

      expect(component.typeReadonly).toBe(false);
    });

    it("should allow deleting an option once more than one exists", () => {
      component.ngOnInit();
      component.form.get("type")?.setValue(CustomFieldType.Select);
      component.addOption();

      expect(component.canDeleteOption(0)).toBe(true);
    });
  });
  describe("option values are required", () => {
    // An update renames options in place by id, so a blank value would keep the
    // id and leave every receipt that selected it showing no label.
    it("is invalid while an appended option has no value", () => {
      component.ngOnInit();
      component.form.patchValue({ name: "Test Field" });
      component.form.get("type")?.setValue(CustomFieldType.Select);

      expect(component.form.valid).toBe(false);

      component.submit();

      expect(customFieldService.createCustomField).not.toHaveBeenCalled();
    });

    it("treats a whitespace-only value as blank", () => {
      component.ngOnInit();
      component.form.patchValue({ name: "Test Field" });
      component.form.get("type")?.setValue(CustomFieldType.Select);
      (component.form.get("options") as any).at(0).patchValue({ value: "   " });

      expect(component.form.valid).toBe(false);
    });

    it("becomes valid once every option has a value", () => {
      component.ngOnInit();
      component.form.patchValue({ name: "Test Field" });
      component.form.get("type")?.setValue(CustomFieldType.Select);
      (component.form.get("options") as any).at(0).patchValue({ value: "Option 1" });

      expect(component.form.valid).toBe(true);

      component.submit();

      expect(customFieldService.createCustomField).toHaveBeenCalled();
    });

    it("blocks an edit that blanks an existing option", () => {
      fixture.componentRef.setInput("customField", {
        id: 7,
        name: "Test Field",
        type: CustomFieldType.Select,
        description: "",
        options: [
          { id: 1, value: "Option 1", customFieldId: 7 },
          { id: 2, value: "Option 2", customFieldId: 7 }
        ]
      } as any);
      fixture.componentRef.setInput("mode", FormMode.edit);
      component.ngOnInit();

      (component.form.get("options") as any).at(0).patchValue({ value: "" });
      component.submit();

      expect(component.form.valid).toBe(false);
      expect(customFieldService.updateCustomField).not.toHaveBeenCalled();
    });
  });
});
