import { AfterViewInit, Component, computed, OnInit, signal, TemplateRef, viewChild, DestroyRef, inject, ChangeDetectionStrategy } from "@angular/core";
import { takeUntilDestroyed } from "@angular/core/rxjs-interop";
import { MatDialog } from "@angular/material/dialog";
import { Store } from "@ngxs/store";
import { take, tap } from "rxjs";
import { ConfirmationDialogComponent } from "src/shared-ui/confirmation-dialog/confirmation-dialog.component";
import { TableComponent } from "src/table/table/table.component";
import { DEFAULT_DIALOG_CONFIG, DEFAULT_HOST_CLASS } from "../../constants";
import { AssociatedGroup, Group, GroupsService, Permission } from "../../open-api";
import { SnackbarService } from "../../services";
import { BaseTableService } from "../../services/base-table.service";
import { BaseTableComponent } from "../../shared-ui/base-table/base-table.component";
import { AuthState, GroupState, RemoveGroup } from "../../store";
import { GroupTableState } from "../../store/group-table.state";
import { GroupTableFilterComponent } from "../group-table-filter/group-table-filter.component";
import { GroupTableService } from "./group-table.service";
import { TableHeaderComponent } from "../../shared-ui/table-header/table-header.component";
import { HasAppPermissionDirective } from "../../directives/has-app-permission.directive";
import { AddButtonComponent } from "../../shared-ui/add-button/add-button.component";
import { ButtonComponent } from "../../button/button/button.component";
import { RouterLink } from "@angular/router";
import { HasGroupPermissionDirective } from "../../directives/has-group-permission.directive";
import { EditButtonComponent } from "../../shared-ui/edit-button/edit-button.component";
import { DeleteButtonComponent } from "../../shared-ui/delete-button/delete-button.component";
import { AsyncPipe } from "@angular/common";
import { AppDatePipe } from "../../pipes/app-date.pipe";
import { GroupTableEditButtonPipe } from "./group-table-edit-button.pipe";
import { setDialogInputs } from "src/utils/dialog-inputs";


@Component({
    selector: "app-group-table",
    templateUrl: "./group-table.component.html",
    styleUrls: ["./group-table.component.scss"],
    host: DEFAULT_HOST_CLASS,
    providers: [
        {
            provide: BaseTableService,
            useClass: GroupTableService
        }
    ],
    changeDetection: ChangeDetectionStrategy.Eager,
    imports: [TableHeaderComponent, HasAppPermissionDirective, AddButtonComponent, ButtonComponent, TableComponent, RouterLink, HasGroupPermissionDirective, EditButtonComponent, DeleteButtonComponent, AsyncPipe, AppDatePipe, GroupTableEditButtonPipe]
})
export class GroupTableComponent extends BaseTableComponent<Group> implements OnInit, AfterViewInit {
  private readonly destroyRef = inject(DestroyRef);

  public groups = this.store.selectSignal(GroupState.groups);

  private readonly nameCell = viewChild.required<TemplateRef<any>>("nameCell");

  private readonly numberOfMembersCell = viewChild.required<TemplateRef<any>>("numberOfMembersCell");

  private readonly createdAtCell = viewChild.required<TemplateRef<any>>("createdAtCell");

  private readonly updatedAtCell = viewChild.required<TemplateRef<any>>("updatedAtCell");

  private readonly actionsCell = viewChild.required<TemplateRef<any>>("actionsCell");

  private readonly table = viewChild.required(TableComponent);

  protected readonly Permission = Permission;

  public readonly appPermissions = this.store.selectSignal(AuthState.appPermissions);

  public readonly groupPermissions = this.store.selectSignal(AuthState.groupPermissions);

  public readonly canDeleteAnyGroup = this.store.selectSignal(
    AuthState.hasAppPermission(Permission.AppGroupsDelete)
  );

  /**
   * Mirrors the backend's CanDeleteGroup rule: an ordinary user must stay in at
   * least one group, while an app.groups.delete holder cleaning up groups across
   * the system is exempt (they are typically not a member of what they delete).
   */
  public readonly deleteDisabled = computed(
    () => !this.canDeleteAnyGroup() && (this.groups()?.length ?? 0) <= 1
  );

  public tableHeaderText = signal("My Groups");

  constructor(
    public override baseTableService: BaseTableService,
    private groupsService: GroupsService,
    private store: Store,
    private snackbarService: SnackbarService,
    private matDialog: MatDialog
  ) {
    super(baseTableService);
  }

  public ngOnInit(): void {
    this.listenForFilterChanges();
  }

  public ngAfterViewInit(): void {
    this.initTable();
  }

  private listenForFilterChanges(): void {
    this.store.select(GroupTableState.filter)
      .pipe(
        takeUntilDestroyed(this.destroyRef),
        tap((filter) => {
            this.getTableData();
            if (filter.associatedGroup === AssociatedGroup.All) {
              this.tableHeaderText.set("All Groups");
            } else {
              this.tableHeaderText.set("My Groups");
            }
          }
        )
      )
      .subscribe();
  }

  private initTable(): void {
    this.setColumns();
  }

  private setColumns(): void {
    this.columns.set([
      {
        columnHeader: "Name",
        matColumnDef: "name",
        template: this.nameCell(),
        sortable: true,
      },
      {
        columnHeader: "Number of Members",
        matColumnDef: "number_of_members",
        template: this.numberOfMembersCell(),
        sortable: false,
      },
      {
        columnHeader: "Created At",
        matColumnDef: "created_at",
        template: this.createdAtCell(),
        sortable: true,
      },
      {
        columnHeader: "Updated At",
        matColumnDef: "updated_at",
        template: this.updatedAtCell(),
        sortable: true,
      },
      {
        columnHeader: "Actions",
        matColumnDef: "actions",
        template: this.actionsCell(),
        sortable: false,
      },
    ]);
    this.displayedColumns.set([
      "name",
      "number_of_members",
      "created_at",
      "updated_at",
      "actions",
    ]);
  }

  public deleteGroup(index: number): void {
    if (!this.deleteDisabled()) {
      const group = this.dataSource().data[index];
      const dialogRef = this.matDialog.open(
        ConfirmationDialogComponent,
        DEFAULT_DIALOG_CONFIG
      );

      setDialogInputs(dialogRef, {
        headerText: "Delete Group",
        dialogContent: `Are you sure you would like to the group '${group.name}'? All receipts will be deleted as a result.`,
      });

      dialogRef.afterClosed().subscribe((r) => {
        if (r) {
          this.groupsService
            .deleteGroup(group.id)
            .pipe(
              take(1),
              tap(() => {
                this.snackbarService.success("Group successfully deleted");
                // Keeps the GroupState cache in sync; a no-op for a group the
                // caller is not a member of (an app.groups.delete cleanup).
                this.store.dispatch(new RemoveGroup(group.id.toString()));
                // Refetch rather than swapping in the caller's own groups: this
                // table is server-paged and may be showing the all-groups filter.
                this.getTableData();
              })
            )
            .subscribe();
        }
      });
    }
  }

  public openFilterDialog(): void {
    const ref = this.matDialog.open(GroupTableFilterComponent, DEFAULT_DIALOG_CONFIG);
  }
}
