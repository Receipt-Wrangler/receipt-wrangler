import 'package:material_ui/material_ui.dart';
import 'package:openapi/openapi.dart' as api;
import 'package:receipt_wrangler_mobile/constants/custom_field_filter.dart';
import 'package:receipt_wrangler_mobile/receipts/widgets/compact_filter_sheet.dart';
import 'package:receipt_wrangler_mobile/theme/app_colors.dart';

/// Lets the user pick which custom fields to filter on, returning their ids in
/// the order picked -- or null when the sheet is dismissed.
///
/// [fields] is what is on offer: the catalog minus the fields the draft already
/// filters on. [remaining] is how many more conditions the API will accept.
Future<List<int>?> showCustomFieldPickerSheet(
  BuildContext context, {
  required List<api.CustomField> fields,
  required int remaining,
}) {
  return showCompactFilterSheet<List<int>>(
    context,
    builder: (_) => CustomFieldPicker(fields: fields, remaining: remaining),
  );
}

class CustomFieldPicker extends StatefulWidget {
  const CustomFieldPicker({
    super.key,
    required this.fields,
    required this.remaining,
  });

  final List<api.CustomField> fields;

  final int remaining;

  @override
  State<CustomFieldPicker> createState() => _CustomFieldPickerState();
}

class _CustomFieldPickerState extends State<CustomFieldPicker> {
  String _query = "";

  /// Null is "All".
  api.CustomFieldType? _type;

  /// Insertion-ordered, so the conditions are added in the order picked.
  final Set<int> _selected = {};

  late final List<api.CustomField> _sorted = List.of(widget.fields)
    ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

  /// Only the types on offer get a chip: a chip that can only ever empty the
  /// list is noise.
  late final List<api.CustomFieldType> _types = customFieldFilterTypeOrder
      .where((type) => widget.fields.any((field) => field.type == type))
      .toList();

  List<api.CustomField> get _visible {
    final query = _query.trim().toLowerCase();
    return _sorted
        .where((field) => _type == null || field.type == _type)
        .where((field) =>
            query.isEmpty || field.name.toLowerCase().contains(query))
        .toList();
  }

  bool get _atLimit => _selected.length >= widget.remaining;

  void _toggle(int id, bool selected) {
    // The rows only stop offering a tick once they rebuild, so two taps landing
    // in one frame could both get past the limit the rows check.
    if (selected && _atLimit) {
      return;
    }
    setState(() {
      if (selected) {
        _selected.add(id);
      } else {
        _selected.remove(id);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final visible = _visible;

    return CompactFilterSheetFrame(
      fillHeight: true,
      header: const FilterSheetHeader(
        title: "Add Custom Fields",
        subtitle: "Pick the fields you want to filter on.",
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: TextField(
              key: const ValueKey("custom-field-picker-search"),
              onChanged: (value) => setState(() => _query = value),
              decoration: const InputDecoration(
                hintText: "Search custom fields",
                prefixIcon: Icon(Icons.search),
              ),
            ),
          ),
          if (_types.length > 1) ...[
            const SizedBox(height: 12),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Row(
                children: [
                  _typeChip(null, "All"),
                  for (final type in _types)
                    _typeChip(type, customFieldTypeFilterLabel(type)),
                ],
              ),
            ),
          ],
          const SizedBox(height: 4),
          Padding(
            padding: const EdgeInsets.only(left: 20, right: 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    "${_selected.length} of ${widget.fields.length} selected",
                    key: const ValueKey("custom-field-picker-count"),
                    style: TextStyle(
                        fontSize: 13, color: colorScheme.onSurfaceVariant),
                  ),
                ),
                TextButton(
                  key: const ValueKey("custom-field-picker-clear"),
                  onPressed: _selected.isEmpty
                      ? null
                      : () => setState(_selected.clear),
                  style: TextButton.styleFrom(
                    foregroundColor: context.appColors.accentLink,
                  ),
                  child: const Text("Clear all"),
                ),
              ],
            ),
          ),
          Expanded(
            child: visible.isEmpty
                ? Padding(
                    key: const ValueKey("custom-field-picker-no-match"),
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      "No custom fields match “${_query.trim()}”",
                      textAlign: TextAlign.center,
                      style: TextStyle(color: colorScheme.onSurfaceVariant),
                    ),
                  )
                : ListView.builder(
                    itemCount: visible.length,
                    itemBuilder: (context, index) =>
                        _buildRow(context, visible[index]),
                  ),
          ),
        ],
      ),
      footer: FilledButton(
        key: const ValueKey("custom-field-picker-done"),
        onPressed: () => Navigator.of(context).pop(_selected.toList()),
        style: FilledButton.styleFrom(
          minimumSize: const Size.fromHeight(48),
          shape: const StadiumBorder(),
        ),
        child: const Text("Done"),
      ),
    );
  }

  Widget _typeChip(api.CustomFieldType? type, String label) {
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: FilterToggleChip(
        key: ValueKey("custom-field-picker-type-${type?.name ?? "all"}"),
        label: label,
        selected: _type == type,
        onSelected: (_) => setState(() => _type = type),
      ),
    );
  }

  Widget _buildRow(BuildContext context, api.CustomField field) {
    final colorScheme = Theme.of(context).colorScheme;
    final checked = _selected.contains(field.id);

    return CheckboxListTile(
      key: ValueKey("custom-field-picker-row-${field.id}"),
      value: checked,
      // The API takes at most `maxCustomFieldFilters` conditions; once the
      // picks would reach it, only un-picking stays possible.
      onChanged: !checked && _atLimit
          ? null
          : (value) => _toggle(field.id, value ?? false),
      controlAffinity: ListTileControlAffinity.leading,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12),
      title: Text(
        field.name,
        style: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w600,
          color: colorScheme.onSurface,
        ),
      ),
      subtitle: Text(
        customFieldTypeFilterLabel(field.type),
        style: TextStyle(fontSize: 13, color: colorScheme.onSurfaceVariant),
      ),
    );
  }
}
