import 'package:material_ui/material_ui.dart';
import 'package:receipt_wrangler_mobile/constants/colors.dart';
import 'package:receipt_wrangler_mobile/theme/app_colors.dart';

/// The app's [ThemeData], light and dark.
///
/// Extracted from `main.dart` so the color roles below can be asserted on
/// directly (`test/theme/app_theme_test.dart`) and so a harness can render a
/// screen exactly as the app does.
///
/// **Every neutral role is spelled out on purpose.** `ColorScheme`'s getters
/// fall back when a role is left null -- `outline` and `outlineVariant` to
/// `onBackground`, `onSurfaceVariant` to `onSurface`, the whole
/// `surfaceContainer*` family to `surface`, `secondaryContainer` to `secondary`.
/// With this scheme's black `onSurface` and white `surface` that gave every
/// Material 3 component a hard black border, black "muted" text with no
/// hierarchy, no surface tone to layer against, and a selected chip in the
/// `#8EA1AC` slate that reads as disabled. Do not drop these.
const String appFontFamily = "Raleway";

const _lightScheme = ColorScheme(
  brightness: Brightness.light,
  primary: Color(0xFF27B1FF),
  onPrimary: Color(0xFFFFFFFF),
  primaryContainer: accentTint,
  onPrimaryContainer: accentBlueDark,
  secondary: Color(0xFF8EA1AC),
  onSecondary: Color(0xFF000000),
  secondaryContainer: slate100,
  onSecondaryContainer: slate700,
  error: Color(0xFFd63333),
  onError: Color(0xFFFFFFFF),
  surface: Color(0xFFFFFFFF),
  onSurface: Color(0xFF000000),
  onSurfaceVariant: slate500,
  outline: borderSlate,
  outlineVariant: slate200,
  surfaceDim: slate50,
  surfaceBright: Color(0xFFFFFFFF),
  surfaceContainerLowest: Color(0xFFFFFFFF),
  // Cards stay white so they read as raised against a slate canvas.
  surfaceContainerLow: Color(0xFFFFFFFF),
  surfaceContainer: slate100,
  surfaceContainerHigh: slate100,
  surfaceContainerHighest: slate200,
  background: Color(0xFFFFFFFF),
  onBackground: Color(0xFF000000),
);

/// The dark scheme writes out **every** role, for the reason the light one
/// does: each fallback here would land on a light-theme value or on pure black.
/// Values are the dark-mode design's token table (slate surfaces lifted by
/// lightness, the same sky-blue brand on top), mirrored on desktop in
/// `desktop/src/theme/_tokens.scss`.
///
/// Surfaces, back to front: canvas `#0B1120` (`surfaceDim`, the scaffold) ·
/// chrome `#0F172A` (`surfaceContainer`: app bar, bottom nav) · surface
/// `#1E293B` (cards, sheets) · raised `#334155` (`surfaceContainerHigh`: menus,
/// dialogs, snackbars, notices). Note the containers are not monotonic --
/// chrome sits *below* the card surface -- because that is the design's
/// layering, not Material's tonal ramp.
///
/// **`outline` deliberately deviates from the design's `#64748B`.** Flutter
/// draws an outlined field's border at 1px, and `#64748B` is 2.18:1 on a raised
/// `#334155` surface (a field in a dialog), under SC 1.4.11's 3:1. `#7E8DA1` --
/// the light theme's own `borderSlate` half-step -- clears it everywhere
/// (3.06:1 on raised, 4.33:1 on a card), the same trade light made.
const _darkScheme = ColorScheme(
  brightness: Brightness.dark,
  primary: Color(0xFF27B1FF),
  onPrimary: Color(0xFF0F172A),
  primaryContainer: Color(0xFF13304C),
  onPrimaryContainer: Color(0xFF85D2FF),
  secondary: Color(0xFF94A3B8),
  onSecondary: Color(0xFF0F172A),
  secondaryContainer: Color(0xFF334155),
  onSecondaryContainer: Color(0xFFCBD5E1),
  tertiary: Color(0xFF94A3B8),
  onTertiary: Color(0xFF0F172A),
  tertiaryContainer: Color(0xFF334155),
  onTertiaryContainer: Color(0xFFCBD5E1),
  error: Color(0xFFE88C8C),
  onError: Color(0xFF0F172A),
  // warn-500 at 22% on the card surface, the dark DECLINED chip's wash.
  errorContainer: Color(0xFF462B39),
  onErrorContainer: Color(0xFFF2BFBF),
  surface: Color(0xFF1E293B),
  onSurface: Color(0xFFF8FAFC),
  onSurfaceVariant: Color(0xFF94A3B8),
  outline: borderSlate,
  outlineVariant: Color(0xFF334155),
  shadow: Color(0xFF000000),
  scrim: Color(0xFF000000),
  inverseSurface: Color(0xFFE2E8F0),
  onInverseSurface: Color(0xFF0F172A),
  inversePrimary: accentBlueDark,
  surfaceTint: Color(0xFF27B1FF),
  surfaceDim: Color(0xFF0B1120),
  surfaceBright: Color(0xFF334155),
  surfaceContainerLowest: Color(0xFF0B1120),
  surfaceContainerLow: Color(0xFF1E293B),
  surfaceContainer: Color(0xFF0F172A),
  surfaceContainerHigh: Color(0xFF334155),
  surfaceContainerHighest: Color(0xFF475569),
  background: Color(0xFF0B1120),
  onBackground: Color(0xFFF8FAFC),
);

