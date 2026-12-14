import 'package:built_collection/built_collection.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_form_builder/flutter_form_builder.dart';
import 'package:form_builder_validators/form_builder_validators.dart';
import 'package:go_router/go_router.dart';
import 'package:openapi/openapi.dart' as api;
import 'package:provider/provider.dart';
import 'package:receipt_wrangler_mobile/enums/form_state.dart';
import 'package:receipt_wrangler_mobile/interfaces/form_item.dart';
import 'package:rxdart/rxdart.dart';

import '../../client/client.dart';
import '../../models/auth_model.dart';
import '../../models/custom_field_model.dart';
import '../../models/loading_model.dart';
import '../../models/permissions_model.dart';
import '../../models/receipt_model.dart';
import '../../shared/functions/custom_field_values.dart';
import '../../shared/functions/receipt_requirements.dart';
import '../../shared/functions/receipt_upload.dart';
import '../../shared/widgets/bottom_submit_button.dart';
import '../../utils/date.dart';
import '../../utils/forms.dart';
import '../../utils/receipts.dart';
import '../../utils/snackbar.dart';

class ReceiptBottomSheetBuilder {
  late final ReceiptModel receiptModel;

  late final BuildContext context;

  late final textBehaviorSubject = BehaviorSubject<String>();

  late final formState = getFormStateFromContext(context);

  ReceiptBottomSheetBuilder(BuildContext context, ReceiptModel receiptModel) {
    this.context = context;
    this.receiptModel = receiptModel;
  }

  Widget buildBottomSheet(GoRouterState state) {
    if (state.fullPath!.contains("images")) {
      return SizedBox.shrink();
    } else if (state.fullPath!.contains("comments")) {
      return buildCommentBottomBar(state.fullPath!);
    } else {
      return buildReceiptSubmitButton(state.fullPath!);
    }
  }

  Widget buildCommentBottomBar(String fullPath) {
    if (isEditingBasedOnFullPath(fullPath)) {
      return buildCommentBar();
    }

    return SizedBox.shrink();
  }

