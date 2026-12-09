import 'package:openapi/openapi.dart' as api;
import 'package:receipt_wrangler_mobile/constants/receipt_filter_fields.dart';
import 'package:receipt_wrangler_mobile/utils/date.dart';
import 'package:receipt_wrangler_mobile/utils/receipt_custom_field_filter.dart';
import 'package:receipt_wrangler_mobile/utils/receipt_filter.dart';

/// How applied filter conditions read: the receipts list's chips, the Custom
/// Fields rows on the filter screen, and the custom field editor's sentence.

/// One removable chip on the receipts list. [key] is the built-in field key, or
/// [customFieldFilterChipKey] for a custom field.
typedef ReceiptFilterChip = ({String key, String label});

/// Desktop's en dash, spaced, between the two ends of a range.
const _rangeSeparator = " – ";

const _customChipKeyPrefix = "custom_";

/// The chip key for a custom field's condition -- the same `custom_<id>` key
/// desktop uses, so the two clients name a condition alike.
String customFieldFilterChipKey(int customFieldId) =>
    "$_customChipKeyPrefix$customFieldId";

/// The custom field id a chip [key] names, or null for a built-in field key.
int? customFieldIdFromChipKey(String key) {
  if (!key.startsWith(_customChipKeyPrefix)) {
    return null;
  }
  return int.tryParse(key.substring(_customChipKeyPrefix.length));
}

String _operationPhrase(api.FilterOperation operation) =>
    (filterOperationLabels[operation] ?? operation.name).toLowerCase();

/// One chip per built-in condition that actually narrows the list, labelled the
/// way desktop's `filter-chips.ts` labels them: `"<Field> <operation> <value>"`,
/// in field-table order. `WITHIN_CURRENT_MONTH` ends after the operation.
///
/// The quick date control's condition is chipped too, as on desktop: the chip
/// is the only place that names which date column the month applies to.
List<ReceiptFilterChip> buildReceiptFilterChips(
    Map<String, ReceiptFilterCondition> filter) {
  return [
    for (final field in receiptFilterFields)
      if (filter[field.key] != null &&
          isReceiptFilterConditionValid(field, filter[field.key]!))
        (
          key: field.key,
          label: _chipLabel(
            field.label,
            filter[field.key]!.operation,
            filter[field.key]!.operation ==
                    api.FilterOperation.WITHIN_CURRENT_MONTH
                ? null
                : receiptFilterValueLabel(field, filter[field.key]!,
                    rangeSeparator: _rangeSeparator),
          ),
        ),
  ];
}

/// One chip per custom field condition, in the order they were added.
///
/// A field the [catalog] does not list reads "Custom field <id>" rather than
/// vanishing: a condition with no chip is one the user can neither see nor
/// clear.
List<ReceiptFilterChip> buildCustomFieldFilterChips(
  Map<int, CustomFieldFilterCondition> conditions,
  Iterable<api.CustomField> catalog,
) {
  final fields = {for (final field in catalog) field.id: field};

  return [
    for (final condition in conditions.values)
      if (isCustomFieldFilterConditionComplete(condition))
        (
          key: customFieldFilterChipKey(condition.customFieldId),
          label: _chipLabel(
            fields[condition.customFieldId]?.name ??
                "Custom field ${condition.customFieldId}",
            condition.operation,
            condition.operation == api.FilterOperation.WITHIN_CURRENT_MONTH
                ? null
                : customFieldFilterValueLabel(
                    condition, fields[condition.customFieldId]),
          ),
        ),
  ];
}

String _chipLabel(String name, api.FilterOperation operation, String? value) {
  final head = "$name ${_operationPhrase(operation)}";
  return value == null ? head : "$head $value";
}

/// [condition]'s value as it reads on a chip: amounts in the install's
/// currency, dates as `MM/dd/yyyy`, options by name (falling back to the raw
/// id), Yes/No, and ranges joined by an en dash.
String customFieldFilterValueLabel(
  CustomFieldFilterCondition condition,
  api.CustomField? field,
) {
  final value = condition.value;

  switch (condition.type) {
    case api.CustomFieldType.TEXT:
      return value is String ? value : "";
    case api.CustomFieldType.SELECT:
      return customFieldFilterOptionNames(value, field).join(", ");
    case api.CustomFieldType.CURRENCY:
      return _range(value, (amount) => formatFilterAmount(amount as double),
          isItem: (item) => item is double);
    case api.CustomFieldType.DATE:
      return _range(value,
          (date) => formatDate(defaultDateFormat, date as DateTime),
          isItem: (item) => item is DateTime);
    case api.CustomFieldType.BOOLEAN:
      return value == true ? "Yes" : "No";
  }
  return "";
}

String _range(
  Object? value,
  String Function(Object item) format, {
  required bool Function(Object? item) isItem,
}) {
  if (value is List && value.length == 2 && value.every(isItem)) {
    return "${format(value[0] as Object)}$_rangeSeparator"
        "${format(value[1] as Object)}";
  }
  return isItem(value) ? format(value as Object) : "";
}

/// The option names a SELECT condition's ids stand for, in the order picked.
/// An id the field no longer lists reads as the id itself, as on desktop.
List<String> customFieldFilterOptionNames(
    Object? value, api.CustomField? field) {
  if (value is! List) {
    return const [];
  }
  final names = {
    for (final option in field?.options ?? const <api.CustomFieldOption>[])
      option.id: option.value ?? "",
  };
  return value
      .whereType<int>()
      .map((id) => names[id] ?? "$id")
      .toList();
}

