import { DOCUMENT } from "@angular/common";
import {
  DestroyRef,
  Directive,
  ElementRef,
  afterNextRender,
  computed,
  inject,
  output,
  signal,
} from "@angular/core";
import { MatDialog } from "@angular/material/dialog";
import { SideDrawerOccupied } from "../utils/side-drawer";

/**
 * The frame shared by the app's right-hand side drawers (receipt history,
 * receipt preview), applied as a host directive so each drawer only renders its
 * own content.
 *
 * The drawer is `position: fixed` (its stylesheet's job) with its top aligned to
 * the bottom of the sticky app header, measured when it opens and again whenever
 * the header or the drawer resizes (a window resize, the sidebar opening or
 * closing). Each measurement also reports the band the drawer covers
 * (`occupiedChange`), so the host page can keep its own content beside it. It
 * stacks inside `mat-drawer-content`'s stacking context (`z-index: 1`), so the
 * CDK overlay container — dialogs, menus, tooltips and snackbars — still paints
 * above it.
 *
 * It also owns the two behaviours every drawer needs: Esc dismisses it (unless
 * something above it handled the key), and focus goes back to whatever opened
 * it when it closes.
 */
@Directive({
  selector: "[appSideDrawerFrame]",
  host: {
    role: "complementary",
    "[style.top.px]": "frame()?.top ?? null",
    "[style.max-width]": "maxWidth()",
    "(document:keydown.escape)": "onEscape($event)",
  },
})
export class SideDrawerFrameDirective {
  /** The band the drawer covers, emitted on open and whenever it changes. */
  public readonly occupiedChange = output<SideDrawerOccupied>();

  /** Esc was pressed and nothing above the drawer claimed it. */
  public readonly dismissed = output<void>();

  /**
   * Where the app header ends: its bottom (the drawer's top) and its left edge
   * (the content area's, so the drawer never slides under an open sidebar on a
   * narrow screen). Null until measured, when the stylesheet's fallback applies.
   */
  public readonly frame = signal<{ top: number; left: number } | null>(null);

  public readonly maxWidth = computed(() => {
    const frame = this.frame();
    return frame ? `calc(100vw - ${frame.left}px)` : null;
  });

  private readonly document = inject(DOCUMENT);

  private readonly host = inject<ElementRef<HTMLElement>>(ElementRef);

  private readonly matDialog = inject(MatDialog);

  private resizeObserver?: ResizeObserver;

  private lastOccupied?: SideDrawerOccupied;

  constructor() {
    // The control that opened the drawer, to hand focus back to on close.
    const opener = this.document.activeElement;

    afterNextRender(() => {
      this.measureFrame();
      this.observeFrame();
    });

    inject(DestroyRef).onDestroy(() => {
      this.resizeObserver?.disconnect();
      this.restoreFocus(opener);
    });
  }

  public onEscape(event: Event): void {
    // A dialog, menu or autocomplete above the drawer handles its own Esc
    // (Material marks it handled); that press must not also close the drawer.
    if (event.defaultPrevented || this.matDialog.openDialogs.length > 0) {
      return;
    }

    this.dismissed.emit();
  }

  // The app header is sticky at the top of the scrolling content area, so its
  // bottom edge does not move as the page scrolls. It does move sideways, and the
  // drawer's own width follows its max-width, so a resize re-measures both.
  private measureFrame(): void {
    const rect = this.document.querySelector("app-header")?.getBoundingClientRect();
    if (rect && rect.height > 0) {
      this.frame.set({ top: Math.round(rect.bottom), left: Math.max(0, Math.round(rect.left)) });
    }

    this.emitOccupied();
  }

  // The header sits in the content area, so its box changes when the window is
  // resized and when the sidebar opens or closes; the drawer's own box changes
  // once its max-width follows. Absent in jsdom, where nothing lays out anyway.
  private observeFrame(): void {
    if (typeof ResizeObserver === "undefined") {
      return;
    }

    this.resizeObserver = new ResizeObserver(() => this.measureFrame());
    const header = this.document.querySelector("app-header");
    if (header) {
      this.resizeObserver.observe(header);
    }
    this.resizeObserver.observe(this.host.nativeElement);
  }

  private emitOccupied(): void {
    const occupied: SideDrawerOccupied = {
      contentLeft: this.frame()?.left ?? 0,
      width: Math.round(this.host.nativeElement.getBoundingClientRect().width),
      viewportWidth: this.document.documentElement.clientWidth,
    };

    const last = this.lastOccupied;
    if (
      last &&
      last.contentLeft === occupied.contentLeft &&
      last.width === occupied.width &&
      last.viewportWidth === occupied.viewportWidth
    ) {
      return;
    }

    this.lastOccupied = occupied;
    this.occupiedChange.emit(occupied);
  }

  // Only when focus was in the drawer (or was lost with it): a user who moved on
  // to something else on the page keeps their place.
  private restoreFocus(opener: Element | null): void {
    const active = this.document.activeElement;
    const focusWasInDrawer =
      !active || active === this.document.body || this.host.nativeElement.contains(active);
    if (focusWasInDrawer && opener instanceof HTMLElement && opener.isConnected) {
      opener.focus();
    }
  }
}
