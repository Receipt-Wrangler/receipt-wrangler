import 'dart:io';

import 'package:built_collection/built_collection.dart';
import 'package:dio/dio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_form_builder/flutter_form_builder.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:image/image.dart' as img;
import 'package:mocktail/mocktail.dart';
import 'package:one_of/any_of.dart';
import 'package:openapi/openapi.dart' as api;
import 'package:provider/provider.dart';
import 'package:receipt_wrangler_mobile/appearance/screens/appearance_screen.dart';
import 'package:receipt_wrangler_mobile/auth/login/screens/auth_screen.dart';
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
import 'package:receipt_wrangler_mobile/models/theme_mode_model.dart';
import 'package:receipt_wrangler_mobile/models/user_model.dart';
import 'package:receipt_wrangler_mobile/persistence/global_shared_preferences.dart';
import 'package:receipt_wrangler_mobile/shared/classes/quick_scan_image.dart';
import 'package:receipt_wrangler_mobile/shared/functions/quick_scan.dart';
import 'package:receipt_wrangler_mobile/shared/widgets/screen_wrapper.dart';
import 'package:receipt_wrangler_mobile/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../test/helpers/permission_test_helpers.dart';
import '../../test/helpers/receipt_entry_test_helpers.dart';
import '../../test/helpers/receipt_filter_widget_helpers.dart';
import '../../test/helpers/receipt_form_test_helpers.dart';
import '../../test/helpers/widget_test_helpers.dart';
import 'capture.dart';

/// Light / dark stills of the screens the dark theme touches most, each a
/// side-by-side PNG (light left, dark right). For *looking* at the theme, not
/// for asserting on it -- `test/theme/app_theme_test.dart` measures contrast.
///
/// Not part of the suite: `flutter test` with no arguments scans only `test/`.
/// Run it explicitly:
///
/// ```bash
/// cd mobile
/// APPEARANCE_SHOT_DIR=/some/dir flutter test tool/demo_capture/appearance_shot_test.dart
/// ```
///
/// `APPEARANCE_SHOT_DIR` defaults to `build/appearance-shots` (gitignored).
/// Every screen is the **real** widget tree in the **real** `buildAppTheme()` /
/// `buildAppDarkTheme()`; only the network is stubbed. See `mobile/CLAUDE.md`
/// -> "Recording a demo GIF" -> Route 2.
class _MockOpenapi extends Mock implements api.Openapi {}

class _MockReceiptApi extends Mock implements api.ReceiptApi {}

const _householdId = ReceiptFilterHarness.householdId;

typedef _Row =
    ({String name, String amount, int day, api.ReceiptStatus status});

const _rows = <_Row>[
  (
    name: 'Whole Foods Market',
    amount: '84.21',
    day: 4,
    status: api.ReceiptStatus.NEEDS_ATTENTION,
  ),
  (
    name: 'Uber Eats — Thai Basil',
    amount: '31.50',
    day: 2,
    status: api.ReceiptStatus.OPEN,
  ),
  (name: 'Shell', amount: '46.10', day: 27, status: api.ReceiptStatus.RESOLVED),
  (
    name: 'Costco',
    amount: '212.04',
    day: 22,
    status: api.ReceiptStatus.DECLINED,
  ),
  (
    name: "Trader Joe's",
    amount: '38.77',
    day: 9,
    status: api.ReceiptStatus.DRAFT,
  ),
];

