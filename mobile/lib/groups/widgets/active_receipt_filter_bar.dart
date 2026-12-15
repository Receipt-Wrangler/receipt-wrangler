import 'package:material_ui/material_ui.dart';
import 'package:receipt_wrangler_mobile/theme/app_colors.dart';
import 'package:receipt_wrangler_mobile/utils/receipt_filter_labels.dart';

/// The receipts list's applied filter, as removable chips, over a line saying
/// how many receipts match and offering to clear them all.
///
/// Built-in and custom field conditions alike: the chips are the one place
/// every applied condition is visible without opening the filter screen. The
/// filter button's badge stays the way in to edit them.
///
/// Renders nothing without chips, and is meant to stay MOUNTED either way --
/// `GroupReceiptsList` keeps it in its column unconditionally, so the paged
/// list after it keeps its position among its siblings as filters come and go.
class ActiveReceiptFilterBar extends StatelessWidget {
  const ActiveReceiptFilterBar({
    super.key,
    required this.chips,
    required this.matchCount,
    required this.onRemove,
    required this.onClearAll,
  });

  final List<ReceiptFilterChip> chips;

  /// The server's total for the applied filter, or null while it is unknown
  /// (the first page has not landed since the filter changed).
  final int? matchCount;

  /// Called with the removed chip's [ReceiptFilterChip.key].
  final ValueChanged<String> onRemove;

  final VoidCallback onClearAll;

  /// The sort chips' inset above this bar.
  static const _inset = 10.0;

  @override
  Widget build(BuildContext context) {
    if (chips.isEmpty) {
      return const SizedBox.shrink();
    }

    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final count = matchCount;

    return Column(
      key: const ValueKey("receipt-active-filter-bar"),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 4),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          // Padded inside the scroll view, so the chips line up under the sort
          // chips at rest and still scroll edge to edge.
          padding: const EdgeInsets.symmetric(horizontal: _inset),
          child: Row(
            children: [
              for (final chip in chips) ...[
                InputChip(
                  key: ValueKey("receipt-active-filter-chip-${chip.key}"),
                  label: Text(chip.label),
                  labelStyle: theme.textTheme.bodySmall?.copyWith(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: colorScheme.onSurface,
                  ),
                  backgroundColor: colorScheme.surfaceContainerHigh,
                  side: BorderSide(color: colorScheme.outlineVariant),
                  shape: const StadiumBorder(),
                  deleteIcon: const Icon(Icons.close, size: 16),
                  deleteIconColor: colorScheme.onSurfaceVariant,
                  deleteButtonTooltipMessage: "Remove ${chip.label}",
                  onDeleted: () => onRemove(chip.key),
                ),
                const SizedBox(width: 6),
              ],
            ],
          ),
        ),
        Container(
          height: 40,
          padding: const EdgeInsets.only(left: _inset, right: 2),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  count == null
                      ? ""
                      : "$count ${count == 1 ? "receipt matches" : "receipts match"}",
                  key: const ValueKey("receipt-filter-match-count"),
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontSize: 13,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              TextButton(
                key: const ValueKey("receipt-filter-clear-all"),
                onPressed: onClearAll,
                style: TextButton.styleFrom(
                  foregroundColor: context.appColors.accentLink,
                  textStyle: theme.textTheme.labelLarge?.copyWith(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                  visualDensity: VisualDensity.compact,
                ),
                child: const Text("Clear filters"),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
