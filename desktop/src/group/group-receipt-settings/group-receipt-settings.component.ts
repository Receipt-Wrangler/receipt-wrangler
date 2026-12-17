import { Component, DestroyRef, OnInit, inject, ChangeDetectionStrategy } from "@angular/core";
import { takeUntilDestroyed } from "@angular/core/rxjs-interop";
import { FormArray, FormBuilder, FormControl, FormGroup } from "@angular/forms";
import { ActivatedRoute, Router } from "@angular/router";
import { Store } from "@ngxs/store";
import { switchMap, take, tap } from "rxjs";
import { RECEIPT_STATUS_OPTIONS } from "../../constants/receipt-status-options";
import { FormMode } from "../../enums/form-mode.enum";
import { BaseFormComponent, setRequired } from "../../form/index";
import {
  CustomField,
  CustomFieldType,
  Group,
  GroupsService,
  Permission,
  QuickScanDefaultPaidByType,
  ReceiptStatus,
  ReceiptSummaryPosition,
} from "../../open-api/index";
import { SnackbarService } from "../../services/index";
import { AuthState, UpdateGroup } from "../../store/index";
import { FormComponent } from "../../shared-ui/form/form.component";
import { AuditDetailSectionComponent } from "../../shared-ui/audit-detail-section/audit-detail-section.component";
import { FormSectionComponent } from "../../shared-ui/form-section/form-section.component";
import { CheckboxComponent } from "../../checkbox/checkbox/checkbox.component";
import { AutocomleteComponent } from "../../autocomplete/autocomlete/autocomlete.component";
import { SelectComponent } from "../../select/select/select.component";
import { UserAutocompleteComponent } from "../../user-autocomplete/user-autocomplete/user-autocomplete.component";
import { StatusSelectComponent } from "../../shared-ui/status-select/status-select.component";
import { FormGetPipe } from "../../pipes/form-get.pipe";

@Component({
    selector: "app-group-receipt-settings",
    templateUrl: "./group-receipt-settings.component.html",
    styleUrl: "./group-receipt-settings.component.scss",
    changeDetection: ChangeDetectionStrategy.Eager,
    imports: [FormComponent, AuditDetailSectionComponent, FormSectionComponent, CheckboxComponent, AutocomleteComponent, SelectComponent, UserAutocompleteComponent, StatusSelectComponent, FormGetPipe]
})
export class GroupReceiptSettingsComponent extends BaseFormComponent implements OnInit {
  public originalGroup!: Group;

  public editLink: string = "";

  public canEdit = false;

  // The default-custom-fields section reads the custom field catalog, so it only
  // exists for holders of app.custom-fields.read. Resolved once in ngOnInit
  // because initForm() decides which controls to build from it.
  public canManageDefaultCustomFields = false;

  public customFields: CustomField[] = [];

  public readonly paidByTypeOptions = [
    { value: QuickScanDefaultPaidByType.Uploader, display: "Uploader" },
    { value: QuickScanDefaultPaidByType.User, display: "Specific user" },
  ];

  // The empty enum member is deliberately not offered: it exists only so an already-released
  // client tolerates a value added later, and the server normalizes it away on every read.
  public readonly summaryPositionOptions = [
    { value: ReceiptSummaryPosition.Top, display: "Above the table" },
    { value: ReceiptSummaryPosition.Bottom, display: "Below the table" },
  ];

  // Derived from RECEIPT_STATUS_OPTIONS (itself derived from the generated ReceiptStatus enum), so a
  // status added to swagger reaches this screen on regeneration alone.
  public readonly receiptStatusOptions = RECEIPT_STATUS_OPTIONS;

  // Only CURRENCY fields can be totalled - the server 400s anything else, because only a currency
  // value can be summed.
  public get summaryCurrencyCustomFields(): CustomField[] {
    return this.customFields.filter((field) => field.type === CustomFieldType.Currency);
  }