void main() {
  const surface = Size(demoPhoneWidth, demoPanelHeight);
  final outDir =
      Platform.environment['APPEARANCE_SHOT_DIR'] ?? 'build/appearance-shots';

  setUp(() async {
    registerCustomCurrencyForTests();
    registerFallbackValue(
      (api.ReceiptPagedRequestCommandBuilder()
            ..page = 1
            ..pageSize = 10)
          .build(),
    );
    // ignore: invalid_use_of_visible_for_testing_member
    SharedPreferences.setMockInitialValues({});
    await GlobalSharedPreferences.initialize();
    await GlobalSharedPreferences.instance.setString(
      'basePath',
      'https://receipts.example.com',
    );
  });

  tearDown(() => OpenApiClient.client = _MockOpenapi());

  /// Mounts [app] fresh in one theme, runs [open], and grabs the settled frame.
  Future<img.Image> capture(
    WidgetTester tester, {
    required Widget Function(ThemeData theme, bool dark) app,
    required bool dark,
    required String label,
    Future<void> Function(WidgetTester tester)? open,
  }) async {
    // `pumpWidget` would otherwise update the previous panel's tree in place,
    // keeping its Navigator -- and any sheet it had open.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    tester.view.physicalSize = surface;
    tester.view.devicePixelRatio = 1.0;

    await tester.pumpWidget(
      buildDemoSurface(
        app: app(dark ? buildAppDarkTheme() : buildAppTheme(), dark),
        label: '$label — ${dark ? 'Dark' : 'Light'}',
        labelColor: dark ? const Color(0xFF0F172A) : const Color(0xFF0086D4),
      ),
    );
    await tester.pumpAndSettle();
    if (open != null) {
      await open(tester);
      await tester.pumpAndSettle();
    }
    await _decodeImages(tester);
    return grabFrame(tester, pixelRatio: 2);
  }

  Future<void> shoot(
    WidgetTester tester, {
    required String name,
    required String label,
    required Widget Function(ThemeData theme, bool dark) app,
    Future<void> Function(WidgetTester tester)? open,
  }) async {
    addTearDown(tester.view.reset);
    await loadDemoFontsOrFail(tester);
    await _loadCupertinoFonts(tester);

    // The test binding paints every elevation as a hard black ring
    // (`debugDisableShadows`), which reads as a border on the menu and sheet.
    // It checks the flag is back at its test value once the body returns, so
    // restore it here rather than in a tearDown.
    debugDisableShadows = false;
    try {
      final light = await capture(
        tester,
        app: app,
        dark: false,
        label: label,
        open: open,
      );
      final dark = await capture(
        tester,
        app: app,
        dark: true,
        label: label,
        open: open,
      );
      writeSideBySidePng(before: light, after: dark, path: '$outDir/$name.png');
    } finally {
      debugDisableShadows = true;
    }
  }

  testWidgets('login', (tester) async {
    await shoot(
      tester,
      name: 'login',
      label: 'Login',
      app: (theme, _) {
        final authModel =
            AuthModel()..setFeatureConfig(
              (api.FeatureConfigBuilder()
                    ..aiPoweredReceipts = true
                    ..enableLocalSignUp = true)
                  .build(),
            );
        return ChangeNotifierProvider<AuthModel>.value(
          value: authModel,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: theme,
            // The `/login` route's own tree.
            home: const ScreenWrapper(child: AuthScreen()),
          ),
        );
      },
    );
  }, timeout: const Timeout(Duration(minutes: 5)));

  testWidgets('receipts list', (tester) async {
    _installReceiptsApi();
    await shoot(
      tester,
      name: 'receipts',
      label: 'Receipts',
      app: (theme, _) => _receiptsApp(theme),
    );
  }, timeout: const Timeout(Duration(minutes: 5)));

  testWidgets(
    'avatar menu over the receipts list',
    (tester) async {
      _installReceiptsApi();
      await shoot(
        tester,
        name: 'avatar-menu',
        label: 'Avatar menu',
        app: (theme, _) => _receiptsApp(theme),
        open: (tester) async {
          await tester.tap(find.byKey(const ValueKey('user-avatar-menu')));
        },
      );
    },
    timeout: const Timeout(Duration(minutes: 5)),
  );

  testWidgets('appearance screen', (tester) async {
    await shoot(
      tester,
      name: 'appearance',
      label: 'Appearance',
      app:
          (theme, dark) => MultiProvider(
            providers: [
              ChangeNotifierProvider<ThemeModeModel>(
                create:
                    (_) => ThemeModeModel(
                      read: () => dark ? ThemeMode.dark : ThemeMode.light,
                      write: (_) async {},
                    ),
              ),
              ChangeNotifierProvider<LoadingModel>(
                create: (_) => LoadingModel(),
              ),
            ],
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: theme,
              home: const AppearanceScreen(),
            ),
          ),
    );
  }, timeout: const Timeout(Duration(minutes: 5)));

  testWidgets('quick scan sheet', (tester) async {
    late BuildContext captured;

    await shoot(
      tester,
      name: 'quick-scan',
      label: 'Quick Scan',
      app:
          (theme, _) => pumpReceiptEntryApp(
            router: GoRouter(
              initialLocation: '/groups/5/receipts',
              routes: [
                GoRoute(
                  path: '/groups/:groupId/receipts',
                  builder: (context, state) {
                    captured = context;
                    return const Scaffold(body: SizedBox.shrink());
                  },
                ),
              ],
            ),
            aiEnabled: true,
            permissions: seededPermissions(
              group: {
                5: [
                  api.Permission.groupPeriodReceiptsPeriodQuickScan,
                  api.Permission.groupPeriodReceiptsPeriodCreate,
                  api.Permission.groupPeriodCommentsPeriodCreate,
                ],
              },
            ),
            groups: [buildGroup(id: 5, name: 'Household')],
            showDebugBanner: false,
            theme: theme,
          ),
      open: (tester) async {
        showQuickScanBottomSheet(
          captured,
          initialImages: [_receiptImage(groupId: 5), _receiptImage(groupId: 5)],
        );
      },
    );
  }, timeout: const Timeout(Duration(minutes: 5)));
}

