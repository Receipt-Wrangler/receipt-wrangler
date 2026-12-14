import 'package:material_ui/material_ui.dart';
import 'package:receipt_wrangler_mobile/persistence/global_shared_preferences.dart';

/// The shared_preferences key holding the user's theme choice. Device-local on
/// purpose: it is a property of this phone's screen, not of the account, so it
/// never goes to the server (desktop keeps its own in localStorage).
const String kThemeModeKey = 'themeMode';

/// `system` / `light` / `dark` -- [ThemeMode]'s own names, so the stored value
/// reads the same as the enum.
ThemeMode themeModeFromStorage(String? value) {
  for (final mode in ThemeMode.values) {
    if (mode.name == value) {
      return mode;
    }
  }
  // Missing (never chosen) or unknown (written by some later build): follow
  // the phone, which is what an app without the setting did.
  return ThemeMode.system;
}

ThemeMode readThemeModePreference() => themeModeFromStorage(
  GlobalSharedPreferences.instance.getString(kThemeModeKey),
);

/// Persists [mode]. Throws when the platform reports the write failed, so the
/// caller can roll back rather than show a choice that will not survive a
/// restart.
Future<void> writeThemeModePreference(ThemeMode mode) async {
  final saved = await GlobalSharedPreferences.instance.setString(
    kThemeModeKey,
    mode.name,
  );
  if (!saved) {
    throw Exception('Could not save the theme preference');
  }
}