  private readonly destroyRef = inject(DestroyRef);

  constructor(
    private activatedRoute: ActivatedRoute,
    private formBuilder: FormBuilder,
    private groupsService: GroupsService,
    private router: Router,
    private snackbarService: SnackbarService,
    private store: Store,
  ) {
    super();
  }

  // The quick-scan default for paid-by/status is only needed when the field is not both shown and
  // required (otherwise the user always supplies it). These getters drive both conditional display
  // and the required validators, mirroring the backend rule.
  public get showPaidByDefault(): boolean {
    return !(
      this.form?.get("quickScanPaidByEnabled")?.value &&
      this.form?.get("quickScanPaidByRequired")?.value
    );
  }

  public get showPaidByUserDefault(): boolean {
    return (
      this.showPaidByDefault &&
      this.form?.get("quickScanDefaultPaidByType")?.value === QuickScanDefaultPaidByType.User
    );
  }

  public get defaultCustomFieldsFormArray(): FormArray {
    return this.form.get("defaultCustomFields") as FormArray;
  }

  public get summaryCustomFieldsFormArray(): FormArray {
    return this.form.get("receiptSummaryCustomFields") as FormArray;
  }

  public get showStatusDefault(): boolean {
    return !(
      this.form?.get("quickScanStatusEnabled")?.value &&
      this.form?.get("quickScanStatusRequired")?.value
    );
  }

  public ngOnInit(): void {
    this.setFormConfigFromRoute(this.activatedRoute);
    this.setOriginalGroup();
    this.customFields = this.activatedRoute.snapshot.data["customFields"] ?? [];
    this.canManageDefaultCustomFields = this.store.selectSnapshot(
      AuthState.hasAppPermission(Permission.AppCustomFieldsRead)
    );
    this.initForm();
    this.canEdit = this.store.selectSnapshot(
      AuthState.hasGroupPermission(this.originalGroup.id, Permission.GroupUpdate)
    );
  }

  private initForm(): void {
    const receiptSettings = this.originalGroup.groupReceiptSettings;
    this.form = this.formBuilder.group({
      hideImages: [receiptSettings.hideImages ?? false],
      hideReceiptCategories: [receiptSettings.hideReceiptCategories ?? false],
      hideReceiptTags: [receiptSettings.hideReceiptTags ?? false],
      hideItemCategories: [receiptSettings.hideItemCategories ?? false],
      hideItemTags: [receiptSettings.hideItemTags ?? false],
      hideShareCategories: [receiptSettings.hideShareCategories ?? false],
      hideShareTags: [receiptSettings.hideShareTags ?? false],
      hideComments: [receiptSettings.hideComments ?? false],
      quickScanPaidByEnabled: [receiptSettings.quickScanPaidByEnabled ?? true],
      quickScanPaidByRequired: [receiptSettings.quickScanPaidByRequired ?? true],
      quickScanDefaultPaidByType: [receiptSettings.quickScanDefaultPaidByType ?? QuickScanDefaultPaidByType.Empty],
      quickScanDefaultPaidById: [receiptSettings.quickScanDefaultPaidById ?? null],
      quickScanStatusEnabled: [receiptSettings.quickScanStatusEnabled ?? true],
      quickScanStatusRequired: [receiptSettings.quickScanStatusRequired ?? true],
      quickScanDefaultStatus: [receiptSettings.quickScanDefaultStatus ?? ""],
      quickScanCategoriesEnabled: [receiptSettings.quickScanCategoriesEnabled ?? false],
      quickScanCategoriesRequired: [receiptSettings.quickScanCategoriesRequired ?? false],
      quickScanTagsEnabled: [receiptSettings.quickScanTagsEnabled ?? false],
      quickScanTagsRequired: [receiptSettings.quickScanTagsRequired ?? false],
      quickScanCommentEnabled: [receiptSettings.quickScanCommentEnabled ?? false],
      quickScanCommentRequired: [receiptSettings.quickScanCommentRequired ?? false],
      receiptSummaryEnabled: [receiptSettings.receiptSummaryEnabled ?? false],
      // Ungated, so it always rides the command -- see the template comment. The ?? is for a
      // group whose settings predate the column; the server normalizes "" to BOTTOM too, but
      // the select needs a real value or it renders blank.
      receiptSummaryPosition: [
        receiptSettings.receiptSummaryPosition || ReceiptSummaryPosition.Bottom,
      ],
      // One boolean control per status rather than a multi-select: app-select has no `multiple`
      // input, and adding one to a control used app-wide is out of proportion for five fixed
      // options. The Quick Scan section above already reads as a checkbox grid.
      receiptSummaryStatuses: this.buildSummaryStatusesGroup(),
    });

    // Added conditionally on purpose: the command treats a missing key as "leave
    // unchanged", so an admin without app.custom-fields.read submits neither key
    // and can never wipe a configuration they cannot see.
    if (this.canManageDefaultCustomFields) {
      this.form.addControl("defaultCustomFields", this.buildDefaultCustomFieldsArray());
      this.form.addControl(
        "applyDefaultCustomFieldsOnIngest",
        new FormControl(receiptSettings.applyDefaultCustomFieldsOnIngest ?? false)
      );
      // Same reasoning for the summary's currency field picker - it reads the catalog. The master
      // toggle and the status checkboxes above are deliberately NOT gated: they need no catalog, and
      // gating them would lock an admin without the permission out of the feature entirely.
      this.form.addControl("receiptSummaryCustomFields", this.buildSummaryCustomFieldsArray());
    }

    this.applyQuickScanDerivedState();
    this.form.valueChanges
      .pipe(takeUntilDestroyed(this.destroyRef))
      .subscribe(() => this.applyQuickScanDerivedState());

    if (this.formConfig.mode != FormMode.edit) {
      this.form.disable();
    }
  }

