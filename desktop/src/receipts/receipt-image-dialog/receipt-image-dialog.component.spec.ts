import { getDebugNode } from "@angular/core";
import { TestBed } from "@angular/core/testing";
import { MatDialog, MatDialogRef } from "@angular/material/dialog";
import { provideRouter } from "@angular/router";
import { CarouselComponent } from "../../carousel/carousel/carousel.component";
import { FileDataView } from "../../open-api";
import { DialogInputs } from "../../utils/dialog-inputs";
import {
  RECEIPT_IMAGE_DIALOG_CONFIG,
  ReceiptImageDialogComponent,
  openReceiptImageDialog,
} from "./receipt-image-dialog.component";

describe("ReceiptImageDialogComponent", () => {
  let dialog: MatDialog;

  const images: FileDataView[] = [
    { id: 1, name: "front.jpg", encodedImage: "", createdAt: "" },
    { id: 2, name: "back.jpg", encodedImage: "", createdAt: "" },
  ];

  beforeEach(() => {
    TestBed.configureTestingModule({
      providers: [provideRouter([])],
    });
    dialog = TestBed.inject(MatDialog);
  });

  afterEach(() => {
    dialog.closeAll();
  });

  function open(
    inputs: DialogInputs<ReceiptImageDialogComponent> = { name: "Costco", images, initialIndex: 1 }
  ): MatDialogRef<ReceiptImageDialogComponent> {
    const dialogRef = openReceiptImageDialog(dialog, inputs);
    TestBed.tick();
    return dialogRef;
  }

  // The dialog renders into the overlay container, outside any fixture.
  const host = (): HTMLElement =>
    document.querySelector("[data-testid='receipt-image-dialog']") as HTMLElement;

  const title = (): string => host().querySelector("h2")!.textContent!.trim();

  const carousel = (): HTMLElement => host().querySelector("app-carousel") as HTMLElement;

  it("opens full height with the dialog itself focused", () => {
    const openSpy = vi.spyOn(dialog, "open");
    open();

    expect(openSpy).toHaveBeenCalledWith(ReceiptImageDialogComponent, RECEIPT_IMAGE_DIALOG_CONFIG);
    // No maxHeight: setting one re-centres the dialog and shortens it.
    expect(RECEIPT_IMAGE_DIALOG_CONFIG).toEqual({ width: "75%", height: "100%", autoFocus: "dialog" });
  });

  it("titles the dialog with the receipt's name", () => {
    open();

    expect(title()).toBe("Costco");
  });

  it.each([undefined, null, "", "   "])("titles it Images when the name is %j", (name) => {
    open({ name, images });

    expect(title()).toBe("Images");
  });

  // The header sits above the canvas, so the body has to take the rest of the
  // dialog's height rather than stop at Material's 65vh.
  it("fills the dialog body with the canvas", () => {
    open();

    expect(host().querySelector("app-dialog")!.classList).toContain("rw-dialog--fill");
    expect(carousel().classList).toContain("rw-carousel--fill");
    expect(carousel().getAttribute("stageHeight")).toBe("100%");
  });

  it("opens on the image the opener was showing", () => {
    open();

    const instance = getDebugNode(carousel())!.componentInstance as CarouselComponent;
    expect(instance.images()).toEqual(images);
    expect(instance.currentlyShownImageIndex).toBe(1);
    expect(host().querySelectorAll("[data-testid='receipt-image-slide']")).toHaveLength(2);
  });

  it("closes from the header's Close button", () => {
    const dialogRef = open();
    const close = vi.spyOn(dialogRef, "close");

    host().querySelector<HTMLButtonElement>("[data-testid='receipt-image-dialog-close'] button")!.click();

    expect(close).toHaveBeenCalled();
  });
});
