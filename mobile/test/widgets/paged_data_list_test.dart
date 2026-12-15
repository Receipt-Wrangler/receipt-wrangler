import 'dart:async';

import 'package:built_collection/built_collection.dart';
import 'package:dio/dio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:one_of/any_of.dart';
import 'package:openapi/openapi.dart' as api;
import 'package:receipt_wrangler_mobile/shared/widgets/paged_data_list.dart';

import '../helpers/receipt_form_test_helpers.dart';

/// Regression guard for the refresh path the receipt filter leans on.
///
/// `_totalCount` is an instance field that gates paging (`getNextPageKey`
/// returns null once the loaded items reach it). It used to survive a refresh,
/// so a page that came back with `totalCount: 0` left `0 >= 0` permanently true
/// and NO page was ever requested again. Sorting can never reach a zero total,
/// which is why this only surfaces once the list can be filtered.
void main() {
  api.PagedDataDataInner wrapUser(int id) =>
      (api.PagedDataDataInnerBuilder()
            ..anyOf = AnyOf1<api.UserView>(
                value: buildUserView(id: id, displayName: "User $id")))
          .build();

  api.PagedData page(List<int> ids, int totalCount) =>
      (api.PagedDataBuilder()
            ..data = ListBuilder<api.PagedDataDataInner>(ids.map(wrapUser))
            ..totalCount = totalCount)
          .build();

  Response<api.PagedData> respond(api.PagedData data) =>
      Response(requestOptions: RequestOptions(path: "/"), data: data);

  testWidgets(
      "a refresh after an empty result can load rows again",
      (tester) async {
    var responses = <Response<api.PagedData>>[
      respond(page(const [], 0)),
    ];
    VoidCallback? refresh;

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Column(children: [
          PagedDataList(
            onRefreshCallbackSet: (callback) => refresh = callback,
            noItemsFoundText: "No receipts found",
            listItemBuilder: (context, item, index) => Text(
                (item.anyOf.values.values.whereType<api.UserView>().first).displayName),
            getPagedDataFuture: (_) async => responses.removeAt(0),
          ),
        ]),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text("No receipts found"), findsOneWidget);

    // The filter is loosened: the next fetch has rows again.
    responses = [respond(page(const [1, 2], 2))];
    refresh!();
    await tester.pumpAndSettle();

    expect(find.text("User 1"), findsOneWidget,
        reason: "a stale totalCount of 0 would stop the list ever paging again");
    expect(find.text("User 2"), findsOneWidget);
    expect(find.text("No receipts found"), findsNothing);
  });

  testWidgets("a refresh between two non-empty results swaps the rows",
      (tester) async {
    var responses = <Response<api.PagedData>>[
      respond(page(const [1], 1)),
    ];
    VoidCallback? refresh;

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Column(children: [
          PagedDataList(
            onRefreshCallbackSet: (callback) => refresh = callback,
            noItemsFoundText: "No receipts found",
            listItemBuilder: (context, item, index) => Text(
                (item.anyOf.values.values.whereType<api.UserView>().first).displayName),
            getPagedDataFuture: (_) async => responses.removeAt(0),
          ),
        ]),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text("User 1"), findsOneWidget);

    responses = [respond(page(const [9], 1))];
    refresh!();
    await tester.pumpAndSettle();

    expect(find.text("User 9"), findsOneWidget);
    expect(find.text("User 1"), findsNothing);
  });
  group("onTotalCountChanged", () {
    /// Each fetch takes the next completer, so a test decides when, and in
    /// which order, responses land.
    Future<({List<Completer<Response<api.PagedData>>> pending, VoidCallback refresh, List<int> totals})>
        pumpGated(WidgetTester tester) async {
      final pending = <Completer<Response<api.PagedData>>>[];
      final totals = <int>[];
      VoidCallback? refresh;

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Column(children: [
            PagedDataList(
              onRefreshCallbackSet: (callback) => refresh = callback,
              onTotalCountChanged: totals.add,
              noItemsFoundText: "No receipts found",
              listItemBuilder: (context, item, index) => Text((item
                      .anyOf.values.values
                      .whereType<api.UserView>()
                      .first)
                  .displayName),
              getPagedDataFuture: (_) {
                final completer = Completer<Response<api.PagedData>>();
                pending.add(completer);
                return completer.future;
              },
            ),
          ]),
        ),
      ));
      await tester.pump();

      return (pending: pending, refresh: refresh!, totals: totals);
    }

    testWidgets("reports the total each response carries", (tester) async {
      final list = await pumpGated(tester);

      list.pending.single.complete(respond(page(const [1, 2], 2)));
      await tester.pumpAndSettle();

      expect(list.totals, [2]);
    });

    testWidgets("a response a refresh overtook reports nothing", (tester) async {
      // The receipts list prints "N receipts match" from this: the old
      // filter's total must not overwrite the new one when it lands late.
      final list = await pumpGated(tester);
      final stale = list.pending.single;

      list.refresh();
      await tester.pump();
      list.pending.last.complete(respond(page(const [9], 1)));
      await tester.pumpAndSettle();

      stale.complete(respond(page(const [1, 2, 3], 3)));
      await tester.pumpAndSettle();

      expect(list.totals, [1]);
      expect(find.text("User 9"), findsOneWidget);
      expect(find.text("User 1"), findsNothing);
    });
  });

  // infinite_scroll_pagination 5.1.1 starts a fetch only when the state it is
  // handed differs from the one it last built. A refresh that lands after the
  // first fetch started but before a frame showed it loading resets to exactly
  // the state already built, so nothing restarts the page and the dropped
  // fetch never finishes it: a spinner forever. The receipts list reaches this
  // when a catalog prune refreshes it within one frame of mounting.
  testWidgets("a refresh before the first page's loading frame still loads it",
      (tester) async {
    final pending = <Completer<Response<api.PagedData>>>[];
    VoidCallback? refresh;

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Column(children: [
          PagedDataList(
            onRefreshCallbackSet: (callback) => refresh = callback,
            noItemsFoundText: "No receipts found",
            listItemBuilder: (context, item, index) => Text((item
                    .anyOf.values.values
                    .whereType<api.UserView>()
                    .first)
                .displayName),
            getPagedDataFuture: (_) {
              final completer = Completer<Response<api.PagedData>>();
              pending.add(completer);
              return completer.future;
            },
          ),
        ]),
      ),
    ));
    expect(pending, hasLength(1), reason: "the first fetch has started");

    refresh!();
    await tester.pump();
    await tester.pump();

    expect(pending, hasLength(2), reason: "the refresh must refetch page 1");
    pending.last.complete(respond(page(const [9], 1)));
    pending.first.complete(respond(page(const [1], 1)));
    await tester.pumpAndSettle();

    expect(find.text("User 9"), findsOneWidget);
    expect(find.text("User 1"), findsNothing);
    expect(pending, hasLength(2), reason: "and nothing more");
  });

  testWidgets("control: an ordinary refresh fetches page 1 once",
      (tester) async {
    final pending = <Completer<Response<api.PagedData>>>[];
    VoidCallback? refresh;

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Column(children: [
          PagedDataList(
            onRefreshCallbackSet: (callback) => refresh = callback,
            noItemsFoundText: "No receipts found",
            listItemBuilder: (context, item, index) => Text((item
                    .anyOf.values.values
                    .whereType<api.UserView>()
                    .first)
                .displayName),
            getPagedDataFuture: (_) {
              final completer = Completer<Response<api.PagedData>>();
              pending.add(completer);
              return completer.future;
            },
          ),
        ]),
      ),
    ));
    pending.single.complete(respond(page(const [1], 1)));
    await tester.pumpAndSettle();

    refresh!();
    await tester.pump();
    await tester.pump();

    expect(pending, hasLength(2), reason: "one refetch, not two");
    pending.last.complete(respond(page(const [9], 1)));
    await tester.pumpAndSettle();
    expect(find.text("User 9"), findsOneWidget);
    expect(pending, hasLength(2));
  });
}
