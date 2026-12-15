import 'package:material_ui/material_ui.dart';
import 'package:flutter_form_builder/flutter_form_builder.dart';
import 'package:openapi/openapi.dart' as api;
import 'package:receipt_wrangler_mobile/constants/custom_field_filter.dart';
import 'package:receipt_wrangler_mobile/constants/receipt_filter_fields.dart';
import 'package:receipt_wrangler_mobile/enums/form_state.dart';
import 'package:receipt_wrangler_mobile/receipts/widgets/compact_filter_sheet.dart';
import 'package:receipt_wrangler_mobile/receipts/widgets/filter_editor_parts.dart';
import 'package:receipt_wrangler_mobile/shared/widgets/amount_field.dart';
import 'package:receipt_wrangler_mobile/theme/app_colors.dart';
import 'package:receipt_wrangler_mobile/utils/date.dart';
import 'package:receipt_wrangler_mobile/utils/receipt_custom_field_filter.dart';
import 'package:receipt_wrangler_mobile/utils/receipt_filter_labels.dart';

/// What the custom field editor hands back: apply this condition, or remove the
/// field's row. A dismissal returns null, which leaves the draft alone.
class CustomFieldFilterEditorResult {
  const CustomFieldFilterEditorResult.applied(
      CustomFieldFilterCondition this.condition)
      : removed = false;

  const CustomFieldFilterEditorResult.removed()
      : condition = null,
        removed = true;

  final CustomFieldFilterCondition? condition;

  final bool removed;
}

/// Opens the editor for [field]'s condition, seeded from [existing].
Future<CustomFieldFilterEditorResult?> showCustomFieldFilterEditor(
  BuildContext context, {
  required api.CustomField field,
  required CustomFieldFilterCondition existing,
}) {
  return showCompactFilterSheet<CustomFieldFilterEditorResult>(
    context,
    builder: (_) => CustomFieldFilterEditor(field: field, existing: existing),
  );
}

/// One custom field's condition: the operation chips, a value input per type,
/// a plain-language summary of what will be applied, and Remove / Apply.
class CustomFieldFilterEditor extends StatefulWidget {
  const CustomFieldFilterEditor({
    super.key,
    required this.field,
    required this.existing,
  });

  final api.CustomField field;

  final CustomFieldFilterCondition existing;

  @override
  State<CustomFieldFilterEditor> createState() =>
      _CustomFieldFilterEditorState();
}

class _CustomFieldFilterEditorState extends State<CustomFieldFilterEditor> {
  final _formKey = GlobalKey<FormBuilderState>();

  late CustomFieldFilterCondition _condition = widget.existing;

  late final TextEditingController _textController = TextEditingController(
      text: widget.existing.value is String
          ? widget.existing.value as String
          : "");

  String _optionQuery = "";

  api.CustomFieldType get _type => widget.field.type;

  List<api.FilterOperation> get _operations =>
      customFieldFilterOperations(_type);

  bool get _complete => isCustomFieldFilterConditionComplete(_condition);

  @override
  void dispose() {
    _textController.dispose();
    super.dispose();
  }

  void _pickOperation(api.FilterOperation operation) {
    final value =
        defaultCustomFieldFilterValue(_type, operation, _condition.value);

    setState(() {
      _condition = _condition.copyWith(
        operation: operation,
        value: value,
        clearValue: value == null,
      );
    });
  }

  void _setValue(Object? value) {
    setState(() {
      _condition = _condition.copyWith(value: value, clearValue: value == null);
    });
  }

  /// Re-reads the amount inputs whenever the form reports a change. Only the
  /// keys the current operation renders are read. The form runs with
  /// `clearValueOnUnregister: true`, so an input the previous operation hid
  /// cannot hand its old amount back when the same key is shown again.
  void _syncAmounts() {
    final state = _formKey.currentState;
    if (state == null || _type != api.CustomFieldType.CURRENCY) {
      return;
    }

    if (_condition.operation == api.FilterOperation.BETWEEN) {
      final start = readFilterAmount(state, _startKey);
      final end = readFilterAmount(state, _endKey);
      _setValue(start == null || end == null ? null : [start, end]);
      return;
    }

    _setValue(readFilterAmount(state, _valueKey));
  }

  void _apply() {
    if (!_complete) {
      return;
    }
    Navigator.of(context).pop(CustomFieldFilterEditorResult.applied(_condition));
  }

  void _remove() {
    Navigator.of(context).pop(const CustomFieldFilterEditorResult.removed());
  }

  String get _subtitle {
    final label = _type == api.CustomFieldType.BOOLEAN
        ? "Yes/No"
        : customFieldTypeFilterLabel(_type);
    if (_type == api.CustomFieldType.SELECT) {
      final count = widget.field.options?.length ?? 0;
      return "Select field · $count ${count == 1 ? "option" : "options"}";
    }
    return "$label field";
  }

