import { Component, EmbeddedViewRef, HostListener, Injector, OnInit, Signal, TemplateRef, computed, runInInjectionContext, signal, viewChild, DestroyRef, inject } from "@angular/core";
import { toSignal, takeUntilDestroyed } from "@angular/core/rxjs-interop";
import { AbstractControl, FormArray, FormBuilder, FormGroup, Validators, ReactiveFormsModule } from "@angular/forms";
import { MatDialog, MatDialogRef } from "@angular/material/dialog";
import { MatExpansionPanel } from "@angular/material/expansion";
import { MatSnackBarRef } from "@angular/material/snack-bar";
import { ActivatedRoute, Router } from "@angular/router";
import { Store } from "@ngxs/store";
import { debounceTime, catchError, finalize, forkJoin, map, of, startWith, take, tap } from "rxjs";
import { CarouselComponent } from "src/carousel/carousel/carousel.component";
import { DEFAULT_DIALOG_CONFIG, DEFAULT_HOST_CLASS } from "src/constants";
import { RECEIPT_STATUS_OPTIONS } from "src/constants/receipt-status-options";
import { FormMode } from "src/enums/form-mode.enum";
import { ConfirmationDialogComponent } from "src/shared-ui/confirmation-dialog/confirmation-dialog.component";
import { LayoutState } from "src/store/layout.state";
import { HideProgressBar, ShowProgressBar } from "src/store/layout.state.actions";
import { UserAutocompleteComponent } from "src/user-autocomplete/user-autocomplete/user-autocomplete.component";
import { ReceiptFileUploadCommand } from "../../interfaces";
import {
  Category,
  CustomField,
  CustomFieldValue,
  FileDataView,
  Group,
  Item,
  Permission,
  Receipt,
  ReceiptImageService,
  ReceiptService,
  ReceiptStatus,
  Tag,
} from "../../open-api";
import { CustomFieldTypePipe } from "../../pipes/custom-field-type.pipe";
import { SnackbarService } from "../../services";
import { QueueMode, ReceiptQueueService } from "../../services/receipt-queue.service";
import { StatefulMenuItem } from "../../standalone/components/filtered-stateful-menu/stateful-menu-item";
import { AuthState, FeatureConfigState, GroupState, UserState } from "../../store";
import { SystemSettingsState } from "../../store/system-settings.state";
import { calendarDayToLocalDate, todayInZone, toMidnightUtc } from "../../utils/app-time-zone";
import { downloadFile } from "../../utils/file";
import { missingReceiptRequirementsMessage, receiptRequirementsFor } from "../../utils/receipt-requirements";
import { ItemListComponent } from "../item-list/item-list.component";
import { ReceiptCommentsComponent } from "../receipt-comments/receipt-comments.component";
import { saveBarInsetBesideDrawer } from "../receipt-history-drawer/receipt-history.utils";
import { SideDrawerOccupied } from "../../utils/side-drawer";
import { ShareListComponent } from "../share-list/share-list.component";


import { UploadImageComponent } from "../upload-image/upload-image.component";
import { buildItemForm } from "../utils/form.utils";
import { FormHeaderComponent } from "../../shared-ui/form-header/form-header.component";
import { FormSectionComponent } from "../../shared-ui/form-section/form-section.component";
import { AuditDetailSectionComponent } from "../../shared-ui/audit-detail-section/audit-detail-section.component";
import { InputComponent } from "../../input/input/input.component";
import { CheckboxComponent } from "../../checkbox/checkbox/checkbox.component";
import { CategoryAutocompleteComponent } from "../../category-autocomplete/category-autocomplete.component";
import { TagAutocompleteComponent } from "../../tag-autocomplete/tag-autocomplete.component";
import { DatepickerComponent } from "../../datepicker/datepicker/datepicker.component";
import { GroupAutocompleteComponent } from "../../shared-ui/group-autocomplete/group-autocomplete.component";
import { SelectComponent } from "../../select/select/select.component";
import { CustomFieldComponent } from "../custom-field/custom-field.component";
import { MatProgressSpinner } from "@angular/material/progress-spinner";
import { FormButtonBarComponent } from "../../shared-ui/form-button-bar/form-button-bar.component";
import { ButtonComponent } from "../../button/button/button.component";
import { SubmitButtonComponent } from "../../shared-ui/submit-button/submit-button.component";
import { QuickActionsDialogComponent } from "../quick-actions-dialog/quick-actions-dialog.component";
import { CdkDrag, CdkDragHandle } from "@angular/cdk/drag-drop";
import { FilteredStatefulMenuComponent } from "../../standalone/components/filtered-stateful-menu/filtered-stateful-menu.component";
import { ReceiptHistoryDrawerComponent } from "../receipt-history-drawer/receipt-history-drawer.component";
import { FormGetPipe } from "../../pipes/form-get.pipe";
import { InputReadonlyPipe } from "../../pipes/input-readonly.pipe";
import { setDialogInputs } from "src/utils/dialog-inputs";

@Component({
  selector: "app-receipt-form",
  templateUrl: "./receipt-form.component.html",
  styleUrls: ["./receipt-form.component.scss"],
  providers: [CustomFieldTypePipe],
  host: DEFAULT_HOST_CLASS,
  imports: [ReactiveFormsModule, FormHeaderComponent, FormSectionComponent, AuditDetailSectionComponent, InputComponent, CheckboxComponent, CategoryAutocompleteComponent, TagAutocompleteComponent, DatepickerComponent, GroupAutocompleteComponent, UserAutocompleteComponent, SelectComponent, CustomFieldComponent, UploadImageComponent, MatProgressSpinner, CarouselComponent, ItemListComponent, ShareListComponent, ReceiptCommentsComponent, FormButtonBarComponent, ButtonComponent, SubmitButtonComponent, QuickActionsDialogComponent, CdkDrag, CdkDragHandle, FilteredStatefulMenuComponent, ReceiptHistoryDrawerComponent, FormGetPipe, InputReadonlyPipe]
})
export class ReceiptFormComponent implements OnInit {
  private readonly destroyRef = inject(DestroyRef);

  public readonly shareListComponent = viewChild.required(ShareListComponent);

  public readonly itemListComponent = viewChild.required(ItemListComponent);

  // Optional: the comments child only renders when the group doesn't hide
  // comments (see the @if in the template), so this query may be empty.
  public readonly receiptCommentsComponent = viewChild(ReceiptCommentsComponent);

  public readonly uploadImageComponent = viewChild.required(UploadImageComponent);

  public readonly paidByAutocomplete = viewChild.required<UserAutocompleteComponent>("paidByAutocomplete");

  public readonly successDuplicateSnackbar = viewChild.required<TemplateRef<any>>("successDuplicateSnackbar");

  public readonly quickActionsDialog = viewChild.required<TemplateRef<any>>("quickActionsDialog");

  public readonly expandedImageTemplate = viewChild.required<TemplateRef<any>>("expandedImageTemplate");

  public readonly carouselComponent = viewChild(CarouselComponent);