/// "A", "A or B", "A, B or C".
String _orList(List<String> items) {
  if (items.length <= 1) {
    return items.join();
  }
  return "${items.sublist(0, items.length - 1).join(", ")} or ${items.last}";
}

/// The accent line under a Custom Fields row on the filter screen, or null when
/// the condition is not yet complete (the row then reads "Not set").
///
/// Friendlier than a chip, since it sits under the field's own name:
/// `Contains “ACME-”`, `Travel, Meals`, `Between $20.00 and $150.00`,
/// `After 11/01/2026`, `No`.
String? customFieldFilterRowSummary(
  CustomFieldFilterCondition condition,
  api.CustomField? field,
) {
  if (!isCustomFieldFilterConditionComplete(condition)) {
    return null;
  }

  final value = condition.value;
  final operation = condition.operation;

  switch (condition.type) {
    case api.CustomFieldType.TEXT:
      return "${filterOperationLabels[operation]} “$value”";

    case api.CustomFieldType.SELECT:
      return customFieldFilterOptionNames(value, field).join(", ");

    case api.CustomFieldType.CURRENCY:
      if (operation == api.FilterOperation.BETWEEN) {
        final pair = value as List;
        return "Between ${formatFilterAmount(pair[0] as double)} and "
            "${formatFilterAmount(pair[1] as double)}";
      }
      return "${filterOperationLabels[operation]} "
          "${formatFilterAmount(value as double)}";

    case api.CustomFieldType.DATE:
      String day(Object date) => formatDate(defaultDateFormat, date as DateTime);
      switch (operation) {
        case api.FilterOperation.WITHIN_CURRENT_MONTH:
          return "This month, through today";
        case api.FilterOperation.BETWEEN:
          final pair = value as List;
          return "Between ${day(pair[0] as Object)} and ${day(pair[1] as Object)}";
        case api.FilterOperation.GREATER_THAN:
          return "After ${day(value as Object)}";
        case api.FilterOperation.LESS_THAN:
          return "Before ${day(value as Object)}";
        default:
          return "On ${day(value as Object)}";
      }

    case api.CustomFieldType.BOOLEAN:
      return value == true ? "Yes" : "No";
  }
  return null;
}

/// The custom field editor's plain-language summary of what is about to be
/// applied, e.g. "Shows receipts where Mileage Cost is between $20.00 and
/// $150.00." -- or, while the condition is incomplete, what is still missing.
String customFieldFilterSentence(
  api.CustomField field,
  CustomFieldFilterCondition condition,
) {
  final name = field.name;
  final operation = condition.operation;
  final between = operation == api.FilterOperation.BETWEEN;

  if (!isCustomFieldFilterConditionComplete(condition)) {
    switch (condition.type) {
      case api.CustomFieldType.TEXT:
        final text = condition.value;
        if (text is String && text.trim().isNotEmpty) {
          return "$name filters can be at most 255 characters.";
        }
        return "Enter text to filter on $name.";
      case api.CustomFieldType.SELECT:
        return "Pick at least one option to filter on $name.";
      case api.CustomFieldType.CURRENCY:
        return between
            ? "Enter both amounts to filter on $name."
            : "Enter an amount to filter on $name.";
      case api.CustomFieldType.DATE:
        return between
            ? "Pick both dates to filter on $name."
            : "Pick a date to filter on $name.";
      case api.CustomFieldType.BOOLEAN:
        return "Choose Yes or No to filter on $name.";
    }
    return "Finish the condition to filter on $name.";
  }

  final value = condition.value;
  final String phrase;

  switch (condition.type) {
    case api.CustomFieldType.TEXT:
      phrase = operation == api.FilterOperation.CONTAINS
          ? "contains “$value”"
          : "is “$value”";
      break;

    case api.CustomFieldType.SELECT:
      phrase = "is ${_orList(customFieldFilterOptionNames(value, field))}";
      break;

    case api.CustomFieldType.CURRENCY:
      String amount(Object item) => formatFilterAmount(item as double);
      phrase = switch (operation) {
        api.FilterOperation.BETWEEN =>
          "is between ${amount((value as List)[0] as Object)} and "
              "${amount(value[1] as Object)}",
        api.FilterOperation.GREATER_THAN =>
          "is more than ${amount(value as Object)}",
        api.FilterOperation.LESS_THAN =>
          "is less than ${amount(value as Object)}",
        _ => "is exactly ${amount(value as Object)}",
      };
      break;

    case api.CustomFieldType.DATE:
      String day(Object date) => formatDate(defaultDateFormat, date as DateTime);
      phrase = switch (operation) {
        api.FilterOperation.WITHIN_CURRENT_MONTH =>
          "is in the current month, through today",
        api.FilterOperation.BETWEEN =>
          "is between ${day((value as List)[0] as Object)} and "
              "${day(value[1] as Object)}",
        api.FilterOperation.GREATER_THAN => "is after ${day(value as Object)}",
        api.FilterOperation.LESS_THAN => "is before ${day(value as Object)}",
        _ => "is on ${day(value as Object)}",
      };
      break;

    case api.CustomFieldType.BOOLEAN:
      phrase = value == true ? "is Yes" : "is No";
      break;

    default:
      phrase = "matches";
  }

  return "Shows receipts where $name $phrase.";
}
