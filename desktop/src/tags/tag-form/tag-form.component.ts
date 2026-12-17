import { Component, OnInit, input, ChangeDetectionStrategy } from "@angular/core";
import { FormBuilder, FormGroup, Validators, ReactiveFormsModule } from "@angular/forms";
import { MatDialogRef } from "@angular/material/dialog";
import { take, tap } from "rxjs";
import { DuplicateValidator } from "src/validators/duplicate-validator";
import { TagService, TagView, UpsertTagCommand } from "../../open-api";
import { SnackbarService } from "../../services";
import { DialogComponent } from "../../shared-ui/dialog/dialog.component";
import { InputComponent } from "../../input/input/input.component";
import { DialogFooterComponent } from "../../shared-ui/dialog-footer/dialog-footer.component";
import { FormGetPipe } from "../../pipes/form-get.pipe";

@Component({
    selector: "app-tag-form",
    templateUrl: "./tag-form.component.html",
    styleUrls: ["./tag-form.component.scss"],
    providers: [DuplicateValidator],
    changeDetection: ChangeDetectionStrategy.Eager,
    imports: [DialogComponent, ReactiveFormsModule, InputComponent, DialogFooterComponent, FormGetPipe]
})
export class TagFormComponent implements OnInit {
  public readonly headerText = input<string>("");

  public readonly tag = input<TagView>();

  public form: FormGroup = new FormGroup({});

  constructor(
    private formBuilder: FormBuilder,
    private matDialogRef: MatDialogRef<TagFormComponent>,
    private categoryService: TagService,
    private snackService: SnackbarService,
    private duplicateValidator: DuplicateValidator
  ) {}

  public ngOnInit(): void {
    this.initForm();
  }

  private initForm(): void {
    const name = this.tag()?.name ?? "";

    const nameValidator = this.duplicateValidator.isUnique("tag", 0, name);
    this.form = this.formBuilder.group({
      name: [name, Validators.required, nameValidator],
      description: [this.tag()?.description ?? ""],
    });
  }

  public submit(): void {
    const tag = this.tag();
    if (this.form.valid && tag) {
      const command: UpsertTagCommand = {
        name: this.form.value.name,
        description: this.form.value.description,
      };
      this.categoryService
        .updateTag (tag.id as number, command)
        .pipe(
          take(1),
          tap(() => {
            this.snackService.success("Tag updated successfully");
            this.matDialogRef.close(true);
          })
        )
        .subscribe();
    } else if (this.form.valid && !tag) {
      this.categoryService
        .createTag(this.form.value)
        .pipe(
          take(1),
          tap(() => {
            this.snackService.success("Tag created successfully");
            this.matDialogRef.close(true);
          })
        )
        .subscribe();
    }
  }

  public closeDialog(): void {
    this.matDialogRef.close(false);
  }
}
