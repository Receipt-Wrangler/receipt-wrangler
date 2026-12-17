import {
  Component,
  ElementRef,
  LOCALE_ID,
  afterNextRender,
  computed,
  inject,
  input,
  output,
  viewChild,
  ChangeDetectionStrategy
} from "@angular/core";
import { rxResource } from "@angular/core/rxjs-interop";
import { MatProgressSpinnerModule } from "@angular/material/progress-spinner";
import { Store } from "@ngxs/store";
import { ReceiptService } from "../../open-api";
import { SystemSettingsState } from "../../store/system-settings.state";
import { ReceiptHistoryEntryComponent } from "./receipt-history-entry/receipt-history-entry.component";
import { groupHistoryByDay, historySummary } from "./receipt-history.utils";
import { ButtonComponent } from "../../button/button/button.component";
import { SideDrawerFrameDirective } from "../../directives/side-drawer-frame.directive";
import { SideDrawerOccupied } from "../../utils/side-drawer";

let nextDrawerId = 0;

/**
 * The receipt change history: a right-hand drawer over the receipt view page,
 * listing the receipt's saves newest first, grouped by app-zone day.
 *
 * The parent renders it only while it is open, so every open is a fresh
 * instance and a fresh request — the history is never stale by more than the
 * time the drawer has been open.
 *
 * Its placement, Esc handling and focus return come from the shared
 * `SideDrawerFrameDirective`; `occupiedChange` reports the band it covers, so
 * the host can keep its save bar beside it.
 */
@Component({
  selector: "app-receipt-history-drawer",
  standalone: true,
  imports: [ButtonComponent, MatProgressSpinnerModule, ReceiptHistoryEntryComponent],
  templateUrl: "./receipt-history-drawer.component.html",
  styleUrl: "./receipt-history-drawer.component.scss",
  hostDirectives: [SideDrawerFrameDirective],
  changeDetection: ChangeDetectionStrategy.Eager,
  host: {
    "data-testid": "receipt-history-drawer",
    "[attr.aria-labelledby]": "titleId",
  },
})
export class ReceiptHistoryDrawerComponent {
  public readonly receiptId = input.required<number>();

  public readonly closed = output<void>();

  /** The band the drawer covers, emitted on open and whenever it changes. */
  public readonly occupiedChange = output<SideDrawerOccupied>();

  public readonly titleId = `rw-history-title-${nextDrawerId++}`;

  private readonly receiptService = inject(ReceiptService);

  private readonly locale = inject(LOCALE_ID);

  private readonly timeZone = inject(Store).selectSignal(SystemSettingsState.timeZone);

  private readonly closeButton = viewChild("closeButton", { read: ElementRef });

  public readonly history = rxResource({
    params: () => ({ receiptId: this.receiptId() }),
    stream: ({ params }) => this.receiptService.getReceiptHistory(params.receiptId),
  });

  public readonly summary = computed(() =>
    this.history.hasValue() ? historySummary(this.history.value()) : ""
  );

  public readonly days = computed(() =>
    this.history.hasValue()
      ? groupHistoryByDay(this.history.value().entries ?? [], this.timeZone(), this.locale)
      : []
  );

  constructor() {
    const frame = inject(SideDrawerFrameDirective);
    frame.dismissed.subscribe(() => this.closed.emit());
    frame.occupiedChange.subscribe((occupied) => this.occupiedChange.emit(occupied));

    afterNextRender(() => {
      this.closeButton()?.nativeElement.querySelector("button")?.focus();
    });
  }

  public close(): void {
    this.closed.emit();
  }

  public retry(): void {
    this.history.reload();
  }
}