  public groups = this.store.selectSignal(GroupState.groupsWithoutAll);

  public receiptListLink = this.store.selectSignal(GroupState.receiptListLink);

  public aiPoweredReceipts = this.store.selectSignal(FeatureConfigState.aiPoweredReceipts);

  public showProgressBar = this.store.selectSignal(LayoutState.showProgressBar);

  public userPreferences = this.store.selectSignal(AuthState.userPreferences);

  protected readonly FormMode = FormMode;

  public categories = signal<Category[]>([]);

  public tags = signal<Tag[]>([]);

  // Inline category/tag creation is allowed only with the matching app create
  // permission (the receipt form otherwise restricts users to the granted set).
  public canCreateCategories = this.store.selectSignal(
    AuthState.hasAppPermission(Permission.AppCategoriesCreate)
  );
  public canCreateTags = this.store.selectSignal(
    AuthState.hasAppPermission(Permission.AppTagsCreate)
  );

  // Adding/removing custom fields on a receipt needs the catalog (app.custom-fields.read);
  // editing an existing custom field's value is a receipt edit and stays allowed.
  public canManageCustomFields = this.store.selectSignal(
    AuthState.hasAppPermission(Permission.AppCustomFieldsRead)
  );

  // The history drawer is offered for a saved receipt, in view and edit mode,
  // to a holder of group.receipts.history.read in the receipt's group. Set in
  // setReceiptPermissions; deny-by-default until then.
  public canViewHistory: Signal<boolean> = signal(false);

  public readonly historyOpen = signal(false);

  // The band the open drawer covers, as it last measured it.
  public readonly historyOccupied = signal<SideDrawerOccupied | null>(null);

  // Keeps the fixed save bar beside the drawer instead of under it.
  public readonly saveBarInset = computed(() =>
    this.historyOpen() ? saveBarInsetBesideDrawer(this.historyOccupied()) : null
  );

  public customFields = signal<CustomField[]>([]);

  public customFieldsStatefulMenuItems = signal<StatefulMenuItem[]>([]);

  // Custom fields this form added on its own from the selected group's defaults.
  // Only these are candidates for removal when the group changes - anything the
  // user added, or typed into, is theirs and is left alone.
  private autoAppliedCustomFieldIds = new Set<number>();

  public originalReceipt = signal<Receipt | undefined>(undefined);

  public images = signal<FileDataView[]>([]);

  public filesToUpload = signal<ReceiptFileUploadCommand[]>([]);

  public mode = signal<FormMode>(FormMode.view);

  public formMode = FormMode;

  protected readonly Permission = Permission;

  /**
   * Reactive gate for editing the receipt: holds `group.receipts.create` (add
   * mode) / `group.receipts.update` (view/edit mode) for the receipt's group.
   * Reassigned in `ngOnInit` once the group id + mode are known (mirrors the
   * `selectSignal` reassignment used elsewhere); deny-by-default until then.
   */
  public canEditReceipt: Signal<boolean> = signal(false);

  public canMagicFill: Signal<boolean> = signal(false);

  public canDuplicate: Signal<boolean> = signal(false);

  public selectedGroup = signal<Group | undefined>(undefined);

  // The form's current group id (the target group in edit mode too - the server
  // checks an update against the group the receipt is moving into).
  private readonly currentGroupId = signal<number | string | null | undefined>(undefined);

  private readonly requirementsByGroup = this.store.selectSignal(AuthState.groupReceiptRequirements);

  /**
   * The caller's role-required receipt fields in the form's current group,
   * already resolved server-side (hidden-field and permission waivers applied).
   * Re-evaluates when the group changes.
   */
  public readonly receiptRequirements = computed(() =>
    receiptRequirementsFor(this.requirementsByGroup(), this.currentGroupId())
  );

  public readonly editLink = computed(() => `/receipts/${this.originalReceipt()?.id}/edit`);

  public cancelLink = "";

  public submitButtonText = signal("Save");

  public imagesLoading = signal(false);

  /** Set from app-upload-image while a picked file is still being read or converted. */
  public readonly imagesProcessing = signal(false);

  private readonly imageUploadsInFlight = signal(0);

  /** Drives the Images section's spinner: saved images loading, or a new one on its way in. */
  public readonly imagesBusy = computed(
    () =>
      this.imagesLoading() ||
      this.imagesProcessing() ||
      this.imageUploadsInFlight() > 0
  );

  public showImages: boolean = true;

  public usersToOmit = signal<string[]>([]);

  public duplicatedReceiptId = signal("");

  public duplicatedSnackbarRef!: MatSnackBarRef<EmbeddedViewRef<any>>;

  // setHeaderText() builds a fresh signal off each new form's name control, so the
  // header reads through this holder rather than a reassigned field.
  private readonly formHeaderTextSource = signal<Signal<string | undefined>>(signal(undefined));

  public readonly formHeaderText = computed(() => this.formHeaderTextSource()());

  public receiptStatusOptions = RECEIPT_STATUS_OPTIONS;

  private expandedImageDialog?: MatDialogRef<unknown>;

  /** 0 when the carousel is not rendered, i.e. while images are hidden. */
  public get currentImageIndex(): number {
    return this.carouselComponent()?.currentlyShownImageIndex ?? 0;
  }

  public queueIds = signal<string[]>([]);

  public queueIndex = signal(-1);

  public queueMode: QueueMode | undefined;

  public triggerItemListAddMode = signal(false);

  public triggerShareListAddMode = signal(false);

  public get syncAmountWithItems(): boolean {
    return this.form.get("syncAmountWithItems")?.value ?? false;
  };

  public get customFieldsFormArray(): FormArray {
    return this.form.get("customFields") as FormArray;
  }

  public get receiptItemsFormArray(): FormArray {
    return this.form.get("receiptItems") as FormArray;
  }

  constructor(
    private activatedRoute: ActivatedRoute,
    private customFieldTypePipe: CustomFieldTypePipe,
    private formBuilder: FormBuilder,
    private matDialog: MatDialog,
    private receiptImageService: ReceiptImageService,
    private receiptQueueService: ReceiptQueueService,
    private receiptService: ReceiptService,
    private router: Router,
    private injector: Injector,
    private snackbarService: SnackbarService,
    private store: Store,
  ) {}

  @HostListener("window:keydown", ["$event"])
  public handleKeyboardEvent(event: KeyboardEvent): void {
    const isBodyActive = document.activeElement === document.body;
    if (event.key === "ArrowRight" && isBodyActive && this.queueIds().length > 0) {
      this.queueNext();
    } else if (event.key === "ArrowLeft" && isBodyActive && this.queueIds().length > 0) {
      this.queuePrevious();
    }

    // Global Ctrl+I shortcut for adding items
    if (event.ctrlKey && event.key === "i" && !this.isAnyInputFocused()) {
      event.preventDefault();
      this.initItemListAddMode();
    }
  }

  public form: FormGroup = new FormGroup({});

