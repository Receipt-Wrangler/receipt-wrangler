import 'package:material_ui/material_ui.dart';
import 'package:receipt_wrangler_mobile/theme/app_colors.dart';

/// The compact bottom sheet the custom field filter opens over the filter
/// screen: the field picker, the per-type editors and the "no custom fields"
/// explanation.
///
/// Opened on [context]'s own navigator, the one the filter screen was pushed
/// on, as the built-in condition editor is -- not through
/// `ContextModel.resolveSheetContext`, whose shell context can belong to a page
/// UNDER the filter screen and would open the sheet behind it.
///
/// Scroll-controlled, so it sizes to its content rather than capping at 9/16 of
/// the screen, and [CompactFilterSheetFrame] scrolls the body when even that
/// does not fit.
Future<T?> showCompactFilterSheet<T>(
  BuildContext context, {
  required WidgetBuilder builder,
}) {
  return showModalBottomSheet<T>(
    context: context,
    useSafeArea: true,
    showDragHandle: true,
    isScrollControlled: true,
    builder: builder,
  );
}

/// A compact sheet's layout: a header, a body, and a footer that stays pinned
/// under the body and above the keyboard.
///
/// A modal bottom sheet does not avoid the keyboard by itself, so the frame
/// pads by `viewInsets.bottom`; with a search or text field focused the body
/// then shrinks and scrolls instead of disappearing under the keyboard with
/// the footer's buttons.
///
/// [fillHeight] gives the sheet most of the screen and hands [body] bounded
/// constraints, for a body that scrolls itself (the picker's list). Otherwise
/// the sheet is only as tall as its content and the frame scrolls the header
/// and body together, so only the footer is pinned. That is what keeps the
/// footer's buttons reachable on a short screen -- a landscape phone with the
/// keyboard up can leave less height than a pinned header and footer take
/// between them. The cost is that a long body scrolls the header away.
///
/// A [fillHeight] sheet falls back to that same trade when the screen is too
/// short to pin its header as well (below [_minFillHeight]): the body gets a
/// fixed height and scrolls with the header, so the footer stays reachable.
class CompactFilterSheetFrame extends StatelessWidget {
  const CompactFilterSheetFrame({
    super.key,
    required this.header,
    required this.body,
    required this.footer,
    this.fillHeight = false,
  });

  final Widget header;

  final Widget body;

  final Widget footer;

  final bool fillHeight;

  static const _horizontal = 20.0;

  @override
  Widget build(BuildContext context) {
    final footerPadding = Padding(
      padding: const EdgeInsets.fromLTRB(_horizontal, 16, _horizontal, 24),
      child: footer,
    );

    // Only the footer is pinned; [scrolled] scrolls with the header above it.
    Widget pinnedFooter(Widget scrolled) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Flexible(child: SingleChildScrollView(child: scrolled)),
            footerPadding,
          ],
        );

    final Widget content;
    if (!fillHeight) {
      content = pinnedFooter(Padding(
        padding: const EdgeInsets.symmetric(horizontal: _horizontal),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [header, const SizedBox(height: 20), body],
        ),
      ));
    } else {
      final paddedHeader = Padding(
        padding: const EdgeInsets.symmetric(horizontal: _horizontal),
        child: header,
      );
      content = LayoutBuilder(builder: (context, constraints) {
        final height = constraints.maxHeight * _fillHeightFactor;
        if (height >= _minFillHeight) {
          return FractionallySizedBox(
            heightFactor: _fillHeightFactor,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                paddedHeader,
                const SizedBox(height: 20),
                Expanded(child: body),
                footerPadding,
              ],
            ),
          );
        }

        // Too short to pin the header and the body's own controls as well:
        // a landscape phone, with or without the keyboard, leaves the list no
        // room at all. The body gets a fixed height and scrolls with the
        // header, the same trade the non-fill layout makes.
        return pinnedFooter(Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            paddedHeader,
            const SizedBox(height: 20),
            SizedBox(height: _shortBodyHeight, child: body),
          ],
        ));
      });
    }

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: content,
    );
  }

  static const _fillHeightFactor = 0.9;

  /// Below this, a [fillHeight] sheet stops pinning its header: the header,
  /// gap and footer take about 160 of it, and the picker's search, type chips
  /// and count row about as much again before its list gets a row.
  static const _minFillHeight = 360.0;

  /// The body's height when it scrolls with the header: the picker's controls
  /// plus about three rows of its list.
  static const _shortBodyHeight = 320.0;
}

/// A compact sheet's title block: an optional tinted icon tile, the title, and
/// a muted line under it.
class FilterSheetHeader extends StatelessWidget {
  const FilterSheetHeader({
    super.key,
    required this.title,
    required this.subtitle,
    this.icon,
  });

  final String title;

  final String subtitle;

  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final textColumn = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          title,
          style: theme.textTheme.titleLarge?.copyWith(
            fontSize: 22,
            fontWeight: FontWeight.w700,
            color: theme.colorScheme.onSurface,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          subtitle,
          style: theme.textTheme.bodyMedium?.copyWith(
            fontSize: icon == null ? 14 : 13,
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );

    if (icon == null) {
      return textColumn;
    }

    return Row(
      children: [
        FilterIconTile(icon: icon!, size: 40),
        const SizedBox(width: 12),
        Expanded(child: textColumn),
      ],
    );
  }
}

/// A square, accent-washed tile carrying an icon: a custom field type's mark.
class FilterIconTile extends StatelessWidget {
  const FilterIconTile({super.key, required this.icon, required this.size});

  final IconData icon;

  final double size;

  @override
  Widget build(BuildContext context) {
    final appColors = context.appColors;

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: appColors.accentWash,
        borderRadius: BorderRadius.circular(size / 4),
      ),
      child: Icon(icon, size: size / 2, color: appColors.onAccentWash),
    );
  }
}

/// The tinted toggle chip the custom field sheets share -- operation chips,
/// type chips and option chips -- drawn on the design's accent wash.
class FilterToggleChip extends StatelessWidget {
  const FilterToggleChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onSelected,
  });

  final String label;

  final bool selected;

  final ValueChanged<bool> onSelected;

  @override
  Widget build(BuildContext context) {
    final appColors = context.appColors;
    final colorScheme = Theme.of(context).colorScheme;

    return FilterChip(
      label: Text(label),
      selected: selected,
      onSelected: onSelected,
      showCheckmark: true,
      checkmarkColor: appColors.onAccentWash,
      selectedColor: appColors.accentWash,
      backgroundColor: colorScheme.surface,
      shape: const StadiumBorder(),
      side: BorderSide(
        color:
            selected ? appColors.selectedChipBorder : colorScheme.outline,
      ),
      labelStyle: TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w500,
        color: selected ? appColors.onAccentWash : colorScheme.onSurface,
      ),
    );
  }
}
