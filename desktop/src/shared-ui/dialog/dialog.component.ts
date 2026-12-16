import { Component, TemplateRef, input, ChangeDetectionStrategy } from "@angular/core";
import { NgTemplateOutlet } from "@angular/common";
import { CdkScrollable } from "@angular/cdk/scrolling";
import { MatDialogContent } from "@angular/material/dialog";

@Component({
    selector: "app-dialog",
    templateUrl: "./dialog.component.html",
    styleUrls: ["./dialog.component.scss"],
    imports: [NgTemplateOutlet, CdkScrollable, MatDialogContent],
    changeDetection: ChangeDetectionStrategy.Eager,
    host: {
      "[class.rw-dialog--fill]": "fillHeight()",
    },
})
export class DialogComponent {
  public readonly headerText = input<string>("");

  public readonly actionsTemplate = input<TemplateRef<any>>();

  /**
   * Stretches the body to the rest of the dialog's height, uncapped and
   * unpadded, for content that sizes itself to the dialog (the image viewer's
   * canvas). Without it the body is capped at Material's 65vh. The dialog must
   * be opened with a definite height for this to have anything to fill.
   */
  public readonly fillHeight = input<boolean>(false);
}
