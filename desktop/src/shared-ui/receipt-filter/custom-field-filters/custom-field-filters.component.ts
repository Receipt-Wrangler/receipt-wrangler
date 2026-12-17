import { A11yModule } from "@angular/cdk/a11y";
import { ConnectedPosition, OverlayModule } from "@angular/cdk/overlay";
import { Component, DestroyRef, OnInit, computed, inject, input, linkedSignal, output, signal, ChangeDetectionStrategy } from "@angular/core";
import { takeUntilDestroyed } from "@angular/core/rxjs-interop";
import { FormArray } from "@angular/forms";
import { MatDialog } from "@angular/material/dialog";
import { MatIcon } from "@angular/material/icon";
import { Store } from "@ngxs/store";
import { EMPTY, catchError, of, switchMap, take, tap } from "rxjs";
import { ButtonComponent } from "../../../button/button/button.component";
import {
  CUSTOM_FIELD_FILTER_FIELD_TYPES,
  CUSTOM_FIELD_TYPE_FILTER_LABELS,
  MAX_CUSTOM_FIELD_FILTERS,
} from "../../../constants/custom-field-filter.constant";
import { DEFAULT_DIALOG_CONFIG } from "../../../constants/dialog.constant";
import { CustomFieldFormComponent } from "../../../custom-fields/custom-field-form/custom-field-form.component";
import { FormMode } from "../../../enums/form-mode.enum";
import { CustomField, CustomFieldService, CustomFieldType, Permission } from "../../../open-api";
import { fetchCustomFieldCatalog } from "../../../resolvers/custom-field.resolver";
import { AuthState } from "../../../store/auth.state";
import { CustomFieldFilterRow, buildCustomFieldFilterRow } from "../../../utils/custom-field-filter-form";
import { setDialogInputs } from "../../../utils/dialog-inputs";
import { AddButtonComponent } from "../../add-button/add-button.component";
import { BadgeComponent } from "../../badge/badge.component";
import { FilterFieldComponent } from "../../filter-field/filter-field.component";
import { FormSectionComponent } from "../../form-section/form-section.component";
import { CustomFieldPickerComponent, CustomFieldPickerToggle } from "../custom-field-picker/custom-field-picker.component";

/** One rendered row: its form group and what the row's editor needs to know about its field. */
interface CustomFieldFilterRowView {
  row: CustomFieldFilterRow;
  field: CustomField;
  label: string;
  filterType: string;
}

/**
 * The Filter Receipts dialog's "Custom Fields" section: one filter row per
 * custom field the user chose to filter on, added and removed through the
 * "Add Custom Field Filters" picker.
 *
 * It edits the `customFields` FormArray the host built (see
 * `buildCustomFieldFilterArray`); it never submits. Only the receipts table
 * shows it, and only to a user who may read the custom field catalog.
 */
@Component({
  selector: "app-custom-field-filters",
  templateUrl: "./custom-field-filters.component.html",
  styleUrls: ["./custom-field-filters.component.scss"],
  changeDetection: ChangeDetectionStrategy.Eager,
  imports: [
    A11yModule,
    AddButtonComponent,
    BadgeComponent,
    ButtonComponent,
    CustomFieldPickerComponent,
    FilterFieldComponent,
    FormSectionComponent,
    MatIcon,
    OverlayModule,
  ],
})
export class CustomFieldFiltersComponent implements OnInit {
  public readonly formArray = input.required<FormArray<CustomFieldFilterRow>>();

  public readonly catalog = input.required<CustomField[]>();

  /**
   * The catalog after this section refreshed it — after the user created a
   * field from the empty state — so the host can name the new field's chip.
   */
  public readonly catalogChange = output<CustomField[]>();

  /** The picker's Manage link is navigating away: close whatever holds this section. */
  public readonly manageCustomFields = output<void>();

  /**
   * Follows the bound catalog, but a field created from the empty state lands
   * here at once, without waiting for the host to bind it back.
   */
  public readonly fields = linkedSignal(() => this.catalog());

  public readonly panelOpen = signal(false);

  /**
   * The add button sits just after the section heading, at the dialog's left,
   * so the panel opens rightwards from it, below when there is room and above
   * otherwise. The end-aligned pair is the fallback for a narrow window.
   */
  public readonly panelPositions: ConnectedPosition[] = [
    { originX: "start", originY: "bottom", overlayX: "start", overlayY: "top", offsetY: 4 },
    { originX: "start", originY: "top", overlayX: "start", overlayY: "bottom", offsetY: -4 },
    { originX: "end", originY: "bottom", overlayX: "end", overlayY: "top", offsetY: 4 },
    { originX: "end", originY: "top", overlayX: "end", overlayY: "bottom", offsetY: -4 },
  ];

