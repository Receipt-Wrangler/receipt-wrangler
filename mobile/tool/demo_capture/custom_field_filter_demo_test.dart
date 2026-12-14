import 'dart:io';

import 'package:built_collection/built_collection.dart';
import 'package:dio/dio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:image/image.dart' as img;
import 'package:mocktail/mocktail.dart';
import 'package:one_of/any_of.dart';
import 'package:openapi/openapi.dart' as api;
import 'package:provider/provider.dart';
import 'package:receipt_wrangler_mobile/client/client.dart';
import 'package:receipt_wrangler_mobile/groups/nav/group/group_app_bar.dart';
import 'package:receipt_wrangler_mobile/groups/nav/group/group_bottom_nav.dart';
import 'package:receipt_wrangler_mobile/groups/screens/group_receipts_screen.dart';
import 'package:receipt_wrangler_mobile/models/auth_model.dart';
import 'package:receipt_wrangler_mobile/models/category_model.dart';
import 'package:receipt_wrangler_mobile/models/context_model.dart';
import 'package:receipt_wrangler_mobile/models/custom_field_model.dart';
import 'package:receipt_wrangler_mobile/models/group_model.dart';
import 'package:receipt_wrangler_mobile/models/loading_model.dart';
import 'package:receipt_wrangler_mobile/models/permissions_model.dart';
import 'package:receipt_wrangler_mobile/models/receipt-list-model.dart';
import 'package:receipt_wrangler_mobile/models/system_settings_model.dart';
import 'package:receipt_wrangler_mobile/models/tag_model.dart';
import 'package:receipt_wrangler_mobile/models/user_model.dart';
import 'package:receipt_wrangler_mobile/shared/widgets/screen_wrapper.dart';
import 'package:receipt_wrangler_mobile/theme/app_theme.dart';
import 'package:receipt_wrangler_mobile/utils/receipt_custom_field_filter.dart';

import '../../test/helpers/permission_test_helpers.dart';
import '../../test/helpers/receipt_filter_widget_helpers.dart';
import '../../test/helpers/widget_test_helpers.dart';
import 'capture.dart';

/// Records the custom field filter: a still of every screen it adds, and a GIF
/// of the whole flow.
///
/// **Not** part of the test suite -- `flutter test` with no arguments scans
/// only `test/`. Run it through the script:
///
/// ```bash
/// cd mobile && ./tool/record_custom_field_filter_demo.sh
/// ```
///
/// Route 2 of `mobile/CLAUDE.md` -> "Recording a demo GIF": the **real**
/// receipts screen (group app bar, filter button, list, chip bar), the real
/// filter screen, picker and editors, the real theme. Only the network is
/// stubbed, and the receipts endpoint by a fake that decodes the
/// `customFields` the client actually sent and returns the seeded rows they
/// match -- so the list in the GIF narrows because the encoded conditions
/// selected those rows. Break the encoder and the demo visibly stops filtering.
class _MockOpenapi extends Mock implements api.Openapi {}

class _MockReceiptApi extends Mock implements api.ReceiptApi {}

class _MockCustomFieldApi extends Mock implements api.CustomFieldApi {}

const _householdId = ReceiptFilterHarness.householdId;

// The catalog, as an install would carry it.
const _projectCode = 1;
const _expenseType = 2;
const _mileageCost = 3;
const _serviceDate = 4;
const _reimbursable = 5;

const _travel = 201;
const _meals = 202;
const _lodging = 203;
const _fuel = 204;

const _expenseOptions = <int, String>{
  _travel: "Travel",
  _meals: "Meals",
  _lodging: "Lodging",
  _fuel: "Fuel",
  205: "Office Supplies",
  206: "Software",
  207: "Equipment",
  208: "Training",
  209: "Client Gift",
  210: "Parking",
  211: "Phone",
  212: "Other",
};

final _catalog = <api.CustomField>[
  _field(_projectCode, "Project Code", api.CustomFieldType.TEXT),
  _field(_expenseType, "Expense Type", api.CustomFieldType.SELECT,
      options: _expenseOptions),
  _field(_mileageCost, "Mileage Cost", api.CustomFieldType.CURRENCY),
  _field(_serviceDate, "Service Date", api.CustomFieldType.DATE),
  _field(_reimbursable, "Reimbursable", api.CustomFieldType.BOOLEAN),
];

/// One seeded receipt and its custom field values. A missing key is a receipt
/// with no value for that field, which never matches a condition on it.
typedef _Row = ({String name, String amount, int day, Map<int, Object> values});

