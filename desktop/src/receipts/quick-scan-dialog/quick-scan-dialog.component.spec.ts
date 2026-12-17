import { provideHttpClientTesting } from "@angular/common/http/testing";
import { CUSTOM_ELEMENTS_SCHEMA } from "@angular/core";
import { ComponentFixture, TestBed, } from "@angular/core/testing";
import { FormArray, FormControl, ReactiveFormsModule } from "@angular/forms";
import { MatDialog, MatDialogModule, MatDialogRef } from "@angular/material/dialog";
import { MatSnackBarModule } from "@angular/material/snack-bar";
import { ActivatedRoute } from "@angular/router";
import { NgxsModule, Store } from "@ngxs/store";
import { of } from "rxjs";
import { LayoutState } from "src/store/layout.state";
import { ReceiptFileUploadCommand } from "../../interfaces";
import { ApiModule, ReceiptService, ReceiptStatus } from "../../open-api";
import { SnackbarService } from "../../services";
import { AuthState, GroupState } from "../../store";
import { QUICK_SCAN_COMMENT_MAX_LENGTH, QuickScanDialogComponent } from "./quick-scan-dialog.component";
import { provideHttpClient, withInterceptorsFromDi, withXhr } from "@angular/common/http";
import type { Mock, MockInstance } from "vitest";

