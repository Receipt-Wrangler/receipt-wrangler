import { Component, input, ChangeDetectionStrategy } from '@angular/core';
import { FormButtonComponent } from '../form-button/form-button.component';
import { ButtonComponent } from '../../button/button/button.component';
import { RouterLink } from '@angular/router';

@Component({
    selector: 'app-add-button',
    templateUrl: './add-button.component.html',
    styleUrls: ['./add-button.component.scss'],
    changeDetection: ChangeDetectionStrategy.Eager,
    imports: [ButtonComponent, RouterLink]
})
export class AddButtonComponent extends FormButtonComponent {
  /**
   * For an add control that opens a popup rather than acting at once. Passed
   * through to `app-button`, which puts them on the native `<button>` — the host
   * has no role, so state set there would never be read.
   */
  public readonly ariaHasPopup = input<string>();

  /** The accessible name of an icon-only add button, whose icon is aria-hidden. */
  public readonly ariaLabel = input<string>();

  public readonly ariaExpanded = input<boolean>();
}
