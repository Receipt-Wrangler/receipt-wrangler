import 'package:material_ui/material_ui.dart';
import 'package:flutter_form_builder/flutter_form_builder.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openapi/openapi.dart' as api;
import 'package:receipt_wrangler_mobile/receipts/widgets/custom_field_filter_editor.dart';
import 'package:receipt_wrangler_mobile/receipts/widgets/filter_editor_parts.dart';
import 'package:receipt_wrangler_mobile/utils/receipt_custom_field_filter.dart';
import 'package:receipt_wrangler_mobile/utils/receipt_filter.dart';

import '../helpers/receipt_filter_widget_helpers.dart';
import '../helpers/receipt_form_test_helpers.dart';
import '../helpers/widget_test_helpers.dart';

/// The editor decides a custom field condition's shape and whether it may be
/// applied at all. An Apply that is enabled for an incomplete condition would
/// hand the list a condition the encoder then silently drops.
void main() {
  setUpAll(registerCustomCurrencyForTests);

  const applyKey = ValueKey("custom-field-filter-apply");
  const removeKey = ValueKey("custom-field-filter-remove");
  const sentenceKey = ValueKey("custom-field-filter-sentence");

  final mileage = buildCustomField(
      id: 3, name: "Mileage Cost", type: api.CustomFieldType.CURRENCY);
  final serviceDate = buildCustomField(
      id: 4, name: "Service Date", type: api.CustomFieldType.DATE);
  final reimbursable = buildCustomField(
      id: 5, name: "Reimbursable", type: api.CustomFieldType.BOOLEAN);
  final projectCode = buildCustomField(id: 1, name: "Project Code");

  api.CustomField selectField(List<String> names) => buildCustomField(
        id: 2,
        name: "Expense Type",
        type: api.CustomFieldType.SELECT,
        options: [
          for (var i = 0; i < names.length; i++)
            buildCustomFieldOption(
                id: 201 + i, customFieldId: 2, value: names[i]),
        ],
      );

  Finder operationChip(api.FilterOperation operation) =>
      find.byKey(ValueKey("custom-field-filter-operation-${operation.name}"));

  bool applyEnabled(WidgetTester tester) =>
      tester.widget<FilledButton>(find.byKey(applyKey)).onPressed != null;

  String sentence(WidgetTester tester) => tester
      .widget<Text>(find.descendant(
          of: find.byKey(sentenceKey), matching: find.byType(Text)))
      .data!;

  /// Opens the editor as the filter screen does and returns what it popped
  /// with, after [act].
  Future<CustomFieldFilterEditorResult?> runEditor(
    WidgetTester tester, {
    required api.CustomField field,
    CustomFieldFilterCondition? existing,
    required Future<void> Function(WidgetTester tester) act,
  }) async {
    CustomFieldFilterEditorResult? captured;
    var completed = false;

    await pumpWithFilterHarness(
      tester,
      buildReceiptFilterHarness(),
      Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              captured = await showCustomFieldFilterEditor(
                context,
                field: field,
                existing: existing ?? newCustomFieldFilterCondition(field),
              );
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

    expect(completed, isTrue, reason: "the editor never popped");
    return captured;
  }

  Future<void> openEditor(
    WidgetTester tester, {
    required api.CustomField field,
    CustomFieldFilterCondition? existing,
  }) async {
    await pumpWithFilterHarness(
      tester,
      buildReceiptFilterHarness(),
      Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showCustomFieldFilterEditor(
              context,
              field: field,
              existing: existing ?? newCustomFieldFilterCondition(field),
            ),
            child: const Text("open"),
          ),
        ),
      ),
    );
    await tester.tap(find.text("open"));
    await tester.pumpAndSettle();
  }

  group("operations", () {
    testWidgets("a currency field offers its four", (tester) async {
      await openEditor(tester, field: mileage);

      for (final operation in [
        api.FilterOperation.EQUALS,
        api.FilterOperation.GREATER_THAN,
        api.FilterOperation.LESS_THAN,
        api.FilterOperation.BETWEEN,
      ]) {
        expect(operationChip(operation), findsOneWidget);
      }
      expect(operationChip(api.FilterOperation.WITHIN_CURRENT_MONTH),
          findsNothing);
    });

    testWidgets("a single-operation type shows no operation row",
        (tester) async {
      await openEditor(tester, field: reimbursable);

      expect(find.text("Operation"), findsNothing);
      expect(operationChip(api.FilterOperation.EQUALS), findsNothing);
    });
  });

  group("currency", () {
    // The amounts are set through the form rather than typed: the currency
    // controller reads keystrokes as cents, so typed text tests the controller
    // rather than this editor (mobile/CLAUDE.md, widget-test practices).
    void setAmount(WidgetTester tester, String name, String raw) =>
        tester.state<FormBuilderState>(find.byType(FormBuilder))
            .fields[name]!
            .didChange(raw);

    TextField amountInput(WidgetTester tester, String key) =>
        tester.widget<TextField>(find
            .descendant(
                of: find.byKey(ValueKey(key)), matching: find.byType(TextField))
            .first);

    testWidgets("Apply waits for both ends of a range", (tester) async {
      await openEditor(tester, field: mileage);
      await tester.tap(operationChip(api.FilterOperation.BETWEEN));
      await tester.pump();
      expect(applyEnabled(tester), isFalse);
      expect(sentence(tester), "Enter both amounts to filter on Mileage Cost.");

      for (final key in [
        "custom-field-filter-amount-start",
        "custom-field-filter-amount-end",
      ]) {
        expect(amountInput(tester, key).keyboardType,
            const TextInputType.numberWithOptions(signed: true, decimal: true));
      }

      setAmount(tester, "valueStart", "20.00");
      await tester.pump();
      expect(applyEnabled(tester), isFalse);

      setAmount(tester, "valueEnd", "150.00");
      await tester.pump();
      expect(applyEnabled(tester), isTrue);
    });

    testWidgets("a saved range round-trips through Apply", (tester) async {
      final result = await runEditor(
        tester,
        field: mileage,
        existing: CustomFieldFilterCondition(
          customFieldId: mileage.id,
          type: api.CustomFieldType.CURRENCY,
          operation: api.FilterOperation.BETWEEN,
          value: [20.0, 150.0],
        ),
        act: (tester) async {
          expect(applyEnabled(tester), isTrue);
          expect(
              sentence(tester),
              "Shows receipts where Mileage Cost is between "
              "${formatFilterAmount(20)} and ${formatFilterAmount(150)}.");

          // The inputs, not only the seeded condition: initialAmount in,
          // valueTransformer out.
          final form = tester.state<FormBuilderState>(find.byType(FormBuilder));
          expect(readFilterAmount(form, "valueStart"), 20.0);
          expect(readFilterAmount(form, "valueEnd"), 150.0);

          await tester.tap(find.byKey(applyKey));
        },
      );

      expect(result!.removed, isFalse);
      expect(result.condition!.operation, api.FilterOperation.BETWEEN);
      expect(result.condition!.value, [20.0, 150.0]);
    });

    // A hidden input must not hand its old amount back when its operation
    // returns: the boxes look blank, so Apply would send an End nobody sees.
    testWidgets("an amount hidden by another operation does not come back",
        (tester) async {
      await openEditor(
        tester,
        field: mileage,
        existing: CustomFieldFilterCondition(
          customFieldId: mileage.id,
          type: api.CustomFieldType.CURRENCY,
          operation: api.FilterOperation.BETWEEN,
          value: [20.0, 150.0],
        ),
      );

      await tester.tap(operationChip(api.FilterOperation.EQUALS));
      await tester.pump();
      await tester.tap(operationChip(api.FilterOperation.BETWEEN));
      await tester.pump();

      setAmount(tester, "valueStart", "30.00");
      await tester.pump();

      expect(applyEnabled(tester), isFalse,
          reason: "End is blank, so the range is incomplete");
    });

    testWidgets("an untouched amount cannot be applied", (tester) async {
      // A blank field must not read as $0.00 in the summary, nor apply as one.
      await openEditor(tester, field: mileage);

      expect(applyEnabled(tester), isFalse);
      expect(sentence(tester), "Enter an amount to filter on Mileage Cost.");
    });
  });

  group("select", () {
    testWidgets("applies the picked option ids", (tester) async {
      final field = selectField(["Travel", "Meals", "Lodging"]);

      final result = await runEditor(tester, field: field, act: (tester) async {
        expect(applyEnabled(tester), isFalse);
        await tester.tap(find.byKey(const ValueKey("custom-field-filter-option-201")));
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey("custom-field-filter-option-202")));
        await tester.pump();
        expect(sentence(tester),
            "Shows receipts where Expense Type is Travel or Meals.");
        await tester.tap(find.byKey(applyKey));
      });

      expect(result!.condition!.value, [201, 202]);
    });

    testWidgets("two taps in one frame keep both options", (tester) async {
      final field = selectField(["Travel", "Meals", "Lodging"]);

      final result = await runEditor(tester, field: field, act: (tester) async {
        // No pump between: both callbacks run before the editor rebuilds.
        await tester.tap(find.byKey(const ValueKey("custom-field-filter-option-201")));
        await tester.tap(find.byKey(const ValueKey("custom-field-filter-option-202")));
        await tester.pump();
        await tester.tap(find.byKey(applyKey));
      });

      expect(result!.condition!.value, [201, 202]);
    });

    testWidgets("a long option list gets a search", (tester) async {
      final few = selectField(["A", "B", "C"]);
      await openEditor(tester, field: few);
      expect(find.byKey(const ValueKey("custom-field-filter-option-search")),
          findsNothing);

      await tester.pumpWidget(const SizedBox.shrink());
      final many = selectField(
          ["Travel", "Meals", "Lodging", "Fuel", "Parking", "Phone", "Other"]);
      await openEditor(tester, field: many);

      await tester.enterText(
          find.byKey(const ValueKey("custom-field-filter-option-search")),
          "fu");
      await tester.pump();
      expect(find.byKey(const ValueKey("custom-field-filter-option-204")),
          findsOneWidget);
      expect(find.byKey(const ValueKey("custom-field-filter-option-201")),
          findsNothing);

      await tester.enterText(
          find.byKey(const ValueKey("custom-field-filter-option-search")),
          "zzz");
      await tester.pump();
      expect(find.byKey(const ValueKey("custom-field-filter-option-no-match")),
          findsOneWidget);
    });
  });

  testWidgets("No is a value, and applies as false", (tester) async {
    final result =
        await runEditor(tester, field: reimbursable, act: (tester) async {
      await tester
          .tap(find.byKey(const ValueKey("custom-field-filter-boolean-no")));
      await tester.pump();
      await tester.tap(find.byKey(applyKey));
    });

    expect(result!.condition!.value, isFalse);
  });

  testWidgets("WITHIN_CURRENT_MONTH applies with no date", (tester) async {
    final result =
        await runEditor(tester, field: serviceDate, act: (tester) async {
      expect(applyEnabled(tester), isFalse);
      await tester
          .tap(operationChip(api.FilterOperation.WITHIN_CURRENT_MONTH));
      await tester.pump();
      expect(
          find.byKey(const ValueKey(
              "custom-field-filter-within-current-month-note")),
          findsOneWidget);
      await tester.tap(find.byKey(applyKey));
    });

    expect(result!.condition!.operation,
        api.FilterOperation.WITHIN_CURRENT_MONTH);
    expect(result.condition!.value, isNull);
  });

  testWidgets("text over the rune limit cannot be applied", (tester) async {
    await openEditor(tester, field: projectCode);

    await tester.enterText(
        find.byKey(const ValueKey("custom-field-filter-text")), "x" * 256);
    await tester.pump();

    expect(applyEnabled(tester), isFalse);
    expect(find.text("At most 255 characters"), findsOneWidget);
  });

  testWidgets("Remove says so rather than returning a condition",
      (tester) async {
    final result = await runEditor(
      tester,
      field: reimbursable,
      existing: const CustomFieldFilterCondition(
        customFieldId: 5,
        type: api.CustomFieldType.BOOLEAN,
        operation: api.FilterOperation.EQUALS,
        value: true,
      ),
      act: (tester) => tester.tap(find.byKey(removeKey)),
    );

    expect(result!.removed, isTrue);
    expect(result.condition, isNull);
  });

  group("with the keyboard up", () {
    // A modal bottom sheet does not avoid the keyboard by itself, so Apply
    // would sit under it while the user types the amount it is waiting for.
    const screenHeight = 800.0;
    const keyboard = 320.0;

    Future<Rect> applyRect(
      WidgetTester tester, {
      required double inset,
      Size size = const Size(400, screenHeight),
    }) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = size;
      tester.view.viewInsets = FakeViewPadding(bottom: inset);
      addTearDown(tester.view.reset);

      await openEditor(tester, field: mileage);
      return tester.getRect(find.byKey(applyKey));
    }

    testWidgets("Apply stays above it", (tester) async {
      final rect = await applyRect(tester, inset: keyboard);

      expect(rect.bottom, lessThanOrEqualTo(screenHeight - keyboard));
    });

    // A landscape phone leaves less height above the keyboard than a pinned
    // header and footer take together, so the header has to scroll away
    // rather than push the buttons under the keyboard.
    testWidgets("Apply stays above it on a short landscape screen",
        (tester) async {
      const landscape = Size(800, 400);
      const landscapeKeyboard = 240.0;

      final rect = await applyRect(tester,
          inset: landscapeKeyboard, size: landscape);

      expect(tester.takeException(), isNull);
      expect(rect.bottom,
          lessThanOrEqualTo(landscape.height - landscapeKeyboard));
      expect(find.byKey(removeKey).hitTestable(), findsOneWidget);
    });

    testWidgets("control: without it, Apply sits at the bottom",
        (tester) async {
      // Without this the case above would also pass for a sheet that was
      // never anywhere near the bottom of the screen.
      final rect = await applyRect(tester, inset: 0);

      expect(rect.bottom, greaterThan(screenHeight - keyboard));
    });
  });
}