  public ngOnInit(): void {
    this.activatedRoute.data
      .pipe(takeUntilDestroyed(this.destroyRef))
      .subscribe((data) => {
        this.duplicatedSnackbarRef?.dismiss();
        // categories/tags are sourced per-group from AppData (see
        // setCategoryTagPoolsForGroup), driven by the group-change listener.
        this.originalReceipt.set(data["receipt"]);
        // The resolver returns the full catalog only for users who can read it;
        // otherwise fall back to the definitions embedded on the receipt's own
        // custom field values so they still render.
        this.customFields.set(this.buildCustomFieldPool(data["customFields"] ?? [], this.originalReceipt()));
        this.mode.set(data["mode"]);
        this.customFieldsStatefulMenuItems.set(this.customFields().map(c => {
          const selected = this.originalReceipt()?.customFields.some(customField => customField.customFieldId === c.id) ?? false;

          return {
            value: c.id.toString(),
            subtitle: this.customFieldTypePipe.transform(c.type),
            displayValue: c.name,
            selected: selected
          };
        }));
        this.setCancelLink();
        this.initForm();
        this.setReceiptPermissions();
        this.getImageFiles();
        this.setHeaderText();
        this.setQueueData();
        document.scrollingElement?.scrollTo(0, 0);
      });
  }

  // Builds the custom field definition pool used to render values and the manage
  // menu: the resolver catalog (full, for users who can read it) plus any
  // definitions embedded on the receipt's own custom field values (so a user
  // without catalog access can still render the fields already on the receipt),
  // deduped by id.
  private buildCustomFieldPool(resolverFields: CustomField[], receipt?: Receipt): CustomField[] {
    const byId = new Map<number, CustomField>();
    for (const field of resolverFields) {
      if (field?.id != null) {
        byId.set(field.id, field);
      }
    }
    for (const value of receipt?.customFields ?? []) {
      const definition = value.customField;
      if (definition?.id != null && !byId.has(definition.id)) {
        byId.set(definition.id, definition);
      }
    }
    return Array.from(byId.values());
  }

  private setQueueData(): void {
    const queueIds: string[] = this.activatedRoute.snapshot.queryParams["ids"] ?? [];
    this.queueIds.set(queueIds);
    if (queueIds.length > 0) {
      this.queueIndex.set(queueIds.indexOf(this.originalReceipt()?.id.toString() ?? ""));
    }

    if (this.queueIndex() != queueIds.length - 1) {
      this.submitButtonText.set("Save & Next");
    }

    this.queueMode = this.activatedRoute.snapshot.queryParams["queueMode"];
  }

  public toggleAmountSync(sync: boolean): void {
    if (sync) {
      // Clear any existing itemLargerThanTotal errors first
      this.clearItemValidationErrors();
      // Then update the amount
      this.updateAmountFromItems();
      // Trigger revalidation
      this.revalidateItems();
    }
  }

  private clearItemValidationErrors(): void {
    this.receiptItemsFormArray.controls.forEach((itemControl) => {
      const amountControl = itemControl.get("amount");
      if (amountControl?.errors && amountControl.hasError("itemLargerThanTotal")) {
        const newErrors = { ...amountControl.errors };
        delete newErrors["itemLargerThanTotal"];
        const hasOtherErrors = Object.keys(newErrors).length > 0;
        amountControl.setErrors(hasOtherErrors ? newErrors : null);
      }
    });
  }

  private revalidateItems(): void {
    this.receiptItemsFormArray.controls.forEach((itemControl) => {
      const amountControl = itemControl.get("amount");
      amountControl?.updateValueAndValidity();
    });
  }

  private updateAmountFromItems(): void {
    const total = this.calculateItemsTotal();
    this.form.get("amount")?.setValue(total.toFixed(2), { emitEvent: false });
  }

  private calculateItemsTotal(): number {
    const items = this.form.get("receiptItems")?.value || [];
    return items.reduce((sum: number, item: any) => {
      // Only include items where chargedToUserId is undefined (general items, not shares)
      if (!item?.chargedToUserId) {
        return sum + (parseFloat(item.amount) || 0);
      }
      return sum;
    }, 0);
  }

  private setupAmountSyncListener(): void {
    // Listen to receiptItems changes
    this.form.get("receiptItems")?.valueChanges.pipe(
      takeUntilDestroyed(this.destroyRef),
      debounceTime(100)
    ).subscribe(() => {
      if (this.syncAmountWithItems) {
        this.updateAmountFromItems();
      }
    });
  }

  private setHeaderText(): void {
    this.formHeaderTextSource.set(runInInjectionContext(this.injector, () => toSignal(
      (this.form.get("name") as AbstractControl).valueChanges.pipe(
        startWith(this.form.get("name")?.value),
        map((name) => {
          let action = "";
          switch (this.mode()) {
            case FormMode.add:
              action = "Add";
              break;
            case FormMode.view:
              action = "View";
              break;
            case FormMode.edit:
              action = "Edit";
              break;
          }

          return `${action} ${name} Receipt`;
        })
      )
    )));
  }

  private setCancelLink(): void {
    const selectedGroupId = this.store.selectSnapshot(
      GroupState.selectedGroupId
    );
    this.cancelLink = `/receipts/group/${selectedGroupId}`;
  }

  private setReceiptPermissions(): void {
    // In add mode there is no saved receipt yet, so gate against the add target -
    // the group the receipt would be created in, which is what initForm seeds and
    // what the route guard checked; otherwise gate against the receipt's own group.
    //
    // The selectedGroupId tail is load-bearing, and is the one case where the gate
    // and the seed legitimately differ: a multi-group user browsing the "All"
    // group has no add target, so the form is seeded blank (they must pick) while
    // the gate stays on the All group, which carries real permissions, exactly as
    // before. Gating on that blank seed instead would resolve NaN, and
    // hasGroupPermission would deny - rendering the whole add form read-only.
    const groupId =
      this.mode() === FormMode.add
        ? (this.store.selectSnapshot(GroupState.addTargetGroupId) ??
          Number.parseInt(this.store.selectSnapshot(GroupState.selectedGroupId)))
        : (this.originalReceipt()?.groupId ?? 0);
    const editPermission =
      this.mode() === FormMode.add
        ? Permission.GroupReceiptsCreate
        : Permission.GroupReceiptsUpdate;

    this.canEditReceipt = this.store.selectSignal(
      AuthState.hasGroupPermission(groupId, editPermission)
    );
    this.canMagicFill = this.store.selectSignal(
      AuthState.hasGroupPermission(groupId, Permission.GroupReceiptsMagicFill)
    );
    this.canDuplicate = this.store.selectSignal(
      AuthState.hasGroupPermission(groupId, Permission.GroupReceiptsDuplicate)
    );
    // Judged in the group the receipt is saved in, as the server does - not the
    // add target, and not a group the edit form is about to move it to. The
    // server also requires group.receipts.read there, which reaching the page
    // already implies.
    this.canViewHistory = this.store.selectSignal(
      AuthState.hasGroupPermission(
        this.originalReceipt()?.groupId ?? 0,
        Permission.GroupReceiptsHistoryRead
      )
    );
  }

