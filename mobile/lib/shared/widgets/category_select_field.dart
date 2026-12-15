import 'package:material_ui/material_ui.dart';
import 'package:openapi/openapi.dart' as api;
import 'package:provider/provider.dart';
import 'package:receipt_wrangler_mobile/enums/form_state.dart';
import 'package:receipt_wrangler_mobile/models/category_model.dart';
import 'package:receipt_wrangler_mobile/models/context_model.dart';
import 'package:receipt_wrangler_mobile/shared/functions/multi_select_bottom_sheet.dart';
import 'package:receipt_wrangler_mobile/shared/widgets/multi-select-field.dart';

class CategorySelectField extends StatefulWidget {
  const CategorySelectField({
    super.key,
    required this.label,
    required this.fieldName,
    required this.initialCategories,
    required this.formState,
    required this.onCategoriesChanged,
    required this.groupId,
    this.required = false,
  });

  final String label;

  final String fieldName;

  /// The receipt's group. Options are sourced from the caller's per-group
  /// catalog for this group (grant-filtered on the backend), not the global
  /// admin-only list — otherwise non-admins would see an empty picker.
  final int groupId;

  final List<api.Category> initialCategories;

  final WranglerFormState formState;

  /// Fails validation while no category is selected.
  final bool required;

  final Function(List<api.Category>)? onCategoriesChanged;

  @override
  State<CategorySelectField> createState() => _CategorySelectField();
}

class _CategorySelectField extends State<CategorySelectField> {
  late final categoryModel = Provider.of<CategoryModel>(context, listen: false);
  late final contextModel = Provider.of<ContextModel>(context, listen: false);

  void showCategoryMultiSelect() {
    showMultiselectBottomSheet(
        contextModel.resolveSheetContext(context),
        "Select Categories",
        "Select",
        categoryModel.categoriesForGroup(widget.groupId),
        widget.initialCategories,
        (category) => category.name).then((value) {
      // A dismissed sheet returns null, which means "no change" -- an empty
      // list is the legitimate "everything removed" value.
      if (value != null) {
        var categories =
            List<api.Category>.from(value.map((item) => item as api.Category));

        handleCategoriesChanged(categories);
      }
    });
  }

  void handleCategoriesChanged(List<api.Category> categories) {
    if (widget.onCategoriesChanged != null) {
      widget.onCategoriesChanged!(categories);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isView = widget.formState == WranglerFormState.view;

    return MultiSelectField<api.Category>(
        name: widget.fieldName,
        label: widget.label,
        initialValue: widget.initialCategories,
        itemDisplayName: (category) => category.name ?? "",
        itemName: "Categories",
        onTap: isView ? null : showCategoryMultiSelect,
        onRemove: isView ? null : handleCategoriesChanged,
        required: widget.required);
  }
}
