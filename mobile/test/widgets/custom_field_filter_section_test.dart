import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openapi/openapi.dart' as api;
import 'package:receipt_wrangler_mobile/receipts/widgets/custom_field_filter_section.dart';
import 'package:receipt_wrangler_mobile/utils/receipt_custom_field_filter.dart';

import '../helpers/receipt_filter_widget_helpers.dart';
import '../helpers/receipt_form_test_helpers.dart';
import '../helpers/widget_test_helpers.dart';

/// The section is presentational: these cases pin which of its states shows
/// when, and that each control reports the field it belongs to.
void main() {
  setUpAll(registerCustomCurrencyForTests);

  final reimbursable = buildCustomField(
      id: 5, name: "Reimbursable", type: api.CustomFieldType.BOOLEAN);
  final mileage = buildCustomField(
      id: 3, name: "Mileage Cost", type: api.CustomFieldType.CURRENCY);

  const reimbursableNo = CustomFieldFilterCondition(
    customFieldId: 5,
    type: api.CustomFieldType.BOOLEAN,
    operation: api.FilterOperation.EQUALS,
    value: false,
  );
  final mileageNotSet = newCustomFieldFilterCondition(mileage);

  Future<List<String>> pumpSection(
    WidgetTester tester, {
    CustomFieldCatalogStatus status = CustomFieldCatalogStatus.ready,
    List<api.CustomField>? catalog,
    Map<int, CustomFieldFilterCondition> conditions = const {},
    bool canAdd = true,
  }) async {
    final calls = <String>[];

    await pumpWithFilterHarness(
      tester,
      buildReceiptFilterHarness(),
      Scaffold(
        body: SingleChildScrollView(
          child: CustomFieldFilterSection(
            status: status,
            catalog: catalog ?? [reimbursable, mileage],
            conditions: conditions,
            onAdd: canAdd ? () => calls.add("add") : null,
            onEdit: (id) => calls.add("edit $id"),
            onRemove: (id) => calls.add("remove $id"),
            onRetry: () => calls.add("retry"),
            onShowNoFields: () => calls.add("no fields"),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return calls;
  }

  testWidgets("rows read their summary, or Not set while incomplete",
      (tester) async {
    await pumpSection(tester,
        conditions: {5: reimbursableNo, 3: mileageNotSet});

    expect(find.text("Reimbursable"), findsOneWidget);
    expect(find.text("Yes/No"), findsOneWidget);
    expect(
        tester
            .widget<Text>(find.byKey(const ValueKey("custom-field-filter-summary-5")))
            .data,
        "No");
    expect(
        tester
            .widget<Text>(find.byKey(const ValueKey("custom-field-filter-summary-3")))
            .data,
        "Not set");
    expect(
        find.descendant(
            of: find.byKey(const ValueKey("custom-field-filter-count")),
            matching: find.text("2")),
        findsOneWidget);
  });

  testWidgets("removing a row does not also open its editor", (tester) async {
    final calls = await pumpSection(tester, conditions: {5: reimbursableNo});

    await tester.tap(find.byKey(const ValueKey("custom-field-filter-remove-5")));
    await tester.pump();
    expect(calls, ["remove 5"]);

    await tester.tap(find.byKey(const ValueKey("custom-field-filter-row-5")));
    await tester.pump();
    expect(calls, ["remove 5", "edit 5"]);
  });

  testWidgets("a condition on a deleted field still shows, by id",
      (tester) async {
    await pumpSection(tester, catalog: [mileage], conditions: {5: reimbursableNo});

    expect(find.text("Custom field 5"), findsOneWidget);
    expect(find.byTooltip("Remove Custom field 5 filter"), findsOneWidget);
  });

  testWidgets("no conditions yet: the empty line and an enabled Add",
      (tester) async {
    final calls = await pumpSection(tester);

    expect(find.byKey(const ValueKey("custom-field-filter-empty")),
        findsOneWidget);
    expect(find.byKey(const ValueKey("custom-field-filter-count")),
        findsNothing);

    await tester.tap(find.byKey(const ValueKey("custom-field-filter-add")));
    expect(calls, ["add"]);
  });

  testWidgets("Add is disabled when there is nothing left to add",
      (tester) async {
    await pumpSection(tester, canAdd: false);

    expect(
        tester
            .widget<TextButton>(find.byKey(const ValueKey("custom-field-filter-add")))
            .onPressed,
        isNull);
  });

  testWidgets("an install with no custom fields gets the explanation card",
      (tester) async {
    final calls = await pumpSection(tester, catalog: const []);

    expect(find.byKey(const ValueKey("custom-field-filter-no-fields")),
        findsOneWidget);
    expect(find.byKey(const ValueKey("custom-field-filter-add")), findsNothing);

    await tester
        .tap(find.byKey(const ValueKey("custom-field-filter-no-fields-add")));
    expect(calls, ["no fields"]);
  });

  testWidgets("a failed load offers Retry rather than the no-fields card",
      (tester) async {
    // A failed load leaves the catalog empty; reading that as "no custom
    // fields" would tell the user something untrue.
    final calls = await pumpSection(tester,
        status: CustomFieldCatalogStatus.failed, catalog: const []);

    expect(find.byKey(const ValueKey("custom-field-filter-no-fields")),
        findsNothing);
    await tester.tap(find.byKey(const ValueKey("custom-field-filter-retry")));
    expect(calls, ["retry"]);
  });

  testWidgets("a failed load keeps the applied rows, removable",
      (tester) async {
    // They still narrow the list, so hiding them behind Retry would leave the
    // user no way to see or drop them.
    final calls = await pumpSection(tester,
        status: CustomFieldCatalogStatus.failed,
        catalog: const [],
        conditions: {5: reimbursableNo});

    expect(find.text("Custom field 5"), findsOneWidget);
    expect(find.byKey(const ValueKey("custom-field-filter-retry")),
        findsOneWidget);
    expect(find.byKey(const ValueKey("custom-field-filter-add")), findsNothing);

    await tester.tap(find.byKey(const ValueKey("custom-field-filter-remove-5")));
    expect(calls, ["remove 5"]);
  });

  testWidgets("a load in flight says so, without a spinner", (tester) async {
    await pumpSection(tester,
        status: CustomFieldCatalogStatus.loading, catalog: const []);

    expect(find.byKey(const ValueKey("custom-field-filter-loading")),
        findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });
}
