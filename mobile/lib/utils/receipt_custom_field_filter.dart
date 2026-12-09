import 'package:built_collection/built_collection.dart';
import 'package:built_value/json_object.dart';
import 'package:flutter/foundation.dart';
import 'package:openapi/openapi.dart' as api;
import 'package:receipt_wrangler_mobile/constants/custom_field_filter.dart';
import 'package:receipt_wrangler_mobile/utils/receipt_filter.dart';

/// One authored custom field condition.
///
/// It carries the field's [type] as it was when the condition was written, so
/// encoding and labelling never need the catalog: a condition on a field the
/// catalog no longer lists still encodes (and matches nothing on the server),
/// and still reads as a chip the user can remove.
///
/// [value] holds typed Dart values; the wire shape is derived at encode time:
///
///  * TEXT     -> `String`, untrimmed
///  * SELECT   -> `List<int>` of option ids
///  * CURRENCY -> `double`, or `List<double>` of two for `BETWEEN` (USD, the
///                unit `AmountField` produces and the API stores)
///  * DATE     -> `DateTime` (local midnight), `List<DateTime>` of two for
///                `BETWEEN`, `null` for `WITHIN_CURRENT_MONTH`
///  * BOOLEAN  -> `bool`
///
/// SELECT keeps ids rather than option objects so that an option deleted since
/// still shows as its raw id, the same fallback desktop uses.
@immutable
class CustomFieldFilterCondition {
  const CustomFieldFilterCondition({
    required this.customFieldId,
    required this.type,
    required this.operation,
    this.value,
  });

  final int customFieldId;

  final api.CustomFieldType type;

  final api.FilterOperation operation;

  final Object? value;

  CustomFieldFilterCondition copyWith({
    api.FilterOperation? operation,
    Object? value,
    bool clearValue = false,
  }) {
    return CustomFieldFilterCondition(
      customFieldId: customFieldId,
      type: type,
      operation: operation ?? this.operation,
      value: clearValue ? null : (value ?? this.value),
    );
  }

  @override
  bool operator ==(Object other) {
    if (other is! CustomFieldFilterCondition) {
      return false;
    }
    final mine = value;
    final theirs = other.value;
    final sameValue = mine is List && theirs is List
        ? listEquals(mine, theirs)
        : mine == theirs;

    return other.customFieldId == customFieldId &&
        other.type == type &&
        other.operation == operation &&
        sameValue;
  }

  @override
  int get hashCode => Object.hash(customFieldId, type, operation,
      value is List ? Object.hashAll(value as List) : value);
}

/// A fresh, not-yet-complete condition for [field]: its type's first
/// operation and no value. The picker adds these; the editor completes them.
CustomFieldFilterCondition newCustomFieldFilterCondition(api.CustomField field) {
  final operations = customFieldFilterOperations(field.type);

  return CustomFieldFilterCondition(
    customFieldId: field.id,
    type: field.type,
    operation:
        operations.isEmpty ? api.FilterOperation.EQUALS : operations.first,
  );
}

/// The value a freshly-picked [operation] starts from.
///
/// Switching between a single value and a `BETWEEN` pair changes the shape the
/// encoder expects, so a value that no longer fits is dropped rather than
/// carried over -- the same rule as the built-in `defaultReceiptFilterValue`.
Object? defaultCustomFieldFilterValue(
  api.CustomFieldType type,
  api.FilterOperation operation,
  Object? previous,
) {
  final between = operation == api.FilterOperation.BETWEEN;

  switch (type) {
    case api.CustomFieldType.TEXT:
      return previous is String ? previous : "";
    case api.CustomFieldType.SELECT:
      return previous is List ? List<int>.from(previous.whereType<int>()) : <int>[];
    case api.CustomFieldType.CURRENCY:
      if (between) {
        return _numberPair(previous);
      }
      return previous is num ? previous.toDouble() : null;
    case api.CustomFieldType.DATE:
      if (operation == api.FilterOperation.WITHIN_CURRENT_MONTH) {
        return null;
      }
      if (between) {
        return _datePair(previous);
      }
      return previous is DateTime ? previous : null;
    case api.CustomFieldType.BOOLEAN:
      return previous is bool ? previous : null;
  }
  return null;
}

/// The calendar day [date] names, as the bare `yyyy-MM-dd` the API reads.
///
/// Built from the date's own fields, never through `formatDate` / `zuluDateFormat`
/// (which convert to local time and add a time) or `toUtc`: a DATE custom field
/// value is a calendar day stored as midnight UTC, so the day the user picked is
/// the day that has to be sent, whatever the device's zone.
String customFieldFilterDay(DateTime date) {
  String pad(int value, int width) => value.toString().padLeft(width, "0");
  return "${pad(date.year, 4)}-${pad(date.month, 2)}-${pad(date.day, 2)}";
}

/// [condition] in the shape the API takes, or null when it is incomplete.
///
/// An incomplete condition is omitted from the request rather than sent: the
/// API answers a bad value with a 400, and the shapes here are the ones its
/// parser accepts (`api/internal/repositories/receipt_custom_field_filter.go`).
api.ReceiptCustomFieldFilter? toCustomFieldFilterWire(
    CustomFieldFilterCondition condition) {
  if (!customFieldFilterOperations(condition.type)
      .contains(condition.operation)) {
    return null;
  }

  final builder = api.ReceiptCustomFieldFilterBuilder()
    ..customFieldId = condition.customFieldId
    ..operation = filterOperationWireName(condition.operation);

  // The API pins this range itself (month start through today, in the app
  // zone). The value KEY is left absent -- the generated serializer omits a
  // null `value`, which is the shape desktop sends.
  if (condition.operation == api.FilterOperation.WITHIN_CURRENT_MONTH) {
    return condition.type == api.CustomFieldType.DATE ? builder.build() : null;
  }

  final value = _wireValue(condition);
  if (value == null) {
    return null;
  }

  builder.value = JsonObject(value);
  return builder.build();
}