  private initForm(): void {
    // Reset BEFORE the form is built: initForm() re-runs on every route-data
    // emission and ends by calling listenForGroupChanges(), whose startWith()
    // fires synchronously - so it must already describe the new form. Without
    // this, a stale auto set could strip a saved receipt's own fields.
    this.autoAppliedCustomFieldIds.clear();

    // The group being browsed, or -- when that is not a receipt target (the "All"
    // group, nothing selected, or a stale persisted id) -- the user's only group.
    //
    // The empty-string fallback is deliberate and must not be "modernised" to 0:
    // Validators.required calls isEmptyInputValue, which treats 0 as PRESENT
    // (only null/undefined and zero-length string/array count as empty), so a 0
    // seed would make a group-less form valid and POST groupId: 0. It is also
    // the value app-autocomlete filters its option list by, and "0" matches only
    // groups whose name contains a zero.
    const addTargetGroupId: number | string =
      this.store.selectSnapshot(GroupState.addTargetGroupId) ?? "";
    const receiptItems = this.originalReceipt()?.receiptItems;

    this.form = this.formBuilder.group({
      name: [this.originalReceipt()?.name ?? "", Validators.required],
      amount: [
        this.originalReceipt()?.amount ?? "",
        [Validators.required],
      ],
      syncAmountWithItems: false,
      categories: this.formBuilder.array(
        this.originalReceipt()?.categories ?? []
      ),
      tags: this.formBuilder.array(this.originalReceipt()?.tags ?? []),
      // A calendar day: stored as midnight UTC, shown in the datepicker as the
      // local midnight of that UTC day. A new receipt defaults to the app zone's
      // today, not the browser's.
      date: [
        calendarDayToLocalDate(this.originalReceipt()?.date) ??
          todayInZone(this.store.selectSnapshot(SystemSettingsState.timeZone)),
        Validators.required,
      ],
      paidByUserId: [
        this.originalReceipt()?.paidByUserId ?? "",
        Validators.required,
      ],
      groupId: [
        this.originalReceipt()?.groupId ?? addTargetGroupId,
        Validators.required,
      ],
      status: this.originalReceipt()?.status ?? ReceiptStatus.Open,
      customFields: this.formBuilder.array(this.originalReceipt()?.customFields?.map((customField) => this.buildCustomOptionFormGroup(customField)) ?? []),
      receiptItems: this.formBuilder.array(
        receiptItems
          ? receiptItems.map((item) =>
            buildItemForm(item, this.originalReceipt()?.id?.toString(), !!item.chargedToUserId, false)
          )
          : []
      )
    });

    if (this.mode() === FormMode.view) {
      this.form.get("status")?.disable();
    }

    this.setupAmountSyncListener();
    this.listenForGroupChanges();
    this.listenForSyncWithItemsChanges();
  }

  // Source the category/tag pickers from the selected group's AppData catalog
  // (filtered to the user's grants by the backend). No group selected -> empty.
  private setCategoryTagPoolsForGroup(groupId: number | string | null | undefined): void {
    const numericGroupId = Number(groupId);
    if (!groupId || Number.isNaN(numericGroupId)) {
      this.categories.set([]);
      this.tags.set([]);
      return;
    }
    this.categories.set(this.store.selectSnapshot(AuthState.groupCategories(numericGroupId)));
    this.tags.set(this.store.selectSnapshot(AuthState.groupTags(numericGroupId)));
  }

  private listenForSyncWithItemsChanges(): void {
    this.form
      .get("syncAmountWithItems")?.valueChanges.pipe(takeUntilDestroyed(this.destroyRef), tap((sync) => this.toggleAmountSync(sync))).subscribe();
  }

  private buildCustomOptionFormGroup(value: CustomFieldValue): FormGroup {
    return this.formBuilder.group({
      receiptId: this.originalReceipt()?.id ?? 0,
      customFieldId: value.customFieldId,
      stringValue: value?.stringValue ?? null,
      // Same calendar-day handling as the receipt's own date.
      dateValue: calendarDayToLocalDate(value?.dateValue),
      selectValue: value?.selectValue ?? null,
      currencyValue: value?.currencyValue ?? null,
      booleanValue: value?.booleanValue ?? false,
    });
  }

  private listenForGroupChanges(): void {
    this.form
      .get("groupId")
      ?.valueChanges.pipe(
      takeUntilDestroyed(this.destroyRef),
      startWith(this.form.get("groupId")?.value),
      tap((groupId) => {
        this.currentGroupId.set(groupId);
        this.setCategoryTagPoolsForGroup(groupId);
        const paidBy = this.form.get("paidByUserId");
        const users = this.store.selectSnapshot(UserState.users);
        if (!groupId) {
          this.usersToOmit.set(users.map((u) => u.id.toString()));
          this.paidByAutocomplete()?.autocompleteComponent()?.clearFilter();
        } else {
          const group = this.store.selectSnapshot(
            GroupState.getGroupById(groupId)
          );
          const groupMembers = group?.groupMembers.map((u) =>
            u.userId.toString()
          );
          this.selectedGroup.set(group);
          this.usersToOmit.set(users
            .filter((u) => !groupMembers?.includes(u.id.toString()))
            .map((u) => u.id.toString()));
        }

        // Inside this tap, after the selectedGroup signal write: under zoneless
        // CD that write is what schedules the render, and a FormArray mutation
        // on its own has no change-detection trigger.
        this.applyGroupDefaultCustomFields(groupId);
      })
    )
      .subscribe();
  }

  // Applies the selected group's configured default custom fields to the form -
  // a "smart swap": a default this form added and the user never filled in is
  // dropped when the new group doesn't want it, anything with a value (or that
  // the user added themselves) stays, and the new group's missing defaults are
  // appended.
  //
  // Runs on load in EVERY mode (via listenForGroupChanges' startWith) and on
  // every group change. A group's defaults are meant to read as that group's
  // built-in receipt fields, so a saved receipt that predates the configuration
  // shows them too - blank and read-only in view mode, and attached as empty
  // values once an edit is saved. On load the removal pass is inert:
  // autoAppliedCustomFieldIds is cleared at the top of initForm().
  private applyGroupDefaultCustomFields(groupId: number | string | null | undefined): void {
    // Never without the catalog permission - such a user's save would 403 on the
    // backend's custom field selection check.
    if (!groupId || !this.canManageCustomFields()) {
      return;
    }

    const group = this.store.selectSnapshot(GroupState.getGroupById(groupId.toString()));
    const defaultIds = group?.groupReceiptSettings?.defaultCustomFieldIds ?? [];
    const targetIds = new Set(defaultIds);

    for (const autoAppliedId of Array.from(this.autoAppliedCustomFieldIds)) {
      if (targetIds.has(autoAppliedId)) {
        continue;
      }

      const index = this.findCustomFieldControlIndex(autoAppliedId);
      const control = index >= 0 ? this.customFieldsFormArray.at(index) : undefined;
      if (control && this.isCustomFieldControlEmpty(control)) {
        this.removeCustomFieldControl(autoAppliedId);
        this.markCustomFieldMenuItemDeselected(autoAppliedId);
      }
      // Dropped from the auto set either way: a field the user filled in is now
      // their data and must survive every later group change.
      this.autoAppliedCustomFieldIds.delete(autoAppliedId);
    }

    for (const defaultId of targetIds) {
      // Skips a field missing from the loaded catalog, and one the form already
      // carries (user-added, or kept from the group switched away from).
      if (!this.addCustomFieldControl(defaultId)) {
        continue;
      }

      this.markCustomFieldMenuItemSelected(defaultId);
      this.autoAppliedCustomFieldIds.add(defaultId);
    }
  }

