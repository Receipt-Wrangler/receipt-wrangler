import { Component, OnInit, signal, viewChild, ChangeDetectionStrategy } from "@angular/core";
import { FormArray, FormBuilder, FormGroup, Validators } from "@angular/forms";
import { ActivatedRoute, Router } from "@angular/router";
import { Store } from "@ngxs/store";
import { take, tap } from "rxjs";
import { FormMode } from "src/enums/form-mode.enum";
import { BaseFormComponent } from "../../form/index";
import { Permission, UserPreferencesService, UserShortcut } from "../../open-api";
import { SnackbarService } from "../../services";
import { AuthState, SetUserPreferences } from "../../store";
import { UserShortcutComponent } from "../user-shortcut/user-shortcut.component";
import { FormComponent } from "../../shared-ui/form/form.component";
import { FeatureDirective } from "../../directives/feature.directive";
import { FormSectionComponent } from "../../shared-ui/form-section/form-section.component";
import { GroupAutocompleteComponent } from "../../shared-ui/group-autocomplete/group-autocomplete.component";
import { UserAutocompleteComponent } from "../../user-autocomplete/user-autocomplete/user-autocomplete.component";
import { StatusSelectComponent } from "../../shared-ui/status-select/status-select.component";
import { CheckboxComponent } from "../../checkbox/checkbox/checkbox.component";
import { AddButtonComponent } from "../../shared-ui/add-button/add-button.component";
import { FormGetPipe } from "../../pipes/form-get.pipe";
import { InputReadonlyPipe } from "../../pipes/input-readonly.pipe";

@Component({
    selector: "app-user-preferences",
    templateUrl: "./user-preferences.component.html",
    styleUrls: ["./user-preferences.component.scss"],
    changeDetection: ChangeDetectionStrategy.Eager,
    imports: [FormComponent, FeatureDirective, FormSectionComponent, GroupAutocompleteComponent, UserAutocompleteComponent, StatusSelectComponent, CheckboxComponent, UserShortcutComponent, AddButtonComponent, FormGetPipe, InputReadonlyPipe]
})
export class UserPreferencesComponent extends BaseFormComponent implements OnInit {
  public readonly userShortcutComponent = viewChild(UserShortcutComponent);

  public formMode = FormMode;

  public originalUserShortcuts = signal<UserShortcut[]>([]);

  protected readonly canEdit = this.store.selectSignal(
    AuthState.hasAppPermission(Permission.AppUserPreferencesUpdate)
  );

  constructor(
    private activatedRoute: ActivatedRoute,
    private formBuilder: FormBuilder,
    private router: Router,
    private snackbarService: SnackbarService,
    private store: Store,
    private userPreferencesService: UserPreferencesService,
  ) {
    super();
  }

  public get userShortcuts(): FormArray {
    return this.form.get("userShortcuts") as FormArray;
  }

  public ngOnInit(): void {
    this.formConfig = this.activatedRoute.snapshot.data["formConfig"];
    this.initForm();
  }

  private initForm(): void {
    const userPreferences = this.store.selectSnapshot(
      AuthState.userPreferences
    );
    this.originalUserShortcuts.set(userPreferences?.userShortcuts ?? []);

    this.form = this.formBuilder.group({
      quickScanDefaultPaidById: userPreferences?.quickScanDefaultPaidById ?? "",
      quickScanDefaultGroupId: userPreferences?.quickScanDefaultGroupId ?? "",
      quickScanDefaultStatus: userPreferences?.quickScanDefaultStatus ?? "",
      closeChipSelectOnSelect:
        userPreferences?.closeChipSelectOnSelect ?? false,
      userShortcuts: this.formBuilder.array(this.originalUserShortcuts().map((userShortcut, i) => this.buildUserShortcut(i, userShortcut))),
    });


    if (this.formConfig.mode === FormMode.view) {
      this.form.get("quickScanDefaultStatus")?.disable();
    }
  }

  private buildUserShortcut(index: number, userShortcut?: UserShortcut): FormGroup {
    return this.formBuilder.group({
      trackby: index,
      name: this.formBuilder.control(userShortcut?.name ?? "", Validators.required),
      icon: this.formBuilder.control(userShortcut?.icon ?? "", Validators.required),
      url: this.formBuilder.control(userShortcut?.url ?? "", Validators.required),
    });
  }

  public addNewShortcut(): void {
    const userShortcutComp = this.userShortcutComponent();
    if (!userShortcutComp) return;

    const userShortcuts = this.form.get("userShortcuts") as FormArray;
    const newUserShortcut = this.buildUserShortcut(
      userShortcuts.length
    );
    userShortcuts.push(newUserShortcut);
    this.originalUserShortcuts.update(prev => [...prev, newUserShortcut.value]);

    userShortcutComp.editableListComponent().openLastRow(userShortcuts.length - 1);
    userShortcutComp.isAddingShortcut = true;
  }

  public shortcutDoneClicked(): void {
    const userShortcutComp = this.userShortcutComponent();
    if (!userShortcutComp) return;

    if (this.userShortcuts.at(this.userShortcuts.length - 1).valid) {
      if (userShortcutComp.isAddingShortcut) {
        this.originalUserShortcuts.update(prev => [...prev, this.userShortcuts.at(this.userShortcuts.length - 1).value]);
      } else {
        const currentOpen = userShortcutComp.editableListComponent().getCurrentRowOpen();
        if (currentOpen !== undefined && currentOpen >= 0) {
          this.originalUserShortcuts.update(prev => {
            const updated = [...prev];
            updated[currentOpen] = this.userShortcuts.at(currentOpen).value;
            return updated;
          });
        }
      }

      userShortcutComp.isAddingShortcut = false;
      userShortcutComp.editableListComponent().closeRow();
    }
  }

  public shortcutCancelClicked(): void {
    const userShortcutComp = this.userShortcutComponent();
    if (!userShortcutComp) return;

    if (userShortcutComp.isAddingShortcut) {
      this.userShortcuts.removeAt(this.userShortcuts.length - 1);
      this.originalUserShortcuts.update(prev => prev.slice(0, prev.length - 1));
    } else {
      const currentOpen = userShortcutComp.editableListComponent().getCurrentRowOpen();
      if (currentOpen !== undefined && currentOpen >= 0) {
        this.userShortcuts.at(currentOpen).patchValue(this.originalUserShortcuts()[currentOpen]);
      }
    }

    userShortcutComp.isAddingShortcut = false;
    userShortcutComp.editableListComponent().closeRow();
  }


  public submit(): void {
    if (this.form.valid) {
      const result = this.form.value;
      if (result.quickScanDefaultPaidById === "") {
        result.quickScanDefaultPaidById = null;
      }

      if (result.quickScanDefaultGroupId === "") {
        result.quickScanDefaultGroupId = null;
      }

      this.userPreferencesService
        .updateUserPreferences(result)
        .pipe(
          take(1),
          tap((updatedUserPreferences) => {
            this.snackbarService.success(
              "User preferences successfully updated"
            );
            this.store.dispatch(new SetUserPreferences(updatedUserPreferences));
            this.router.navigate(["/settings/user-preferences/view"],
              {
                queryParams: {
                  tab: "user-preferences",
                }
              });
          })
        )
        .subscribe();
    }
  }
}
