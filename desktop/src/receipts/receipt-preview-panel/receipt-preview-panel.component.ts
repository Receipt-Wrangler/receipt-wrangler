import {
  Component,
  ElementRef,
  afterNextRender,
  computed,
  inject,
  input,
  linkedSignal,
  output,
  signal,
  viewChild,
  ChangeDetectionStrategy
} from "@angular/core";
import { rxResource, takeUntilDestroyed, toObservable } from "@angular/core/rxjs-interop";
import { MatDialog } from "@angular/material/dialog";
import { MatIcon } from "@angular/material/icon";
import { MatProgressSpinner } from "@angular/material/progress-spinner";
import { RouterLink } from "@angular/router";
import { Store } from "@ngxs/store";
import { catchError, debounceTime, map, merge, of, switchMap, tap } from "rxjs";
import { AvatarComponent } from "../../avatar/avatar/avatar.component";
import { ButtonComponent } from "../../button/button/button.component";
import { SideDrawerFrameDirective } from "../../directives/side-drawer-frame.directive";
import { FileData, FileDataView, ItemStatus, Permission, ReceiptImageService, ReceiptService } from "../../open-api";
import { AppDatePipe } from "../../pipes/app-date.pipe";
import { CustomCurrencyPipe } from "../../pipes/custom-currency.pipe";
import { StatusPipe } from "../../pipes/status.pipe";
import { UserPipe } from "../../pipes/user.pipe";
import { StatusChipComponent } from "../../shared-ui/status-chip/status-chip.component";
import { AuthState, GroupState, UserState } from "../../store";
import { hasAll } from "../../utils/permission.utils";
import { SideDrawerOccupied } from "../../utils/side-drawer";
import { CustomFieldCellComponent } from "../custom-field-cell/custom-field-cell.component";
import { openReceiptImageDialog } from "../receipt-image-dialog/receipt-image-dialog.component";
import {
  attachedCustomFields,
  buildItemRows,
  buildShareGroups,
  fromCents,
  outstandingCents,
  sortComments,
} from "./receipt-preview.utils";

/** Image tiles shown before the "+N more" tile. */
export const PREVIEW_IMAGE_LIMIT = 3;

/** Items shown before "Show all". */
export const PREVIEW_ITEM_LIMIT = 5;

/** Most recent comments shown before "Show earlier". */
export const PREVIEW_COMMENT_LIMIT = 3;

/** How long a receipt must stay previewed before its images are fetched. */
export const PREVIEW_IMAGE_DELAY_MS = 300;

/** Where the previewed receipt sits among the rows on the current page. */
export interface ReceiptPreviewPosition {
  index: number;
  total: number;
}

export type PreviewSection = "shares" | "items" | "comments";

let nextPanelId = 0;

/**
 * A read-only summary of one receipt, docked to the right of the receipts table
 * so a user can look at a receipt without leaving the list.
 *
 * The receipts table renders it while a row is previewed and only changes
 * `receiptId` as the user steps through the page, so the instance (and its
 * header focus) survives stepping while each receipt is a fresh request. The
 * request is `GET /receipt/{id}`, the same call and access rules as the receipt
 * page; the table rows carry no items, comments or image metadata.
 *
 * Images are the expensive part (`GET /receiptImage/{id}` returns the full image
 * and converts a PDF on every call), so they are fetched only once a receipt has
 * stayed in view for `PREVIEW_IMAGE_DELAY_MS`: holding down the arrow buttons
 * never starts an image request. A loaded tile opens the receipt page's
 * fullscreen viewer over the tiles' loaded images; "+N more" opens the page.
 */
@Component({
  selector: "app-receipt-preview-panel",
  imports: [
    AppDatePipe,
    AvatarComponent,
    ButtonComponent,
    CustomCurrencyPipe,
    CustomFieldCellComponent,
    MatIcon,
    MatProgressSpinner,
    RouterLink,
    StatusChipComponent,
    StatusPipe,
    UserPipe,
  ],
  templateUrl: "./receipt-preview-panel.component.html",
  styleUrl: "./receipt-preview-panel.component.scss",
  hostDirectives: [SideDrawerFrameDirective],
  changeDetection: ChangeDetectionStrategy.Eager,
  host: {
    "data-testid": "receipt-preview-panel",
    "[attr.aria-labelledby]": "titleId",
  },
})
export class ReceiptPreviewPanelComponent {
  public readonly receiptId = input.required<number>();

