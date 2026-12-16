import { Component, OnInit, TemplateRef, input, ChangeDetectionStrategy } from "@angular/core";
import { NgClass, NgTemplateOutlet } from "@angular/common";
import { MatIcon } from "@angular/material/icon";

@Component({
    selector: "app-form-section",
    templateUrl: "./form-section.component.html",
    styleUrls: ["./form-section.component.scss"],
    changeDetection: ChangeDetectionStrategy.Eager,
    imports: [NgClass, MatIcon, NgTemplateOutlet]
})
export class FormSectionComponent implements OnInit {
  public readonly headerText = input<string>("");

  public readonly headerButtonsTemplate = input<TemplateRef<any>>();

  public readonly indent = input<boolean>(true);

  public readonly subtitle = input<string>("");

  public readonly collapsed = input<boolean>(false);

  public isCollapsed: boolean = false;

  public ngOnInit(): void {
    this.isCollapsed = this.collapsed();
  }

  public toggleCollapsed(): void {
    this.isCollapsed = !this.isCollapsed;
  }
}
