import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openapi/openapi.dart' as api;
import 'package:provider/provider.dart';
import 'package:receipt_wrangler_mobile/appearance/screens/appearance_screen.dart';
import 'package:receipt_wrangler_mobile/models/loading_model.dart';
import 'package:receipt_wrangler_mobile/models/theme_mode_model.dart';
import 'package:receipt_wrangler_mobile/shared/widgets/list_item_trailing_status.dart';
import 'package:receipt_wrangler_mobile/theme/app_colors.dart';
import 'package:receipt_wrangler_mobile/theme/app_theme.dart';

/// The screen against the same theme wiring `main.dart` uses: both themes on
/// the MaterialApp, and the mode selected out of [ThemeModeModel].
void main() {
  late List<ThemeMode> written;
  late Future<void> Function(ThemeMode mode) write;

  setUp(() {
    written = [];
    write = (mode) async => written.add(mode);
  });

  Future<ThemeModeModel> pumpScreen(
    WidgetTester tester, {
    ThemeMode initial = ThemeMode.light,
  }) async {
    final model = ThemeModeModel(
      read: () => initial,
      write: (mode) => write(mode),
    );

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<ThemeModeModel>.value(value: model),
          ChangeNotifierProvider<LoadingModel>(create: (_) => LoadingModel()),
        ],
        child: Selector<ThemeModeModel, ThemeMode>(
          selector: (_, model) => model.themeMode,
          builder:
              (_, themeMode, __) => MaterialApp(
                theme: buildAppTheme(),
                darkTheme: buildAppDarkTheme(),
                themeMode: themeMode,
                // The preview's rows are the receipts list's own, whose lead
                // box is a fixed 50px; the test font's square glyphs overflow
                // it by a few px (as group_activity_list_item_test notes).
                // Shrinking the text keeps those fixed boxes out of the way.
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(textScaler: const TextScaler.linear(0.6)),
                  child: child!,
                ),
                home: const AppearanceScreen(),
              ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return model;
  }

  ThemeMode? selected(WidgetTester tester) =>
      tester
          .widget<RadioGroup<ThemeMode>>(find.byType(RadioGroup<ThemeMode>))
          .groupValue;

  Brightness brightness(WidgetTester tester) =>
      Theme.of(tester.element(find.byType(AppearanceScreen))).brightness;

  Finder option(ThemeMode mode) =>
      find.byKey(ValueKey('appearance-theme-${mode.name}'));

  testWidgets('lists the three choices with the current one selected', (
    tester,
  ) async {
    await pumpScreen(tester, initial: ThemeMode.dark);

    expect(find.text('Appearance'), findsOneWidget);
    expect(find.text('THEME'), findsOneWidget);
    expect(find.text('PREVIEW'), findsOneWidget);
    expect(find.text('Match system'), findsOneWidget);
    expect(find.text("Follows your phone's dark mode setting"), findsOneWidget);
    expect(find.text('Light'), findsOneWidget);
    expect(find.text('Dark'), findsOneWidget);
    for (final mode in ThemeMode.values) {
      expect(option(mode), findsOneWidget);
    }
    expect(selected(tester), ThemeMode.dark);
  });

  testWidgets('choosing Dark re-themes at once and stores the choice', (
    tester,
  ) async {
    final model = await pumpScreen(tester);
    expect(brightness(tester), Brightness.light);

    await tester.tap(find.text('Dark'));
    await tester.pumpAndSettle();

    expect(model.themeMode, ThemeMode.dark);
    expect(written, [ThemeMode.dark]);
    expect(selected(tester), ThemeMode.dark);
    expect(brightness(tester), Brightness.dark);
    expect(
      tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
      const Color(0xFF0B1120),
    );
  });

  testWidgets('the whole row is the target, not only the radio', (
    tester,
  ) async {
    await pumpScreen(tester);

    // The far left of the row is the icon circle, nowhere near the radio.
    await tester.tapAt(
      tester.getRect(option(ThemeMode.system)).centerLeft + const Offset(24, 0),
    );
    await tester.pumpAndSettle();

    expect(written, [ThemeMode.system]);
    expect(selected(tester), ThemeMode.system);
  });

  testWidgets('Match system follows the phone', (tester) async {
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;

    await pumpScreen(tester, initial: ThemeMode.system);
    expect(brightness(tester), Brightness.dark);

    tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
    await tester.pumpAndSettle();
    expect(brightness(tester), Brightness.light);
  });

  testWidgets('a failed save puts the old choice back and says so', (
    tester,
  ) async {
    write = (_) async => throw Exception('disk full');
    final model = await pumpScreen(tester);

    await tester.tap(find.text('Dark'));
    await tester.pumpAndSettle();

    expect(model.themeMode, ThemeMode.light);
    expect(selected(tester), ThemeMode.light);
    expect(brightness(tester), Brightness.light);
    expect(find.text("Couldn't save your theme choice."), findsOneWidget);
  });

  group('the preview uses the receipts list rows', () {
    const statuses = [
      api.ReceiptStatus.OPEN,
      api.ReceiptStatus.RESOLVED,
      api.ReceiptStatus.DECLINED,
    ];

    testWidgets('in light, exactly as the list draws them', (tester) async {
      await pumpScreen(tester);

      for (final status in statuses) {
        final row = find.byKey(ValueKey('appearance-preview-${status.name}'));
        final pill = tester.widget<ListItemTrailingStatus>(
          find.descendant(
            of: row,
            matching: find.byType(ListItemTrailingStatus),
          ),
        );
        final colors = AppColors.light.tone(
          {
            api.ReceiptStatus.OPEN: StatusTone.open,
            api.ReceiptStatus.RESOLVED: StatusTone.resolved,
            api.ReceiptStatus.DECLINED: StatusTone.declined,
          }[status]!,
        );

        expect(pill.color, colors.tint);
        expect(pill.labelColor, isNull);
      }
    });

    testWidgets('in dark, with the dark tones and light labels', (
      tester,
    ) async {
      await pumpScreen(tester, initial: ThemeMode.dark);

      final pill = tester.widget<ListItemTrailingStatus>(
        find.descendant(
          of: find.byKey(const ValueKey('appearance-preview-DECLINED')),
          matching: find.byType(ListItemTrailingStatus),
        ),
      );
      final declined = AppColors.dark.tone(StatusTone.declined);

      expect(pill.color, declined.tint);
      expect(pill.labelColor, declined.label);
      // It fades from the card it sits on, not from the page canvas.
      expect(pill.backgroundColor, const Color(0xFF1E293B));
      final label = tester.widget<Text>(
        find.descendant(
          of: find.byKey(const ValueKey('appearance-preview-DECLINED')),
          matching: find.text('Declined'),
        ),
      );
      expect(label.style?.color, declined.label);
    });
  });
}
