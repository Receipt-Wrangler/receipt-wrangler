import 'package:material_ui/material_ui.dart';
import 'package:openapi/openapi.dart' as api;
import 'package:receipt_wrangler_mobile/constants/receipt_filter_fields.dart';

/// Custom field filtering's fixed tables, mirroring desktop's
/// `custom-field-filter.constant.ts`. Kept apart from `receipt_filter_fields.dart`
/// on purpose: that file is the table of the ten **built-in** fields, which a
/// test pins to exactly ten keys, while custom fields come from the catalog.

/// At most this many custom field conditions ride on one request -- the API's
/// cap (`filter.customFields` "At most 50 custom fields may be filtered on").
const int maxCustomFieldFilters = 50;

/// The API's limit on a TEXT condition, in **runes** (code points), not
/// UTF-16 units or graphemes.
const int customFieldTextFilterMaxLength = 255;

/// The API rejects an amount whose magnitude reaches this.
const double customFieldFilterMaxAbsAmount = 1e14;

/// Which operations a custom field of [type] offers.
///
/// TEXT, DATE and CURRENCY reuse the built-in buckets (`text`, `date`,
/// `number`), so a custom field offers exactly what the equivalent built-in
/// field does. SELECT is `CONTAINS` alone -- "matches any of these options" --
/// and BOOLEAN is `EQUALS` alone. The server enforces the same table
/// (`api/internal/repositories/receipt_custom_field_filter.go`).
List<api.FilterOperation> customFieldFilterOperations(api.CustomFieldType type) {
  switch (type) {
    case api.CustomFieldType.TEXT:
      return filterOperationsByType[ReceiptFilterFieldType.text]!;
    case api.CustomFieldType.DATE:
      return filterOperationsByType[ReceiptFilterFieldType.date]!;
    case api.CustomFieldType.CURRENCY:
      return filterOperationsByType[ReceiptFilterFieldType.number]!;
    case api.CustomFieldType.SELECT:
      return const [api.FilterOperation.CONTAINS];
    case api.CustomFieldType.BOOLEAN:
      return const [api.FilterOperation.EQUALS];
  }
  return const [];
}

/// How a custom field's type reads in the filter UI. "Yes/No" rather than
/// "Boolean", matching desktop.
const Map<api.CustomFieldType, String> customFieldTypeFilterLabels = {
  api.CustomFieldType.TEXT: "Text",
  api.CustomFieldType.DATE: "Date",
  api.CustomFieldType.SELECT: "Select",
  api.CustomFieldType.CURRENCY: "Currency",
  api.CustomFieldType.BOOLEAN: "Yes/No",
};

String customFieldTypeFilterLabel(api.CustomFieldType type) =>
    customFieldTypeFilterLabels[type] ?? type.name;

/// The order the picker's type chips appear in, after "All".
const List<api.CustomFieldType> customFieldFilterTypeOrder = [
  api.CustomFieldType.TEXT,
  api.CustomFieldType.DATE,
  api.CustomFieldType.SELECT,
  api.CustomFieldType.CURRENCY,
  api.CustomFieldType.BOOLEAN,
];

/// The glyph on an editor's header tile.
const Map<api.CustomFieldType, IconData> customFieldFilterIcons = {
  api.CustomFieldType.TEXT: Icons.short_text,
  api.CustomFieldType.DATE: Icons.event,
  api.CustomFieldType.SELECT: Icons.checklist,
  api.CustomFieldType.CURRENCY: Icons.attach_money,
  api.CustomFieldType.BOOLEAN: Icons.toggle_on_outlined,
};

IconData customFieldFilterIcon(api.CustomFieldType type) =>
    customFieldFilterIcons[type] ?? Icons.tune;
