import { Component, DestroyRef, OnInit, TemplateRef, computed, inject, input, output, signal, ChangeDetectionStrategy } from "@angular/core";
import { takeUntilDestroyed } from "@angular/core/rxjs-interop";
import { FormArray, FormGroup } from "@angular/forms";
import { MatDialogRef } from "@angular/material/dialog";
import { Store } from "@ngxs/store";
import { startWith, take, tap } from "rxjs";
import { RECEIPT_FILTER_FIELDS, RECEIPT_STATUS_OPTIONS } from "src/constants";
import { SetReceiptFilter } from "src/store/receipt-table.actions";
import { ReceiptTableState } from "src/store/receipt-table.state";
import { setupAutoOperationSelection } from "src/utils/filter-form";
import {
  CustomFieldFilterRowValue,
  countActiveReceiptFilterEntries,
  toCustomFieldFilterConditions,
} from "src/utils/receipt-custom-field-filter";
import { FormCommand } from "../../form/index";
import { Category, CustomField, Tag } from "../../open-api";
import { GroupState } from "../../store";
import { DialogComponent } from "../dialog/dialog.component";
import { NgTemplateOutlet } from "@angular/common";
import { FilterFieldComponent } from "../filter-field/filter-field.component";
import { DialogFooterComponent } from "../dialog-footer/dialog-footer.component";
import { ButtonComponent } from "../../button/button/button.component";
import { FormSectionComponent } from "../form-section/form-section.component";
import { CustomFieldFiltersComponent } from "./custom-field-filters/custom-field-filters.component";

@Component({
  selector: "app-receipt-filter",
  templateUrl: "./receipt-filter.component.html",
  styleUrls: ["./receipt-filter.component.scss"],
  changeDetection: ChangeDetectionStrategy.Eager,
  imports: [
    DialogComponent,
    NgTemplateOutlet,
    FilterFieldComponent,
    DialogFooterComponent,
    ButtonComponent,
    FormSectionComponent,
    CustomFieldFiltersComponent,
  ]
})
export class ReceiptFilterComponent implements OnInit {
  public readonly headerText = input<string>("");

  public readonly footerTemplate = input<TemplateRef<any>>();

  public readonly isOpen = input<boolean>(true);

  public readonly inDialog = input<boolean>(true);

  public readonly parentForm = input<FormGroup>(new FormGroup({}));

  public readonly basePath = input<string>("");

  public readonly formCommand = output<FormCommand>();

  public readonly formInitialized = output<FormGroup>();

  public receiptStatusOptions = RECEIPT_STATUS_OPTIONS;

  // Sourced from the selected group's grant-filtered AppData catalog by the
  // caller (set imperatively for the dialog, bound for the inline dashboard use)
  // rather than the admin-only global GET /category and GET /tag endpoints.
  public readonly categories = input<Category[]>([]);

  public readonly tags = input<Tag[]>([]);

  // Only rendered on the "All groups" view (the caller sets it from
  // group.isAllGroup); hidden on single-group and dashboard-widget views, where
  // the view is already pinned to one group.
  public readonly showGroupFilter = input<boolean>(false);

  // The user's own groups (minus the synthetic "All" group) — the selectable
  // set for the group filter.
  public groups = this.store.selectSignal(GroupState.groupsWithoutAll);

  /**
   * The custom field catalog, which opts this filter into its Custom Fields
   * section. Only the receipts table passes one, and only for a user who may
   * read the catalog; `null` (the default, and the dashboard widgets) renders
   * exactly the built-in rows. The section also needs the `customFields`
   * FormArray, which that caller adds to the form beside the catalog.
   */
  public readonly customFieldCatalog = input<CustomField[] | null>(null);

  /** Forwarded from the section, after it refreshed the catalog. */
  public readonly customFieldCatalogChange = output<CustomField[]>();

  public readonly customFieldsArray = computed(
    () => (this.parentForm().get(`${this.basePath()}customFields`) as FormArray | null) ?? null
  );

