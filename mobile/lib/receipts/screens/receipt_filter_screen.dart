import 'package:material_ui/material_ui.dart';
import 'package:openapi/openapi.dart' as api;
import 'package:provider/provider.dart';
import 'package:receipt_wrangler_mobile/constants/custom_field_filter.dart';
import 'package:receipt_wrangler_mobile/constants/receipt_filter_fields.dart';
import 'package:receipt_wrangler_mobile/models/custom_field_model.dart';
import 'package:receipt_wrangler_mobile/models/group_model.dart';
import 'package:receipt_wrangler_mobile/models/permissions_model.dart';
import 'package:receipt_wrangler_mobile/models/receipt-list-model.dart';
import 'package:receipt_wrangler_mobile/receipts/widgets/add_receipt_filter_sheet.dart';
import 'package:receipt_wrangler_mobile/receipts/widgets/custom_field_filter_editor.dart';
import 'package:receipt_wrangler_mobile/receipts/widgets/custom_field_filter_section.dart';
import 'package:receipt_wrangler_mobile/receipts/widgets/custom_field_picker_sheet.dart';
import 'package:receipt_wrangler_mobile/receipts/widgets/no_custom_fields_sheet.dart';
import 'package:receipt_wrangler_mobile/receipts/widgets/receipt_filter_condition_card.dart';
import 'package:receipt_wrangler_mobile/receipts/widgets/receipt_filter_condition_editor.dart';
import 'package:receipt_wrangler_mobile/shared/functions/permissions.dart';
import 'package:receipt_wrangler_mobile/shared/widgets/bottom_submit_button.dart';
import 'package:receipt_wrangler_mobile/shared/widgets/dashed_border.dart';
import 'package:receipt_wrangler_mobile/shared/widgets/screen_wrapper.dart';
import 'package:receipt_wrangler_mobile/utils/receipt_custom_field_filter.dart';
import 'package:receipt_wrangler_mobile/utils/receipt_filter.dart';
import 'package:receipt_wrangler_mobile/utils/receipt_filter_options.dart';

/// Opens the filter screen for the receipts list of [groupId].
///
/// A pushed route rather than a bottom sheet, for two reasons: it keeps the
/// modal stack at the depth the app already ships (editor -> picker, the same as
/// Quick Scan -> category picker), and a real Scaffold puts "Apply Filter" in
/// `bottomNavigationBar`, which reserves its space, instead of fighting
/// `Scaffold.bottomSheet`, which floats over the last card.
Future<void> showReceiptFilterScreen(BuildContext context, String groupId) {
  return Navigator.of(context).push(
    MaterialPageRoute(builder: (_) => ReceiptFilterScreen(groupId: groupId)),
  );
}

class ReceiptFilterScreen extends StatefulWidget {
  const ReceiptFilterScreen({super.key, required this.groupId});

  final String groupId;

  @override
  State<ReceiptFilterScreen> createState() => _ReceiptFilterScreen();
}

class _ReceiptFilterScreen extends State<ReceiptFilterScreen> {
  late final ReceiptListModel _receiptListModel =
      Provider.of<ReceiptListModel>(context, listen: false);

  late final GroupModel _groupModel =
      Provider.of<GroupModel>(context, listen: false);

  /// The conditions being edited.
  ///
  /// A copy of the applied filter, committed only by "Apply Filter" -- so
  /// backing out (the X, the system back gesture) discards rather than
  /// half-applying, and the list never refetches mid-edit.
  late Map<String, ReceiptFilterCondition> _draft =
      Map.of(_receiptListModel.filter);

  late final CustomFieldModel _customFieldModel =
      Provider.of<CustomFieldModel>(context, listen: false);

  /// Whether this user may filter on custom fields at all. Without
  /// `app.custom-fields.read` the section is not shown and the custom draft is
  /// never committed: the API would 403 the list.
  late final bool _canFilterCustomFields = canFilterReceiptsByCustomFields(
      Provider.of<PermissionsModel>(context, listen: false));

  /// The custom field conditions being edited, in the order they were added.
  /// Unlike the applied ones this may hold incomplete conditions -- a field just
  /// picked and not yet given a value -- which [_apply] drops.
  late Map<int, CustomFieldFilterCondition> _customDraft =
      Map.of(_receiptListModel.customFieldFilter);

  late CustomFieldCatalogStatus _catalogStatus =
      _customFieldModel.customFields.isEmpty
          ? CustomFieldCatalogStatus.loading
          : CustomFieldCatalogStatus.ready;

  List<api.CustomField> get _catalog => _customFieldModel.customFields;

  @override
  void initState() {
    super.initState();
    if (_canFilterCustomFields) {
      _loadCatalog();
    }
  }

