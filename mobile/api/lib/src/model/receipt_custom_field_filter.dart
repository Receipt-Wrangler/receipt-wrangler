//
// AUTO-GENERATED FILE, DO NOT MODIFY!
//

// ignore_for_file: unused_element
import 'package:built_value/json_object.dart';
import 'package:built_value/built_value.dart';
import 'package:built_value/serializer.dart';

part 'receipt_custom_field_filter.g.dart';

/// ReceiptCustomFieldFilter
///
/// Properties:
/// * [customFieldId] - Id of the custom field the condition applies to.
/// * [operation] - A FilterOperation, limited by the field's type. TEXT: CONTAINS, EQUALS. SELECT: CONTAINS. CURRENCY: EQUALS, GREATER_THAN, LESS_THAN, BETWEEN. DATE: EQUALS, GREATER_THAN, LESS_THAN, BETWEEN, WITHIN_CURRENT_MONTH. BOOLEAN: EQUALS. A plain string rather than an enum on purpose: this rides inside ReportTemplate.configuration, and a value added to a closed enum would fail that whole payload on already-released mobile builds.
/// * [value] 
@BuiltValue()
abstract class ReceiptCustomFieldFilter implements Built<ReceiptCustomFieldFilter, ReceiptCustomFieldFilterBuilder> {
  /// Id of the custom field the condition applies to.
  @BuiltValueField(wireName: r'customFieldId')
  int get customFieldId;

  /// A FilterOperation, limited by the field's type. TEXT: CONTAINS, EQUALS. SELECT: CONTAINS. CURRENCY: EQUALS, GREATER_THAN, LESS_THAN, BETWEEN. DATE: EQUALS, GREATER_THAN, LESS_THAN, BETWEEN, WITHIN_CURRENT_MONTH. BOOLEAN: EQUALS. A plain string rather than an enum on purpose: this rides inside ReportTemplate.configuration, and a value added to a closed enum would fail that whole payload on already-released mobile builds.
  @BuiltValueField(wireName: r'operation')
  String get operation;

  @BuiltValueField(wireName: r'value')
  JsonObject? get value;

  ReceiptCustomFieldFilter._();

  factory ReceiptCustomFieldFilter([void updates(ReceiptCustomFieldFilterBuilder b)]) = _$ReceiptCustomFieldFilter;

  @BuiltValueHook(initializeBuilder: true)
  static void _defaults(ReceiptCustomFieldFilterBuilder b) => b;

  @BuiltValueSerializer(custom: true)
  static Serializer<ReceiptCustomFieldFilter> get serializer => _$ReceiptCustomFieldFilterSerializer();
}

class _$ReceiptCustomFieldFilterSerializer implements PrimitiveSerializer<ReceiptCustomFieldFilter> {
  @override
  final Iterable<Type> types = const [ReceiptCustomFieldFilter, _$ReceiptCustomFieldFilter];

  @override
  final String wireName = r'ReceiptCustomFieldFilter';

  Iterable<Object?> _serializeProperties(
    Serializers serializers,
    ReceiptCustomFieldFilter object, {
    FullType specifiedType = FullType.unspecified,
  }) sync* {
    yield r'customFieldId';
    yield serializers.serialize(
      object.customFieldId,
      specifiedType: const FullType(int),
    );
    yield r'operation';
    yield serializers.serialize(
      object.operation,
      specifiedType: const FullType(String),
    );
    if (object.value != null) {
      yield r'value';
      yield serializers.serialize(
        object.value,
        specifiedType: const FullType.nullable(JsonObject),
      );
    }
  }

  @override
  Object serialize(
    Serializers serializers,
    ReceiptCustomFieldFilter object, {
    FullType specifiedType = FullType.unspecified,
  }) {
    return _serializeProperties(serializers, object, specifiedType: specifiedType).toList();
  }

  void _deserializeProperties(
    Serializers serializers,
    Object serialized, {
    FullType specifiedType = FullType.unspecified,
    required List<Object?> serializedList,
    required ReceiptCustomFieldFilterBuilder result,
    required List<Object?> unhandled,
  }) {
    for (var i = 0; i < serializedList.length; i += 2) {
      final key = serializedList[i] as String;
      final value = serializedList[i + 1];
      switch (key) {
        case r'customFieldId':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType(int),
          ) as int;
          result.customFieldId = valueDes;
          break;
        case r'operation':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType(String),
          ) as String;
          result.operation = valueDes;
          break;
        case r'value':
          final valueDes = serializers.deserialize(
            value,
            specifiedType: const FullType.nullable(JsonObject),
          ) as JsonObject?;
          if (valueDes == null) continue;
          result.value = valueDes;
          break;
        default:
          unhandled.add(key);
          unhandled.add(value);
          break;
      }
    }
  }

  @override
  ReceiptCustomFieldFilter deserialize(
    Serializers serializers,
    Object serialized, {
    FullType specifiedType = FullType.unspecified,
  }) {
    final result = ReceiptCustomFieldFilterBuilder();
    final serializedList = (serialized as Iterable<Object?>).toList();
    final unhandled = <Object?>[];
    _deserializeProperties(
      serializers,
      serialized,
      specifiedType: specifiedType,
      serializedList: serializedList,
      unhandled: unhandled,
      result: result,
    );
    return result.build();
  }
}

