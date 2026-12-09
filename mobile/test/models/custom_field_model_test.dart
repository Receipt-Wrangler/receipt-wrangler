import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:openapi/openapi.dart' as api;
import 'package:receipt_wrangler_mobile/client/client.dart';
import 'package:receipt_wrangler_mobile/models/custom_field_model.dart';

import '../helpers/custom_field_filter_test_helpers.dart';

class _MockOpenapi extends Mock implements api.Openapi {}

class _MockCustomFieldApi extends Mock implements api.CustomFieldApi {}

/// A failed catalog load leaves the catalog EMPTY, exactly like an install with
/// no custom fields. The filter screen prunes conditions on fields the catalog
/// no longer lists, so it must be able to tell the two apart -- or one network
/// blip would silently drop every custom field condition the user applied.
void main() {
  late _MockCustomFieldApi customFieldApi;

  setUpAll(() => registerFallbackValue(anyPagedRequestCommand()));

  setUp(() {
    final client = _MockOpenapi();
    customFieldApi = _MockCustomFieldApi();
    when(() => client.getCustomFieldApi()).thenReturn(customFieldApi);
    OpenApiClient.client = client;
  });

  tearDown(() => OpenApiClient.client = _MockOpenapi());

  void respondWith(List<api.CustomField> fields) {
    when(() => customFieldApi.getPagedCustomFields(
          pagedRequestCommand: any(named: "pagedRequestCommand"),
        )).thenAnswer((_) async => customFieldCatalogResponse(fields));
  }

  void failToLoad() {
    when(() => customFieldApi.getPagedCustomFields(
          pagedRequestCommand: any(named: "pagedRequestCommand"),
        )).thenThrow(DioException(requestOptions: RequestOptions(path: "/")));
  }

  test("a successful load fills the catalog and is not a failure", () async {
    respondWith([projectCodeField]);
    final model = CustomFieldModel();

    await model.loadCustomFields();

    expect(model.customFields.map((field) => field.name), ["Project Code"]);
    expect(model.loadFailed, isFalse);
  });

  test("a failed load is reported, not just an empty catalog", () async {
    failToLoad();
    final model = CustomFieldModel();

    await model.loadCustomFields();

    expect(model.customFields, isEmpty);
    expect(model.loadFailed, isTrue);
  });

  test("the next successful load clears the failure", () async {
    failToLoad();
    final model = CustomFieldModel();
    await model.loadCustomFields();

    respondWith(const []);
    await model.loadCustomFields();

    expect(model.loadFailed, isFalse);
  });

  test("resetModel clears the failure", () async {
    failToLoad();
    final model = CustomFieldModel();
    await model.loadCustomFields();

    model.resetModel();

    expect(model.loadFailed, isFalse);
  });
}
