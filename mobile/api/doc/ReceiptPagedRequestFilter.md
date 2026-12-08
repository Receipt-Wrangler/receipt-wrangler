# openapi.model.ReceiptPagedRequestFilter

## Load the model package
```dart
import 'package:openapi/api.dart';
```

## Properties
Name | Type | Description | Notes
------------ | ------------- | ------------- | -------------
**date** | [**JsonObject**](.md) | Contains two keys: operation of type FilterOperation and value which can a different type depending on the field. | [optional] 
**amount** | [**JsonObject**](.md) | Contains two keys: operation of type FilterOperation and value which can a different type depending on the field. | [optional] 
**name** | [**JsonObject**](.md) | Contains two keys: operation of type FilterOperation and value which can a different type depending on the field. | [optional] 
**paidBy** | [**JsonObject**](.md) | Contains two keys: operation of type FilterOperation and value which can a different type depending on the field. | [optional] 
**categories** | [**JsonObject**](.md) | Contains two keys: operation of type FilterOperation and value which can a different type depending on the field. | [optional] 
**tags** | [**JsonObject**](.md) | Contains two keys: operation of type FilterOperation and value which can a different type depending on the field. | [optional] 
**status** | [**JsonObject**](.md) | Contains two keys: operation of type FilterOperation and value which can a different type depending on the field. | [optional] 
**group** | [**JsonObject**](.md) | Contains two keys: operation of type FilterOperation and value which can a different type depending on the field. | [optional] 
**resolvedDate** | [**JsonObject**](.md) | Contains two keys: operation of type FilterOperation and value which can a different type depending on the field. | [optional] 
**createdAt** | [**JsonObject**](.md) | Contains two keys: operation of type FilterOperation and value which can a different type depending on the field. | [optional] 
**customFields** | [**BuiltList&lt;ReceiptCustomFieldFilter&gt;**](ReceiptCustomFieldFilter.md) | Conditions on the receipt's custom field values, AND-ed with each other and with the fields above. Omit the key (or send an empty array) for no conditions. Any condition requires app.custom-fields.read (403 otherwise). At most 50, and at most one per custom field. A receipt with no value for a field never matches a condition on it. A condition on a custom field that no longer exists matches no receipts. | [optional] 

[[Back to Model list]](../README.md#documentation-for-models) [[Back to API list]](../README.md#documentation-for-api-endpoints) [[Back to README]](../README.md)


