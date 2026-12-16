import { A11yModule } from "@angular/cdk/a11y";
import { Component, computed, input, output, signal, ChangeDetectionStrategy } from "@angular/core";
import { toSignal } from "@angular/core/rxjs-interop";
import { FormControl } from "@angular/forms";
import { MatCheckbox } from "@angular/material/checkbox";
import { ButtonComponent } from "../../../button/button/button.component";
import {
  CUSTOM_FIELD_FILTER_TYPE_ORDER,
  CUSTOM_FIELD_TYPE_FILTER_LABELS,
} from "../../../constants/custom-field-filter.constant";
import { InputComponent } from "../../../input/input/input.component";
import { CustomField, CustomFieldType } from "../../../open-api";
import { FilterBarComponent } from "../../filter-bar/filter-bar.component";
import { FilterTab } from "../../filter-bar/filter-tab.interface";

const ALL_TYPES = "all";

export interface CustomFieldPickerToggle {
  field: CustomField;
  selected: boolean;
}

/**
 * The "Add Custom Field Filters" panel: a searchable, type-filterable checklist
 * of the custom field catalog. Checking a field adds a filter row for it and
 * unchecking removes that row.
 *
 * Presentational: it renders the catalog and the ids already added, and reports
 * toggles. The section that owns the filter rows hosts it in a CDK overlay and
 * owns the open state, Escape and the backdrop.
 *
 * A checklist rather than a `mat-menu` / `cdkMenu`: a menu's key manager only
 * tracks menu items, so the search field and the type filter would be
 * unreachable by keyboard (see the month stepper for the same reasoning).
 */
@Component({
  selector: "app-custom-field-picker",
  templateUrl: "./custom-field-picker.component.html",
  styleUrls: ["./custom-field-picker.component.scss"],
  changeDetection: ChangeDetectionStrategy.Eager,
  imports: [A11yModule, ButtonComponent, FilterBarComponent, InputComponent, MatCheckbox],
})
export class CustomFieldPickerComponent {
  public readonly catalog = input.required<CustomField[]>();

  /** The fields that already have a filter row. */
  public readonly selectedIds = input.required<number[]>();

  /** At the server's cap on conditions: only unchecking is offered. */
  public readonly atLimit = input<boolean>(false);

  public readonly fieldToggled = output<CustomFieldPickerToggle>();

  public readonly clearAll = output<void>();

  /**
   * "Manage Custom Fields" was clicked. The link navigates by itself; this lets
   * the host close what is open over the page, which a router navigation does
   * not do (MatDialog's closeOnNavigation only reacts to history popstate).
   */
  public readonly manage = output<void>();

  public readonly titleId = "custom-field-picker-title";

  public readonly search = new FormControl("", { nonNullable: true });

  public readonly query = toSignal(this.search.valueChanges, { initialValue: "" });

  public readonly typeFilter = signal<string>(ALL_TYPES);

  public readonly tabs: FilterTab[] = [
    { value: ALL_TYPES, label: "All" },
    ...CUSTOM_FIELD_FILTER_TYPE_ORDER.map((type) => ({
      value: type,
      label: CUSTOM_FIELD_TYPE_FILTER_LABELS[type],
    })),
  ];

  public readonly selectedIdSet = computed(() => new Set(this.selectedIds()));

  public readonly selectedCount = computed(
    () => this.catalog().filter((field) => this.selectedIdSet().has(field.id)).length
  );

  /** Alphabetical, whatever order the catalog was fetched in. */
  private readonly sortedCatalog = computed(() =>
    [...this.catalog()].sort((a, b) => a.name.localeCompare(b.name))
  );

  public readonly visibleFields = computed(() => {
    const query = this.query().trim().toLocaleLowerCase();
    const type = this.typeFilter();

    return this.sortedCatalog().filter(
      (field) =>
        (type === ALL_TYPES || field.type === type) &&
        (!query || field.name.toLocaleLowerCase().includes(query))
    );
  });

  /** Why the list is empty: a search with no hit, or a type with no fields. */
  public readonly emptyMessage = computed(() => {
    const query = this.query().trim();

    if (query) {
      return `No custom fields match “${query}”`;
    }

    const type = this.typeFilter() as CustomFieldType;
    return `No ${CUSTOM_FIELD_TYPE_FILTER_LABELS[type] ?? ""} custom fields yet`;
  });

  public typeLabel(type: CustomFieldType): string {
    return CUSTOM_FIELD_TYPE_FILTER_LABELS[type] ?? type;
  }

  public captionId(field: CustomField): string {
    return `custom-field-picker-type-${field.id}`;
  }

  public toggle(field: CustomField, selected: boolean): void {
    this.fieldToggled.emit({ field, selected });
  }
}