  /// Fetches the catalog afresh on every open, so a field created or deleted on
  /// desktop since is reflected here.
  ///
  /// After a SUCCESSFUL load, conditions on fields that are gone (or changed
  /// type) are dropped -- from the draft, and from the applied filter, where
  /// they would otherwise match nothing and silently empty the list. A failed
  /// load leaves both alone: it reads as an empty catalog, which would drop
  /// every condition.
  Future<void> _loadCatalog() async {
    if (mounted && _catalogStatus == CustomFieldCatalogStatus.failed) {
      setState(() => _catalogStatus = CustomFieldCatalogStatus.loading);
    }

    await _customFieldModel.loadCustomFields();

    // The applied filter outlives this screen, so reconcile it even when the
    // user closed or applied before the catalog landed. Nothing else would:
    // the list only reloads the catalog for an id it does not hold, which
    // never catches a field that changed type.
    if (!_customFieldModel.loadFailed) {
      _receiptListModel.pruneCustomFieldFilter(_catalog);
    }

    if (!mounted) {
      return;
    }

    if (_customFieldModel.loadFailed) {
      setState(() => _catalogStatus = CustomFieldCatalogStatus.failed);
      return;
    }

    setState(() {
      _catalogStatus = CustomFieldCatalogStatus.ready;
      _customDraft = reconcileCustomFieldFilters(_customDraft, _catalog);
    });
  }

  /// The fields with a condition, in [receiptFilterFields] order rather than
  /// the order they happen to have been added in, so the screen looks the same
  /// however the user got there.
  List<ReceiptFilterField> get _activeFields => receiptFilterFields
      .where((field) => _draft.containsKey(field.key))
      .toList();

  bool get _showGroupField => isAllGroupId(_groupModel, widget.groupId);

  Future<void> _addCondition() async {
    final key = await showAddReceiptFilterSheet(
      context,
      usedKeys: _draft.keys.toSet(),
      showGroupField: _showGroupField,
    );

    if (key == null || !mounted) {
      return;
    }

    final field = receiptFilterFieldByKey(key);
    if (field != null) {
      await _editCondition(field);
    }
  }

  Future<void> _editCondition(ReceiptFilterField field) async {
    final result = await showReceiptFilterConditionEditor(
      context,
      field: field,
      groupId: widget.groupId,
      existing: _draft[field.key],
    );

    // A dismissed editor returns null, which means "leave the draft alone" --
    // distinct from Remove, which drops the condition.
    if (result == null || !mounted) {
      return;
    }

    setState(() {
      if (result.removed) {
        _draft.remove(field.key);
      } else if (result.condition != null) {
        _draft[field.key] = result.condition!;
      }
    });
  }

  void _removeCondition(ReceiptFilterField field) {
    setState(() => _draft.remove(field.key));
  }

  /// The catalog fields the draft does not filter on yet.
  List<api.CustomField> get _unusedCustomFields =>
      _catalog.where((field) => !_customDraft.containsKey(field.id)).toList();

  /// Picks one or more fields to filter on. A single pick goes straight to its
  /// editor; several are added as "Not set" rows to fill in one by one, since
  /// opening a run of editors back to back reads as the app taking over.
  Future<void> _addCustomFields() async {
    final ids = await showCustomFieldPickerSheet(
      context,
      fields: _unusedCustomFields,
      remaining: maxCustomFieldFilters - _customDraft.length,
    );

    if (ids == null || ids.isEmpty || !mounted) {
      return;
    }

    final fields = {for (final field in _catalog) field.id: field};
    setState(() {
      for (final id in ids) {
        final field = fields[id];
        if (field != null) {
          _customDraft[id] = newCustomFieldFilterCondition(field);
        }
      }
    });

    if (ids.length == 1) {
      await _editCustomField(ids.single);
    }
  }

  Future<void> _editCustomField(int customFieldId) async {
    final condition = _customDraft[customFieldId];
    final field = _catalog.where((field) => field.id == customFieldId);
    // A field the catalog does not list cannot be edited -- there is no type
    // or option list to edit it against. Its row can still be removed.
    if (condition == null || field.isEmpty) {
      return;
    }

    final result = await showCustomFieldFilterEditor(
      context,
      field: field.first,
      existing: condition,
    );

    // A dismissed editor leaves the row exactly as it was.
    if (result == null || !mounted) {
      return;
    }

    setState(() {
      if (result.removed) {
        _customDraft.remove(customFieldId);
      } else if (result.condition != null) {
        _customDraft[customFieldId] = result.condition!;
        // The catalog can reload while the editor is open (see _loadCatalog),
        // dropping this field. Only a successful load may drop a row.
        if (_catalogStatus == CustomFieldCatalogStatus.ready &&
            !_customFieldModel.loadFailed) {
          _customDraft = reconcileCustomFieldFilters(_customDraft, _catalog);
        }
      }
    });
  }

