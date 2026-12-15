// TEMPORARY: diagnostics for smoke_login_test failing on the iOS CI job after
// the Flutter 3.50 upgrade (Receipt-Wrangler/receipt-wrangler#770). After the
// Connect tap, "Log In" never appeared within 10s on either attempt, and the
// job log carried nothing else: `flutter drive` on iOS (Flutter 3.50, Xcode
// 26.5) no longer forwards the app's print output, so a diagnosis has to
// travel inside the failure message. Delete this file, and restore the plain
// tap in `loginAs`, once the cause is known.

import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:receipt_wrangler_mobile/client/client.dart';
import 'package:receipt_wrangler_mobile/persistence/global_shared_preferences.dart';

import 'env.dart';
import 'form_actions.dart';

const _usualTimeout = Duration(seconds: 10);
const _watchTimeout = Duration(seconds: 60);

/// Taps Connect and waits for the login screen. Behaves exactly like the old
/// tap-then-wait when "Log In" shows within [_usualTimeout]. Otherwise it keeps
/// watching for up to [_watchTimeout], then throws a timeline of how far the
/// Connect handler (`SetHomeserverUrl._submit`) got, plus timed probes of the
/// two things it awaits: the keychain read and `GET /featureConfig`.
Future<void> tapConnectAndAwaitLogin(WidgetTester tester) async {
  final connect = filledButton('Connect');
  final report = <String>[
    'connect hittable=${connect.hitTestable().evaluate().isNotEmpty}',
    'keyboard inset=${_logicalKeyboardInset(tester)}',
    'url field matches env=${_urlFieldText(tester) == E2eEnv.baseUrl}',
  ];
  final clientBefore = OpenApiClient.client;
  final snackbarsSeen = <String>{};
  var serverUrlGone = false;
  var basePathSaved = false;
  var clientRebuilt = false;
  Duration? logInAt;

  final start = DateTime.now();
  String at() => '+${DateTime.now().difference(start).inMilliseconds}ms';

  await tester.tap(connect);

  while (DateTime.now().difference(start) < _watchTimeout) {
    await tester.pump(const Duration(milliseconds: 100));
    if (!basePathSaved &&
        (GlobalSharedPreferences.instance.getString('basePath') ?? '')
            .isNotEmpty) {
      basePathSaved = true;
      report.add('${at()} basePath saved (the tap reached _submit)');
    }
    if (!clientRebuilt && !identical(OpenApiClient.client, clientBefore)) {
      clientRebuilt = true;
      report.add('${at()} API client rebuilt (keychain JWT read returned)');
    }
    for (final text in _snackbarTexts()) {
      if (snackbarsSeen.add(text)) report.add('${at()} snackbar "$text"');
    }
    if (!serverUrlGone && find.text('Server URL').evaluate().isEmpty) {
      serverUrlGone = true;
      report.add('${at()} "Server URL" left the screen');
    }
    if (find.text('Log In').evaluate().isNotEmpty) {
      logInAt = DateTime.now().difference(start);
      report.add('${at()} "Log In" appeared');
      break;
    }
  }

  if (logInAt != null && logInAt < _usualTimeout) return;

  report
    ..add('route=${_routePath(tester)}')
    ..add('screen texts=${_screenTexts()}')
    ..add('probe keychain read: ${await _probeKeychain()}')
    ..add('probe app client GET /featureConfig: ${await _probeAppClient()}')
    ..add('probe dart:io GET /featureConfig: ${await _probeRaw()}');

  throw StateError(
    '"Log In" did not appear within ${_usualTimeout.inSeconds}s of Connect '
    '(watched for ${_watchTimeout.inSeconds}s).\n'
    '${report.map(_redact).join('\n')}',
  );
}

double _logicalKeyboardInset(WidgetTester tester) =>
    tester.view.viewInsets.bottom / tester.view.devicePixelRatio;

String? _urlFieldText(WidgetTester tester) {
  final editable = find.descendant(
    of: formField('url'),
    matching: find.byType(EditableText),
  );
  if (editable.evaluate().isEmpty) return null;
  return tester.widget<EditableText>(editable.first).controller.text;
}

Iterable<String> _snackbarTexts() => find
    .descendant(of: find.byType(SnackBar), matching: find.byType(Text))
    .evaluate()
    .map((e) => (e.widget as Text).data ?? '')
    .where((t) => t.isNotEmpty);

List<String> _screenTexts() => find
    .byType(Text)
    .evaluate()
    .map((e) {
      final text = e.widget as Text;
      return text.data ?? text.textSpan?.toPlainText() ?? '';
    })
    .where((t) => t.trim().isNotEmpty)
    .toSet()
    .take(30)
    .toList();

String _routePath(WidgetTester tester) {
  try {
    final scaffold = find.byType(Scaffold);
    if (scaffold.evaluate().isEmpty) return '<no Scaffold>';
    return GoRouter.of(tester.element(scaffold.first))
        .routerDelegate
        .currentConfiguration
        .uri
        .path;
  } catch (e) {
    return '<${e.runtimeType}>';
  }
}

Future<String> _probeKeychain() => _timed(
      const FlutterSecureStorage(
        iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock),
      ).read(key: 'jwt'),
      const Duration(seconds: 5),
      (value) => value == null ? 'null' : 'a value',
    );

Future<String> _probeAppClient() => _timed(
      OpenApiClient.client.getFeatureConfigApi().getFeatureConfig(),
      const Duration(seconds: 20),
      (response) => 'HTTP ${response.statusCode}',
    );

Future<String> _probeRaw() {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
  Future<String> get() async {
    final request =
        await client.getUrl(Uri.parse('${E2eEnv.baseUrl}/featureConfig'));
    final response = await request.close();
    await response.drain<void>();
    return 'HTTP ${response.statusCode}';
  }

  return _timed(get(), const Duration(seconds: 20), (s) => s)
      .whenComplete(client.close);
}

/// Runs [future] against [limit] and describes the outcome with its latency.
Future<String> _timed<T>(
  Future<T> future,
  Duration limit,
  String Function(T) describe,
) async {
  final watch = Stopwatch()..start();
  try {
    final value = await future.timeout(limit);
    return 'ok in ${watch.elapsedMilliseconds}ms (${describe(value)})';
  } catch (e) {
    return 'failed after ${watch.elapsedMilliseconds}ms: ${_describeError(e)}';
  }
}

String _describeError(Object e) {
  if (e is DioException) {
    return 'DioException ${e.type.name} '
        'error=${e.error.runtimeType} message=${e.message ?? e.error}';
  }
  return '${e.runtimeType}: $e';
}

/// The backend URL is a repository secret. GitHub masks the exact value, but
/// not the bare host an error message may carry, so replace both.
String _redact(String line) {
  final base = E2eEnv.baseUrl;
  var out = line;
  if (base.isNotEmpty) out = out.replaceAll(base, '<E2E_BASE_URL>');
  final host = Uri.tryParse(base)?.host ?? '';
  if (host.isNotEmpty) out = out.replaceAll(host, '<host>');
  return out;
}
