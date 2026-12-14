import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:receipt_wrangler_mobile/theme/app_theme.dart';

/// A date picker's text entry is where field error text meets the raised
/// dialog surface. The theme test asserts the colour; this pins that both
/// pickers actually render it -- the range picker builds its own
/// `InputDecoration` and ignores `datePickerTheme.inputDecorationTheme`.
void main() {
  final dark = buildAppDarkTheme();
  final errorText = dark.inputDecorationTheme.errorStyle?.color;

  Future<void> openPicker(
    WidgetTester tester,
    void Function(BuildContext context) open,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: dark,
        home: Builder(
          builder:
              (context) => Scaffold(
                body: TextButton(
                  onPressed: () => open(context),
                  child: const Text("open"),
                ),
              ),
        ),
      ),
    );
    await tester.tap(find.text("open"));
    await tester.pumpAndSettle();
  }

  // The error red is 4.22:1 on the dialog; the text has to be the lighter step.
  void expectLighterErrorText(WidgetTester tester) {
    final rendered =
        tester.widget<Text>(find.text("Invalid format.").first).style?.color;
    expect(rendered, isNot(dark.colorScheme.error));
    expect(rendered, errorText);
  }

  testWidgets("the date picker's text entry", (tester) async {
    await openPicker(
      tester,
      (context) => showDatePicker(
        context: context,
        initialEntryMode: DatePickerEntryMode.input,
        firstDate: DateTime(2000),
        lastDate: DateTime(2030),
      ),
    );

    await tester.enterText(find.byType(TextField), "not a date");
    await tester.tap(find.text("OK"));
    await tester.pumpAndSettle();

    expectLighterErrorText(tester);
  });

  testWidgets("the date range picker's text entry", (tester) async {
    await openPicker(
      tester,
      (context) => showDateRangePicker(
        context: context,
        initialEntryMode: DatePickerEntryMode.input,
        firstDate: DateTime(2000),
        lastDate: DateTime(2030),
      ),
    );

    await tester.enterText(find.byType(TextField).first, "not a date");
    await tester.tap(find.text("OK"));
    await tester.pumpAndSettle();

    expectLighterErrorText(tester);
  });
}
