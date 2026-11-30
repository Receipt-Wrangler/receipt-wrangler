import { TemplateRef } from '@angular/core';
import { SortDirection } from '@angular/material/sort';

export interface TableColumn {
  columnHeader: string;
  matColumnDef: string;
  sortable: boolean;
  elementKey?: string;
  template?: TemplateRef<any>;
  defaultSortDirection?: SortDirection;
  /**
   * Pins the column to the table's right edge while the table scrolls sideways,
   * e.g. a row's actions, so they stay reachable on a narrow screen.
   */
  stickyEnd?: boolean;
}
