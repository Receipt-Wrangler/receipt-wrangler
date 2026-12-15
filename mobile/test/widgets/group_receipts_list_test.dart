import 'dart:async';

import 'package:built_collection/built_collection.dart';
import 'package:dio/dio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';
import 'package:openapi/openapi.dart' as api;
import 'package:provider/provider.dart';
import 'package:receipt_wrangler_mobile/client/client.dart';
import 'package:receipt_wrangler_mobile/groups/widgets/group_receipts_list.dart';
import 'package:receipt_wrangler_mobile/shared/widgets/paged_data_list.dart';
import 'package:receipt_wrangler_mobile/utils/receipt_custom_field_filter.dart';
import 'package:receipt_wrangler_mobile/utils/receipt_date_filter.dart';
import 'package:receipt_wrangler_mobile/utils/receipt_filter.dart';

import '../helpers/custom_field_filter_test_helpers.dart';
import '../helpers/receipt_filter_widget_helpers.dart';
import '../helpers/receipt_form_test_helpers.dart';
import '../helpers/receipt_summary_test_helpers.dart';
import '../helpers/widget_test_helpers.dart';

class _MockOpenapi extends Mock implements api.Openapi {}

class _MockReceiptApi extends Mock implements api.ReceiptApi {}

class _MockCustomFieldApi extends Mock implements api.CustomFieldApi {}

