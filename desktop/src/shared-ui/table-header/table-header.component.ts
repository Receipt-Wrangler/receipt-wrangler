import { Component, input, ChangeDetectionStrategy } from '@angular/core';

@Component({
    selector: 'app-table-header',
    templateUrl: './table-header.component.html',
    changeDetection: ChangeDetectionStrategy.Eager,
    styleUrls: ['./table-header.component.scss']
})
export class TableHeaderComponent {
  public readonly headerText = input<string>('');

  public readonly subtitle = input<string>('');
}