  @override
  Widget build(BuildContext context) {
    return CompactFilterSheetFrame(
      header: FilterSheetHeader(
        icon: customFieldFilterIcon(_type),
        title: widget.field.name,
        subtitle: _subtitle,
      ),
      body: FormBuilder(
        key: _formKey,
        // Without this a re-registered input takes back its old raw value
        // while its new controller shows blank: BETWEEN 20-150, then Equals,
        // then BETWEEN again with only Start filled would apply 150 as End.
        clearValueOnUnregister: true,
        onChanged: _syncAmounts,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ..._buildOperationSection(),
            _buildValueInput(),
            const SizedBox(height: 20),
            _buildSummary(),
          ],
        ),
      ),
      footer: _buildActions(),
    );
  }

  /// Hidden for a type with one operation (Select, Yes/No): there is nothing to
  /// choose, and the summary below already says what the condition means.
  List<Widget> _buildOperationSection() {
    if (_operations.length < 2) {
      return const [];
    }

    return [
      Text("Operation",
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          )),
      const SizedBox(height: 8),
      Wrap(
        spacing: 6,
        runSpacing: 6,
        children: _operations
            .map((operation) => FilterToggleChip(
                  key: ValueKey(
                      "custom-field-filter-operation-${operation.name}"),
                  label: filterOperationLabels[operation] ?? operation.name,
                  selected: _condition.operation == operation,
                  onSelected: (_) => _pickOperation(operation),
                ))
            .toList(),
      ),
      const SizedBox(height: 20),
    ];
  }

  Widget _buildValueInput() {
    switch (_type) {
      case api.CustomFieldType.TEXT:
        return _buildTextInput();
      case api.CustomFieldType.SELECT:
        return _buildSelectInput();
      case api.CustomFieldType.CURRENCY:
        return _buildAmountInput();
      case api.CustomFieldType.DATE:
        return _buildDateInput();
      case api.CustomFieldType.BOOLEAN:
        return _buildBooleanInput();
    }
    return const SizedBox.shrink();
  }

  Widget _buildTextInput() {
    final text = _textController.text;
    final tooLong = text.runes.length > customFieldTextFilterMaxLength;

    return TextField(
      key: const ValueKey("custom-field-filter-text"),
      controller: _textController,
      onChanged: _setValue,
      decoration: InputDecoration(
        labelText: "Text",
        errorText: tooLong
            ? "At most $customFieldTextFilterMaxLength characters"
            : null,
      ),
    );
  }

  Widget _buildAmountInput() {
    final value = _condition.value;

    if (_condition.operation == api.FilterOperation.BETWEEN) {
      final pair = value is List && value.length == 2 ? value : null;

      return Row(
        children: [
          Expanded(
            child: AmountField(
              key: const ValueKey("custom-field-filter-amount-start"),
              label: "Start",
              fieldName: _startKey,
              initialAmount: filterAmountText(pair?[0]),
              formState: WranglerFormState.edit,
              validator: _noValidation,
            ),
          ),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 10),
            child: Text("and"),
          ),
          Expanded(
            child: AmountField(
              key: const ValueKey("custom-field-filter-amount-end"),
              label: "End",
              fieldName: _endKey,
              initialAmount: filterAmountText(pair?[1]),
              formState: WranglerFormState.edit,
              validator: _noValidation,
            ),
          ),
        ],
      );
    }

    return AmountField(
      // Keyed by the operation so switching between single-value operations
      // reseeds from the condition rather than keeping a stale controller.
      key: ValueKey("custom-field-filter-amount-${_condition.operation.name}"),
      label: "Amount",
      fieldName: _valueKey,
      initialAmount: filterAmountText(value),
      formState: WranglerFormState.edit,
      validator: _noValidation,
    );
  }

  Widget _buildDateInput() {
    if (_condition.operation == api.FilterOperation.WITHIN_CURRENT_MONTH) {
      return const Text(
        "This month, from the 1st through today. The server sets the range.",
        key: ValueKey("custom-field-filter-within-current-month-note"),
      );
    }

    final between = _condition.operation == api.FilterOperation.BETWEEN;
    final label =
        customFieldFilterValueLabel(_condition, widget.field);

    return FilterTapField(
      fieldKey: ValueKey(between
          ? "custom-field-filter-date-range"
          : "custom-field-filter-date"),
      label: between ? "Dates" : "Date",
      text: label,
      onTap: between ? _pickDateRange : _pickDate,
    );
  }

  Future<void> _pickDate() async {
    final value = _condition.value;
    final picked = await showDatePicker(
      context: context,
      initialDate: value is DateTime ? value : startOfDay(DateTime.now()),
      firstDate: filterFirstSelectableDate,
      lastDate: filterLastSelectableDate,
    );

    if (!mounted || picked == null) {
      return;
    }
    _setValue(picked);
  }

  Future<void> _pickDateRange() async {
    final value = _condition.value;
    final existing = value is List && value.length == 2
        ? DateTimeRange(
            start: value[0] as DateTime, end: value[1] as DateTime)
        : null;

    final picked = await showDateRangePicker(
      context: context,
      initialDateRange: existing,
      firstDate: filterFirstSelectableDate,
      lastDate: filterLastSelectableDate,
    );

    if (!mounted || picked == null) {
      return;
    }
    _setValue([picked.start, picked.end]);
  }

  Widget _buildSelectInput() {
    final colorScheme = Theme.of(context).colorScheme;
    final options = widget.field.options?.toList() ?? const [];
    final selected =
        _condition.value is List ? (_condition.value as List).cast<int>() : <int>[];
    final query = _optionQuery.trim().toLowerCase();
    final visible = options
        .where((option) =>
            query.isEmpty ||
            (option.value ?? "").toLowerCase().contains(query))
        .toList();

    // Reads the live selection, not the list captured at build: two taps in
    // one frame both run before a rebuild, and the second would otherwise
    // drop the first.
    void toggle(int id, bool on) {
      final current = _condition.value;
      final next =
          current is List ? List<int>.from(current.cast<int>()) : <int>[];
      if (on) {
        if (next.contains(id)) {
          return;
        }
        next.add(id);
      } else {
        next.remove(id);
      }
      _setValue(next);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // A search only once there are enough options to need one.
        if (options.length > _optionSearchThreshold) ...[
          TextField(
            key: const ValueKey("custom-field-filter-option-search"),
            onChanged: (value) => setState(() => _optionQuery = value),
            decoration: const InputDecoration(
              hintText: "Search options",
              prefixIcon: Icon(Icons.search),
            ),
          ),
          const SizedBox(height: 16),
        ],
        Text(
          "Matches any selected option",
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 8),
        if (visible.isEmpty)
          Padding(
            key: const ValueKey("custom-field-filter-option-no-match"),
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(
              options.isEmpty
                  ? "This field has no options."
                  : "No options match “${_optionQuery.trim()}”",
              style: TextStyle(color: colorScheme.onSurfaceVariant),
            ),
          )
        else
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: visible
                .map((option) => FilterToggleChip(
                      key: ValueKey("custom-field-filter-option-${option.id}"),
                      label: option.value ?? "${option.id}",
                      selected: selected.contains(option.id),
                      onSelected: (on) => toggle(option.id, on),
                    ))
                .toList(),
          ),
      ],
    );
  }

  Widget _buildBooleanInput() {
    final value = _condition.value;

    return Wrap(
      spacing: 6,
      children: [
        FilterToggleChip(
          key: const ValueKey("custom-field-filter-boolean-yes"),
          label: "Yes",
          selected: value == true,
          onSelected: (_) => _setValue(true),
        ),
        FilterToggleChip(
          key: const ValueKey("custom-field-filter-boolean-no"),
          label: "No",
          selected: value == false,
          onSelected: (_) => _setValue(false),
        ),
      ],
    );
  }

  Widget _buildSummary() {
    final colorScheme = Theme.of(context).colorScheme;

    return Container(
      key: const ValueKey("custom-field-filter-sentence"),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        customFieldFilterSentence(widget.field, _condition),
        style: TextStyle(fontSize: 14, color: colorScheme.onSurface),
      ),
    );
  }

  Widget _buildActions() {
    final colorScheme = Theme.of(context).colorScheme;

    return Row(
      children: [
        TextButton(
          key: const ValueKey("custom-field-filter-remove"),
          onPressed: _remove,
          style: TextButton.styleFrom(foregroundColor: colorScheme.error),
          child: const Text("Remove Filter"),
        ),
        const Spacer(),
        FilledButton(
          key: const ValueKey("custom-field-filter-apply"),
          onPressed: _complete ? _apply : null,
          style: FilledButton.styleFrom(
            minimumSize: const Size(132, 48),
            shape: const StadiumBorder(),
            disabledBackgroundColor: context.appColors.disabledFill,
            disabledForegroundColor: context.appColors.onDisabledFill,
          ),
          child: const Text("Apply"),
        ),
      ],
    );
  }

  static String? _noValidation(String? _) => null;

  static const _optionSearchThreshold = 6;
  static const _valueKey = "value";
  static const _startKey = "valueStart";
  static const _endKey = "valueEnd";
}