/// What differs between the two themes beyond the [ColorScheme].
///
/// The required fields are values light already had, now stated per theme. The
/// optional ones are knobs only dark turns, and **every one of them is null in
/// light**, so light builds exactly the [ThemeData] it always has --
/// `app_theme_test.dart` pins that they are inert there.
class _ThemeTweaks {
  const _ThemeTweaks({
    required this.toolbarIcon,
    required this.focusedBorder,
    required this.navIndicator,
    required this.navSelected,
    required this.navIdle,
    required this.sheetBackground,
    this.scaffoldBackground,
    this.appBarBackground,
    this.appBarSurfaceTint,
    this.raisedSurface,
    this.onRaisedMuted,
    this.onRaised,
    this.snackBarAction,
    this.bodyText,
    this.displayText,
    this.errorText,
  });

  final Color toolbarIcon;
  final Color focusedBorder;
  final Color navIndicator;
  final Color navSelected;
  final Color navIdle;
  final Color sheetBackground;

  final Color? scaffoldBackground;
  final Color? appBarBackground;

  /// The app bar keeps its chrome colour when content scrolls under it rather
  /// than taking M3's `surfaceTint` (brand blue) overlay.
  final Color? appBarSurfaceTint;

  /// Popup menus, dialogs and snackbars.
  final Color? raisedSurface;

  /// Body copy on [raisedSurface]. `onSurfaceVariant` is only 4.04:1 there, so
  /// a dialog's content text is lifted to this.
  final Color? onRaisedMuted;
  final Color? onRaised;
  final Color? snackBarAction;
  final Color? bodyText;
  final Color? displayText;

  /// The message under a field in error, and its floating label. The error red
  /// is 4.22:1 on [raisedSurface], where a date picker's text entry shows
  /// "Invalid format", so the text is a step lighter. Borders and icons keep
  /// `colorScheme.error`, which clears the 3:1 they need.
  final Color? errorText;
}

const _lightTweaks = _ThemeTweaks(
  toolbarIcon: slate700,
  // `primary` is 2.38:1 on white -- too weak for the one state that has to be
  // unmistakable. accentBlueDark is 3.92:1.
  focusedBorder: accentBlueDark,
  navIndicator: accentContainer,
  navSelected: accentBlueDark,
  navIdle: slate700,
  sheetBackground: Colors.white,
);

