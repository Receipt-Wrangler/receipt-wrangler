import 'package:material_ui/material_ui.dart';
// Prefixed: several AppColors fields share a name with the constant they
// take their light value from.
import 'package:receipt_wrangler_mobile/constants/colors.dart' as palette;

/// Which colour family a receipt status or a task outcome is drawn in.
///
/// [neutral] is DRAFT and the fallback for a status this build predates;
/// [pending] is a system task still running, which light draws in a darker grey
/// than DRAFT's.
enum StatusTone { open, attention, resolved, declined, neutral, pending }

/// The three colours one [StatusTone] is drawn with.
@immutable
class StatusToneColors {
  const StatusToneColors({required this.tint, required this.bar, this.label});

  /// The wash behind the status label -- `ListItemTrailingStatus`'s gradient
  /// end. Opaque in light; translucent in dark, where it is composited over the
  /// surface the row sits on.
  final Color tint;

  /// The solid marker: `ListItemColorBlock` and the summary bar's dot. Equal to
  /// [tint] in light; in dark the translucent tint would vanish at that size,
  /// so the marker takes the label colour instead.
  final Color bar;

  /// The label's colour, or null to keep the text colour it inherits -- which
  /// is what light has always done, so light leaves it null.
  final Color? label;

  static StatusToneColors lerp(
    StatusToneColors a,
    StatusToneColors b,
    double t,
  ) {
    return StatusToneColors(
      tint: Color.lerp(a.tint, b.tint, t)!,
      bar: Color.lerp(a.bar, b.bar, t)!,
      label: Color.lerp(a.label, b.label, t),
    );
  }
}

/// A validity box: the receipt form's running total and the split summary.
@immutable
class FeedbackColors {
  const FeedbackColors({
    required this.surface,
    required this.border,
    required this.icon,
    required this.text,
  });

  final Color surface;
  final Color border;
  final Color icon;
  final Color text;

  static FeedbackColors lerp(FeedbackColors a, FeedbackColors b, double t) {
    return FeedbackColors(
      surface: Color.lerp(a.surface, b.surface, t)!,
      border: Color.lerp(a.border, b.border, t)!,
      icon: Color.lerp(a.icon, b.icon, t)!,
      text: Color.lerp(a.text, b.text, t)!,
    );
  }
}

/// The app's colours that have no `ColorScheme` role, per brightness.
///
/// Read through `context.appColors`. Every [light] value is **exactly** the
/// literal it replaced, so light renders as it always has -- `app_theme_test`
/// pins the ones whose source was a `Colors.*` expression rather than a
/// constant. [dark] follows the Receipt Wrangler dark-mode design, whose token
/// table is mirrored on desktop in `desktop/src/theme/_tokens.scss`. Nothing
/// ties the two files together mechanically; they are kept in step by hand.
///
/// A colour belongs here only when no `ColorScheme` role has the same light
/// value and the right dark one. Muted text is `onSurfaceVariant`, not a field
/// here; so is a page canvas (`surfaceDim`).
@immutable
class AppColors extends ThemeExtension<AppColors> {
  const AppColors({
    required this.statusTones,
    required this.noticeSurface,
    required this.onNoticeSurface,
    required this.noticeIcon,
    required this.cardBorder,
    required this.cardShadow,
    required this.rowDivider,
    required this.accentText,
    required this.selectedChipBorder,
    required this.accentLink,
    required this.accentWash,
    required this.onAccentWash,
    required this.historyRemovedSurface,
    required this.historyRemovedText,
    required this.historyAddedSurface,
    required this.historyAddedText,
    required this.historyNoticeSurface,
    required this.historyNoticeText,
    required this.totalValid,
    required this.totalInvalid,
    required this.commentBubbleMine,
    required this.neutralFill,
    required this.helperText,
    required this.disabledFill,
    required this.onDisabledFill,
    this.splitIcon,
  });

  /// Receipt-status and task-outcome colours, one entry per [StatusTone].
  final Map<StatusTone, StatusToneColors> statusTones;

  /// The in-page notices: the "Quick Scan unavailable" banner and the queued
  /// confirmation in the Quick Scan sheet.
  final Color noticeSurface;
  final Color onNoticeSurface;
  final Color noticeIcon;

  /// The hairline and drop shadow of the app's hand-built cards (history
  /// entries, filter conditions, the receipt summary, the Appearance screen).
  final Color cardBorder;
  final Color cardShadow;

  /// A divider between rows *inside* one of those cards. Lighter than
  /// `outlineVariant` in light, which is the divider between list rows.
  final Color rowDivider;

  /// Accent text and controls on a card or page: a "Show more" link, a
  /// selected radio. `$primary-palette` 700 in light, 400 in dark.
  final Color accentText;

