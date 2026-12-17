import { Component, computed, DoCheck, effect, ElementRef, inject, OnInit, signal, TemplateRef, input, viewChild, ChangeDetectionStrategy } from "@angular/core";
import { FormArray, FormControl, Validators, ReactiveFormsModule } from "@angular/forms";
import { MatAutocompleteSelectedEvent, MatAutocompleteTrigger, MatAutocomplete, MatOption } from "@angular/material/autocomplete";
import { ErrorStateMatcher } from "@angular/material/core";
import { Store } from "@ngxs/store";
import { map, Observable, of, startWith } from "rxjs";
import { BaseInputComponent } from "../../base-input";
import { AuthState } from "../../store/auth.state";
import { MatFormField, MatLabel, MatInput, MatError } from "@angular/material/input";
import { MatChipGrid, MatChipRow, MatChipRemove, MatChipInput } from "@angular/material/chips";
import { NgTemplateOutlet, AsyncPipe } from "@angular/common";
import { MatIcon } from "@angular/material/icon";
import { ButtonComponent } from "../../button/button/button.component";
import { OptionDisplayPipe } from "./option-display.pipe";

@Component({
    selector: "app-autocomlete",
    templateUrl: "./autocomlete.component.html",
    styleUrls: ["./autocomlete.component.scss"],
    changeDetection: ChangeDetectionStrategy.Eager,
    imports: [MatFormField, MatLabel, MatChipGrid, MatChipRow, NgTemplateOutlet, MatChipRemove, MatIcon, MatInput, ReactiveFormsModule, MatAutocompleteTrigger, MatChipInput, ButtonComponent, MatAutocomplete, MatOption, MatError, AsyncPipe, OptionDisplayPipe]
})
export class AutocomleteComponent
  extends BaseInputComponent
  implements OnInit, DoCheck {
  public readonly inputId = input<string>("");

  /** The native input's id: the bound one, else derived from the label. */
  protected readonly resolvedInputId = computed(
    () => this.inputId() || this.label().replace(/ /g, "_").toLowerCase()
  );

  public readonly options = input<any[]>([]);

  public readonly optionTemplate = input<TemplateRef<any>>();

  public readonly optionChipTemplate = input<TemplateRef<any>>();

  public readonly optionFilterKey = input<string>("");

  public readonly optionValueKey = input<string>("");

  public readonly optionDisplayKey = input<string>("");

  public readonly multiple = input<boolean>(false);

  public readonly displayWith = input<(value: any) => string>(() => '');

  public readonly creatable = input<boolean>(false);

  public readonly defaultCreatableObject = input<any>({});

  public readonly creatableValueKey = input<string>("");

  public readonly matAutocompleteTrigger = viewChild.required(MatAutocompleteTrigger);

  public readonly inputMultiple = viewChild.required<ElementRef>("inputMultiple");

  private readonly chipGrid = viewChild(MatChipGrid);

  private readonly defaultErrorStateMatcher = new ErrorStateMatcher();

  /**
   * Shows the field in error once the control the PARENT owns is invalid and touched, so a
   * parent's `markAllAsTouched()` highlights it. Material's own matcher only sees the control
   * behind the form-field control: here that is the internal `filterFormControl` (single
   * select) or nothing at all (multiple: the `mat-chip-grid` has no form binding), so on its own
   * a required autocomplete never turned red on submit. The default matcher stays as a fallback
   * so a single select still turns red when the user tabs out of it empty.
   */
  protected readonly errorStateMatcher: ErrorStateMatcher = {
    isErrorState: (control, form) => {
      const bound = this.inputFormControl();
      return (bound.invalid && bound.touched)
        || this.defaultErrorStateMatcher.isErrorState(control, form);
    },
  };

  public filteredOptions: Observable<any[]> = of([]);

  public filterFormControl: FormControl = new FormControl("");

  public creatableOptionId = (Math.random() + 1).toString(36).substring(7);

  public duplicateValuesFound: any[] = [];

  public isRequired: boolean = false;

  public singleOptionSelected = signal(false);

  private readonly store = inject(Store);

  /**
   * Read here rather than taken as an input: the preference is global by
   * design, so threading it through the twenty-odd call sites would only create
   * a way for one of them to disagree with the rest.
   */
  private readonly closeOnSelect = this.store.selectSignal(
    AuthState.closeChipSelectOnSelect
  );

  private optionsEffect = effect(() => {
    this.options();
    this.filteredOptions = this.filterFormControl.valueChanges.pipe(
      startWith(this.filterFormControl.value),
      map((value) => {
        return this._filter(value);
      })
    );
  });

  constructor() {
    super();
  }

  public override ngOnInit(): void {
    super.ngOnInit();
    this.isRequired = this.inputFormControl().hasValidator(Validators.required);
    this.setSingleOptionSelected();

    if (!this.multiple()) {
      this.initSingleAutocomplete();
    }
  }

  // MatInput re-runs its matcher on every check, but MatChipGrid only does so when it has an
  // NgControl, which ours never does. Checked here rather than on the bound control's events:
  // setRequired() toggles validators with emitEvent: false, which no event would report.
  public ngDoCheck(): void {
    this.chipGrid()?.updateErrorState();
  }

  private setSingleOptionSelected(): void {
    if (!this.multiple()) {
      this.inputFormControl().valueChanges
        .pipe(startWith(this.inputFormControl().value))
        .subscribe((v) => {
          this.singleOptionSelected.set(!!v);
        });
    }
  }

  private initSingleAutocomplete(): void {
    this.filterFormControl.setValue(this.inputFormControl().value);
  }

  // Re-seeds the single-select display from the current inputFormControl value.
  // The visible field is driven by filterFormControl (rendered via displayWith)
  // and is otherwise only seeded once in ngOnInit, so a programmatic value change
  // (e.g. a parent form.patchValue) updates the value but not the shown text.
  // Callers invoke this after such a change to refresh the display. No-op in
  // multiple mode, which renders selections as chips from inputFormControl.
  public syncSingleDisplay(): void {
    if (!this.multiple()) {
      this.initSingleAutocomplete();
    }
  }

  public _filter(value: string): any[] {
    value = value ?? "";
    const filterValue = value.toString()?.toLowerCase();

    if (this.multiple()) {
      const formArray = this.inputFormControl() as any as FormArray;
      const selectedValues = (formArray.value as any[]) ?? [];
      // TODO: Restrict the user form adding an already added value

      return this.options()
        .filter((o) => !selectedValues.includes(o))
        .filter((option) => {
          const optionFilterKey = this.optionFilterKey();
          if (optionFilterKey) {
            return option[optionFilterKey]
              .toLowerCase()
              .includes(filterValue);
          } else {
            return option.toLowerCase().includes(filterValue);
          }
        });
    } else {
      if (this.optionFilterKey()) {
        return this.options().filter((option) =>
          option[this.optionFilterKey()].toLowerCase().includes(filterValue)
        );
      } else {
        return this.options().filter((o) => o.toLowerCase().includes(filterValue));
      }
    }
  }

  public optionSelected(event: MatAutocompleteSelectedEvent): void {
    if (this.multiple()) {
      const customOptionSelected = event.option.id === this.creatableOptionId;
      const formArray = this.inputFormControl() as any as FormArray;

      if (customOptionSelected && !this.optionValueKey()) {
        formArray.push(
          new FormControl({
            ...this.defaultCreatableObject(),
            [this.creatableValueKey()]: this.filterFormControl.value,
          })
        );
      } else if (customOptionSelected && this.optionValueKey()) {
        formArray.push(new FormControl(this.filterFormControl.value));
      } else {
        (this.inputFormControl() as any as FormArray).push(
          new FormControl(event.option.value)
        );
      }
      setTimeout(() => {
        if (this.closeOnSelect()) {
          this.clearFilterAndClosePanel();
        } else {
          this.clearFilterAndOpenPanel();
        }
      }, 0);
    } else {
      this.inputFormControl().setValue(event.option.value);
    }
  }

  private clearFilterInput(): void {
    if (this.resolvedInputId()) {
      const input = document.getElementById(this.resolvedInputId()) as HTMLInputElement | null;
      if (input) {
        input.value = "";
      }
    }
    this.filterFormControl.setValue("");
  }

  private clearFilterAndOpenPanel(): void {
    this.clearFilterInput();
    this.matAutocompleteTrigger().openPanel();
  }

  // Material closes the panel itself on selection, but MatAutocompleteTrigger
  // re-opens on focus - so leaving the cursor in the input is what would bring
  // it straight back. Blurring is what actually makes the close stick.
  private clearFilterAndClosePanel(): void {
    this.clearFilterInput();
    this.matAutocompleteTrigger().closePanel();
    this.inputMultiple().nativeElement.blur();
  }

  public removeOption(index: number) {
    if (this.multiple()) {
      const formArray = this.inputFormControl() as any as FormArray;
      formArray.removeAt(index);
      this.filterFormControl.setValue(null);
      this.inputMultiple().nativeElement.focus();
    }
  }

  public removeSingleOption(): void {
    this.clearFilter();
  }

  public clearFilter(): void {
    if (this.multiple()) {
      this.inputFormControl().setValue([]);
    } else {
      this.inputFormControl().setValue(null);
    }
    this.filterFormControl.setValue("");
  }
}
