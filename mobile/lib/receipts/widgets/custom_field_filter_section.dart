import 'package:material_ui/material_ui.dart';
import 'package:openapi/openapi.dart' as api;
import 'package:receipt_wrangler_mobile/constants/custom_field_filter.dart';
import 'package:receipt_wrangler_mobile/receipts/widgets/compact_filter_sheet.dart';
import 'package:receipt_wrangler_mobile/receipts/widgets/receipt_filter_condition_card.dart';
import 'package:receipt_wrangler_mobile/shared/widgets/dashed_border.dart';
import 'package:receipt_wrangler_mobile/theme/app_colors.dart';
import 'package:receipt_wrangler_mobile/utils/receipt_custom_field_filter.dart';
import 'package:receipt_wrangler_mobile/utils/receipt_filter_labels.dart';

/// Where the filter screen's custom field catalog load stands.
enum CustomFieldCatalogStatus { loading, failed, ready }

/// The filter screen's Custom Fields section: a header with a count, one row
/// per custom field condition in the draft, and the way to add more.
///
/// An install with no custom fields gets a single explanatory card instead,
/// since there is nothing to pick.
class CustomFieldFilterSection extends StatelessWidget {
  const CustomFieldFilterSection({
    super.key,
    required this.status,
    required this.catalog,
    required this.conditions,
    required this.onAdd,
    required this.onEdit,
    required this.onRemove,
    required this.onRetry,
    required this.onShowNoFields,
  });

  final CustomFieldCatalogStatus status;

  final List<api.CustomField> catalog;

  /// The draft's conditions, in the order they were added. May hold
  /// incomplete ones, which read "Not set" and are dropped on Apply.
  final Map<int, CustomFieldFilterCondition> conditions;

  /// Null disables "Add Custom Field": every field is already in the draft,
  /// or the draft is at the API's limit.
  final VoidCallback? onAdd;

  final ValueChanged<int> onEdit;

  final ValueChanged<int> onRemove;

  final VoidCallback onRetry;

  final VoidCallback onShowNoFields;