  private getImageFiles(): void {
    const imageFiles = this.originalReceipt()?.imageFiles;
    if (imageFiles && imageFiles.length > 0) {
      this.imagesLoading.set(true);
      forkJoin(
        imageFiles.map((file) =>
          this.receiptImageService.getReceiptImageById(file.id).pipe(
            catchError(() => of(null))
          )
        )
      )
        .pipe(
          tap((allImages) => {
            this.images.set(allImages.filter((img): img is FileDataView => img !== null));
          }),
          finalize(() => this.imagesLoading.set(false))
        )
        .subscribe();
    }
  }

  public openQuickActionsModal(): void {
    const dialogRef = this.matDialog.open(
      this.quickActionsDialog(),
      DEFAULT_DIALOG_CONFIG
    );

    dialogRef
      .afterClosed()
      .pipe(take(1))
      .subscribe((result: boolean) => {
        if (result) {
          this.shareListComponent().setUserItemMap();
        }
      });
  }

  /**
   * Whether the group requires an image and the receipt has none. Add mode
   * counts the queued uploads; edit mode the saved images, which update live
   * as images are added and removed (falling back to the receipt's own list
   * while they are still loading).
   */
  public isImageMissing(): boolean {
    if (this.mode() === FormMode.view || !this.receiptRequirements().imageRequired) {
      return false;
    }
    return this.imageCount() === 0;
  }

  /**
   * Whether the group requires a comment and the receipt has none. The comments
   * child mirrors its list's length into a signal: queued comments in add mode,
   * the receipt's saved comments (updated live) in edit mode.
   */
  public isCommentMissing(): boolean {
    if (this.mode() === FormMode.view || !this.receiptRequirements().commentRequired) {
      return false;
    }
    return (this.receiptCommentsComponent()?.commentCount() ?? 0) === 0;
  }

  /** In edit mode the server refuses deleting the last required image. */
  public isLastImageLocked(): boolean {
    return (
      this.mode() === FormMode.edit &&
      this.receiptRequirements().imageRequired &&
      this.imageCount() <= 1
    );
  }

  /** Passed to the comments child: in edit mode the last comment is kept. */
  public isCommentDeletionLimited(): boolean {
    return this.mode() === FormMode.edit && this.receiptRequirements().commentRequired;
  }

  private imageCount(): number {
    if (this.mode() === FormMode.add) {
      return this.filesToUpload().length;
    }
    return this.imagesLoading()
      ? (this.originalReceipt()?.imageFiles?.length ?? 0)
      : this.images().length;
  }

  public removeImage(): void {
    if (this.isLastImageLocked()) {
      return;
    }
    const index = this.currentImageIndex;

    if (this.mode() === FormMode.add) {
      const newImages = Array.from(this.filesToUpload());
      newImages.splice(index, 1);
      this.filesToUpload.set(newImages);
    } else {
      const newImages = Array.from(this.images());
      const image = this.images()[index];
      this.receiptImageService
        .deleteReceiptImageById(image.id)
        .pipe(
          tap(() => {
            newImages.splice(index, 1);
            this.images.set(newImages);
            this.snackbarService.success("Image successfully removed");
          })
        )
        .subscribe();
    }
  }

  public magicFill(): void {
    const index = this.currentImageIndex;

    let file: Blob | undefined;
    let receiptImageId;

    if (this.mode() === FormMode.add) {
      file = this.filesToUpload()[index].file;
    } else if (this.mode() === FormMode.edit) {
      const receiptImage = this.images()[index];
      receiptImageId = receiptImage?.id;
    }

    this.store.dispatch(new ShowProgressBar());
    this.receiptImageService
      .magicFillReceipt(receiptImageId, file)
      .pipe(
        take(1),
        tap((magicFilledReceipt) => {
          this.patchMagicValues(magicFilledReceipt);
        }),
        finalize(() => this.store.dispatch(new HideProgressBar()))
      )
      .subscribe();
  }

  private patchMagicValues(magicReceipt: Receipt): void {
    // A field is only reported as filled when it actually changes the form, so
    // an empty/unmatched value never claims a phantom fill. Scalars come first,
    // then each association through the form's existing builders (amount is
    // patched before items so item validators see the filled receipt total).
    const filledKeys: string[] = [];

    this.patchMagicScalars(magicReceipt, filledKeys);

    if (
      this.handleCategoryAndTagMagicFill(
        "categories",
        magicReceipt?.categories ?? [],
        this.categories()
      )
    ) {
      filledKeys.push("categories");
    }
    if (
      this.handleCategoryAndTagMagicFill(
        "tags",
        magicReceipt?.tags ?? [],
        this.tags()
      )
    ) {
      filledKeys.push("tags");
    }
    if (this.patchMagicItems(magicReceipt)) {
      filledKeys.push("receiptItems");
    }
    if (this.patchMagicCustomFields(magicReceipt)) {
      filledKeys.push("customFields");
    }
    if (this.patchMagicComments(magicReceipt)) {
      filledKeys.push("comments");
    }

    this.showMagicFillResult(filledKeys);
  }

  // Patches the scalar fields. Each is skipped when the backend value is unset:
  // the `value && value !== default` guard covers both the falsy sentinels
  // (name "", paidByUserId 0, status "") and the truthy ones (amount "0", the
  // zero date). status routes through the default branch.
  private patchMagicScalars(magicReceipt: Receipt, filledKeys: string[]): void {
    const keysWithDefaults = {
      name: "",
      amount: "0",
      date: "0001-01-01T00:00:00Z",
      paidByUserId: 0,
      status: "",
    } as any;
    Object.keys(keysWithDefaults).forEach((key) => {
      let value = (magicReceipt as any)[key] as string | Date;
      if (value && value !== keysWithDefaults[key]) {
        switch (key) {
          case "date":
            this.form.patchValue({
              date: this.handleDateMagicFill(value as string),
            });
            break;
          case "paidByUserId":
            this.patchMagicValue(key, magicReceipt);
            // patchValue updates the control but not the autocomplete's shown
            // text, which is seeded from the control only once on init.
            this.paidByAutocomplete()?.autocompleteComponent()?.syncSingleDisplay();
            break;
          default:
            this.patchMagicValue(key, magicReceipt);
        }

        filledKeys.push(key);
      }
    });
  }

