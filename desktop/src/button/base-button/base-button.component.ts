import { Component, input, output, ChangeDetectionStrategy } from "@angular/core";
import { ThemePalette } from "@angular/material/core";

@Component({
  selector: "app-base-button",
  templateUrl: "./base-button.component.html",
  changeDetection: ChangeDetectionStrategy.Eager,
  styleUrl: "./base-button.component.scss"
})
export class BaseButtonComponent {
  public readonly buttonClass = input<string>("");

  public readonly color = input<string>("primary");

  public readonly buttonText = input<string>("");

  public readonly type = input<"button" | "menu" | "submit" | "reset">("button");

  public readonly matButtonType = input<"matRaisedButton" | "iconButton" | "basic">("matRaisedButton");

  public readonly icon = input<string>("");

  public readonly customIcon = input<string>("");

  public readonly disabled = input<boolean>(false);

  public readonly buttonRouterLink = input<string[]>();

  public readonly buttonQueryParams = input<any>({});

  public readonly tooltip = input<string>("");

  /**
   * The accessible name of an icon-only button. Its mat-icon is aria-hidden and a
   * tooltip is only a description, so without this a screen reader has no name.
   */
  public readonly ariaLabel = input<string>();

  /**
   * Popup state for a button that opens one (e.g. "dialog", "menu"). Set these
   * rather than aria-* attributes on the <app-button> host: the host has no role,
   * so assistive tech never reads state from it — only from the native button.
   */
  public readonly ariaHasPopup = input<string>();

  public readonly ariaExpanded = input<boolean>();

  public readonly matBadgeContent = input<any>();

  public readonly matBadgeColor = input<ThemePalette>("primary");

  public readonly clicked = output<MouseEvent>();
}
