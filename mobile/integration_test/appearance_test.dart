import 'dart:io' show Platform;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:receipt_wrangler_mobile/appearance/screens/appearance_screen.dart';
import 'package:receipt_wrangler_mobile/groups/screens/group_select.dart';
import 'package:receipt_wrangler_mobile/main.dart' show buildApp;
import 'package:receipt_wrangler_mobile/persistence/global_shared_preferences.dart';
import 'package:receipt_wrangler_mobile/service/theme_mode_preference.dart';

import 'helpers/login.dart';
import 'helpers/nav.dart';
import 'helpers/platform_mocks.dart';
import 'helpers/pump.dart';

/// The Appearance screen end to end: opened from the avatar menu, the choice
/// re-themes the running app, survives a restart of the widget tree, and is
/// wiped by `resetPersistedAppState` so it cannot leak into later specs.
///
/// The widget suite (`test/appearance/appearance_screen_test.dart`) drives a
/// harness that copies `main.dart`'s theme wiring; this is what proves the real
/// `buildApp()` carries the provider, the route and the `Selector`.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    if (Platform.isLinux) {
      installLinuxDesktopMocks();
    }
  });

  Brightness brightnessOf(WidgetTester tester, Finder finder) =>
      Theme.of(tester.element(finder.first)).brightness;

  Future<void> openAppearance(WidgetTester tester) async {
    await openAvatarMenu(tester);
    await tester.tap(find.byKey(const ValueKey('avatar-menu-appearance')));
    await pumpUntilFound(tester, find.byType(AppearanceScreen));
    await pumpUntilFound(
      tester,
      find.byKey(const ValueKey('appearance-theme-dark')),
    );
  }

  testWidgets('choosing Dark re-themes the app and survives a restart', (
    tester,
  ) async {
    // Login clears the stored choice, so the app starts on System and follows
    // the device -- which may itself be dark. Pin it light.
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);

    await loginAsAdmin(tester);
    expect(
      brightnessOf(tester, find.byType(GroupSelect)),
      Brightness.light,
      reason:
          'the run starts on the default, System, with the device forced '
          'light, so the switch to Dark is real',
    );

    await openAppearance(tester);
    await tester.tap(find.byKey(const ValueKey('appearance-theme-dark')));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(
      brightnessOf(tester, find.byType(AppearanceScreen)),
      Brightness.dark,
    );
    expect(GlobalSharedPreferences.instance.getString(kThemeModeKey), 'dark');

    // Back on the groups screen, the rest of the app is dark too.
    await tester.tap(
      find.descendant(
        of: find.byType(AppearanceScreen),
        matching: find.byIcon(Icons.arrow_back),
      ),
    );
    await pumpUntilFound(tester, find.byType(GroupSelect));
    expect(brightnessOf(tester, find.byType(GroupSelect)), Brightness.dark);

    // A fresh tree reads the stored choice back.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(buildApp());
    await pumpUntilFound(tester, find.byType(Scaffold));
    expect(brightnessOf(tester, find.byType(Scaffold)), Brightness.dark);

    // And the reset every spec starts with puts it back.
    await resetPersistedAppState();
    expect(GlobalSharedPreferences.instance.getString(kThemeModeKey), isNull);
  });

  testWidgets('choosing Light after Dark goes back to the light theme', (
    tester,
  ) async {
    await loginAsAdmin(tester);
    await openAppearance(tester);

    await tester.tap(find.byKey(const ValueKey('appearance-theme-dark')));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(
      brightnessOf(tester, find.byType(AppearanceScreen)),
      Brightness.dark,
    );

    await tester.tap(find.byKey(const ValueKey('appearance-theme-light')));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(
      brightnessOf(tester, find.byType(AppearanceScreen)),
      Brightness.light,
    );
    expect(GlobalSharedPreferences.instance.getString(kThemeModeKey), 'light');

    await resetPersistedAppState();
  });
}
