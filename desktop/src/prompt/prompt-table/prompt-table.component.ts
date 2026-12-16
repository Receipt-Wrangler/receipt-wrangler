import { AfterViewInit, Component, OnInit, signal, TemplateRef, viewChild, ChangeDetectionStrategy } from "@angular/core";
import { MatDialog } from "@angular/material/dialog";
import { PageEvent } from "@angular/material/paginator";
import { Sort } from "@angular/material/sort";
import { MatTableDataSource } from "@angular/material/table";
import { ActivatedRoute, Router, RouterLink } from "@angular/router";
import { Store } from "@ngxs/store";
import { take, tap } from "rxjs";
import { Group, Permission, Prompt, PromptService, ReceiptProcessingSettings, UpsertPromptCommand } from "../../open-api";
import { SnackbarService } from "../../services";
import { ConfirmationDialogComponent } from "../../shared-ui/confirmation-dialog/confirmation-dialog.component";
import { PromptTableState } from "../../store/prompt-table.state";
import { SetOrderBy, SetPage, SetPageSize, SetSortDirection } from "../../store/prompt-table.state.actions";
import { TableColumn } from "../../table/table-column.interface";
import { TableHeaderComponent } from "../../shared-ui/table-header/table-header.component";
import { HasAppPermissionDirective } from "../../directives/has-app-permission.directive";
import { AddButtonComponent } from "../../shared-ui/add-button/add-button.component";
import { ButtonComponent } from "../../button/button/button.component";
import { TableComponent } from "../../table/table/table.component";
import { EditButtonComponent } from "../../shared-ui/edit-button/edit-button.component";
import { DeleteButtonComponent } from "../../shared-ui/delete-button/delete-button.component";
import { AppDatePipe } from "../../pipes/app-date.pipe";
import { setDialogInputs } from "src/utils/dialog-inputs";

@Component({
    selector: "app-prompt-table",
    templateUrl: "./prompt-table.component.html",
    styleUrl: "./prompt-table.component.scss",
    changeDetection: ChangeDetectionStrategy.Eager,
    imports: [TableHeaderComponent, HasAppPermissionDirective, AddButtonComponent, ButtonComponent, TableComponent, RouterLink, EditButtonComponent, DeleteButtonComponent, AppDatePipe]
})
export class PromptTableComponent implements OnInit, AfterViewInit {
  protected readonly Permission = Permission;

  public tableState = this.store.selectSignal(PromptTableState.state);

  public readonly nameCell = viewChild.required<TemplateRef<any>>("nameCell");

  public readonly descriptionCell = viewChild.required<TemplateRef<any>>("descriptionCell");

  public readonly createdAtCell = viewChild.required<TemplateRef<any>>("createdAtCell");

  public readonly updatedAtCell = viewChild.required<TemplateRef<any>>("updatedAtCell");

  public readonly actionsCell = viewChild.required<TemplateRef<any>>("actionsCell");

  public columns = signal<TableColumn[]>([]);

  public displayedColumns = signal<string[]>([]);

  public dataSource = signal(new MatTableDataSource<Prompt>([]));

  public totalCount = signal(0);

  public receiptProcessingSettings: ReceiptProcessingSettings[] = [];

  public relatedPromptMap = signal(new Map<number, (ReceiptProcessingSettings | Group)[]>());

  public defaultPromptExists = signal(true);

  public groups: Group[] = [];


  constructor(
    private matDialog: MatDialog,
    private promptService: PromptService,
    private router: Router,
    private snackbarService: SnackbarService,
    private store: Store,
    private activatedRoute: ActivatedRoute
  ) {
  }

  public ngOnInit(): void {
    this.receiptProcessingSettings = this.activatedRoute.snapshot.data["allReceiptProcessingSettings"];
    this.groups = this.activatedRoute.snapshot.data["allGroups"];
    this.getTableData();
  }