/// The login buttons are `CupertinoButton`s, whose text theme names the
/// `CupertinoSystemText` / `CupertinoSystemDisplay` families. `loadDemoFonts`
/// registers neither, so they would fall through to the test font's boxes.
Future<void> _loadCupertinoFonts(WidgetTester tester) async {
  final loaded = await tester.runAsync(() async {
    final bytes = await File('fonts/Raleway-Regular.ttf').readAsBytes();
    for (final family in const [
      'CupertinoSystemText',
      'CupertinoSystemDisplay',
    ]) {
      await (FontLoader(family)
        ..addFont(Future.value(ByteData.view(bytes.buffer)))).load();
    }
    return true;
  });
  if (loaded != true) {
    fail('cupertino fonts failed to load: ${tester.takeException()}');
  }
}

/// Decodes every on-screen [Image] for real. Decoding is engine work that
/// fake-async never services, so without this the scan preview is blank.
Future<void> _decodeImages(WidgetTester tester) async {
  await tester.runAsync(() async {
    for (final element in find.byType(Image).evaluate()) {
      await precacheImage((element.widget as Image).image, element);
    }
  });
  await tester.pumpAndSettle();
}

/// The receipts route as `main.dart` builds it: the group shell's app bar,
/// bottom nav and zero body padding around the real list.
Widget _receiptsApp(ThemeData theme) {
  final harness = buildReceiptFilterHarness();
  final authModel =
      AuthModel()
        ..setFeatureConfig(
          (api.FeatureConfigBuilder()
                ..aiPoweredReceipts = true
                ..enableLocalSignUp = false)
              .build(),
        )
        ..setClaims(
          api.Claims(
            (b) =>
                b
                  ..displayName = 'Noah Hall'
                  ..userId = 10,
          ),
        );

  return MultiProvider(
    providers: [
      ChangeNotifierProvider<AuthModel>.value(value: authModel),
      ChangeNotifierProvider<ReceiptListModel>.value(
        value: harness.receiptListModel,
      ),
      ChangeNotifierProvider<GroupModel>.value(value: harness.groupModel),
      ChangeNotifierProvider<CategoryModel>.value(value: harness.categoryModel),
      ChangeNotifierProvider<TagModel>.value(value: harness.tagModel),
      ChangeNotifierProvider<UserModel>.value(value: harness.userModel),
      ChangeNotifierProvider<CustomFieldModel>.value(
        value: harness.customFieldModel,
      ),
      ChangeNotifierProvider<ContextModel>(create: (_) => ContextModel()),
      ChangeNotifierProvider<LoadingModel>(create: (_) => LoadingModel()),
      ChangeNotifierProvider<PermissionsModel>.value(
        value: seededPermissions(
          app: [
            api.Permission.appPeriodReceiptsPeriodSearch,
            api.Permission.appPeriodReportsPeriodRead,
          ],
          group: {
            _householdId: [
              api.Permission.groupPeriodReceiptsPeriodRead,
              api.Permission.groupPeriodReceiptsPeriodCreate,
              api.Permission.groupPeriodReceiptsPeriodUpdate,
              api.Permission.groupPeriodReceiptsPeriodQuickScan,
              api.Permission.groupPeriodDashboardsPeriodRead,
            ],
          },
        ),
      ),
      ChangeNotifierProvider<SystemSettingsModel>(
        create: (_) => SystemSettingsModel(),
      ),
    ],
    child: MaterialApp.router(
      debugShowCheckedModeBanner: false,
      theme: theme,
      routerConfig: GoRouter(
        initialLocation: '/groups/$_householdId/receipts',
        routes: [
          ShellRoute(
            builder:
                (context, state, child) => ScreenWrapper(
                  appBarWidget: const GroupAppBar(),
                  bottomNavigationBarWidget: const GroupBottomNav(),
                  bodyPadding: EdgeInsets.zero,
                  child: child,
                ),
            routes: [
              GoRoute(
                path: '/groups/:groupId/receipts',
                builder: (context, state) => const GroupReceiptsScreen(),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}

/// Stubs the receipts endpoint with [_rows], one per status.
void _installReceiptsApi() {
  final client = _MockOpenapi();
  final receiptApi = _MockReceiptApi();
  final now = DateTime.now();

  when(() => client.getReceiptApi()).thenReturn(receiptApi);
  when(
    () => receiptApi.getReceiptsForGroup(
      groupId: any(named: 'groupId'),
      receiptPagedRequestCommand: any(named: 'receiptPagedRequestCommand'),
    ),
  ).thenAnswer((_) async {
    final data = [
      for (final (index, row) in _rows.indexed)
        (api.PagedDataDataInnerBuilder()
              ..anyOf = AnyOf1<api.Receipt>(value: _receipt(index, row, now)))
            .build(),
    ];
    return Response(
      requestOptions: RequestOptions(path: '/'),
      data:
          (api.PagedDataBuilder()
                ..data = ListBuilder<api.PagedDataDataInner>(data)
                ..totalCount = data.length)
              .build(),
    );
  });

  OpenApiClient.client = client;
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
        ..status = row.status)
      .build();
}

/// A receipt-shaped page for the Quick Scan preview -- white paper with a few
/// grey lines -- rather than the 1x1 pixel the widget tests use, so the preview
/// reads as a scan in the still.
QuickScanImage _receiptImage({required int groupId}) {
  final page = img.Image(width: 300, height: 420, numChannels: 3);
  img.fill(page, color: img.ColorRgb8(250, 250, 247));
  final ink = img.ColorRgb8(120, 120, 120);
  for (var line = 0; line < 14; line++) {
    final y = 40 + line * 24;
    final width = line.isEven ? 220 : 160;
    img.fillRect(page, x1: 40, y1: y, x2: 40 + width, y2: y + 6, color: ink);
  }
  final bytes = img.encodePng(page);

  return QuickScanImage(
    multipartFile: MultipartFile.fromBytes(bytes),
    bytes: bytes,
    formKey: GlobalKey<FormBuilderState>(),
    groupId: groupId,
  );
}
