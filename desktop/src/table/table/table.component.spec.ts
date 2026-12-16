import { CommonModule } from '@angular/common';
import { Component, signal, TemplateRef, viewChild, ChangeDetectionStrategy } from '@angular/core';
import { ComponentFixture, TestBed } from '@angular/core/testing';
import { MatSortModule } from '@angular/material/sort';
import { MatTableModule } from '@angular/material/table';
import { provideRouter } from '@angular/router';

import { TableComponent } from './table.component';
import { MatTableDataSource } from '@angular/material/table';
import { TableColumn } from '../table-column.interface';

/** Renders one templated column so the template's context can be inspected. */
@Component({
  template: `
    <ng-template #cell let-column="column">{{ column.columnHeader }}</ng-template>
    <app-table
      [columns]="columns()"
      [displayedColumns]="displayedColumns()"
      [dataSource]="dataSource"
    ></app-table>
  `,
  changeDetection: ChangeDetectionStrategy.Eager,
  imports: [TableComponent],
})
class ColumnContextHostComponent {
  readonly cell = viewChild.required<TemplateRef<any>>('cell');
  dataSource = new MatTableDataSource<any>([{ id: 1 }]);
  columns = signal<TableColumn[]>([]);
  // Empty until the column exists: mat-table throws on a displayed id it has no
  // definition for, and the template ref only resolves after the first pass.
  displayedColumns = signal<string[]>([]);
}

/** Two rows with the built-in expand column and a detail template. */
@Component({
  template: `
    <ng-template #detail let-element="element">Detail for {{ element.id }}</ng-template>
    <app-table
      [displayedColumns]="['expand']"
      [dataSource]="dataSource"
      [expandedRowTemplate]="detail"
    ></app-table>
  `,
  changeDetection: ChangeDetectionStrategy.Eager,
  imports: [TableComponent],
})
class ExpandableHostComponent {
  dataSource = new MatTableDataSource<any>([{ id: 1 }, { id: 2 }]);
}

/** Three rows, tinted by a predicate over a signal the host can change. */
@Component({
  template: `
    <app-table
      [displayedColumns]="['expand']"
      [dataSource]="dataSource"
      [rowHighlighted]="highlighted"
    ></app-table>
  `,
  changeDetection: ChangeDetectionStrategy.Eager,
  imports: [TableComponent],
})
class HighlightHostComponent {
  dataSource = new MatTableDataSource<any>([{ id: 1 }, { id: 2 }, { id: 3 }]);
  highlightedId = signal<number | null>(2);
  highlighted = (row: any) => row.id === this.highlightedId();
}

