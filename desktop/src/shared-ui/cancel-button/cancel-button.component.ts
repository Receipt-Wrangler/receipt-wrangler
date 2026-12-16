import { Component, input, output, ChangeDetectionStrategy } from '@angular/core';
import { FormMode } from 'src/enums/form-mode.enum';
import { ButtonComponent } from '../../button/button/button.component';

@Component({
    selector: 'app-cancel-button',
    templateUrl: './cancel-button.component.html',
    styleUrls: ['./cancel-button.component.scss'],
    changeDetection: ChangeDetectionStrategy.Eager,
    imports: [ButtonComponent]
})
export class CancelButtonComponent {
  public readonly mode = input<FormMode>();

  public readonly disabled = input<boolean>(false);

  public readonly tooltip = input<string>("Cancel");

  public readonly clicked = output<void>();

  public formMode = FormMode;
}
