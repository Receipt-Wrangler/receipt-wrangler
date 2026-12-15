import 'dart:io' show Platform;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:receipt_wrangler_mobile/groups/screens/group_select.dart';
import 'package:receipt_wrangler_mobile/main.dart' show buildApp;
import 'package:receipt_wrangler_mobile/persistence/global_shared_preferences.dart';
import 'package:receipt_wrangler_mobile/service/theme_mode_preference.dart';

import 'env.dart';
import 'form_actions.dart';
import 'pump.dart';

/// Pumps a fresh app widget tree and walks the SetHomeserverUrl + Login
/// screens using the admin credentials from `--dart-define=E2E_*`. Returns
/// when `GroupSelect` is on screen (= logged-in landing).
///
/// Pre-conditions:
/// - `IntegrationTestWidgetsFlutterBinding.ensureInitialized()` was
///   called by the caller's `main()`.
/// - On Linux, `installLinuxDesktopMocks()` was called by the caller's
///   `main()` (mobile-only plugins are stubbed there). On Android/iOS
///   the call should be skipped via `Platform.isLinux` so real plugin
///   channels run.
///
/// `buildApp()` returns a fresh widget tree (providers + ReceiptWrangler)
/// with a per-`State` `late final GoRouter`, so previous tests' router
/// location and provider state never leak across `testWidgets`.
Future<void> loginAsAdmin(WidgetTester tester) async {
  E2eEnv.assertAdmin();
  await loginAs(
    tester,
    username: E2eEnv.adminUsername,
    password: E2eEnv.adminPassword,
  );
}

/// Same flow as [loginAsAdmin] but uses the regular e2e-user credentials.
/// Use for permission-gating specs that need a non-admin caller — e.g. a
/// Legacy Viewer / Legacy Editor group member (provisioned over the API)
/// or a user that belongs to no group at all.
Future<void> loginAsUser(WidgetTester tester) async {
  E2eEnv.assertUser();
  await loginAs(
    tester,
    username: E2eEnv.userUsername,
    password: E2eEnv.userPassword,
  );
}

/// Generic login: pumps a fresh app tree and walks the SetHomeserverUrl +
/// Login screens with [username]/[password], returning once `GroupSelect`
/// is on screen. [loginAsAdmin] / [loginAsUser] are thin wrappers.
Future<void> loginAs(
  WidgetTester tester, {
  required String username,
  required String password,
}) async {
  await resetPersistedAppState();

  await tester.pumpWidget(buildApp());

  await pumpUntilFound(tester, find.text('Server URL'));

  await tester.enterText(formField('url'), E2eEnv.baseUrl);
  await connectToServer(tester);

  await loginFromLoginScreen(tester, username: username, password: password);
}

/// Taps Connect on the "Connect to Server" screen and returns once the login
/// screen is up, tapping again whenever the app reports "Failed to connect to
/// server" -- as a user would -- until [timeout].
///
/// Needed because the iOS CI simulator's network is unreliable right after the
/// app launches. The Connect handler's `GET /featureConfig` failed there on the
/// generated client's 5-second connect timeout; on one attempt even a raw
/// socket could not reach the backend for over a minute, while a minute later
/// the same request took under a second. Only the first spec after launch is
/// exposed, which made it look like `smoke_login_test` itself was broken. A
/// server that is really down still fails, at [timeout].
Future<void> connectToServer(
  WidgetTester tester, {
  Duration timeout = const Duration(minutes: 2),
}) async {
  final connect = filledButton('Connect');
  final logIn = find.text('Log In');
  final failed = find.text('Failed to connect to server');
  final deadline = DateTime.now().add(timeout);
  var attempts = 0;

  while (DateTime.now().isBefore(deadline)) {
    // A previous attempt's snackbar can sit over the button.
    await pumpUntilFound(tester, connect.hitTestable());
    await tester.tap(connect.hitTestable());
    attempts++;

    while (DateTime.now().isBefore(deadline)) {
      await tester.pump(const Duration(milliseconds: 100));
      if (logIn.evaluate().isNotEmpty) return;
      if (failed.evaluate().isNotEmpty) break;
    }
    // Wait the failure out, so the next attempt's outcome is its own.
    await pumpUntilGone(tester, failed);
  }

  throw StateError(
    'Could not connect to the server in ${timeout.inSeconds}s '
    '($attempts attempts to tap Connect)',
  );
}

/// Wipes the persistent state a previous run may have left behind, so the
/// next `pumpWidget(buildApp())` always starts on the SetHomeserverUrl
/// ("Connect to Server") screen. Call before pumping the app tree.
///
/// flutter_secure_storage (JWT): iOS keychain entries are scoped to the
/// bundle id and survive `simctl uninstall` -- that's documented Apple
/// behavior, not a CI quirk. Without this wipe, a JWT written by a
/// prior `flutter drive` invocation auto-logs the app in and the test
/// never sees the login screen. Linux uses installLinuxDesktopMocks for
/// isolation so the channel call is skipped there.
///
/// SharedPreferences (basePath = homeserver URL): wiping it ensures we
/// always land on the SetHomeserverUrl screen first, even when multiple
/// `testWidgets` run inside one `flutter drive` (now possible since the
/// GoRouter is built per-State -- see `lib/main.dart:_ReceiptWrangler._router`).
///
/// SharedPreferences (themeMode): a spec that picks Dark must not leave every
/// later spec rendering in dark, so the theme choice goes back to "follow the
/// phone" too.
Future<void> resetPersistedAppState() async {
  if (!Platform.isLinux) {
    const secureChannel = MethodChannel(
      'plugins.it_nomads.com/flutter_secure_storage',
    );
    try {
      await secureChannel.invokeMethod('deleteAll', <String, dynamic>{
        'options': const <String, dynamic>{},
      });
    } catch (_) {
      // Best-effort: empty storage or unwired channel both fall through.
    }
  }
  await GlobalSharedPreferences.initialize();
  await GlobalSharedPreferences.instance.remove('basePath');
  await GlobalSharedPreferences.instance.remove(kThemeModeKey);
}

/// Waits for the login screen, enters [username]/[password], submits, and
/// returns once `GroupSelect` is on screen (= logged-in landing).
///
/// Split out of [loginAs] so specs that reach the login screen some other way
/// -- e.g. `login_qr_deep_link_test.dart`, which gets its server URL from a
/// deep link rather than typing it -- can reuse the credential half without
/// duplicating the locators or the landing assertion.
Future<void> loginFromLoginScreen(
  WidgetTester tester, {
  required String username,
  required String password,
}) async {
  await pumpUntilFound(tester, find.text('Log In'));

  await tester.enterText(formField('username'), username);
  await tester.enterText(formField('password'), password);
  await tester.tap(filledButton('Log In'));

  await pumpUntilFound(
    tester,
    find.byType(GroupSelect),
    timeout: const Duration(seconds: 15),
  );
}
