import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:receipt_wrangler_mobile/models/theme_mode_model.dart';
import 'package:receipt_wrangler_mobile/persistence/global_shared_preferences.dart';
import 'package:receipt_wrangler_mobile/service/theme_mode_preference.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('themeModeFromStorage', () {
    test('reads the three stored names', () {
      expect(themeModeFromStorage('system'), ThemeMode.system);
      expect(themeModeFromStorage('light'), ThemeMode.light);
      expect(themeModeFromStorage('dark'), ThemeMode.dark);
    });

    test('a missing or unknown value follows the phone', () {
      expect(themeModeFromStorage(null), ThemeMode.system);
      expect(themeModeFromStorage(''), ThemeMode.system);
      expect(themeModeFromStorage('DARK'), ThemeMode.system);
      expect(themeModeFromStorage('sepia'), ThemeMode.system);
    });
  });

  group('the shared_preferences round trip', () {
    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      await GlobalSharedPreferences.initialize();
      await GlobalSharedPreferences.instance.remove(kThemeModeKey);
    });

    test('nothing stored reads as system', () {
      expect(readThemeModePreference(), ThemeMode.system);
    });

    test('a written choice is stored under "themeMode" by name', () async {
      await writeThemeModePreference(ThemeMode.dark);

      expect(GlobalSharedPreferences.instance.getString('themeMode'), 'dark');
      expect(readThemeModePreference(), ThemeMode.dark);
    });

    test('a model built from storage starts on the stored choice', () async {
      await GlobalSharedPreferences.instance.setString(kThemeModeKey, 'light');

      expect(ThemeModeModel().themeMode, ThemeMode.light);
    });
  });

  group('ThemeModeModel', () {
    test('starts on what read returns', () {
      final model = ThemeModeModel(
        read: () => ThemeMode.dark,
        write: (_) async {},
      );

      expect(model.themeMode, ThemeMode.dark);
    });

    test(
      'applies a choice before the write finishes, then persists it',
      () async {
        final written = <ThemeMode>[];
        final pending = Completer<void>();
        final model = ThemeModeModel(
          read: () => ThemeMode.system,
          write: (mode) {
            written.add(mode);
            return pending.future;
          },
        );
        var notifications = 0;
        model.addListener(() => notifications++);

        final done = model.setThemeMode(ThemeMode.dark);

        expect(model.themeMode, ThemeMode.dark);
        expect(notifications, 1);
        expect(written, [ThemeMode.dark]);

        pending.complete();
        await done;
        expect(model.themeMode, ThemeMode.dark);
        expect(notifications, 1);
      },
    );

    test('re-choosing the current mode writes nothing', () async {
      var writes = 0;
      final model = ThemeModeModel(
        read: () => ThemeMode.light,
        write: (_) async => writes++,
      );
      var notifications = 0;
      model.addListener(() => notifications++);

      await model.setThemeMode(ThemeMode.light);

      expect(writes, 0);
      expect(notifications, 0);
    });

    test('a failed write puts the previous choice back and rethrows', () async {
      final model = ThemeModeModel(
        read: () => ThemeMode.light,
        write: (_) async => throw Exception('disk full'),
      );
      final seen = <ThemeMode>[];
      model.addListener(() => seen.add(model.themeMode));

      await expectLater(model.setThemeMode(ThemeMode.dark), throwsException);

      expect(model.themeMode, ThemeMode.light);
      expect(seen, [ThemeMode.dark, ThemeMode.light]);
    });

    test('a newer choice is not undone by an older write failing', () async {
      final failing = Completer<void>();
      final model = ThemeModeModel(
        read: () => ThemeMode.system,
        write:
            (mode) => mode == ThemeMode.dark ? failing.future : Future.value(),
      );

      final first = model.setThemeMode(ThemeMode.dark);
      await model.setThemeMode(ThemeMode.light);
      failing.completeError(Exception('disk full'));

      await expectLater(first, throwsException);
      expect(model.themeMode, ThemeMode.light);
    });

    group('with every write still pending', () {
      late List<Completer<void>> writes;

      ThemeModeModel modelStartingOn(ThemeMode initial) {
        writes = [];
        return ThemeModeModel(
          read: () => initial,
          write: (_) {
            final write = Completer<void>();
            writes.add(write);
            return write.future;
          },
        );
      }

      test(
        'an older failure does not undo a newer pick that matches it',
        () async {
          final model = modelStartingOn(ThemeMode.light);

          final dark = model.setThemeMode(ThemeMode.dark);
          final system = model.setThemeMode(ThemeMode.system);
          final darkAgain = model.setThemeMode(ThemeMode.dark);

          writes[0].completeError(Exception('disk full'));
          await expectLater(dark, throwsException);
          writes[1].complete();
          writes[2].complete();
          await system;
          await darkAgain;

          // The store holds Dark, so the screen must too.
          expect(model.themeMode, ThemeMode.dark);
        },
      );

      test('the newest failure falls back to the last saved choice, not to '
          'a pick that never saved', () async {
        final model = modelStartingOn(ThemeMode.system);

        final dark = model.setThemeMode(ThemeMode.dark);
        final light = model.setThemeMode(ThemeMode.light);

        writes[0].completeError(Exception('disk full'));
        await expectLater(dark, throwsException);
        writes[1].completeError(Exception('disk full'));
        await expectLater(light, throwsException);

        expect(model.themeMode, ThemeMode.system);
      });
    });
  });
}
