import { Component, OnInit, Signal, computed, input, output, signal, ChangeDetectionStrategy } from "@angular/core";
import { FormArray, FormBuilder, FormControl, FormGroup, Validators, } from "@angular/forms";
import { Store } from "@ngxs/store";
import { take, tap } from "rxjs";
import { FormMode } from "src/enums/form-mode.enum";
import { Comment, CommentService, Permission } from "../../open-api";
import { SnackbarService } from "../../services";
import { AuthState } from "../../store";
import { CardComponent } from "../../shared-ui/card/card.component";
import { TextareaComponent } from "../../textarea/textarea/textarea.component";
import { NgTemplateOutlet, NgClass } from "@angular/common";
import { AvatarComponent } from "../../avatar/avatar/avatar.component";
import { DeleteButtonComponent } from "../../shared-ui/delete-button/delete-button.component";
import { ButtonComponent } from "../../button/button/button.component";
import { AppDatePipe } from "../../pipes/app-date.pipe";
import { UserPipe } from "../../pipes/user.pipe";

@Component({
    selector: "app-receipt-comments",
    templateUrl: "./receipt-comments.component.html",
    styleUrls: ["./receipt-comments.component.scss"],
    changeDetection: ChangeDetectionStrategy.Eager,
    imports: [CardComponent, TextareaComponent, NgTemplateOutlet, NgClass, AvatarComponent, DeleteButtonComponent, ButtonComponent, AppDatePipe, UserPipe]
})
export class ReceiptCommentsComponent implements OnInit {
  loggedInUserId = this.store.selectSignal(AuthState.userId);
  public readonly comments = input<Comment[]>([]);
  public internalComments = signal<Comment[]>([]);
  public readonly mode = input.required<FormMode>();
  public readonly receiptId = input<number>();
  public readonly groupId = input<number>();
  public readonly commentsUpdated = output<FormArray>();
  // Set by the receipt form when the caller's group role requires a comment:
  // in edit mode the last saved comment then offers no delete (the server
  // refuses it anyway). Add-mode comments are unsaved, so they stay deletable.
  public readonly preventDeletingLastComment = input<boolean>(false);

  // commentsArray is not reactive, so its length is mirrored into a signal on
  // every mutation - the receipt form reads it for its required-comment check.
  private readonly commentCountSignal = signal(0);
  public readonly commentCount = this.commentCountSignal.asReadonly();

  public readonly isLastCommentLocked = computed(
    () =>
      this.preventDeletingLastComment() &&
      this.mode() === FormMode.edit &&
      this.commentCount() <= 1
  );

  public canCreateComments!: Signal<boolean>;

  public canDeleteComments!: Signal<boolean>;

  public formMode = FormMode;

  public commentsArray: FormArray<FormGroup> = new FormArray<FormGroup>([]);

  public newCommentFormControl: FormControl = new FormControl("");


  constructor(
    private formBuilder: FormBuilder,
    private store: Store,
    private commentService: CommentService,
    private snackbarService: SnackbarService
  ) {}

  public ngOnInit(): void {
    this.internalComments.set(this.comments());
    this.setCommentPermissions();
    this.initForm();
  }

  private setCommentPermissions(): void {
    const groupId = this.groupId() ?? 0;
    this.canCreateComments = this.store.selectSignal(
      AuthState.hasGroupPermission(groupId, Permission.GroupCommentsCreate)
    );
    this.canDeleteComments = this.store.selectSignal(
      AuthState.hasGroupPermission(groupId, Permission.GroupCommentsDelete)
    );
  }

  private initForm(): void {
    this.internalComments().forEach((c) => {
      this.commentsArray.push(this.buildCommentFormGroup(c));
    });
    this.syncCommentCount();
  }

  private syncCommentCount(): void {
    this.commentCountSignal.set(this.commentsArray.length);
  }

  private buildCommentFormGroup(comment?: Comment): FormGroup {
    return this.formBuilder.group({
      comment: [comment?.comment ?? "", Validators.required],
      userId: [
        comment?.userId ??
        Number.parseInt(this.store.selectSnapshot(AuthState.userId)),
      ],
      receiptId: [comment?.receiptId ?? this.receiptId()],
    });
  }

  public addComment(): void {
    const isValid = this.newCommentFormControl.valid && this.newCommentFormControl.value.trim() !== "";
    const newComment = {
      comment: this.newCommentFormControl.value,
      userId: Number.parseInt(this.store.selectSnapshot(AuthState.userId)),
      receiptId: this.receiptId(),
    } as any;

    const mode = this.mode();
    if (isValid && mode === FormMode.add) {
      this.commentsArray.push(this.buildCommentFormGroup(newComment));
      this.syncCommentCount();
      this.newCommentFormControl.reset();
      this.commentsUpdated.emit(this.commentsArray);
    } else if (isValid && mode === FormMode.edit) {
      this.commentService
        .addComment(newComment)
        .pipe(
          take(1),
          tap((comment: Comment) => {
            this.internalComments.update(comments => [...comments, comment]);
            this.commentsArray.push(this.buildCommentFormGroup(newComment));
            this.syncCommentCount();
            this.snackbarService.success("Comment successfully added");
            this.newCommentFormControl.reset();
          })
        )
        .subscribe();
    }
  }

  // Ingests comments produced by magic fill. Mirrors addComment's per-mode
  // handling: in add mode the comments ride the receipt-create submit (collect
  // in the array + emit so the parent form picks them up), while in edit mode
  // comments are individual resources the receipt-update submit ignores, so each
  // is POSTed via CommentService just like a manually added edit-mode comment.
  public addMagicFilledComments(comments: Comment[]): void {
    const magicComments = comments ?? [];
    if (magicComments.length === 0) {
      return;
    }

    const mode = this.mode();
    if (mode === FormMode.add) {
      magicComments.forEach((comment) => {
        this.commentsArray.push(this.buildCommentFormGroup(comment));
      });
      this.syncCommentCount();
      this.commentsUpdated.emit(this.commentsArray);
    } else if (mode === FormMode.edit) {
      magicComments.forEach((comment) => {
        const newComment = {
          comment: comment.comment,
          userId: Number.parseInt(this.store.selectSnapshot(AuthState.userId)),
          receiptId: this.receiptId(),
        } as any;

        this.commentService
          .addComment(newComment)
          .pipe(
            take(1),
            tap((createdComment: Comment) => {
              this.internalComments.update((existing) => [...existing, createdComment]);
              this.commentsArray.push(this.buildCommentFormGroup(newComment));
              this.syncCommentCount();
            })
          )
          .subscribe();
      });
    }
  }

  public deleteComment(index: number): void {
    switch (this.mode()) {
      case FormMode.edit:
      case FormMode.view:
        const comment = this.internalComments()[index];
        let commentIdToDelete = comment.id;

        this.commentService
          .deleteComment(commentIdToDelete)
          .pipe(
            take(1),
            tap(() => {
              this.commentsArray.removeAt(index);
              this.syncCommentCount();
              this.internalComments.set(this.internalComments().filter(
                (c) => c.id !== comment.id
              ));
              this.snackbarService.success("Comment successfully deleted");
            })
          )
          .subscribe();
        break;

      case FormMode.add:
        this.commentsArray.removeAt(index);
        this.syncCommentCount();
        break;
    }
  }
}