  // Seeds the picker from the catalog objects themselves rather than rebuilt
  // literals: app-autocomlete filters out already-selected options by reference
  // equality (!selectedValues.includes(option)), so a copy would leave a selected
  // field in the dropdown and let it be added twice.
  private buildDefaultCustomFieldsArray(): FormArray {
    const configuredIds = this.originalGroup.groupReceiptSettings?.defaultCustomFieldIds ?? [];
    const array = new FormArray<FormControl>([]);

    for (const id of configuredIds) {
      const customField = this.customFields.find((field) => field.id === id);
      if (customField) {
        array.push(new FormControl(customField), { emitEvent: false });
      }
    }

    return array;
  }

  // One control per status, checked when the group has it configured. Keyed by the status value so
  // submit() can map straight back to a ReceiptStatus[].
  private buildSummaryStatusesGroup(): FormGroup {
    const configured = this.originalGroup.groupReceiptSettings?.receiptSummaryStatuses ?? [];
    const controls: Record<string, FormControl> = {};

    for (const option of this.receiptStatusOptions) {
      controls[option.value] = new FormControl(
        configured.includes(option.value as ReceiptStatus)
      );
    }

    return this.formBuilder.group(controls);
  }

  // Seeded from the catalog objects themselves, for the same reference-equality reason as
  // buildDefaultCustomFieldsArray above.
  private buildSummaryCustomFieldsArray(): FormArray {
    const configuredIds = this.originalGroup.groupReceiptSettings?.receiptSummaryCustomFieldIds ?? [];
    const array = new FormArray<FormControl>([]);

    for (const id of configuredIds) {
      const customField = this.summaryCurrencyCustomFields.find((field) => field.id === id);
      if (customField) {
        array.push(new FormControl(customField), { emitEvent: false });
      }
    }

    return array;
  }

