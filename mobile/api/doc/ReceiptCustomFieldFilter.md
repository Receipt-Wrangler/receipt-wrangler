# openapi.model.ReceiptCustomFieldFilter

## Load the model package
```dart
import 'package:openapi/api.dart';
```

## Properties
Name | Type | Description | Notes
------------ | ------------- | ------------- | -------------
**customFieldId** | **int** | Id of the custom field the condition applies to. | 
**operation** | **String** | A FilterOperation, limited by the field's type. TEXT: CONTAINS, EQUALS. SELECT: CONTAINS. CURRENCY: EQUALS, GREATER_THAN, LESS_THAN, BETWEEN. DATE: EQUALS, GREATER_THAN, LESS_THAN, BETWEEN, WITHIN_CURRENT_MONTH. BOOLEAN: EQUALS. A plain string rather than an enum on purpose: this rides inside ReportTemplate.configuration, and a value added to a closed enum would fail that whole payload on already-released mobile builds. | 
**value** | [**JsonObject**](.md) |  | [optional] 

[[Back to Model list]](../README.md#documentation-for-models) [[Back to API list]](../README.md#documentation-for-api-endpoints) [[Back to README]](../README.md)


