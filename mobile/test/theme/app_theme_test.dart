import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:receipt_wrangler_mobile/constants/colors.dart';
import 'package:receipt_wrangler_mobile/theme/app_colors.dart';
import 'package:receipt_wrangler_mobile/theme/app_theme.dart';

double relativeLuminance(Color c) {
  double channel(double v) =>
      v <= 0.03928 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4) as double;
  return 0.2126 * channel(c.r) + 0.7152 * channel(c.g) + 0.0722 * channel(c.b);
}

double contrastRatio(Color a, Color b) {
  final la = relativeLuminance(a);
  final lb = relativeLuminance(b);
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}

/// [fg] may be translucent; [bg] must be opaque. A translucent foreground is
/// measured as it actually renders, composited over [bg].
void expectAtLeast(String what, Color fg, Color bg, double floor) {
  final measured = contrastRatio(Color.alphaBlend(fg, bg), bg);
  expect(
    measured,
    greaterThanOrEqualTo(floor),
    reason:
        "$what measures ${measured.toStringAsFixed(2)}:1 against its "
        "background, under the ${floor}:1 floor",
  );
}

/// `ColorScheme` silently falls back for any role it is not given, and in this
/// scheme every fallback lands on pure black or pure white. So a role dropped
/// from `buildAppTheme` does not fail to compile and does not fail any widget
/// test -- it just puts black borders and black "muted" text back across the
/// whole app. These assertions are the only thing that notices.
void main() {
  final theme = buildAppTheme();
  final scheme = theme.colorScheme;

  group("the neutral roles are spelled out, not left to fall back", () {
    test("outline and outlineVariant are slate, not onBackground", () {
      // outlineVariant is $accent-palette 200; outline is the one deliberate
      // half-step off the palette (see borderSlate's doc comment).
      expect(scheme.outline, borderSlate);
      expect(scheme.outlineVariant, slate200);
      expect(scheme.outline, isNot(scheme.onSurface));
      expect(scheme.outline, isNot(slate300));
      expect(scheme.outlineVariant, isNot(scheme.onSurface));
    });

    test("onSurfaceVariant is muted, not a second copy of onSurface", () {
      expect(scheme.onSurfaceVariant, slate500);
      expect(scheme.onSurfaceVariant, isNot(scheme.onSurface));
    });

    test("the surfaceContainer family is tonal, not all one white", () {
      expect(scheme.surfaceContainerLowest, Colors.white);
      expect(scheme.surfaceContainerLow, Colors.white);
      expect(scheme.surfaceContainer, slate100);
      expect(scheme.surfaceContainerHigh, slate100);
      expect(scheme.surfaceContainerHighest, slate200);
      expect(scheme.surfaceDim, slate50);
      expect(scheme.surfaceContainer, isNot(scheme.surface));
      expect(scheme.surfaceContainerHighest, isNot(scheme.surface));
    });

    test("secondaryContainer does not fall through to the #8EA1AC slate", () {
      expect(scheme.secondaryContainer, slate100);
      expect(scheme.secondaryContainer, isNot(scheme.secondary));
      expect(scheme.onSecondaryContainer, slate700);
    });

    test("primaryContainer carries the accent tint and its readable text", () {
      // accentTint is the design's 8% wash; onPrimaryContainer is
      // $primary-palette 700, the web theme's own "darker" stop.
      expect(scheme.primaryContainer, accentTint);
      expect(scheme.onPrimaryContainer, accentBlueDark);
      expect(scheme.primaryContainer, isNot(scheme.primary));
    });
  });

  group("the roles the app already had are unchanged", () {
    test("primary, error and the surface pair", () {
      // Brand palette stops, from desktop/src/variables.scss: primary 500,
      // accent 500 (the old secondary), warn 500.
      expect(scheme.primary, const Color(0xFF27B1FF));
      expect(scheme.onPrimary, const Color(0xFFFFFFFF));
      expect(scheme.secondary, const Color(0xFF8EA1AC));
      expect(scheme.error, const Color(0xFFd63333));
      expect(scheme.surface, const Color(0xFFFFFFFF));
      expect(scheme.onSurface, const Color(0xFF000000));
      expect(scheme.brightness, Brightness.light);
    });

    test("Material 3 and Raleway", () {
      expect(theme.useMaterial3, isTrue);
      expect(theme.textTheme.bodyMedium?.fontFamily, appFontFamily);
    });
  });

  group("a selected chip is readable", () {
    // Material 3 resolves a chip's label colour out of `labelStyle`, never
    // `secondaryLabelStyle`, so the selected colour has to be a WidgetStateColor
    // on that style. Left to the M3 defaults it is `onSecondaryContainer` --
    // dark slate on the #27B1FF fill, which is what the pickers shipped with.
    Color labelColorFor(Set<WidgetState> states) {
      final color = theme.chipTheme.labelStyle!.color!;
      return WidgetStateProperty.resolveAs<Color?>(color, states)!;
    }

    test("selected is onPrimary, over the primary fill", () {
      expect(theme.chipTheme.selectedColor, scheme.primary);
      expect(labelColorFor({WidgetState.selected}), scheme.onPrimary);
    });

    test("unselected is the readable slate", () {
      expect(labelColorFor(const <WidgetState>{}), slate700);
    });

    test(
      "the label style keeps the app font, since it replaces the default",
      () {
        expect(theme.chipTheme.labelStyle?.fontFamily, appFontFamily);
        expect(theme.chipTheme.labelStyle?.fontSize, isNotNull);
      },
    );
  });

  test("the bottom nav's selected pill does not ride secondaryContainer", () {
    // The regression this guards: NavigationBar takes its indicator from
    // `secondaryContainer`. Before that role was named it fell through to the
    // #8EA1AC secondary -- a solid pill. Naming it slate-100 (correct for its
    // other consumers) made the selected destination a near-white pill on a
    // near-white bar, on every main screen. Nothing else notices.
    final nav = theme.navigationBarTheme;

    // accentContainer is $primary-palette 50 -- the same stop desktop pairs
    // with accentBlueDark in roles/role-presets.ts.
    expect(nav.indicatorColor, accentContainer);
    expect(nav.indicatorColor, isNot(scheme.secondaryContainer));
    expect(nav.indicatorColor, isNot(scheme.surface));

    Color iconColorFor(Set<WidgetState> states) =>
        nav.iconTheme!.resolve(states)!.color!;
    Color labelColorFor(Set<WidgetState> states) =>
        nav.labelTextStyle!.resolve(states)!.color!;

    expect(iconColorFor({WidgetState.selected}), accentBlueDark);
    expect(labelColorFor({WidgetState.selected}), accentBlueDark);
    expect(iconColorFor(const <WidgetState>{}), slate700);
    expect(labelColorFor(const <WidgetState>{}), slate700);
  });

  test("an app bar's leading and action icons are the same grey", () {
    // M3 takes leading from onSurface and actions from onSurfaceVariant, so a
    // bar carrying both renders two different colours unless both are pinned.
    expect(theme.appBarTheme.iconTheme?.color, slate700);
    expect(theme.appBarTheme.actionsIconTheme?.color, slate700);
  });

  group("non-text contrast clears WCAG 2.1 SC 1.4.11", () {
    // Measured rather than pinned to hex values, so the assertions keep holding
    // through a palette tweak and fail only when one actually breaks
    // accessibility. The borders started at pure black (21:1), went to the
    // design's #CBD5E1 (1.48:1, a fail) and now sit here.
    BorderSide sideFor(Set<WidgetState> states) {
      final border = theme.inputDecorationTheme.border!;
      return (border as WidgetStateProperty<InputBorder>)
          .resolve(states)
          .borderSide;
    }

    test("a field's resting border is a visible boundary", () {
      expectAtLeast("outline", scheme.outline, scheme.surface, 3.0);
      expectAtLeast(
        "the resting field border",
        sideFor(const <WidgetState>{}).color,
        scheme.surface,
        3.0,
      );
    });

    test("the focused border is visible -- primary alone is not", () {
      final focused = sideFor({WidgetState.focused}).color;

      expectAtLeast("the focused field border", focused, scheme.surface, 3.0);
      // The specific trap: M3 uses colorScheme.primary here, and this app's
      // primary is #27B1FF at 2.38:1.
      expect(focused, isNot(scheme.primary));
    });

    test("muted text clears the 4.5:1 text floor, not just 3:1", () {
      expectAtLeast(
        "onSurfaceVariant",
        scheme.onSurfaceVariant,
        scheme.surface,
        4.5,
      );
    });

    test("the accent used as a foreground is readable on its tints", () {
      // 3:1, the non-text floor. These are the two places accentBlueDark is
      // also used for small TEXT (the nav's selected label, the editor chip's
      // label), where the floor is 4.5:1 and they measure ~3.6. Closeable
      // on-palette by moving the accent from $primary-palette 700 to 800
      // (#0072b4, which clears every floor); left at 700 deliberately because
      // 800 reads navy. Recorded in mobile/CLAUDE.md.
      expectAtLeast(
        "accentBlueDark on primaryContainer",
        scheme.onPrimaryContainer,
        scheme.primaryContainer,
        3.0,
      );
      expectAtLeast(
        "the nav's selected icon on its pill",
        accentBlueDark,
        accentContainer,
        3.0,
      );
    });

    test("the focused floating label is text, so it clears the text floor", () {
      final style = (theme.inputDecorationTheme.floatingLabelStyle!
              as WidgetStateProperty<TextStyle>)
          .resolve({WidgetState.focused});

      expectAtLeast(
        "the focused floating label",
        style.color!,
        scheme.surface,
        4.5,
      );
      // Material's default is colorScheme.primary at 2.38:1.
      expect(style.color, isNot(scheme.primary));
    });
  });

  group("the input border resolves every state", () {
    // Setting `border` to a WidgetStateInputBorder makes InputDecorator skip
    // `_getDefaultBorder` entirely, so this theme owns all four states rather
    // than only the ones it meant to change. A dropped branch is invisible:
    // nothing fails to compile and no other test looks.
    BorderSide sideFor(Set<WidgetState> states) {
      final border = theme.inputDecorationTheme.border!;
      return (border as WidgetStateProperty<InputBorder>)
          .resolve(states)
          .borderSide;
    }

    test("enabled is the outline, at the design's 1.5px", () {
      final side = sideFor(const <WidgetState>{});

      expect(side.color, scheme.outline);
      expect(side.width, 1.5);
    });

    test("focused is the darker accent at 2px", () {
      final side = sideFor({WidgetState.focused});

      expect(side.color, accentBlueDark);
      expect(side.width, 2);
    });

    test("error is the error colour, focused or not", () {
      expect(sideFor({WidgetState.error}).color, scheme.error);
      expect(
        sideFor({WidgetState.error, WidgetState.focused}).color,
        scheme.error,
      );
      expect(sideFor({WidgetState.error, WidgetState.focused}).width, 2);
    });

    test("error beats focus, so a bad value never looks merely focused", () {
      expect(
        sideFor({WidgetState.error, WidgetState.focused}).color,
        isNot(accentBlueDark),
      );
    });

    test("disabled is faint and is neither of the above", () {
      final side = sideFor({WidgetState.disabled});

      expect(side.color, isNot(scheme.outline));
      expect(side.color, isNot(scheme.error));
      expect(side.color.a, lessThan(1.0));
    });

    test("every state keeps the 10px radius", () {
      final border =
          theme.inputDecorationTheme.border!
              as WidgetStateProperty<InputBorder>;

      for (final states in const [
        <WidgetState>{},
        {WidgetState.focused},
        {WidgetState.error},
        {WidgetState.disabled},
      ]) {
        final resolved = border.resolve(states) as OutlineInputBorder;
        expect(resolved.borderRadius, BorderRadius.circular(10));
      }
    });
  });

  group("light stays exactly as it was", () {
    // The dark theme is built by the same function, so every knob it turns has
    // to be inert here. Each of these is a ThemeData default light relied on
    // before the dark theme existed.
    test("the dark-only knobs are left at their defaults", () {
      final plain = ThemeData(
        fontFamily: appFontFamily,
        colorScheme: scheme,
        useMaterial3: true,
      );

      expect(theme.scaffoldBackgroundColor, plain.scaffoldBackgroundColor);
      expect(theme.appBarTheme.backgroundColor, isNull);
      expect(theme.appBarTheme.surfaceTintColor, isNull);
      expect(theme.popupMenuTheme, plain.popupMenuTheme);
      expect(theme.dialogTheme, plain.dialogTheme);
      expect(theme.snackBarTheme, plain.snackBarTheme);
      expect(theme.textTheme, plain.textTheme);
      expect(theme.inputDecorationTheme.errorStyle, isNull);
    });

    test("the bottom sheet stays white, tint included", () {
      expect(theme.bottomSheetTheme.backgroundColor, Colors.white);
      expect(theme.bottomSheetTheme.modalBackgroundColor, Colors.white);
      expect(theme.bottomSheetTheme.surfaceTintColor, Colors.white);
    });

    test("it carries the light AppColors", () {
      expect(theme.extension<AppColors>(), same(AppColors.light));
    });

    test("the ThemeData colours the sweep replaced still match", () {
      // receipt_form's add icons moved from primaryColor to colorScheme.primary
      // (primaryColor is the SURFACE colour in a dark ThemeData).
      expect(theme.primaryColor, scheme.primary);
      // The signed-in user's comment bubble was primaryColorLight.
      expect(theme.primaryColorLight, AppColors.light.commentBubbleMine);
    });

    test("every AppColors light value equals the literal it replaced", () {
      const c = AppColors.light;

      expect(c.neutralFill, Colors.grey[200]);
      expect(c.helperText, Colors.grey[600]);
      // `Colors.grey` is a MaterialColor, whose == also compares the runtime
      // type; its primary value is shade 500.
      expect(c.tone(StatusTone.pending).tint, Colors.grey.shade500);
      expect(c.tone(StatusTone.pending).bar, Colors.grey.shade500);
      expect(c.cardBorder, Colors.black.withValues(alpha: 0.06));
      expect(c.cardShadow, Colors.black.withValues(alpha: 0.05));
      expect(c.totalValid.surface, Colors.green.shade50);
      expect(c.totalValid.border, Colors.green.shade300);
      expect(c.totalValid.icon, Colors.green.shade600);
      expect(c.totalValid.text, Colors.green.shade800);
      expect(c.totalInvalid.surface, Colors.red.shade50);
      expect(c.totalInvalid.border, Colors.red.shade300);
      expect(c.totalInvalid.icon, Colors.red.shade600);
      expect(c.totalInvalid.text, Colors.red.shade800);
      expect(c.noticeSurface, noticeSurface);
      expect(c.onNoticeSurface, onNoticeSurface);
      expect(c.noticeIcon, onNoticeSurface);
      expect(c.rowDivider, slate100);
      expect(c.accentText, accentBlueDark);
      expect(c.selectedChipBorder, selectedChipBorder);
      expect(c.historyRemovedSurface, historyRemovedSurface);
      expect(c.historyRemovedText, historyRemovedText);
      expect(c.historyAddedSurface, historyAddedSurface);
      expect(c.historyAddedText, historyAddedText);
      expect(c.historyNoticeSurface, accentTint);
      expect(c.historyNoticeText, historyNoticeText);
      expect(c.disabledFill, slate300);
      expect(c.onDisabledFill, scheme.onPrimary);
      expect(c.splitIcon, isNull);
      for (final tone in StatusTone.values) {
        expect(c.tone(tone).label, isNull, reason: tone.name);
        expect(c.tone(tone).bar, c.tone(tone).tint, reason: tone.name);
      }
    });
  });

  group("the dark theme", () {
    final dark = buildAppDarkTheme();
    final d = dark.colorScheme;
    const c = AppColors.dark;

    // The four surfaces the app layers, back to front.
    final canvas = d.surfaceDim;
    final chrome = d.surfaceContainer;
    final card = d.surface;
    final raised = d.surfaceContainerHigh;
    final surfaces = {
      "canvas": canvas,
      "chrome": chrome,
      "card": card,
      "raised": raised,
    };

    test("is dark, Material 3, Raleway, and carries the dark AppColors", () {
      expect(d.brightness, Brightness.dark);
      expect(dark.brightness, Brightness.dark);
      expect(dark.useMaterial3, isTrue);
      expect(dark.textTheme.bodyMedium?.fontFamily, appFontFamily);
      expect(dark.extension<AppColors>(), same(AppColors.dark));
    });

    test("writes out every role -- none is left to a fallback", () {
      // Pinned to the design's token table: a fallback would land on a light
      // value or on pure black/white, and nothing else would fail.
      const expected = <String, int>{
        "primary": 0xFF27B1FF,
        "onPrimary": 0xFF0F172A,
        "primaryContainer": 0xFF13304C,
        "onPrimaryContainer": 0xFF85D2FF,
        "secondary": 0xFF94A3B8,
        "onSecondary": 0xFF0F172A,
        "secondaryContainer": 0xFF334155,
        "onSecondaryContainer": 0xFFCBD5E1,
        "tertiary": 0xFF94A3B8,
        "onTertiary": 0xFF0F172A,
        "tertiaryContainer": 0xFF334155,
        "onTertiaryContainer": 0xFFCBD5E1,
        "error": 0xFFE88C8C,
        "onError": 0xFF0F172A,
        "errorContainer": 0xFF462B39,
        "onErrorContainer": 0xFFF2BFBF,
        "surface": 0xFF1E293B,
        "onSurface": 0xFFF8FAFC,
        "onSurfaceVariant": 0xFF94A3B8,
        "outline": 0xFF7E8DA1,
        "outlineVariant": 0xFF334155,
        "shadow": 0xFF000000,
        "scrim": 0xFF000000,
        "inverseSurface": 0xFFE2E8F0,
        "onInverseSurface": 0xFF0F172A,
        "inversePrimary": 0xFF0086D4,
        "surfaceTint": 0xFF27B1FF,
        "surfaceDim": 0xFF0B1120,
        "surfaceBright": 0xFF334155,
        "surfaceContainerLowest": 0xFF0B1120,
        "surfaceContainerLow": 0xFF1E293B,
        "surfaceContainer": 0xFF0F172A,
        "surfaceContainerHigh": 0xFF334155,
        "surfaceContainerHighest": 0xFF475569,
      };
      final actual = <String, Color>{
        "primary": d.primary,
        "onPrimary": d.onPrimary,
        "primaryContainer": d.primaryContainer,
        "onPrimaryContainer": d.onPrimaryContainer,
        "secondary": d.secondary,
        "onSecondary": d.onSecondary,
        "secondaryContainer": d.secondaryContainer,
        "onSecondaryContainer": d.onSecondaryContainer,
        "tertiary": d.tertiary,
        "onTertiary": d.onTertiary,
        "tertiaryContainer": d.tertiaryContainer,
        "onTertiaryContainer": d.onTertiaryContainer,
        "error": d.error,
        "onError": d.onError,
        "errorContainer": d.errorContainer,
        "onErrorContainer": d.onErrorContainer,
        "surface": d.surface,
        "onSurface": d.onSurface,
        "onSurfaceVariant": d.onSurfaceVariant,
        "outline": d.outline,
        "outlineVariant": d.outlineVariant,
        "shadow": d.shadow,
        "scrim": d.scrim,
        "inverseSurface": d.inverseSurface,
        "onInverseSurface": d.onInverseSurface,
        "inversePrimary": d.inversePrimary,
        "surfaceTint": d.surfaceTint,
        "surfaceDim": d.surfaceDim,
        "surfaceBright": d.surfaceBright,
        "surfaceContainerLowest": d.surfaceContainerLowest,
        "surfaceContainerLow": d.surfaceContainerLow,
        "surfaceContainer": d.surfaceContainer,
        "surfaceContainerHigh": d.surfaceContainerHigh,
        "surfaceContainerHighest": d.surfaceContainerHighest,
      };

      expected.forEach((role, value) {
        expect(actual[role], Color(value), reason: role);
      });
    });

    test("outline is the 3:1 half-step, not the design's #64748B", () {
      expect(d.outline, borderSlate);
      expect(d.outline, isNot(const Color(0xFF64748B)));
      expect(d.outline, isNot(d.onSurface));
    });

    test("the knobs light leaves alone are turned", () {
      expect(dark.scaffoldBackgroundColor, canvas);
      expect(dark.appBarTheme.backgroundColor, chrome);
      expect(dark.appBarTheme.surfaceTintColor, Colors.transparent);
      expect(dark.popupMenuTheme.color, raised);
      expect(dark.dialogTheme.backgroundColor, raised);
      expect(dark.snackBarTheme.backgroundColor, raised);
      expect(dark.bottomSheetTheme.backgroundColor, card);
      expect(dark.bottomSheetTheme.modalBackgroundColor, card);
      expect(dark.bottomSheetTheme.surfaceTintColor, card);
      // A replaced content style must keep the app font.
      expect(dark.dialogTheme.contentTextStyle?.fontFamily, appFontFamily);
      expect(dark.snackBarTheme.contentTextStyle?.fontFamily, appFontFamily);
    });

    group("text clears 4.5:1 on every surface it sits on", () {
      test("body, display and muted text", () {
        surfaces.forEach((name, bg) {
          expectAtLeast("onSurface on $name", d.onSurface, bg, 4.5);
          expectAtLeast(
            "body text on $name",
            dark.textTheme.bodyMedium!.color!,
            bg,
            4.5,
          );
          expectAtLeast(
            "display text on $name",
            dark.textTheme.headlineSmall!.color!,
            bg,
            4.5,
          );
        });
        // onSurfaceVariant is 4.04:1 on raised -- which is why the dialog's
        // content text is lifted, below. Everywhere else it holds.
        for (final name in ["canvas", "chrome", "card"]) {
          expectAtLeast(
            "onSurfaceVariant on $name",
            d.onSurfaceVariant,
            surfaces[name]!,
            4.5,
          );
        }
        expectAtLeast("helper text on a card", c.helperText, card, 4.5);
      });

      test("dialogs and snackbars, on the raised surface", () {
        expectAtLeast(
          "dialog content",
          dark.dialogTheme.contentTextStyle!.color!,
          raised,
          4.5,
        );
        expectAtLeast(
          "snackbar content",
          dark.snackBarTheme.contentTextStyle!.color!,
          raised,
          4.5,
        );
        expectAtLeast(
          "snackbar action",
          dark.snackBarTheme.actionTextColor!,
          raised,
          4.5,
        );
      });

      test("the on-colours over their own fills", () {
        expectAtLeast("onPrimary", d.onPrimary, d.primary, 4.5);
        expectAtLeast(
          "onPrimaryContainer",
          d.onPrimaryContainer,
          d.primaryContainer,
          4.5,
        );
        expectAtLeast(
          "onSecondaryContainer",
          d.onSecondaryContainer,
          d.secondaryContainer,
          4.5,
        );
        expectAtLeast(
          "onErrorContainer",
          d.onErrorContainer,
          d.errorContainer,
          4.5,
        );
        expectAtLeast(
          "onInverseSurface",
          d.onInverseSurface,
          d.inverseSurface,
          4.5,
        );
        expectAtLeast("onError", d.onError, d.error, 4.5);
      });

      test("an error message under a field", () {
        // Forms live on cards, sheets and the canvas, and a date picker's text
        // entry shows "Invalid format" on the raised dialog surface. The error
        // red is 4.22:1 there, so error TEXT is a step lighter; borders and
        // icons keep the red (see the 3:1 group below).
        final errorText =
            dark.inputDecorationTheme.errorStyle?.color ?? d.error;
        expect(errorText, isNot(d.error));
        for (final name in ["card", "canvas", "raised"]) {
          expectAtLeast("error text on $name", errorText, surfaces[name]!, 4.5);
        }
      });

      test("an unselected chip's label", () {
        final label =
            WidgetStateProperty.resolveAs<Color?>(
              dark.chipTheme.labelStyle!.color!,
              const <WidgetState>{},
            )!;
        expect(label, d.onSecondaryContainer);
        for (final name in ["canvas", "card", "raised"]) {
          expectAtLeast("chip label on $name", label, surfaces[name]!, 4.5);
        }
        final selected =
            WidgetStateProperty.resolveAs<Color?>(
              dark.chipTheme.labelStyle!.color!,
              {WidgetState.selected},
            )!;
        expectAtLeast("selected chip label", selected, d.primary, 4.5);
      });

      test("the bottom nav", () {
        final nav = dark.navigationBarTheme;
        Color label(Set<WidgetState> states) =>
            nav.labelTextStyle!.resolve(states)!.color!;
        Color icon(Set<WidgetState> states) =>
            nav.iconTheme!.resolve(states)!.color!;
        final pill = Color.alphaBlend(nav.indicatorColor!, chrome);

        expectAtLeast(
          "selected nav label",
          label({WidgetState.selected}),
          chrome,
          4.5,
        );
        expectAtLeast("idle nav label", label(const {}), chrome, 4.5);
        expectAtLeast(
          "selected nav icon on its pill",
          icon({WidgetState.selected}),
          pill,
          3.0,
        );
        expectAtLeast("idle nav icon", icon(const {}), chrome, 3.0);
      });

      test("receipt status labels, on the list canvas and on a card", () {
        for (final tone in StatusTone.values) {
          final colors = c.tone(tone);
          for (final name in ["canvas", "card"]) {
            final bg = surfaces[name]!;
            final wash = Color.alphaBlend(colors.tint, bg);
            expectAtLeast(
              "${tone.name} label on its wash over $name",
              colors.label!,
              wash,
              4.5,
            );
            expectAtLeast("${tone.name} marker on $name", colors.bar, bg, 3.0);
          }
        }
      });

      test("the app's own accent, notice, history and total colours", () {
        for (final name in ["canvas", "card"]) {
          expectAtLeast(
            "accent text on $name",
            c.accentText,
            surfaces[name]!,
            4.5,
          );
        }
        expectAtLeast("notice text", c.onNoticeSurface, c.noticeSurface, 4.5);
        expectAtLeast("notice icon", c.noticeIcon, c.noticeSurface, 3.0);

        for (final (what, fg, wash) in [
          ("removed", c.historyRemovedText, c.historyRemovedSurface),
          ("added", c.historyAddedText, c.historyAddedSurface),
          ("notice", c.historyNoticeText, c.historyNoticeSurface),
          ("valid total", c.totalValid.text, c.totalValid.surface),
          ("invalid total", c.totalInvalid.text, c.totalInvalid.surface),
        ]) {
          expectAtLeast(
            "history/total $what text",
            fg,
            Color.alphaBlend(wash, card),
            4.5,
          );
        }
        for (final (what, fg, wash) in [
          ("valid", c.totalValid.icon, c.totalValid.surface),
          ("invalid", c.totalInvalid.icon, c.totalInvalid.surface),
        ]) {
          expectAtLeast(
            "$what total icon",
            fg,
            Color.alphaBlend(wash, card),
            3.0,
          );
        }
        expectAtLeast("own comment", d.onSurface, c.commentBubbleMine, 4.5);
        expectAtLeast("other comment", d.onSurface, c.neutralFill, 4.5);
      });
    });

    group("borders and icons clear 3:1 on every surface they sit on", () {
      BorderSide sideFor(Set<WidgetState> states) {
        final border = dark.inputDecorationTheme.border!;
        return (border as WidgetStateProperty<InputBorder>)
            .resolve(states)
            .borderSide;
      }

      test("a field's resting, focused and error borders", () {
        // Fields sit on cards, sheets and dialogs; the filter screen also puts
        // them straight on the canvas.
        for (final name in ["canvas", "card", "raised"]) {
          final bg = surfaces[name]!;
          expectAtLeast("outline on $name", d.outline, bg, 3.0);
          expectAtLeast(
            "resting border on $name",
            sideFor(const <WidgetState>{}).color,
            bg,
            3.0,
          );
          expectAtLeast(
            "focused border on $name",
            sideFor({WidgetState.focused}).color,
            bg,
            3.0,
          );
          expectAtLeast(
            "error border on $name",
            sideFor({WidgetState.error}).color,
            bg,
            3.0,
          );
        }
      });

      test("toolbar icons on the app bar", () {
        expectAtLeast(
          "leading icons",
          dark.appBarTheme.iconTheme!.color!,
          chrome,
          3.0,
        );
        expectAtLeast(
          "action icons",
          dark.appBarTheme.actionsIconTheme!.color!,
          chrome,
          3.0,
        );
      });

      test("an unselected radio or checkbox, and the split icon", () {
        expectAtLeast(
          "onSurfaceVariant on a card",
          d.onSurfaceVariant,
          card,
          3.0,
        );
        expectAtLeast(
          "onSurfaceVariant on raised",
          d.onSurfaceVariant,
          raised,
          3.0,
        );
        expectAtLeast("split icon on a card", c.splitIcon!, card, 3.0);
      });
    });

    group("the input border resolves every state", () {
      BorderSide sideFor(Set<WidgetState> states) {
        final border = dark.inputDecorationTheme.border!;
        return (border as WidgetStateProperty<InputBorder>)
            .resolve(states)
            .borderSide;
      }

      test(
        "enabled is the outline at 1.5px; focused is the brand blue at 2px",
        () {
          expect(sideFor(const <WidgetState>{}).color, d.outline);
          expect(sideFor(const <WidgetState>{}).width, 1.5);
          expect(sideFor({WidgetState.focused}).color, d.primary);
          expect(sideFor({WidgetState.focused}).width, 2);
        },
      );

      test("error beats focus", () {
        expect(sideFor({WidgetState.error}).color, d.error);
        expect(
          sideFor({WidgetState.error, WidgetState.focused}).color,
          d.error,
        );
        expect(sideFor({WidgetState.error, WidgetState.focused}).width, 2);
      });

      test("disabled is faint", () {
        final side = sideFor({WidgetState.disabled});
        expect(side.color, isNot(d.outline));
        expect(side.color.a, lessThan(1.0));
      });

      test(
        "the focused floating label stays muted text, readable on a card",
        () {
          final style = (dark.inputDecorationTheme.floatingLabelStyle!
                  as WidgetStateProperty<TextStyle>)
              .resolve({WidgetState.focused});
          expect(style.color, d.onSurfaceVariant);
          expectAtLeast("focused floating label", style.color!, card, 4.5);
        },
      );
    });
  });
  group("the custom field filter tokens", () {
    // accentLink is small text -- the row summaries, "Add Custom Field",
    // "Clear filters" -- on the filter screen's canvas and on its cards, and
    // onAccentWash is the count pill's 12px label on its wash: normal text, so
    // 4.5:1 on every surface either sits on.
    for (final (name, theme, colors) in [
      ("light", buildAppTheme(), AppColors.light),
      ("dark", buildAppDarkTheme(), AppColors.dark),
    ]) {
      test("$name: links and the count pill clear 4.5:1", () {
        final scheme = theme.colorScheme;
        expectAtLeast("$name accentLink on the canvas", colors.accentLink,
            scheme.surfaceDim, 4.5);
        expectAtLeast("$name accentLink on a card", colors.accentLink,
            scheme.surface, 4.5);
        expectAtLeast("$name onAccentWash on accentWash", colors.onAccentWash,
            colors.accentWash, 4.5);
      });
    }

    test("light values are the design's", () {
      expect(AppColors.light.accentLink, const Color(0xFF0072B4));
      expect(AppColors.light.accentWash, const Color(0xFFE0F3FF));
      expect(AppColors.light.onAccentWash, const Color(0xFF006199));
    });

    test("lerp and copyWith carry them", () {
      final atDark = AppColors.light.lerp(AppColors.dark, 1.0);
      expect(atDark.accentLink, AppColors.dark.accentLink);
      expect(atDark.accentWash, AppColors.dark.accentWash);
      expect(atDark.onAccentWash, AppColors.dark.onAccentWash);

      final copied = AppColors.light.copyWith(accentLink: Colors.red);
      expect(copied.accentLink, Colors.red);
      expect(copied.onAccentWash, AppColors.light.onAccentWash);
    });
  });
}
