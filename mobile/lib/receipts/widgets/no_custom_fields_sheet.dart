import 'package:material_ui/material_ui.dart';
import 'package:receipt_wrangler_mobile/receipts/widgets/compact_filter_sheet.dart';

/// Explains, on an install with no custom fields, what they are and where they
/// come from. The app has no custom field management of its own, so the only
/// action is to close it.
Future<void> showNoCustomFieldsSheet(BuildContext context) {
  return showCompactFilterSheet<void>(
    context,
    builder: (_) => const NoCustomFieldsSheet(),
  );
}

class NoCustomFieldsSheet extends StatelessWidget {
  const NoCustomFieldsSheet({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bodyStyle = theme.textTheme.bodyMedium?.copyWith(
      fontSize: 15,
      height: 22 / 15,
      color: theme.colorScheme.onSurfaceVariant,
    );

    return CompactFilterSheetFrame(
      header: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const FilterIconTile(icon: Icons.list_alt, size: 56),
          const SizedBox(height: 16),
          Text(
            "No custom fields yet",
            style: theme.textTheme.titleLarge?.copyWith(
              fontSize: 22,
              fontWeight: FontWeight.w700,
              color: theme.colorScheme.onSurface,
            ),
          ),
        ],
      ),
      body: Column(
        key: const ValueKey("no-custom-fields-sheet"),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            // Desktop's copy, word for word.
            "Custom fields track extra details on receipts, like a project "
            "code or a mileage rate. Once one exists, you can filter receipts "
            "by it here.",
            style: bodyStyle,
          ),
          const SizedBox(height: 12),
          Text(
            "An administrator can create them in the Receipt Wrangler web app.",
            style: bodyStyle,
          ),
        ],
      ),
      footer: Align(
        alignment: Alignment.centerRight,
        child: TextButton(
          key: const ValueKey("no-custom-fields-not-now"),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text("Not Now"),
        ),
      ),
    );
  }
}
