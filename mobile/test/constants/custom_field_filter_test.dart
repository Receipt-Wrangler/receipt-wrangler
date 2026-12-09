import 'package:flutter_test/flutter_test.dart';
import 'package:openapi/openapi.dart' as api;
import 'package:receipt_wrangler_mobile/constants/custom_field_filter.dart';

/// The operation table is what keeps the editor from offering a condition the
/// API answers with a 400. It mirrors the server's per-type rules, which
/// desktop's `custom-field-filter.constant.ts` documents.
void main() {
  test("each type offers exactly the operations the API accepts", () {
    expect(customFieldFilterOperations(api.CustomFieldType.TEXT), [
      api.FilterOperation.CONTAINS,
      api.FilterOperation.EQUALS,
    ]);
    expect(customFieldFilterOperations(api.CustomFieldType.SELECT),
        [api.FilterOperation.CONTAINS]);
    expect(customFieldFilterOperations(api.CustomFieldType.CURRENCY), [
      api.FilterOperation.EQUALS,
      api.FilterOperation.GREATER_THAN,
      api.FilterOperation.LESS_THAN,
      api.FilterOperation.BETWEEN,
    ]);
    expect(customFieldFilterOperations(api.CustomFieldType.DATE), [
      api.FilterOperation.EQUALS,
      api.FilterOperation.GREATER_THAN,
      api.FilterOperation.LESS_THAN,
      api.FilterOperation.BETWEEN,
      api.FilterOperation.WITHIN_CURRENT_MONTH,
    ]);
    expect(customFieldFilterOperations(api.CustomFieldType.BOOLEAN),
        [api.FilterOperation.EQUALS]);
  });

  test("every type has a label, an icon and a place in the picker order", () {
    for (final type in api.CustomFieldType.values) {
      expect(customFieldTypeFilterLabels, contains(type), reason: type.name);
      expect(customFieldFilterIcons, contains(type), reason: type.name);
      expect(customFieldFilterTypeOrder, contains(type), reason: type.name);
    }
    expect(customFieldTypeFilterLabel(api.CustomFieldType.BOOLEAN), "Yes/No");
  });

  test("the caps match the API's", () {
    expect(maxCustomFieldFilters, 50);
    expect(customFieldTextFilterMaxLength, 255);
  });
}