  public readonly emptyTitleId = "custom-field-filters-empty-title";

  public readonly canCreateCustomField = this.store.selectSignal(
    AuthState.hasAppPermission(Permission.AppCustomFieldsCreate)
  );

  /**
   * The FormArray is not reactive and this app is zoneless, so the rows are
   * re-read whenever its value changes. A push, a removal and a clear all emit.
   */
  private readonly formVersion = signal(0);

  public readonly rows = computed<CustomFieldFilterRowView[]>(() => {
    this.formVersion();
    const fieldsById = new Map(this.fields().map((field) => [field.id, field]));

    return this.formArray().controls.flatMap((row) => {
      const field = fieldsById.get(row.controls.customFieldId.value);
      if (!field) {
        return [];
      }

      return [{
        row,
        field,
        label: `${field.name} · ${CUSTOM_FIELD_TYPE_FILTER_LABELS[field.type]}`,
        filterType: CUSTOM_FIELD_FILTER_FIELD_TYPES[field.type],
      }];
    });
  });

  public readonly selectedIds = computed(() => this.rows().map((view) => view.field.id));

  public readonly atLimit = computed(() => this.rows().length >= MAX_CUSTOM_FIELD_FILTERS);

  public readonly subtitle = computed(() => {
    if (this.fields().length === 0) {
      return "Track extra details on receipts, like Project Code, and filter by them";
    }

    return this.rows().length === 0
      ? `${this.fields().length} available`
      : "Only the fields you add here are filtered on. Add as many as you need.";
  });

  protected readonly CustomFieldType = CustomFieldType;

  private readonly destroyRef = inject(DestroyRef);

  constructor(
    private store: Store,
    private matDialog: MatDialog,
    private customFieldService: CustomFieldService,
  ) {}

  public ngOnInit(): void {
    this.formArray()
      .valueChanges.pipe(takeUntilDestroyed(this.destroyRef))
      .subscribe(() => this.formVersion.update((version) => version + 1));
  }

  public togglePanel(): void {
    this.panelOpen.update((open) => !open);
  }

  /** Focus returns to the trigger: the focus trap restores it on destroy. */
  public closePanel(): void {
    this.panelOpen.set(false);
  }

  public manageClicked(): void {
    this.closePanel();
    this.manageCustomFields.emit();
  }

  public fieldToggled({ field, selected }: CustomFieldPickerToggle): void {
    if (selected) {
      this.addRow(field);
    } else {
      this.removeField(field.id);
    }
  }

  public clearAll(): void {
    this.formArray().clear();
  }

  public removeRow(row: CustomFieldFilterRow): void {
    const index = this.formArray().controls.indexOf(row);
    if (index >= 0) {
      this.formArray().removeAt(index);
    }
  }

  /**
   * Opens the app's own Add Custom Field dialog over the filter. A saved field
   * is added as a row straight away, from a refreshed catalog so the row has
   * the field exactly as the server stored it (options and their ids included).
   */
  public createCustomField(): void {
    this.closePanel();

    const dialogRef = this.matDialog.open(CustomFieldFormComponent, DEFAULT_DIALOG_CONFIG);
    setDialogInputs(dialogRef, {
      headerText: "Add Custom Field",
      mode: FormMode.add,
    });

    dialogRef
      .afterClosed()
      .pipe(
        take(1),
        switchMap((saved?: CustomField | boolean) => {
          const savedId = typeof saved === "object" ? saved?.id : undefined;
          if (!savedId) {
            return EMPTY;
          }

          return fetchCustomFieldCatalog(this.customFieldService).pipe(
            // The field is saved either way, so a failed refresh still adds
            // it, as the dialog returned it. The interceptor reports the error.
            catchError(() => of([...this.fields().filter((field) => field.id !== savedId), saved as CustomField])),
            tap((catalog) => {
              this.fields.set(catalog);
              this.catalogChange.emit(catalog);

              const created = catalog.find((field) => field.id === savedId);
              if (created) {
                this.addRow(created);
              }
            })
          );
        }),
        takeUntilDestroyed(this.destroyRef)
      )
      .subscribe();
  }

  private addRow(field: CustomField): void {
    if (this.atLimit() || this.selectedIds().includes(field.id)) {
      return;
    }

    this.formArray().push(buildCustomFieldFilterRow(field, null, this.destroyRef));
  }

  private removeField(customFieldId: number): void {
    const row = this.formArray().controls.find(
      (control) => control.controls.customFieldId.value === customFieldId
    );
    if (row) {
      this.removeRow(row);
    }
  }
}
