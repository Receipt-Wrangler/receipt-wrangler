import 'package:built_collection/built_collection.dart';
import 'package:built_value/json_object.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:receipt_wrangler_mobile/utils/receipts.dart';

/// A dashboard widget's stored configuration is untyped JSON, so only an
/// `{operation, value}` map is a condition the filtered-receipts widget can
/// apply. Anything else used to throw at `asMap` and take the widget down.
void main() {
  final nameCondition =
      JsonObject({"operation": "CONTAINS", "value": "Costco"});

  test("keeps a built-in condition and skips entries that are not one", () {
    final filter = dashboardConfigurationToFilter(BuiltMap<String, JsonObject?>({
      "name": nameCondition,
      "customFields": JsonObject([
        {"customFieldId": 5, "operation": "EQUALS", "value": false},
      ]),
      "status": null,
      "amount": JsonObject("scalar"),
    })).build();

    expect(filter.name, nameCondition);
    expect(filter.status, isNull);
    expect(filter.amount, isNull);
    expect(filter.customFields, isNull,
        reason: "this widget applies built-in conditions only");
  });

  test("no configuration gives an empty filter", () {
    final filter = dashboardConfigurationToFilter(null).build();

    expect(filter.name, isNull);
    expect(filter.date, isNull);
    expect(filter.customFields, isNull);
  });
}