  public readonly position = input<ReceiptPreviewPosition | null>(null);

  public readonly canPrevious = input(false);

  public readonly canNext = input(false);

  public readonly previous = output<void>();

  public readonly next = output<void>();

  public readonly closed = output<void>();

  /** The band the panel covers, emitted on open and whenever it changes. */
  public readonly occupiedChange = output<SideDrawerOccupied>();

  public readonly titleId = `rw-preview-title-${nextPanelId++}`;

  protected readonly itemLimit = PREVIEW_ITEM_LIMIT;

  private readonly receiptService = inject(ReceiptService);

  private readonly receiptImageService = inject(ReceiptImageService);

  private readonly store = inject(Store);

  private readonly matDialog = inject(MatDialog);

  private readonly host = inject<ElementRef<HTMLElement>>(ElementRef);

  private readonly closeButton = viewChild("closeButton", { read: ElementRef });

  private readonly groups = this.store.selectSignal(GroupState.groups);

  private readonly groupPermissions = this.store.selectSignal(AuthState.groupPermissions);

  private readonly users = this.store.selectSignal(UserState.users);

  public readonly receipt = rxResource({
    params: () => ({ receiptId: this.receiptId() }),
    stream: ({ params }) => this.receiptService.getReceiptById(params.receiptId),
  });

  /** The loaded receipt, or undefined while loading or after a failure. */
  private readonly loaded = computed(() => (this.receipt.hasValue() ? this.receipt.value() : undefined));

  /** The receipt's own group's settings, for the same hide flags the receipt page honours. */
  public readonly settings = computed(() => {
    const groupId = this.loaded()?.groupId;
    return this.groups().find((group) => group.id === groupId)?.groupReceiptSettings;
  });

  public readonly canEdit = computed(() => {
    const groupId = this.loaded()?.groupId;
    return (
      groupId !== undefined &&
      hasAll(this.groupPermissions()[groupId] ?? [], Permission.GroupReceiptsUpdate)
    );
  });

  public readonly shareGroups = computed(() => {
    const receipt = this.loaded();
    return receipt ? buildShareGroups(receipt) : [];
  });

  private readonly outstandingTotal = computed(() => outstandingCents(this.shareGroups()));

  /** "$191.82 still owed" — the open part of everyone else's shares. */
  public readonly outstanding = computed(() => fromCents(this.outstandingTotal()));

  public readonly hasOutstanding = computed(() => this.outstandingTotal() > 0);

  /**
   * Every share is RESOLVED. Nothing owed is not the same thing: the payer's own
   * share is never owed, and a Draft share is not owed yet, but neither is resolved.
   */
  public readonly allResolved = computed(() => {
    const groups = this.shareGroups();
    return groups.length > 0 && groups.every((group) => group.status === ItemStatus.Resolved);
  });

  public readonly payer = computed(() => {
    const payerId = this.loaded()?.paidByUserId;
    return this.users().find((user) => user.id === payerId);
  });

  public readonly itemRows = computed(() => {
    const receipt = this.loaded();
    return receipt ? buildItemRows(receipt) : [];
  });

  public readonly comments = computed(() => sortComments(this.loaded()?.comments));

  public readonly customFields = computed(() => {
    const receipt = this.loaded();
    return receipt ? attachedCustomFields(receipt) : [];
  });

  public readonly imageFiles = computed<FileData[]>(() => this.loaded()?.imageFiles ?? []);

  /** The files the tiles show; none while the group hides images, so none are fetched. */
  public readonly visibleImageFiles = computed(() =>
    this.settings()?.hideImages ? [] : this.imageFiles().slice(0, PREVIEW_IMAGE_LIMIT)
  );

  public readonly hiddenImageCount = computed(() =>
    Math.max(0, this.imageFiles().length - PREVIEW_IMAGE_LIMIT)
  );

  /** The images fetched so far for the visible tiles; null is a failed fetch. */
  public readonly loadedImages = signal<ReadonlyMap<number, FileDataView | null>>(new Map());

  // Each resets when the user steps to another receipt.
  public readonly expandedShares = linkedSignal<number, ReadonlySet<number>>({
    source: this.receiptId,
    computation: () => new Set(),
  });

  public readonly showAllItems = linkedSignal({ source: this.receiptId, computation: () => false });

  public readonly showAllComments = linkedSignal({ source: this.receiptId, computation: () => false });

