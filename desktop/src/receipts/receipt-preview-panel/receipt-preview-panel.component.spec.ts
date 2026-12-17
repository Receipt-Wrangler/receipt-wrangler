import { CurrencyPipe } from "@angular/common";
import { provideHttpClient, withXhr } from "@angular/common/http";
import { provideHttpClientTesting } from "@angular/common/http/testing";
import { ComponentFixture, TestBed } from "@angular/core/testing";
import { MatDialog } from "@angular/material/dialog";
import { provideRouter, Router, UrlTree } from "@angular/router";
import { NgxsModule, Store } from "@ngxs/store";
import { NEVER, of, Subject, throwError } from "rxjs";
import type { Mock, MockInstance } from "vitest";
import {
  CustomFieldType,
  FileDataView,
  Item,
  ItemStatus,
  Permission,
  Receipt,
  ReceiptImageService,
  ReceiptService,
} from "../../open-api";
import { AuthState } from "../../store/auth.state";
import { SetPermissions } from "../../store/auth.state.actions";
import { GroupState } from "../../store/group.state";
import { SetGroups } from "../../store/group.state.actions";
import { SystemSettingsState } from "../../store/system-settings.state";
import { UserState } from "../../store/user.state";
import { SetUsers } from "../../store/user.state.actions";
import { mockDialogRef } from "../../testing/dialog-ref.testing";
import {
  RECEIPT_IMAGE_DIALOG_CONFIG,
  ReceiptImageDialogComponent,
} from "../receipt-image-dialog/receipt-image-dialog.component";
import { PREVIEW_IMAGE_DELAY_MS, ReceiptPreviewPanelComponent } from "./receipt-preview-panel.component";

const GROUP_ID = 5;
const SAM = 1;
const ALEX = 2;
const RILEY = 3;

function item(name: string, amount: string, partial: Partial<Item> = {}): Item {
  return { name, amount, receiptId: 101, status: ItemStatus.Open, ...partial };
}

/** A heavy receipt: 7 items, three people, 5 comments, 4 images, 2 custom fields. */
function heavyReceipt(id = 101): Receipt {
  return {
    id,
    name: `Green Valley Market ${id}`,
    amount: "100.00",
    date: "2026-11-08T00:00:00Z",
    groupId: GROUP_ID,
    paidByUserId: SAM,
    status: "OPEN",
    createdAt: "2026-11-08T18:14:00Z",
    createdByString: "Quick Scan",
    categories: [{ id: 1, name: "Groceries" }],
    tags: [{ id: 2, name: "Cabin weekend" }],
    customFields: [
      {
        id: 1,
        receiptId: id,
        customFieldId: 7,
        selectValue: 70,
        customField: { id: 7, name: "Payment Method", type: CustomFieldType.Select, options: [{ id: 70, value: "Visa", customFieldId: 7 }] },
      },
      { id: 2, receiptId: id, customFieldId: 8, customField: { id: 8, name: "Reimbursable", type: CustomFieldType.Boolean } },
    ],
    receiptItems: [
      item("Ground coffee", "30.00", {
        linkedItems: [
          item("Ground coffee", "10.00", { chargedToUserId: SAM }),
          item("Ground coffee", "10.00", { chargedToUserId: ALEX }),
          item("Ground coffee", "10.00", { chargedToUserId: RILEY, status: ItemStatus.Resolved }),
        ],
      }),
      item("Salmon", "20.00", { chargedToUserId: RILEY, status: ItemStatus.Resolved }),
      item("Granola", "10.00", { chargedToUserId: ALEX }),
      item("Eggs", "10.00"),
      item("Bread", "10.00"),
      item("Fruit", "10.00"),
      item("Charcoal", "10.00"),
    ],
    comments: [1, 2, 3, 4, 5].map((n) => ({
      id: n,
      receiptId: id,
      userId: n % 2 === 0 ? ALEX : SAM,
      comment: `Comment ${n}`,
      createdAt: `2026-11-0${n}T10:00:00Z`,
    })),
    imageFiles: [1, 2, 3, 4].map((n) => ({ id: id * 10 + n, receiptId: id, name: `IMG_${n}.jpg` })),
  } as Receipt;
}

