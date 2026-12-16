import { AfterViewInit, Component, OnInit, signal, TemplateRef, viewChild, ChangeDetectionStrategy } from "@angular/core";
import { MatDialog } from "@angular/material/dialog";
import { PageEvent } from "@angular/material/paginator";
import { Sort } from "@angular/material/sort";
import { MatTableDataSource } from "@angular/material/table";
import { Store } from "@ngxs/store";
import { of, switchMap, take, tap } from "rxjs";
import { DEFAULT_DIALOG_CONFIG } from "src/constants";
import { ConfirmationDialogComponent } from "src/shared-ui/confirmation-dialog/confirmation-dialog.component";
import { TagTableState } from "src/store/tag-table.state";
import { TableColumn } from "src/table/table-column.interface";
import { TableComponent } from "src/table/table/table.component";
import { PagedDataDataInner, PagedRequestCommand, Permission, TagService, TagView } from "../../open-api";
import { SnackbarService } from "../../services";
import { SetOrderBy, SetPage, SetPageSize, SetSortDirection } from "../../store/tag-table.state.actions";
import { TagFormComponent } from "../tag-form/tag-form.component";
import { TableHeaderComponent } from "../../shared-ui/table-header/table-header.component";
import { HasAppPermissionDirective } from "../../directives/has-app-permission.directive";
import { AddButtonComponent } from "../../shared-ui/add-button/add-button.component";
import { EditButtonComponent } from "../../shared-ui/edit-button/edit-button.component";
import { DeleteButtonComponent } from "../../shared-ui/delete-button/delete-button.component";
import { setDialogInputs } from "src/utils/dialog-inputs";

@Component({
    selector: "app-tags-list",
    templateUrl: "./tag-table.component.html",
    styleUrls: ["./tag-table.component.scss"],
    changeDetection: ChangeDetectionStrategy.Eager,
    imports: [TableHeaderComponent, HasAppPermissionDirective, AddButtonComponent, TableComponent, EditButtonComponent, DeleteButtonComponent]
})
export class TagTableComponent implements OnInit, AfterViewInit {
  public readonly nameCell = viewChild.required<TemplateRef<any>>("nameCell");

  public readonly descriptionCell = viewChild.required<TemplateRef<any>>("descriptionCell");

  public readonly numberOfReceiptsCell = viewChild.required<TemplateRef<any>>("numberOfReceiptsCell");

  public readonly actionsCell = viewChild.required<TemplateRef<any>>("actionsCell");

  public readonly table = viewChild.required(TableComponent);

  public tagTableState = this.store.selectSignal(TagTableState.state);

  protected readonly Permission = Permission;

  constructor(
    private matDialog: MatDialog,
    private snackbarService: SnackbarService,
    private store: Store,
    private tagService: TagService
  ) {}

  public dataSource = signal(new MatTableDataSource<PagedDataDataInner>([]));

  public displayedColumns = signal<string[]>([]);

  public columns = signal<TableColumn[]>([]);

  public totalCount = signal(0);

  public headerText: string = "Tags";

  public ngOnInit(): void {
    this.initTableData();
  }

  public ngAfterViewInit(): void {
    this.initTable();
  }

  private initTableData(): void {
    this.getTags();
  }

  private getTags(): void {
    const command: PagedRequestCommand = this.store.selectSnapshot(
      TagTableState.state
    );

    this.tagService
      .getPagedTags(command)
      .pipe(
        take(1),
        tap((pagedData) => {
          this.dataSource.set(new MatTableDataSource<PagedDataDataInner>(pagedData.data));
          this.totalCount.set(pagedData.totalCount);
        })
      )
      .subscribe();
  }

  public updatePageData(pageEvent: PageEvent) {
    const newPage = pageEvent.pageIndex + 1;

    this.store.dispatch(new SetPage(newPage));
    this.store.dispatch(new SetPageSize(pageEvent.pageSize));

    this.getTags();
  }

  public sorted(sortState: Sort): void {
    this.store.dispatch(new SetOrderBy(sortState.active));
    this.store.dispatch(new SetSortDirection(sortState.direction));

    this.getTags();
  }

  private initTable(): void {
    this.setColumns();
  }

  private setColumns(): void {
    const columns = [
      {
        columnHeader: "Name",
        matColumnDef: "name",
        template: this.nameCell(),
        sortable: true,
      },
      {
        columnHeader: "Number of Receipts with Tags",
        matColumnDef: "numberOfReceipts",
        template: this.numberOfReceiptsCell(),
        sortable: true,
      },
      {
        columnHeader: "Description",
        matColumnDef: "description",
        template: this.descriptionCell(),
        sortable: true,
      },
      {
        columnHeader: "Actions",
        matColumnDef: "actions",
        template: this.actionsCell(),
        sortable: false,
      },
    ] as TableColumn[];

    const state = this.store.selectSnapshot(TagTableState.state);
    if (state.orderBy) {
      const column = columns.find((c) => c.matColumnDef === state.orderBy);
      if (column) {
        column.defaultSortDirection = state.sortDirection;
      }
    }

    this.columns.set(columns);
    this.displayedColumns.set([
      "name",
      "description",
      "numberOfReceipts",
      "actions",
    ]);
  }

  public openEditDialog(tagView: PagedDataDataInner): void {
    const dialogRef = this.matDialog.open(
      TagFormComponent,
      DEFAULT_DIALOG_CONFIG
    );

    setDialogInputs(dialogRef, {
      tag: tagView as TagView,
      headerText: `Edit ${tagView.name}`,
    });

    dialogRef
      .afterClosed()
      .pipe(
        take(1),
        tap((refreshData) => {
          if (refreshData) {
            this.getTags();
          }
        })
      )
      .subscribe();
  }

  public openAddDialog(): void {
    const dialogRef = this.matDialog.open(
      TagFormComponent,
      DEFAULT_DIALOG_CONFIG
    );

    setDialogInputs(dialogRef, { headerText: `Add tag` });

    dialogRef
      .afterClosed()
      .pipe(
        take(1),
        tap((refreshData) => {
          if (refreshData) {
            this.getTags();
          }
        })
      )
      .subscribe();
  }

  public openDeleteConfirmationDialog(tagView: PagedDataDataInner) {
    const dialogRef = this.matDialog.open(
      ConfirmationDialogComponent,
      DEFAULT_DIALOG_CONFIG
    );
    setDialogInputs(dialogRef, {
      headerText: `Delete ${tagView.name}`,
      dialogContent: `Are you sure you want to delete ${tagView.name}? This action is irreversiable and will remove this tag from the receipts it is associated with.`,
    });
    dialogRef
      .afterClosed()
      .pipe(
        take(1),
        switchMap((confirmed) => {
          if (confirmed) {
            return this.tagService.deleteTag(tagView.id as number).pipe(
              tap(() => {
                this.snackbarService.success("Tag successfully deleted");
                this.getTags();
              })
            );
          } else {
            return of(undefined);
          }
        })
      )
      .subscribe();
  }
}