  // Appends magic-filled items (and shares — items with a chargedToUserId) onto
  // the receiptItems array using the same builder the form uses elsewhere, which
  // also nests linkedItems and per-item categories/tags. Returns whether any were
  // added.
  private patchMagicItems(magicReceipt: Receipt): boolean {
    const items = magicReceipt.receiptItems ?? [];
    if (items.length === 0) {
      return false;
    }

    items.forEach((item) => {
      const itemForm = buildItemForm(
        item,
        this.originalReceipt()?.id?.toString(),
        !!item.chargedToUserId,
        this.syncAmountWithItems
      );
      this.receiptItemsFormArray.push(itemForm);
    });
    this.refreshComponentsAndSync();
    return true;
  }

  // Appends magic-filled custom field values. The magic-fill response carries no
  // field definition, so a value is only ingested when its field is in the loaded
  // catalog pool (otherwise it can't be rendered or edited); a field the receipt
  // already has a value for is skipped to avoid duplicates. Returns whether any
  // were added.
  //
  // A control the group's defaults auto-added is a special case: it is already on
  // the form but still EMPTY, so plain "skip what's present" would silently drop
  // the magic value for exactly the fields a group pre-adds. Those get filled in
  // place instead. Anything the user typed into, or added by hand, is left alone.
  private patchMagicCustomFields(magicReceipt: Receipt): boolean {
    const values = magicReceipt.customFields ?? [];
    if (values.length === 0) {
      return false;
    }

    let filledAny = false;
    values.forEach((value) => {
      if (this.fillEmptyAutoAppliedCustomField(value)) {
        filledAny = true;
        return;
      }

      if (!this.addCustomFieldControl(value.customFieldId, value)) {
        return;
      }

      this.markCustomFieldMenuItemSelected(value.customFieldId);
      filledAny = true;
    });
    return filledAny;
  }

  // Fills a still-empty, auto-applied custom field control with [value], returning
  // whether it did. The control is REPLACED rather than patched so it goes through
  // buildCustomOptionFormGroup's `?? null` / `?? false` normalization, like every
  // other creation path - patchValue with a partially populated CustomFieldValue
  // would write undefined into the value columns it doesn't carry.
  //
  // Filling it makes it the user's data, so it leaves autoAppliedCustomFieldIds and
  // a later group switch will no longer drop it.
  private fillEmptyAutoAppliedCustomField(value: CustomFieldValue): boolean {
    if (!this.autoAppliedCustomFieldIds.has(value.customFieldId)) {
      return false;
    }

    const index = this.findCustomFieldControlIndex(value.customFieldId);
    if (index < 0) {
      return false;
    }

    const control = this.customFieldsFormArray.at(index);
    if (!this.isCustomFieldControlEmpty(control)) {
      return false;
    }

    this.customFieldsFormArray.setControl(
      index,
      this.buildCustomOptionFormGroup(value)
    );
    this.autoAppliedCustomFieldIds.delete(value.customFieldId);
    this.markCustomFieldMenuItemSelected(value.customFieldId);
    return true;
  }

  // Appends a control for [customFieldId] to the custom fields form array,
  // returning whether one was added. A field missing from the loaded catalog
  // (this.customFields) can't be rendered or edited, and a field the form
  // already carries would render twice, so both are skipped. [value] seeds the
  // control (magic fill supplies one); omit it for an empty field.
  private addCustomFieldControl(
    customFieldId: number,
    value?: CustomFieldValue
  ): boolean {
    const definition = this.customFields().find(
      (field) => field.id === customFieldId
    );
    if (!definition) {
      return false;
    }

    const alreadyPresent = this.customFieldsFormArray.controls.some(
      (control) => control.value?.["customFieldId"] === customFieldId
    );
    if (alreadyPresent) {
      return false;
    }

    this.customFieldsFormArray.push(
      this.buildCustomOptionFormGroup(
        value ?? ({ customFieldId } as CustomFieldValue)
      )
    );
    return true;
  }

  // Removes [customFieldId]'s control, if the form carries one. The index guard
  // is load-bearing: FormArray.removeAt(-1) splices off the LAST control, so an
  // unguarded findIndex would drop an unrelated field.
  private removeCustomFieldControl(customFieldId: number): void {
    const index = this.findCustomFieldControlIndex(customFieldId);
    if (index >= 0) {
      this.customFieldsFormArray.removeAt(index);
    }
  }

  // Index of [customFieldId]'s control in the custom fields form array, or -1.
  private findCustomFieldControlIndex(customFieldId: number): number {
    return this.customFieldsFormArray.controls.findIndex(
      (control) =>
        control.value?.["customFieldId"]?.toString() === customFieldId.toString()
    );
  }

  // Whether a custom field control holds nothing the user typed. Every typed
  // column must be null-or-empty AND booleanValue falsy — buildCustomOptionFormGroup
  // seeds booleanValue to false, so a naive "every value is null" check would call
  // every control non-empty. A BOOLEAN deliberately left false counts as empty.
  private isCustomFieldControlEmpty(group: AbstractControl): boolean {
    const value = group.value ?? {};
    const isBlank = (columnValue: unknown): boolean =>
      columnValue === null || columnValue === undefined || columnValue === "";

    return (
      isBlank(value["stringValue"]) &&
      isBlank(value["dateValue"]) &&
      isBlank(value["selectValue"]) &&
      isBlank(value["currencyValue"]) &&
      !value["booleanValue"]
    );
  }

  // Flips the manage-fields menu entry to selected so the newly added custom
  // field renders.
  private markCustomFieldMenuItemSelected(customFieldId: number): void {
    this.setCustomFieldMenuItemSelection(customFieldId, true);
  }

  // Clears the manage-fields menu entry for a custom field the form no longer
  // carries, so the menu keeps matching the rendered fields.
  private markCustomFieldMenuItemDeselected(customFieldId: number): void {
    this.setCustomFieldMenuItemSelection(customFieldId, false);
  }

  // Immutable array replace - required under zoneless CD, mirroring
  // customFieldChanged.
  private setCustomFieldMenuItemSelection(
    customFieldId: number,
    selected: boolean
  ): void {
    const menuValue = customFieldId.toString();
    const index = this.customFieldsStatefulMenuItems().findIndex(
      (item) => item.value === menuValue
    );
    if (index === -1) {
      return;
    }

    const updated = Array.from(this.customFieldsStatefulMenuItems());
    updated[index] = { ...updated[index], selected: selected };
    this.customFieldsStatefulMenuItems.set(updated);
  }

  // Hands magic-filled comments to the comments child, which owns them and is
  // mode-aware (add mode collects them for the create submit; edit mode POSTs
  // each as an individual resource). Returns whether the child handled them.
  private patchMagicComments(magicReceipt: Receipt): boolean {
    const comments = magicReceipt.comments ?? [];
    const commentsComponent = this.receiptCommentsComponent();
    if (comments.length === 0 || !commentsComponent) {
      return false;
    }

    commentsComponent.addMagicFilledComments(comments);
    return true;
  }

