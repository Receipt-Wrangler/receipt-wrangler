import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'pump.dart';
import 'receipt_filter_actions.dart';

/// Shared drivers for the custom-field filter e2e spec.
///
/// The condition is authored across three stacked surfaces -- the pushed filter
/// screen, the field picker sheet and the per-type editor sheet -- so each
/// transition goes through the same tap-flake handling as
/// `receipt_filter_actions.dart`, which these build on.
///
/// The custom field catalog is **install-wide**, so a shared backend can hold
/// enough fields to push a freshly seeded one below the picker's fold. Every
/// pick therefore types the field's stamped name into the picker's search box
/// first: filtering the list to one row is deterministic where scrolling it is
/// not.

Finder customFieldSection() =>
    find.byKey(const ValueKey('custom-field-filter-section'));

Finder addCustomFieldButton() =>
    find.byKey(const ValueKey('custom-field-filter-add'));

Finder customFieldRow(int customFieldId) =>
    find.byKey(ValueKey('custom-field-filter-row-$customFieldId'));

Finder customFieldOperationChip(String operationName) =>
    find.byKey(ValueKey('custom-field-filter-operation-$operationName'));

Finder customFieldOption(int optionId) =>
    find.byKey(ValueKey('custom-field-filter-option-$optionId'));

/// The receipts-list chip for a custom field's condition.
Finder customFieldChip(int customFieldId) =>
    find.byKey(ValueKey('receipt-active-filter-chip-custom_$customFieldId'));

Finder clearFiltersButton() =>
    find.byKey(const ValueKey('receipt-filter-clear-all'));

/// The "N receipts match" line under the chips, reading exactly [text].
Finder matchCount(String text) => find.byWidgetPredicate(
      (w) =>
          w is Text &&
          w.key == const ValueKey('receipt-filter-match-count') &&
          w.data == text,
    );

/// Scrolls [finder] into its viewport, then taps it once it is hittable.
///
/// The filter screen is one `ListView`: with several custom rows applied, the
/// section's "Add Custom Field" link sits below a 720px-high window, and
/// [settleTap]'s hittable wait alone would time out on it.
Future<void> scrollToAndTap(WidgetTester tester, Finder finder) async {
  await pumpUntilFound(tester, finder);
  await tester.ensureVisible(finder);
  // ensureVisible does not pump; without this the tap is computed against
  // pre-scroll geometry.
  await drainFrames(tester);
  await settleTap(tester, finder);
}

/// "Add Custom Field" -> search for [fieldName] -> tick it -> Done.
///
/// Picking exactly one field opens its editor straight away, so this returns
/// with the editor mounted.
Future<void> addCustomFieldCondition(
  WidgetTester tester, {
  required int customFieldId,
  required String fieldName,
}) async {
  // With no catalog cached the section shows a loading line until the fetch
  // lands, and only then the link. A cached catalog shows the link at once.
  await scrollToAndTap(tester, addCustomFieldButton());

  final search = find.byKey(const ValueKey('custom-field-picker-search'));
  await pumpUntilFound(tester, search.hitTestable());
  await drainFrames(tester);
  await tester.enterText(search, fieldName);
  await drainFrames(tester);

  await settleTap(
      tester, find.byKey(ValueKey('custom-field-picker-row-$customFieldId')));
  await settleTap(tester, find.byKey(const ValueKey('custom-field-picker-done')));

  await pumpUntilFound(
      tester, find.byKey(const ValueKey('custom-field-filter-apply')));
  await drainFrames(tester);
}

/// Taps the editor's "Apply" and returns once [customFieldId]'s row is on the
/// filter screen. Waiting for the button to be *enabled* first doubles as proof
/// the authored value reached the editor's state.
Future<void> applyCustomFieldEditor(
  WidgetTester tester,
  int customFieldId,
) async {
  const key = ValueKey('custom-field-filter-apply');
  await pumpUntilFound(tester, enabledFilledButton(key));
  await drainFrames(tester);
  await tester.tap(find.byKey(key));
  await pumpUntilGone(tester, find.byKey(key));
  await pumpUntilFound(tester, customFieldRow(customFieldId));
  await drainFrames(tester);
}

/// Fills Flutter's single-date picker via its **text entry** mode, for the same
/// reasons `receipt_filter_test.dart`'s range driver does: the calendar's day
/// cells are unkeyed repeats, while the text mode is deterministic. Dates parse
/// as US `mm/dd/yyyy` under the default Material localizations.
Future<void> pickSingleDate(WidgetTester tester, String date) async {
  final dialog = find.byType(DatePickerDialog);
  await pumpUntilFound(tester, dialog);
  await drainFrames(tester);

  await settleTap(
    tester,
    find.descendant(of: dialog, matching: find.byTooltip('Switch to input')),
  );
  await drainFrames(tester, frames: 8, milliseconds: 50);

  final field = find.descendant(of: dialog, matching: find.byType(TextField));
  await pumpUntilFound(tester, field);
  await tester.enterText(field, date);
  await tester.pump();

  await settleTap(
    tester,
    find.descendant(
        of: dialog, matching: find.widgetWithText(TextButton, 'OK')),
  );
  await pumpUntilGone(tester, dialog);
  await drainFrames(tester);
}