  public readonly showCustomFields = computed(
    () => !!this.customFieldCatalog() && !!this.customFieldsArray()
  );

  /**
   * What Apply would leave applied, counted exactly as the receipts table's
   * Filter badge counts it, so the two agree after Apply.
   */
  public readonly filtersAppliedCount = signal(0);

  public readonly filtersAppliedLabel = computed(() => {
    const count = this.filtersAppliedCount();

    if (count === 0) {
      return "No filters applied";
    }

    return count === 1 ? "1 filter applied" : `${count} filters applied`;
  });

  private readonly destroyRef = inject(DestroyRef);

  constructor(
    private store: Store,
    private dialogRef: MatDialogRef<ReceiptFilterComponent>
  ) {}

  public ngOnInit(): void {
    // RECEIPT_FILTER_FIELDS is the shared definition of every filter field's
    // label and operation type, so these rows and the filter chips that describe
    // them cannot drift apart.
    setupAutoOperationSelection(this.parentForm(), this.basePath(), RECEIPT_FILTER_FIELDS, this.destroyRef);

    // Only the default footer shows the count, and only the dialog (whose form
    // is the filter itself, at the root) renders the default footer.
    if (!this.footerTemplate()) {
      this.parentForm()
        .valueChanges.pipe(startWith(null), takeUntilDestroyed(this.destroyRef))
        .subscribe(() => this.filtersAppliedCount.set(this.countFiltersApplied()));
    }
  }

  public resetFilter(): void {
    this.formCommand.emit({
      path: `${this.basePath()}`,
      command: "reset",
    });
    this.formCommand.emit({
      path: `${this.basePath()}paidBy.value`,
      command: "clear",
    });
    this.formCommand.emit({
      path: `${this.basePath()}categories.value`,
      command: "clear",
    });
    this.formCommand.emit({
      path: `${this.basePath()}tags.value`,
      command: "clear",
    });
    this.formCommand.emit({
      path: `${this.basePath()}status.value`,
      command: "clear",
    });
    this.formCommand.emit({
      path: `${this.basePath()}group.value`,
      command: "clear",
    });
    // Only the receipts table's form has the array; the dashboard widgets'
    // forms do not, and a command on a missing path would throw.
    if (this.customFieldsArray()) {
      this.formCommand.emit({
        path: `${this.basePath()}customFields`,
        command: "clear",
      });
    }
  }

  public submitButtonClicked(): void {
    const filter = {
      ...this.parentForm().value,
      customFields: this.customFieldConditionsToApply(),
    };

    if (this.parentForm().valid) {
      this.store
        .dispatch(new SetReceiptFilter(filter))
        .pipe(
          take(1),
          tap(() => {
            this.dialogRef.close(true);
          })
        )
        .subscribe();
    } else {
      this.parentForm().markAllAsTouched();
    }
  }

  public cancelButtonClicked(): void {
    this.dialogRef.close(false);
  }

  /**
   * With the section shown: its complete rows, in wire form (incomplete rows
   * are omitted rather than sent to come back a 400).
   *
   * Without it the dialog never saw the conditions, so the stored ones are
   * carried across untouched. The persisted filter is shared by every account
   * on the browser, and a user who may not read the catalog must not wipe
   * conditions another account saved just by applying a filter. Their requests
   * drop them anyway (`withPermittedCustomFieldFilters`).
   */
  private customFieldConditionsToApply() {
    if (this.showCustomFields()) {
      return toCustomFieldFilterConditions(this.customFieldRowValues());
    }

    return [...this.store.selectSnapshot(ReceiptTableState.customFieldFilters)];
  }

  private countFiltersApplied(): number {
    const customCount = this.showCustomFields()
      ? toCustomFieldFilterConditions(this.customFieldRowValues()).length
      : 0;

    return countActiveReceiptFilterEntries(this.parentForm().value) + customCount;
  }

  private customFieldRowValues(): CustomFieldFilterRowValue[] {
    return (this.customFieldsArray()?.getRawValue() ?? []) as CustomFieldFilterRowValue[];
  }
}