describe("QuickScanDialogComponent", () => {
  let component: QuickScanDialogComponent;
  let fixture: ComponentFixture<QuickScanDialogComponent>;
  let store: Store;

  beforeEach(() => {
    TestBed.configureTestingModule({
    schemas: [CUSTOM_ELEMENTS_SCHEMA],
    imports: [ApiModule,
        MatDialogModule,
        MatSnackBarModule,
        NgxsModule.forRoot([AuthState, GroupState, LayoutState]),
        ReactiveFormsModule,
        QuickScanDialogComponent],
    providers: [
        {
            provide: ActivatedRoute,
            useValue: {},
        },
        {
            provide: MatDialog,
            useValue: {}
        },
        {
            provide: MatDialogRef<QuickScanDialogComponent>,
            useValue: {
                close: () => { },
            },
        },
        provideHttpClient(withXhr(), withInterceptorsFromDi()),
        provideHttpClientTesting(),
    ]
});
    fixture = TestBed.createComponent(QuickScanDialogComponent);
    store = TestBed.inject(Store);
    component = fixture.componentInstance;
    fixture.detectChanges();
  });

  it("should create", () => {
    expect(component).toBeTruthy();
  });

  describe("images loading spinner", () => {
    const spinner = (): HTMLElement | null =>
      fixture.nativeElement.querySelector('[data-testid="quick-scan-images-loading"]');

    const render = async (): Promise<void> => {
      fixture.detectChanges();
      await fixture.whenStable();
    };

    it("replaces the empty-state prompt while a file is converting", async () => {
      component.imagesProcessing.set(true);
      await render();

      expect(spinner()).toBeTruthy();
      expect(fixture.nativeElement.textContent).not.toContain("Select images to upload");

      component.imagesProcessing.set(false);
      await render();

      expect(spinner()).toBeNull();
      expect(fixture.nativeElement.textContent).toContain("Select images to upload");
    });

    // app-upload-image is an unknown element under CUSTOM_ELEMENTS_SCHEMA, so the
    // (processingChange) binding is a plain DOM listener on its host.
    it("wires the upload control's processingChange to imagesProcessing", () => {
      const set = vi.spyOn(component.imagesProcessing, "set");

      fixture.nativeElement
        .querySelector("app-upload-image")
        .dispatchEvent(new CustomEvent("processingChange"));

      expect(set).toHaveBeenCalled();
    });
  });

  it("should init form correctly", () => {
    component.ngOnInit();

    expect(component.form.value).toEqual({
      paidByUserIds: [],
      statuses: [],
      groupIds: [],
      categories: [],
      tags: [],
      comments: [],
    });
  });

  it("should push fileData into images when loaded", () => {
    const originalCreateObjectURL = URL.createObjectURL;
    URL.createObjectURL = vi.fn().mockReturnValue("awesome");
    const fileData = {} as ReceiptFileUploadCommand;
    component.fileLoaded(fileData);

    expect(component.images).toEqual([fileData]);
    URL.createObjectURL = originalCreateObjectURL;
  });

  it("should close the dialog", () => {
    const dialogSpy = vi.spyOn(TestBed.inject(MatDialogRef), "close");

    component.cancelButtonClicked();

    expect(dialogSpy).toHaveBeenCalled();
  });

  it("should show error if no image has been selected", () => {
    const snackbarSpy = vi.spyOn(TestBed.inject(SnackbarService), "error");

    component.submitButtonClicked();

    expect(snackbarSpy).toHaveBeenCalledWith(
      "Please select images to upload"
    );
  });

  it("should push new image when there are no user preferences", () => {
    component.fileLoaded({} as any);

    expect(component.form.value).toEqual({
      paidByUserIds: [""],
      statuses: [""],
      groupIds: [""],
      categories: [[]],
      tags: [[]],
      comments: [""],
    });
    expect(component.images).toEqual([{} as any]);
  });

  it("should push new image when there user preferences", () => {
    store.reset({
      auth: {
        userPreferences: {
          quickScanDefaultPaidById: 1,
          quickScanDefaultStatus: ReceiptStatus.Open,
          quickScanDefaultGroupId: 1,
        },
      },
      groups: { groups: [], selectedGroupId: "", selectedDashboardId: "" },
    });

    component.fileLoaded({} as any);

    expect(component.form.value).toEqual({
      paidByUserIds: [1],
      statuses: [ReceiptStatus.Open],
      groupIds: [1],
      categories: [[]],
      tags: [[]],
      comments: [""],
    });
    expect(component.images).toEqual([{} as any]);
  });

  it("seeds the user's only group when they have no default group preference", () => {
    // The All group ships alongside every real group and is never a quick-scan
    // target, so a single-group user still has two entries in state.
    store.reset({
      auth: {},
      groups: {
        groups: [
          { id: 1, name: "All Groups", isAllGroup: true },
          { id: 7, name: "My Receipts", isAllGroup: false },
        ],
        selectedGroupId: "",
        selectedDashboardId: "",
      },
    });

    component.fileLoaded({} as any);

    expect(component.groupIds.value).toEqual([7]);
  });

  it("prefers the quick-scan default group over the user's only group", () => {
    store.reset({
      auth: { userPreferences: { quickScanDefaultGroupId: 3 } },
      groups: {
        groups: [{ id: 7, name: "My Receipts", isAllGroup: false }],
        selectedGroupId: "",
        selectedDashboardId: "",
      },
    });

    component.fileLoaded({} as any);

    expect(component.groupIds.value).toEqual([3]);
  });

  it("leaves the group blank when the user belongs to more than one", () => {
    store.reset({
      auth: {},
      groups: {
        groups: [
          { id: 7, name: "My Receipts", isAllGroup: false },
          { id: 8, name: "Household", isAllGroup: false },
        ],
        selectedGroupId: "",
        selectedDashboardId: "",
      },
    });

    component.fileLoaded({} as any);

    expect(component.groupIds.value).toEqual([""]);

    // With no group picked there is no config to honour, so only the Group field renders.
    expect(component.showPaidBy(0)).toBe(false);
    expect(component.showStatus(0)).toBe(false);
    expect(component.showCategories(0)).toBe(false);
    expect(component.showTags(0)).toBe(false);
    expect(component.showComment(0)).toBe(false);
  });

  it("requires only the group while none is selected", () => {
    store.reset({
      auth: {},
      groups: {
        groups: [
          { id: 7, name: "My Receipts", isAllGroup: false },
          { id: 8, name: "Household", isAllGroup: false },
        ],
        selectedGroupId: "",
        selectedDashboardId: "",
      },
    });

    component.fileLoaded({} as any);

    // A hidden field is never required, so nothing but Group can block the submit.
    expect(component.paidByUserIds.at(0).valid).toBe(true);
    expect(component.statuses.at(0).valid).toBe(true);
    expect(component.categories.at(0).valid).toBe(true);
    expect(component.tags.at(0).valid).toBe(true);
    expect(component.comments.at(0).valid).toBe(true);
    expect(component.groupIds.at(0).valid).toBe(false);
    expect(component.form.invalid).toBe(true);
  });

  it("keeps the paid-by and status prefills while no group is selected", () => {
    // The regression guard for the prefill wipe. configureImages() clears any field it considers
    // hidden, and every FormArray.push in fileLoaded() emits valueChanges -- so it runs while the
    // group is still blank. Clearing there would destroy the caller's quickScanDefault* prefills
    // and never put them back. Two groups so soleGroupId cannot seed one.
    store.reset({
      auth: {
        userPreferences: {
          quickScanDefaultPaidById: 1,
          quickScanDefaultStatus: ReceiptStatus.Open,
        },
      },
      groups: {
        groups: [
          { id: 7, name: "My Receipts", isAllGroup: false },
          { id: 8, name: "Household", isAllGroup: false },
        ],
        selectedGroupId: "",
        selectedDashboardId: "",
      },
    });

    component.fileLoaded({} as any);

    expect(component.paidByUserIds.at(0).value).toEqual(1);
    expect(component.statuses.at(0).value).toEqual(ReceiptStatus.Open);
    expect(component.groupIds.at(0).value).toEqual("");
  });

  it("clears a field the selected group hides, but not one hidden only because no group is picked", () => {
    // Both halves of the clear-gate in one case: the prefill survives a blank group, then the same
    // prefill is cleared once a group whose config hides paid-by is chosen (so the server backfills
    // its configured default rather than receiving a stale value).
    store.reset({
      auth: {
        userPreferences: {
          quickScanDefaultPaidById: 1,
          quickScanDefaultStatus: ReceiptStatus.Open,
        },
      },
      groups: {
        groups: [
          { id: 7, name: "My Receipts", isAllGroup: false },
          {
            id: 8,
            name: "Household",
            isAllGroup: false,
            groupReceiptSettings: { quickScanPaidByEnabled: false },
          },
        ],
        selectedGroupId: "",
        selectedDashboardId: "",
      },
    });

    component.fileLoaded({} as any);
    expect(component.paidByUserIds.at(0).value).toEqual(1);

    component.groupIds.at(0).setValue(8);

    expect(component.showPaidBy(0)).toBe(false);
    expect(component.paidByUserIds.at(0).value).toEqual("");
  });

  it("should drive field visibility and required-ness from the selected group's settings", () => {
    const group = {
      id: 2,
      groupReceiptSettings: {
        quickScanPaidByEnabled: false,
        quickScanPaidByRequired: false,
        quickScanStatusEnabled: true,
        quickScanStatusRequired: true,
        quickScanCategoriesEnabled: true,
        quickScanCategoriesRequired: true,
        quickScanTagsEnabled: false,
        quickScanTagsRequired: false,
      },
    };
    store.reset({
      auth: {},
      groups: { groups: [group], selectedGroupId: "", selectedDashboardId: "" },
    });

    component.fileLoaded({} as any);
    component.groupIds.at(0).setValue(2);

    expect(component.showPaidBy(0)).toBe(false);
    expect(component.showStatus(0)).toBe(true);
    expect(component.showCategories(0)).toBe(true);
    expect(component.showTags(0)).toBe(false);

    // Required category with no selection is invalid; status is required and empty.
    expect(component.categories.at(0).valid).toBe(false);
    expect(component.statuses.at(0).valid).toBe(false);
    // Hidden paid-by is not required.
    expect(component.paidByUserIds.at(0).valid).toBe(true);
  });

  it("should send category and tag ids per image on submit", () => {
    const originalCreateObjectURL = URL.createObjectURL;
    try {
      URL.createObjectURL = vi.fn().mockReturnValue("blob");

      const group = {
        id: 2,
        groupReceiptSettings: {
          quickScanPaidByEnabled: false,
          quickScanPaidByRequired: false,
          quickScanStatusEnabled: true,
          quickScanStatusRequired: false,
          quickScanCategoriesEnabled: true,
          quickScanCategoriesRequired: true,
          quickScanTagsEnabled: true,
          quickScanTagsRequired: false,
        },
      };
      store.reset({
        auth: {
          groupCategories: { 2: [{ id: 10, name: "c" }] },
          groupTags: { 2: [{ id: 20, name: "t" }] },
        },
        groups: { groups: [group], selectedGroupId: "", selectedDashboardId: "" },
      });

      const receiptService = TestBed.inject(ReceiptService);
      const serviceSpy = vi
        .spyOn(receiptService, "quickScanReceipt")
        .mockReturnValue(of({} as any));

      const fileData = { file: { name: "a" } } as any;
      component.fileLoaded(fileData);
      component.groupIds.at(0).setValue(2);
      // Categories/tags are per-image FormArrays; selections are pushed onto them
      // (as the autocomplete does), not set wholesale.
      (component.categories.at(0) as FormArray).push(new FormControl({ id: 10, name: "c" }));
      (component.tags.at(0) as FormArray).push(new FormControl({ id: 20, name: "t" }));

      component.submitButtonClicked();

      expect(serviceSpy).toHaveBeenCalledWith(
        [fileData.file],
        [2],
        [""],
        [""],
        ["10"],
        ["20"],
        [""]
      );
    } finally {
      URL.createObjectURL = originalCreateObjectURL;
    }
  });
  describe("comment field", () => {
    // The comment field needs the group config AND group.comments.create, so every case seeds both.
    const seedStore = (
      settings: Record<string, boolean>,
      groupPermissions: Record<number, string[]> = { 2: ["group.comments.create"] },
    ) => {
      store.reset({
        auth: { groupPermissions },
        groups: {
          groups: [{ id: 2, groupReceiptSettings: settings }],
          selectedGroupId: "",
          selectedDashboardId: "",
        },
      });
    };

    it("should show and require the comment per the group config", () => {
      seedStore({ quickScanCommentEnabled: true, quickScanCommentRequired: true });

      component.fileLoaded({} as any);
      component.groupIds.at(0).setValue(2);

      expect(component.showComment(0)).toBe(true);
      // Required and empty.
      expect(component.comments.at(0).valid).toBe(false);

      component.comments.at(0).setValue("A note");
      expect(component.comments.at(0).valid).toBe(true);
    });

    it("should show an optional comment without requiring it", () => {
      seedStore({ quickScanCommentEnabled: true, quickScanCommentRequired: false });

      component.fileLoaded({} as any);
      component.groupIds.at(0).setValue(2);

      expect(component.showComment(0)).toBe(true);
      expect(component.comments.at(0).valid).toBe(true);
    });

    it("should hide the comment by default", () => {
      seedStore({});

      component.fileLoaded({} as any);
      component.groupIds.at(0).setValue(2);

      expect(component.showComment(0)).toBe(false);
    });

    it("should hide the comment when the group hides comments", () => {
      seedStore({ hideComments: true, quickScanCommentEnabled: true, quickScanCommentRequired: true });

      component.fileLoaded({} as any);
      component.groupIds.at(0).setValue(2);

      expect(component.showComment(0)).toBe(false);
      // Not required either - otherwise the hidden field would block every submit.
      expect(component.comments.at(0).valid).toBe(true);
    });

    it("should hide the comment without group.comments.create", () => {
      seedStore({ quickScanCommentEnabled: true, quickScanCommentRequired: true }, { 2: [] });

      component.fileLoaded({} as any);
      component.groupIds.at(0).setValue(2);

      expect(component.showComment(0)).toBe(false);
      expect(component.comments.at(0).valid).toBe(true);
    });

    it("should show and require the comment when the caller's role requires one", () => {
      // The group's own quick-scan config leaves the comment off entirely.
      store.reset({
        auth: {
          groupPermissions: { 2: ["group.comments.create"] },
          groupReceiptRequirements: { 2: { commentRequired: true, imageRequired: false } },
        },
        groups: {
          groups: [{ id: 2, groupReceiptSettings: {} }],
          selectedGroupId: "",
          selectedDashboardId: "",
        },
      });

      component.fileLoaded({} as any);
      component.groupIds.at(0).setValue(2);

      expect(component.showComment(0)).toBe(true);
      expect(component.comments.at(0).valid).toBe(false);

      component.comments.at(0).setValue("Required by role");
      expect(component.comments.at(0).valid).toBe(true);
    });

    it("should accept a comment at the maximum length and reject one over it", () => {
      seedStore({ quickScanCommentEnabled: true });

      component.fileLoaded({} as any);
      component.groupIds.at(0).setValue(2);

      component.comments.at(0).setValue("a".repeat(QUICK_SCAN_COMMENT_MAX_LENGTH));
      expect(component.comments.at(0).valid).toBe(true);

      component.comments.at(0).setValue("a".repeat(QUICK_SCAN_COMMENT_MAX_LENGTH + 1));
      expect(component.comments.at(0).valid).toBe(false);
      expect(component.comments.at(0).hasError("maxlength")).toBe(true);
    });

    // The backend counts runes, so the cap must count code points too - Validators.maxLength
    // counts UTF-16 code units and would reject 500 emoji the API accepts.
    it("should count the comment length in code points, not UTF-16 units", () => {
      seedStore({ quickScanCommentEnabled: true });

      component.fileLoaded({} as any);
      component.groupIds.at(0).setValue(2);

      // 500 supplementary characters = 1000 UTF-16 units but 500 code points.
      component.comments.at(0).setValue("😀".repeat(QUICK_SCAN_COMMENT_MAX_LENGTH));
      expect(component.comments.at(0).valid).toBe(true);

      component.comments.at(0).setValue("😀".repeat(QUICK_SCAN_COMMENT_MAX_LENGTH + 1));
      expect(component.comments.at(0).hasError("maxlength")).toBe(true);
    });

    // QuickScanCommand trims each comment on parse, so whitespace-only arrives empty and the
    // group's required check 400s - the form has to refuse it first.
    it("should reject a whitespace-only comment when one is required", () => {
      seedStore({ quickScanCommentEnabled: true, quickScanCommentRequired: true });

      component.fileLoaded({} as any);
      component.groupIds.at(0).setValue(2);

      component.comments.at(0).setValue("   \n\t ");
      expect(component.comments.at(0).valid).toBe(false);
      expect(component.comments.at(0).hasError("required")).toBe(true);

      component.comments.at(0).setValue("  A real note  ");
      expect(component.comments.at(0).valid).toBe(true);
    });

    it("should allow a whitespace-only comment when one is not required", () => {
      seedStore({ quickScanCommentEnabled: true, quickScanCommentRequired: false });

      component.fileLoaded({} as any);
      component.groupIds.at(0).setValue(2);

      component.comments.at(0).setValue("   ");
      expect(component.comments.at(0).valid).toBe(true);
    });

    // setRequired removes by reference, so a recompute that turns required off must actually
    // drop the trim-aware validator rather than leaving the field permanently required.
    it("should drop the required check when the group stops requiring a comment", () => {
      seedStore({ quickScanCommentEnabled: true, quickScanCommentRequired: true });

      component.fileLoaded({} as any);
      component.groupIds.at(0).setValue(2);
      component.comments.at(0).setValue("   ");
      expect(component.comments.at(0).valid).toBe(false);

      seedStore({ quickScanCommentEnabled: true, quickScanCommentRequired: false });
      component.groupIds.at(0).setValue(2);
      expect(component.comments.at(0).valid).toBe(true);
    });

    // setRequired composes validators additively, so a show/require recompute must not drop the
    // length cap that was attached when the control was created.
    it("should keep the length cap after the group config is re-applied", () => {
      seedStore({ quickScanCommentEnabled: true, quickScanCommentRequired: true });

      component.fileLoaded({} as any);
      component.groupIds.at(0).setValue(2);
      component.groupIds.at(0).setValue(2);

      component.comments.at(0).setValue("a".repeat(QUICK_SCAN_COMMENT_MAX_LENGTH + 1));
      expect(component.comments.at(0).hasError("maxlength")).toBe(true);
    });

    it("should clear a hidden comment so nothing stale is submitted", () => {
      seedStore({ quickScanCommentEnabled: true });

      component.fileLoaded({} as any);
      component.groupIds.at(0).setValue(2);
      component.comments.at(0).setValue("typed before the group hid the field");

      seedStore({ quickScanCommentEnabled: false });
      component.groupIds.at(0).setValue(2);

      expect(component.showComment(0)).toBe(false);
      expect(component.comments.at(0).value).toBe("");
    });

    it("should send the comment per image on submit", () => {
      const originalCreateObjectURL = URL.createObjectURL;
      try {
        URL.createObjectURL = vi.fn().mockReturnValue("blob");
        seedStore({
          quickScanPaidByEnabled: false,
          quickScanStatusEnabled: false,
          quickScanCommentEnabled: true,
          quickScanCommentRequired: true,
        });

        const receiptService = TestBed.inject(ReceiptService);
        const serviceSpy = vi
          .spyOn(receiptService, "quickScanReceipt")
          .mockReturnValue(of({} as any));

        const fileData = { file: { name: "a" } } as any;
        component.fileLoaded(fileData);
        component.groupIds.at(0).setValue(2);
        component.comments.at(0).setValue("Client dinner");

        component.submitButtonClicked();

        expect(serviceSpy).toHaveBeenCalledWith(
          [fileData.file],
          [2],
          [""],
          [""],
          [""],
          [""],
          ["Client dinner"]
        );
      } finally {
        URL.createObjectURL = originalCreateObjectURL;
      }
    });
  });

  describe("blocked submit", () => {
    let scrollIntoView: Mock<Element["scrollIntoView"]>;
    let snackbarError: MockInstance<SnackbarService["error"]>;

    beforeEach(() => {
      // jsdom does not implement scrollIntoView.
      scrollIntoView = vi.fn<Element["scrollIntoView"]>();
      Element.prototype.scrollIntoView = scrollIntoView;
      snackbarError = vi.spyOn(TestBed.inject(SnackbarService), "error");

      // Two groups, so no image has its group seeded and a blank one stays invalid.
      const settings = { quickScanPaidByEnabled: false, quickScanStatusEnabled: false };
      // Keeps the layout slice: these tests render the dialog footer, which reads it.
      store.reset({
        ...store.snapshot(),
        auth: {},
        groups: {
          groups: [
            { id: 2, name: "Household", groupReceiptSettings: settings },
            { id: 3, name: "Work", groupReceiptSettings: settings },
          ],
          selectedGroupId: "",
          selectedDashboardId: "",
        },
      });
    });

    afterEach(() => {
      delete (Element.prototype as Partial<Element>).scrollIntoView;
    });

    // Calling the handler directly skips the click that would schedule change detection in the app.
    async function render(): Promise<void> {
      fixture.componentRef.changeDetectorRef.markForCheck();
      fixture.detectChanges();
      await fixture.whenStable();
    }

    function slides(): HTMLElement[] {
      return Array.from(fixture.nativeElement.querySelectorAll("[data-testid='quick-scan-slide']"));
    }

    it("marks the form touched and scrolls a single image's first invalid field into view", async () => {
      component.fileLoaded({} as any);
      await render();

      component.submitButtonClicked();
      await render();

      expect(component.form.touched).toBe(true);
      expect(component.currentlySelectedIndex).toBe(0);
      expect(snackbarError).toHaveBeenCalledWith("Please fill in all required fields.");
      expect(scrollIntoView).toHaveBeenCalledTimes(1);
      expect(scrollIntoView).toHaveBeenCalledWith({ behavior: "smooth", block: "center" });

      const target = scrollIntoView.mock.contexts[0] as HTMLElement;
      expect(target.classList).toContain("mat-form-field-invalid");
      expect(slides()[0].contains(target)).toBe(true);
    });

    it("moves to the first image with a missing field and names it", async () => {
      component.fileLoaded({} as any);
      component.fileLoaded({} as any);
      component.fileLoaded({} as any);
      component.groupIds.at(0).setValue(2);
      await render();

      component.submitButtonClicked();
      await render();

      expect(component.currentlySelectedIndex).toBe(1);
      expect(snackbarError).toHaveBeenCalledWith("Please fill in all required fields on image 2.");

      const target = scrollIntoView.mock.contexts[0] as HTMLElement;
      expect(slides()[1].contains(target)).toBe(true);
      expect(target.textContent).toContain("Group is required.");
      // Every image shows its errors, not only the one moved to.
      expect(slides()[2].querySelector(".mat-form-field-invalid")).not.toBeNull();
      expect(slides()[0].querySelector(".mat-form-field-invalid")).toBeNull();
    });

    it("does not submit while a field is missing", () => {
      const serviceSpy = vi.spyOn(TestBed.inject(ReceiptService), "quickScanReceipt");
      component.fileLoaded({} as any);

      component.submitButtonClicked();

      expect(serviceSpy).not.toHaveBeenCalled();
    });
  });
});
