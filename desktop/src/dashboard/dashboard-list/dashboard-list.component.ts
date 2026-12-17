import { CdkVirtualScrollViewport, CdkFixedSizeVirtualScroll, CdkVirtualForOf } from "@angular/cdk/scrolling";
import { AfterViewInit, Component, TemplateRef, ViewEncapsulation, input, output, viewChild, DestroyRef, inject, ChangeDetectionStrategy } from "@angular/core";
import { takeUntilDestroyed } from "@angular/core/rxjs-interop";
import { tap } from "rxjs";
import { MatList, MatListItem, MatListItemTitle, MatListItemLine, MatListItemAvatar, MatListItemMeta } from "@angular/material/list";
import { NgClass, NgTemplateOutlet } from "@angular/common";
import { RouterLink } from "@angular/router";

@Component({
    selector: "app-dashboard-list",
    templateUrl: "./dashboard-list.component.html",
    styleUrl: "./dashboard-list.component.scss",
    encapsulation: ViewEncapsulation.None,
    changeDetection: ChangeDetectionStrategy.Eager,
    imports: [CdkVirtualScrollViewport, CdkFixedSizeVirtualScroll, MatList, MatListItem, CdkVirtualForOf, NgClass, RouterLink, MatListItemTitle, NgTemplateOutlet, MatListItemLine, MatListItemAvatar, MatListItemMeta]
})
export class DashboardListComponent implements AfterViewInit {
  private readonly destroyRef = inject(DestroyRef);

  public readonly cdkVirtualScrollViewport = viewChild.required(CdkVirtualScrollViewport);

  public readonly itemHeaderTemplate = input.required<TemplateRef<any>>();

  public readonly itemLineTemplate = input.required<TemplateRef<any>>();

  public readonly itemLineTemplate2 = input<TemplateRef<any>>();

  public readonly itemAvatarTemplate = input.required<TemplateRef<any>>();

  public readonly itemMetaTemplate = input.required<TemplateRef<any>>();

  public readonly items = input<any[]>([]);

  public readonly noItemFoundText = input("");

  public readonly itemSize = input(67);

  public readonly buildRouterLinkString = input<(item: any) => string>((item: any) => "");

  public readonly endOfListReached = output<void>();

  public ngAfterViewInit(): void {
    this.listenForEndOfList();
  }

  private listenForEndOfList(): void {
    this.cdkVirtualScrollViewport().renderedRangeStream
      .pipe(
        takeUntilDestroyed(this.destroyRef),
        tap((range) => {
          if (range.end === this.items().length) {

            this.endOfListReached.emit();
          }
        })
      )
      .subscribe();
  }
}