describe('TableComponent', () => {
  let component: TableComponent;
  let fixture: ComponentFixture<TableComponent>;

  beforeEach(async () => {
    await TestBed.configureTestingModule({
      imports: [CommonModule, MatTableModule, MatSortModule, TableComponent, ColumnContextHostComponent, ExpandableHostComponent, HighlightHostComponent],
      // The expander is a real app-button, which carries a routerLink.
      providers: [provideRouter([])],
    }).compileComponents();

    fixture = TestBed.createComponent(TableComponent);
    component = fixture.componentInstance;
    fixture.detectChanges();
  });

  it('should create', () => {
    expect(component).toBeTruthy();
  });

  it('should find the first default sort direction and set it', () => {
    const columns: TableColumn[] = [
      {
        columnHeader: 'header',
        matColumnDef: 'column',
        sortable: false,
        defaultSortDirection: 'asc',
      },
      {
        columnHeader: 'header',
        matColumnDef: 'column1',
        sortable: false,
      },
      {
        columnHeader: 'header',
        matColumnDef: 'column2',
        sortable: false,
      },
    ];
    fixture.componentRef.setInput('columns', columns);
    component.ngOnChanges({ columns: {} } as any);

    expect(component.defaultSort).toEqual({
      active: 'column',
      direction: 'asc',
    });
  });

  it('should not find a default sort column', () => {
    const columns: TableColumn[] = [
      {
        columnHeader: 'header',
        matColumnDef: 'column',
        sortable: false,
      },
      {
        columnHeader: 'header',
        matColumnDef: 'column1',
        sortable: false,
      },
      {
        columnHeader: 'header',
        matColumnDef: 'column2',
        sortable: false,
      },
    ];
    fixture.componentRef.setInput('columns', columns);
    component.ngOnChanges({ columns: {} } as any);

    expect(component.defaultSort).toEqual({
      active: '',
      direction: '',
    });
  });

  // A cell template gets the whole column, not just the row, so one template can
  // serve many columns that differ only in the definition they render (the
  // receipts table draws every custom field this way).
  it('hands the column to a cell template', () => {
    const hostFixture = TestBed.createComponent(ColumnContextHostComponent);
    hostFixture.detectChanges();

    hostFixture.componentInstance.columns.set([
      {
        columnHeader: 'From the column',
        matColumnDef: 'column',
        sortable: false,
        template: hostFixture.componentInstance.cell(),
      },
    ]);
    hostFixture.componentInstance.displayedColumns.set(['column']);
    hostFixture.detectChanges();

    expect(
      (hostFixture.nativeElement as HTMLElement).querySelector('td')?.textContent
    ).toContain('From the column');
  });

  describe('indexFor', () => {
    // A cell template's `index` must point at the row's position in the ORIGINAL
    // data, so an actions column still edits/deletes the right record.

    it('maps an id-bearing row to its position in the source data', () => {
      const data = [{ id: 7 }, { id: 8 }, { id: 9 }];
      fixture.componentRef.setInput('dataSource', new MatTableDataSource(data));
      component.ngOnChanges({ dataSource: {} as any });

      expect(component.indexFor(data[0])).toBe(0);
      expect(component.indexFor(data[2])).toBe(2);
    });

    it('resolves a row WITHOUT an id to its own position', () => {
      // GroupMember has a composite key and no id. These rows used to all collapse
      // onto a single `undefined` key in rowIndexes, so every one reported the LAST
      // row's index — edit and DELETE in an actions column hit the wrong record.
      const data = [{ userId: 1 }, { userId: 2 }, { userId: 3 }];
      fixture.componentRef.setInput('dataSource', new MatTableDataSource(data));
      component.ngOnChanges({ dataSource: {} as any });

      expect(component.indexFor(data[0])).toBe(0);
      expect(component.indexFor(data[1])).toBe(1);
      expect(component.indexFor(data[2])).toBe(2);
    });

    it('handles a mix of id-bearing and id-less rows per row', () => {
      const data = [{ userId: 1 }, { id: 42 }, { userId: 3 }];
      fixture.componentRef.setInput('dataSource', new MatTableDataSource(data));
      component.ngOnChanges({ dataSource: {} as any });

      expect(component.indexFor(data[0])).toBe(0);
      expect(component.indexFor(data[1])).toBe(1);
      expect(component.indexFor(data[2])).toBe(2);
    });

    it('treats a null id as id-less rather than as a key', () => {
      const data = [{ id: null }, { id: undefined }];
      fixture.componentRef.setInput('dataSource', new MatTableDataSource(data));
      component.ngOnChanges({ dataSource: {} as any });

      expect(component.indexFor(data[0])).toBe(0);
      expect(component.indexFor(data[1])).toBe(1);
    });
  });

  // The selection holds row objects, so a selected row the table no longer shows
  // must not survive into the next bulk action.
  // The open/closed state is a class that the stylesheet animates, so this is what
  // decides whether a row's detail is shown.
  it("expands the clicked row's detail and collapses it on a second click", () => {
    const hostFixture = TestBed.createComponent(ExpandableHostComponent);
    hostFixture.detectChanges();
    const host = hostFixture.nativeElement as HTMLElement;
    const details = () => Array.from(host.querySelectorAll('.expanded-row-content'));
    const expanded = () =>
      details().map((detail) => detail.classList.contains('expanded-row-content--expanded'));
    const clickExpander = (row: number) => {
      host.querySelectorAll<HTMLButtonElement>('td.mat-column-expand button')[row].click();
      hostFixture.detectChanges();
    };

    expect(expanded()).toEqual([false, false]);

    clickExpander(1);
    expect(expanded()).toEqual([false, true]);
    expect(details()[1].textContent).toContain('Detail for 2');

    clickExpander(1);
    expect(expanded()).toEqual([false, false]);
  });

  it('pins a stickyEnd column to the right edge', () => {
    const hostFixture = TestBed.createComponent(ColumnContextHostComponent);
    hostFixture.detectChanges();

    hostFixture.componentInstance.columns.set([
      { columnHeader: 'Name', matColumnDef: 'name', sortable: false, template: hostFixture.componentInstance.cell() },
      { columnHeader: 'Actions', matColumnDef: 'actions', sortable: false, template: hostFixture.componentInstance.cell(), stickyEnd: true },
    ]);
    hostFixture.componentInstance.displayedColumns.set(['name', 'actions']);
    hostFixture.detectChanges();

    const host = hostFixture.nativeElement as HTMLElement;
    expect(host.querySelector('td.mat-column-actions')?.classList).toContain('mat-mdc-table-sticky');
    expect(host.querySelector('td.mat-column-name')?.classList).not.toContain('mat-mdc-table-sticky');
  });

  describe('rowHighlighted', () => {
    function tinted(host: HTMLElement): boolean[] {
      return Array.from(host.querySelectorAll('tr.mat-mdc-row:not(.example-detail-row)')).map((row) =>
        row.classList.contains('rw-table-row--highlighted')
      );
    }

    it('tints only the rows the predicate picks, and follows the signals it reads', () => {
      const hostFixture = TestBed.createComponent(HighlightHostComponent);
      hostFixture.detectChanges();
      const host = hostFixture.nativeElement as HTMLElement;

      expect(tinted(host)).toEqual([false, true, false]);

      hostFixture.componentInstance.highlightedId.set(3);
      hostFixture.detectChanges();
      expect(tinted(host)).toEqual([false, false, true]);

      hostFixture.componentInstance.highlightedId.set(null);
      hostFixture.detectChanges();
      expect(tinted(host)).toEqual([false, false, false]);
    });

    it('tints nothing by default', () => {
      fixture.componentRef.setInput('displayedColumns', ['expand']);
      fixture.componentRef.setInput('dataSource', new MatTableDataSource([{ id: 1 }, { id: 2 }]));
      fixture.detectChanges();

      expect(tinted(fixture.nativeElement)).toEqual([false, false]);
    });
  });

  describe('selection across data changes', () => {
    const rows = [{ id: 1 }, { id: 2 }, { id: 3 }];

    const replaceData = (data: any[]) => {
      fixture.componentRef.setInput('dataSource', new MatTableDataSource(data));
      fixture.detectChanges();
    };

    beforeEach(() => {
      replaceData(rows);
      component.selection.select(rows[0], rows[1]);
    });

    it('drops the selection when a refetch brings new row objects', () => {
      replaceData([{ id: 1 }, { id: 2 }, { id: 3 }]);

      expect(component.selection.selected).toEqual([]);
    });

    it('keeps the selection when the new data reuses the same row objects', () => {
      replaceData([...rows]);

      expect(component.selection.selected).toEqual([rows[0], rows[1]]);
    });

    it('drops only a selected row that is no longer shown', () => {
      replaceData([rows[1], rows[2]]);

      expect(component.selection.selected).toEqual([rows[1]]);
    });
  });
});