  Widget buildCommentBar() {
    var formKey = GlobalKey<FormBuilderState>();

    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        buildCommentTextField(context, formKey),
        StreamBuilder(
            stream: textBehaviorSubject.stream,
            builder: (context, snapshot) {
              return buildSubmitButton(formKey, snapshot.data);
            }),
      ],
    );
  }

  Widget buildCommentTextField(
      BuildContext context, GlobalKey<FormBuilderState> formKey) {
    return Expanded(
      child: FormBuilder(
          key: formKey,
          child: FormBuilderTextField(
            name: "comment",
            decoration: const InputDecoration(labelText: "Comment"),
            validator: FormBuilderValidators.required(),
            onChanged: (value) {
              textBehaviorSubject.add(value ?? "");
            },
          )),
    );
  }

  Widget buildSubmitButton(
      GlobalKey<FormBuilderState> formKey, String? comment) {
    var isValid = comment?.isNotEmpty;
    return IconButton(
        icon: Icon(
          Icons.send,
        ),
        onPressed: (isValid ?? false) ? () => submitComment(formKey) : null);
  }

  void submitComment(GlobalKey<FormBuilderState> formKey) async {
    var formState = getFormStateFromContext(context);
    if (formKey.currentState?.saveAndValidate() ?? false) {
      if (formState == WranglerFormState.edit) {
        submitCommentToApi(formKey);
      } else if (formState == WranglerFormState.add) {
        addCommentToModel(formKey);
      }
    }
  }

  void addCommentToModel(GlobalKey<FormBuilderState> formKey) {
    var commentText = formKey.currentState?.value['comment'];
    var userId =
        Provider.of<AuthModel>(context, listen: false).claims?.userId ?? 0;

    var comment = (api.CommentBuilder()
          ..id = 0
          ..comment = commentText
          ..receiptId = 0
          ..userId = userId
          ..createdAt = DateTime.now().toString())
        .build();

    var comments = [...receiptModel.comments];
    comments.add(comment);

    receiptModel.setComments(comments);
  }

  void submitCommentToApi(GlobalKey<FormBuilderState> formKey) {
    var comment = formKey.currentState?.value['comment'];
    var receiptId = int.parse(getReceiptId(context) ?? "0");

    var command = (api.UpsertCommentCommandBuilder()
          ..comment = comment
          ..receiptId = receiptId)
        .build();

    OpenApiClient.client
        .getCommentApi()
        .addComment(upsertCommentCommand: command)
        .then((value) {
      var comments = [...receiptModel.comments];
      comments.add(value.data as api.Comment);

      receiptModel.setComments(comments);
      textBehaviorSubject.add("");
      formKey.currentState?.reset();
    }).catchError((error) {
      print(error);
      handleApiError(context, error);
    });
  }

  List<api.UpsertCategoryCommand> buildUpsertCategoryCommand(
      Map<String, dynamic> form, String name) {
    var categories =
        List<api.Category>.from(form[name].map((item) => item as api.Category));

    return categories
        .map((category) => (api.UpsertCategoryCommandBuilder()
              ..id = category.id
              ..name = category.name ?? ""
              ..description = category.description ?? "")
            .build())
        .toList();
  }

  List<api.UpsertTagCommand> buildUpsertTagCommand(
      Map<String, dynamic> form, name) {
    // TODO: move these into shared funcs
    var tags = List<api.Tag>.from(form[name].map((item) => item as api.Tag));

    return tags
        .map((tag) => (api.UpsertTagCommandBuilder()
              ..id = tag.id
              ..name = tag.name ?? ""
              ..description = tag.description ?? "")
            .build())
        .toList();
  }

  List<api.UpsertItemCommand> buildUpsertItemCommand(
      Map<String, dynamic> form) {
    var items = Provider.of<ReceiptModel>(context, listen: false).items;
    List<api.UpsertItemCommand> upsertItems = [];

    for (var i = 0; i < items.length; i++) {
      var item = items[i];

      var itemName = FormItem.buildItemNameName(item);
      var amountName = FormItem.buildItemAmountName(item);
      var statusName = FormItem.buildItemStatusName(item);
      var categoryName = FormItem.buildItemCategoryName(item);
      var tagName = FormItem.buildItemTagName(item);

      var command = (api.UpsertItemCommandBuilder()
            ..amount = form[amountName]
            ..chargedToUserId = item.chargedToUserId
            ..name = form[itemName]
            ..receiptId = item?.receiptId ?? 0
            ..status = form[statusName]
            ..categories =
                ListBuilder(buildUpsertCategoryCommand(form, categoryName))
            ..tags = ListBuilder(buildUpsertTagCommand(form, tagName)))
          .build();

      upsertItems.add(command);
    }

    return upsertItems;
  }

  List<api.UpsertCommentCommand> buildCommentUpsertCommand() {
    var comments = Provider.of<ReceiptModel>(context, listen: false).comments;
    List<api.UpsertCommentCommand> upsertComments = [];

    for (var i = 0; i < comments.length; i++) {
      var comment = comments[i];

      var command = (api.UpsertCommentCommandBuilder()
            ..receiptId = comment.receiptId
            ..userId = comment.userId
            ..comment = comment.comment)
          .build();

      upsertComments.add(command);
    }

    return upsertComments;
  }

  List<api.UpsertCustomFieldValueCommand> buildCustomFieldValueUpsertCommand(
      Map<String, dynamic> form) {
    var customFieldModel = Provider.of<CustomFieldModel>(context, listen: false);

    return buildCustomFieldValueUpsertCommands(
      attachedValues: receiptModel.modifiedReceipt.customFields,
      customFields: customFieldModel.customFields,
      form: form,
      receiptId: receiptModel.receipt.id,
    );
  }

  api.UpsertReceiptCommand buildReceiptUpsertCommand() {
    var form = {...receiptModel.receiptFormKey.currentState!.value};

    var date = form["date"] as DateTime;
    form["date"] = formatDate(zuluDateFormat, date);

    var receiptToUpdate = (api.UpsertReceiptCommandBuilder()
      ..name = form["name"]
      ..date = form["date"]
      ..amount = form["amount"]
      ..status = form["status"]
      ..groupId = form["groupId"]
      ..paidByUserId = form["paidByUserId"]
      ..status = form["status"]);

    receiptToUpdate.categories =
        ListBuilder(buildUpsertCategoryCommand(form, "categories"));
    receiptToUpdate.tags = ListBuilder(buildUpsertTagCommand(form, "tags"));
    receiptToUpdate.receiptItems = ListBuilder(buildUpsertItemCommand(form));

    if (formState == WranglerFormState.add) {
      receiptToUpdate.comments = ListBuilder(buildCommentUpsertCommand());
    }

    // Add custom field values
    receiptToUpdate.customFields = ListBuilder(buildCustomFieldValueUpsertCommand(form));

    return receiptToUpdate.build();
  }

  Future<void> addReceipt(api.UpsertReceiptCommand receiptToAdd) async {
    // One atomic call carrying the comments (on the command) and the staged
    // images: a failure creates nothing, so there is no half-created receipt
    // to report — the error surfaces through the caller's catch and the form
    // stays put for a retry.
    final receipt = await createReceiptWithImages(
        receiptToAdd, receiptModel.imagesToUploadBehaviorSubject.value);

    showSuccessSnackbar(context, "Receipt added successfully");
    context.go("/receipts/${receipt.id}/view");
  }

  Future<void> updateReceipt(api.UpsertReceiptCommand receiptToUpdate) async {
    var receipt = receiptModel.receipt;
    var updatedReceiptResponse = await OpenApiClient.client
        .getReceiptApi()
        .updateReceipt(
            receiptId: receipt.id, upsertReceiptCommand: receiptToUpdate);
    showSuccessSnackbar(context, "Receipt updated successfully");

    receiptModel.setReceipt(updatedReceiptResponse.data as api.Receipt, true);
    context.go("/receipts/${receipt.id}/view");
  }

  String? _missingRequirementsMessage(Object? groupId) {
    if (groupId is! int) {
      return null;
    }
    final requirements = Provider.of<PermissionsModel>(context, listen: false)
        .receiptRequirements(groupId);
    return receiptSubmitRequirementsMessage(
      requirements,
      receiptModel: receiptModel,
      formState: formState,
    );
  }

  Widget buildReceiptSubmitButton(String fullPath) {
    if (isEditingBasedOnFullPath(fullPath)) {
      return BottomSubmitButton(
        onPressed: () async {
          final loadingModel =
              Provider.of<LoadingModel>(context, listen: false);
          // Synchronous re-entrancy guard. BottomSubmitButton's
          // Consumer<LoadingModel> only swaps onPressed to null on
          // the FRAME AFTER notifyListeners, so a rapid double-tap
          // can race past the disabled state -- both taps fire
          // onPressed and we get duplicate POSTs. Reading isLoading
          // here closes that window: the first tap sets it true
          // synchronously, the second tap reads true and returns.
          if (loadingModel.isLoading) {
            return;
          }
          // Defensive null check: the form key reference is now stable
          // (receipt_form.dart's `formKey` getter reads from the model
          // every build), but a future regression that detaches the
          // FormBuilder from the model's current key would surface here
          // as a null currentState. Short-circuit to a no-op tap rather
          // than crashing with "Null check operator used on a null value".
          // Note: local name is `state` to avoid shadowing the outer
          // `formState` field (WranglerFormState) used inside this closure.
          final state = receiptModel.receiptFormKey.currentState;
          if (state == null || !state.saveAndValidate()) {
            return;
          }
          // The group role's required fields, judged against the group the
          // receipt is being saved INTO (a move is checked against the
          // destination, as the server does). The server enforces this
          // either way; checking here saves a round trip and names the fix.
          final requirementsMessage =
              _missingRequirementsMessage(state.value["groupId"]);
          if (requirementsMessage != null) {
            showErrorSnackbar(context, requirementsMessage);
            return;
          }
          // The Consumer rebuild + spinner is still useful UX -- it
          // shows in-flight state to the user. The finally always
          // runs (even on API throw) so the button re-enables for
          // retry.
          loadingModel.setIsLoading(true);
          try {
            final receiptToUpdate = buildReceiptUpsertCommand();
            if (formState == WranglerFormState.add) {
              await addReceipt(receiptToUpdate);
            } else if (formState == WranglerFormState.edit) {
              await updateReceipt(receiptToUpdate);
            }
          } catch (e) {
            handleApiError(context, e);
            print(e);
          } finally {
            loadingModel.setIsLoading(false);
          }
        },
      );
    }

    return SizedBox.shrink();
  }
}
