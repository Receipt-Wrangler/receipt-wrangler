import 'package:material_ui/material_ui.dart';
import 'package:openapi/openapi.dart' as api;
import 'package:provider/provider.dart';
import 'package:receipt_wrangler_mobile/enums/form_state.dart';
import 'package:receipt_wrangler_mobile/models/context_model.dart';
import 'package:receipt_wrangler_mobile/models/tag_model.dart';
import 'package:receipt_wrangler_mobile/shared/functions/multi_select_bottom_sheet.dart';
import 'package:receipt_wrangler_mobile/shared/widgets/multi-select-field.dart';

class TagSelectField extends StatefulWidget {
  const TagSelectField({
    super.key,
    required this.label,
    required this.fieldName,
    required this.initialTags,
    required this.formState,
    required this.onTagsChanged,
    required this.groupId,
    this.required = false,
  });

  final String label;

  final String fieldName;

  /// The receipt's group. Options are sourced from the caller's per-group
  /// catalog for this group (grant-filtered on the backend), not the global
  /// admin-only list — otherwise non-admins would see an empty picker.
  final int groupId;

  final List<api.Tag> initialTags;

  final WranglerFormState formState;

  /// Fails validation while no tag is selected.
  final bool required;

  final Function(List<api.Tag>)? onTagsChanged;

  @override
  State<TagSelectField> createState() => _TagSelectField();
}

class _TagSelectField extends State<TagSelectField> {
  late final tagModel = Provider.of<TagModel>(context, listen: false);
  late final contextModel = Provider.of<ContextModel>(context, listen: false);

  void showTagMultiSelect() {
    showMultiselectBottomSheet(
        contextModel.resolveSheetContext(context),
        "Select Tags",
        "Select",
        tagModel.tagsForGroup(widget.groupId),
        widget.initialTags,
        (tag) => tag.name).then((value) {
      // A dismissed sheet returns null, which means "no change" -- an empty
      // list is the legitimate "everything removed" value.
      if (value != null) {
        var tags = List<api.Tag>.from(value.map((item) => item as api.Tag));

        handleTagsChanged(tags);
      }
    });
  }

  void handleTagsChanged(List<api.Tag> tags) {
    if (widget.onTagsChanged != null) {
      widget.onTagsChanged!(tags);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isView = widget.formState == WranglerFormState.view;

    return MultiSelectField<api.Tag>(
        name: widget.fieldName,
        label: widget.label,
        initialValue: widget.initialTags,
        itemDisplayName: (tag) => tag.name ?? "",
        itemName: "Tags",
        onTap: isView ? null : showTagMultiSelect,
        onRemove: isView ? null : handleTagsChanged,
        required: widget.required);
  }
}
