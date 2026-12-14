import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openapi/openapi.dart' as api;
import 'package:receipt_wrangler_mobile/receipts/widgets/compact_filter_sheet.dart';
import 'package:receipt_wrangler_mobile/receipts/widgets/custom_field_picker_sheet.dart';

import '../helpers/receipt_filter_widget_helpers.dart';
import '../helpers/receipt_form_test_helpers.dart';

/// The picker only chooses which fields get a row; it must hand back exactly
/// what was ticked, in the order ticked, and never more than the API accepts.
void main() {
  final fields = [
    buildCustomField(
        id: 3, name: "Mileage Cost", type: api.CustomFieldType.CURRENCY),
    buildCustomField(id: 1, name: "Project Code"),
    buildCustomField(
        id: 2, name: "Expense Type", type: api.CustomFieldType.SELECT),
    buildCustomField(
        id: 5, name: "Reimbursable", type: api.CustomFieldType.BOOLEAN),
  ];

  Finder row(int id) => find.byKey(ValueKey("custom-field-picker-row-$id"));
  const done = ValueKey("custom-field-picker-done");

  /// Opens the picker and returns what it popped with, after [act].
  Future<List<int>?> runPicker(
    WidgetTester tester, {
    List<api.CustomField>? offered,
    int remaining = 50,
    Size size = const Size(400, 860),
    double keyboard = 0,
    required Future<void> Function(WidgetTester tester) act,
  }) async {
    List<int>? captured;
    var completed = false;

    // Phone-sized, so the list builds every row: it is lazy, and the default
    // 800x600 surface leaves room for three.
    tester.view.devicePixelRatio = 1.0;
    tester.view.physicalSize = size;
    tester.view.viewInsets = FakeViewPadding(bottom: keyboard);
    addTearDown(tester.view.reset);

    await pumpWithFilterHarness(
      tester,
      buildReceiptFilterHarness(),
      Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              captured = await showCustomFieldPickerSheet(context,
                  fields: offered ?? fields, remaining: remaining);
              completed = true;
            },
            child: const Text("open"),
          ),
        ),
      ),
    );
    await tester.tap(find.text("open"));
    await tester.pumpAndSettle();
    await act(tester);
    await tester.pumpAndSettle();

    expect(completed, isTrue, reason: "the picker never popped");
    return captured;
  }

  testWidgets("lists the fields by name and returns them in the order ticked",
      (tester) async {
    final picked = await runPicker(tester, act: (tester) async {
      final names = tester
          .widgetList<CheckboxListTile>(find.byType(CheckboxListTile))
          .map((tile) => (tile.title as Text).data)
          .toList();
      expect(names,
          ["Expense Type", "Mileage Cost", "Project Code", "Reimbursable"]);

      await tester.tap(row(3));
      await tester.pump();
      await tester.tap(row(2));
      await tester.pump();
      expect(find.text("2 of 4 selected"), findsOneWidget);

      await tester.tap(find.byKey(done));
    });

    expect(picked, [3, 2]);
  });

  testWidgets("dismissing returns null, not an empty pick", (tester) async {
    final picked = await runPicker(tester, act: (tester) async {
      await tester.tap(row(3));
      await tester.pump();
      final NavigatorState navigator =
          tester.state(find.byType(Navigator).last);
      navigator.pop();
    });

    expect(picked, isNull);
  });

  testWidgets("search and type chips narrow the list", (tester) async {
    await runPicker(tester, act: (tester) async {
      await tester.enterText(
          find.byKey(const ValueKey("custom-field-picker-search")), "cost");
      await tester.pump();
      expect(row(3), findsOneWidget);
      expect(row(1), findsNothing);

      await tester.enterText(
          find.byKey(const ValueKey("custom-field-picker-search")), "");
      await tester.pump();
      // The last chip starts scrolled partly out of the row.
      final yesNo = find.byKey(const ValueKey("custom-field-picker-type-BOOLEAN"));
      await tester.ensureVisible(yesNo);
      await tester.tap(yesNo);
      await tester.pump();
      expect(row(5), findsOneWidget);
      expect(row(3), findsNothing);

      await tester.enterText(
          find.byKey(const ValueKey("custom-field-picker-search")), "zzz");
      await tester.pump();
      expect(find.byKey(const ValueKey("custom-field-picker-no-match")),
          findsOneWidget);

      await tester.tap(find.byKey(done));
    });
  });

  testWidgets("a type with no field gets no chip, nor does a lone type",
      (tester) async {
    await runPicker(tester,
        offered: [buildCustomField(id: 1, name: "Project Code")],
        act: (tester) async {
      expect(find.byKey(const ValueKey("custom-field-picker-type-all")),
          findsNothing);
      await tester.tap(find.byKey(done));
    });
  });

  testWidgets("stops at the API's limit but still allows un-ticking",
      (tester) async {
    final picked = await runPicker(tester, remaining: 1, act: (tester) async {
      await tester.tap(row(3));
      await tester.pump();

      expect(tester.widget<CheckboxListTile>(row(1)).onChanged, isNull);
      expect(tester.widget<CheckboxListTile>(row(3)).onChanged, isNotNull);

      await tester.tap(find.byKey(done));
    });

    expect(picked, [3]);
  });

  // The rows drop their tick callback only once they rebuild, so the limit has
  // to hold for two taps that land in the same frame too.
  testWidgets("two taps in one frame still stop at the limit", (tester) async {
    final picked = await runPicker(tester, remaining: 1, act: (tester) async {
      await tester.tap(row(3));
      await tester.tap(row(2));
      await tester.pump();

      await tester.tap(find.byKey(done));
    });

    expect(picked, [3]);
  });

  testWidgets("Clear all empties the pick", (tester) async {
    final picked = await runPicker(tester, act: (tester) async {
      await tester.tap(row(3));
      await tester.pump();
      await tester
          .tap(find.byKey(const ValueKey("custom-field-picker-clear")));
      await tester.pump();
      expect(find.text("0 of 4 selected"), findsOneWidget);
      await tester.tap(find.byKey(done));
    });

    expect(picked, isEmpty);
  });
  group("the sheet's height", () {
    // The search field raises the keyboard, and on a landscape phone that
    // leaves less room than the header, the search and chips and the footer
    // take between them: the list got nothing and Done sat under the keyboard.
    testWidgets("a short landscape screen keeps Done above the keyboard",
        (tester) async {
      const landscape = Size(800, 400);
      const keyboard = 240.0;

      final picked = await runPicker(tester,
          size: landscape, keyboard: keyboard, act: (tester) async {
        expect(tester.takeException(), isNull);
        expect(tester.getRect(find.byKey(done)).bottom,
            lessThanOrEqualTo(landscape.height - keyboard));
        await tester.tap(find.byKey(done));
      });

      expect(picked, isEmpty, reason: "Done was tappable and closed the sheet");
    });

    testWidgets("control: a phone keeps its pinned header and bounded list",
        (tester) async {
      await runPicker(tester, act: (tester) async {
        expect(
            find.ancestor(
                of: find.byType(FilterSheetHeader),
                matching: find.byType(SingleChildScrollView)),
            findsNothing,
            reason: "the header only scrolls on a short screen");
        expect(tester.getSize(find.byType(ListView)).height,
            greaterThan(300));
        await tester.tap(find.byKey(done));
      });
    });
  });
}
