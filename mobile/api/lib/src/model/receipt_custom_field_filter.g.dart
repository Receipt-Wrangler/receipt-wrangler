// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'receipt_custom_field_filter.dart';

// **************************************************************************
// BuiltValueGenerator
// **************************************************************************

class _$ReceiptCustomFieldFilter extends ReceiptCustomFieldFilter {
  @override
  final int customFieldId;
  @override
  final String operation;
  @override
  final JsonObject? value;

  factory _$ReceiptCustomFieldFilter(
          [void Function(ReceiptCustomFieldFilterBuilder)? updates]) =>
      (ReceiptCustomFieldFilterBuilder()..update(updates))._build();

  _$ReceiptCustomFieldFilter._(
      {required this.customFieldId, required this.operation, this.value})
      : super._();
  @override
  ReceiptCustomFieldFilter rebuild(
          void Function(ReceiptCustomFieldFilterBuilder) updates) =>
      (toBuilder()..update(updates)).build();

  @override
  ReceiptCustomFieldFilterBuilder toBuilder() =>
      ReceiptCustomFieldFilterBuilder()..replace(this);

  @override
  bool operator ==(Object other) {
    if (identical(other, this)) return true;
    return other is ReceiptCustomFieldFilter &&
        customFieldId == other.customFieldId &&
        operation == other.operation &&
        value == other.value;
  }

  @override
  int get hashCode {
    var _$hash = 0;
    _$hash = $jc(_$hash, customFieldId.hashCode);
    _$hash = $jc(_$hash, operation.hashCode);
    _$hash = $jc(_$hash, value.hashCode);
    _$hash = $jf(_$hash);
    return _$hash;
  }

  @override
  String toString() {
    return (newBuiltValueToStringHelper(r'ReceiptCustomFieldFilter')
          ..add('customFieldId', customFieldId)
          ..add('operation', operation)
          ..add('value', value))
        .toString();
  }
}

class ReceiptCustomFieldFilterBuilder
    implements
        Builder<ReceiptCustomFieldFilter, ReceiptCustomFieldFilterBuilder> {
  _$ReceiptCustomFieldFilter? _$v;

  int? _customFieldId;
  int? get customFieldId => _$this._customFieldId;
  set customFieldId(int? customFieldId) =>
      _$this._customFieldId = customFieldId;

  String? _operation;
  String? get operation => _$this._operation;
  set operation(String? operation) => _$this._operation = operation;

  JsonObject? _value;
  JsonObject? get value => _$this._value;
  set value(JsonObject? value) => _$this._value = value;

  ReceiptCustomFieldFilterBuilder() {
    ReceiptCustomFieldFilter._defaults(this);
  }

  ReceiptCustomFieldFilterBuilder get _$this {
    final $v = _$v;
    if ($v != null) {
      _customFieldId = $v.customFieldId;
      _operation = $v.operation;
      _value = $v.value;
      _$v = null;
    }
    return this;
  }

  @override
  void replace(ReceiptCustomFieldFilter other) {
    _$v = other as _$ReceiptCustomFieldFilter;
  }

  @override
  void update(void Function(ReceiptCustomFieldFilterBuilder)? updates) {
    if (updates != null) updates(this);
  }

  @override
  ReceiptCustomFieldFilter build() => _build();

  _$ReceiptCustomFieldFilter _build() {
    final _$result = _$v ??
        _$ReceiptCustomFieldFilter._(
          customFieldId: BuiltValueNullFieldError.checkNotNull(
              customFieldId, r'ReceiptCustomFieldFilter', 'customFieldId'),
          operation: BuiltValueNullFieldError.checkNotNull(
              operation, r'ReceiptCustomFieldFilter', 'operation'),
          value: value,
        );
    replace(_$result);
    return _$result;
  }
}

// ignore_for_file: deprecated_member_use_from_same_package,type=lint