  private showMagicFillResult(filledKeys: string[]): void {
    if (filledKeys.length === 0) {
      this.snackbarService.error(
        "Could not find any values to fill! Try reuploading a clearer image."
      );
      return;
    }

    // Map the raw form keys of the added fields to reader-friendly labels; the
    // existing scalar keys map to themselves.
    const labels: { [key: string]: string } = {
      paidByUserId: "paid by",
      receiptItems: "items",
      customFields: "custom fields",
    };
    const filledLabels = filledKeys.map((key) => labels[key] ?? key);
    const successString = `Magic fill successfully filled ${filledLabels.join(
      ", "
    )} from selected image!`;
    this.snackbarService.success(successString, {
      duration: 10000,
    });
  }

  private patchMagicValue(key: string, magicReceipt: Receipt): void {
    this.form.patchValue({
      [key]: (magicReceipt as any)[key],
    });
  }

  private handleDateMagicFill(value: string): Date | null {
    return this.formatMagicFilledDate(value);
  }

  // Appends the magic-filled categories/tags that resolve to an entry in the
  // available pool and aren't already on the receipt (edit mode can re-return an
  // existing selection, which the picker itself would dedupe). Returns whether
  // any were added, so an empty/unmatched/all-duplicate response doesn't report a
  // phantom fill.
  private handleCategoryAndTagMagicFill(
    formKey: "categories" | "tags",
    value: Category[] | Tag[],
    arrayToFilter: Category[] | Tag[]
  ): boolean {
    const itemsFormArray = this.form.get(formKey) as FormArray;
    const existingIds = new Set(
      itemsFormArray.controls.map((control) => control.value?.id)
    );
    const magicIds = value.map((foundItem) => foundItem.id);
    const itemsToPush = (arrayToFilter as any[]).filter(
      (item) => magicIds.includes(item.id) && !existingIds.has(item.id)
    );
    itemsToPush.forEach((c) => {
      itemsFormArray.push(this.formBuilder.control(c));
    });
    return itemsToPush.length > 0;
  }

  // Magic fill returns the date as midnight UTC of the day it read, so it
  // becomes the datepicker's local midnight of that UTC day — the same
  // conversion a saved receipt's date gets on load.
  private formatMagicFilledDate(date: string): Date | null {
    return calendarDayToLocalDate(date);
  }

  public uploadImageButtonClicked(): void {
    this.uploadImageComponent().clickInput();
  }

  public updateComments(commentsArray: FormArray): void {
    this.form.removeControl("comments");
    this.form.addControl("comments", commentsArray);
  }

  public toggleHistory(): void {
    if (this.historyOpen()) {
      this.closeHistory();
    } else {
      this.historyOpen.set(true);
    }
  }

  public closeHistory(): void {
    this.historyOpen.set(false);
    this.historyOccupied.set(null);
  }

  public duplicateReceipt(): void {
    const dialogRef = this.matDialog.open(ConfirmationDialogComponent);

    setDialogInputs(dialogRef, {
      headerText: "Duplicate Receipt",
      dialogContent: `Are you sure you would like to duplicate the receipt ${this.originalReceipt()?.name}?`,
    });

    dialogRef
      .afterClosed()
      .pipe(
        take(1),
        tap((confirmed) => {
          if (confirmed) {
            this.receiptService
              .duplicateReceipt(this.originalReceipt()?.id as number)
              .pipe(
                take(1),
                tap((r: Receipt) => {
                  this.duplicatedReceiptId.set(r.id.toString());
                  this.duplicatedSnackbarRef = this.snackbarService.successFromTemplate(
                    this.successDuplicateSnackbar(),
                    { duration: 8000 }
                  );
                })
              )
              .subscribe();
          }
        })
      )
      .subscribe();
  }

  public imageFileLoaded(command: ReceiptFileUploadCommand): void {
    switch (this.mode()) {
      case FormMode.add:
        this.filesToUpload.update(files => [...files, command]);
        break;
      case FormMode.edit:
        this.imageUploadsInFlight.update(count => count + 1);
        this.receiptImageService
          .uploadReceiptImage(
            command.file,
            this.originalReceipt()?.id as number,
            ""
          )
          .pipe(
            tap((data) => {
              this.snackbarService.success("Successfully uploaded image(s)");
              this.images.update(imgs => [...imgs, data]);
            }),
            finalize(() => this.imageUploadsInFlight.update(count => count - 1))
          )
          .subscribe();
        break;

      default:
        break;
    }
  }

  public closeSuccessDuplicateSnackbar(): void {
    this.duplicatedSnackbarRef.dismiss();
  }

  public toggleShowImages(): void {
    this.showImages = !this.showImages;
  }

  public zoomImageIn(): void {
    this.carouselComponent()?.zoomIn();
  }

  public zoomImageOut(): void {
    this.carouselComponent()?.zoomOut();
  }

  public expandImage(): void {
    // No maxHeight on purpose: leaving it undefined is what puts the CDK on its
    // flush-vertical path, giving the pane the full viewport height the canvas
    // stage then fills. Setting one silently re-centres the dialog.
    this.expandedImageDialog = this.matDialog.open(this.expandedImageTemplate(), {
      width: "75%",
      height: "100%",
      // The close button is the only tabbable control, so the default
      // "first-tabbable" focus opens the viewer with a focus ring drawn around
      // it, which reads as a selected button over the image.
      autoFocus: "dialog",
    });
  }

  public closeExpandedImage(): void {
    this.expandedImageDialog?.close();
  }

  // TODO: Add functionality to dashboard
  public downloadImage(): void {
    const currentImage = this.images()[this.currentImageIndex];
    this.receiptImageService.downloadReceiptImageById(currentImage.id)
      .pipe(
        take(1),
        tap((blob) => {
          downloadFile(blob, currentImage.name);
        })
      )
      .subscribe();
  }

  public initItemListAddMode(): void {
    this.triggerItemListAddMode.set(true);
    // Reset the trigger after a short delay to allow for re-triggering
    setTimeout(() => this.triggerItemListAddMode.set(false), 100);
  }

  private isAnyInputFocused(): boolean {
    const activeElement = document.activeElement;
    return (activeElement?.tagName === "INPUT") ||
      (activeElement?.tagName === "TEXTAREA") ||
      (activeElement?.tagName === "SELECT") ||
      (activeElement?.hasAttribute("contenteditable") || false);
  }

  public initShareListAddMode(): void {
    this.triggerShareListAddMode.set(true);
    // Reset the trigger after a short delay to allow for re-triggering
    setTimeout(() => this.triggerShareListAddMode.set(false), 100);
  }

  public onItemAdded(item: Item): void {
    const newFormGroup = buildItemForm(item, this.originalReceipt()?.id?.toString(), !!item.chargedToUserId, this.syncAmountWithItems);
    this.receiptItemsFormArray.push(newFormGroup);
    this.refreshComponentsAndSync();
  }