Object? _wireValue(CustomFieldFilterCondition condition) {
  final value = condition.value;
  final between = condition.operation == api.FilterOperation.BETWEEN;

  switch (condition.type) {
    case api.CustomFieldType.TEXT:
      if (value is! String || !isCustomFieldTextFilterValid(value)) {
        return null;
      }
      // Sent as typed: the trim only decides whether there is anything there.
      return value;

    case api.CustomFieldType.SELECT:
      if (value is! List) {
        return null;
      }
      final ids = <int>[];
      for (final id in value.whereType<int>()) {
        if (id > 0 && !ids.contains(id)) {
          ids.add(id);
        }
      }
      return ids.isEmpty ? null : ids;

    case api.CustomFieldType.CURRENCY:
      if (between) {
        final pair = _numberPair(value);
        if (pair == null || !pair.every(_isSendableAmount)) {
          return null;
        }
        // Low first: the API answers a reversed pair with a 400.
        return pair[0] <= pair[1] ? pair : [pair[1], pair[0]];
      }
      if (value is! num || !_isSendableAmount(value.toDouble())) {
        return null;
      }
      // A number, not a string: the encoder for built-in amounts does the
      // same, and the API reads a JSON number as float64.
      return value.toDouble();

    case api.CustomFieldType.DATE:
      if (between) {
        final pair = _datePair(value);
        if (pair == null) {
          return null;
        }
        final low = pair[0].isAfter(pair[1]) ? pair[1] : pair[0];
        final high = pair[0].isAfter(pair[1]) ? pair[0] : pair[1];
        return [customFieldFilterDay(low), customFieldFilterDay(high)];
      }
      return value is DateTime ? customFieldFilterDay(value) : null;

    case api.CustomFieldType.BOOLEAN:
      // `false` is a real filter and is sent.
      return value is bool ? value : null;
  }
  return null;
}

/// Whether [text] is a TEXT value the API accepts: something besides
/// whitespace, and at most 255 **runes** -- the server counts code points, so
/// `String.length` (UTF-16 units) would reject an emoji-laden value it accepts.
bool isCustomFieldTextFilterValid(String text) {
  return text.trim().isNotEmpty &&
      text.runes.length <= customFieldTextFilterMaxLength;
}

bool _isSendableAmount(double amount) =>
    amount.isFinite && amount.abs() < customFieldFilterMaxAbsAmount;

List<double>? _numberPair(Object? value) {
  if (value is! List || value.length != 2) {
    return null;
  }
  final low = value[0];
  final high = value[1];
  if (low is! num || high is! num) {
    return null;
  }
  return [low.toDouble(), high.toDouble()];
}

List<DateTime>? _datePair(Object? value) {
  if (value is! List || value.length != 2) {
    return null;
  }
  final low = value[0];
  final high = value[1];
  if (low is! DateTime || high is! DateTime) {
    return null;
  }
  return [low, high];
}

/// Whether [condition] narrows anything, i.e. whether the editor may apply it.
bool isCustomFieldFilterConditionComplete(
        CustomFieldFilterCondition condition) =>
    toCustomFieldFilterWire(condition) != null;

/// The wire conditions for [conditions]: incomplete ones dropped, the first
/// kept per field, and at most [maxCustomFieldFilters] -- the three rules the
/// API enforces with a 400.
List<api.ReceiptCustomFieldFilter> toCustomFieldFilterConditions(
    Iterable<CustomFieldFilterCondition> conditions) {
  final seen = <int>{};
  final wire = <api.ReceiptCustomFieldFilter>[];

  for (final condition in conditions) {
    if (wire.length >= maxCustomFieldFilters) {
      break;
    }
    if (seen.contains(condition.customFieldId)) {
      continue;
    }
    final encoded = toCustomFieldFilterWire(condition);
    if (encoded == null) {
      continue;
    }
    seen.add(condition.customFieldId);
    wire.add(encoded);
  }

  return wire;
}

/// Writes [conditions] onto [builder]'s `customFields`, leaving it unset when
/// there is nothing to send.
///
/// It never READS `builder.customFields`: the generated getter lazily creates
/// an empty `ListBuilder`, after which `build()` emits `customFields: []`
/// rather than omitting the key.
void applyCustomFieldFilters(
  api.ReceiptPagedRequestFilterBuilder builder,
  Iterable<CustomFieldFilterCondition> conditions,
) {
  final wire = toCustomFieldFilterConditions(conditions);
  if (wire.isEmpty) {
    return;
  }
  builder.customFields = ListBuilder<api.ReceiptCustomFieldFilter>(wire);
}

/// [conditions] minus any the [catalog] says can no longer match as authored:
/// the field was deleted, its type changed, or its type no longer offers the
/// operation. Order is kept.
///
/// A condition on a deleted field matches nothing on the server, so keeping it
/// would silently empty the list. **Only call this with a catalog from a load
/// that succeeded** -- `CustomFieldModel` reports a failed load as an empty
/// catalog, which would drop every condition.
Map<int, CustomFieldFilterCondition> reconcileCustomFieldFilters(
  Map<int, CustomFieldFilterCondition> conditions,
  Iterable<api.CustomField> catalog,
) {
  final types = {for (final field in catalog) field.id: field.type};

  return Map.fromEntries(conditions.entries.where((entry) {
    final type = types[entry.key];
    return type != null &&
        type == entry.value.type &&
        customFieldFilterOperations(type).contains(entry.value.operation);
  }));
}
