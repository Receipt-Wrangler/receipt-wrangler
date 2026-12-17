import { Component, OnInit, DestroyRef, inject, input, ChangeDetectionStrategy } from "@angular/core";
import { takeUntilDestroyed } from "@angular/core/rxjs-interop";
import { FormArray, FormBuilder, FormGroup, Validators, ReactiveFormsModule } from "@angular/forms";
import { MatDialogRef } from "@angular/material/dialog";
import { Observable, take, tap } from "rxjs";
import { FormMode } from "../../enums/form-mode.enum";
import { FormOption } from "../../interfaces/form-option.interface";
import {
  CustomField,
  CustomFieldOption,
  CustomFieldService,
  CustomFieldType,
  UpsertCustomFieldCommand,
} from "../../open-api/index";
import { SnackbarService } from "../../services/index";
import { trimmedRequiredValidator } from "../../validators/index";
import { DialogComponent } from "../../shared-ui/dialog/dialog.component";
import { FormSectionComponent } from "../../shared-ui/form-section/form-section.component";
import { InputComponent } from "../../input/input/input.component";
import { SelectComponent } from "../../select/select/select.component";
import { DeleteButtonComponent } from "../../shared-ui/delete-button/delete-button.component";
import { DialogFooterComponent } from "../../shared-ui/dialog-footer/dialog-footer.component";
import { AddButtonComponent } from "../../shared-ui/add-button/add-button.component";
import { FormGetPipe } from "../../pipes/form-get.pipe";
import { InputReadonlyPipe } from "../../pipes/input-readonly.pipe";

// Built once and shared by every option control: an option's value is its only
// label, and an update matches options by id to rename them in place, so a blank
// value would keep the id and leave every receipt that selected it showing
// nothing. Trimmed because the API blank-checks after trimming -- plain
// Validators.required would call "   " valid and eat a 400.
const optionValueRequiredValidator = trimmedRequiredValidator();

@Component({
  selector: "app-custom-field-form",
  templateUrl: "./custom-field-form.component.html",
  styleUrl: "./custom-field-form.component.scss",
  changeDetection: ChangeDetectionStrategy.Eager,
  imports: [DialogComponent, ReactiveFormsModule, FormSectionComponent, InputComponent, SelectComponent, DeleteButtonComponent, DialogFooterComponent, AddButtonComponent, FormGetPipe, InputReadonlyPipe]
})
export class CustomFieldFormComponent implements OnInit {
  private readonly destroyRef = inject(DestroyRef);

  public readonly headerText = input<string>("");

  public readonly customField = input<CustomField>();

  public readonly mode = input<FormMode>(FormMode.add);

  public typeOptions: FormOption[] = Object.keys(CustomFieldType).map((key) => {
    return {
      value: (CustomFieldType as any)[key],
      displayValue: key,
    };
  });

  public form!: FormGroup;

  protected readonly CustomFieldType = CustomFieldType;

  protected readonly FormMode = FormMode;

  constructor(
    private customFieldService: CustomFieldService,
    private formBuilder: FormBuilder,
    private matDialogRef: MatDialogRef<CustomFieldFormComponent>,
    private snackbarService: SnackbarService,
  ) {}

  public get options(): CustomFieldOption[] {
    return (this.form.get("options") as FormArray).value;
  }

  // The type is immutable once a custom field exists: a CustomFieldValue is
  // stored in a type-specific column, so re-typing would mis-column every value
  // already recorded against the field. The server rejects it too.
  public get typeReadonly(): boolean {
    return this.mode() !== FormMode.add;
  }

  public ngOnInit(): void {
    this.initForm();
    this.listenForTypeChanges();
  }

  public submit(): void {
    if (!this.form.valid) {
      return;
    }

    const command = this.buildCommand();
    const customField = this.customField();

    const request$: Observable<CustomField> =
      this.mode() === FormMode.edit && customField
        ? this.customFieldService.updateCustomField(customField.id, command)
        : this.customFieldService.createCustomField(command);

    const successMessage =
      this.mode() === FormMode.edit ? "Custom field updated" : "Custom field created";

    request$
      .pipe(
        take(1),
        tap((savedField) => {
          this.snackbarService.success(successMessage);
          // Closes with the saved field (truthy, so "refresh on close" callers are
          // unaffected) so a caller that opened the form to create one can use it
          // without guessing which field is new.
          this.matDialogRef.close(savedField);
        })
      ).subscribe();
  }

  public closeDialog(): void {
    this.matDialogRef.close(false);
  }

  public addOption(): void {
    (this.form.get("options") as FormArray).push(this.buildOption());
  }

  public deleteOption(index: number): void {
    (this.form.get("options") as FormArray).removeAt(index);
  }

  // A saved option cannot be removed, only renamed: CustomFieldValue.SelectValue
  // holds an option id, so deleting one would orphan every receipt that picked
  // it. An option added in this session has no id yet and is safe to drop.
  public canDeleteOption(index: number): boolean {
    if (this.mode() === FormMode.view || this.options.length <= 1) {
      return false;
    }

    return !this.options[index]?.id;
  }

  private buildCommand(): UpsertCustomFieldCommand {
    const { name, type, description, options } = this.form.value;

    return {
      name,
      type,
      description,
      options: (options ?? []).map((option: { id?: number; value: string }) => ({
        // A new option carries no id; the server reads that as "append".
        id: option.id ?? undefined,
        value: option.value,
        customFieldId: this.customField()?.id ?? 0,
      })),
    };
  }

  private initForm(): void {
    this.form = this.formBuilder.group({
      name: [this.customField()?.name, [Validators.required]],
      type: [this.customField()?.type, [Validators.required]],
      description: [this.customField()?.description],
      options: this.formBuilder.array(this.customField()?.options?.map(option => this.buildOption(option)) ?? []),
    });
  }

  private listenForTypeChanges(): void {
    this.form.get("type")?.valueChanges.pipe(
      takeUntilDestroyed(this.destroyRef),
      tap((type) => {
        if (type === CustomFieldType.Select) {
          (this.form.get("options") as FormArray).push(this.buildOption());
          this.form.get("options")?.addValidators(Validators.required);
        } else {
          (this.form.get("options") as FormArray).clear();
          this.form.get("options")?.removeValidators(Validators.required);
          this.form.setErrors(null);
        }
      })
    )
      .subscribe();
  }

  private buildOption(option?: CustomFieldOption): FormGroup {
    return this.formBuilder.group({
      // The real server id, or null for an option that does not exist yet. The
      // template tracks by index, so this never needs to be a synthetic key.
      id: option?.id ?? null,
      value: [option?.value, [optionValueRequiredValidator]],
    });
  }
}