  // Keeps the controls that depend on other toggles in sync: the default-value controls' required
  // validators, and the comment toggles' enabled state. Runs on init and on every value change.
  private applyQuickScanDerivedState(): void {
    const paidByType = this.form.get("quickScanDefaultPaidByType")?.value;
    setRequired(this.form.get("quickScanDefaultPaidByType"), this.showPaidByDefault);
    setRequired(
      this.form.get("quickScanDefaultPaidById"),
      this.showPaidByDefault && paidByType === QuickScanDefaultPaidByType.User
    );
    setRequired(this.form.get("quickScanDefaultStatus"), this.showStatusDefault);
    this.applyQuickScanCommentEnablement();
  }

  // Hiding comments for the group hides the quick-scan comment field too, so its toggles are greyed
  // out rather than cleared - the configured values stay put and come back when Hide Comments is
  // turned off again. submit() reads getRawValue() so a disabled toggle is still sent.
  private applyQuickScanCommentEnablement(): void {
    // In view mode the whole form is disabled (see initForm); never re-enable a control there.
    if (this.formConfig.mode !== FormMode.edit) {
      return;
    }

    const commentsHidden = !!this.form.get("hideComments")?.value;
    for (const controlName of ["quickScanCommentEnabled", "quickScanCommentRequired"]) {
      const control = this.form.get(controlName);
      if (!control) {
        continue;
      }

      // emitEvent: false - this runs inside the valueChanges subscription, and enable()/disable()
      // emit valueChanges by default, which would recurse forever.
      if (commentsHidden) {
        control.disable({ emitEvent: false });
      } else {
        control.enable({ emitEvent: false });
      }
    }
  }

  private setOriginalGroup(): void {
    this.originalGroup = this.activatedRoute.snapshot.data["group"];
    this.editLink = `/groups/${this.originalGroup.id}/receipt-settings/edit`;
  }

  public submit(): void {
    if (this.form.valid) {
      // getRawValue, not value: a disabled control is omitted from form.value, so the comment
      // toggles disabled by Hide Comments would be sent as undefined, unmarshal as false, and wipe
      // the admin's stored configuration.
      // defaultCustomFields is destructured out rather than spread: it holds whole
      // CustomField objects, and only their ids belong on the command.
      const {
        defaultCustomFields,
        receiptSummaryCustomFields,
        receiptSummaryStatuses,
        ...value
      } = this.form.getRawValue();
      const command = {
        ...value,
        // The checkbox group is a { [status]: boolean } map on the form and a ReceiptStatus[] on
        // the wire.
        receiptSummaryStatuses: Object.entries(receiptSummaryStatuses ?? {})
          .filter(([, checked]) => checked)
          .map(([status]) => status as ReceiptStatus),
        // An empty user autocomplete yields "" / null; send undefined so the nullable id is omitted
        // rather than sent as a non-numeric value.
        quickScanDefaultPaidById: value.quickScanDefaultPaidById
          ? Number(value.quickScanDefaultPaidById)
          : undefined,
        ...(this.canManageDefaultCustomFields
          ? {
            defaultCustomFieldIds: ((defaultCustomFields ?? []) as CustomField[]).map(
              (field) => field.id
            ),
            receiptSummaryCustomFieldIds: ((receiptSummaryCustomFields ?? []) as CustomField[]).map(
              (field) => field.id
            ),
          }
          : {}),
      };

      this.groupsService.updateGroupReceiptSettings(this.originalGroup.id, command)
        .pipe(
          take(1),
          switchMap((updatedGroupReceiptSettings) => {
            this.originalGroup.groupReceiptSettings = updatedGroupReceiptSettings;
            return this.store.dispatch(new UpdateGroup(this.originalGroup));
          }),
          tap(() => {
            this.snackbarService.success("Receipt settings updated successfully");
            this.router.navigate(
              [`/groups/${this.originalGroup.id}/receipt-settings/view`],
              {
                queryParams: {
                  tab: "receipt-settings"
                }
              }
            );
          })
        )
        .subscribe();
    }
  }
}
