import 'package:flutter_test/flutter_test.dart';
import 'package:openapi/openapi.dart' as api;
import 'package:receipt_wrangler_mobile/constants/custom_field_filter.dart';
import 'package:receipt_wrangler_mobile/utils/receipt_custom_field_filter.dart';
import 'package:receipt_wrangler_mobile/utils/receipt_filter.dart';

import '../helpers/receipt_form_test_helpers.dart';

/// The API answers a malformed custom field condition with a 400 on the whole
/// receipts request, so every shape is asserted through the real serializer --
/// what the server actually receives -- rather than against the Dart objects.
void main() {
  CustomFieldFilterCondition condition(
    api.CustomFieldType type,
    api.FilterOperation operation, [
    Object? value,
    int id = 7,
  ]) =>
      CustomFieldFilterCondition(
        customFieldId: id,
        type: type,
        operation: operation,
        value: value,
      );

  /// The request filter's `customFields` as JSON, or null when the key is
  /// absent.
  List<Map<String, dynamic>>? serialized(
      Iterable<CustomFieldFilterCondition> conditions) {
    final builder = buildReceiptPagedRequestFilter(const {});
    applyCustomFieldFilters(builder, conditions);
    final json = api.standardSerializers.serializeWith(
        api.ReceiptPagedRequestFilter.serializer, builder.build()) as Map;
    final list = json["customFields"] as List?;
    return list?.map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  Map<String, dynamic>? one(CustomFieldFilterCondition condition) =>
      serialized([condition])?.single;

  group("TEXT", () {
    test("CONTAINS and EQUALS send the string as typed", () {
      expect(
          one(condition(api.CustomFieldType.TEXT,
              api.FilterOperation.CONTAINS, " ACME- ")),
          {"customFieldId": 7, "operation": "CONTAINS", "value": " ACME- "});
      expect(
          one(condition(
              api.CustomFieldType.TEXT, api.FilterOperation.EQUALS, "ACME")),
          {"customFieldId": 7, "operation": "EQUALS", "value": "ACME"});
    });

    test("a blank value is omitted", () {
      expect(
          one(condition(
              api.CustomFieldType.TEXT, api.FilterOperation.CONTAINS, "   ")),
          isNull);
    });

    test("the limit counts runes, not UTF-16 units", () {
      // 255 emoji are 510 UTF-16 units but 255 code points: the server takes it.
      final atLimit = "😀" * customFieldTextFilterMaxLength;
      expect(atLimit.length, greaterThan(customFieldTextFilterMaxLength));
      expect(isCustomFieldTextFilterValid(atLimit), isTrue);
      expect(isCustomFieldTextFilterValid("${atLimit}x"), isFalse);
    });
  });

  group("SELECT", () {
    test("CONTAINS sends option ids, deduplicated", () {
      expect(
          one(condition(api.CustomFieldType.SELECT,
              api.FilterOperation.CONTAINS, [201, 202, 201])),
          {
            "customFieldId": 7,
            "operation": "CONTAINS",
            "value": [201, 202],
          });
    });

    test("no options is omitted", () {
      expect(
          one(condition(
              api.CustomFieldType.SELECT, api.FilterOperation.CONTAINS, <int>[])),
          isNull);
    });
  });

  group("CURRENCY", () {
    test("a single amount is a number", () {
      for (final operation in [
        api.FilterOperation.EQUALS,
        api.FilterOperation.GREATER_THAN,
        api.FilterOperation.LESS_THAN,
      ]) {
        final encoded = one(
            condition(api.CustomFieldType.CURRENCY, operation, 12.5));
        expect(encoded!["value"], isA<num>());
        expect(encoded["value"], 12.5);
        expect(encoded["operation"], operation.name);
      }
    });

    test("zero is a real amount and is sent", () {
      expect(
          one(condition(api.CustomFieldType.CURRENCY,
              api.FilterOperation.EQUALS, 0.0))!["value"],
          0);
    });

    test("BETWEEN sends the pair low first", () {
      expect(
          one(condition(api.CustomFieldType.CURRENCY,
              api.FilterOperation.BETWEEN, [150.0, 20.0]))!["value"],
          [20, 150]);
    });

    test("a half-filled range and an out-of-range amount are omitted", () {
      expect(
          one(condition(api.CustomFieldType.CURRENCY,
              api.FilterOperation.BETWEEN, [20.0])),
          isNull);
      expect(
          one(condition(api.CustomFieldType.CURRENCY,
              api.FilterOperation.EQUALS, customFieldFilterMaxAbsAmount)),
          isNull);
    });
  });

  group("DATE", () {
    test("a day is a bare yyyy-MM-dd, even late in the evening", () {
      // The time of day must never roll the date forward or back.
      expect(
          one(condition(api.CustomFieldType.DATE, api.FilterOperation.EQUALS,
              DateTime(2026, 11, 1, 23, 30)))!["value"],
          "2026-11-01");
    });

    test("GREATER_THAN and LESS_THAN send one day", () {
      for (final operation in [
        api.FilterOperation.GREATER_THAN,
        api.FilterOperation.LESS_THAN,
      ]) {
        expect(
            one(condition(
                api.CustomFieldType.DATE, operation, DateTime(2026, 3, 9))),
            {
              "customFieldId": 7,
              "operation": operation.name,
              "value": "2026-03-09",
            });
      }
    });

    test("BETWEEN sends two days, earliest first", () {
      expect(
          one(condition(api.CustomFieldType.DATE, api.FilterOperation.BETWEEN,
              [DateTime(2026, 12, 31), DateTime(2026, 12, 1)]))!["value"],
          ["2026-12-01", "2026-12-31"]);
    });

    test("WITHIN_CURRENT_MONTH carries no value key at all", () {
      final encoded = one(condition(
          api.CustomFieldType.DATE, api.FilterOperation.WITHIN_CURRENT_MONTH));
      expect(encoded, {
        "customFieldId": 7,
        "operation": "WITHIN_CURRENT_MONTH",
      });
      expect(encoded!.containsKey("value"), isFalse);
    });

    test("no date is omitted", () {
      expect(
          one(condition(api.CustomFieldType.DATE, api.FilterOperation.EQUALS)),
          isNull);
    });
  });

  group("BOOLEAN", () {
    test("false is a real filter and is sent", () {
      expect(
          one(condition(
              api.CustomFieldType.BOOLEAN, api.FilterOperation.EQUALS, false)),
          {"customFieldId": 7, "operation": "EQUALS", "value": false});
      expect(
          one(condition(api.CustomFieldType.BOOLEAN,
              api.FilterOperation.EQUALS, true))!["value"],
          true);
    });

    test("no choice is omitted", () {
      expect(
          one(condition(
              api.CustomFieldType.BOOLEAN, api.FilterOperation.EQUALS)),
          isNull);
    });
  });

  test("an operation the type does not offer is omitted", () {
    expect(
        one(condition(
            api.CustomFieldType.SELECT, api.FilterOperation.EQUALS, [1])),
        isNull);
    expect(
        one(condition(api.CustomFieldType.TEXT,
            api.FilterOperation.WITHIN_CURRENT_MONTH)),
        isNull);
  });

  group("the list", () {
    test("nothing to send leaves the key absent, not an empty list", () {
      expect(serialized(const []), isNull);
      expect(
          serialized([
            condition(api.CustomFieldType.TEXT, api.FilterOperation.CONTAINS, "")
          ]),
          isNull);
    });

    test("keeps the first condition per field and drops incomplete ones", () {
      final encoded = serialized([
        condition(api.CustomFieldType.TEXT, api.FilterOperation.CONTAINS, "a",
            1),
        condition(api.CustomFieldType.TEXT, api.FilterOperation.EQUALS, "b", 1),
        condition(api.CustomFieldType.BOOLEAN, api.FilterOperation.EQUALS,
            null, 2),
        condition(api.CustomFieldType.BOOLEAN, api.FilterOperation.EQUALS,
            true, 3),
      ]);
      expect(encoded!.map((e) => e["customFieldId"]), [1, 3]);
      expect(encoded.first["value"], "a");
    });

    test("caps at the API's limit", () {
      final encoded = serialized([
        for (var id = 1; id <= maxCustomFieldFilters + 5; id++)
          condition(api.CustomFieldType.BOOLEAN, api.FilterOperation.EQUALS,
              true, id),
      ]);
      expect(encoded, hasLength(maxCustomFieldFilters));
    });
  });

  group("defaultCustomFieldFilterValue", () {
    test("switching to and from BETWEEN drops a value that no longer fits", () {
      expect(
          defaultCustomFieldFilterValue(api.CustomFieldType.CURRENCY,
              api.FilterOperation.BETWEEN, 12.0),
          isNull);
      expect(
          defaultCustomFieldFilterValue(api.CustomFieldType.CURRENCY,
              api.FilterOperation.EQUALS, [1.0, 2.0]),
          isNull);
      expect(
          defaultCustomFieldFilterValue(api.CustomFieldType.CURRENCY,
              api.FilterOperation.GREATER_THAN, 12.0),
          12.0);
    });

    test("WITHIN_CURRENT_MONTH starts with no value", () {
      expect(
          defaultCustomFieldFilterValue(api.CustomFieldType.DATE,
              api.FilterOperation.WITHIN_CURRENT_MONTH, DateTime(2026)),
          isNull);
    });
  });

  group("reconcileCustomFieldFilters", () {
    final conditions = {
      1: condition(
          api.CustomFieldType.TEXT, api.FilterOperation.CONTAINS, "a", 1),
      2: condition(
          api.CustomFieldType.TEXT, api.FilterOperation.CONTAINS, "b", 2),
      3: condition(
          api.CustomFieldType.BOOLEAN, api.FilterOperation.EQUALS, true, 3),
    };

    test("keeps conditions whose field still exists with the same type", () {
      final kept = reconcileCustomFieldFilters(conditions, [
        buildCustomField(id: 1, name: "Project"),
        buildCustomField(id: 2, name: "Note"),
        buildCustomField(
            id: 3, name: "Paid", type: api.CustomFieldType.BOOLEAN),
      ]);
      expect(kept.keys, [1, 2, 3]);
    });

    test("drops a deleted field and one whose type changed", () {
      final kept = reconcileCustomFieldFilters(conditions, [
        buildCustomField(id: 1, name: "Project"),
        buildCustomField(
            id: 2, name: "Note", type: api.CustomFieldType.SELECT),
      ]);
      expect(kept.keys, [1]);
    });
  });
}
