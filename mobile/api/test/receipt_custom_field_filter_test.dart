import 'package:test/test.dart';
import 'package:openapi/openapi.dart';

// tests for ReceiptCustomFieldFilter
void main() {
  final instance = ReceiptCustomFieldFilterBuilder();
  // TODO add properties to the builder and call build()

  group(ReceiptCustomFieldFilter, () {
    // Id of the custom field the condition applies to.
    // int customFieldId
    test('to test the property `customFieldId`', () async {
      // TODO
    });

    // A FilterOperation, limited by the field's type. TEXT: CONTAINS, EQUALS. SELECT: CONTAINS. CURRENCY: EQUALS, GREATER_THAN, LESS_THAN, BETWEEN. DATE: EQUALS, GREATER_THAN, LESS_THAN, BETWEEN, WITHIN_CURRENT_MONTH. BOOLEAN: EQUALS. A plain string rather than an enum on purpose: this rides inside ReportTemplate.configuration, and a value added to a closed enum would fail that whole payload on already-released mobile builds.
    // String operation
    test('to test the property `operation`', () async {
      // TODO
    });

    // JsonObject value
    test('to test the property `value`', () async {
      // TODO
    });

  });
}