  @override
  Widget build(BuildContext context) {
    final noFields = status == CustomFieldCatalogStatus.ready &&
        catalog.isEmpty &&
        conditions.isEmpty;

    return Column(
      key: const ValueKey("custom-field-filter-section"),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (noFields)
          _NoCustomFieldsCard(onAdd: onShowNoFields)
        else ...[
          _SectionHeader(count: conditions.length),
          const SizedBox(height: 10),
          ..._buildBody(context),
        ],
      ],
    );
  }

  List<Widget> _buildBody(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final mutedStyle = TextStyle(color: colorScheme.onSurfaceVariant);

    if (status == CustomFieldCatalogStatus.loading && catalog.isEmpty) {
      // Static text rather than a spinner: an indeterminate progress indicator
      // never settles, so `pumpAndSettle` would hang on this screen.
      return [
        Padding(
          key: const ValueKey("custom-field-filter-loading"),
          padding: const EdgeInsets.symmetric(vertical: 16),
          child: Text("Loading custom fields…",
              textAlign: TextAlign.center, style: mutedStyle),
        ),
      ];
    }

    // A failed load leaves the catalog empty. The applied conditions still
    // narrow the list, so their rows stay -- named by id, and removable --
    // above the Retry. Add needs the catalog, so it waits for a good load.
    final failed =
        status == CustomFieldCatalogStatus.failed && catalog.isEmpty;
    final fields = {for (final field in catalog) field.id: field};

    return [
      if (conditions.isNotEmpty)
        _ConditionList(
          conditions: conditions,
          fields: fields,
          onEdit: onEdit,
          onRemove: onRemove,
        )
      else if (!failed)
        const _EmptyConditions(),
      if (failed)
        Padding(
          key: const ValueKey("custom-field-filter-load-failed"),
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Column(
            children: [
              Text("Custom fields could not be loaded.",
                  textAlign: TextAlign.center, style: mutedStyle),
              TextButton(
                key: const ValueKey("custom-field-filter-retry"),
                onPressed: onRetry,
                child: const Text("Retry"),
              ),
            ],
          ),
        )
      else ...[
        const SizedBox(height: 4),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            key: const ValueKey("custom-field-filter-add"),
            onPressed: onAdd,
            icon: const Icon(Icons.add, size: 20),
            label: const Text("Add Custom Field"),
            style: TextButton.styleFrom(
              foregroundColor: context.appColors.accentLink,
              textStyle: Theme.of(context).textTheme.labelLarge?.copyWith(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
            ),
          ),
        ),
      ],
    ];
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    final appColors = context.appColors;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Row(
        children: [
          Text(
            "CUSTOM FIELDS",
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.78,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          if (count > 0) ...[
            const SizedBox(width: 8),
            Container(
              key: const ValueKey("custom-field-filter-count"),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: appColors.accentWash,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                "$count",
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: appColors.onAccentWash,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// One white card holding a row per condition, divided by hairlines.
class _ConditionList extends StatelessWidget {
  const _ConditionList({
    required this.conditions,
    required this.fields,
    required this.onEdit,
    required this.onRemove,
  });

  final Map<int, CustomFieldFilterCondition> conditions;

  final Map<int, api.CustomField> fields;

  final ValueChanged<int> onEdit;

  final ValueChanged<int> onRemove;

  @override
  Widget build(BuildContext context) {
    final entries = conditions.values.toList();

    return Container(
      decoration: receiptFilterCardDecoration(context),
      child: Material(
        type: MaterialType.transparency,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: Column(
            children: [
              for (var i = 0; i < entries.length; i++) ...[
                if (i > 0)
                  Divider(height: 1, color: context.appColors.rowDivider),
                _ConditionRow(
                  condition: entries[i],
                  field: fields[entries[i].customFieldId],
                  onTap: () => onEdit(entries[i].customFieldId),
                  onRemove: () => onRemove(entries[i].customFieldId),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _ConditionRow extends StatelessWidget {
  const _ConditionRow({
    required this.condition,
    required this.field,
    required this.onTap,
    required this.onRemove,
  });

  final CustomFieldFilterCondition condition;

  final api.CustomField? field;

  final VoidCallback onTap;

  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final id = condition.customFieldId;
    final name = field?.name ?? "Custom field $id";
    final summary = customFieldFilterRowSummary(condition, field);

    return InkWell(
      key: ValueKey("custom-field-filter-row-$id"),
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 64),
        child: Padding(
          padding: const EdgeInsets.only(left: 16, top: 10, bottom: 10),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        Flexible(
                          child: Text(
                            name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                              color: colorScheme.onSurface,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          customFieldTypeFilterLabel(condition.type),
                          style: TextStyle(
                            fontSize: 12,
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      summary ?? "Not set",
                      key: ValueKey("custom-field-filter-summary-$id"),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        fontStyle:
                            summary == null ? FontStyle.italic : FontStyle.normal,
                        color: summary == null
                            ? colorScheme.onSurfaceVariant
                            : context.appColors.accentLink,
                      ),
                    ),
                  ],
                ),
              ),
              // Inside the row's InkWell, so it has to win the gesture arena
              // against it: removing must not also open the editor.
              IconButton(
                key: ValueKey("custom-field-filter-remove-$id"),
                tooltip: "Remove $name filter",
                constraints: const BoxConstraints.tightFor(width: 48, height: 48),
                icon: Icon(Icons.close,
                    size: 20, color: colorScheme.onSurfaceVariant),
                onPressed: onRemove,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The design's dashed placeholder for a section with no conditions yet.
class _EmptyConditions extends StatelessWidget {
  const _EmptyConditions();

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return CustomPaint(
      key: const ValueKey("custom-field-filter-empty"),
      painter: DashedBorderPainter(
        color: colorScheme.outline,
        radius: 14,
        strokeWidth: 1.5,
        dash: 6,
        gap: 4,
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 16),
        child: Text(
          "No custom field filters yet.",
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 14, color: colorScheme.onSurfaceVariant),
        ),
      ),
    );
  }
}

/// What the section shows on an install with no custom fields: one card saying
/// what they are, whose "Add" explains where they come from.
class _NoCustomFieldsCard extends StatelessWidget {
  const _NoCustomFieldsCard({required this.onAdd});

  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Container(
      key: const ValueKey("custom-field-filter-no-fields"),
      decoration: receiptFilterCardDecoration(context),
      padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
      child: Row(
        children: [
          const FilterIconTile(icon: Icons.list_alt, size: 36),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  "Custom Fields",
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: colorScheme.onSurface,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  "Track and filter extra details",
                  style: TextStyle(
                      fontSize: 13, color: colorScheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
          TextButton.icon(
            key: const ValueKey("custom-field-filter-no-fields-add"),
            onPressed: onAdd,
            icon: const Icon(Icons.add, size: 18),
            label: const Text("Add"),
            style: TextButton.styleFrom(
              foregroundColor: context.appColors.accentLink,
              textStyle: Theme.of(context).textTheme.labelLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
            ),
          ),
        ],
      ),
    );
  }
}