/// The list is the only thing that knows how to refetch, and it learns that the
/// filter changed from a ReceiptListModel notification. These cases pin that
/// wiring plus the group-change reset, both of which are invisible until they
/// go wrong.
void main() {
  setUpAll(() {
    registerCustomCurrencyForTests();
    registerFallbackValue((api.ReceiptPagedRequestCommandBuilder()
          ..page = 1
          ..pageSize = 10)
        .build());
    registerFallbackValue(api.ReceiptSummaryCommandBuilder().build());
    registerFallbackValue(anyPagedRequestCommand());
  });

  const nameCondition = ReceiptFilterCondition(
      operation: api.FilterOperation.CONTAINS, value: "Costco");

  late _MockOpenapi mockClient;
  late _MockReceiptApi mockReceiptApi;
  late _MockCustomFieldApi mockCustomFieldApi;

  /// What the custom field catalog endpoint returns.
  late List<api.CustomField> catalogResponse;

  /// Holds catalog responses until completed. A real lookup is a network round
  /// trip, so the list's first page has rendered by the time it lands; a mock
  /// answering within the same frame would refresh the list mid-first-fetch,
  /// a race the pagination package does not recover from and the app never
  /// reaches.
  Completer<void>? catalogGate;

  /// The `totalCount` every list page reports.
  late int listTotal;
  late List<api.ReceiptPagedRequestCommand> requests;
  late List<({int groupId, api.ReceiptSummaryCommand command})> summaryRequests;
  late api.ReceiptSummary summaryResponse;

  /// Makes the NEXT summary request fail, for the degradation cases.
  late bool summaryShouldFail;

  /// Holds a summary request open so a test can assert what is on screen WHILE it is in
  /// flight. pumpAndSettle would never return with one of these outstanding, so every test
  /// that sets it must complete it before it ends.
  Completer<void>? summaryGate;

  setUp(() {
    // Deliberately no save-and-restore of the real client: reading
    // OpenApiClient.client triggers its lazy `Openapi()` construction, whose
    // "/api" baseUrl Dio rejects off-web. Each test file gets its own isolate,
    // so swapping in a fresh mock per test is enough isolation.
    mockClient = _MockOpenapi();
    mockReceiptApi = _MockReceiptApi();
    mockCustomFieldApi = _MockCustomFieldApi();
    catalogResponse = [];
    catalogGate = null;
    listTotal = 0;
    requests = [];
    summaryRequests = [];
    summaryResponse = buildReceiptSummary(
      overall: buildSummaryRow(receiptCount: 3, total: '30.00'),
    );
    summaryShouldFail = false;
    summaryGate = null;

    when(() => mockReceiptApi.getReceiptSummaryForGroup(
          groupId: any(named: "groupId"),
          receiptSummaryCommand: any(named: "receiptSummaryCommand"),
        )).thenAnswer((invocation) async {
      summaryRequests.add((
        groupId: invocation.namedArguments[#groupId] as int,
        command: invocation.namedArguments[#receiptSummaryCommand]
            as api.ReceiptSummaryCommand,
      ));

      // Both are captured at REQUEST time, not after the gate: a test that holds one
      // request open and lets a second overtake it flips these in between, and a gated
      // request must still behave the way it was dispatched.
      final gate = summaryGate;
      final shouldFail = summaryShouldFail;

      if (gate != null) {
        await gate.future;
      }

      if (shouldFail) {
        throw DioException(requestOptions: RequestOptions(path: "/"));
      }

      return Response(
        requestOptions: RequestOptions(path: "/"),
        data: summaryResponse,
      );
    });

    when(() => mockClient.getReceiptApi()).thenReturn(mockReceiptApi);
    when(() => mockClient.getCustomFieldApi()).thenReturn(mockCustomFieldApi);
    when(() => mockCustomFieldApi.getPagedCustomFields(
          pagedRequestCommand: any(named: "pagedRequestCommand"),
        )).thenAnswer((_) async {
      final gate = catalogGate;
      if (gate != null) {
        await gate.future;
      }
      return customFieldCatalogResponse(catalogResponse);
    });
    when(() => mockReceiptApi.getReceiptsForGroup(
          groupId: any(named: "groupId"),
          receiptPagedRequestCommand:
              any(named: "receiptPagedRequestCommand"),
        )).thenAnswer((invocation) async {
      requests.add(invocation.namedArguments[#receiptPagedRequestCommand]
          as api.ReceiptPagedRequestCommand);

      return Response(
        requestOptions: RequestOptions(path: "/"),
        data: (api.PagedDataBuilder()
              ..data = ListBuilder<api.PagedDataDataInner>()
              ..totalCount = listTotal)
            .build(),
      );
    });

    OpenApiClient.client = mockClient;
  });

  tearDown(() => OpenApiClient.client = _MockOpenapi());

  Map<String, dynamic> filterOf(api.ReceiptPagedRequestCommand command) =>
      Map<String, dynamic>.from(api.standardSerializers.serializeWith(
          api.ReceiptPagedRequestFilter.serializer, command.filter!) as Map);

  Future<ReceiptFilterHarness> pumpList(
    WidgetTester tester, {
    required GoRouter router,
    /// Pass one to seed an applied filter *before* the list mounts -- the only
    /// way to reach the "mounted straight into another group" case, which is
    /// how every real group switch arrives (see the group-change tests below).
    ReceiptFilterHarness? harness,
  }) async {
    harness ??= buildReceiptFilterHarness();

    await tester.pumpWidget(MultiProvider(
      providers: receiptFilterProviders(harness),
      child: MaterialApp.router(routerConfig: router),
    ));
    await tester.pumpAndSettle();

    return harness;
  }

  /// A harness whose Household group has opted into the summary. The default harness
  /// leaves it off, which is what makes "no request when not opted in" the baseline that
  /// every other test in this file already asserts by never stubbing the endpoint.
  ReceiptFilterHarness harnessWithSummary({
    bool householdEnabled = true,
    bool officeEnabled = false,
    bool allGroupEnabled = false,
  }) {
    final harness = buildReceiptFilterHarness();
    harness.groupModel.setGroups([
      buildGroup(
          id: ReceiptFilterHarness.allGroupId,
          name: "All",
          isAllGroup: true,
          receiptSummaryEnabled: allGroupEnabled),
      buildGroup(
          id: ReceiptFilterHarness.householdId,
          name: "Household",
          receiptSummaryEnabled: householdEnabled),
      buildGroup(
          id: ReceiptFilterHarness.officeId,
          name: "Office",
          receiptSummaryEnabled: officeEnabled),
    ]);
    return harness;
  }

  GoRouter routerFor(String location) => GoRouter(
        initialLocation: location,
        routes: [
          GoRoute(
            path: "/groups/:groupId/receipts",
            builder: (context, state) =>
                const Scaffold(body: GroupReceiptsList()),
          ),
        ],
      );

  testWidgets("the first fetch carries an empty filter", (tester) async {
    // An unfiltered list must send the request it always did.
    await pumpList(tester,
        router: routerFor("/groups/${ReceiptFilterHarness.householdId}/receipts"));

    expect(requests, hasLength(1));
    expect(filterOf(requests.single), isEmpty);
  });

  testWidgets("applying a filter refetches, once, with the conditions",
      (tester) async {
    final harness = await pumpList(tester,
        router: routerFor("/groups/${ReceiptFilterHarness.householdId}/receipts"));
    requests.clear();

    harness.receiptListModel.setFilter({"name": nameCondition}, true, groupId: "${ReceiptFilterHarness.householdId}");
    await tester.pumpAndSettle();

    expect(requests, hasLength(1),
        reason: "one notification must mean one refetch");
    expect(filterOf(requests.single),
        {"name": {"operation": "CONTAINS", "value": "Costco"}});
  });

  testWidgets("a silent filter write does not refetch", (tester) async {
    // notify: false is how the group reset clears without a rebuild mid-frame.
    final harness = await pumpList(tester,
        router: routerFor("/groups/${ReceiptFilterHarness.householdId}/receipts"));
    requests.clear();

    harness.receiptListModel.setFilter({"name": nameCondition}, false, groupId: "${ReceiptFilterHarness.householdId}");
    await tester.pumpAndSettle();

    expect(requests, isEmpty);
  });

  testWidgets("a sort change still refetches through its own path",
      (tester) async {
    await pumpList(tester,
        router: routerFor("/groups/${ReceiptFilterHarness.householdId}/receipts"));
    requests.clear();

    await tester.tap(find.text("Added At"));
    await tester.pumpAndSettle();
    await tester.tap(find.text("Sort by Amount"));
    await tester.pumpAndSettle();

    expect(requests, hasLength(1),
        reason: "the sort setters pass notify: false, so this must not "
            "also fire the filter listener");
    expect(requests.single.orderBy, "amount");
  });

  testWidgets("changing group clears the filter and refetches", (tester) async {
    final router =
        routerFor("/groups/${ReceiptFilterHarness.householdId}/receipts");
    final harness = await pumpList(tester, router: router);

    harness.receiptListModel.setFilter({"name": nameCondition}, true, groupId: "${ReceiptFilterHarness.householdId}");
    await tester.pumpAndSettle();
    requests.clear();

    router.go("/groups/${ReceiptFilterHarness.officeId}/receipts");
    await tester.pumpAndSettle();

    // A filter holding the previous group's category, tag and user ids matches
    // nothing here, and would leave the badge counting invisible conditions.
    expect(harness.hasActiveFilter, isFalse);
    expect(requests, isNotEmpty);
    expect(filterOf(requests.last), isEmpty);
  });

  testWidgets(
      "a list mounted into another group clears the filter before it fetches",
      (tester) async {
    // The case the shipped guard missed. The app offers no lateral group
    // switch -- every real one goes out through /groups and back in, which
    // destroys this widget's State. So the list arrives in the new group with
    // no memory of the old one, and a widget-local "last group I saw" is null
    // exactly when the clear is needed. The filter's own scope is what makes
    // this reachable.
    final harness = buildReceiptFilterHarness();
    harness.receiptListModel.setFilter({"name": nameCondition}, false,
        groupId: "${ReceiptFilterHarness.householdId}");

    await pumpList(tester,
        harness: harness,
        router: routerFor("/groups/${ReceiptFilterHarness.officeId}/receipts"));

    expect(harness.hasActiveFilter, isFalse);
    expect(requests, hasLength(1),
        reason: "the clear must land before the first fetch, not cause a "
            "second one");
    expect(filterOf(requests.single), isEmpty);
  });

  testWidgets("a list remounted into the SAME group keeps the filter",
      (tester) async {
    // The mirror image, and why the scope cannot simply be "clear on mount":
    // a round trip to a receipt tears this list down and rebuilds it too.
    final harness = buildReceiptFilterHarness();
    harness.receiptListModel.setFilter({"name": nameCondition}, false,
        groupId: "${ReceiptFilterHarness.householdId}");

    await pumpList(tester,
        harness: harness,
        router:
            routerFor("/groups/${ReceiptFilterHarness.householdId}/receipts"));

    expect(harness.hasActiveFilter, isTrue);
    expect(filterOf(requests.single),
        {"name": {"operation": "CONTAINS", "value": "Costco"}});
  });

  testWidgets("the empty state names the filter when one is applied",
      (tester) async {
    final harness = await pumpList(tester,
        router: routerFor("/groups/${ReceiptFilterHarness.householdId}/receipts"));

    expect(find.text("No receipts found"), findsOneWidget);

    harness.receiptListModel.setFilter({"name": nameCondition}, true, groupId: "${ReceiptFilterHarness.householdId}");
    await tester.pumpAndSettle();

    expect(find.text("No receipts match this filter"), findsOneWidget);
  });

  /// The summary rides the same refresh contract as the desktop's, and the point of it
  /// is what it does NOT do: sorting and paging change neither the filter nor the
  /// figures, so an unpaged aggregate must not be refetched for either.
  group('the receipt summary', () {
    String householdRoute() =>
        "/groups/${ReceiptFilterHarness.householdId}/receipts";

    testWidgets('is fetched once on mount, with an empty filter', (tester) async {
      await pumpList(tester,
          router: routerFor(householdRoute()), harness: harnessWithSummary());

      expect(summaryRequests, hasLength(1));
      expect(summaryRequests.single.groupId, ReceiptFilterHarness.householdId);
      // A real group configures itself, so the key is OMITTED -- naming another group
      // is a 400 and naming its own is merely redundant.
      expect(summaryRequests.single.command.configurationGroupId, isNull);
      expect(find.byKey(const ValueKey('receipt-summary')), findsOneWidget);
    });

    testWidgets('is not fetched for a group that never opted in', (tester) async {
      await pumpList(tester,
          router: routerFor(householdRoute()),
          harness: harnessWithSummary(householdEnabled: false));

      expect(summaryRequests, isEmpty);
      expect(find.byKey(const ValueKey('receipt-summary')), findsNothing);
    });

    testWidgets('applying a filter refetches it, once, with the conditions',
        (tester) async {
      final harness = await pumpList(tester,
          router: routerFor(householdRoute()), harness: harnessWithSummary());
      summaryRequests.clear();

      harness.receiptListModel.setFilter({"name": nameCondition}, true,
          groupId: "${ReceiptFilterHarness.householdId}");
      await tester.pumpAndSettle();

      expect(summaryRequests, hasLength(1));
      final filter = Map<String, dynamic>.from(api.standardSerializers.serializeWith(
          api.ReceiptPagedRequestFilter.serializer,
          summaryRequests.single.command.filter!) as Map);
      expect(filter, {
        "name": {"operation": "CONTAINS", "value": "Costco"}
      });
    });

    // The single most valuable case here. The sort setters pass notify: false and call
    // the list's own refresh callback, so the summary must not be on that path at all.
    testWidgets('a sort change refetches the list but NOT the summary', (tester) async {
      await pumpList(tester,
          router: routerFor(householdRoute()), harness: harnessWithSummary());
      requests.clear();
      summaryRequests.clear();

      await tester.tap(find.text("Added At"));
      await tester.pumpAndSettle();
      await tester.tap(find.text("Sort by Amount"));
      await tester.pumpAndSettle();

      expect(requests, hasLength(1), reason: "the list still refetches");
      expect(summaryRequests, isEmpty,
          reason: "sorting changes the order of the result set, not its membership");
    });

    testWidgets('a group change refetches it for the new group', (tester) async {
      final router = routerFor(householdRoute());
      await pumpList(tester,
          router: router,
          harness: harnessWithSummary(officeEnabled: true));
      summaryRequests.clear();

      router.go("/groups/${ReceiptFilterHarness.officeId}/receipts");
      await tester.pumpAndSettle();

      expect(summaryRequests, hasLength(1));
      expect(summaryRequests.single.groupId, ReceiptFilterHarness.officeId);
    });

    // Mobile deliberately diverges from the desktop here: desktop keeps the last good
    // figures because its HTTP interceptor reports the failure, and mobile has no
    // interceptor at all -- so keeping them would show the PREVIOUS filter's totals beside
    // the new filter's list with nothing to say they are stale.
    testWidgets('a failed refresh clears the figures rather than showing the old filter\'s',
        (tester) async {
      final harness = await pumpList(tester,
          router: routerFor(householdRoute()), harness: harnessWithSummary());
      expect(find.byKey(const ValueKey('receipt-summary')), findsOneWidget);

      summaryShouldFail = true;
      harness.receiptListModel.setFilter({"name": nameCondition}, true,
          groupId: "${ReceiptFilterHarness.householdId}");
      await tester.pumpAndSettle();

      expect(summaryRequests, hasLength(2), reason: "the filter change did ask");
      expect(find.byKey(const ValueKey('receipt-summary')), findsNothing,
          reason: "showing nothing beats showing the previous filter's totals");
    });

    // A failure must not clear figures a NEWER request has already painted -- the same
    // staleness guard the success path uses, which is why the clear sits behind it rather
    // than in front. Mirrors 'a pending response cannot repaint after a skip supersedes
    // it' below, with the superseded request failing instead of succeeding.
    testWidgets('a stale failure leaves a newer response\'s figures alone', (tester) async {
      final gate = Completer<Response<api.ReceiptSummary>>();
      var call = 0;
      when(() => mockReceiptApi.getReceiptSummaryForGroup(
            groupId: any(named: "groupId"),
            receiptSummaryCommand: any(named: "receiptSummaryCommand"),
          )).thenAnswer((_) {
        call += 1;
        // Household's request hangs and will fail; Office's answers straight away.
        return call == 1
            ? gate.future
            : Future.value(Response(
                requestOptions: RequestOptions(path: "/"),
                data: buildReceiptSummary(
                    overall: buildSummaryRow(receiptCount: 3, total: '30.00')),
              ));
      });

      final router = routerFor(householdRoute());
      await pumpList(tester,
          router: router, harness: harnessWithSummary(officeEnabled: true));

      router.go("/groups/${ReceiptFilterHarness.officeId}/receipts");
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('receipt-summary')), findsOneWidget,
          reason: "Office's figures are on screen");

      // Household's request only now fails.
      gate.completeError(DioException(requestOptions: RequestOptions(path: "/")));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('receipt-summary')), findsOneWidget,
          reason: "the superseded failure must not clear the newer figures");
    });

    testWidgets('renders nothing for an enabled: false response', (tester) async {
      summaryResponse = buildReceiptSummary(enabled: false);
      await pumpList(tester,
          router: routerFor(householdRoute()), harness: harnessWithSummary());

      // The request still goes out -- gating on the client's cached settings would render
      // a stale block when an admin has just changed the configuration.
      expect(summaryRequests, hasLength(1));
      expect(find.byKey(const ValueKey('receipt-summary')), findsNothing);
    });

    testWidgets('a failed summary leaves the list working', (tester) async {
      when(() => mockReceiptApi.getReceiptSummaryForGroup(
            groupId: any(named: "groupId"),
            receiptSummaryCommand: any(named: "receiptSummaryCommand"),
          )).thenThrow(DioException(requestOptions: RequestOptions(path: "/")));

      await pumpList(tester,
          router: routerFor(householdRoute()), harness: harnessWithSummary());

      expect(tester.takeException(), isNull);
      expect(find.byType(PagedDataList), findsOneWidget);
      expect(find.byKey(const ValueKey('receipt-summary')), findsNothing);
    });

    /// The skip branch bumps the sequence too, so a decision NOT to ask still supersedes
    /// whatever is in flight. Without that, leaving a summary-enabled group for one
    /// without a summary lets the old group's response land after the block was cleared
    /// and repaint its figures over the new group's list.
    testWidgets('a pending response cannot repaint after a skip supersedes it',
        (tester) async {
      final gate = Completer<Response<api.ReceiptSummary>>();
      when(() => mockReceiptApi.getReceiptSummaryForGroup(
            groupId: any(named: "groupId"),
            receiptSummaryCommand: any(named: "receiptSummaryCommand"),
          )).thenAnswer((_) => gate.future);

      final router = routerFor(householdRoute());
      await pumpList(tester,
          router: router,
          // Office has no summary, so arriving there is the "skip" decision.
          harness: harnessWithSummary(officeEnabled: false));

      router.go("/groups/${ReceiptFilterHarness.officeId}/receipts");
      await tester.pumpAndSettle();

      // Household's request only now comes back.
      gate.complete(Response(
        requestOptions: RequestOptions(path: "/"),
        data: buildReceiptSummary(
            overall: buildSummaryRow(receiptCount: 3, total: '30.00')),
      ));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('receipt-summary')), findsNothing,
          reason: "the superseded response must not paint another group's figures");
    });

    group('placement', () {
      Future<ReceiptFilterHarness> pumpAt(
          WidgetTester tester, api.ReceiptSummaryPosition position) async {
        summaryResponse = buildReceiptSummary(
          position: position,
          overall: buildSummaryRow(receiptCount: 3, total: '30.00'),
        );
        return pumpList(tester,
            router: routerFor(householdRoute()), harness: harnessWithSummary());
      }

      // Geometry, not a slot key: it tests the thing rather than a label for it.
      testWidgets('BOTTOM puts the bar under the list', (tester) async {
        await pumpAt(tester, api.ReceiptSummaryPosition.BOTTOM);

        expect(
          tester.getTopLeft(find.byKey(const ValueKey('receipt-summary'))).dy,
          greaterThan(tester.getTopLeft(find.byType(PagedDataList)).dy),
        );
      });

      testWidgets('TOP puts the bar above the list', (tester) async {
        await pumpAt(tester, api.ReceiptSummaryPosition.TOP);

        expect(
          tester.getTopLeft(find.byKey(const ValueKey('receipt-summary'))).dy,
          lessThan(tester.getTopLeft(find.byType(PagedDataList)).dy),
        );
      });

      /// The four-slot Column guard. Column matches children by index and runtime type,
      /// so moving one bar between slots would shift PagedDataList's index, fail
      /// Widget.canUpdate and silently discard its State -- losing every loaded page and
      /// refetching page 1. This fails against that implementation.
      testWidgets('flipping the position does not reset the paged list',
          (tester) async {
        final harness = await pumpAt(tester, api.ReceiptSummaryPosition.TOP);
        final listRequestsBefore = requests.length;
        final pagedStateBefore = tester.state(find.byType(PagedDataList));

        summaryResponse = buildReceiptSummary(
          position: api.ReceiptSummaryPosition.BOTTOM,
          overall: buildSummaryRow(receiptCount: 3, total: '30.00'),
        );
        // A filter apply is the cheapest way to drive a fresh summary response through
        // the real path; it refetches the list exactly once, which is accounted for.
        harness.receiptListModel.setFilter({"name": nameCondition}, true,
            groupId: "${ReceiptFilterHarness.householdId}");
        await tester.pumpAndSettle();

        expect(
          tester.getTopLeft(find.byKey(const ValueKey('receipt-summary'))).dy,
          greaterThan(tester.getTopLeft(find.byType(PagedDataList)).dy),
          reason: 'the bar moved to the other slot',
        );
        // State IDENTITY, not a request count: a discarded State is reconstructed
        // immediately and its refetch is easy to mistake for the filter's own.
        expect(identical(tester.state(find.byType(PagedDataList)), pagedStateBefore),
            isTrue,
            reason: 'PagedDataList kept its index, so it kept its State -- and with it '
                'the paging controller, every loaded page and _totalCount');
        expect(requests.length, listRequestsBefore + 1,
            reason: 'the filter refetch, and nothing else');
      });
    });

    group('on the All group', () {
      String allRoute() => "/groups/${ReceiptFilterHarness.allGroupId}/receipts";

      testWidgets('borrows the first enabled group\'s configuration', (tester) async {
        await pumpList(tester,
            router: routerFor(allRoute()),
            harness: harnessWithSummary(officeEnabled: true));

        expect(summaryRequests, hasLength(1));
        expect(summaryRequests.single.groupId, ReceiptFilterHarness.allGroupId);
        // Household sorts before Office.
        expect(summaryRequests.single.command.configurationGroupId,
            ReceiptFilterHarness.householdId);
      });

      testWidgets('asks for nothing when no member group has one', (tester) async {
        await pumpList(tester,
            router: routerFor(allRoute()),
            harness: harnessWithSummary(householdEnabled: false));

        expect(summaryRequests, isEmpty);
      });

      testWidgets('a chip pick refetches the summary only', (tester) async {
        await pumpList(tester,
            router: routerFor(allRoute()),
            harness: harnessWithSummary(officeEnabled: true));
        requests.clear();
        summaryRequests.clear();

        await tester.tap(
            find.byKey(const ValueKey('receipt-summary-config-group-'
                '${ReceiptFilterHarness.officeId}')));
        await tester.pumpAndSettle();

        expect(summaryRequests, hasLength(1));
        expect(summaryRequests.single.command.configurationGroupId,
            ReceiptFilterHarness.officeId);
        expect(requests, isEmpty,
            reason: 'a configuration pick changes the breakdown shape, not the data');
      });

      // The pick is written with notify: false so it cannot reach _refreshForFilterChange
      // and refetch the list -- which leaves setState as the only thing that can repaint
      // the chips. ReceiptSummaryBar reads selectedConfigGroupId off its widget, so
      // without it the tapped chip stays unhighlighted for the whole round trip, and
      // forever if the request fails.
      testWidgets('the tapped chip highlights before the response lands', (tester) async {
        await pumpList(tester,
            router: routerFor(allRoute()),
            harness: harnessWithSummary(officeEnabled: true));

        // Hold the pick's request open so the only thing that can have repainted the
        // chips is the tap itself.
        final gate = Completer<void>();
        summaryGate = gate;

        await tester.tap(
            find.byKey(const ValueKey('receipt-summary-config-group-'
                '${ReceiptFilterHarness.officeId}')));
        await tester.pump();

        final tapped = tester.widget<ChoiceChip>(
            find.byKey(const ValueKey('receipt-summary-config-group-'
                '${ReceiptFilterHarness.officeId}')));
        final previous = tester.widget<ChoiceChip>(
            find.byKey(const ValueKey('receipt-summary-config-group-'
                '${ReceiptFilterHarness.householdId}')));

        expect(tapped.selected, isTrue,
            reason: 'the pick must show immediately, not when the response lands');
        expect(previous.selected, isFalse);

        gate.complete();
        await tester.pumpAndSettle();
      });
    });
  });

  group("the quick date control", () {
    const householdId = "${ReceiptFilterHarness.householdId}";
    final thisMonth = monthOfDate(DateTime.now());

    /// The `{operation, value}` the request carried for [key].
    Map<String, dynamic>? fieldOf(
            api.ReceiptPagedRequestCommand command, String key) =>
        filterOf(command)[key] == null
            ? null
            : Map<String, dynamic>.from(filterOf(command)[key] as Map);

    testWidgets("starts on All time, pointed at Receipt Date",
        (tester) async {
      final harness = await pumpList(tester,
          router: routerFor("/groups/$householdId/receipts"));

      expect(find.text("All time"), findsOneWidget);
      expect(find.text("On Receipt Date"), findsOneWidget);
      expect(harness.receiptListModel.quickDateField, "date");
    });

    testWidgets("stepping back writes a whole month and refetches once",
        (tester) async {
      final harness = await pumpList(tester,
          router: routerFor("/groups/$householdId/receipts"));
      requests.clear();

      await tester.tap(find.byKey(const ValueKey("receipt-month-prev")));
      await tester.pumpAndSettle();

      final lastMonth = shiftMonth(thisMonth, -1);
      expect(requests, hasLength(1),
          reason: "one tap must mean one refetch");
      expect(fieldOf(requests.single, "date")?["operation"], "BETWEEN");
      expect(
          harness.receiptListModel.filter["date"]?.value,
          monthFilterCondition(lastMonth).value);
      expect(find.text(filterMonthLabel(lastMonth)), findsOneWidget);
    });

    testWidgets("the arrows step in opposite directions from All time",
        (tester) async {
      // Both seed from today, so without the delta they would land on the same
      // month and one arrow would look broken.
      final harness = await pumpList(tester,
          router: routerFor("/groups/$householdId/receipts"));

      await tester.tap(find.byKey(const ValueKey("receipt-month-prev")));
      await tester.pumpAndSettle();
      final back = harness.receiptListModel.filter["date"]!.value;

      harness.receiptListModel.clearFilter(true);
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey("receipt-month-next")));
      await tester.pumpAndSettle();

      expect(harness.receiptListModel.filter["date"]!.value, isNot(back));
    });

    testWidgets("stepping a month replaces the condition rather than adding",
        (tester) async {
      final harness = await pumpList(tester,
          router: routerFor("/groups/$householdId/receipts"));
      harness.receiptListModel.setFilter({
        "date": ReceiptFilterCondition(
            operation: api.FilterOperation.GREATER_THAN,
            value: DateTime(2020, 1, 1)),
      }, true, groupId: householdId);
      await tester.pumpAndSettle();
      requests.clear();

      await tester.tap(find.byKey(const ValueKey("receipt-month-next")));
      await tester.pumpAndSettle();

      expect(harness.receiptListModel.filter.keys, ["date"]);
      expect(fieldOf(requests.single, "date")?["operation"], "BETWEEN");
    });

    testWidgets("clearing returns to all time", (tester) async {
      final harness = await pumpList(tester,
          router: routerFor("/groups/$householdId/receipts"));
      await tester.tap(find.byKey(const ValueKey("receipt-month-prev")));
      await tester.pumpAndSettle();
      requests.clear();

      await tester.tap(find.byKey(const ValueKey("receipt-month-clear")));
      await tester.pumpAndSettle();

      expect(harness.receiptListModel.filter, isEmpty);
      expect(filterOf(requests.single), isEmpty);
      expect(find.text("All time"), findsOneWidget);
    });

    testWidgets("a range it cannot describe reads as Custom, and is clearable",
        (tester) async {
      final harness = await pumpList(tester,
          router: routerFor("/groups/$householdId/receipts"));

      harness.receiptListModel.setFilter({
        "date": ReceiptFilterCondition(
            operation: api.FilterOperation.BETWEEN,
            value: [DateTime(2026, 9, 3), DateTime(2026, 9, 20)]),
      }, true, groupId: householdId);
      await tester.pumpAndSettle();

      expect(find.text("Custom"), findsOneWidget);
      expect(find.byKey(const ValueKey("receipt-month-clear")), findsOneWidget);
    });

    testWidgets("switching the date field refetches nothing and keeps the "
        "condition", (tester) async {
      // The single most important case: re-pointing the stepper changes no
      // condition, so the result set has not moved and must not be re-requested.
      final harness = await pumpList(tester,
          router: routerFor("/groups/$householdId/receipts"));
      await tester.tap(find.byKey(const ValueKey("receipt-month-prev")));
      await tester.pumpAndSettle();
      final applied = harness.receiptListModel.filter["date"];
      requests.clear();

      await tester.tap(find.byKey(const ValueKey("receipt-quick-date-field")));
      await tester.pumpAndSettle();
      await tester.tap(find
          .byKey(const ValueKey("receipt-quick-date-field-resolvedDate")));
      await tester.pumpAndSettle();

      expect(requests, isEmpty,
          reason: "re-pointing the stepper changes no condition");
      expect(harness.receiptListModel.filter["date"], applied,
          reason: "the abandoned condition stays applied");
      expect(harness.receiptListModel.quickDateField, "resolvedDate");
      // The stepper now describes an empty field, so it reads All time again
      // while the Receipt Date condition is still narrowing the list.
      expect(find.text("All time"), findsOneWidget);
      expect(find.text("On Resolved Date"), findsOneWidget);
    });

    testWidgets("stepping after a switch writes the newly chosen field",
        (tester) async {
      final harness = await pumpList(tester,
          router: routerFor("/groups/$householdId/receipts"));

      await tester.tap(find.byKey(const ValueKey("receipt-quick-date-field")));
      await tester.pumpAndSettle();
      await tester
          .tap(find.byKey(const ValueKey("receipt-quick-date-field-createdAt")));
      await tester.pumpAndSettle();
      requests.clear();

      await tester.tap(find.byKey(const ValueKey("receipt-month-prev")));
      await tester.pumpAndSettle();

      expect(fieldOf(requests.single, "createdAt")?["operation"], "BETWEEN");
      expect(fieldOf(requests.single, "date"), isNull);
      expect(harness.receiptListModel.filter.keys, ["createdAt"]);
    });

    testWidgets("stays distinguishable from a sort chip naming the same column",
        (tester) async {
      // receiptSortOptions names these three columns identically, so an
      // unprefixed chip would sit beside a sort chip reading exactly the same
      // thing while meaning something else entirely.
      await pumpList(tester,
          router: routerFor("/groups/$householdId/receipts"));

      await tester.tap(find.text("Added At"));
      await tester.pumpAndSettle();
      await tester.tap(find.text("Sort by Receipt Date"));
      await tester.pumpAndSettle();

      expect(find.text("Receipt Date"), findsOneWidget,
          reason: "only the sort chip may read the bare column name");
      expect(find.text("On Receipt Date"), findsOneWidget);
    });

    testWidgets("a group change resets a field chosen with no condition applied",
        (tester) async {
      // The field is group-scoped even on its own. Before it was, choosing a
      // field without applying a condition recorded no scope at all, so
      // didChangeDependencies had nothing to compare and skipped its reset --
      // and the next month action wrote to a field picked in the group the
      // user had already left.
      final harness = buildReceiptFilterHarness();
      harness.receiptListModel.setQuickDateField("resolvedDate", false,
          groupId: "${ReceiptFilterHarness.officeId}");
      expect(harness.receiptListModel.filter, isEmpty,
          reason: "the point of this case is that no condition is applied");

      await pumpList(tester,
          harness: harness,
          router: routerFor("/groups/$householdId/receipts"));

      expect(harness.receiptListModel.quickDateField, "date");
      expect(find.text("On Receipt Date"), findsOneWidget);
    });

    testWidgets("a group change resets the field as well as the filter",
        (tester) async {
      // A filter cleared on arrival must not leave the stepper pointed at a
      // field the user chose in the group they just left.
      final harness = buildReceiptFilterHarness();
      harness.receiptListModel.setQuickDateField("resolvedDate", false,
          groupId: "${ReceiptFilterHarness.officeId}");
      harness.receiptListModel.setFilter({
        "resolvedDate": monthFilterCondition(thisMonth),
      }, false, groupId: "${ReceiptFilterHarness.officeId}");

      await pumpList(tester,
          harness: harness,
          router: routerFor("/groups/$householdId/receipts"));

      expect(harness.receiptListModel.filter, isEmpty);
      expect(harness.receiptListModel.quickDateField, "date");
      expect(find.text("On Receipt Date"), findsOneWidget);
    });
  });
  group("the active filter chips", () {
    const reimbursableNo = CustomFieldFilterCondition(
      customFieldId: 5,
      type: api.CustomFieldType.BOOLEAN,
      operation: api.FilterOperation.EQUALS,
      value: false,
    );
    const household = "${ReceiptFilterHarness.householdId}";
    const bar = ValueKey("receipt-active-filter-bar");

    String route() => "/groups/$household/receipts";

    /// A harness with [builtIn] and [custom] applied before the list mounts.
    ReceiptFilterHarness harnessWith({
      bool canFilterCustomFields = true,
      List<api.CustomField> catalog = const [],
      Map<String, ReceiptFilterCondition> builtIn = const {
        "name": nameCondition
      },
      Map<int, CustomFieldFilterCondition> custom = const {5: reimbursableNo},
    }) {
      final harness = buildReceiptFilterHarness(
          canFilterCustomFields: canFilterCustomFields, customFields: catalog);
      harness.receiptListModel
          .setFilter(builtIn, false, groupId: household, customFields: custom);
      return harness;
    }

    List<dynamic>? sentCustomFields(api.ReceiptPagedRequestCommand command) =>
        filterOf(command)["customFields"] as List?;

    testWidgets("none without a filter", (tester) async {
      await pumpList(tester, router: routerFor(route()));

      expect(find.byKey(bar), findsNothing);
    });

    testWidgets("a chip per condition, custom ones included", (tester) async {
      await pumpList(tester,
          router: routerFor(route()),
          harness: harnessWith(catalog: [reimbursableField]));

      expect(find.text("Name contains Costco"), findsOneWidget);
      expect(find.text("Reimbursable equals No"), findsOneWidget);
      expect(sentCustomFields(requests.single), hasLength(1));
    });

    testWidgets("removing a custom chip refetches once, without it",
        (tester) async {
      final harness = await pumpList(tester,
          router: routerFor(route()),
          harness: harnessWith(catalog: [reimbursableField]));
      requests.clear();

      await tester.tap(find.byTooltip("Remove Reimbursable equals No"));
      await tester.pumpAndSettle();

      expect(requests, hasLength(1));
      expect(sentCustomFields(requests.single), isNull);
      expect(filterOf(requests.single).keys, contains("name"));
      expect(harness.receiptListModel.customFieldFilter, isEmpty);
    });

    testWidgets("removing a built-in chip keeps the custom conditions",
        (tester) async {
      await pumpList(tester,
          router: routerFor(route()),
          harness: harnessWith(catalog: [reimbursableField]));
      requests.clear();

      await tester.tap(find.byTooltip("Remove Name contains Costco"));
      await tester.pumpAndSettle();

      expect(requests, hasLength(1));
      expect(filterOf(requests.single).containsKey("name"), isFalse);
      expect(sentCustomFields(requests.single), hasLength(1));
    });

    testWidgets("Clear filters refetches once, with nothing", (tester) async {
      final harness = harnessWith(catalog: [reimbursableField]);
      harness.receiptListModel
          .setQuickDateField("resolvedDate", false, groupId: household);
      await pumpList(tester, router: routerFor(route()), harness: harness);
      requests.clear();

      await tester.tap(find.byKey(const ValueKey("receipt-filter-clear-all")));
      await tester.pumpAndSettle();

      expect(requests, hasLength(1));
      expect(filterOf(requests.single), isEmpty);
      expect(find.byKey(bar), findsNothing);
      expect(harness.receiptListModel.quickDateField, "resolvedDate",
          reason: "clearing the conditions is not a group change");
    });

    testWidgets("without the permission: no chip, nothing sent, no catalog",
        (tester) async {
      // The API 403s any request carrying a custom field condition from this
      // user, so a condition left over from a role change must stay out.
      await pumpList(tester,
          router: routerFor(route()),
          harness: harnessWith(canFilterCustomFields: false));

      expect(find.text("Name contains Costco"), findsOneWidget);
      expect(find.textContaining("Reimbursable"), findsNothing);
      expect(find.textContaining("Custom field"), findsNothing);
      expect(sentCustomFields(requests.single), isNull);
      verifyNever(() => mockCustomFieldApi.getPagedCustomFields(
          pagedRequestCommand: any(named: "pagedRequestCommand")));
    });

    // AppData is re-fetched mid-session, so the permission can change under a
    // loaded list. The next page would otherwise be built for a different
    // query than the pages already shown.
    testWidgets("a permission revoked mid-session refetches without them",
        (tester) async {
      final harness = await pumpList(tester,
          router: routerFor(route()),
          harness: harnessWith(catalog: [reimbursableField]));
      requests.clear();

      harness.permissionsModel.setPermissions(const [], const {});
      await tester.pumpAndSettle();

      expect(requests, hasLength(1));
      expect(sentCustomFields(requests.single), isNull);
      expect(filterOf(requests.single).keys, contains("name"));
      expect(find.textContaining("Reimbursable"), findsNothing);

      // storeAppData notifies on every refresh, changed or not.
      requests.clear();
      harness.permissionsModel.setPermissions(const [], const {});
      await tester.pumpAndSettle();
      expect(requests, isEmpty,
          reason: "a refresh that changes nothing must not refetch");
    });

    testWidgets("a permission change with no custom condition refetches nothing",
        (tester) async {
      final harness = await pumpList(tester,
          router: routerFor(route()), harness: harnessWith(custom: const {}));
      requests.clear();

      harness.permissionsModel.setPermissions(const [], const {});
      await tester.pumpAndSettle();

      expect(requests, isEmpty, reason: "the query did not change");
    });

    // A rename keeps the id and type, so the prune drops nothing and notifies
    // nobody. The catalog landing is the only signal, e.g. a reload the filter
    // screen started and was closed (back or X) before it finished.
    testWidgets("a renamed field's chip follows the catalog, without a refetch",
        (tester) async {
      final harness = await pumpList(tester,
          router: routerFor(route()),
          harness: harnessWith(catalog: [reimbursableField]));
      requests.clear();

      harness.customFieldModel.setCustomFields([
        buildCustomField(
            id: 5, name: "Reimbursed", type: api.CustomFieldType.BOOLEAN),
      ]);
      await tester.pumpAndSettle();

      expect(find.text("Reimbursed equals No"), findsOneWidget);
      expect(find.text("Reimbursable equals No"), findsNothing);
      expect(requests, isEmpty, reason: "no condition changed");
    });

    testWidgets("the match count is the server's total", (tester) async {
      listTotal = 3;
      await pumpList(tester,
          router: routerFor(route()),
          harness: harnessWith(catalog: [reimbursableField]));

      expect(find.text("3 receipts match"), findsOneWidget);
    });

    testWidgets("the bar appearing keeps the paged list's State",
        (tester) async {
      final harness = await pumpList(tester, router: routerFor(route()));
      final before = tester.state(find.byType(PagedDataList));

      harness.receiptListModel
          .setFilter({"name": nameCondition}, true, groupId: household);
      await tester.pumpAndSettle();

      expect(find.byKey(bar), findsOneWidget);
      expect(identical(tester.state(find.byType(PagedDataList)), before),
          isTrue);
    });

    group("a field the catalog does not hold yet", () {
      /// Mounts the list with the catalog lookup held, then lets it land.
      Future<ReceiptFilterHarness> pumpThenLoadCatalog(
          WidgetTester tester) async {
        catalogGate = Completer<void>();
        final harness = await pumpList(tester,
            router: routerFor(route()), harness: harnessWith());
        expect(find.text("Custom field 5 equals No"), findsOneWidget,
            reason: "named by id until the catalog says otherwise");

        catalogGate!.complete();
        await tester.pumpAndSettle();
        return harness;
      }

      testWidgets("is looked up, and named once it is", (tester) async {
        catalogResponse = [reimbursableField];
        await pumpThenLoadCatalog(tester);

        expect(find.text("Reimbursable equals No"), findsOneWidget);
        expect(requests, hasLength(1),
            reason: "a field that still exists changes nothing on the wire");
      });

      testWidgets("is dropped, with one refetch, when it was deleted",
          (tester) async {
        catalogResponse = [projectCodeField];
        final harness = await pumpThenLoadCatalog(tester);

        expect(harness.receiptListModel.customFieldFilter, isEmpty);
        expect(requests, hasLength(2));
        expect(sentCustomFields(requests.last), isNull);
        expect(find.textContaining("Custom field"), findsNothing);
      });

      // No gate: the lookup lands, and the prune refreshes the list, before
      // the first page's loading frame -- the race the gate above steps
      // around. Bounded pumps, because the bug is a spinner that never settles.
      testWidgets("is dropped, and the list still loads, when the lookup is instant",
          (tester) async {
        catalogResponse = [projectCodeField];
        final harness = harnessWith();
        await tester.pumpWidget(MultiProvider(
          providers: receiptFilterProviders(harness),
          child: MaterialApp.router(routerConfig: routerFor(route())),
        ));
        for (var i = 0; i < 5; i++) {
          await tester.pump(const Duration(milliseconds: 16));
        }

        expect(harness.receiptListModel.customFieldFilter, isEmpty);
        expect(requests, hasLength(2), reason: "page 1 is fetched again");
        expect(sentCustomFields(requests.last), isNull);
        expect(find.byType(CircularProgressIndicator), findsNothing);
      });

      testWidgets("is kept when the lookup fails", (tester) async {
        when(() => mockCustomFieldApi.getPagedCustomFields(
                  pagedRequestCommand: any(named: "pagedRequestCommand"),
                ))
            .thenThrow(DioException(requestOptions: RequestOptions(path: "/")));
        final harness = await pumpList(tester,
            router: routerFor(route()), harness: harnessWith());

        expect(harness.receiptListModel.customFieldFilter, hasLength(1));
        expect(find.text("Custom field 5 equals No"), findsOneWidget);
        expect(requests, hasLength(1));
      });
    });
  });
}
