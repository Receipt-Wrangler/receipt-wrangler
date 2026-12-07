import 'package:flutter/material.dart';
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
       _mode = (read ?? readThemeModePreference)();

  final Future<void> Function(ThemeMode mode) _write;

  ThemeMode _mode;

  ThemeMode get themeMode => _mode;

  /// Applies [mode] at once, then persists it. A failed write puts the
  /// previous choice back and rethrows, so the screen can say so -- unless the
  /// user has already picked something else meanwhile, which then stands.
  Future<void> setThemeMode(ThemeMode mode) async {
    if (mode == _mode) {
      return;
    }

    final previous = _mode;
    _mode = mode;
    notifyListeners();

    try {
      await _write(mode);
    } catch (_) {
      if (_mode == mode) {
        _mode = previous;
        notifyListeners();
      }
      rethrow;
    }
  }
}