function imageView(id: number): FileDataView {
  return { id, createdAt: "", encodedImage: `data:image/png;base64,${id}`, name: `IMG_${id}.png` };
}

describe("ReceiptPreviewPanelComponent", () => {
  let fixture: ComponentFixture<ReceiptPreviewPanelComponent>;
  let component: ReceiptPreviewPanelComponent;
  let store: Store;
  let getReceiptById: MockInstance;
  let getReceiptImageById: MockInstance;
  let settings: Record<string, boolean>;

  beforeEach(async () => {
    await TestBed.configureTestingModule({
      imports: [
        ReceiptPreviewPanelComponent,
        NgxsModule.forRoot([AuthState, GroupState, UserState, SystemSettingsState]),
      ],
      providers: [
        provideHttpClient(withXhr()),
        provideHttpClientTesting(),
        // app-button and the image tiles bind routerLink.
        provideRouter([]),
        // CustomCurrencyPipe injects it; the app provides it in app.config.
        CurrencyPipe,
      ],
    }).compileComponents();

    store = TestBed.inject(Store);
    settings = {};
    store.dispatch(
      new SetUsers([
        { id: SAM, displayName: "Sam Rivera" },
        { id: ALEX, displayName: "Alex Chen" },
        { id: RILEY, displayName: "Riley Brooks" },
      ] as any)
    );
    store.dispatch(
      new SetGroups([{ id: GROUP_ID, name: "Household", groupReceiptSettings: settings }] as any)
    );
    store.dispatch(new SetPermissions([], { [GROUP_ID]: [Permission.GroupReceiptsRead, Permission.GroupReceiptsUpdate] }));

    getReceiptById = vi
      .spyOn(TestBed.inject(ReceiptService), "getReceiptById")
      .mockImplementation(((id: number) => of(heavyReceipt(id))) as any);
    getReceiptImageById = vi
      .spyOn(TestBed.inject(ReceiptImageService), "getReceiptImageById")
      .mockImplementation(((id: number) => of(imageView(id))) as any);
  });

  afterEach(() => {
    vi.useRealTimers();
    document.querySelectorAll("[data-testid='opener']").forEach((node) => node.remove());
  });

  async function create({ waitForLoad = true, receiptId = 101 } = {}): Promise<void> {
    fixture = TestBed.createComponent(ReceiptPreviewPanelComponent);
    component = fixture.componentInstance;
    fixture.componentRef.setInput("receiptId", receiptId);
    fixture.componentRef.setInput("position", { index: 1, total: 8 });
    if (waitForLoad) {
      await fixture.whenStable();
    } else {
      fixture.detectChanges();
    }
  }

  /**
   * Settles change detection under fake timers, where whenStable would wait on
   * them: each round flushes microtasks (the resource's request) without moving
   * the clock, then runs a change-detection pass.
   */
  async function render(): Promise<void> {
    for (let round = 0; round < 3; round++) {
      await vi.advanceTimersByTimeAsync(0);
      fixture.detectChanges();
      TestBed.tick();
    }
  }

  function host(): HTMLElement {
    return fixture.nativeElement;
  }

  function query(testId: string): HTMLElement | null {
    return host().querySelector(`[data-testid="${testId}"]`);
  }

  function queryAll(testId: string): HTMLElement[] {
    return Array.from(host().querySelectorAll(`[data-testid="${testId}"]`));
  }

  function text(testId: string): string {
    return query(testId)?.textContent?.replace(/\s+/g, " ").trim() ?? "";
  }

  function click(testId: string): void {
    const element = query(testId);
    (element?.querySelector("button") ?? element)?.click();
  }

  describe("loading", () => {
    it("shows a loading state until the receipt arrives", async () => {
      getReceiptById.mockReturnValue(NEVER as any);
      await create({ waitForLoad: false });

      expect(query("receipt-preview-loading")).not.toBeNull();
      expect(query("receipt-preview-name")).toBeNull();
    });

    it("shows an error with a retry that refetches", async () => {
      getReceiptById.mockReturnValueOnce(throwError(() => new Error("boom")) as any);
      await create();

      expect(query("receipt-preview-error")).not.toBeNull();

      click("receipt-preview-retry");
      await fixture.whenStable();

      expect(getReceiptById).toHaveBeenCalledTimes(2);
      expect(text("receipt-preview-name")).toBe("Green Valley Market 101");
    });

    it("reloads in place, keeping the receipt on screen until the new copy arrives", async () => {
      await create();
      const next = new Subject<Receipt>();
      getReceiptById.mockReturnValue(next as any);

      component.reload();
      fixture.detectChanges();

      expect(query("receipt-preview-loading")).toBeNull();
      expect(text("receipt-preview-name")).toBe("Green Valley Market 101");

      next.next({ ...heavyReceipt(), name: "Green Valley Market (resolved)", status: "RESOLVED" } as Receipt);
      next.complete();
      await fixture.whenStable();

      expect(getReceiptById).toHaveBeenCalledTimes(2);
      expect(text("receipt-preview-name")).toBe("Green Valley Market (resolved)");
    });

    it("fetches the receipt again when it is stepped to another one", async () => {
      await create();
      fixture.componentRef.setInput("receiptId", 102);
      await fixture.whenStable();

      expect(getReceiptById).toHaveBeenLastCalledWith(102);
      expect(text("receipt-preview-name")).toBe("Green Valley Market 102");
    });
  });

  describe("header", () => {
    it("names the receipt's place on the page", async () => {
      await create();

      expect(text("receipt-preview-position")).toBe("· 2 of 8");
      expect(host().getAttribute("role")).toBe("complementary");
    });

    it("disables stepping past either end of the page and emits each step", async () => {
      await create();
      const previous: Mock = vi.fn();
      const next: Mock = vi.fn();
      component.previous.subscribe(previous);
      component.next.subscribe(next);

      const button = (testId: string) => query(testId)!.querySelector("button") as HTMLButtonElement;
      expect(button("receipt-preview-previous").disabled).toBe(true);
      expect(button("receipt-preview-next").disabled).toBe(true);

      fixture.componentRef.setInput("canPrevious", true);
      fixture.componentRef.setInput("canNext", true);
      await fixture.whenStable();
      click("receipt-preview-previous");
      click("receipt-preview-next");

      expect(previous).toHaveBeenCalledTimes(1);
      expect(next).toHaveBeenCalledTimes(1);
    });

    it("closes from its close button and on Escape", async () => {
      await create();
      const closed: Mock = vi.fn();
      component.closed.subscribe(closed);

      click("receipt-preview-close");
      document.dispatchEvent(new KeyboardEvent("keydown", { key: "Escape" }));

      expect(closed).toHaveBeenCalledTimes(2);
    });

    it("moves focus to the close button when it opens", async () => {
      await create();

      expect(document.activeElement).toBe(query("receipt-preview-close")!.querySelector("button"));
    });
  });

  describe("content", () => {
    it("shows the receipt's headline facts", async () => {
      await create();

      expect(text("receipt-preview-name")).toBe("Green Valley Market 101");
      expect(text("receipt-preview-amount")).toContain("100.00");
      expect(host().textContent).toContain("Paid by Sam Rivera");
      expect(text("receipt-preview-categories")).toBe("Groceries");
      expect(text("receipt-preview-tags")).toBe("Cabin weekend");
      expect(text("receipt-preview-added")).toContain("Quick Scan");
      expect(query("receipt-preview-resolved")).toBeNull();
    });

    it("lists each custom field, a dash for an empty one", async () => {
      await create();

      expect(
        queryAll("receipt-preview-custom-field").map((row) => [
          row.querySelector("dt")?.textContent?.trim(),
          row.querySelector("dd")?.textContent?.trim(),
        ])
      ).toEqual([
        ["Payment Method", "Visa"],
        ["Reimbursable", "—"],
      ]);
    });

    it("groups shares per person, payer first, with their state", async () => {
      await create();

      const shares = queryAll("receipt-preview-share");
      expect(shares.map((share) => share.textContent)).toEqual([
        expect.stringContaining("Sam Rivera"),
        expect.stringContaining("Alex Chen"),
        expect.stringContaining("Riley Brooks"),
      ]);
      // The items' own status; the payer's share is just as Open as anyone's.
      expect(queryAll("receipt-preview-share-state").map((state) => state.textContent?.trim())).toEqual([
        "Open",
        "Open",
        "Resolved",
      ]);
      // Alex's coffee part and granola are open; Riley resolved everything.
      expect(text("receipt-preview-share-summary")).toMatch(/20\.00 still owed to Sam Rivera/);
    });

    it("expands a person to the items behind their total", async () => {
      await create();
      const alex = queryAll("receipt-preview-share")[1];

      expect(alex.getAttribute("aria-expanded")).toBe("false");
      alex.click();
      await fixture.whenStable();

      expect(alex.getAttribute("aria-expanded")).toBe("true");
      const items = text("receipt-preview-share-items");
      expect(items).toContain("Ground coffee 1/3 of");
      expect(items).toContain("Granola");
    });

    it("shows the first five items, then all of them on request", async () => {
      await create();

      expect(queryAll("receipt-preview-item")).toHaveLength(5);
      expect(queryAll("receipt-preview-item")[0].textContent).toContain("Split 3 ways");
      expect(queryAll("receipt-preview-item")[1].textContent).toContain("Charged to Riley Brooks");
      expect(queryAll("receipt-preview-item")[3].textContent).toContain("Not charged to anyone");

      click("receipt-preview-items-toggle");
      await fixture.whenStable();

      expect(queryAll("receipt-preview-item")).toHaveLength(7);
      expect(text("receipt-preview-items-toggle")).toBe("Show fewer items");
    });

    it("shows the latest three comments, then the earlier ones on request", async () => {
      await create();

      expect(queryAll("receipt-preview-comment").map((comment) => comment.textContent)).toEqual([
        expect.stringContaining("Comment 3"),
        expect.stringContaining("Comment 4"),
        expect.stringContaining("Comment 5"),
      ]);
      expect(text("receipt-preview-comments-toggle")).toBe("Show 2 earlier comments");

      click("receipt-preview-comments-toggle");
      await fixture.whenStable();

      expect(queryAll("receipt-preview-comment")).toHaveLength(5);
    });

    it("offers a jump chip per non-empty section", async () => {
      await create();

      expect(text("receipt-preview-jump-shares")).toBe("group 3 people");
      expect(text("receipt-preview-jump-items")).toBe("list 7 items");
      expect(text("receipt-preview-jump-comments")).toBe("chat_bubble_outline 5 comments");
    });

    it("collapses what the user opened when it steps to another receipt", async () => {
      await create();
      queryAll("receipt-preview-share")[1].click();
      click("receipt-preview-items-toggle");
      click("receipt-preview-comments-toggle");
      await fixture.whenStable();

      fixture.componentRef.setInput("receiptId", 102);
      await fixture.whenStable();

      expect(query("receipt-preview-share-items")).toBeNull();
      expect(queryAll("receipt-preview-item")).toHaveLength(5);
      expect(queryAll("receipt-preview-comment")).toHaveLength(3);
    });

    describe("the shares summary when nothing is owed", () => {
      async function summaryFor(receiptItems: Item[]): Promise<string> {
        getReceiptById.mockReturnValue(of({ ...heavyReceipt(), receiptItems }) as any);
        await create();
        return text("receipt-preview-share-summary");
      }

      // The payer's own share is never owed, but it is not resolved either.
      it("does not call the payer's own open share resolved", async () => {
        expect(await summaryFor([item("Coffee", "10.00", { chargedToUserId: SAM })])).toBe("Nothing owed to Sam Rivera");
      });

      it("does not call a draft share resolved", async () => {
        expect(
          await summaryFor([item("Coffee", "10.00", { chargedToUserId: ALEX, status: ItemStatus.Draft })])
        ).toBe("Nothing owed to Sam Rivera");
      });

      it("says all resolved once every share is", async () => {
        expect(
          await summaryFor([
            item("Coffee", "10.00", { chargedToUserId: SAM, status: ItemStatus.Resolved }),
            item("Tea", "5.00", { chargedToUserId: ALEX, status: ItemStatus.Resolved }),
          ])
        ).toBe("All resolved");
      });
    });

    it("says so when nothing is split", async () => {
      getReceiptById.mockReturnValue(
        of({ ...heavyReceipt(), receiptItems: [], comments: [], imageFiles: [] }) as any
      );
      await create();

      expect(queryAll("receipt-preview-share")).toHaveLength(0);
      expect(host().textContent).toContain("Not split.");
      expect(host().textContent).toContain("No comments yet.");
      expect(host().textContent).toContain("No images attached.");
      expect(query("receipt-preview-jump-items")).toBeNull();
    });
  });

  describe("the group's hide flags", () => {
    it("hides what the group hides on the receipt page", async () => {
      Object.assign(settings, {
        hideImages: true,
        hideComments: true,
        hideReceiptCategories: true,
        hideReceiptTags: true,
      });
      await create();

      expect(host().querySelector("[data-section='images']")).toBeNull();
      expect(host().querySelector("[data-section='comments']")).toBeNull();
      expect(query("receipt-preview-categories")).toBeNull();
      expect(query("receipt-preview-tags")).toBeNull();
      expect(query("receipt-preview-jump-comments")).toBeNull();
    });
  });

  describe("footer", () => {
    it("links to the receipt and to its edit page", async () => {
      const router = TestBed.inject(Router);
      const navigateByUrl = vi.spyOn(router, "navigateByUrl").mockResolvedValue(true);
      await create();

      click("receipt-preview-open");
      click("receipt-preview-edit");

      expect(navigateByUrl.mock.calls.map(([url]) => router.serializeUrl(url as UrlTree))).toEqual([
        "/receipts/101/view",
        "/receipts/101/edit",
      ]);
    });

    it("offers Edit only where the receipt's group grants update", async () => {
      store.dispatch(new SetPermissions([], { [GROUP_ID]: [Permission.GroupReceiptsRead] }));
      await create();

      expect(query("receipt-preview-edit")).toBeNull();
      expect(query("receipt-preview-open")).not.toBeNull();
    });
  });

  describe("images", () => {
    beforeEach(() => {
      vi.useFakeTimers();
    });

    async function createWithFakeTimers(receiptId = 101): Promise<void> {
      await create({ waitForLoad: false, receiptId });
      await render();
    }

    it("waits for the receipt to stay in view before fetching its images", async () => {
      await createWithFakeTimers();

      expect(queryAll("receipt-preview-image")).toHaveLength(3);
      expect(queryAll("receipt-preview-image-loading")).toHaveLength(3);
      expect(text("receipt-preview-more-images")).toBe("+1 more");

      vi.advanceTimersByTime(PREVIEW_IMAGE_DELAY_MS - 1);
      expect(getReceiptImageById).not.toHaveBeenCalled();

      vi.advanceTimersByTime(1);
      await render();

      expect(getReceiptImageById.mock.calls.map(([id]) => id)).toEqual([1011, 1012, 1013]);
      expect(queryAll("receipt-preview-image-loading")).toHaveLength(0);
      expect(host().querySelectorAll("[data-testid='receipt-preview-image'] img")).toHaveLength(3);
    });

    it("never fetches images for a receipt stepped past quickly", async () => {
      await createWithFakeTimers(101);

      vi.advanceTimersByTime(PREVIEW_IMAGE_DELAY_MS / 2);
      fixture.componentRef.setInput("receiptId", 102);
      await render();
      vi.advanceTimersByTime(PREVIEW_IMAGE_DELAY_MS);
      await render();

      expect(getReceiptImageById.mock.calls.map(([id]) => id)).toEqual([1021, 1022, 1023]);
    });

    // No cache: a receipt's images are fetched each time it is previewed.
    it("fetches the images again when stepping back to a receipt", async () => {
      await createWithFakeTimers(101);
      vi.advanceTimersByTime(PREVIEW_IMAGE_DELAY_MS);
      await render();

      fixture.componentRef.setInput("receiptId", 102);
      await render();
      vi.advanceTimersByTime(PREVIEW_IMAGE_DELAY_MS);
      await render();
      fixture.componentRef.setInput("receiptId", 101);
      await render();
      vi.advanceTimersByTime(PREVIEW_IMAGE_DELAY_MS);
      await render();

      expect(getReceiptImageById.mock.calls.map(([id]) => id)).toEqual([
        1011, 1012, 1013, 1021, 1022, 1023, 1011, 1012, 1013,
      ]);
      expect(host().querySelectorAll("[data-testid='receipt-preview-image'] img")).toHaveLength(3);
    });

    it("fetches no images while the group hides them", async () => {
      settings["hideImages"] = true;
      await createWithFakeTimers();

      vi.advanceTimersByTime(PREVIEW_IMAGE_DELAY_MS);
      await render();

      expect(getReceiptImageById).not.toHaveBeenCalled();
    });

    it("shows a broken tile for an image that failed to load", async () => {
      getReceiptImageById.mockImplementation(((id: number) =>
        id === 1012 ? throwError(() => new Error("gone")) : of(imageView(id))) as any);
      await createWithFakeTimers();

      vi.advanceTimersByTime(PREVIEW_IMAGE_DELAY_MS);
      await render();

      const tiles = queryAll("receipt-preview-image");
      expect(tiles[1].textContent).toContain("broken_image");
      expect(tiles[1].getAttribute("aria-label")).toBe("IMG_2.jpg could not be loaded");
      expect(tiles[0].querySelector("img")).not.toBeNull();
    });

    describe("opening an image", () => {
      let open: MockInstance;
      let dialogRef: ReturnType<typeof mockDialogRef>;

      beforeEach(() => {
        dialogRef = mockDialogRef();
        open = vi.spyOn(TestBed.inject(MatDialog), "open").mockReturnValue(dialogRef as any);
      });

      it("offers no viewer for a tile still loading", async () => {
        await createWithFakeTimers();

        expect(host().querySelectorAll("button[data-testid='receipt-preview-image']")).toHaveLength(0);
      });

      it("opens the fullscreen viewer on the clicked image", async () => {
        await createWithFakeTimers();
        vi.advanceTimersByTime(PREVIEW_IMAGE_DELAY_MS);
        await render();

        queryAll("receipt-preview-image")[2].click();

        expect(open).toHaveBeenCalledWith(ReceiptImageDialogComponent, RECEIPT_IMAGE_DIALOG_CONFIG);
        expect(dialogRef.inputs).toEqual({
          name: "Green Valley Market 101",
          images: [imageView(1011), imageView(1012), imageView(1013)],
          initialIndex: 2,
        });
      });

      // The viewer pages through what the tiles show; a broken tile has nothing
      // to show, so it is neither clickable nor in the viewer.
      it("leaves a broken image out of the viewer", async () => {
        getReceiptImageById.mockImplementation(((id: number) =>
          id === 1012 ? throwError(() => new Error("gone")) : of(imageView(id))) as any);
        await createWithFakeTimers();
        vi.advanceTimersByTime(PREVIEW_IMAGE_DELAY_MS);
        await render();

        const tiles = queryAll("receipt-preview-image");
        expect(tiles.map((tile) => tile.tagName)).toEqual(["BUTTON", "DIV", "BUTTON"]);

        tiles[2].click();

        expect(dialogRef.inputs).toEqual({
          name: "Green Valley Market 101",
          images: [imageView(1011), imageView(1013)],
          initialIndex: 1,
        });
      });
    });
  });
});
