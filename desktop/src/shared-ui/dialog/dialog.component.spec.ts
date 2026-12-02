import { ComponentFixture, TestBed } from '@angular/core/testing';

import { DialogComponent } from './dialog.component';
import { MatDialogModule } from '@angular/material/dialog';

describe('DialogComponent', () => {
  let component: DialogComponent;
  let fixture: ComponentFixture<DialogComponent>;

  beforeEach(async () => {
    await TestBed.configureTestingModule({
      imports: [MatDialogModule, DialogComponent],
    }).compileComponents();

    fixture = TestBed.createComponent(DialogComponent);
    component = fixture.componentInstance;
    fixture.detectChanges();
  });

  it('should create', () => {
    expect(component).toBeTruthy();
  });

  // Every other dialog keeps Material's capped, padded body.
  it('leaves the body capped unless asked to fill the dialog', () => {
    expect(fixture.nativeElement.classList).not.toContain('rw-dialog--fill');
  });

  it('fills the dialog when fillHeight is set', async () => {
    fixture.componentRef.setInput('fillHeight', true);
    await fixture.whenStable();

    expect(fixture.nativeElement.classList).toContain('rw-dialog--fill');
  });
});