final _seed = <_Row>[
  (
    name: "Shell",
    amount: "46.10",
    day: 3,
    values: {_projectCode: "ACME-1042", _expenseType: _fuel, _mileageCost: 42.50, _reimbursable: true},
  ),
  (
    name: "Delta Air Lines",
    amount: "418.60",
    day: 5,
    values: {_projectCode: "ACME-1042", _expenseType: _travel, _reimbursable: true},
  ),
  (
    name: "Uber",
    amount: "38.20",
    day: 6,
    values: {_projectCode: "ACME-1107", _expenseType: _travel, _mileageCost: 36.20, _reimbursable: true},
  ),
  (
    name: "Olive Garden",
    amount: "84.21",
    day: 8,
    values: {_expenseType: _meals, _mileageCost: 24.00, _reimbursable: false},
  ),
  (
    name: "Hilton",
    amount: "212.04",
    day: 9,
    values: {_projectCode: "BETA-0031", _expenseType: _lodging, _mileageCost: 88.00, _reimbursable: true},
  ),
  (
    name: "Chevron",
    amount: "61.80",
    day: 12,
    values: {_expenseType: _fuel, _mileageCost: 165.30, _reimbursable: false},
  ),
  (
    name: "Starbucks",
    amount: "12.40",
    day: 14,
    values: {_expenseType: _meals, _reimbursable: false},
  ),
  (
    name: "Hertz",
    amount: "142.75",
    day: 16,
    values: {_projectCode: "ACME-1107", _expenseType: _travel, _mileageCost: 142.75, _reimbursable: true},
  ),
];

/// Every editor, already filled in: what the filter screen still and the
/// per-editor stills open.
final _allConditions = <int, CustomFieldFilterCondition>{
  _projectCode: const CustomFieldFilterCondition(
    customFieldId: _projectCode,
    type: api.CustomFieldType.TEXT,
    operation: api.FilterOperation.CONTAINS,
    value: "ACME-",
  ),
  _expenseType: const CustomFieldFilterCondition(
    customFieldId: _expenseType,
    type: api.CustomFieldType.SELECT,
    operation: api.FilterOperation.CONTAINS,
    value: [_travel, _meals],
  ),
  _mileageCost: const CustomFieldFilterCondition(
    customFieldId: _mileageCost,
    type: api.CustomFieldType.CURRENCY,
    operation: api.FilterOperation.BETWEEN,
    value: [20.0, 150.0],
  ),
  _serviceDate: CustomFieldFilterCondition(
    customFieldId: _serviceDate,
    type: api.CustomFieldType.DATE,
    operation: api.FilterOperation.GREATER_THAN,
    value: DateTime(2026, 11, 1),
  ),
  _reimbursable: const CustomFieldFilterCondition(
    customFieldId: _reimbursable,
    type: api.CustomFieldType.BOOLEAN,
    operation: api.FilterOperation.EQUALS,
    value: false,
  ),
};

