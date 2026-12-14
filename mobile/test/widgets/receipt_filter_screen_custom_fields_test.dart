import 'dart:async';

import 'package:dio/dio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:openapi/openapi.dart' as api;
import 'package:receipt_wrangler_mobile/client/client.dart';
import 'package:receipt_wrangler_mobile/receipts/screens/receipt_filter_screen.dart';
import 'package:receipt_wrangler_mobile/utils/receipt_custom_field_filter.dart';

import '../helpers/custom_field_filter_test_helpers.dart';
import '../helpers/receipt_filter_widget_helpers.dart';
import '../helpers/widget_test_helpers.dart';

class _MockOpenapi extends Mock implements api.Openapi {}

class _MockCustomFieldApi extends Mock implements api.CustomFieldApi {}

/// The Custom Fields section edits a draft alongside the built-in one, and both
/// commit in one write on Apply. The catalog is fetched on every open, and only
/// a load that SUCCEEDED may drop conditions on fields that are gone.
void main() {
  setUpAll(() {
    registerCustomCurrencyForTests();
    registerFallbackValue(anyPagedRequestCommand());
  });

  const groupId = "${ReceiptFilterHarness.householdId}";
  const sectionKey = ValueKey("custom-field-filter-section");

  const reimbursableNo = CustomFieldFilterCondition(
    customFieldId: 5,
    type: api.CustomFieldType.BOOLEAN,
    operation: api.FilterOperation.EQUALS,
    value: false,
  );

  late _MockCustomFieldApi customFieldApi;
  late List<api.CustomField> catalog;
  late bool failCatalog;

  /// When set, the catalog request waits for it: the window in which a screen
  /// opened over a cached catalog is usable before the reload lands.
  Completer<void>? catalogGate;

  setUp(() {
    final client = _MockOpenapi();
    customFieldApi = _MockCustomFieldApi();
    catalog = [projectCodeField, expenseTypeField, mileageCostField, reimbursableField];
    failCatalog = false;
    catalogGate = null;

    when(() => client.getCustomFieldApi()).thenReturn(customFieldApi);
    when(() => customFieldApi.getPagedCustomFields(
          pagedRequestCommand: any(named: "pagedRequestCommand"),
        )).thenAnswer((_) async {
      await catalogGate?.future;
      if (failCatalog) {
        throw DioException(requestOptions: RequestOptions(path: "/"));
      }
      return customFieldCatalogResponse(catalog);
    });
    OpenApiClient.client = client;
  });

  tearDown(() => OpenApiClient.client = _MockOpenapi());

  /// Pushes the screen over a stub page, as the receipts list does, so Apply
  /// and the close button pop to something.
  Future<ReceiptFilterHarness> openScreen(
    WidgetTester tester, {
    bool canFilterCustomFields = true,
    Map<int, CustomFieldFilterCondition> applied = const {},
    List<api.CustomField> cached = const [],
  }) async {
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = const Size(400, 860);
    addTearDown(tester.view.reset);

    final harness = buildReceiptFilterHarness(
        canFilterCustomFields: canFilterCustomFields, customFields: cached);
    harness.receiptListModel
        .setFilter({}, false, groupId: groupId, customFields: applied);

    await pumpWithFilterHarness(
      tester,
      harness,
      Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) => const ReceiptFilterScreen(groupId: groupId))),
            child: const Text("open"),
          ),
        ),
      ),
    );
    await tester.tap(find.text("open"));
    await tester.pumpAndSettle();

    return harness;
  }

  Future<void> tapKey(WidgetTester tester, String key) async {
    final finder = find.byKey(ValueKey(key));
    await tester.ensureVisible(finder);
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  testWidgets("hidden, and the catalog never fetched, without the permission",
      (tester) async {
    final harness = await openScreen(tester,
        canFilterCustomFields: false, applied: {5: reimbursableNo});

    expect(find.byKey(sectionKey), findsNothing);
    verifyNever(() => customFieldApi.getPagedCustomFields(
        pagedRequestCommand: any(named: "pagedRequestCommand")));

    // Apply must leave the custom conditions it could not show alone.
    await tapKey(tester, "receipt-filter-apply");
    expect(harness.receiptListModel.customFieldFilter, {5: reimbursableNo});
  });

  testWidgets("shows the applied conditions as rows", (tester) async {
    await openScreen(tester, applied: {5: reimbursableNo});

    expect(find.byKey(sectionKey), findsOneWidget);
    expect(find.byKey(const ValueKey("custom-field-filter-row-5")),
        findsOneWidget);
    expect(find.text("No"), findsOneWidget);
  });

  testWidgets("picking one field goes straight to its editor, and Apply commits",
      (tester) async {
    final harness = await openScreen(tester);
    var notifications = 0;
    harness.receiptListModel.addListener(() => notifications++);

    await tapKey(tester, "custom-field-filter-add");
    await tapKey(tester, "custom-field-picker-row-5");
    await tapKey(tester, "custom-field-picker-done");

    expect(find.text("Reimbursable"), findsWidgets,
        reason: "the editor opens on the field just picked");
    await tapKey(tester, "custom-field-filter-boolean-no");
    await tapKey(tester, "custom-field-filter-apply");

    expect(
        tester
            .widget<Text>(
                find.byKey(const ValueKey("custom-field-filter-summary-5")))
            .data,
        "No");
    expect(harness.receiptListModel.customFieldFilter, isEmpty,
        reason: "nothing is applied before Apply Filter");

    await tapKey(tester, "receipt-filter-apply");

    expect(harness.receiptListModel.customFieldFilter, {5: reimbursableNo});
    expect(notifications, 1, reason: "one write, so one refetch");
  });

  testWidgets("several picks become Not set rows, and Apply drops them",
      (tester) async {
    final harness = await openScreen(tester);

    await tapKey(tester, "custom-field-filter-add");
    await tapKey(tester, "custom-field-picker-row-3");
    await tapKey(tester, "custom-field-picker-row-2");
    await tapKey(tester, "custom-field-picker-done");

    expect(find.text("Not set"), findsNWidgets(2));

    await tapKey(tester, "receipt-filter-apply");

    expect(harness.receiptListModel.customFieldFilter, isEmpty);
  });

  testWidgets("Reset turns on for a custom condition alone, and clears it",
      (tester) async {
    final harness = await openScreen(tester, applied: {5: reimbursableNo});

    final reset = find.byKey(const ValueKey("receipt-filter-reset"));
    expect(tester.widget<IconButton>(reset).onPressed, isNotNull);

    await tester.tap(reset);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey("custom-field-filter-row-5")),
        findsNothing);
    expect(harness.receiptListModel.customFieldFilter, isNotEmpty,
        reason: "Reset edits the draft only");

    await tapKey(tester, "receipt-filter-apply");
    expect(harness.receiptListModel.customFieldFilter, isEmpty);
  });

  testWidgets("closing without applying keeps the applied conditions",
      (tester) async {
    final harness = await openScreen(tester, applied: {5: reimbursableNo});

    await tapKey(tester, "custom-field-filter-remove-5");
    await tapKey(tester, "receipt-filter-close");

    expect(harness.receiptListModel.customFieldFilter, {5: reimbursableNo});
  });

  testWidgets("a field deleted since is dropped once the catalog loads",
      (tester) async {
    catalog = [projectCodeField];
    final harness = await openScreen(tester, applied: {5: reimbursableNo});

    expect(find.byKey(const ValueKey("custom-field-filter-row-5")),
        findsNothing);
    expect(harness.receiptListModel.customFieldFilter, isEmpty,
        reason: "it would match nothing and silently empty the list");
  });

  group("a reload that lands after the screen was used", () {
    // A cached catalog that still lists the field, so the screen opens ready
    // and the user can act before the reload says the field is gone.
    const row5 = ValueKey("custom-field-filter-row-5");

    testWidgets("still prunes the applied filter after the screen closed",
        (tester) async {
      catalogGate = Completer();
      final harness = await openScreen(tester,
          cached: [projectCodeField, reimbursableField],
          applied: {5: reimbursableNo});
      expect(find.byKey(row5), findsOneWidget);

      await tapKey(tester, "receipt-filter-close");
      catalog = [projectCodeField];
      catalogGate!.complete();
      await tester.pumpAndSettle();

      expect(harness.receiptListModel.customFieldFilter, isEmpty,
          reason: "nothing else would drop it, and it would match nothing");
    });

    testWidgets("an editor left open cannot put the deleted field back",
        (tester) async {
      catalogGate = Completer();
      final harness = await openScreen(tester,
          cached: [projectCodeField, reimbursableField],
          applied: {5: reimbursableNo});

      await tapKey(tester, "custom-field-filter-row-5");
      catalog = [projectCodeField];
      catalogGate!.complete();
      await tester.pumpAndSettle();

      await tapKey(tester, "custom-field-filter-boolean-yes");
      await tapKey(tester, "custom-field-filter-apply");
      expect(find.byKey(row5), findsNothing);

      await tapKey(tester, "receipt-filter-apply");
      expect(harness.receiptListModel.customFieldFilter, isEmpty);
    });
  });

  testWidgets("a failed catalog load drops nothing and offers Retry",
      (tester) async {
    failCatalog = true;
    final harness = await openScreen(tester, applied: {5: reimbursableNo});

    expect(harness.receiptListModel.customFieldFilter, {5: reimbursableNo});
    expect(find.byKey(const ValueKey("custom-field-filter-row-5")),
        findsOneWidget);
    expect(find.text("Custom field 5"), findsOneWidget);
    expect(find.byKey(const ValueKey("custom-field-filter-retry")),
        findsOneWidget);
  });

  testWidgets("a failure with nothing applied shows Retry, which recovers",
      (tester) async {
    failCatalog = true;
    await openScreen(tester);

    expect(find.byKey(const ValueKey("custom-field-filter-no-fields")),
        findsNothing);
    expect(find.byKey(const ValueKey("custom-field-filter-add")), findsNothing);

    failCatalog = false;
    await tapKey(tester, "custom-field-filter-retry");

    expect(find.byKey(const ValueKey("custom-field-filter-add")),
        findsOneWidget);
  });

  testWidgets("an install with no custom fields explains itself",
      (tester) async {
    catalog = [];
    await openScreen(tester);

    await tapKey(tester, "custom-field-filter-no-fields-add");

    expect(find.byKey(const ValueKey("no-custom-fields-sheet")),
        findsOneWidget);
    await tapKey(tester, "no-custom-fields-not-now");
    expect(find.byKey(const ValueKey("no-custom-fields-sheet")), findsNothing);
  });

  testWidgets("Add is disabled once every field has a row", (tester) async {
    catalog = [reimbursableField];
    await openScreen(tester, applied: {5: reimbursableNo});

    expect(
        tester
            .widget<TextButton>(
                find.byKey(const ValueKey("custom-field-filter-add")))
            .onPressed,
        isNull);
  });
}
