import { AfterViewInit, Component, OnInit, signal, TemplateRef, viewChild, ChangeDetectionStrategy } from "@angular/core";
import { MatDialog } from "@angular/material/dialog";
import { PageEvent } from "@angular/material/paginator";
import { Sort } from "@angular/material/sort";
import { MatTableDataSource } from "@angular/material/table";
import { Store } from "@ngxs/store";
import { of, switchMap, take, tap } from "rxjs";
import { DEFAULT_DIALOG_CONFIG } from "src/constants";
import { ConfirmationDialogComponent } from "src/shared-ui/confirmation-dialog/confirmation-dialog.component";
import { CategoryTableState } from "src/store/category-table.state";
import { TableColumn } from "src/table/table-column.interface";
import { TableComponent } from "src/table/table/table.component";
import { CategoryService, CategoryView, PagedDataDataInner, PagedRequestCommand, Permission } from "../../open-api";
import { SnackbarService } from "../../services";
import { SetOrderBy, SetPage, SetPageSize, SetSortDirection } from "../../store/category-table.state.actions";
import { CategoryForm } from "../category-form/category-form.component";
import { TableHeaderComponent } from "../../shared-ui/table-header/table-header.component";
import { HasAppPermissionDirective } from "../../directives/has-app-permission.directive";
import { AddButtonComponent } from "../../shared-ui/add-button/add-button.component";
import { EditButtonComponent } from "../../shared-ui/edit-button/edit-button.component";
import { DeleteButtonComponent } from "../../shared-ui/delete-button/delete-button.component";
import { setDialogInputs } from "src/utils/dialog-inputs";

@Component({
    selector: "app-category-table",
    templateUrl: "./category-table.component.html",
    styleUrls: ["./category-table.component.scss"],
    changeDetection: ChangeDetectionStrategy.Eager,
    imports: [TableHeaderComponent, HasAppPermissionDirective, AddButtonComponent, TableComponent, EditButtonComponent, DeleteButtonComponent]
})
export class CategoryTableComponent implements OnInit, AfterViewInit {
  public readonly nameCell = viewChild.required<TemplateRef<any>>("nameCell");

  public readonly descriptionCell = viewChild.required<TemplateRef<any>>("descriptionCell");

  public readonly numberOfReceiptsCell = viewChild.required<TemplateRef<any>>("numberOfReceiptsCell");

  public readonly actionsCell = viewChild.required<TemplateRef<any>>("actionsCell");

  public readonly table = viewChild.required(TableComponent);

  public state = this.store.selectSignal(CategoryTableState.state);

  protected readonly Permission = Permission;

  constructor(
    private categoryService: CategoryService,
    private matDialog: MatDialog,
    private snackbarService: SnackbarService,
    private store: Store,
  ) {}

  public dataSource = signal(new MatTableDataSource<PagedDataDataInner>([]));

  public displayedColumns = signal<string[]>([]);

  public columns = signal<TableColumn[]>([]);

  public totalCount = signal(0);

  public headerText: string = "Categories";

  public ngOnInit(): void {
    this.initTableData();
  }

  public ngAfterViewInit(): void {
    this.initTable();
  }

  private initTableData(): void {
    this.getCategories();
  }

  private getCategories(): void {
    const command: PagedRequestCommand = this.store.selectSnapshot(
      CategoryTableState.state
    );

    this.categoryService
      .getPagedCategories(command)
      .pipe(
        take(1),
        tap((pagedData) => {
          this.dataSource.set(new MatTableDataSource<PagedDataDataInner>(
            pagedData.data
          ));
          this.totalCount.set(pagedData.totalCount);
        })
      )
      .subscribe();
  }

  public updatePageData(pageEvent: PageEvent) {
    const newPage = pageEvent.pageIndex + 1;

    this.store.dispatch(new SetPage(newPage));
    this.store.dispatch(new SetPageSize(pageEvent.pageSize));

    this.getCategories();
  }

  public sorted(sortState: Sort): void {
    this.store.dispatch(new SetOrderBy(sortState.active));
    this.store.dispatch(new SetSortDirection(sortState.direction));

    this.getCategories();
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
        columnHeader: "Number of Receipts with Category",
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

    const tableState = this.store.selectSnapshot(CategoryTableState.state);
    if (tableState.orderBy) {
      const column = columns.find(c => c.matColumnDef === tableState.orderBy);
      if (column) {
        column.defaultSortDirection = tableState.sortDirection;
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

  public openEditDialog(categoryView: CategoryView): void {
    const dialogRef = this.matDialog.open(CategoryForm, DEFAULT_DIALOG_CONFIG);

    setDialogInputs(dialogRef, {
      category: categoryView,
      headerText: `Edit ${categoryView.name}`,
    });

    dialogRef
      .afterClosed()
      .pipe(
        take(1),
        tap((refreshData) => {
          if (refreshData) {
            this.getCategories();
          }
        })
      )
      .subscribe();
  }

  public openAddDialog(): void {
    const dialogRef = this.matDialog.open(CategoryForm, DEFAULT_DIALOG_CONFIG);

    setDialogInputs(dialogRef, { headerText: `Add category` });

    dialogRef
      .afterClosed()
      .pipe(
        take(1),
        tap((refreshData) => {
          if (refreshData) {
            this.getCategories();
          }
        })
      )
      .subscribe();
  }

  public openDeleteConfirmationDialog(categoryView: CategoryView) {
    const dialogRef = this.matDialog.open(
      ConfirmationDialogComponent,
      DEFAULT_DIALOG_CONFIG
    );

    setDialogInputs(dialogRef, {
      headerText: `Delete ${categoryView.name}`,
      dialogContent: `Are you sure you want to delete ${categoryView.name}? This action is irreversiable and will remove this category from the receipts it is associated with.`,
    });

    dialogRef
      .afterClosed()
      .pipe(
        take(1),
        switchMap((confirmed) => {
          if (confirmed) {
            return this.categoryService.deleteCategory(categoryView.id).pipe(
              tap(() => {
                this.snackbarService.success("Category successfully deleted");
                this.getCategories();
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