  /// Border of a chip in the tinted "selected mode" treatment (the filter
  /// editor's operation chips).
  final Color selectedChipBorder;

  /// Small accent text that has to read as a link or a value on white: the
  /// receipts list's "Clear filters", a custom field filter's summary line.
  /// `$primary-palette` 800 in light, which clears 4.5:1 where [accentText]
  /// (700) does not; the same light accent as [accentText] in dark.
  final Color accentLink;

  /// The custom field filter's accent wash -- its count pill, icon tiles and
  /// the tinted chip fill -- and the text and icons drawn on it. The design's
  /// `#E0F3FF` / `#006199` pair in light.
  final Color accentWash;
  final Color onAccentWash;

  /// The receipt history's change chips and its two boxes.
  final Color historyRemovedSurface;
  final Color historyRemovedText;
  final Color historyAddedSurface;
  final Color historyAddedText;
  final Color historyNoticeSurface;
  final Color historyNoticeText;

  final FeedbackColors totalValid;
  final FeedbackColors totalInvalid;

  /// The signed-in user's own comment bubble.
  final Color commentBubbleMine;

  /// A neutral fill behind body text: another member's comment bubble, the
  /// dashboard chart's grouping chip.
  final Color neutralFill;

  /// Secondary helper copy under a form section.
  final Color helperText;

  /// A disabled filled button. Pinned rather than `outline`: a disabled fill as
  /// dark as a border reads as enabled. Exempt from SC 1.4.11.
  final Color disabledFill;

  /// The label on [disabledFill]. Light's is `onPrimary` (white); dark's
  /// `onPrimary` is near-black, which would vanish on a slate fill.
  final Color onDisabledFill;

  /// `assets/icons/split.svg` has no fill of its own, so it draws black. Null
  /// leaves it that way (light); dark tints it, or it disappears.
  final Color? splitIcon;

  StatusToneColors tone(StatusTone tone) => statusTones[tone]!;

  static const light = AppColors(
    statusTones: {
      StatusTone.open: StatusToneColors(
        tint: Color.fromRGBO(255, 250, 205, 1),
        bar: Color.fromRGBO(255, 250, 205, 1),
      ),
      StatusTone.attention: StatusToneColors(
        tint: palette.warningAmber,
        bar: palette.warningAmber,
      ),
      StatusTone.resolved: StatusToneColors(
        tint: palette.successGreen,
        bar: palette.successGreen,
      ),
      StatusTone.declined: StatusToneColors(
        tint: palette.errorRed,
        bar: palette.errorRed,
      ),
      StatusTone.neutral: StatusToneColors(
        tint: palette.neutralStatusGrey,
        bar: palette.neutralStatusGrey,
      ),
      // Colors.grey, the activity list's in-progress colour.
      StatusTone.pending: StatusToneColors(
        tint: Color(0xFF9E9E9E),
        bar: Color(0xFF9E9E9E),
      ),
    },
    noticeSurface: palette.noticeSurface,
    onNoticeSurface: palette.onNoticeSurface,
    noticeIcon: palette.onNoticeSurface,
    // `Colors.black.withValues(alpha: ...)`, spelled so it is const.
    cardBorder: Color.from(alpha: 0.06, red: 0, green: 0, blue: 0),
    cardShadow: Color.from(alpha: 0.05, red: 0, green: 0, blue: 0),
    rowDivider: palette.slate100,
    accentText: palette.accentBlueDark,
    selectedChipBorder: palette.selectedChipBorder,
    accentLink: Color(0xFF0072B4), // $primary-palette 800
    accentWash: Color(0xFFE0F3FF),
    onAccentWash: Color(0xFF006199), // $primary-palette 900
    historyRemovedSurface: palette.historyRemovedSurface,
    historyRemovedText: palette.historyRemovedText,
    historyAddedSurface: palette.historyAddedSurface,
    historyAddedText: palette.historyAddedText,
    historyNoticeSurface: palette.accentTint,
    historyNoticeText: palette.historyNoticeText,
    // Colors.green / Colors.red shades 50, 300, 600, 800.
    totalValid: FeedbackColors(
      surface: Color(0xFFE8F5E9),
      border: Color(0xFF81C784),
      icon: Color(0xFF43A047),
      text: Color(0xFF2E7D32),
    ),
    totalInvalid: FeedbackColors(
      surface: Color(0xFFFFEBEE),
      border: Color(0xFFE57373),
      icon: Color(0xFFE53935),
      text: Color(0xFFC62828),
    ),
    // ThemeData.primaryColorLight, which the light theme leaves at its
    // Colors.blue[100] default.
    commentBubbleMine: Color(0xFFBBDEFB),
    neutralFill: Color(0xFFEEEEEE), // Colors.grey[200]
    helperText: Color(0xFF757575), // Colors.grey[600]
    disabledFill: palette.slate300,
    onDisabledFill: Color(0xFFFFFFFF),
  );

