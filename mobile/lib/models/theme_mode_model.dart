import 'package:material_ui/material_ui.dart';
import 'package:receipt_wrangler_mobile/service/theme_mode_preference.dart';

/// The user's System / Light / Dark choice, persisted on the device.
///
/// `MaterialApp.router` reads [themeMode] through a `Selector`, so a change
/// re-themes the whole app without touching the router. [read] and [write]
/// are seams for tests; production uses shared_preferences.
class ThemeModeModel extends ChangeNotifier {
  ThemeModeModel({
    ThemeMode Function()? read,
    Future<void> Function(ThemeMode mode)? write,
  }) : _write = write ?? writeThemeModePreference,
       _mode = (read ?? readThemeModePreference)() {
    _saved = _mode;
  }

  final Future<void> Function(ThemeMode mode) _write;

  ThemeMode _mode;

  /// The last choice the store confirmed: what a failed pick falls back to.
  late ThemeMode _saved;

  /// Numbers each pick, so a write that settles knows whether a newer pick
  /// has been made since.
  int _latest = 0;

  ThemeMode get themeMode => _mode;

  /// Applies [mode] at once, then persists it. A failed write rethrows, so the
  /// screen can say so. Only a failure of the newest pick rolls back, and it
  /// rolls back to the last choice that actually saved -- never to the choice
  /// shown before this pick, which may itself still be pending, or failed.
  Future<void> setThemeMode(ThemeMode mode) async {
    if (mode == _mode) {
      return;
    }

    final request = ++_latest;
    _mode = mode;
    notifyListeners();

    try {
      await _write(mode);
      _saved = mode;
    } catch (_) {
      if (request == _latest && _mode != _saved) {
        _mode = _saved;
        notifyListeners();
      }
      rethrow;
    }
  }
}