  public ngAfterViewInit(): void {
    this.initTable();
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
        sortable: true
      },
      {
        columnHeader: "Description",
        matColumnDef: "description",
        template: this.descriptionCell(),
        sortable: true
      },
      {
        columnHeader: "Created At",
        matColumnDef: "created_at",
        template: this.createdAtCell(),
        sortable: true
      },
      {
        columnHeader: "Updated At",
        matColumnDef: "updated_at",
        template: this.updatedAtCell(),
        sortable: true
      },
      {
        columnHeader: "Actions",
        matColumnDef: "actions",
        template: this.actionsCell(),
        sortable: false
      },
    ] as TableColumn[];

    const state = this.store.selectSnapshot(PromptTableState.state);
    if (state.orderBy) {
      const column = columns.find((c) => c.matColumnDef === state.orderBy);
      if (column) {
        column.defaultSortDirection = state.sortDirection;
      }
    }

    this.columns.set(columns);
    this.displayedColumns.set(["name", "description", "created_at", "updated_at", "actions"]);
  }

  private getTableData(): void {
    const pagedRequestCommand = this.store.selectSnapshot(PromptTableState.state);
    this.promptService.getPagedPrompts(pagedRequestCommand)
      .pipe(
        take(1),
        tap((pagedData) => {
          this.dataSource.set(new MatTableDataSource(pagedData.data as any as Prompt[]));
          this.totalCount.set(pagedData.totalCount);
          this.setDefaultPromptExists();
          this.setPromptsWithRelatedData(pagedData.data as any as Prompt[]);
        })
      )
      .subscribe();
  }

  private setPromptsWithRelatedData(prompts: Prompt[]): void {
    const map = new Map<number, (ReceiptProcessingSettings | Group)[]>();
    for (const prompt of prompts) {
      const relatedReceiptProcessingSettings = this.receiptProcessingSettings.filter((r) => r.promptId === prompt.id);
      const relatedGroups = this.groups.filter((g) => g.groupSettings?.promptId === prompt.id || g.groupSettings?.fallbackPromptId === prompt.id);
      map.set(prompt.id, [...relatedReceiptProcessingSettings, ...relatedGroups]);
    }

    this.relatedPromptMap.set(map);
  }


  public sorted(sort: Sort): void {
    this.store.dispatch(new SetOrderBy(sort.active));
    this.store.dispatch(new SetSortDirection(sort.direction));

    this.getTableData();
  }

  public pageChanged(pageEvent: PageEvent): void {
    const newPage = pageEvent.pageIndex + 1;

    this.store.dispatch(new SetPage(newPage));
    this.store.dispatch(new SetPageSize(pageEvent.pageSize));

    this.getTableData();
  }

  public deletePrompt(prompt: Prompt): void {
    const dialogRef = this.matDialog.open(ConfirmationDialogComponent);

    setDialogInputs(dialogRef, {
      headerText: "Delete Prompt",
      dialogContent: `Are you sure you want to delete the prompt: ${prompt.name}?`,
    });

    const index = this.dataSource().data.indexOf(prompt);

    dialogRef.afterClosed()
      .pipe(
        take(1),
        tap((result) => {
          if (result) {
            this.callDeleteApi(prompt.id, index);
          }
        })
      )
      .subscribe();
  }

  private callDeleteApi(id: number, index: number): void {
    this.promptService.deletePromptById(id)
      .pipe(
        take(1),
        tap(() => {
          this.getTableData();
          const data = Array.from(this.dataSource().data);
          data.splice(index, 1);
          this.setDefaultPromptExists();
          this.dataSource.set(new MatTableDataSource(data));
          this.snackbarService.success("Prompt deleted successfully");
        })
      )
      .subscribe();
  }

  public duplicatePrompt(id: number): void {
    const prompt = this.dataSource().data.find((p) => p.id === id);
    if (!prompt) {
      return;
    }

    const command: UpsertPromptCommand = {
      name: prompt.name + " duplicate",
      description: prompt.description,
      prompt: prompt.prompt,
    };

    this.promptService.createPrompt(command)
      .pipe(
        take(1),
        tap((prompt) => {
          this.router.navigate([`/system-settings/prompts/${prompt.id}/view`]);
          this.snackbarService.success(`Prompt ${prompt.name} duplicated successfully`);
        }),
      )
      .subscribe();
  }

  public createDefaultPrompt(): void {
    this.promptService.createDefaultPrompt()
      .pipe(
        take(1),
        tap((prompt) => {
          this.router.navigate([`/system-settings/prompts/${prompt.id}/view`]);
          this.snackbarService.success(`Default prompt created successfully`);
        })
      )
      .subscribe();
  }

  public disabledDeleteButtonClicked(prompt: Prompt): void {
    const mapData = this.relatedPromptMap().get(prompt.id);
    const disabled = mapData && mapData.length > 0;
    if (disabled) {
      this.snackbarService.info(`Cannot delete ${prompt.name} as it is associated with the following receipt processing settings or groups: ` + mapData.map((m) => m.name).join(", "));
    }
  }

  private setDefaultPromptExists(): void {
    this.defaultPromptExists.set(this.dataSource().data.some((p) => p.name === "Default Prompt"));
  }
}