const _darkTweaks = _ThemeTweaks(
  toolbarIcon: Color(0xFFCBD5E1),
  // On dark the brand blue itself is 6.14:1 on a card, so focus needs no
  // darker step.
  focusedBorder: Color(0xFF27B1FF),
  navIndicator: Color(0x2E27B1FF), // primary at 18%
  navSelected: Color(0xFF85D2FF),
  navIdle: Color(0xFF94A3B8),
  sheetBackground: Color(0xFF1E293B),
  scaffoldBackground: Color(0xFF0B1120),
  appBarBackground: Color(0xFF0F172A),
  appBarSurfaceTint: Colors.transparent,
  raisedSurface: Color(0xFF334155),
  onRaisedMuted: Color(0xFFCBD5E1),
  onRaised: Color(0xFFF8FAFC),
  snackBarAction: Color(0xFF5DC4FF),
  bodyText: Color(0xFFE2E8F0),
  displayText: Color(0xFFF8FAFC),
  // 5.37:1 on raised, 7.58:1 on a card. Desktop's dark mat-error is the same.
  errorText: Color(0xFFEEA9A9),
);

ThemeData buildAppTheme() =>
    _buildTheme(_lightScheme, _lightTweaks, AppColors.light);

ThemeData buildAppDarkTheme() =>
    _buildTheme(_darkScheme, _darkTweaks, AppColors.dark);