  public readonly visibleItems = computed(() =>
    this.showAllItems() ? this.itemRows() : this.itemRows().slice(0, PREVIEW_ITEM_LIMIT)
  );

  public readonly visibleComments = computed(() =>
    this.showAllComments() ? this.comments() : this.comments().slice(-PREVIEW_COMMENT_LIMIT)
  );

  public readonly earlierCommentCount = computed(() =>
    Math.max(0, this.comments().length - PREVIEW_COMMENT_LIMIT)
  );

  /** The jump chips under the title, one per non-empty section the group shows. */
  public readonly jumps = computed(() => {
    const jumps: { section: PreviewSection; icon: string; label: string }[] = [];
    const people = this.shareGroups().length;
    const items = this.itemRows().length;
    const comments = this.comments().length;

    if (people > 0) {
      jumps.push({ section: "shares", icon: "group", label: `${people} ${people === 1 ? "person" : "people"}` });
    }
    if (items > 0) {
      jumps.push({ section: "items", icon: "list", label: `${items} ${items === 1 ? "item" : "items"}` });
    }
    if (comments > 0 && !this.settings()?.hideComments) {
      jumps.push({
        section: "comments",
        icon: "chat_bubble_outline",
        label: `${comments} ${comments === 1 ? "comment" : "comments"}`,
      });
    }

    return jumps;
  });

  constructor() {
    const frame = inject(SideDrawerFrameDirective);
    frame.dismissed.subscribe(() => this.closed.emit());
    frame.occupiedChange.subscribe((occupied) => this.occupiedChange.emit(occupied));

    this.listenForImages();

    afterNextRender(() => {
      this.closeButton()?.nativeElement.querySelector("button")?.focus();
    });
  }

  public close(): void {
    this.closed.emit();
  }

  /**
   * Fetches the receipt again, keeping what is on screen until the new copy
   * arrives. The table calls it after changing the previewed receipt in place
   * (a bulk status update), since the id, and so the request, has not changed.
   */
  public reload(): void {
    this.receipt.reload();
  }

  public retry(): void {
    this.reload();
  }

  public toggleShare(userId: number): void {
    this.expandedShares.update((expanded) => {
      const next = new Set(expanded);
      if (!next.delete(userId)) {
        next.add(userId);
      }
      return next;
    });
  }

  public toggleAllItems(): void {
    this.showAllItems.update((showAll) => !showAll);
  }

  public toggleAllComments(): void {
    this.showAllComments.update((showAll) => !showAll);
  }

  /**
   * Opens the fullscreen viewer on the clicked tile, paging through the tiles
   * whose images have loaded. Nothing more is fetched for it: the images past
   * the tiles stay behind "+N more", on the receipt page.
   */
  public openImage(fileId: number): void {
    const loaded = this.loadedImages();
    const shown = this.visibleImageFiles().flatMap((file) => {
      const view = loaded.get(file.id);
      return view ? [{ fileId: file.id, view }] : [];
    });

    openReceiptImageDialog(this.matDialog, {
      name: this.loaded()?.name,
      images: shown.map(({ view }) => view),
      initialIndex: Math.max(0, shown.findIndex((image) => image.fileId === fileId)),
    });
  }

  public scrollToSection(section: PreviewSection): void {
    this.host.nativeElement
      .querySelector(`[data-section="${section}"]`)
      ?.scrollIntoView({ behavior: "smooth", block: "start" });
  }

  /**
   * Fetches the visible tiles' images once the receipt has stayed in view for a
   * moment, one request per image as the receipt page does, with a failed one
   * becoming a broken tile. Nothing is kept between receipts, so stepping back
   * fetches again; `switchMap` cancels the requests of a receipt stepped past.
   */
  private listenForImages(): void {
    toObservable(this.visibleImageFiles)
      .pipe(
        tap(() => this.loadedImages.set(new Map())),
        debounceTime(PREVIEW_IMAGE_DELAY_MS),
        switchMap((files) =>
          merge(
            ...files.map((file) =>
              this.receiptImageService.getReceiptImageById(file.id).pipe(
                map((view): FileDataView | null => view),
                catchError(() => of(null)),
                map((view) => ({ id: file.id, view }))
              )
            )
          )
        ),
        takeUntilDestroyed()
      )
      .subscribe(({ id, view }) => {
        this.loadedImages.update((images) => new Map(images).set(id, view));
      });
  }
}
