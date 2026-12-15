import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:receipt_wrangler_mobile/groups/widgets/active_receipt_filter_bar.dart';
import 'package:receipt_wrangler_mobile/utils/receipt_filter_labels.dart';

/// The bar is presentational: it renders what it is handed and reports which
/// chip was removed. The list owns what a removal does.
void main() {
  const chips = <ReceiptFilterChip>[
    (key: "name", label: "Name contains Costco"),
    (key: "custom_5", label: "Reimbursable equals No"),
  ];

  Future<List<String>> pumpBar(
    WidgetTester tester, {
    List<ReceiptFilterChip> chips = chips,
    int? matchCount = 3,
  }) async {
    final calls = <String>[];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ActiveReceiptFilterBar(
          chips: chips,
          matchCount: matchCount,
          onRemove: (key) => calls.add("remove $key"),
          onClearAll: () => calls.add("clear"),
        ),
      ),
    ));
    return calls;
  }

  String matchText(WidgetTester tester) => tester
      .widget<Text>(find.byKey(const ValueKey("receipt-filter-match-count")))
      .data!;

  testWidgets("renders nothing without a filter", (tester) async {
    await pumpBar(tester, chips: const []);

    expect(find.byKey(const ValueKey("receipt-active-filter-bar")),
        findsNothing);
    expect(find.text("Clear filters"), findsNothing);
  });

  testWidgets("a chip per condition, each removable on its own",
      (tester) async {
    final calls = await pumpBar(tester);

    expect(find.text("Name contains Costco"), findsOneWidget);
    expect(find.text("Reimbursable equals No"), findsOneWidget);

    await tester.tap(find.byTooltip("Remove Reimbursable equals No"));
    expect(calls, ["remove custom_5"]);
  });

  testWidgets("Clear filters clears everything at once", (tester) async {
    final calls = await pumpBar(tester);

    await tester.tap(find.byKey(const ValueKey("receipt-filter-clear-all")));
    expect(calls, ["clear"]);
  });

  testWidgets("the match count reads naturally, and is blank while unknown",
      (tester) async {
    await pumpBar(tester, matchCount: 3);
    expect(matchText(tester), "3 receipts match");

    await pumpBar(tester, matchCount: 1);
    expect(matchText(tester), "1 receipt matches");

    await pumpBar(tester, matchCount: 0);
    expect(matchText(tester), "0 receipts match");

    // While a refetch is in flight the old filter's count would be wrong.
    await pumpBar(tester, matchCount: null);
    expect(matchText(tester), "");
  });
}
