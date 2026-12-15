import 'package:material_ui/material_ui.dart';
import 'package:openapi/openapi.dart' as api;
import 'package:provider/provider.dart';
import 'package:receipt_wrangler_mobile/constants/font.dart';
import 'package:receipt_wrangler_mobile/models/theme_mode_model.dart';
import 'package:receipt_wrangler_mobile/shared/widgets/list_item_lead.dart';
import 'package:receipt_wrangler_mobile/shared/widgets/list_item_trailing_status.dart';
import 'package:receipt_wrangler_mobile/shared/widgets/screen_wrapper.dart';
import 'package:receipt_wrangler_mobile/shared/widgets/top_app_bar.dart';
import 'package:receipt_wrangler_mobile/theme/app_colors.dart';
import 'package:receipt_wrangler_mobile/utils/receipts.dart';
import 'package:receipt_wrangler_mobile/utils/snackbar.dart';

/// System / Light / Dark, opened from the avatar menu.
///
/// The choice applies the moment it is tapped and is stored on the device by
/// [ThemeModeModel]. The preview underneath is built from the receipts list's
/// own row widgets, so it shows what the list will actually look like.
class AppearanceScreen extends StatelessWidget {
  const AppearanceScreen({super.key});

  static const _options = [
    (
      mode: ThemeMode.system,
      label: 'Match system',
      subtitle: "Follows your phone's dark mode setting",
      icon: Icons.brightness_medium,
    ),
    (
      mode: ThemeMode.light,
      label: 'Light',
      subtitle: null,
      icon: Icons.light_mode,
    ),
    (
      mode: ThemeMode.dark,
      label: 'Dark',
      subtitle: null,
      icon: Icons.dark_mode,
    ),
  ];

  /// OPEN, RESOLVED and DECLINED: three tones, and labels short enough for the
  /// row's fixed 100px status pill at any text size the list itself supports.
  static const _previewRows = [
    (
      name: 'Uber Eats — Thai Basil',
      subtitle: r'$31.50 paid by Dana',
      date: '2026-12-02',
      status: api.ReceiptStatus.OPEN,
    ),
    (
      name: 'Shell',
      subtitle: r'$46.10 paid by Priya',
      date: '2026-11-27',
      status: api.ReceiptStatus.RESOLVED,
    ),
    (
      name: 'Whole Foods Market',
      subtitle: r'$84.21 paid by Noah',
      date: '2026-11-24',
      status: api.ReceiptStatus.DECLINED,
    ),
  ];

  Future<void> _select(BuildContext context, ThemeMode? mode) async {
    if (mode == null) {
      return;
    }

    try {
      await Provider.of<ThemeModeModel>(
        context,
        listen: false,
      ).setThemeMode(mode);
    } catch (_) {
      if (context.mounted) {
        showErrorSnackbar(context, "Couldn't save your theme choice.");
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final themeMode = context.select<ThemeModeModel, ThemeMode>(
      (model) => model.themeMode,
    );

    return ScreenWrapper(
      backgroundColor: colorScheme.surfaceDim,
      appBarWidget: const TopAppBar(
        titleText: 'Appearance',
        leadingArrowPop: true,
        hideAvatar: true,
      ),
      child: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          const _SectionLabel('Theme', top: 18),
          _SettingsCard(
            child: RadioGroup<ThemeMode>(
              groupValue: themeMode,
              onChanged: (mode) => _select(context, mode),
              child: Column(
                children: [
                  for (final (index, option) in _options.indexed) ...[
                    if (index > 0) const _RowDivider(),
                    _ThemeOptionTile(
                      mode: option.mode,
                      label: option.label,
                      subtitle: option.subtitle,
                      icon: option.icon,
                    ),
                  ],
                ],
              ),
            ),
          ),
          const _SectionLabel('Preview', top: 26),
          _SettingsCard(
            child: Column(
              children: [
                for (final (index, row) in _previewRows.indexed) ...[
                  if (index > 0) const _RowDivider(),
                  _PreviewRow(
                    name: row.name,
                    subtitle: row.subtitle,
                    date: row.date,
                    status: row.status,
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text, {required this.top});

  final String text;
  final double top;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(4, top, 4, 10),
      child: Text(
        text.toUpperCase(),
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.78,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

/// The same near-flat card the filter conditions and the receipt summary use.
class _SettingsCard extends StatelessWidget {
  const _SettingsCard({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final cardColor = Theme.of(context).colorScheme.surfaceContainerLow;
    final appColors = context.appColors;
    final radius = BorderRadius.circular(14);

    return Container(
      decoration: BoxDecoration(
        // The fill is on the decoration too, or the shadow (painted as the
        // shape's silhouette) shows through the card.
        color: cardColor,
        borderRadius: radius,
        border: Border.all(color: appColors.cardBorder),
        boxShadow: [
          BoxShadow(
            color: appColors.cardShadow,
            offset: const Offset(0, 1),
            blurRadius: 2,
          ),
        ],
      ),
      // A Material of its own so the rows' ink lands on the card, not under it.
      child: Material(
        color: cardColor,
        borderRadius: radius,
        clipBehavior: Clip.antiAlias,
        child: child,
      ),
    );
  }
}

class _RowDivider extends StatelessWidget {
  const _RowDivider();

  @override
  Widget build(BuildContext context) {
    return Divider(
      height: 1,
      thickness: 1,
      color: Theme.of(context).colorScheme.outlineVariant,
    );
  }
}

class _ThemeOptionTile extends StatelessWidget {
  const _ThemeOptionTile({
    required this.mode,
    required this.label,
    required this.subtitle,
    required this.icon,
  });

  final ThemeMode mode;
  final String label;
  final String? subtitle;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final accent = context.appColors.accentText;
    final subtitle = this.subtitle;

    return RadioListTile<ThemeMode>(
      key: ValueKey('appearance-theme-${mode.name}'),
      value: mode,
      controlAffinity: ListTileControlAffinity.trailing,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16),
      minVerticalPadding: 10,
      minTileHeight: 64,
      horizontalTitleGap: 14,
      fillColor: WidgetStateProperty.resolveWith(
        (states) =>
            states.contains(WidgetState.selected)
                ? accent
                : colorScheme.onSurfaceVariant,
      ),
      secondary: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: colorScheme.surfaceContainerHigh,
          shape: BoxShape.circle,
        ),
        child: Icon(icon, size: 22, color: colorScheme.onSecondaryContainer),
      ),
      title: Text(
        label,
        style: TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w600,
          color: colorScheme.onSurface,
        ),
      ),
      subtitle:
          subtitle == null
              ? null
              : Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(
                  subtitle,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
    );
  }
}

/// A receipts-list row, assembled from the list's own lead and status widgets
/// (`ReceiptListItem` itself needs a real receipt, its group and its payer).
class _PreviewRow extends StatelessWidget {
  const _PreviewRow({
    required this.name,
    required this.subtitle,
    required this.date,
    required this.status,
  });

  final String name;
  final String subtitle;
  final String date;
  final api.ReceiptStatus status;

  @override
  Widget build(BuildContext context) {
    final colors = receiptStatusColors(context.appColors, status);

    return ListTile(
      key: ValueKey('appearance-preview-${status.name}'),
      title: Text(name, style: boldText),
      subtitle: Text(subtitle),
      leading: ListItemLead(date: date, color: colors.bar),
      trailing: ListItemTrailingStatus(
        color: colors.tint,
        labelColor: colors.label,
        text: receiptStatusLabel(status),
        backgroundColor: Theme.of(context).colorScheme.surfaceContainerLow,
      ),
    );
  }
}