  void _removeCustomField(int customFieldId) {
    setState(() => _customDraft.remove(customFieldId));
  }

  bool get _hasDraft => _draft.isNotEmpty || _customDraft.isNotEmpty;

  void _reset() {
    setState(() {
      _draft = {};
      _customDraft = {};
    });
  }

  /// Commits both drafts in one write, so the list refetches once. Incomplete
  /// custom conditions are dropped by the model. Without the permission the
  /// custom conditions are left exactly as they were: never shown, never sent.
  void _apply() {
    _receiptListModel.setFilter(
      _draft,
      true,
      groupId: widget.groupId,
      customFields: _canFilterCustomFields ? _customDraft : null,
    );
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final activeFields = _activeFields;

    return ScreenWrapper(
      // A slate canvas is what makes the white condition cards read as raised
      // rather than as outlined boxes on the same sheet of paper.
      backgroundColor: Theme.of(context).colorScheme.surfaceDim,
      appBarWidget: AppBar(
        automaticallyImplyLeading: false,
        leading: IconButton(
          key: const ValueKey("receipt-filter-close"),
          icon: const Icon(Icons.close),
          tooltip: "Close",
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: const Text("Filter"),
        actions: [
          IconButton(
            key: const ValueKey("receipt-filter-reset"),
            icon: const Icon(Icons.restart_alt),
            tooltip: "Reset filter",
            onPressed: _hasDraft ? _reset : null,
          ),
        ],
      ),
      bottomNavigationBarWidget: BottomSubmitButton(
        key: const ValueKey("receipt-filter-apply"),
        buttonText: "Apply Filter",
        onPressed: _apply,
      ),
      bodyPadding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
      // ScreenWrapper hands its child straight to the body with no scrolling of
      // its own, and ten conditions overflow a phone.
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (activeFields.isEmpty && _customDraft.isEmpty)
              Padding(
                key: const ValueKey("receipt-filter-empty"),
                padding:
                    const EdgeInsets.symmetric(vertical: 36, horizontal: 16),
                child: Text("No conditions yet — everything is showing.",
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        color: Theme.of(context).colorScheme.onSurfaceVariant)),
              )
            else if (activeFields.isNotEmpty) ...[
              Padding(
                key: const ValueKey("receipt-filter-count"),
                padding: const EdgeInsets.fromLTRB(4, 2, 4, 10),
                child: Text(
                  activeFields.length == 1
                      ? "1 CONDITION"
                      : "${activeFields.length} CONDITIONS",
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.72,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              ...activeFields.map((field) => ReceiptFilterConditionCard(
                    key: ValueKey("receipt-filter-card-${field.key}"),
                    field: field,
                    condition: _draft[field.key]!,
                    onTap: () => _editCondition(field),
                    onRemove: () => _removeCondition(field),
                  )),
            ],
            const SizedBox(height: 2),
            _AddFilterButton(
              key: const ValueKey("receipt-filter-add"),
              onPressed: _addCondition,
            ),
            if (_canFilterCustomFields) ...[
              const SizedBox(height: 28),
              CustomFieldFilterSection(
                status: _catalogStatus,
                catalog: _catalog,
                conditions: _customDraft,
                onAdd: _unusedCustomFields.isEmpty ||
                        _customDraft.length >= maxCustomFieldFilters
                    ? null
                    : _addCustomFields,
                onEdit: _editCustomField,
                onRemove: _removeCustomField,
                onRetry: _loadCatalog,
                onShowNoFields: () => showNoCustomFieldsSheet(context),
              ),
            ],
            const SizedBox(height: 16),
          ],
        ),
      ),
    );
  }
}

/// The design's dashed "+ Add filter" placeholder.
class _AddFilterButton extends StatelessWidget {
  const _AddFilterButton({super.key, required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    // The app's normal blue, not the darker accent: `receipt_form.dart` colours
    // its add icons `colorScheme.primary` and M3 gives every text / outlined button
    // label `colorScheme.primary`, so this is the convention already in place.
    final colorScheme = Theme.of(context).colorScheme;
    final accent = colorScheme.primary;

    return SizedBox(
      height: 52,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(14),
          child: CustomPaint(
            painter: DashedBorderPainter(
              color: colorScheme.outline,
              radius: 14,
              strokeWidth: 1.5,
              dash: 6,
              gap: 4,
            ),
            child: Center(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.add, size: 20, color: accent),
                  const SizedBox(width: 8),
                  Text(
                    "Add filter",
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: accent,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
