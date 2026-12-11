import 'package:built_collection/built_collection.dart';
import 'package:dio/dio.dart';
import 'package:one_of/any_of.dart';
import 'package:openapi/openapi.dart' as api;

import 'receipt_form_test_helpers.dart';

/// A small custom field catalog, one field per type, shared by the custom field
/// filter tests.
final projectCodeField = buildCustomField(id: 1, name: "Project Code");

final expenseTypeField = buildCustomField(
  id: 2,
  name: "Expense Type",
  type: api.CustomFieldType.SELECT,
  options: [
    buildCustomFieldOption(id: 201, customFieldId: 2, value: "Travel"),
    buildCustomFieldOption(id: 202, customFieldId: 2, value: "Meals"),
  ],
);

final mileageCostField = buildCustomField(
    id: 3, name: "Mileage Cost", type: api.CustomFieldType.CURRENCY);

final reimbursableField = buildCustomField(
    id: 5, name: "Reimbursable", type: api.CustomFieldType.BOOLEAN);

/// The catalog endpoint's response for [fields], in the shape
/// `CustomFieldModel.loadCustomFields` unwraps (`anyOf.values[10]`).
Response<api.PagedData> customFieldCatalogResponse(
    List<api.CustomField> fields) {
  return Response(
    requestOptions: RequestOptions(path: "/"),
    data: (api.PagedDataBuilder()
          ..totalCount = fields.length
          ..data = ListBuilder<api.PagedDataDataInner>([
            for (final field in fields)
              (api.PagedDataDataInnerBuilder()
                    ..anyOf = AnyOfDynamic(
                      types: List.filled(11, api.CustomField),
                      values: {10: field},
                    ))
                  .build(),
          ]))
        .build(),
  );
}

/// The fallback mocktail needs before `any(named: "pagedRequestCommand")`.
api.PagedRequestCommand anyPagedRequestCommand() =>
    (api.$PagedRequestCommandBuilder()
          ..page = 1
          ..pageSize = -1)
        .build();
