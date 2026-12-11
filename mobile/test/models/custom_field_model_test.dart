import 'dart:async';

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

  group("overlapping loads", () {
    /// Answers each request from the next completer, so a test decides the
    /// order the responses land in.
    List<Completer<Response<api.PagedData>>> queueResponses(int count) {
      final completers = List.generate(
          count, (_) => Completer<Response<api.PagedData>>());
      var next = 0;
      when(() => customFieldApi.getPagedCustomFields(
            pagedRequestCommand: any(named: "pagedRequestCommand"),
          )).thenAnswer((_) => completers[next++].future);
      return completers;
    }

    test("a load started while one is running joins it", () async {
      final responses = queueResponses(2);
      final model = CustomFieldModel();

      final first = model.loadCustomFields();
      final second = model.loadCustomFields();

      // Joining means waiting: a second caller that returned at once would
      // read an empty catalog while the first still loads.
      var secondDone = false;
      unawaited(second.whenComplete(() => secondDone = true));
      await Future<void>.delayed(Duration.zero);
      expect(secondDone, isFalse);

      responses[0].complete(customFieldCatalogResponse([projectCodeField]));
      await Future.wait([first, second]);

      verify(() => customFieldApi.getPagedCustomFields(
            pagedRequestCommand: any(named: "pagedRequestCommand"),
          )).called(1);
      expect(model.customFields.map((field) => field.name), ["Project Code"]);
      expect(model.isLoading, isFalse);
    });

    // The race the join prevents: with two requests, the failed one landing
    // between the other's start and finish used to leave a filled catalog
    // flagged as failed, which the filter screen reads as "do not reconcile".
    test("the catalog and the failure flag never disagree", () async {
      final responses = queueResponses(2);
      final model = CustomFieldModel();

      final first = model.loadCustomFields();
      final second = model.loadCustomFields();
      responses[0].completeError(
          DioException(requestOptions: RequestOptions(path: "/")));
      if (!responses[1].isCompleted) {
        responses[1].complete(customFieldCatalogResponse([projectCodeField]));
      }
      await Future.wait([first, second]);

      expect(model.loadFailed && model.customFields.isNotEmpty, isFalse);
    });

    test("a load after the last one finished starts a new request", () async {
      respondWith([projectCodeField]);
      final model = CustomFieldModel();

      await model.loadCustomFields();
      await model.loadCustomFields();

      verify(() => customFieldApi.getPagedCustomFields(
            pagedRequestCommand: any(named: "pagedRequestCommand"),
          )).called(2);
    });
  });

  test("resetModel clears the failure", () async {
    failToLoad();
    final model = CustomFieldModel();
    await model.loadCustomFields();

    model.resetModel();

    expect(model.loadFailed, isFalse);
  });
}