void main() {
  const surface = Size(demoPhoneWidth, demoPanelHeight);
  final shotDir = Platform.environment['CUSTOM_FIELD_FILTER_SHOT_DIR'] ??
      'build/custom-field-filter-shots';

  setUp(() {
    registerCustomCurrencyForTests();
    registerFallbackValue((api.ReceiptPagedRequestCommandBuilder()
          ..page = 1
          ..pageSize = 10)
        .build());
    registerFallbackValue((api.$PagedRequestCommandBuilder()
          ..page = 1
          ..pageSize = -1)
        .build());
  });

  tearDown(() => OpenApiClient.client = _MockOpenapi());

  Future<void> mount(
    WidgetTester tester, {
    required ThemeData theme,
    required String label,
    required Color labelColor,
    List<api.CustomField>? catalog,
    Map<int, CustomFieldFilterCondition> applied = const {},
  }) async {
    // A fresh tree per still: pumpWidget would otherwise update the previous
    // tree in place, keeping its Navigator and any sheet it had open.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    tester.view.physicalSize = surface;
    tester.view.devicePixelRatio = 1.0;

    _installApi(catalog ?? _catalog);
    await tester.pumpWidget(buildDemoSurface(
      label: label,
      labelColor: labelColor,
      app: _app(theme, applied),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  testWidgets("captures a still of every screen", (tester) async {
    addTearDown(tester.view.reset);
    await loadDemoFontsOrFail(tester);

    // The test binding paints every elevation as a hard black ring, which
    // reads as a border on a sheet. Restored before the body returns, which
    // the binding checks.
    debugDisableShadows = false;
    try {
      for (final dark in [false, true]) {
        final theme = dark ? buildAppDarkTheme() : buildAppTheme();
        final suffix = dark ? "dark" : "light";
        final labelColor =
            dark ? const Color(0xFF0F172A) : const Color(0xFF0086D4);

        Future<void> shoot(
          String name,
          String label, {
          List<api.CustomField>? catalog,
          Map<int, CustomFieldFilterCondition> applied = const {},
          Future<void> Function()? open,
        }) async {
          await mount(tester,
              theme: theme,
              label: label,
              labelColor: labelColor,
              catalog: catalog,
              applied: applied);
          await open?.call();
          writePng(await grabFrame(tester, pixelRatio: 2),
              "$shotDir/$name-$suffix.png");
        }

        final applied = {
          _expenseType: _allConditions[_expenseType]!,
          _mileageCost: _allConditions[_mileageCost]!,
        };

        await shoot("01-receipts-list", "Receipts — applied filters",
            applied: applied);

        await shoot("02-filter-screen", "Filter — Custom Fields",
            applied: _allConditions, open: () async {
          await tap(tester, find.byKey(const ValueKey("receipt-filter-button")));
          await tester.drag(find.byType(Scrollable).last, const Offset(0, -400));
          await tester.pumpAndSettle();
        });

        await shoot("03-field-picker", "Add Custom Fields", open: () async {
          await tap(tester, find.byKey(const ValueKey("receipt-filter-button")));
          await tap(tester, find.byKey(const ValueKey("custom-field-filter-add")));
          await tap(tester,
              find.byKey(const ValueKey("custom-field-picker-row-$_mileageCost")));
          await tap(tester,
              find.byKey(const ValueKey("custom-field-picker-row-$_expenseType")));
        });

        for (final (id, name, label) in [
          (_mileageCost, "04-currency-editor", "Currency editor"),
          (_expenseType, "05-select-editor", "Select editor"),
          (_projectCode, "06-text-editor", "Text editor"),
          (_serviceDate, "07-date-editor", "Date editor"),
          (_reimbursable, "08-yes-no-editor", "Yes/No editor"),
        ]) {
          await shoot(name, label, applied: _allConditions, open: () async {
            await tap(
                tester, find.byKey(const ValueKey("receipt-filter-button")));
            await tap(tester,
                find.byKey(ValueKey("custom-field-filter-row-$id")));
          });
        }

        await shoot("09-no-custom-fields", "No custom fields", catalog: const [],
            open: () async {
          await tap(tester, find.byKey(const ValueKey("receipt-filter-button")));
        });

        await shoot("10-no-custom-fields-sheet", "No custom fields — sheet",
            catalog: const [], open: () async {
          await tap(tester, find.byKey(const ValueKey("receipt-filter-button")));
          await tap(tester,
              find.byKey(const ValueKey("custom-field-filter-no-fields-add")));
        });
      }
    } finally {
      debugDisableShadows = true;
    }
  }, timeout: const Timeout(Duration(minutes: 10)));

  testWidgets("records the custom field filter GIF", (tester) async {
    addTearDown(tester.view.reset);
    await loadDemoFontsOrFail(tester);

    final frames = <({img.Image frame, int centis})>[];

    debugDisableShadows = false;
    try {
      await mount(tester,
          theme: buildAppTheme(),
          label: "Custom field filters",
          labelColor: const Color(0xFF0086D4));

      Future<void> hold(int centis) async {
        await tester.pumpAndSettle();
        frames.add((frame: await grabFrame(tester), centis: centis));
      }

      Future<void> tapAndHold(Finder finder, int centis) async {
        await tap(tester, finder);
        await hold(centis);
      }

      Future<void> typeAmount(String fieldLabel, String text) async {
        final field = find.widgetWithText(TextField, fieldLabel);
        await tester.enterText(field, text);
        await tester.pumpAndSettle();
      }

      // 1. Every receipt.
      await hold(200);

      // 2. Open the filter, scroll to the Custom Fields section.
      await tapAndHold(
          find.byKey(const ValueKey("receipt-filter-button")), 150);

      // 3. Pick two fields at once.
      await tapAndHold(
          find.byKey(const ValueKey("custom-field-filter-add")), 140);
      await tapAndHold(
          find.byKey(const ValueKey("custom-field-picker-row-$_mileageCost")),
          90);
      await tapAndHold(
          find.byKey(const ValueKey("custom-field-picker-row-$_expenseType")),
          140);
      await tapAndHold(
          find.byKey(const ValueKey("custom-field-picker-done")), 170);

      // 4. Mileage Cost: between $20 and $150.
      await tapAndHold(
          find.byKey(const ValueKey("custom-field-filter-row-$_mileageCost")),
          120);
      await tapAndHold(
          find.byKey(const ValueKey("custom-field-filter-operation-BETWEEN")),
          110);
      await typeAmount("Start", "20.00");
      await typeAmount("End", "150.00");
      // Dismiss the keyboard focus so the frame shows the summary sentence.
      FocusManager.instance.primaryFocus?.unfocus();
      await hold(200);
      await tapAndHold(
          find.byKey(const ValueKey("custom-field-filter-apply")), 140);

      // 5. Expense Type: Travel or Meals.
      await tapAndHold(
          find.byKey(const ValueKey("custom-field-filter-row-$_expenseType")),
          120);
      await tapAndHold(
          find.byKey(const ValueKey("custom-field-filter-option-$_travel")),
          90);
      await tapAndHold(
          find.byKey(const ValueKey("custom-field-filter-option-$_meals")),
          200);
      await tapAndHold(
          find.byKey(const ValueKey("custom-field-filter-apply")), 190);

      // 6. Apply: the list narrows to what the server-side filter selects.
      await tapAndHold(
          find.byKey(const ValueKey("receipt-filter-apply")), 280);

      // 7. Drop one chip, then clear the rest.
      await tapAndHold(find.byTooltip(RegExp(r"^Remove Mileage Cost")), 240);
      await tapAndHold(
          find.byKey(const ValueKey("receipt-filter-clear-all")), 260);

      writeGif(frames: frames, path: "tool/custom-field-filter.gif");
    } finally {
      debugDisableShadows = true;
    }
  }, timeout: const Timeout(Duration(minutes: 10)));
}

/// The receipts route as `main.dart` builds it: the group shell's app bar,
/// bottom nav and zero body padding around the real list, with a user who may
/// filter on custom fields.
Widget _app(ThemeData theme, Map<int, CustomFieldFilterCondition> applied) {
  final harness = buildReceiptFilterHarness();
  if (applied.isNotEmpty) {
    harness.receiptListModel.setFilter({}, false,
        groupId: "$_householdId", customFields: applied);
  }

  final authModel = AuthModel()
    ..setFeatureConfig((api.FeatureConfigBuilder()
          ..aiPoweredReceipts = true
          ..enableLocalSignUp = false)
        .build())
    ..setClaims(api.Claims((b) => b
      ..displayName = "Noah Hall"
      ..userId = 10));

  return MultiProvider(
    providers: [
      ChangeNotifierProvider<AuthModel>.value(value: authModel),
      ChangeNotifierProvider<ReceiptListModel>.value(
          value: harness.receiptListModel),
      ChangeNotifierProvider<GroupModel>.value(value: harness.groupModel),
      ChangeNotifierProvider<CategoryModel>.value(value: harness.categoryModel),
      ChangeNotifierProvider<TagModel>.value(value: harness.tagModel),
      ChangeNotifierProvider<UserModel>.value(value: harness.userModel),
      ChangeNotifierProvider<ContextModel>(create: (_) => ContextModel()),
      ChangeNotifierProvider<LoadingModel>(create: (_) => LoadingModel()),
      ChangeNotifierProvider<CustomFieldModel>(
          create: (_) => CustomFieldModel()),
      ChangeNotifierProvider<PermissionsModel>.value(
        value: seededPermissions(
          app: [api.Permission.appPeriodCustomFieldsPeriodRead],
          group: {
            _householdId: [
              api.Permission.groupPeriodReceiptsPeriodRead,
              api.Permission.groupPeriodReceiptsPeriodCreate,
              api.Permission.groupPeriodReceiptsPeriodUpdate,
              api.Permission.groupPeriodDashboardsPeriodRead,
            ],
          },
        ),
      ),
      ChangeNotifierProvider<SystemSettingsModel>(
          create: (_) => SystemSettingsModel()),
    ],
    child: MaterialApp.router(
      debugShowCheckedModeBanner: false,
      theme: theme,
      routerConfig: GoRouter(
        initialLocation: "/groups/$_householdId/receipts",
        routes: [
          ShellRoute(
            builder: (context, state, child) => ScreenWrapper(
              appBarWidget: const GroupAppBar(),
              bottomNavigationBarWidget: const GroupBottomNav(),
              bodyPadding: EdgeInsets.zero,
              child: child,
            ),
            routes: [
              GoRoute(
                path: "/groups/:groupId/receipts",
                builder: (context, state) => const GroupReceiptsScreen(),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}

api.CustomField _field(int id, String name, api.CustomFieldType type,
    {Map<int, String> options = const {}}) {
  const stamp = "2026-01-01T00:00:00Z";
  return api.CustomField((b) => b
    ..id = id
    ..createdAt = stamp
    ..name = name
    ..type = type
    ..options = ListBuilder<api.CustomFieldOption>([
      for (final entry in options.entries)
        api.CustomFieldOption((o) => o
          ..id = entry.key
          ..createdAt = stamp
          ..customFieldId = id
          ..value = entry.value),
    ]));
}

void _installApi(List<api.CustomField> catalog) {
  final client = _MockOpenapi();
  final receiptApi = _MockReceiptApi();
  final customFieldApi = _MockCustomFieldApi();

  when(() => client.getReceiptApi()).thenReturn(receiptApi);
  when(() => client.getCustomFieldApi()).thenReturn(customFieldApi);

  when(() => receiptApi.getReceiptsForGroup(
        groupId: any(named: "groupId"),
        receiptPagedRequestCommand: any(named: "receiptPagedRequestCommand"),
      )).thenAnswer((invocation) async {
    final command = invocation.namedArguments[#receiptPagedRequestCommand]
        as api.ReceiptPagedRequestCommand;
    final rows = _matching(command.filter?.customFields);
    return Response(
      requestOptions: RequestOptions(path: "/"),
      data: (api.PagedDataBuilder()
            ..data = ListBuilder<api.PagedDataDataInner>(rows)
            ..totalCount = rows.length)
          .build(),
    );
  });

  when(() => customFieldApi.getPagedCustomFields(
        pagedRequestCommand: any(named: "pagedRequestCommand"),
      )).thenAnswer((_) async => Response(
        requestOptions: RequestOptions(path: "/"),
        data: (api.PagedDataBuilder()
              ..data = ListBuilder<api.PagedDataDataInner>([
                for (final field in catalog)
                  (api.PagedDataDataInnerBuilder()
                        // CustomFieldModel reads the field at index 10, its
                        // slot in the generated anyOf.
                        ..anyOf = AnyOfDynamic(
                            types: List.filled(11, api.CustomField),
                            values: {10: field}))
                      .build(),
              ])
              ..totalCount = catalog.length)
            .build(),
      ));

  OpenApiClient.client = client;
}

/// The seeded rows every wire condition matches -- the comparisons the Go
/// query builder makes, done on what the client actually serialized.
List<api.PagedDataDataInner> _matching(
    BuiltList<api.ReceiptCustomFieldFilter>? conditions) {
  bool matches(_Row row, api.ReceiptCustomFieldFilter condition) {
    final stored = row.values[condition.customFieldId];
    if (stored == null) {
      return false;
    }
    final value = condition.value?.value;
    switch (condition.operation) {
      case "CONTAINS":
        if (value is List) {
          return value.contains(stored);
        }
        return stored is String &&
            stored.toLowerCase().contains("$value".toLowerCase());
      case "EQUALS":
        return stored is num ? stored == value : stored == value;
      case "GREATER_THAN":
        return stored is num && stored > (value as num);
      case "LESS_THAN":
        return stored is num && stored < (value as num);
      case "BETWEEN":
        final pair = value as List;
        return stored is num &&
            stored >= (pair[0] as num) &&
            stored <= (pair[1] as num);
    }
    return false;
  }

  final now = DateTime.now();
  return [
    for (final (index, row) in _seed.indexed)
      if (conditions == null ||
          conditions.every((condition) => matches(row, condition)))
        (api.PagedDataDataInnerBuilder()
              ..anyOf = AnyOf1<api.Receipt>(value: _receipt(index, row, now)))
            .build(),
  ];
}

api.Receipt _receipt(int index, _Row row, DateTime now) {
  final stamp = DateTime(now.year, now.month, row.day, 9).toIso8601String();
  return (api.ReceiptBuilder()
        ..id = index + 1
        ..name = row.name
        ..amount = row.amount
        ..date = stamp
        ..createdAt = stamp
        ..updatedAt = stamp
        ..groupId = _householdId
        ..paidByUserId = index.isEven ? 10 : 11
        ..status = api.ReceiptStatus.OPEN)
      .build();
}