ThemeData _buildTheme(
  ColorScheme colorScheme,
  _ThemeTweaks tweaks,
  AppColors appColors,
) {
  final raised = tweaks.raisedSurface;

  final theme = ThemeData(
    fontFamily: appFontFamily,
    scaffoldBackgroundColor: tweaks.scaffoldBackground,
    inputDecorationTheme: InputDecorationTheme(
      // Colour only, so it merges into M3's bodySmall rather than replacing it.
      // The theme reaches every field, including all four date pickers: the
      // range picker ignores `datePickerTheme.inputDecorationTheme`.
      errorStyle:
          tweaks.errorText == null ? null : TextStyle(color: tweaks.errorText),
      // A WidgetStateInputBorder, not a plain OutlineInputBorder, and that is
      // load-bearing rather than fussy. For a non-filled field
      // `InputDecorator._getDefaultBorder` THROWS AWAY whatever `borderSide` the
      // theme's border carries and substitutes `_InputDecoratorDefaultsM3`'s --
      // which is built fresh from the context and never merged with this theme,
      // so `InputDecorationTheme.outlineBorder` is ignored too. Only the shape
      // survives. Its one escape hatch is an early return when the border IS a
      // `WidgetStateProperty<InputBorder>`, which bypasses the whole resolution.
      //
      // The cost of taking that hatch: this theme now owns EVERY state, so all
      // four are written out. Dropping the error branch would leave every failed
      // validator in the app without its red border, and nothing would fail to
      // compile -- hence the state test in `app_theme_test.dart`.
      // The focused floating label keeps `onSurfaceVariant` (4.76:1) rather than
      // turning accent. Material's default here is `primary` -- 2.38:1, unusable
      // -- and even `accentBlueDark` is only 3.92:1, which clears the 3:1 floor
      // for a non-text boundary but not the 4.5:1 one this *is* text. Focus is
      // carried by the border instead, which goes 1.5px slate to 2px accent:
      // unmistakable, and it costs no third blue.
      floatingLabelStyle: WidgetStateTextStyle.resolveWith((states) {
        if (states.contains(WidgetState.focused) &&
            !states.contains(WidgetState.error)) {
          return TextStyle(color: colorScheme.onSurfaceVariant);
        }
        // Empty merges as a no-op, so error red and the disabled 38% stay
        // Material's own.
        return const TextStyle();
      }),
      border: WidgetStateInputBorder.resolveWith((states) {
        final radius = BorderRadius.circular(10);

        if (states.contains(WidgetState.disabled)) {
          // Matches the M3 default. Disabled controls are exempt from the
          // contrast rule below, so this stays faint on purpose.
          return OutlineInputBorder(
            borderRadius: radius,
            borderSide: BorderSide(
              color: colorScheme.onSurface.withValues(alpha: 0.12),
            ),
          );
        }
        if (states.contains(WidgetState.error)) {
          return OutlineInputBorder(
            borderRadius: radius,
            borderSide: BorderSide(
              color: colorScheme.error,
              width: states.contains(WidgetState.focused) ? 2 : 1.5,
            ),
          );
        }
        if (states.contains(WidgetState.focused)) {
          return OutlineInputBorder(
            borderRadius: radius,
            borderSide: BorderSide(color: tweaks.focusedBorder, width: 2),
          );
        }
        return OutlineInputBorder(
          borderRadius: radius,
          borderSide: BorderSide(color: colorScheme.outline, width: 1.5),
        );
      }),
    ),
    chipTheme: ChipThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(50)),
      // A selected chip is a filled accent chip everywhere in the app.
      //
      // The label colour has to ride on `labelStyle` as a WidgetStateColor:
      // `RawChip` resolves `labelStyle.color` through
      // `WidgetStateProperty.resolveAs` and, under Material 3, never consults
      // `secondaryLabelStyle` at all. Left to the defaults the selected label
      // is `onSecondaryContainer` -- dark slate on `#27B1FF`, which is the
      // contrast bug the category and status pickers shipped with.
      // `labelStyle` REPLACES the defaults rather than merging, so the family
      // and size have to be restated here.
      selectedColor: colorScheme.primary,
      checkmarkColor: colorScheme.onPrimary,
      labelStyle: TextStyle(
        fontFamily: appFontFamily,
        fontSize: 14,
        fontWeight: FontWeight.w500,
        color: WidgetStateColor.resolveWith(
          (states) =>
              states.contains(WidgetState.selected)
                  ? colorScheme.onPrimary
                  : colorScheme.onSecondaryContainer,
        ),
      ),
    ),
    // NavigationBar takes its indicator from `secondaryContainer`, which used
    // to fall through to the `#8EA1AC` secondary -- a solid slate-blue pill.
    // Naming that role slate-100 turned the selected destination into a
    // near-white pill on a near-white bar, i.e. invisible, so the bar states its
    // own selected treatment rather than riding a role it does not want. Values
    // are the design's own nav.
    navigationBarTheme: NavigationBarThemeData(
      indicatorColor: tweaks.navIndicator,
      iconTheme: WidgetStateProperty.resolveWith(
        (states) => IconThemeData(
          color:
              states.contains(WidgetState.selected)
                  ? tweaks.navSelected
                  : tweaks.navIdle,
        ),
      ),
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => TextStyle(
          fontFamily: appFontFamily,
          fontSize: 12,
          fontWeight: FontWeight.w500,
          color:
              states.contains(WidgetState.selected)
                  ? tweaks.navSelected
                  : tweaks.navIdle,
        ),
      ),
    ),
    // Both halves of a toolbar's icons, together. M3 takes `leading` from
    // `onSurface` (black here) and `actions` from `onSurfaceVariant` (slate),
    // so an app bar with both renders two different greys.
    appBarTheme: AppBarTheme(
      backgroundColor: tweaks.appBarBackground,
      surfaceTintColor: tweaks.appBarSurfaceTint,
      iconTheme: IconThemeData(color: tweaks.toolbarIcon),
      actionsIconTheme: IconThemeData(color: tweaks.toolbarIcon),
    ),
    // The tint matches the background so an elevated sheet never takes on the
    // primary's blue cast.
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: tweaks.sheetBackground,
      modalBackgroundColor: tweaks.sheetBackground,
      surfaceTintColor: tweaks.sheetBackground,
    ),
    popupMenuTheme: raised == null ? null : PopupMenuThemeData(color: raised),
    colorScheme: colorScheme,
    extensions: [appColors],
    useMaterial3: true,
  );

  // The text knobs need the theme's own text styles to build on: a dialog's or
  // a snackbar's content style REPLACES the default rather than merging, so a
  // bare colour would drop the family and size with it.
  final body = tweaks.bodyText;
  final display = tweaks.displayText;
  if (body == null && display == null && raised == null) {
    return theme;
  }

  final textTheme = theme.textTheme.apply(
    bodyColor: body,
    displayColor: display,
  );
  final bodyMedium = textTheme.bodyMedium!;

  return theme.copyWith(
    textTheme: textTheme,
    dialogTheme:
        raised == null
            ? null
            : DialogThemeData(
              backgroundColor: raised,
              contentTextStyle: bodyMedium.copyWith(
                color: tweaks.onRaisedMuted,
              ),
            ),
    snackBarTheme:
        raised == null
            ? null
            : SnackBarThemeData(
              backgroundColor: raised,
              contentTextStyle: bodyMedium.copyWith(color: tweaks.onRaised),
              actionTextColor: tweaks.snackBarAction,
            ),
  );
}
