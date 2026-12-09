import { provideZonelessChangeDetection } from "@angular/core";
import { ComponentFixture, TestBed } from "@angular/core/testing";
import { ActivatedRoute } from "@angular/router";
import { AddButtonComponent } from "./add-button.component";

describe("AddButtonComponent", () => {
  let component: AddButtonComponent;
  let fixture: ComponentFixture<AddButtonComponent>;

  beforeEach(async () => {
    await TestBed.configureTestingModule({
      imports: [AddButtonComponent],
      providers: [
        provideZonelessChangeDetection(),
        { provide: ActivatedRoute, useValue: {} },
      ],
    }).compileComponents();

    fixture = TestBed.createComponent(AddButtonComponent);
    component = fixture.componentInstance;
    await fixture.whenStable();
  });

  it("should create", () => {
    expect(component).toBeTruthy();
  });

  it("renders an icon-only button when no buttonText is provided", async () => {
    await fixture.whenStable();

    const el = fixture.nativeElement as HTMLElement;
    expect(el.querySelector(".mat-mdc-icon-button")).toBeTruthy();
    expect(el.querySelector(".mat-mdc-raised-button")).toBeFalsy();
  });

  it("renders a labeled raised button when buttonText is provided", async () => {
    fixture.componentRef.setInput("buttonText", "Add Thing");
    await fixture.whenStable();

    const el = fixture.nativeElement as HTMLElement;
    expect(el.querySelector(".mat-mdc-raised-button")).toBeTruthy();
    expect(el.querySelector(".mat-mdc-icon-button")).toBeFalsy();
    expect(el.textContent).toContain("Add Thing");
  });

  it("puts the popup state and name on the native button when given", async () => {
    fixture.componentRef.setInput("ariaLabel", "Add Custom Field");
    fixture.componentRef.setInput("ariaHasPopup", "dialog");
    fixture.componentRef.setInput("ariaExpanded", true);
    await fixture.whenStable();

    const button = (fixture.nativeElement as HTMLElement).querySelector("button")!;
    expect(button.getAttribute("aria-label")).toBe("Add Custom Field");
    expect(button.getAttribute("aria-haspopup")).toBe("dialog");
    expect(button.getAttribute("aria-expanded")).toBe("true");
  });

  it("leaves the popup attributes off by default", async () => {
    const button = (fixture.nativeElement as HTMLElement).querySelector("button")!;

    expect(button.hasAttribute("aria-haspopup")).toBe(false);
    expect(button.hasAttribute("aria-expanded")).toBe(false);
  });
});