  public onItemRemoved(data: { item: Item; arrayIndex: number; isLinkedItem?: boolean; linkedItemIndex?: number }): void {
    if (data.isLinkedItem && data.linkedItemIndex !== undefined) {
      const parentItemFormGroup = this.receiptItemsFormArray.at(data.arrayIndex) as FormGroup;
      const linkedItemsArray = parentItemFormGroup.get("linkedItems") as FormArray;
      if (linkedItemsArray && data.linkedItemIndex < linkedItemsArray.length) {
        linkedItemsArray.removeAt(data.linkedItemIndex);
      }
    } else {
      this.receiptItemsFormArray.removeAt(data.arrayIndex);
    }

    this.refreshComponentsAndSync();
  }

  public onQuickActionItemsAdded(data: { items: Item[], itemIndex?: number }): void {
    const { items, itemIndex } = data;

    if (itemIndex !== undefined) {
      this.addLinkedItems(items, itemIndex);
    } else {
      // Adding items as regular receipt items
      items.forEach(item => {
        const newFormGroup = buildItemForm(item, this.originalReceipt()?.id?.toString(), true, this.syncAmountWithItems);
        this.receiptItemsFormArray.push(newFormGroup);
      });
    }

    this.refreshComponentsAndSync();
  }

  public onItemSplit(data: { items: Item[], itemIndex: number }): void {
    const { items, itemIndex } = data;
    this.addLinkedItems(items, itemIndex);
    this.refreshComponentsAndSync();
  }

  private addLinkedItems(items: Item[], itemIndex: number): void {
    // Adding items as linkedItems to an existing item
    const targetItemFormGroup = this.receiptItemsFormArray.at(itemIndex) as FormGroup;
    let linkedItemsArray = targetItemFormGroup.get("linkedItems") as FormArray;

    if (!linkedItemsArray) {
      // Create linkedItems FormArray if it doesn't exist
      linkedItemsArray = this.formBuilder.array([]);
      targetItemFormGroup.addControl("linkedItems", linkedItemsArray);
    }

    // Add each item to the linkedItems array
    items.forEach(item => {
      const newFormGroup = buildItemForm(item, this.originalReceipt()?.id?.toString(), true, this.syncAmountWithItems);
      linkedItemsArray.push(newFormGroup);
    });
  }

  private refreshComponentsAndSync(): void {
    this.shareListComponent()?.setUserItemMap();
    this.itemListComponent()?.setItems();

    // Auto-sync amount if enabled
    if (this.syncAmountWithItems) {
      this.updateAmountFromItems();
    }
  }

  public onAllItemsResolved(userId: string): void {
    // The actual item status updates are handled by the child component
    // We don't need to do anything here as the form will reflect the changes
  }

  public queueNext(): void {
    if (this.queueIndex() < this.queueIds().length - 1) {
      this.receiptQueueService.queueNext(this.queueIndex(), this.queueIds(), this.queueMode ?? QueueMode.VIEW,);
    }
  }

  public queuePrevious(): void {
    if (this.queueIndex() > 0) {
      this.receiptQueueService.queuePrevious(this.queueIndex(), this.queueIds(), this.queueMode ?? QueueMode.VIEW,);
    }
  }

  public customFieldChanged(item: StatefulMenuItem): void {
    const newCustomFields = Array.from(this.customFieldsStatefulMenuItems());
    const selectedItemIndex = this.customFieldsStatefulMenuItems().findIndex(customField => customField.value === item.value);

    newCustomFields[selectedItemIndex] = {
      ...item,
      selected: !item.selected
    };

    this.customFieldsStatefulMenuItems.set(newCustomFields);

    const customFieldId = Number(item.value);
    // Either direction hands the field to the user: a group default they toggled
    // off - or off and back on - must never be swapped out by a later group
    // change.
    this.autoAppliedCustomFieldIds.delete(customFieldId);

    // Custom field was just selected
    if (this.customFieldsStatefulMenuItems()[selectedItemIndex].selected) {
      this.addCustomFieldControl(customFieldId);
    } else {
      // Custom field was just removed
      this.removeCustomFieldControl(customFieldId);
    }
  }

  public submit(): void {
    if (this.shareListComponent().userExpansionPanels().length > 0) {
      this.shareListComponent().userExpansionPanels().forEach(
        (p: MatExpansionPanel) => p.close()
      );
    }
    if (this.form.invalid) {
      return;
    }

    // Mirrors the server's role-required fields check, so the user is told
    // before a round trip rather than by a 400.
    const missingComment = this.isCommentMissing();
    const missingImage = this.isImageMissing();
    if (missingComment || missingImage) {
      this.snackbarService.error(missingReceiptRequirementsMessage(missingComment, missingImage));
      return;
    }

    if (this.originalReceipt()) {
      this.updateReceipt();
    } else if (this.mode() === FormMode.add) {
      this.createReceipt();
    }
  }

  // The form value as it goes on the wire. The receipt's date and every DATE
  // custom field are calendar days, sent as midnight UTC of the day picked
  // ("2026-09-30T00:00:00.000Z") rather than the datepicker's local midnight,
  // which is a different UTC day east of Greenwich. Converted on a copy, never
  // in the form, so the datepickers keep their local Dates.
  private buildSubmitCommand(): any {
    const value = this.form.value;

    return {
      ...value,
      date: value.date ? toMidnightUtc(value.date) : value.date,
      customFields: (value.customFields ?? []).map((customField: CustomFieldValue) =>
        customField.dateValue
          ? { ...customField, dateValue: toMidnightUtc(customField.dateValue as Date | string) }
          : customField
      ),
    };
  }

  // One multipart call carries the receipt, its comments (on the form value)
  // and its queued images, so the server sees the images at create time and the
  // create is atomic - there is no "receipt added but images failed" state.
  private createReceipt(): void {
    this.receiptService
      .createReceiptWithFiles(
        this.buildSubmitCommand(),
        this.filesToUpload().map((file) => file.file)
      )
      .pipe(
        take(1),
        tap((r: Receipt) => {
          this.snackbarService.success("Successfully added receipt");
          this.router.navigate([`/receipts/${r.id}/view`]);
        })
      )
      .subscribe();
  }

  private updateReceipt(): void {
    this.receiptService
      .updateReceipt(this.originalReceipt()?.id as number, this.buildSubmitCommand())
      .pipe(
        take(1),
        tap(() => {
          this.snackbarService.success("Successfully updated receipt");

          if (this.queueIndex() === -1) {
            this.router.navigate([`/receipts/${this.originalReceipt()?.id}/view`]);
          } else if (this.queueIndex() >= 0 && this.queueIndex() !== this.queueIds().length - 1) {
            this.queueNext();
          } else if (this.queueIndex() === this.queueIds().length - 1) {
            this.snackbarService.success("Successfully updated receipt. Congratulations! You have reached the end of the queue.");
          }
        })
      )
      .subscribe();
  }
}
