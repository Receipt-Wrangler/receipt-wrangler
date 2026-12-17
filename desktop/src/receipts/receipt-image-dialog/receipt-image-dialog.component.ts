import { Component, computed, inject, input, ChangeDetectionStrategy } from "@angular/core";
import { MatDialog, MatDialogConfig, MatDialogRef } from "@angular/material/dialog";
import { ButtonComponent } from "../../button/button/button.component";
import { CarouselComponent } from "../../carousel/carousel/carousel.component";
import { FormMode } from "../../enums/form-mode.enum";
import { ReceiptFileUploadCommand } from "../../interfaces";
import { FileDataView } from "../../open-api";
import { DialogComponent } from "../../shared-ui/dialog/dialog.component";
import { DialogInputs, setDialogInputs } from "../../utils/dialog-inputs";

/**
 * The fullscreen viewer for a receipt's images, opened from the receipt form's
 * image header and from the receipt preview's image tiles. It runs the same
 * canvas as the receipt form's inline stage, under the shared dialog header.
 */
@Component({
  selector: "app-receipt-image-dialog",
  templateUrl: "./receipt-image-dialog.component.html",
  styleUrl: "./receipt-image-dialog.component.scss",
  imports: [DialogComponent, CarouselComponent, ButtonComponent],
  changeDetection: ChangeDetectionStrategy.Eager,
  host: {
    "data-testid": "receipt-image-dialog",
  },
})
export class ReceiptImageDialogComponent {
  /** The receipt's name, the dialog's title. */
  public readonly name = input<string | null | undefined>();

  public readonly images = input<FileDataView[]>([]);

  /** Images picked on the receipt form that are not uploaded yet. */
  public readonly imagePreviews = input<ReceiptFileUploadCommand[]>([]);

  /** The slide to open on: the image the opener was showing. */
  public readonly initialIndex = input<number>(0);

  /** A new receipt has no name yet. */
  public readonly headerText = computed(() => this.name()?.trim() || "Images");

  protected readonly viewMode = FormMode.view;

  private readonly dialogRef = inject<MatDialogRef<ReceiptImageDialogComponent>>(MatDialogRef);

  public close(): void {
    this.dialogRef.close();
  }
}

export const RECEIPT_IMAGE_DIALOG_CONFIG: MatDialogConfig = {
  width: "75%",
  height: "100%",
  // No maxHeight on purpose: leaving it undefined is what puts the CDK on its
  // flush-vertical path, giving the pane the full viewport height the canvas
  // stage then fills. Setting one silently re-centres the dialog.
  //
  // Focus the dialog itself: the first tabbable control is the header's Close
  // button, and focusing it on open draws a focus ring there for no reason.
  autoFocus: "dialog",
};

export function openReceiptImageDialog(
  dialog: MatDialog,
  inputs: DialogInputs<ReceiptImageDialogComponent>
): MatDialogRef<ReceiptImageDialogComponent> {
  const dialogRef = dialog.open(ReceiptImageDialogComponent, RECEIPT_IMAGE_DIALOG_CONFIG);
  setDialogInputs(dialogRef, inputs);
  return dialogRef;
}
