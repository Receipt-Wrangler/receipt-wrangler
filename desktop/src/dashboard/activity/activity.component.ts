import { Component, OnInit, ViewEncapsulation, computed, inject, input, signal, ChangeDetectionStrategy } from "@angular/core";
import { MatDialog } from "@angular/material/dialog";
import { Store } from "@ngxs/store";
import { take, tap } from "rxjs";
import { DEFAULT_DIALOG_CONFIG } from "../../constants/dialog.constant";
import {
  SourceFileViewerDialogComponent,
  SourceFileViewerDialogData
} from "../../shared-ui/source-file-viewer-dialog/source-file-viewer-dialog.component";
import { downloadFile, filenameFromContentDisposition } from "../../utils/file";
import {
  Activity,
  Group,
  PagedActivityRequestCommand,
  PagedDataDataInner,
  Permission,
  SystemTaskService,
  SystemTaskStatus,
  Widget
} from "../../open-api/index";
import { SnackbarService } from "../../services/index";
import { GroupState } from "../../store/index";
import { CardComponent } from "../../shared-ui/card/card.component";
import { DashboardListComponent } from "../dashboard-list/dashboard-list.component";
import { DateBlockComponent } from "../../standalone/components/date-block/date-block.component";
import { StatusChipComponent } from "../../shared-ui/status-chip/status-chip.component";
import { HasGroupPermissionDirective } from "../../directives/has-group-permission.directive";
import { ButtonComponent } from "../../button/button/button.component";
import { TitleCasePipe } from "@angular/common";
import { DurationPipe } from "../../pipes/duration.pipe";
import { GroupPipe } from "../../pipes/group.pipe";
import { UserPipe } from "../../pipes/user.pipe";
import { SystemTaskTypePipe } from "../../shared-ui/task-table/system-task-type.pipe";

@Component({
  selector: "app-activity",
  templateUrl: "./activity.component.html",
  styleUrl: "./activity.component.scss",
  encapsulation: ViewEncapsulation.None,
  changeDetection: ChangeDetectionStrategy.Eager,
  imports: [CardComponent, DashboardListComponent, DateBlockComponent, StatusChipComponent, HasGroupPermissionDirective, ButtonComponent, TitleCasePipe, DurationPipe, GroupPipe, UserPipe, SystemTaskTypePipe]
})
export class ActivityComponent implements OnInit {
  public readonly widget = input.required<Widget>();

  public readonly groupId = input<number>();

  public group = computed(() => {
    const id = this.groupId();
    return id ? this.store.selectSnapshot(GroupState.getGroupById(id.toString())) : undefined;
  });

  public page: number = 1;

  public pageSize: number = 25;

  public activities = signal<PagedDataDataInner[]>([]);

  public ranActivities = signal<{ [key: number]: boolean }>({});

  protected readonly SystemTaskStatus = SystemTaskStatus;

  protected readonly Permission = Permission;

  private readonly dialog = inject(MatDialog);

  constructor(
    private systemTaskService: SystemTaskService,
    private snackbarService: SnackbarService,
    private store: Store
  ) {}

  public ngOnInit(): void {
    this.getData();
  }

  public endOfListReached(): void {
    this.page++;
    this.getData();
  }

  public onRefreshButtonClick(id: number): void {
    this.systemTaskService
      .rerunActivity(id)
      .pipe(
        take(1),
        tap(() => {
          this.snackbarService.success("Activity has been successfully queued.");
          this.ranActivities.update(prev => ({ ...prev, [id]: true }));
        })
      ).subscribe();
  }

  public onPreviewButtonClick(id: number): void {
    this.systemTaskService
      .getSystemTaskSourceFile(id)
      .pipe(
        take(1),
        tap((sourceFile) => {
          const data: SourceFileViewerDialogData = {
            encodedImage: sourceFile.encodedImage,
            name: sourceFile.name
          };
          this.dialog.open(SourceFileViewerDialogComponent, { ...DEFAULT_DIALOG_CONFIG, data });
        })
      ).subscribe();
  }

  public onDownloadButtonClick(id: number): void {
    // Observed as a response rather than a body: the original file name is only
    // on Content-Disposition, and an activity row does not carry it.
    this.systemTaskService
      .downloadSystemTaskSourceFile(id, "response")
      .pipe(
        take(1),
        tap((response) => {
          if (!response.body) {
            return;
          }

          downloadFile(response.body, filenameFromContentDisposition(response.headers.get("Content-Disposition")));
        })
      ).subscribe();
  }

  private getData(): void {
    if (!this.groupId()) {
      return;
    }

    const command: PagedActivityRequestCommand = {
      groupIds: this.getGroupIds(),
      orderBy: "started_at",
      page: this.page,
      pageSize: this.pageSize,
      sortDirection: "desc"
    };
    this.systemTaskService.getPagedActivities(command)
      .pipe(
        take(1),
        tap((response) => {
          this.activities.update(prev => [...prev, ...response.data]);
        })
      )
      .subscribe();
  }

  private getGroupIds(): number[] {
    if (this.group()?.isAllGroup) {
      return this.store.selectSnapshot(GroupState.groupsWithoutAll).map((group) => group.id);
    } else {
      return [this.groupId() ?? 0];
    }
  }

  public buildItemRouterLinkString(item: Activity): string {
    if (!item?.receiptId) {
      return "";
    }
    return `/receipts/${item.receiptId}/view`;
  }
}
