import 'package:flutter_test/flutter_test.dart';
import 'package:openapi/openapi.dart' as api;
import 'package:receipt_wrangler_mobile/utils/receipt_custom_field_filter.dart';
import 'package:receipt_wrangler_mobile/utils/receipt_filter.dart';
import 'package:receipt_wrangler_mobile/utils/receipt_filter_labels.dart';

import '../helpers/receipt_form_test_helpers.dart';
import '../helpers/widget_test_helpers.dart';

/// The chips, rows and sentences are the only place a custom field condition is
/// named back to the user, so each has to say what will actually be sent --
/// and still say *something* when the catalog no longer knows the field.
void main() {
  setUpAll(registerCustomCurrencyForTests);

  final expenseType = buildCustomField(
    id: 2,
    name: "Expense Type",
    type: api.CustomFieldType.SELECT,
    options: [
      buildCustomFieldOption(id: 201, customFieldId: 2, value: "Travel"),
      buildCustomFieldOption(id: 202, customFieldId: 2, value: "Meals"),
      buildCustomFieldOption(id: 203, customFieldId: 2, value: "Lodging"),
    ],
  );
  final mileage = buildCustomField(
      id: 3, name: "Mileage Cost", type: api.CustomFieldType.CURRENCY);
  final serviceDate = buildCustomField(
      id: 4, name: "Service Date", type: api.CustomFieldType.DATE);
  final reimbursable = buildCustomField(
      id: 5, name: "Reimbursable", type: api.CustomFieldType.BOOLEAN);
  final projectCode = buildCustomField(id: 1, name: "Project Code");

  CustomFieldFilterCondition condition(
    api.CustomField field,
    api.FilterOperation operation, [
    Object? value,
  ]) =>
      CustomFieldFilterCondition(
        customFieldId: field.id,
        type: field.type,
        operation: operation,
        value: value,
      );

  String amount(double value) => formatFilterAmount(value);

  group("chip keys", () {
    test("round-trip a custom field id and reject a built-in key", () {
      expect(customFieldFilterChipKey(12), "custom_12");
      expect(customFieldIdFromChipKey("custom_12"), 12);
      expect(customFieldIdFromChipKey("amount"), isNull);
      expect(customFieldIdFromChipKey("custom_x"), isNull);
    });
  });

  group("built-in chips", () {
    test("read field, lowercased operation and value, in table order", () {
      final chips = buildReceiptFilterChips({
        "amount": const ReceiptFilterCondition(
            operation: api.FilterOperation.BETWEEN, value: [10.0, 25.0]),
        "name": const ReceiptFilterCondition(
            operation: api.FilterOperation.CONTAINS, value: "Costco"),
      });

      expect(chips.map((chip) => chip.key), ["name", "amount"]);
      expect(chips.first.label, "Name contains Costco");
      expect(chips.last.label,
          "Amount between ${amount(10)} – ${amount(25)}");
    });

    test("an incomplete condition gets no chip", () {
      expect(
          buildReceiptFilterChips({
            "name": const ReceiptFilterCondition(
                operation: api.FilterOperation.CONTAINS, value: ""),
          }),
          isEmpty);
    });
  });

  group("custom field chips", () {
    test("name each condition by its field, in the order added", () {
      final chips = buildCustomFieldFilterChips({
        3: condition(mileage, api.FilterOperation.BETWEEN, [20.0, 150.0]),
        2: condition(expenseType, api.FilterOperation.CONTAINS, [201, 202]),
        5: condition(reimbursable, api.FilterOperation.EQUALS, false),
      }, [expenseType, mileage, reimbursable]);

      expect(chips.map((chip) => chip.key), ["custom_3", "custom_2", "custom_5"]);
      expect(chips.map((chip) => chip.label), [
        "Mileage Cost between ${amount(20)} – ${amount(150)}",
        "Expense Type contains Travel, Meals",
        "Reimbursable equals No",
      ]);
    });

    test("WITHIN_CURRENT_MONTH ends after the operation", () {
      final chips = buildCustomFieldFilterChips({
        4: condition(serviceDate, api.FilterOperation.WITHIN_CURRENT_MONTH),
      }, [serviceDate]);

      expect(chips.single.label, "Service Date within current month");
    });

    test("a field missing from the catalog still gets a removable chip", () {
      final chips = buildCustomFieldFilterChips({
        9: const CustomFieldFilterCondition(
          customFieldId: 9,
          type: api.CustomFieldType.SELECT,
          operation: api.FilterOperation.CONTAINS,
          value: [901],
        ),
      }, const []);

      expect(chips.single.key, "custom_9");
      expect(chips.single.label, "Custom field 9 contains 901");
    });

    test("an incomplete condition gets no chip", () {
      expect(
          buildCustomFieldFilterChips({
            1: condition(projectCode, api.FilterOperation.CONTAINS, "  "),
          }, [projectCode]),
          isEmpty);
    });
  });

  test("a deleted option reads as its id", () {
    expect(customFieldFilterOptionNames([203, 999], expenseType),
        ["Lodging", "999"]);
  });

  group("row summaries", () {
    test("read per type", () {
      expect(
          customFieldFilterRowSummary(
              condition(projectCode, api.FilterOperation.CONTAINS, "ACME-"),
              projectCode),
          "Contains “ACME-”");
      expect(
          customFieldFilterRowSummary(
              condition(
                  expenseType, api.FilterOperation.CONTAINS, [201, 202]),
              expenseType),
          "Travel, Meals");
      expect(
          customFieldFilterRowSummary(
              condition(mileage, api.FilterOperation.BETWEEN, [20.0, 150.0]),
              mileage),
          "Between ${amount(20)} and ${amount(150)}");
      expect(
          customFieldFilterRowSummary(
              condition(serviceDate, api.FilterOperation.GREATER_THAN,
                  DateTime(2026, 11, 1)),
              serviceDate),
          "After 11/01/2026");
      expect(
          customFieldFilterRowSummary(
              condition(serviceDate, api.FilterOperation.WITHIN_CURRENT_MONTH),
              serviceDate),
          "This month, through today");
      expect(
          customFieldFilterRowSummary(
              condition(reimbursable, api.FilterOperation.EQUALS, false),
              reimbursable),
          "No");
    });

    test("are null while the condition is incomplete", () {
      expect(
          customFieldFilterRowSummary(
              condition(mileage, api.FilterOperation.BETWEEN, [20.0]),
              mileage),
          isNull);
    });
  });

  group("editor sentence", () {
    test("describes a complete condition", () {
      expect(
          customFieldFilterSentence(mileage,
              condition(mileage, api.FilterOperation.BETWEEN, [20.0, 150.0])),
          "Shows receipts where Mileage Cost is between ${amount(20)} and "
          "${amount(150)}.");
      expect(
          customFieldFilterSentence(
              expenseType,
              condition(expenseType, api.FilterOperation.CONTAINS,
                  [201, 202, 203])),
          "Shows receipts where Expense Type is Travel, Meals or Lodging.");
      expect(
          customFieldFilterSentence(
              serviceDate,
              condition(serviceDate, api.FilterOperation.EQUALS,
                  DateTime(2026, 12, 9))),
          "Shows receipts where Service Date is on 12/09/2026.");
      expect(
          customFieldFilterSentence(reimbursable,
              condition(reimbursable, api.FilterOperation.EQUALS, true)),
          "Shows receipts where Reimbursable is Yes.");
    });

    test("says what is missing while incomplete", () {
      expect(
          customFieldFilterSentence(expenseType,
              condition(expenseType, api.FilterOperation.CONTAINS, <int>[])),
          "Pick at least one option to filter on Expense Type.");
      expect(
          customFieldFilterSentence(
              mileage, condition(mileage, api.FilterOperation.BETWEEN)),
          "Enter both amounts to filter on Mileage Cost.");
      expect(
          customFieldFilterSentence(projectCode,
              condition(projectCode, api.FilterOperation.EQUALS, "x" * 256)),
          "Project Code filters can be at most 255 characters.");
    });
  });
}