  /// Status tones follow the design's dark chip recipe: the colour's 500 stop
  /// as a translucent wash, labelled in its 200 stop (8.97:1 for OPEN at worst
  /// on the list's canvas, 6.69:1 for RESOLVED on a card).
  static const dark = AppColors(
    statusTones: {
      // Yellow 500 at 14%, Yellow 200.
      StatusTone.open: StatusToneColors(
        tint: Color(0x24FFEB3B),
        bar: Color(0xFFFFF59D),
        label: Color(0xFFFFF59D),
      ),
      // Orange 500 at 16%, Orange 200.
      StatusTone.attention: StatusToneColors(
        tint: Color(0x29FF9800),
        bar: Color(0xFFFFCC80),
        label: Color(0xFFFFCC80),
      ),
      // success-500 at 18%, success-200.
      StatusTone.resolved: StatusToneColors(
        tint: Color(0x2E4CAF50),
        bar: Color(0xFFA5D6A7),
        label: Color(0xFFA5D6A7),
      ),
      // warn-500 at 22%, warn-100 -- the same pink light uses as its tint.
      StatusTone.declined: StatusToneColors(
        tint: Color(0x38D63333),
        bar: Color(0xFFF2BFBF),
        label: Color(0xFFF2BFBF),
      ),
      // slate-400 at 16%, slate-300.
      StatusTone.neutral: StatusToneColors(
        tint: Color(0x2994A3B8),
        bar: Color(0xFFCBD5E1),
        label: Color(0xFFCBD5E1),
      ),
      // The same slate, heavier, so a running task still reads apart from DRAFT.
      StatusTone.pending: StatusToneColors(
        tint: Color(0x3D94A3B8),
        bar: Color(0xFF94A3B8),
        label: Color(0xFFCBD5E1),
      ),
    },
    // The design's raised surface, with its accent icon.
    noticeSurface: Color(0xFF334155),
    onNoticeSurface: Color(0xFFF8FAFC),
    noticeIcon: Color(0xFF5DC4FF),
    cardBorder: Color(0x1F94A3B8), // slate-400 at 12%
    cardShadow: Color(0x59000000), // black at 35%
    rowDivider: Color(0xFF334155),
    accentText: Color(0xFF5DC4FF),
    selectedChipBorder: Color(0x6627B1FF), // primary at 40%
    accentLink: Color(0xFF5DC4FF),
    accentWash: Color(0xFF13304C),
    onAccentWash: Color(0xFF85D2FF),
    historyRemovedSurface: Color(0x38D63333),
    historyRemovedText: Color(0xFFF2BFBF),
    historyAddedSurface: Color(0x2E4CAF50),
    historyAddedText: Color(0xFFA5D6A7),
    historyNoticeSurface: Color(0x2927B1FF), // primary at 16%
    historyNoticeText: Color(0xFF85D2FF),
    totalValid: FeedbackColors(
      surface: Color(0x2E4CAF50),
      border: Color(0x5C4CAF50),
      icon: Color(0xFF66BB6A),
      text: Color(0xFFA5D6A7),
    ),
    totalInvalid: FeedbackColors(
      surface: Color(0x38D63333),
      border: Color(0x6BD63333),
      icon: Color(0xFFE88C8C),
      text: Color(0xFFF2BFBF),
    ),
    commentBubbleMine: Color(0xFF13304C),
    neutralFill: Color(0xFF334155),
    helperText: Color(0xFF94A3B8),
    disabledFill: Color(0xFF334155),
    onDisabledFill: Color(0xFF94A3B8),
    splitIcon: Color(0xFFCBD5E1),
  );

  @override
  AppColors copyWith({
    Map<StatusTone, StatusToneColors>? statusTones,
    Color? noticeSurface,
    Color? onNoticeSurface,
    Color? noticeIcon,
    Color? cardBorder,
    Color? cardShadow,
    Color? rowDivider,
    Color? accentText,
    Color? selectedChipBorder,
    Color? accentLink,
    Color? accentWash,
    Color? onAccentWash,
    Color? historyRemovedSurface,
    Color? historyRemovedText,
    Color? historyAddedSurface,
    Color? historyAddedText,
    Color? historyNoticeSurface,
    Color? historyNoticeText,
    FeedbackColors? totalValid,
    FeedbackColors? totalInvalid,
    Color? commentBubbleMine,
    Color? neutralFill,
    Color? helperText,
    Color? disabledFill,
    Color? onDisabledFill,
    Color? splitIcon,
  }) {
    return AppColors(
      statusTones: statusTones ?? this.statusTones,
      noticeSurface: noticeSurface ?? this.noticeSurface,
      onNoticeSurface: onNoticeSurface ?? this.onNoticeSurface,
      noticeIcon: noticeIcon ?? this.noticeIcon,
      cardBorder: cardBorder ?? this.cardBorder,
      cardShadow: cardShadow ?? this.cardShadow,
      rowDivider: rowDivider ?? this.rowDivider,
      accentText: accentText ?? this.accentText,
      selectedChipBorder: selectedChipBorder ?? this.selectedChipBorder,
      accentLink: accentLink ?? this.accentLink,
      accentWash: accentWash ?? this.accentWash,
      onAccentWash: onAccentWash ?? this.onAccentWash,
      historyRemovedSurface:
          historyRemovedSurface ?? this.historyRemovedSurface,
      historyRemovedText: historyRemovedText ?? this.historyRemovedText,
      historyAddedSurface: historyAddedSurface ?? this.historyAddedSurface,
      historyAddedText: historyAddedText ?? this.historyAddedText,
      historyNoticeSurface: historyNoticeSurface ?? this.historyNoticeSurface,
      historyNoticeText: historyNoticeText ?? this.historyNoticeText,
      totalValid: totalValid ?? this.totalValid,
      totalInvalid: totalInvalid ?? this.totalInvalid,
      commentBubbleMine: commentBubbleMine ?? this.commentBubbleMine,
      neutralFill: neutralFill ?? this.neutralFill,
      helperText: helperText ?? this.helperText,
      disabledFill: disabledFill ?? this.disabledFill,
      onDisabledFill: onDisabledFill ?? this.onDisabledFill,
      splitIcon: splitIcon ?? this.splitIcon,
    );
  }

  @override
  AppColors lerp(AppColors? other, double t) {
    if (other == null) {
      return this;
    }
    Color mix(Color a, Color b) => Color.lerp(a, b, t)!;

    return AppColors(
      statusTones: {
        for (final tone in StatusTone.values)
          tone: StatusToneColors.lerp(this.tone(tone), other.tone(tone), t),
      },
      noticeSurface: mix(noticeSurface, other.noticeSurface),
      onNoticeSurface: mix(onNoticeSurface, other.onNoticeSurface),
      noticeIcon: mix(noticeIcon, other.noticeIcon),
      cardBorder: mix(cardBorder, other.cardBorder),
      cardShadow: mix(cardShadow, other.cardShadow),
      rowDivider: mix(rowDivider, other.rowDivider),
      accentText: mix(accentText, other.accentText),
      selectedChipBorder: mix(selectedChipBorder, other.selectedChipBorder),
      accentLink: mix(accentLink, other.accentLink),
      accentWash: mix(accentWash, other.accentWash),
      onAccentWash: mix(onAccentWash, other.onAccentWash),
      historyRemovedSurface: mix(
        historyRemovedSurface,
        other.historyRemovedSurface,
      ),
      historyRemovedText: mix(historyRemovedText, other.historyRemovedText),
      historyAddedSurface: mix(historyAddedSurface, other.historyAddedSurface),
      historyAddedText: mix(historyAddedText, other.historyAddedText),
      historyNoticeSurface: mix(
        historyNoticeSurface,
        other.historyNoticeSurface,
      ),
      historyNoticeText: mix(historyNoticeText, other.historyNoticeText),
      totalValid: FeedbackColors.lerp(totalValid, other.totalValid, t),
      totalInvalid: FeedbackColors.lerp(totalInvalid, other.totalInvalid, t),
      commentBubbleMine: mix(commentBubbleMine, other.commentBubbleMine),
      neutralFill: mix(neutralFill, other.neutralFill),
      helperText: mix(helperText, other.helperText),
      disabledFill: mix(disabledFill, other.disabledFill),
      onDisabledFill: mix(onDisabledFill, other.onDisabledFill),
      splitIcon: Color.lerp(splitIcon, other.splitIcon, t),
    );
  }
}

extension AppColorsTheme on ThemeData {
  /// This theme's [AppColors], or [AppColors.light] under a theme that does not
  /// carry them -- a bare `MaterialApp` in a widget test, say -- so a widget
  /// renders exactly as it did before the extension existed.
  AppColors get appColors => extension<AppColors>() ?? AppColors.light;
}

extension AppColorsContext on BuildContext {
  /// `Theme.of(context).appColors`.
  AppColors get appColors => Theme.of(this).appColors;
}
