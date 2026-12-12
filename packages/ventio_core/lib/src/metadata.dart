import 'contracts.dart';
import 'business_operations.dart';
import 'document_lifecycle.dart';
import 'exact_decimal.dart';
import 'multiple_currencies.dart';
import 'safe_text_pattern.dart';

final RegExp _docTypeIdentifier = RegExp(r'^[A-Z][A-Za-z0-9_]*$');
final RegExp _docFieldIdentifier = RegExp(r'^[a-z][A-Za-z0-9_]*$');
const Set<String> pageLayoutActionIconIds = {
  'list',
  'folder',
  'article',
  'location',
  'business',
  'tag',
  'event',
  'checklist',
  'grid',
  'inventory',
  'cart',
  'payments',
  'people',
  'person',
  'warehouse',
  'truck',
  'chart',
  'analytics',
  'receipt',
  'restaurant',
  'health',
  'school',
  'construction',
  'settings',
  'calendar',
  'clock',
  'support',
  'store',
  'star',
  'favorite',
  'mail',
  'phone',
  'camera',
  'gift',
  'work',
  'bank',
  'home',
  'lock',
  'devices',
  'document',
  'qr',
  'tools',
  'globe',
  'leaf',
  'box',
};
const maxRowsPerTableField = 500;

/// Reserved local metadata key for a stable owned child-row identity.
const childRowIdentityKey = '__ventio_child_row_id';
const currentDateDefaultContext = 'currentDate';

String _formatDefaultDate(DateTime value) => [
      value.year.toString().padLeft(4, '0'),
      value.month.toString().padLeft(2, '0'),
      value.day.toString().padLeft(2, '0'),
    ].join('-');

class FieldDefinition {
  final String name;
  final String type;
  final bool required;
  final String label;
  final String labelKey;
  final String? readPermission;
  final String? writePermission;
  final int? minLength;
  final int? maxLength;
  final num? minValue;
  final num? maxValue;
  final int? precision;
  final String? pattern;
  final SafeTextPattern? _compiledPattern;
  final Object? defaultValue;
  final String? defaultContext;
  final bool readOnly;
  final String? description;
  final String? descriptionKey;
  final List<String> enumValues;
  final Map<String, String> enumLabels;
  final Map<String, String> enumLabelKeys;
  final String? referenceTo;
  final String? referenceModuleId;
  final ChildDocTypeDefinition? childDocType;
  final FieldCalculationDefinition? calculation;

  const FieldDefinition({
    required this.name,
    required this.type,
    required this.required,
    required this.label,
    required this.labelKey,
    this.readPermission,
    this.writePermission,
    this.minLength,
    required this.maxLength,
    this.minValue,
    this.maxValue,
    this.precision,
    this.pattern,
    SafeTextPattern? compiledPattern,
    this.defaultValue,
    this.defaultContext,
    this.readOnly = false,
    this.description,
    this.descriptionKey,
    required this.enumValues,
    this.enumLabels = const {},
    this.enumLabelKeys = const {},
    required this.referenceTo,
    this.referenceModuleId,
    this.childDocType,
    this.calculation,
  }) : _compiledPattern = compiledPattern;

  bool get hasDefault => defaultContext != null || defaultValue != null;

  Object? resolveDefault({DateTime? now}) {
    if (defaultContext == null) return defaultValue;
    if (defaultContext == currentDateDefaultContext && type == 'date') {
      if (now == null) {
        throw const ContractError(
          'DEFAULT_CONTEXT_REQUIRES_CLOCK',
          'A deterministic clock is required to resolve this field default.',
        );
      }
      return _formatDefaultDate(now);
    }
    throw const ContractError('INVALID_FIELD', 'Invalid field default');
  }

  factory FieldDefinition.fromJson(
    Map<String, dynamic> json, {
    bool childField = false,
  }) {
    final name = requireString(json, 'name');
    if (!_docFieldIdentifier.hasMatch(name) || name.length > 80) {
      throw const ContractError('INVALID_FIELD', 'Invalid field name.');
    }
    final type = requireString(json, 'type');
    if (childField && type == 'table') {
      throw const ContractError(
        'INVALID_CHILD_DOCTYPE',
        'Child tables cannot be nested.',
      );
    }
    if (![
      'text',
      'long_text',
      'table',
      'integer',
      'decimal',
      'currency',
      'boolean',
      'date',
      'datetime',
      'reference',
      'enum',
    ].contains(type)) {
      throw ContractError('INVALID_FIELD', 'Unsupported field type: $type');
    }
    final minLength = json['minLength'];
    if (minLength != null &&
        (minLength is! int || minLength < 1 || minLength > 65535)) {
      throw const ContractError('INVALID_FIELD', 'Invalid minLength');
    }
    final maxLength = json['maxLength'];
    if (maxLength != null &&
        (maxLength is! int || maxLength < 1 || maxLength > 65535)) {
      throw const ContractError('INVALID_FIELD', 'Invalid maxLength');
    }
    if ((minLength != null || maxLength != null) &&
        type != 'text' &&
        type != 'long_text') {
      throw const ContractError(
        'INVALID_FIELD',
        'Text length limits require a text or long text field',
      );
    }
    if (minLength != null && maxLength != null && minLength > maxLength) {
      throw const ContractError(
        'INVALID_FIELD',
        'minLength must not exceed maxLength',
      );
    }
    final minValue = json['minValue'];
    final maxValue = json['maxValue'];
    for (final entry in {'minValue': minValue, 'maxValue': maxValue}.entries) {
      final bound = entry.value;
      if (bound != null && (bound is! num || !bound.isFinite)) {
        throw ContractError('INVALID_FIELD', 'Invalid ${entry.key}');
      }
      if (bound != null && type != 'integer' && type != 'decimal') {
        throw ContractError(
          'INVALID_FIELD',
          'Numeric bounds require an integer or decimal field',
        );
      }
      if (bound != null && type == 'integer' && bound is! int) {
        throw ContractError(
          'INVALID_FIELD',
          '${entry.key} must be a whole number for integer fields',
        );
      }
    }
    if (minValue != null && maxValue != null && minValue > maxValue) {
      throw const ContractError(
        'INVALID_FIELD',
        'minValue must not exceed maxValue',
      );
    }
    final precision = json['precision'];
    if (precision != null &&
        (precision is! int ||
            precision < 0 ||
            precision > 9 ||
            type != 'decimal')) {
      throw const ContractError(
        'INVALID_FIELD',
        'Precision must be between zero and nine and only applies to decimal fields',
      );
    }
    final rawPattern = json['pattern'];
    String? pattern;
    SafeTextPattern? compiledPattern;
    if (json.containsKey('pattern')) {
      if (rawPattern is! String || (type != 'text' && type != 'long_text')) {
        throw const ContractError(
          'INVALID_FIELD',
          'Pattern validation requires a text field and a supported pattern.',
        );
      }
      try {
        compiledPattern = SafeTextPattern.parse(rawPattern);
      } on FormatException {
        throw const ContractError(
          'INVALID_FIELD',
          'Pattern validation syntax is malformed, unsupported, or oversized.',
        );
      }
      pattern = rawPattern;
    }
    final rawDefault = json['default'];
    Object? defaultValue;
    String? defaultContext;
    if (json.containsKey('default')) {
      if (rawDefault is Map) {
        if (rawDefault.length != 1 ||
            !rawDefault.containsKey('context') ||
            rawDefault['context'] != currentDateDefaultContext ||
            type != 'date') {
          throw const ContractError('INVALID_FIELD', 'Invalid field default');
        }
        defaultContext = currentDateDefaultContext;
      } else {
        if (rawDefault == null ||
            rawDefault is List ||
            (rawDefault is num && !rawDefault.isFinite)) {
          throw const ContractError('INVALID_FIELD', 'Invalid field default');
        }
        defaultValue = rawDefault;
      }
    }
    if ((defaultValue != null || defaultContext != null) &&
        (type == 'table' || type == 'reference')) {
      throw const ContractError(
        'INVALID_FIELD',
        'Defaults are not supported for table or reference fields',
      );
    }
    final readOnly = json['readOnly'] ?? false;
    if (readOnly is! bool) {
      throw const ContractError('INVALID_FIELD', 'Invalid readOnly value');
    }
    final description = json['description'];
    final descriptionKey = json['descriptionKey'];
    if (description != null &&
        (description is! String ||
            description.trim().isEmpty ||
            description.length > 500)) {
      throw const ContractError('INVALID_FIELD', 'Invalid field description');
    }
    if ((description == null) != (descriptionKey == null) ||
        (descriptionKey != null &&
            (descriptionKey is! String ||
                !_messageKey.hasMatch(descriptionKey)))) {
      throw const ContractError(
        'INVALID_FIELD',
        'Field description and namespaced descriptionKey must be provided together',
      );
    }
    final options = json['enumValues'] == null
        ? <String>[]
        : strings(requireList(json, 'enumValues'), 'enumValues');
    final enumLabels = <String, String>{};
    final enumLabelKeys = <String, String>{};
    final referenceTo = optionalString(json, 'referenceTo');
    final referenceModuleId = optionalString(json, 'referenceModuleId');
    if (type == 'enum') {
      if (options.isEmpty)
        throw const ContractError('INVALID_FIELD', 'Enum needs options');
      final labels = requireMap(json['enumLabels'], 'enumLabels');
      if (labels.keys.toSet().difference(options.toSet()).isNotEmpty ||
          options.toSet().difference(labels.keys.toSet()).isNotEmpty) {
        throw const ContractError(
          'INVALID_FIELD',
          'Enum labels must match options',
        );
      }
      for (final label in labels.values) {
        final item = requireMap(label, 'enumLabels[]');
        requireString(item, 'label');
        requireString(item, 'labelKey');
      }
      for (final entry in labels.entries) {
        final item = requireMap(entry.value, 'enumLabels[]');
        enumLabels[entry.key] = requireString(item, 'label');
        final key = requireString(item, 'labelKey');
        if (!_messageKey.hasMatch(key)) {
          throw const ContractError(
            'INVALID_FIELD',
            'Enum label keys must be namespaced message keys',
          );
        }
        enumLabelKeys[entry.key] = key;
      }
    }
    if (type == 'reference' && (referenceTo == null || referenceTo.isEmpty)) {
      throw const ContractError(
        'INVALID_FIELD',
        'Reference requires referenceTo',
      );
    }
    if (referenceModuleId != null &&
        (type != 'reference' ||
            childField ||
            !isValidModuleId(referenceModuleId) ||
            isReservedModuleId(referenceModuleId) ||
            referenceModuleId.length > 128)) {
      throw const ContractError(
        'INVALID_FIELD',
        'A reference module is valid only on a top-level scalar reference field.',
      );
    }
    if (type == 'reference' &&
        (referenceTo == null ||
            !_docTypeIdentifier.hasMatch(referenceTo) ||
            referenceTo.length > 80)) {
      throw const ContractError(
        'INVALID_FIELD',
        'Reference target DocType is invalid.',
      );
    }
    final labelKey = requireString(json, 'labelKey');
    if (!_messageKey.hasMatch(labelKey)) {
      throw const ContractError(
        'INVALID_FIELD',
        'Field labelKey must be a namespaced message key',
      );
    }
    final readPermission = optionalString(json, 'readPermission');
    final writePermission = optionalString(json, 'writePermission');
    if (childField &&
        ((readOnly && json['calculation'] == null) ||
            readPermission != null ||
            writePermission != null)) {
      throw const ContractError(
        'INVALID_CHILD_DOCTYPE',
        'Child fields inherit parent table permissions and cannot be read-only.',
      );
    }
    final childDocType = json['childDocType'] == null
        ? null
        : ChildDocTypeDefinition.fromJson(
            requireMap(json['childDocType'], 'childDocType'),
          );
    final calculation = json['calculation'] == null
        ? null
        : FieldCalculationDefinition.fromJson(
            requireMap(json['calculation'], 'calculation'),
          );
    if (childDocType != null && type != 'table') {
      throw const ContractError(
        'INVALID_CHILD_DOCTYPE',
        'A child DocType may only be declared on a table field.',
      );
    }
    if (calculation != null &&
        (!{'integer', 'decimal'}.contains(type) ||
            (type == 'decimal' && precision == null) ||
            rawDefault != null ||
            (calculation.type == 'expression' && !readOnly))) {
      throw const ContractError(
        'INVALID_CALCULATION',
        'Calculated fields require decimal precision and cannot declare defaults.',
      );
    }
    for (final entry in {
      'readPermission': readPermission,
      'writePermission': writePermission,
    }.entries) {
      final permission = entry.value;
      if (permission != null && !_messageKey.hasMatch(permission)) {
        throw ContractError(
          'INVALID_FIELD',
          '${entry.key} must be a namespaced permission key',
        );
      }
    }
    final field = FieldDefinition(
      name: name,
      type: type,
      required: requireBool(json, 'required'),
      label: requireString(json, 'label'),
      labelKey: labelKey,
      readPermission: readPermission,
      writePermission: writePermission,
      minLength: minLength as int?,
      maxLength: maxLength as int?,
      minValue: minValue as num?,
      maxValue: maxValue as num?,
      precision: precision as int?,
      pattern: pattern,
      compiledPattern: compiledPattern,
      defaultValue: defaultValue,
      defaultContext: defaultContext,
      readOnly: readOnly,
      description: description as String?,
      descriptionKey: descriptionKey as String?,
      enumValues: List.unmodifiable(options),
      enumLabels: Map.unmodifiable(enumLabels),
      enumLabelKeys: Map.unmodifiable(enumLabelKeys),
      referenceTo: referenceTo,
      referenceModuleId: referenceModuleId,
      childDocType: childDocType,
      calculation: calculation,
    );
    if (defaultValue != null && field.validate(defaultValue) != null) {
      throw const ContractError(
        'INVALID_FIELD',
        'The field default does not satisfy its declared type and constraints',
      );
    }
    return field;
  }

  String? validate(Object? value) {
    if (value == null) return required ? 'REQUIRED' : null;
    switch (type) {
      case 'text':
      case 'long_text':
      case 'reference':
        if (value is! String || (required && value.trim().isEmpty))
          return 'INVALID_TEXT';
        if ((type == 'text' || type == 'long_text') &&
            value.isNotEmpty &&
            minLength != null &&
            value.runes.length < minLength!) {
          return 'TOO_SHORT';
        }
        if (maxLength != null && value.runes.length > maxLength!)
          return 'TOO_LONG';
        if (_compiledPattern != null && value.isNotEmpty) {
          if (value.runes.length > SafeTextPattern.maxInputScalars) {
            return 'PATTERN_INPUT_TOO_LONG';
          }
          if (!_compiledPattern.matches(value)) return 'PATTERN_MISMATCH';
        }
        return null;
      case 'table':
        if (value is! List ||
            value.length > maxRowsPerTableField ||
            (required && value.isEmpty)) {
          return 'INVALID_TABLE';
        }
        for (final row in value) {
          if (row is! Map ||
              row.isEmpty ||
              row.keys.any((key) => key is! String) ||
              row.values.any(
                (cell) =>
                    cell is Map ||
                    cell is List ||
                    (cell is num && !cell.isFinite) ||
                    (cell != null &&
                        cell is! String &&
                        cell is! bool &&
                        cell is! num),
              )) {
            return 'INVALID_TABLE';
          }
          final child = childDocType;
          if (child == null && row.containsKey(childRowIdentityKey)) {
            return 'INVALID_TABLE';
          }
          if (child != null) {
            final childValues = Map<String, dynamic>.from(row);
            final rowIdentity = childValues.remove(childRowIdentityKey);
            if (rowIdentity != null &&
                (rowIdentity is! String ||
                    rowIdentity.isEmpty ||
                    rowIdentity.length > 64)) {
              return 'INVALID_TABLE';
            }
            if (childValues.keys
                .toSet()
                .difference(child.fieldNames)
                .isNotEmpty) {
              return 'INVALID_TABLE';
            }
            for (final childField in child.fields) {
              final childValue = childValues.containsKey(childField.name)
                  ? childValues[childField.name]
                  : childField.defaultValue;
              if (childField.validate(childValue) != null) {
                return 'INVALID_TABLE';
              }
            }
          }
        }
        return null;
      case 'enum':
        return value is String && enumValues.contains(value)
            ? null
            : 'INVALID_ENUM';
      case 'integer':
        if (value is! int) return 'INVALID_INTEGER';
        return _validateNumberBounds(value);
      case 'decimal':
        // A declared scale bounds ordinary form values. Governed financial
        // postings still require an exact decimal representation, not doubles.
        if (value is! num || !value.isFinite) return 'INVALID_DECIMAL';
        if (precision != null &&
            !_hasAtMostFractionalDigits(value, precision!)) {
          return 'INVALID_PRECISION';
        }
        return _validateNumberBounds(value);
      case 'currency':
        if (value is! Map) return 'INVALID_CURRENCY';
        try {
          MoneyAmount.fromJson(value);
          return null;
        } on ContractError {
          return 'INVALID_CURRENCY';
        }
      case 'boolean':
        return value is bool ? null : 'INVALID_BOOLEAN';
      case 'date':
        if (value is! String || !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value))
          return 'INVALID_DATE';
        final date = DateTime.tryParse(value);
        return date != null && date.toIso8601String().startsWith(value)
            ? null
            : 'INVALID_DATE';
      case 'datetime':
        if (value is! String || !RegExp(r'(Z|[+-]\d\d:\d\d)$').hasMatch(value))
          return 'INVALID_DATETIME';
        return DateTime.tryParse(value) != null ? null : 'INVALID_DATETIME';
    }
    return 'UNSUPPORTED_FIELD_TYPE';
  }

  String? _validateNumberBounds(num value) {
    if (minValue != null && value < minValue!) return 'BELOW_MINIMUM';
    if (maxValue != null && value > maxValue!) return 'ABOVE_MAXIMUM';
    return null;
  }

  bool _hasAtMostFractionalDigits(num value, int allowed) {
    final parts = value.abs().toString().toLowerCase().split('e');
    final mantissa = parts.first;
    final exponent = parts.length == 2 ? int.tryParse(parts.last) ?? 0 : 0;
    final fraction = mantissa.split('.').skip(1).firstOrNull ?? '';
    final significantFraction = fraction.replaceFirst(RegExp(r'0+$'), '');
    final decimalPlaces = significantFraction.length - exponent;
    return decimalPlaces <= allowed;
  }
}

class ChildDocTypeDefinition {
  const ChildDocTypeDefinition({
    required this.name,
    required this.label,
    required this.labelKey,
    required this.fields,
  });

  final String name;
  final String label;
  final String labelKey;
  final List<FieldDefinition> fields;

  Set<String> get fieldNames => fields.map((field) => field.name).toSet();

  factory ChildDocTypeDefinition.fromJson(Map<String, dynamic> json) {
    final name = requireString(json, 'name');
    final label = requireString(json, 'label');
    final labelKey = requireString(json, 'labelKey');
    if (!_docTypeIdentifier.hasMatch(name) ||
        name.length > 80 ||
        label.trim().isEmpty ||
        label.length > 120 ||
        !_messageKey.hasMatch(labelKey)) {
      throw const ContractError(
        'INVALID_CHILD_DOCTYPE',
        'Child DocType identity and label must be valid.',
      );
    }
    final rawFields = requireList(json, 'fields');
    if (rawFields.isEmpty || rawFields.length > 50) {
      throw const ContractError(
        'INVALID_CHILD_DOCTYPE',
        'A child DocType must define between 1 and 50 fields.',
      );
    }
    final fields = rawFields
        .map(
          (raw) => FieldDefinition.fromJson(
            requireMap(raw, 'childDocType.fields[]'),
            childField: true,
          ),
        )
        .toList(growable: false);
    if (fields.map((field) => field.name).toSet().length != fields.length) {
      throw const ContractError(
        'INVALID_CHILD_DOCTYPE',
        'Child DocType field names must be unique.',
      );
    }
    _validateChildCalculations(fields);
    return ChildDocTypeDefinition(
      name: name,
      label: label,
      labelKey: labelKey,
      fields: List.unmodifiable(fields),
    );
  }
}

/// A data-only calculation declaration. Legacy shapes retain their historical
/// cross-consumer meaning; expression v1 is Core/local and must be rejected by
/// consumers that do not implement its versioned contract.
class FieldCalculationDefinition {
  const FieldCalculationDefinition._({
    required this.type,
    this.leftField,
    this.rightField,
    this.rowsField,
    this.valueField,
    this.version,
    this.expression,
    this.rounding,
  });

  final String type;
  final String? leftField;
  final String? rightField;
  final String? rowsField;
  final String? valueField;
  final int? version;
  final CalculationExpression? expression;
  final String? rounding;

  factory FieldCalculationDefinition.fromJson(Map<String, dynamic> json) {
    if (json['type'] is! String) {
      throw const ContractError(
        'INVALID_CALCULATION',
        'Calculation type is missing or invalid.',
      );
    }
    final type = json['type'] as String;
    final allowed = switch (type) {
      'multiply' => const {'type', 'leftField', 'rightField'},
      'sum' => const {'type', 'rowsField', 'valueField'},
      'expression' => const {'type', 'version', 'expression', 'rounding'},
      _ => const <String>{},
    };
    if (allowed.isEmpty ||
        json.keys.toSet().difference(allowed).isNotEmpty ||
        allowed.difference(json.keys.toSet()).isNotEmpty) {
      throw const ContractError(
        'INVALID_CALCULATION',
        'Calculation declarations must use a supported bounded shape.',
      );
    }
    if (type == 'expression') {
      if (json['version'] is! int ||
          json['version'] != 1 ||
          json['rounding'] is! String ||
          !{'reject', 'halfAwayFromZero'}.contains(json['rounding'])) {
        throw const ContractError(
          'INVALID_CALCULATION',
          'Expression calculations require version 1 and an explicit supported rounding mode.',
        );
      }
      return FieldCalculationDefinition._(
        type: type,
        version: 1,
        expression: CalculationExpression.fromJson(json['expression']),
        rounding: json['rounding'] as String,
      );
    }
    final leftField = optionalString(json, 'leftField');
    final rightField = optionalString(json, 'rightField');
    final rowsField = optionalString(json, 'rowsField');
    final valueField = optionalString(json, 'valueField');
    if (type == 'multiply' &&
            (leftField == null ||
                !_docFieldIdentifier.hasMatch(leftField) ||
                rightField == null ||
                !_docFieldIdentifier.hasMatch(rightField)) ||
        type == 'sum' &&
            (rowsField == null ||
                !_docFieldIdentifier.hasMatch(rowsField) ||
                valueField == null ||
                !_docFieldIdentifier.hasMatch(valueField))) {
      throw const ContractError(
        'INVALID_CALCULATION',
        'Calculation field bindings are invalid.',
      );
    }
    return FieldCalculationDefinition._(
      type: type,
      leftField: leftField,
      rightField: rightField,
      rowsField: rowsField,
      valueField: valueField,
    );
  }

  Map<String, dynamic> toJson() => switch (type) {
        'multiply' => {
            'type': 'multiply',
            'leftField': leftField,
            'rightField': rightField,
          },
        'sum' => {
            'type': 'sum',
            'rowsField': rowsField,
            'valueField': valueField
          },
        'expression' => {
            'type': 'expression',
            'version': version,
            'expression': expression!.toJson(),
            'rounding': rounding,
          },
        _ => throw const ContractError(
            'INVALID_CALCULATION',
            'Unsupported calculation.',
          ),
      };
}

class _CalculationBudget {
  var _used = 0;
  void visit() {
    if (++_used > 2000000) {
      throw const ContractError(
        'INVALID_CALCULATION',
        'Calculation work exceeds the 2,000,000 node/row-visit per-record bound.',
      );
    }
  }
}

/// Parsed bounded data-only expression node. Construction is only available
/// through the strict JSON parser so evaluation cannot receive arbitrary code.
class CalculationExpression {
  const CalculationExpression._(
    this.op, {
    this.value,
    this.name,
    this.left,
    this.right,
    this.values = const [],
    this.condition,
    this.thenExpression,
    this.elseExpression,
    this.rowsField,
    this.childValue,
  });

  static const _binary = {
    'add',
    'subtract',
    'multiply',
    'divide',
    'equal',
    'notEqual',
    'lessThan',
    'lessThanOrEqual',
    'greaterThan',
    'greaterThanOrEqual',
  };
  final String op;
  final String? value;
  final String? name;
  final CalculationExpression? left;
  final CalculationExpression? right;
  final List<CalculationExpression> values;
  final CalculationExpression? condition;
  final CalculationExpression? thenExpression;
  final CalculationExpression? elseExpression;
  final String? rowsField;
  final CalculationExpression? childValue;

  factory CalculationExpression.fromJson(Object? raw) {
    var nodes = 0;
    CalculationExpression parse(Object? value, int depth) {
      if (depth > 8 ||
          ++nodes > 64 ||
          value is! Map ||
          value.keys.any((key) => key is! String)) {
        throw const ContractError(
          'INVALID_CALCULATION',
          'Expression shape exceeds its node or depth bound.',
        );
      }
      final map = Map<String, dynamic>.from(value);
      final op = requireString(map, 'op');
      void exactKeys(Set<String> expected) {
        if (map.keys.toSet().difference(expected).isNotEmpty ||
            expected.difference(map.keys.toSet()).isNotEmpty) {
          throw const ContractError(
            'INVALID_CALCULATION',
            'Expression node has unsupported or missing keys.',
          );
        }
      }

      CalculationExpression child(String key) => parse(map[key], depth + 1);
      if (op == 'literal') {
        exactKeys(const {'op', 'value'});
        final literal = requireString(map, 'value');
        try {
          ExactRational.fromLiteral(literal);
        } on FormatException catch (error) {
          throw ContractError('INVALID_CALCULATION', error.message);
        }
        return CalculationExpression._(op, value: literal);
      }
      if (op == 'field') {
        exactKeys(const {'op', 'name'});
        final name = requireString(map, 'name');
        if (!_docFieldIdentifier.hasMatch(name)) {
          throw const ContractError(
            'INVALID_CALCULATION',
            'Expression field binding is invalid.',
          );
        }
        return CalculationExpression._(op, name: name);
      }
      if (_binary.contains(op)) {
        exactKeys(const {'op', 'left', 'right'});
        return CalculationExpression._(
          op,
          left: child('left'),
          right: child('right'),
        );
      }
      if (op == 'and' || op == 'or') {
        exactKeys(const {'op', 'values'});
        final rawValues = requireList(map, 'values');
        if (rawValues.length < 2 || rawValues.length > 16) {
          throw const ContractError(
            'INVALID_CALCULATION',
            'Boolean expressions require 2 to 16 operands.',
          );
        }
        return CalculationExpression._(
          op,
          values: List.unmodifiable(
            rawValues.map((item) => parse(item, depth + 1)),
          ),
        );
      }
      if (op == 'not') {
        exactKeys(const {'op', 'value'});
        return CalculationExpression._(op, left: child('value'));
      }
      if (op == 'if') {
        exactKeys(const {'op', 'condition', 'then', 'else'});
        return CalculationExpression._(
          op,
          condition: child('condition'),
          thenExpression: child('then'),
          elseExpression: child('else'),
        );
      }
      if (op == 'sum') {
        exactKeys(const {'op', 'rowsField', 'value'});
        final rowsField = requireString(map, 'rowsField');
        if (!_docFieldIdentifier.hasMatch(rowsField)) {
          throw const ContractError(
            'INVALID_CALCULATION',
            'Aggregate table binding is invalid.',
          );
        }
        return CalculationExpression._(
          op,
          rowsField: rowsField,
          childValue: child('value'),
        );
      }
      throw const ContractError(
        'INVALID_CALCULATION',
        'Expression operation is unsupported.',
      );
    }

    try {
      return parse(raw, 1);
    } on ContractError catch (error) {
      if (error.code == 'INVALID_CALCULATION') rethrow;
      throw ContractError('INVALID_CALCULATION', error.details);
    } catch (_) {
      throw const ContractError(
        'INVALID_CALCULATION',
        'Expression metadata is malformed.',
      );
    }
  }

  Map<String, dynamic> toJson() => switch (op) {
        'literal' => {'op': op, 'value': value},
        'field' => {'op': op, 'name': name},
        'add' ||
        'subtract' ||
        'multiply' ||
        'divide' ||
        'equal' ||
        'notEqual' ||
        'lessThan' ||
        'lessThanOrEqual' ||
        'greaterThan' ||
        'greaterThanOrEqual' =>
          {
            'op': op,
            'left': left!.toJson(),
            'right': right!.toJson(),
          },
        'and' || 'or' => {
            'op': op,
            'values':
                values.map((item) => item.toJson()).toList(growable: false),
          },
        'not' => {'op': op, 'value': left!.toJson()},
        'if' => {
            'op': op,
            'condition': condition!.toJson(),
            'then': thenExpression!.toJson(),
            'else': elseExpression!.toJson(),
          },
        'sum' => {
            'op': op,
            'rowsField': rowsField,
            'value': childValue!.toJson()
          },
        _ => throw const ContractError(
            'INVALID_CALCULATION',
            'Unsupported expression operation.',
          ),
      };
}

class DocTypeReferenceValue {
  const DocTypeReferenceValue({
    required this.fieldPath,
    required this.targetDocType,
    required this.recordId,
    this.targetModuleId,
  });

  final String fieldPath;
  final String targetDocType;
  final String recordId;
  final String? targetModuleId;
}

/// A target-owned, declarative local operation contract. This is separate
/// from [BusinessOperationDefinition], which remains Host-authoritative.
class SharedOperationDefinition {
  const SharedOperationDefinition({
    required this.id,
    required this.version,
    required this.kind,
    required this.fields,
  });

  static final _idPattern = RegExp(r'^[a-z][a-z0-9]*(?:[._-][a-z0-9]+)*$');

  final String id;
  final int version;
  final String kind;
  final List<String> fields;

  factory SharedOperationDefinition.fromJson(Map<String, dynamic> json) {
    final kind = requireString(json, 'kind');
    final keys = kind == 'record.lookup'
        ? const {'id', 'version', 'kind'}
        : kind == 'record.updateFields'
            ? const {'id', 'version', 'kind', 'fields'}
            : const <String>{};
    final id = requireString(json, 'id');
    final version = requireInt(json, 'version', min: 1);
    if (keys.isEmpty ||
        json.keys.toSet().difference(keys).isNotEmpty ||
        keys.difference(json.keys.toSet()).isNotEmpty ||
        !_idPattern.hasMatch(id) ||
        id.length > 128 ||
        version > 255) {
      throw const ContractError(
        'INVALID_SHARED_OPERATION',
        'Shared operation metadata is invalid.',
      );
    }
    final fields = kind == 'record.lookup'
        ? const <String>[]
        : strings(requireList(json, 'fields'), 'sharedOperations.fields');
    if (kind == 'record.updateFields' &&
        (fields.isEmpty || fields.length > 32)) {
      throw const ContractError(
        'INVALID_SHARED_OPERATION',
        'Shared operation metadata is invalid.',
      );
    }
    return SharedOperationDefinition(
      id: id,
      version: version,
      kind: kind,
      fields: List.unmodifiable(fields),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'version': version,
        'kind': kind,
        if (kind == 'record.updateFields') 'fields': fields,
      };
}

final RegExp _messageKey = RegExp(r'^[a-z][a-z0-9_]*(\.[a-z][a-z0-9_]*){2,}$');

/// A bounded, non-executable local UI action binding.
///
/// The action declares only an approved operation kind, placement and local
/// DocType target. Runtime authorization and dispatch remain native-owned.
class LocalUiActionDefinition {
  const LocalUiActionDefinition({
    required this.id,
    required this.labelKey,
    required this.placement,
    required this.kind,
    required this.targetDocType,
  });

  static const int maxActions = 16;
  static final _idPattern = RegExp(r'^[A-Za-z][A-Za-z0-9_-]{0,63}$');
  static final _targetPattern = RegExp(r'^[A-Z][A-Za-z0-9_]{0,79}$');

  final String id;
  final String labelKey;
  final String placement;
  final String kind;
  final String targetDocType;

  factory LocalUiActionDefinition.fromJson(Map<String, dynamic> json) {
    const exactKeys = {'id', 'labelKey', 'placement', 'kind', 'targetDocType'};
    final id = requireString(json, 'id');
    final labelKey = requireString(json, 'labelKey');
    final placement = requireString(json, 'placement');
    final kind = requireString(json, 'kind');
    final targetDocType = requireString(json, 'targetDocType');
    final allowedKinds = switch (placement) {
      'listToolbar' => const {'openList', 'createRecord'},
      'listRow' => const {'openRecord', 'editRecord', 'deleteRecord'},
      'recordDetails' => const {'openList', 'editRecord', 'deleteRecord'},
      _ => const <String>{},
    };
    if (json.keys.toSet().difference(exactKeys).isNotEmpty ||
        exactKeys.difference(json.keys.toSet()).isNotEmpty ||
        !_idPattern.hasMatch(id) ||
        labelKey.length > 512 ||
        !_messageKey.hasMatch(labelKey) ||
        !allowedKinds.contains(kind) ||
        !_targetPattern.hasMatch(targetDocType)) {
      throw const ContractError(
        'INVALID_DOCTYPE',
        'ui.actions contains an invalid local action.',
      );
    }
    return LocalUiActionDefinition(
      id: id,
      labelKey: labelKey,
      placement: placement,
      kind: kind,
      targetDocType: targetDocType,
    );
  }

  static List<LocalUiActionDefinition> parse(Object? raw) {
    if (raw == null) return const [];
    if (raw is! Map || raw.keys.any((key) => key is! String)) {
      throw const ContractError('INVALID_DOCTYPE', 'ui.actions is invalid.');
    }
    final wrapper = Map<String, dynamic>.from(raw);
    if (wrapper.keys.toSet().difference(const {
          'version',
          'items',
        }).isNotEmpty ||
        wrapper.keys.toSet().length != 2 ||
        wrapper['version'] != 1 ||
        wrapper['version'] is! int ||
        wrapper['items'] is! List ||
        (wrapper['items'] as List).length > maxActions) {
      throw const ContractError('INVALID_DOCTYPE', 'ui.actions is invalid.');
    }
    final actions = (wrapper['items'] as List)
        .map(
          (item) => LocalUiActionDefinition.fromJson(
            requireMap(item, 'ui.actions.items[]'),
          ),
        )
        .toList(growable: false);
    if (actions.map((item) => item.id).toSet().length != actions.length) {
      throw const ContractError(
        'INVALID_DOCTYPE',
        'ui.actions identifiers must be unique.',
      );
    }
    return List.unmodifiable(actions);
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'labelKey': labelKey,
        'placement': placement,
        'kind': kind,
        'targetDocType': targetDocType,
      };
}

/// A bounded versioned tree for a native declarative local page.
///
/// Nodes contain only identifiers, bounded literal labels, allowlisted
/// component configuration, and DocType bindings. They never carry code,
/// selectors, styles, SQL, or executable callbacks.
class PageLayoutDefinition {
  const PageLayoutDefinition({required this.version, required this.root});

  static const int currentVersion = 2;
  static const int maxDepth = 8;
  static const int maxNodes = 100;
  static const int maxTextLength = 1000;
  static const int maxTableColumns = 16;

  final int version;
  final PageLayoutNode root;

  factory PageLayoutDefinition.fromJson(
    Object? raw, {
    required List<LocalUiActionDefinition> actions,
  }) {
    final json = requireMap(raw, 'ui.pageLayout');
    const keys = {'version', 'root'};
    if (json.keys.toSet().difference(keys).isNotEmpty ||
        keys.difference(json.keys.toSet()).isNotEmpty ||
        !const {1, currentVersion}.contains(json['version']) ||
        json['version'] is! int) {
      throw const ContractError(
        'INVALID_DOCTYPE',
        'ui.pageLayout must use the supported versioned shape.',
      );
    }
    final version = json['version'] as int;
    var count = 0;
    final ids = <String>{};
    final root = PageLayoutNode.fromJson(
      json['root'],
      layoutVersion: version,
      depth: 1,
      countNode: () {
        count++;
        if (count > maxNodes) {
          throw const ContractError(
            'INVALID_DOCTYPE',
            'ui.pageLayout exceeds its component count bound.',
          );
        }
      },
      ids: ids,
    );
    if (root.type != 'container' || root.id != 'root' || count > maxNodes) {
      throw const ContractError(
        'INVALID_DOCTYPE',
        'ui.pageLayout root must be the root container and stay within bounds.',
      );
    }
    final actionIds = actions.map((action) => action.id).toSet();
    if (_pageLayoutActionIds(root).any((id) => !actionIds.contains(id))) {
      throw const ContractError(
        'INVALID_DOCTYPE',
        'ui.pageLayout references an undeclared local UI action.',
      );
    }
    return PageLayoutDefinition(version: version, root: root);
  }

  Map<String, dynamic> toJson() => {'version': version, 'root': root.toJson()};
}

class PageLayoutNode {
  const PageLayoutNode({
    required this.id,
    required this.type,
    this.direction,
    this.children = const [],
    this.binding,
    this.value,
    this.actionId,
    this.title,
    this.columns = const [],
    this.metricField,
    this.metricAggregation,
    this.width,
    this.alignment,
    this.iconId,
  });

  static final _idPattern = RegExp(r'^[A-Za-z][A-Za-z0-9_-]{0,63}$');
  static final _fieldPattern = RegExp(r'^[a-z][A-Za-z0-9_]{0,79}$');

  final String id;
  final String type;
  final String? direction;
  final List<PageLayoutNode> children;
  final PageLayoutBinding? binding;
  final String? value;
  final String? actionId;
  final String? title;
  final List<String> columns;
  final String? metricField;
  final String? metricAggregation;
  final String? width;
  final String? alignment;
  final String? iconId;

  factory PageLayoutNode.fromJson(
    Object? raw, {
    int layoutVersion = 1,
    required int depth,
    required void Function() countNode,
    required Set<String> ids,
  }) {
    final json = requireMap(raw, 'ui.pageLayout.node');
    final id = requireString(json, 'id');
    final type = requireString(json, 'type');
    if (depth > PageLayoutDefinition.maxDepth ||
        !_idPattern.hasMatch(id) ||
        !ids.add(id)) {
      throw const ContractError(
        'INVALID_DOCTYPE',
        'ui.pageLayout nodes must have unique IDs within the depth bound.',
      );
    }
    countNode();
    if (type == 'container') {
      const keys = {'id', 'type', 'direction', 'children'};
      final direction = requireString(json, 'direction');
      final rawChildren = requireList(json, 'children');
      if (json.keys.toSet().difference(keys).isNotEmpty ||
          keys.difference(json.keys.toSet()).isNotEmpty ||
          !const {'row', 'column'}.contains(direction)) {
        throw const ContractError(
          'INVALID_DOCTYPE',
          'Page layout containers require a direction and ordered children.',
        );
      }
      final children = rawChildren
          .map(
            (child) => PageLayoutNode.fromJson(
              child,
              layoutVersion: layoutVersion,
              depth: depth + 1,
              countNode: countNode,
              ids: ids,
            ),
          )
          .toList(growable: false);
      if (children.isEmpty) {
        throw const ContractError(
          'INVALID_DOCTYPE',
          'Page layout containers must contain at least one node.',
        );
      }
      return PageLayoutNode(
        id: id,
        type: type,
        direction: direction,
        children: List.unmodifiable(children),
      );
    }

    if (type == 'section') {
      const keys = {'id', 'type', 'title', 'direction', 'children'};
      final title = requireString(json, 'title');
      final direction = requireString(json, 'direction');
      final rawChildren = requireList(json, 'children');
      if (json.keys.toSet().difference(keys).isNotEmpty ||
          keys.difference(json.keys.toSet()).isNotEmpty ||
          title.trim().isEmpty ||
          title.length > PageLayoutDefinition.maxTextLength ||
          !const {'row', 'column'}.contains(direction)) {
        throw const ContractError(
          'INVALID_DOCTYPE',
          'Page layout sections require a bounded title, direction, and children.',
        );
      }
      final children = rawChildren
          .map(
            (child) => PageLayoutNode.fromJson(
              child,
              layoutVersion: layoutVersion,
              depth: depth + 1,
              countNode: countNode,
              ids: ids,
            ),
          )
          .toList(growable: false);
      return PageLayoutNode(
        id: id,
        type: type,
        title: title,
        direction: direction,
        children: List.unmodifiable(children),
      );
    }

    if (type == 'list' || type == 'form') {
      const keys = {'id', 'type', 'binding'};
      if (json.keys.toSet().difference(keys).isNotEmpty ||
          keys.difference(json.keys.toSet()).isNotEmpty) {
        throw const ContractError(
          'INVALID_DOCTYPE',
          'Page layout data components require only an authorized binding.',
        );
      }
      return PageLayoutNode(
        id: id,
        type: type,
        binding: PageLayoutBinding.fromJson(json['binding']),
      );
    }

    if (type == 'table') {
      const keys = {'id', 'type', 'binding', 'columns'};
      final rawColumns = requireList(json, 'columns');
      final columns = rawColumns
          .map((column) => requireString({'column': column}, 'column'))
          .toList(growable: false);
      if (json.keys.toSet().difference(keys).isNotEmpty ||
          keys.difference(json.keys.toSet()).isNotEmpty ||
          columns.isEmpty ||
          columns.length > PageLayoutDefinition.maxTableColumns ||
          columns.any((column) => !_fieldPattern.hasMatch(column)) ||
          columns.toSet().length != columns.length) {
        throw const ContractError(
          'INVALID_DOCTYPE',
          'Page layout tables require a bounded, unique field allowlist and binding.',
        );
      }
      return PageLayoutNode(
        id: id,
        type: type,
        binding: PageLayoutBinding.fromJson(json['binding']),
        columns: List.unmodifiable(columns),
      );
    }

    if (type == 'metric') {
      const requiredKeys = {'id', 'type', 'binding', 'aggregation'};
      const allowedKeys = {'id', 'type', 'binding', 'aggregation', 'field'};
      final aggregation = requireString(json, 'aggregation');
      final rawField = json['field'];
      final field =
          rawField == null ? null : requireString({'field': rawField}, 'field');
      const aggregations = {'count', 'sum', 'average', 'minimum', 'maximum'};
      if (json.keys.toSet().difference(allowedKeys).isNotEmpty ||
          requiredKeys.difference(json.keys.toSet()).isNotEmpty ||
          !aggregations.contains(aggregation) ||
          (aggregation == 'count' && json.containsKey('field')) ||
          (aggregation != 'count' &&
              (field == null || !_fieldPattern.hasMatch(field)))) {
        throw const ContractError(
          'INVALID_DOCTYPE',
          'Page layout metrics require an allowlisted aggregation and compatible field binding.',
        );
      }
      return PageLayoutNode(
        id: id,
        type: type,
        binding: PageLayoutBinding.fromJson(json['binding']),
        metricField: field,
        metricAggregation: aggregation,
      );
    }

    if (type == 'text') {
      const keys = {'id', 'type', 'value'};
      final value = requireString(json, 'value');
      if (json.keys.toSet().difference(keys).isNotEmpty ||
          keys.difference(json.keys.toSet()).isNotEmpty ||
          value.length > PageLayoutDefinition.maxTextLength) {
        throw const ContractError(
          'INVALID_DOCTYPE',
          'Page layout text must be a bounded literal.',
        );
      }
      return PageLayoutNode(id: id, type: type, value: value);
    }

    if (type == 'action') {
      const requiredKeys = {'id', 'type', 'actionId'};
      const v2Keys = {'width', 'alignment', 'iconId'};
      final allowedKeys =
          layoutVersion >= 2 ? requiredKeys.union(v2Keys) : requiredKeys;
      final actionId = requireString(json, 'actionId');
      final width = json['width'] == null ? null : requireString(json, 'width');
      final alignment =
          json['alignment'] == null ? null : requireString(json, 'alignment');
      final iconId =
          json['iconId'] == null ? null : requireString(json, 'iconId');
      if (json.keys.toSet().difference(allowedKeys).isNotEmpty ||
          requiredKeys.difference(json.keys.toSet()).isNotEmpty ||
          (layoutVersion == 1 && v2Keys.any(json.containsKey)) ||
          (width != null && !const {'compact', 'full'}.contains(width)) ||
          (alignment != null &&
              !const {'start', 'center', 'end'}.contains(alignment)) ||
          (iconId != null && !pageLayoutActionIconIds.contains(iconId)) ||
          !_idPattern.hasMatch(actionId)) {
        throw const ContractError(
          'INVALID_DOCTYPE',
          'Page layout actions require a stable declared action ID.',
        );
      }
      return PageLayoutNode(
        id: id,
        type: type,
        actionId: actionId,
        width: width,
        alignment: alignment,
        iconId: iconId,
      );
    }

    throw const ContractError(
      'INVALID_DOCTYPE',
      'Page layout contains an unsupported component type.',
    );
  }

  Map<String, dynamic> toJson() => switch (type) {
        'container' => {
            'id': id,
            'type': type,
            'direction': direction,
            'children': children.map((child) => child.toJson()).toList(),
          },
        'list' || 'form' => {
            'id': id,
            'type': type,
            'binding': binding!.toJson()
          },
        'section' => {
            'id': id,
            'type': type,
            'title': title,
            'direction': direction,
            'children': children.map((child) => child.toJson()).toList(),
          },
        'table' => {
            'id': id,
            'type': type,
            'binding': binding!.toJson(),
            'columns': List<String>.of(columns),
          },
        'metric' => {
            'id': id,
            'type': type,
            'binding': binding!.toJson(),
            'aggregation': metricAggregation,
            if (metricField != null) 'field': metricField,
          },
        'text' => {'id': id, 'type': type, 'value': value},
        'action' => {
            'id': id,
            'type': type,
            'actionId': actionId,
            if (width != null && width != 'compact') 'width': width,
            if (alignment != null && alignment != 'start')
              'alignment': alignment,
            if (iconId != null) 'iconId': iconId,
          },
        _ => throw StateError('Unsupported validated page layout node.'),
      };
}

class PageLayoutBinding {
  const PageLayoutBinding({required this.moduleId, required this.docType});

  static final _docTypePattern = RegExp(r'^[A-Z][A-Za-z0-9_]{0,79}$');

  final String moduleId;
  final String docType;

  factory PageLayoutBinding.fromJson(Object? raw) {
    final json = requireMap(raw, 'ui.pageLayout.binding');
    const keys = {'moduleId', 'docType'};
    final moduleId = requireString(json, 'moduleId');
    final docType = requireString(json, 'docType');
    if (json.keys.toSet().difference(keys).isNotEmpty ||
        keys.difference(json.keys.toSet()).isNotEmpty ||
        !isValidModuleId(moduleId) ||
        !_docTypePattern.hasMatch(docType)) {
      throw const ContractError(
        'INVALID_DOCTYPE',
        'Page layout binding must identify a valid installed DocType.',
      );
    }
    return PageLayoutBinding(moduleId: moduleId, docType: docType);
  }

  Map<String, dynamic> toJson() => {'moduleId': moduleId, 'docType': docType};
}

Iterable<String> _pageLayoutActionIds(PageLayoutNode node) sync* {
  if (node.type == 'action') yield node.actionId!;
  for (final child in node.children) {
    yield* _pageLayoutActionIds(child);
  }
}

class CrossFieldValidationRule {
  const CrossFieldValidationRule({
    required this.field,
    required this.operator,
    required this.otherField,
  });

  final String field;
  final String operator;
  final String otherField;

  factory CrossFieldValidationRule.fromJson(Map<String, dynamic> json) {
    const keys = {'field', 'operator', 'otherField'};
    final field = requireString(json, 'field');
    final operator = requireString(json, 'operator');
    final otherField = requireString(json, 'otherField');
    const operators = {
      'equals',
      'notEquals',
      'greaterThan',
      'greaterThanOrEqual',
      'lessThan',
      'lessThanOrEqual',
    };
    if (json.keys.toSet().difference(keys).isNotEmpty ||
        keys.difference(json.keys.toSet()).isNotEmpty ||
        !_docFieldIdentifier.hasMatch(field) ||
        !_docFieldIdentifier.hasMatch(otherField) ||
        field == otherField ||
        !operators.contains(operator)) {
      throw const ContractError(
        'INVALID_VALIDATION_RULE',
        'Cross-field comparison uses an unsupported bounded shape.',
      );
    }
    return CrossFieldValidationRule(
      field: field,
      operator: operator,
      otherField: otherField,
    );
  }

  String get issueCode => 'CROSS_FIELD_FAILURE:$operator:$otherField';

  bool fails(
    Map<String, dynamic> values,
    FieldDefinition target,
    FieldDefinition other,
  ) {
    if (!values.containsKey(field) || !values.containsKey(otherField)) {
      return false;
    }
    final left = values[field];
    final right = values[otherField];
    if (left == null || right == null) return false;
    if (target.validate(left) != null || other.validate(right) != null) {
      return false;
    }
    if (operator == 'equals') {
      return !_equivalent(left, right, target.type);
    }
    if (operator == 'notEquals') {
      return _equivalent(left, right, target.type);
    }
    final comparison = _compare(left, right, target.type);
    return switch (operator) {
      'greaterThan' => comparison <= 0,
      'greaterThanOrEqual' => comparison < 0,
      'lessThan' => comparison >= 0,
      'lessThanOrEqual' => comparison > 0,
      _ => true,
    };
  }

  static bool _equivalent(Object left, Object right, String type) {
    if (type == 'date' || type == 'datetime') {
      return DateTime.parse(
        left as String,
      ).isAtSameMomentAs(DateTime.parse(right as String));
    }
    return left == right;
  }

  static int _compare(Object left, Object right, String type) {
    if (left is num && right is num) return left.compareTo(right);
    if (type == 'date' || type == 'datetime') {
      return DateTime.parse(
        left as String,
      ).compareTo(DateTime.parse(right as String));
    }
    throw const ContractError(
      'INVALID_VALIDATION_RULE',
      'Cross-field values cannot be ordered with this operator.',
    );
  }
}

/// Bounded declarative configuration for a DocType's display number.
/// Standalone SQLite allocates locally; Host-backed drafts retain provisional
/// names and may continue through their separately governed Host effects.
class DocumentNamingSeries {
  static final RegExp _idPattern = RegExp(r'^[a-z][a-z0-9_-]{0,63}$');
  static final RegExp _prefixPattern = RegExp(r'^[A-Z0-9._/-]{0,24}$');
  static final RegExp _dateFormatPattern = RegExp(
    r'^(yyyy|yy)(?:[-/.]MM)?(?:[-/.]dd)?$',
  );

  const DocumentNamingSeries({
    required this.seriesId,
    required this.field,
    required this.prefix,
    required this.padding,
    this.dateFormat,
    this.resetPolicy = 'never',
    this.gapPolicy = 'preserve',
    this.scope = 'doctype',
  });

  final String seriesId;
  final String field;
  final String prefix;
  final int padding;

  /// Optional date suffix format: `yyyy`, `yy-MM`, or `yyyy-MM-dd`.
  final String? dateFormat;

  /// Counter period boundary. Date formatting is independent of resetting.
  final String resetPolicy;

  /// `preserve` keeps deleted values as gaps; `reuse_latest` reuses a safely
  /// deleted last value. Failed allocations always roll back transactionally.
  final String gapPolicy;

  /// Optional record-scope partition below workspace/application/DocType.
  final String scope;

  String provisionalName(String recordId) => 'LOCAL-$recordId';

  String formatNumber(int number, {DateTime? date}) {
    if (number < 1)
      throw RangeError.value(number, 'number', 'Must be positive');
    final timestamp = (date ?? DateTime.now()).toUtc();
    final datePart = dateFormat == null
        ? ''
        : dateFormat!
            .replaceAll('yyyy', timestamp.year.toString().padLeft(4, '0'))
            .replaceAll(
              'yy',
              (timestamp.year % 100).toString().padLeft(2, '0'),
            )
            .replaceAll('MM', timestamp.month.toString().padLeft(2, '0'))
            .replaceAll('dd', timestamp.day.toString().padLeft(2, '0'));
    return '$prefix${datePart.isEmpty ? '' : '$datePart-'}'
        '${number.toString().padLeft(padding, '0')}';
  }

  factory DocumentNamingSeries.fromJson(Map<String, dynamic> json) {
    const requiredKeys = {'seriesId', 'field', 'prefix', 'padding'};
    const keys = {
      'seriesId',
      'field',
      'prefix',
      'padding',
      'dateFormat',
      'resetPolicy',
      'gapPolicy',
      'scope',
    };
    final seriesId = requireString(json, 'seriesId');
    final field = requireString(json, 'field');
    final prefix = requireString(json, 'prefix');
    if (prefix.startsWith('LOCAL-')) {
      throw const ContractError(
        'INVALID_NAMING_SERIES',
        'The LOCAL- prefix is reserved for provisional document names.',
      );
    }
    final padding = requireInt(json, 'padding', min: 1);
    final dateFormat = optionalString(json, 'dateFormat');
    final resetPolicy = optionalString(json, 'resetPolicy') ?? 'never';
    final gapPolicy = optionalString(json, 'gapPolicy') ?? 'preserve';
    final scope = optionalString(json, 'scope') ?? 'doctype';
    if (json.keys.toSet().difference(keys).isNotEmpty ||
        requiredKeys.difference(json.keys.toSet()).isNotEmpty ||
        !_idPattern.hasMatch(seriesId) ||
        !_docFieldIdentifier.hasMatch(field) ||
        !_prefixPattern.hasMatch(prefix) ||
        padding > 12 ||
        (dateFormat != null && !_dateFormatPattern.hasMatch(dateFormat)) ||
        (resetPolicy == 'yearly' && !(dateFormat?.contains('yyyy') ?? false)) ||
        (resetPolicy == 'monthly' &&
            (!(dateFormat?.contains('yyyy') ?? false) ||
                !(dateFormat?.contains('MM') ?? false))) ||
        !const {'never', 'yearly', 'monthly'}.contains(resetPolicy) ||
        !const {'preserve', 'reuse_latest'}.contains(gapPolicy) ||
        !const {
          'doctype',
          'organization',
          'company',
          'branch',
        }.contains(scope)) {
      throw const ContractError(
        'INVALID_NAMING_SERIES',
        'Naming series must use a stable ID, known field name, literal safe prefix, and padding from one to twelve.',
      );
    }
    return DocumentNamingSeries(
      seriesId: seriesId,
      field: field,
      prefix: prefix,
      padding: padding,
      dateFormat: dateFormat,
      resetPolicy: resetPolicy,
      gapPolicy: gapPolicy,
      scope: scope,
    );
  }

  Map<String, dynamic> toJson() => {
        'seriesId': seriesId,
        'field': field,
        'prefix': prefix,
        'padding': padding,
        if (dateFormat != null) 'dateFormat': dateFormat,
        if (resetPolicy != 'never') 'resetPolicy': resetPolicy,
        if (gapPolicy != 'preserve') 'gapPolicy': gapPolicy,
        if (scope != 'doctype') 'scope': scope,
      };
}

class UniqueConstraintDefinition {
  const UniqueConstraintDefinition({
    required this.id,
    required this.fields,
    required this.collation,
    required this.nullsDistinct,
  });

  final String id;
  final List<String> fields;

  /// `binary` or `unicode_ci` (trim + Unicode lowercase).
  final String collation;
  final bool nullsDistinct;

  factory UniqueConstraintDefinition.fromJson(Map<String, dynamic> json) {
    const keys = {'id', 'fields', 'collation', 'nullsDistinct'};
    final id = requireString(json, 'id');
    final fields = strings(requireList(json, 'fields'), 'fields');
    final collation = requireString(json, 'collation');
    final distinct = json['nullsDistinct'];
    if (json.keys.toSet().difference(keys).isNotEmpty ||
        keys.difference(json.keys.toSet()).isNotEmpty ||
        !RegExp(r'^[a-z][a-z0-9_-]{0,63}$').hasMatch(id) ||
        fields.isEmpty ||
        fields.length > 16 ||
        fields.toSet().length != fields.length ||
        !{'binary', 'unicode_ci'}.contains(collation) ||
        distinct != true) {
      throw const ContractError(
        'INVALID_UNIQUE_CONSTRAINT',
        'Unique constraints require a valid ID, one to sixteen distinct fields, supported collation, and NULLS DISTINCT behavior.',
      );
    }
    return UniqueConstraintDefinition(
      id: id,
      fields: List.unmodifiable(fields),
      collation: collation,
      nullsDistinct: true,
    );
  }
}

class HierarchyDefinition {
  const HierarchyDefinition({
    required this.parentField,
    required this.maxDepth,
  });

  final String parentField;
  final int maxDepth;

  factory HierarchyDefinition.fromJson(Map<String, dynamic> json) {
    const keys = {'parentField', 'maxDepth'};
    final parentField = requireString(json, 'parentField');
    final maxDepth = requireInt(json, 'maxDepth', min: 1);
    if (json.keys.toSet().difference(keys).isNotEmpty ||
        keys.difference(json.keys.toSet()).isNotEmpty ||
        !_docFieldIdentifier.hasMatch(parentField) ||
        maxDepth > 32) {
      throw const ContractError(
        'INVALID_HIERARCHY',
        'Hierarchy requires one declared parent reference and a maximum depth from 1 to 32.',
      );
    }
    return HierarchyDefinition(parentField: parentField, maxDepth: maxDepth);
  }

  Map<String, dynamic> toJson() => {
        'parentField': parentField,
        'maxDepth': maxDepth,
      };
}

class FormSectionDefinition {
  const FormSectionDefinition({
    required this.id,
    required this.label,
    required this.labelKey,
    required this.fields,
  });

  final String id;
  final String label;
  final String labelKey;
  final List<String> fields;

  factory FormSectionDefinition.fromJson(Map<String, dynamic> json) {
    const allowed = {'id', 'label', 'labelKey', 'fields'};
    if (json.keys.toSet().difference(allowed).isNotEmpty ||
        allowed.difference(json.keys.toSet()).isNotEmpty) {
      throw const ContractError(
        'INVALID_DOCTYPE',
        'Form sections must use the bounded id, label, labelKey and fields shape.',
      );
    }
    final id = requireString(json, 'id');
    final label = requireString(json, 'label');
    final labelKey = requireString(json, 'labelKey');
    final fields = strings(requireList(json, 'fields'), 'formSections.fields');
    if (!RegExp(r'^[A-Za-z][A-Za-z0-9_-]{0,63}$').hasMatch(id) ||
        label.trim().isEmpty ||
        label.length > 120 ||
        !_messageKey.hasMatch(labelKey) ||
        fields.isEmpty ||
        fields.toSet().length != fields.length) {
      throw const ContractError(
        'INVALID_DOCTYPE',
        'Form sections need a stable ID, label and unique nonempty fields.',
      );
    }
    return FormSectionDefinition(
      id: id,
      label: label,
      labelKey: labelKey,
      fields: List.unmodifiable(fields),
    );
  }
}

/// A bounded, non-executable predicate used by generated local record forms.
/// The JSON grammar is versioned and deliberately closed to prevent stored
/// metadata from becoming executable behavior.
class FormFieldConditionExpression {
  const FormFieldConditionExpression._({
    required this.op,
    this.field,
    this.value,
    this.children = const [],
  });

  final String op;
  final String? field;
  final Object? value;
  final List<FormFieldConditionExpression> children;

  static const int maxDepth = 8;
  static const int maxNodes = 128;

  static List<FormFieldConditionDefinition> parseDefinitions(
    Object? source, {
    required List<FieldDefinition> fields,
    required List<String> formFields,
  }) {
    if (source == null) return const [];
    if (source is! List || source.length > maxNodes) {
      throw const ContractError(
        'INVALID_DOCTYPE',
        'ui.formFieldConditions is invalid.',
      );
    }
    final byName = {for (final field in fields) field.name: field};
    var nodes = 0;
    final definitions = <FormFieldConditionDefinition>[];
    for (final raw in source) {
      if (raw is! Map || raw.keys.any((key) => key is! String)) {
        throw const ContractError(
          'INVALID_DOCTYPE',
          'ui.formFieldConditions is invalid.',
        );
      }
      final map = Map<String, dynamic>.from(raw);
      final target = map['field'];
      const conditionKeys = {'visibleWhen', 'enabledWhen', 'requiredWhen'};
      if (target is! String ||
          !formFields.contains(target) ||
          definitions.any((item) => item.field == target) ||
          map.keys.any(
            (key) => key != 'field' && !conditionKeys.contains(key),
          ) ||
          !conditionKeys.any(map.containsKey)) {
        throw const ContractError(
          'INVALID_DOCTYPE',
          'ui.formFieldConditions is invalid.',
        );
      }
      final targetField = byName[target];
      if (targetField == null ||
          (targetField.required && map.containsKey('visibleWhen'))) {
        throw const ContractError(
          'INVALID_DOCTYPE',
          'ui.formFieldConditions is invalid.',
        );
      }
      FormFieldConditionExpression? parse(String key) {
        if (!map.containsKey(key)) return null;
        return _parseFormFieldConditionNode(
          map[key],
          depth: 1,
          nodes: () => ++nodes,
        );
      }

      final definition = FormFieldConditionDefinition(
        field: target,
        visibleWhen: parse('visibleWhen'),
        enabledWhen: parse('enabledWhen'),
        requiredWhen: parse('requiredWhen'),
      );
      for (final expression in definition.expressions) {
        expression.validateForFields(byName);
      }
      definitions.add(definition);
      if (nodes > maxNodes) {
        throw const ContractError(
          'INVALID_DOCTYPE',
          'ui.formFieldConditions exceeds the supported size.',
        );
      }
    }
    final dependencies = <String, Set<String>>{
      for (final definition in definitions)
        definition.field: definition.expressions
            .expand((expression) => expression.referencedFields)
            .toSet(),
    };
    final visiting = <String>{};
    final visited = <String>{};
    void visit(String name) {
      if (visiting.contains(name)) {
        throw const ContractError(
          'INVALID_DOCTYPE',
          'ui.formFieldConditions contains a dependency cycle.',
        );
      }
      if (!visited.add(name)) return;
      visiting.add(name);
      for (final dependency in dependencies[name] ?? const <String>{}) {
        if (dependency == name) {
          throw const ContractError(
            'INVALID_DOCTYPE',
            'ui.formFieldConditions contains a dependency cycle.',
          );
        }
        if (dependencies.containsKey(dependency)) visit(dependency);
      }
      visiting.remove(name);
    }

    for (final name in dependencies.keys) {
      visit(name);
    }
    return List.unmodifiable(definitions);
  }

  static FormFieldConditionExpression _parseFormFieldConditionNode(
    Object? source, {
    required int depth,
    required int Function() nodes,
  }) {
    if (depth > maxDepth ||
        nodes() > maxNodes ||
        source is! Map ||
        source.keys.any((key) => key is! String)) {
      throw const ContractError(
        'INVALID_DOCTYPE',
        'ui.formFieldConditions contains an invalid condition.',
      );
    }
    final map = Map<String, dynamic>.from(source);
    if (map['version'] != 1 || map['version'] is! int) {
      throw const ContractError(
        'INVALID_DOCTYPE',
        'ui.formFieldConditions contains an unsupported condition version.',
      );
    }
    final op = map['op'];
    if (op == 'and' || op == 'or') {
      if (map.keys.toSet().difference({
            'version',
            'op',
            'children',
          }).isNotEmpty ||
          map.keys.toSet().length != 3 ||
          map['children'] is! List ||
          (map['children'] as List).isEmpty) {
        throw const ContractError(
          'INVALID_DOCTYPE',
          'ui.formFieldConditions contains an invalid group.',
        );
      }
      final children = (map['children'] as List)
          .map(
            (child) => _parseFormFieldConditionNode(
              child,
              depth: depth + 1,
              nodes: nodes,
            ),
          )
          .toList(growable: false);
      return FormFieldConditionExpression._(
        op: op as String,
        children: List.unmodifiable(children),
      );
    }
    if (!const {'eq', 'ne', 'isNull', 'notNull'}.contains(op)) {
      throw const ContractError(
        'INVALID_DOCTYPE',
        'ui.formFieldConditions contains an unsupported operator.',
      );
    }
    final hasValue = op == 'eq' || op == 'ne';
    final expectedKeys = {'version', 'op', 'field', if (hasValue) 'value'};
    final field = map['field'];
    if (map.keys.toSet().length != expectedKeys.length ||
        map.keys.toSet().difference(expectedKeys).isNotEmpty ||
        expectedKeys.difference(map.keys.toSet()).isNotEmpty ||
        field is! String ||
        (hasValue &&
            (map['value'] == null || !_isConditionScalar(map['value'])))) {
      throw const ContractError(
        'INVALID_DOCTYPE',
        'ui.formFieldConditions contains an invalid comparison.',
      );
    }
    return FormFieldConditionExpression._(
      op: op as String,
      field: field,
      value: map['value'],
    );
  }

  static bool _isConditionScalar(Object? value) =>
      value is String || value is bool || (value is num && value.isFinite);

  static bool _isTypedOperand(FieldDefinition field, Object? value) {
    switch (field.type) {
      case 'text':
      case 'long_text':
        return value is String &&
            (value.isEmpty || field.validate(value) == null);
      case 'integer':
        return value is int && field.validate(value) == null;
      case 'decimal':
        return value is num && value.isFinite && field.validate(value) == null;
      case 'date':
      case 'datetime':
      case 'boolean':
      case 'enum':
        return field.validate(value) == null;
      default:
        return false;
    }
  }

  Set<String> get referencedFields => op == 'and' || op == 'or'
      ? children.expand((child) => child.referencedFields).toSet()
      : {field!};

  void validateForFields(Map<String, FieldDefinition> fields) {
    if (op == 'and' || op == 'or') {
      for (final child in children) {
        child.validateForFields(fields);
      }
      return;
    }
    final dependency = fields[field];
    if (dependency == null ||
        !const {
          'text',
          'long_text',
          'integer',
          'decimal',
          'date',
          'datetime',
          'boolean',
          'enum',
        }.contains(dependency.type) ||
        dependency.calculation != null ||
        ((op == 'eq' || op == 'ne') && !_isTypedOperand(dependency, value))) {
      throw const ContractError(
        'INVALID_DOCTYPE',
        'ui.formFieldConditions contains an incompatible field.',
      );
    }
  }

  bool evaluate(
    Map<String, dynamic> values,
    Map<String, FieldDefinition> fields,
  ) {
    if (op == 'and')
      return children.every((child) => child.evaluate(values, fields));
    if (op == 'or')
      return children.any((child) => child.evaluate(values, fields));
    final current = values[field];
    if (op == 'isNull') return current == null;
    if (op == 'notNull') return current != null;
    final dependency = fields[field]!;
    if (current == null) {
      return op == 'ne';
    }
    // A malformed stored value is not a valid unequal operand. Returning
    // false keeps it from selecting a condition branch without exposing the
    // field value or a type-specific diagnostic.
    if (!_isTypedOperand(dependency, current)) {
      throw const ContractError(
        'CONDITION_UNAVAILABLE',
        'A conditional field could not be evaluated.',
      );
    }
    final declaredType = dependency.type;
    final operand = value;
    final equal = switch (declaredType) {
      'decimal' => current is num && operand is num && current == operand,
      'datetime' => current is String &&
          operand is String &&
          DateTime.parse(
            current,
          ).toUtc().isAtSameMomentAs(DateTime.parse(operand).toUtc()),
      _ => current == operand,
    };
    return op == 'eq' ? equal : !equal;
  }

  Map<String, dynamic> toJson() => switch (op) {
        'and' || 'or' => {
            'version': 1,
            'op': op,
            'children':
                children.map((child) => child.toJson()).toList(growable: false),
          },
        'isNull' || 'notNull' => {'version': 1, 'op': op, 'field': field},
        _ => {'version': 1, 'op': op, 'field': field, 'value': value},
      };
}

class FormFieldConditionDefinition {
  const FormFieldConditionDefinition({
    required this.field,
    this.visibleWhen,
    this.enabledWhen,
    this.requiredWhen,
  });

  final String field;
  final FormFieldConditionExpression? visibleWhen;
  final FormFieldConditionExpression? enabledWhen;
  final FormFieldConditionExpression? requiredWhen;

  List<FormFieldConditionExpression> get expressions => [
        if (visibleWhen != null) visibleWhen!,
        if (enabledWhen != null) enabledWhen!,
        if (requiredWhen != null) requiredWhen!,
      ];

  bool isVisible(
    Map<String, dynamic> values,
    Map<String, FieldDefinition> fields,
  ) =>
      visibleWhen?.evaluate(values, fields) ?? true;

  bool isEnabled(
    Map<String, dynamic> values,
    Map<String, FieldDefinition> fields,
  ) =>
      enabledWhen?.evaluate(values, fields) ?? true;

  bool isRequired(
    Map<String, dynamic> values,
    Map<String, FieldDefinition> fields,
  ) =>
      fields[field]!.required ||
      (isVisible(values, fields) &&
          (requiredWhen?.evaluate(values, fields) ?? false));

  Map<String, dynamic> toJson() => {
        'field': field,
        if (visibleWhen != null) 'visibleWhen': visibleWhen!.toJson(),
        if (enabledWhen != null) 'enabledWhen': enabledWhen!.toJson(),
        if (requiredWhen != null) 'requiredWhen': requiredWhen!.toJson(),
      };
}

class DocTypeDefinition {
  final String name;
  final String moduleId;
  final int schemaVersion;
  final String kind;
  final String label;
  final String labelKey;
  final List<String> operations;
  final Map<String, String> permissions;
  final List<FieldDefinition> fields;
  final List<String> listColumns;
  final List<String> formFields;
  final List<FormSectionDefinition> formSections;
  final List<FormFieldConditionDefinition> formFieldConditions;
  final List<String> detailFields;
  final String? titleField;
  final String pageTitle;
  final String pageTitleKey;
  final String pageIcon;
  final int pageOrder;
  final PageLayoutDefinition? pageLayout;
  final List<DocTypeMigration> migrations;
  final DocumentNamingSeries? namingSeries;
  final List<BusinessOperationDefinition> businessOperations;
  final DocumentLifecycleDefinition? documentLifecycle;
  final List<SharedOperationDefinition> sharedOperations;
  final List<LocalUiActionDefinition> actions;
  final List<CrossFieldValidationRule> crossFieldValidations;
  final List<UniqueConstraintDefinition> uniqueConstraints;
  final HierarchyDefinition? hierarchy;

  const DocTypeDefinition({
    required this.name,
    required this.moduleId,
    required this.schemaVersion,
    required this.kind,
    required this.label,
    required this.labelKey,
    required this.operations,
    required this.permissions,
    required this.fields,
    required this.listColumns,
    required this.formFields,
    this.formSections = const [],
    this.formFieldConditions = const [],
    required this.detailFields,
    this.titleField,
    String? pageTitle,
    String? pageTitleKey,
    this.pageIcon = 'list',
    this.pageOrder = 0,
    this.pageLayout,
    this.migrations = const [],
    this.namingSeries,
    this.businessOperations = const [],
    this.documentLifecycle,
    this.sharedOperations = const [],
    this.actions = const [],
    this.crossFieldValidations = const [],
    this.uniqueConstraints = const [],
    this.hierarchy,
  })  : pageTitle = pageTitle ?? label,
        pageTitleKey = pageTitleKey ?? labelKey;

  factory DocTypeDefinition.fromJson(Map<String, dynamic> json) {
    final name = requireString(json, 'name');
    final moduleId = requireString(json, 'moduleId');
    if (!_docTypeIdentifier.hasMatch(name) || name.length > 80) {
      throw const ContractError('INVALID_DOCTYPE', 'Invalid DocType name.');
    }
    if (!isValidModuleId(moduleId)) {
      throw const ContractError('INVALID_MODULE_ID', 'Invalid module ID.');
    }
    final rawFields = requireList(json, 'fields');
    if (rawFields.length > 100) {
      throw const ContractError(
        'TOO_MANY_FIELDS',
        'A DocType may contain at most 100 fields.',
      );
    }
    final fields = rawFields
        .map((field) => FieldDefinition.fromJson(requireMap(field, 'fields[]')))
        .toList();
    final hierarchy = json['hierarchy'] == null
        ? null
        : HierarchyDefinition.fromJson(
            requireMap(json['hierarchy'], 'hierarchy'),
          );
    if (hierarchy != null) {
      final parentField = fields
          .where((field) => field.name == hierarchy.parentField)
          .toList(growable: false);
      if (parentField.length != 1 ||
          parentField.single.type != 'reference' ||
          parentField.single.referenceTo != name ||
          parentField.single.required ||
          parentField.single.childDocType != null) {
        throw const ContractError(
          'INVALID_HIERARCHY',
          'The hierarchy parent field must be one optional self-reference in the same DocType.',
        );
      }
    }
    if (fields.any(
      (field) =>
          field.referenceModuleId != null &&
          field.referenceModuleId == moduleId,
    )) {
      throw const ContractError(
        'INVALID_DOCTYPE',
        'A qualified reference must target a different module.',
      );
    }
    final rawCrossFieldRules = json['crossFieldValidations'];
    if (json.containsKey('crossFieldValidations') &&
        rawCrossFieldRules is! List) {
      throw const ContractError(
        'INVALID_VALIDATION_RULE',
        'crossFieldValidations must be a bounded list.',
      );
    }
    final crossFieldValidations = rawCrossFieldRules == null
        ? const <CrossFieldValidationRule>[]
        : (rawCrossFieldRules as List)
            .map(
              (raw) => CrossFieldValidationRule.fromJson(
                requireMap(raw, 'crossFieldValidations[]'),
              ),
            )
            .toList(growable: false);
    final rawUnique = json['uniqueConstraints'];
    if (json.containsKey('uniqueConstraints') && rawUnique is! List) {
      throw const ContractError(
        'INVALID_UNIQUE_CONSTRAINT',
        'uniqueConstraints must be a bounded list.',
      );
    }
    final uniqueConstraints = rawUnique == null
        ? const <UniqueConstraintDefinition>[]
        : (rawUnique as List)
            .map(
              (raw) => UniqueConstraintDefinition.fromJson(
                requireMap(raw, 'uniqueConstraints[]'),
              ),
            )
            .toList(growable: false);
    if (uniqueConstraints.length > 32 ||
        uniqueConstraints.map((constraint) => constraint.id).toSet().length !=
            uniqueConstraints.length) {
      throw const ContractError(
        'INVALID_UNIQUE_CONSTRAINT',
        'Unique constraint IDs must be unique and at most 32 may be declared.',
      );
    }
    for (final constraint in uniqueConstraints) {
      if (constraint.fields.any(
        (name) => !fields.any(
          (field) =>
              field.name == name &&
              field.childDocType == null &&
              field.type != 'table',
        ),
      )) {
        throw const ContractError(
          'INVALID_UNIQUE_CONSTRAINT',
          'Unique constraints must reference known top-level scalar fields.',
        );
      }
    }
    if (crossFieldValidations.length > 32 ||
        crossFieldValidations
                .map(
                  (rule) => '${rule.field}:${rule.operator}:${rule.otherField}',
                )
                .toSet()
                .length !=
            crossFieldValidations.length) {
      throw const ContractError(
        'INVALID_VALIDATION_RULE',
        'Cross-field validation rules must be unique and limited to 32.',
      );
    }
    final fieldsByName = {for (final field in fields) field.name: field};
    final documentLifecycle = json['documentLifecycle'] == null
        ? null
        : DocumentLifecycleDefinition.fromJson(
            requireMap(json['documentLifecycle'], 'documentLifecycle'),
          );
    if (documentLifecycle != null) {
      final stateField = fieldsByName[documentLifecycle.stateField];
      if (stateField == null) {
        throw const ContractError(
          'INVALID_DOCUMENT_LIFECYCLE',
          'The lifecycle state field is unavailable.',
        );
      }
      documentLifecycle.validateAgainst(
        permissionPrefix: 'extension.${moduleId.replaceAll('.', '_')}.',
        fieldType: stateField.type,
        fieldRequired: stateField.required,
        fieldReadOnly: stateField.readOnly,
        fieldDefaultValue: stateField.defaultValue,
        hasCalculation: stateField.calculation != null,
        enumValues: stateField.enumValues,
      );
    }
    for (final rule in crossFieldValidations) {
      final target = fieldsByName[rule.field];
      final other = fieldsByName[rule.otherField];
      if (target == null || other == null || target.type != other.type) {
        throw const ContractError(
          'INVALID_VALIDATION_RULE',
          'Cross-field rules require two known fields of the same type.',
        );
      }
      final equalityOperator =
          rule.operator == 'equals' || rule.operator == 'notEquals';
      final comparableType = target.type == 'integer' ||
          target.type == 'decimal' ||
          target.type == 'date' ||
          target.type == 'datetime';
      if (target.type == 'table' || (!equalityOperator && !comparableType)) {
        throw const ContractError(
          'INVALID_VALIDATION_RULE',
          'Cross-field operator is unsupported for the declared field type.',
        );
      }
    }
    final kind = requireString(json, 'kind');
    if (!['operational', 'sensitive'].contains(kind)) {
      throw const ContractError('INVALID_DOCTYPE', 'Unknown DocType kind');
    }
    final namingSeries = json['naming'] == null
        ? null
        : DocumentNamingSeries.fromJson(requireMap(json['naming'], 'naming'));
    final businessOperations = json['businessOperations'] == null
        ? const <BusinessOperationDefinition>[]
        : requireList(json, 'businessOperations')
            .map(
              (operation) => BusinessOperationDefinition.fromJson(
                requireMap(operation, 'businessOperations[]'),
              ),
            )
            .toList(growable: false);
    if (businessOperations.length > 32 ||
        businessOperations.map((item) => item.id).toSet().length !=
            businessOperations.length) {
      throw const ContractError(
        'INVALID_OPERATION',
        'Business operation IDs must be unique and at most 32 may be declared.',
      );
    }
    if (businessOperations.any(
      (operation) => operation.effects.any(
        (effect) =>
            effect.type == 'document.allocate_number' &&
            (namingSeries == null || effect.field != namingSeries.field),
      ),
    )) {
      throw const ContractError(
        'INVALID_OPERATION',
        'Number allocation effects must target the declared naming series field.',
      );
    }
    final sharedOperations = json['sharedOperations'] == null
        ? const <SharedOperationDefinition>[]
        : requireList(json, 'sharedOperations')
            .map(
              (operation) => SharedOperationDefinition.fromJson(
                requireMap(operation, 'sharedOperations[]'),
              ),
            )
            .toList(growable: false);
    if (sharedOperations.length > 32 ||
        sharedOperations.map((item) => item.id).toSet().length !=
            sharedOperations.length) {
      throw const ContractError(
        'INVALID_SHARED_OPERATION',
        'Shared operation IDs must be unique and at most 32 may be declared.',
      );
    }
    for (final operation in sharedOperations) {
      if (operation.kind != 'record.updateFields') continue;
      for (final name in operation.fields) {
        final field = fieldsByName[name];
        if (field == null ||
            field.readOnly ||
            field.calculation != null ||
            field.childDocType != null ||
            !const {
              'text',
              'long_text',
              'integer',
              'decimal',
              'boolean',
              'date',
              'datetime',
              'enum',
            }.contains(field.type)) {
          throw const ContractError(
            'INVALID_SHARED_OPERATION',
            'Shared update fields must be declared writable stored scalars.',
          );
        }
      }
    }
    final rawMigrations = json['migrations'];
    final migrations = rawMigrations == null
        ? const <DocTypeMigration>[]
        : requireList(json, 'migrations')
            .map(
              (migration) => DocTypeMigration.fromJson(
                requireMap(migration, 'migrations[]'),
              ),
            )
            .toList(growable: false);
    if (migrations.length > 128 ||
        migrations.map((migration) => migration.fromVersion).toSet().length !=
            migrations.length ||
        migrations.asMap().entries.any(
              (entry) =>
                  entry.key > 0 &&
                  migrations[entry.key - 1].fromVersion >=
                      entry.value.fromVersion,
            )) {
      throw const ContractError(
        'INVALID_MIGRATION',
        'Migrations must be unique, ordered, and bounded.',
      );
    }
    if (fields.isEmpty ||
        fields.map((field) => field.name).toSet().length != fields.length) {
      throw const ContractError(
        'INVALID_DOCTYPE',
        'Fields must be unique and nonempty',
      );
    }
    if (namingSeries != null) {
      final formattedLength = namingSeries.prefix.length +
          (namingSeries.dateFormat?.length ?? 0) +
          (namingSeries.dateFormat == null ? 0 : 1) +
          namingSeries.padding;
      final requiredNameLength = formattedLength > 42 ? formattedLength : 42;
      final targetFields = fields.where(
        (field) => field.name == namingSeries.field,
      );
      final target = targetFields.isEmpty ? null : targetFields.first;
      if (kind != 'operational' ||
          target == null ||
          target.type != 'text' ||
          target.required ||
          !target.readOnly ||
          target.hasDefault ||
          (target.maxLength != null &&
              target.maxLength! < requiredNameLength)) {
        throw const ContractError(
          'INVALID_NAMING_SERIES',
          'A naming series requires an operational DocType and an optional, read-only text field with enough room for the formatted number.',
        );
      }
    }
    final operationsRaw = json['operations'];
    final operations = operationsRaw == null
        ? const ['read', 'create', 'update']
        : strings(requireList(json, 'operations'), 'operations');
    const supportedOperations = {'read', 'create', 'update', 'delete'};
    if (operations.toSet().length != operations.length ||
        operations.any(
          (operation) => !supportedOperations.contains(operation),
        )) {
      throw const ContractError(
        'INVALID_DOCTYPE',
        'operations must contain unique supported record operations',
      );
    }
    _validateParentCalculations(fields);
    final permissionsRaw = requireMap(json['permissions'], 'permissions');
    if (permissionsRaw.keys.toSet().difference(operations.toSet()).isNotEmpty ||
        operations.toSet().difference(permissionsRaw.keys.toSet()).isNotEmpty) {
      throw const ContractError(
        'INVALID_DOCTYPE',
        'Permission keys must exactly match the declared operations',
      );
    }
    final permissions = <String, String>{
      for (final operation in operations)
        operation: requireString(permissionsRaw, operation),
    };
    final labelKey = requireString(json, 'labelKey');
    if (!_messageKey.hasMatch(labelKey)) {
      throw const ContractError('INVALID_DOCTYPE', 'Invalid labelKey');
    }
    final fieldNames = fields.map((field) => field.name).toSet();
    final uiRaw = json['ui'];
    final ui = uiRaw == null ? null : requireMap(uiRaw, 'ui');
    final hasPageTitle = ui?.containsKey('pageTitle') ?? false;
    final hasPageTitleKey = ui?.containsKey('pageTitleKey') ?? false;
    if (hasPageTitle != hasPageTitleKey) {
      throw const ContractError(
        'INVALID_DOCTYPE',
        'ui.pageTitle and ui.pageTitleKey must be declared together.',
      );
    }
    final listColumns = ui == null
        ? fields.take(4).map((field) => field.name).toList()
        : strings(requireList(ui, 'listColumns'), 'ui.listColumns');
    final formFields = ui == null
        ? fields.map((field) => field.name).toList()
        : strings(requireList(ui, 'formFields'), 'ui.formFields');
    if ((ui?.containsKey('formFieldConditions') ?? false) &&
        ui!['formFieldConditions'] is! List) {
      throw const ContractError(
        'INVALID_DOCTYPE',
        'ui.formFieldConditions must be a list.',
      );
    }
    final formFieldConditions = FormFieldConditionExpression.parseDefinitions(
      ui?['formFieldConditions'],
      fields: fields,
      formFields: formFields,
    );
    final hasFormSections = ui?.containsKey('formSections') ?? false;
    final rawFormSections =
        hasFormSections ? requireList(ui!, 'formSections') : null;
    final formSections = rawFormSections == null
        ? const <FormSectionDefinition>[]
        : rawFormSections
            .map(
              (raw) => FormSectionDefinition.fromJson(
                requireMap(raw, 'ui.formSections[]'),
              ),
            )
            .toList(growable: false);
    if (hasFormSections && formSections.isEmpty) {
      throw const ContractError(
        'INVALID_DOCTYPE',
        'ui.formSections must contain at least one nonempty section.',
      );
    }
    final detailFields = ui == null || ui['detailFields'] == null
        ? fields.map((field) => field.name).toList()
        : strings(requireList(ui, 'detailFields'), 'ui.detailFields');
    final titleField = ui?['titleField'];
    if (titleField != null &&
        (titleField is! String ||
            !fields.any(
              (field) =>
                  field.name == titleField &&
                  const {'text', 'long_text'}.contains(field.type),
            ))) {
      throw const ContractError(
        'INVALID_DOCTYPE',
        'ui.titleField must select a text field in this DocType.',
      );
    }
    final pageTitle = ui == null || ui['pageTitle'] == null
        ? requireString(json, 'label')
        : requireString(ui, 'pageTitle');
    final pageTitleKey = ui == null || ui['pageTitleKey'] == null
        ? labelKey
        : requireString(ui, 'pageTitleKey');
    final pageIcon = ui == null || ui['pageIcon'] == null
        ? 'list'
        : requireString(ui, 'pageIcon');
    final pageOrder = ui == null || ui['pageOrder'] == null
        ? 0
        : requireInt(ui, 'pageOrder', min: 0);
    if (ui != null && ui.containsKey('actions') && ui['actions'] == null) {
      throw const ContractError('INVALID_DOCTYPE', 'ui.actions is invalid.');
    }
    final actions = LocalUiActionDefinition.parse(ui?['actions']);
    final pageLayout = ui != null && ui.containsKey('pageLayout')
        ? PageLayoutDefinition.fromJson(ui['pageLayout'], actions: actions)
        : null;
    const supportedPageIcons = {
      'list',
      'folder',
      'article',
      'location',
      'business',
      'tag',
      'event',
      'checklist',
      'grid',
      'inventory',
      'cart',
      'payments',
      'people',
      'person',
      'warehouse',
      'truck',
      'chart',
      'analytics',
      'receipt',
      'restaurant',
      'health',
      'school',
      'construction',
      'settings',
      'calendar',
      'clock',
      'support',
      'store',
      'star',
      'favorite',
      'mail',
      'phone',
      'camera',
      'gift',
      'work',
      'bank',
      'home',
      'lock',
      'devices',
      'document',
      'qr',
      'tools',
      'globe',
      'leaf',
      'box',
    };
    if (pageTitle.trim().isEmpty || pageTitle.length > 120) {
      throw const ContractError(
        'INVALID_DOCTYPE',
        'ui.pageTitle must contain between 1 and 120 characters.',
      );
    }
    if (pageOrder > 10000) {
      throw const ContractError(
        'INVALID_DOCTYPE',
        'ui.pageOrder must be between 0 and 10000.',
      );
    }
    if (!_messageKey.hasMatch(pageTitleKey)) {
      throw const ContractError('INVALID_DOCTYPE', 'Invalid pageTitleKey');
    }
    if (!supportedPageIcons.contains(pageIcon)) {
      throw const ContractError(
        'INVALID_DOCTYPE',
        'Unknown generated page icon',
      );
    }
    for (final (key, names) in [
      ('listColumns', listColumns),
      ('formFields', formFields),
      ('detailFields', detailFields),
    ]) {
      if (names.isEmpty || names.any((name) => !fieldNames.contains(name))) {
        throw ContractError(
          'INVALID_DOCTYPE',
          'ui.$key must contain known fields',
        );
      }
    }
    final requiredFields = fields
        .where((field) => field.required)
        .map((field) => field.name)
        .toSet();
    if (!formFields.toSet().containsAll(requiredFields)) {
      throw const ContractError(
        'INVALID_DOCTYPE',
        'Required fields must appear in ui.formFields',
      );
    }
    if (formSections.isNotEmpty) {
      final ids = formSections.map((section) => section.id).toSet();
      final flattened =
          formSections.expand((section) => section.fields).toList();
      if (ids.length != formSections.length ||
          flattened.toSet().length != flattened.length ||
          canonicalJson(flattened) != canonicalJson(formFields) ||
          flattened.any((field) => !fieldNames.contains(field))) {
        throw const ContractError(
          'INVALID_DOCTYPE',
          'Form sections must contain every form field exactly once in order.',
        );
      }
    }
    return DocTypeDefinition(
      name: name,
      moduleId: moduleId,
      schemaVersion: requireInt(json, 'schemaVersion', min: 1),
      kind: kind,
      label: requireString(json, 'label'),
      labelKey: labelKey,
      operations: List.unmodifiable(operations),
      permissions: Map.unmodifiable(permissions),
      fields: List.unmodifiable(fields),
      listColumns: List.unmodifiable(listColumns),
      formFields: List.unmodifiable(formFields),
      formSections: List.unmodifiable(formSections),
      formFieldConditions: formFieldConditions,
      detailFields: List.unmodifiable(detailFields),
      titleField: titleField as String?,
      pageTitle: pageTitle,
      pageTitleKey: pageTitleKey,
      pageIcon: pageIcon,
      pageOrder: pageOrder,
      pageLayout: pageLayout,
      migrations: List.unmodifiable(migrations),
      namingSeries: namingSeries,
      businessOperations: List.unmodifiable(businessOperations),
      documentLifecycle: documentLifecycle,
      sharedOperations: List.unmodifiable(sharedOperations),
      actions: actions,
      crossFieldValidations: List.unmodifiable(crossFieldValidations),
      uniqueConstraints: List.unmodifiable(uniqueConstraints),
      hierarchy: hierarchy,
    );
  }

  List<String> validatePayload(
    Map<String, dynamic> payload, {
    bool partial = false,
  }) {
    final issues = <String>[];
    final defined = {for (final field in fields) field.name: field};
    for (final key in payload.keys) {
      if (!defined.containsKey(key)) issues.add('$key:UNKNOWN_FIELD');
    }
    for (final field in fields) {
      if (partial && !payload.containsKey(field.name)) continue;
      final value = payload.containsKey(field.name)
          ? payload[field.name]
          : field.defaultValue;
      final issue = field.validate(value);
      if (issue != null) issues.add('${field.name}:$issue');
    }
    for (final rule in crossFieldValidations) {
      final target = defined[rule.field];
      final other = defined[rule.otherField];
      if (target != null &&
          other != null &&
          rule.fails(payload, target, other)) {
        issues.add('${rule.field}:${rule.issueCode}');
      }
    }
    return issues;
  }

  Iterable<FieldDefinition> get allFields sync* {
    for (final field in fields) {
      yield field;
      if (field.childDocType case final child?) yield* child.fields;
    }
  }

  Map<String, dynamic> applyDefaults(
    Map<String, dynamic> payload, {
    DateTime? now,
  }) {
    return calculateValues(payload, applyDefaults: true, now: now);
  }

  /// Applies defaults and recomputes derived fields. When requested, a
  /// caller-supplied calculated value must exactly match the authoritative
  /// result at the field's declared decimal scale.
  Map<String, dynamic> calculateValues(
    Map<String, dynamic> payload, {
    Set<String> verifyCalculatedFields = const {},
    bool applyDefaults = true,
    DateTime? now,
  }) {
    final budget = _CalculationBudget();
    final values = Map<String, dynamic>.of(payload);
    for (final field in fields) {
      if (applyDefaults &&
          !values.containsKey(field.name) &&
          field.hasDefault) {
        values[field.name] = field.resolveDefault(now: now);
      }
      final child = field.childDocType;
      final rows = values[field.name];
      if (child != null && rows is List) {
        if (rows.length > maxRowsPerTableField) {
          throw const ContractError(
            'INVALID_CALCULATION',
            'Calculation table exceeds the row bound.',
          );
        }
        values[field.name] = rows.map((rawRow) {
          budget.visit();
          if (rawRow is! Map) return rawRow;
          final row = _applyChildDefaults(
            rawRow,
            child,
            now: now,
            applyDefaults: applyDefaults,
          );
          for (final childField in _calculationOrder(child.fields)) {
            final calculation = childField.calculation;
            if (calculation == null) continue;
            budget.visit();
            final calculated = calculation.type == 'expression'
                ? _evaluateExpressionField(
                    childField,
                    calculation,
                    row,
                    child.fields,
                    values,
                    budget,
                  )
                : _calculateField(
                    childField,
                    calculation,
                    row,
                    budget: budget,
                    childPrecision: {
                      for (final item in child.fields)
                        item.name: item.precision,
                    },
                  );
            _verifySuppliedCalculation(
              childField,
              row,
              calculated,
              verifyCalculatedFields.contains(field.name),
            );
            row[childField.name] = calculated;
          }
          return row;
        }).toList(growable: false);
      }
    }
    for (final field in _calculationOrder(fields)) {
      final calculation = field.calculation;
      if (calculation == null) {
        continue;
      }
      if (calculation.type == 'sum' &&
          !values.containsKey(calculation.rowsField)) {
        // Preserve the established legacy parent-sum omission behavior.
        continue;
      }
      budget.visit();
      final calculated = calculation.type == 'expression'
          ? _evaluateExpressionField(
              field,
              calculation,
              values,
              fields,
              values,
              budget,
            )
          : _calculateField(field, calculation, values, budget: budget);
      _verifySuppliedCalculation(
        field,
        values,
        calculated,
        verifyCalculatedFields.contains(field.name),
      );
      values[field.name] = calculated;
    }
    return values;
  }

  num _evaluateExpressionField(
    FieldDefinition target,
    FieldCalculationDefinition calculation,
    Map<String, dynamic> scopeValues,
    List<FieldDefinition> scopeFields,
    Map<String, dynamic> parentValues,
    _CalculationBudget budget,
  ) {
    try {
      final value = _evaluateExpression(
        calculation.expression!,
        scopeValues,
        scopeFields,
        parentValues,
        budget,
      );
      if (value is! ExactRational) {
        throw const FormatException(
          'Calculated expression did not produce a number.',
        );
      }
      final scale = _fieldScale(target);
      final scaled = value.quantize(
        scale,
        halfAwayFromZero: calculation.rounding == 'halfAwayFromZero',
      );
      return ExactDecimal.fromScaledInteger(scaled, scale);
    } on FormatException catch (error) {
      throw ContractError('INVALID_CALCULATION', error.message);
    } catch (_) {
      throw const ContractError(
        'INVALID_CALCULATION',
        'Calculation input is malformed or exceeds a supported bound.',
      );
    }
  }

  Object _evaluateExpression(
    CalculationExpression node,
    Map<String, dynamic> scopeValues,
    List<FieldDefinition> scopeFields,
    Map<String, dynamic> parentValues,
    _CalculationBudget budget,
  ) {
    budget.visit();
    final scope = {for (final field in scopeFields) field.name: field};
    ExactRational numeric(CalculationExpression expression) {
      final value = _evaluateExpression(
        expression,
        scopeValues,
        scopeFields,
        parentValues,
        budget,
      );
      if (value is! ExactRational)
        throw const FormatException('Numeric expression value required.');
      return value;
    }

    bool boolean(CalculationExpression expression) {
      final value = _evaluateExpression(
        expression,
        scopeValues,
        scopeFields,
        parentValues,
        budget,
      );
      if (value is! bool)
        throw const FormatException('Boolean expression value required.');
      return value;
    }

    switch (node.op) {
      case 'literal':
        return ExactRational.fromLiteral(node.value!);
      case 'field':
        final field = scope[node.name];
        final values = scopeValues;
        if (field == null ||
            !values.containsKey(node.name) ||
            values[node.name] == null) {
          throw const FormatException(
            'Calculation field value is missing or null.',
          );
        }
        if (field.type == 'boolean') {
          final value = values[node.name];
          if (value is! bool)
            throw const FormatException(
              'Boolean calculation input is invalid.',
            );
          return value;
        }
        final value = values[node.name];
        if (value is! num)
          throw const FormatException('Numeric calculation input is invalid.');
        return ExactRational.fromScaledJson(value, _fieldScale(field));
      case 'add':
        return numeric(node.left!).add(numeric(node.right!));
      case 'subtract':
        return numeric(node.left!).subtract(numeric(node.right!));
      case 'multiply':
        return numeric(node.left!).multiply(numeric(node.right!));
      case 'divide':
        return numeric(node.left!).divide(numeric(node.right!));
      case 'equal':
        return numeric(node.left!).compareTo(numeric(node.right!)) == 0;
      case 'notEqual':
        return numeric(node.left!).compareTo(numeric(node.right!)) != 0;
      case 'lessThan':
        return numeric(node.left!).compareTo(numeric(node.right!)) < 0;
      case 'lessThanOrEqual':
        return numeric(node.left!).compareTo(numeric(node.right!)) <= 0;
      case 'greaterThan':
        return numeric(node.left!).compareTo(numeric(node.right!)) > 0;
      case 'greaterThanOrEqual':
        return numeric(node.left!).compareTo(numeric(node.right!)) >= 0;
      case 'and':
        for (final item in node.values) {
          if (!boolean(item)) return false;
        }
        return true;
      case 'or':
        for (final item in node.values) {
          if (boolean(item)) return true;
        }
        return false;
      case 'not':
        return !boolean(node.left!);
      case 'if':
        return boolean(node.condition!)
            ? numeric(node.thenExpression!)
            : numeric(node.elseExpression!);
      case 'sum':
        final rows = parentValues[node.rowsField];
        if (rows is! List)
          throw const FormatException(
            'Calculation aggregate rows are missing.',
          );
        if (rows.length > maxRowsPerTableField)
          throw const FormatException(
            'Calculation aggregate exceeds the table row bound.',
          );
        final child = fields
            .where((field) => field.name == node.rowsField)
            .firstOrNull
            ?.childDocType;
        if (child == null)
          throw const FormatException(
            'Calculation aggregate table is invalid.',
          );
        var total = ExactRational.fromInteger(BigInt.zero);
        for (final rawRow in rows) {
          budget.visit();
          if (rawRow is! Map)
            throw const FormatException(
              'Calculation aggregate row is invalid.',
            );
          final row = Map<String, dynamic>.from(rawRow);
          final item = _evaluateExpression(
            node.childValue!,
            row,
            child.fields,
            parentValues,
            budget,
          );
          if (item is! ExactRational)
            throw const FormatException(
              'Calculation aggregate value must be numeric.',
            );
          total = total.add(item);
        }
        return total;
      default:
        throw const FormatException('Calculation operation is unsupported.');
    }
  }

  void _verifySuppliedCalculation(
    FieldDefinition field,
    Map<String, dynamic> source,
    num calculated,
    bool rejectMismatch,
  ) {
    final provided = source[field.name];
    if (!rejectMismatch || !source.containsKey(field.name)) return;
    try {
      final scale = _fieldScale(field);
      if (provided is num &&
          ExactDecimal.toScaledInteger(provided, scale) ==
              ExactDecimal.toScaledInteger(calculated, scale)) {
        return;
      }
    } on FormatException {
      // The stable error below intentionally hides parser-specific details.
    }
    throw const ContractError(
      'INVALID_CALCULATION',
      'A supplied calculated value does not match its declared calculation.',
    );
  }

  num _calculateField(
    FieldDefinition target,
    FieldCalculationDefinition calculation,
    Map<String, dynamic> values, {
    Map<String, int?>? childPrecision,
    _CalculationBudget? budget,
  }) {
    try {
      final outputScale = target.precision!;
      if (calculation.type == 'multiply') {
        final left = values[calculation.leftField];
        final right = values[calculation.rightField];
        if (left is! num || right is! num) {
          throw const FormatException('Calculation input is missing.');
        }
        final leftField = childPrecision == null
            ? fields.singleWhere((field) => field.name == calculation.leftField)
            : null;
        final rightField = childPrecision == null
            ? fields.singleWhere(
                (field) => field.name == calculation.rightField,
              )
            : null;
        final leftScale = childPrecision == null
            ? (leftField!.type == 'integer' ? 0 : leftField.precision!)
            : (childPrecision[calculation.leftField!] ?? 0);
        final rightScale = childPrecision == null
            ? (rightField!.type == 'integer' ? 0 : rightField.precision!)
            : (childPrecision[calculation.rightField!] ?? 0);
        return ExactDecimal.fromScaledInteger(
          ExactDecimal.multiply(
            left,
            leftScale,
            right,
            rightScale,
            outputScale,
          ),
          outputScale,
        );
      }
      final rows = values[calculation.rowsField];
      if (rows is! List) {
        throw const FormatException('Calculation rows are missing.');
      }
      final child = fields
          .singleWhere((field) => field.name == calculation.rowsField)
          .childDocType!;
      final sourceField = child.fields.singleWhere(
        (field) => field.name == calculation.valueField,
      );
      final sourceScale =
          sourceField.type == 'integer' ? 0 : sourceField.precision!;
      var total = BigInt.zero;
      for (final row in rows) {
        budget?.visit();
        if (row is! Map || row[sourceField.name] is! num) {
          throw const FormatException('Calculated row value is missing.');
        }
        final scaled = ExactDecimal.toScaledInteger(
          row[sourceField.name] as num,
          sourceScale,
        );
        if (sourceScale > outputScale) {
          final divisor = BigInt.from(10).pow(sourceScale - outputScale);
          if (scaled.remainder(divisor) != BigInt.zero) {
            throw const FormatException(
              'Calculated sum exceeds the declared precision.',
            );
          }
          total += scaled ~/ divisor;
        } else {
          total += scaled * BigInt.from(10).pow(outputScale - sourceScale);
        }
      }
      return ExactDecimal.fromScaledInteger(total, outputScale);
    } on FormatException catch (error) {
      throw ContractError('INVALID_CALCULATION', error.message);
    }
  }

  Map<String, dynamic> _applyChildDefaults(
    Map rawRow,
    ChildDocTypeDefinition child, {
    DateTime? now,
    bool applyDefaults = true,
  }) {
    late final Map<String, dynamic> row;
    try {
      row = Map<String, dynamic>.from(rawRow);
    } catch (_) {
      throw const ContractError(
        'INVALID_CALCULATION',
        'Calculation child row is malformed.',
      );
    }
    for (final field in child.fields) {
      if (applyDefaults && !row.containsKey(field.name) && field.hasDefault) {
        row[field.name] = field.resolveDefault(now: now);
      }
    }
    return row;
  }

  Iterable<DocTypeReferenceValue> referencesIn(
    Map<String, dynamic> values,
  ) sync* {
    for (final field in fields) {
      final value = values[field.name];
      if (field.type == 'reference' && value is String) {
        yield DocTypeReferenceValue(
          fieldPath: field.name,
          targetDocType: field.referenceTo!,
          recordId: value,
          targetModuleId: field.referenceModuleId,
        );
      }
      final child = field.childDocType;
      if (child != null && value is List) {
        for (var index = 0; index < value.length; index++) {
          final row = value[index];
          if (row is! Map) continue;
          for (final childField in child.fields) {
            final childValue = row[childField.name];
            if (childField.type == 'reference' && childValue is String) {
              yield DocTypeReferenceValue(
                fieldPath: '${field.name}[$index].${childField.name}',
                targetDocType: childField.referenceTo!,
                recordId: childValue,
              );
            }
          }
        }
      }
    }
  }
}

enum _ExpressionType { numeric, boolean }

int _fieldScale(FieldDefinition field) =>
    field.type == 'integer' ? 0 : field.precision ?? 0;

void _validateChildCalculations(List<FieldDefinition> fields) {
  for (final target in fields.where((field) => field.calculation != null)) {
    final calculation = target.calculation!;
    if (calculation.type == 'multiply') {
      if (target.type != 'decimal') {
        throw const ContractError(
          'INVALID_CALCULATION',
          'Legacy child multiplication requires a decimal target.',
        );
      }
      for (final name in [calculation.leftField!, calculation.rightField!]) {
        final source = fields.where((field) => field.name == name).firstOrNull;
        if (source == null || !{'integer', 'decimal'}.contains(source.type)) {
          throw const ContractError(
            'INVALID_CALCULATION',
            'Multiplication inputs must be numeric sibling fields.',
          );
        }
      }
    } else if (calculation.type == 'expression') {
      if (!target.readOnly) {
        throw const ContractError(
          'INVALID_CALCULATION',
          'Expression targets must be read-only.',
        );
      }
      _validateExpression(calculation.expression!, fields, childScope: true);
    } else {
      throw const ContractError(
        'INVALID_CALCULATION',
        'Child calculation type is unsupported.',
      );
    }
  }
  _calculationOrder(fields);
}

void _validateParentCalculations(List<FieldDefinition> fields) {
  final byName = {for (final field in fields) field.name: field};
  for (final target in fields.where((field) => field.calculation != null)) {
    final calculation = target.calculation!;
    if (calculation.type == 'sum') {
      if (target.type != 'decimal' || !target.readOnly) {
        throw const ContractError(
          'INVALID_CALCULATION',
          'Legacy parent sums require a read-only decimal target.',
        );
      }
      final table = byName[calculation.rowsField];
      if (table?.type != 'table' || table?.childDocType == null) {
        throw const ContractError(
          'INVALID_CALCULATION',
          'A parent sum must reference one typed table field.',
        );
      }
      final source = table!.childDocType!.fields
          .where((field) => field.name == calculation.valueField)
          .firstOrNull;
      if (source == null ||
          !{'integer', 'decimal'}.contains(source.type) ||
          (source.type == 'decimal' && source.precision! > target.precision!)) {
        throw const ContractError(
          'INVALID_CALCULATION',
          'A parent sum must reference a numeric child field at no greater precision.',
        );
      }
    } else if (calculation.type == 'multiply') {
      throw const ContractError(
        'INVALID_CALCULATION',
        'Legacy multiplication is supported only for child sibling fields.',
      );
    } else if (calculation.type == 'expression') {
      if (!target.readOnly) {
        throw const ContractError(
          'INVALID_CALCULATION',
          'Expression targets must be read-only.',
        );
      }
      _validateExpression(calculation.expression!, fields, childScope: false);
    }
  }
  _calculationOrder(fields);
}

bool _hasProtectedCalculationInput(
  FieldDefinition field,
  List<FieldDefinition> scope, [
  Set<FieldDefinition>? active,
]) {
  if (field.readPermission != null) return true;
  final calculation = field.calculation;
  if (calculation == null) return false;
  final path = active ?? <FieldDefinition>{};
  if (!path.add(field)) return false;
  try {
    bool protectedField(String? name, List<FieldDefinition> fields) {
      if (name == null) return false;
      final dependency = fields.where((item) => item.name == name).firstOrNull;
      return dependency != null &&
          _hasProtectedCalculationInput(dependency, fields, path);
    }

    bool protectedExpression(
      CalculationExpression node,
      List<FieldDefinition> fields,
    ) {
      if (node.op == 'field' && protectedField(node.name, fields)) return true;
      if (node.op == 'sum') {
        final table =
            fields.where((item) => item.name == node.rowsField).firstOrNull;
        if (table?.readPermission != null) return true;
        final childFields = table?.childDocType?.fields;
        if (childFields != null &&
            protectedExpression(node.childValue!, childFields)) {
          return true;
        }
      }
      for (final child in [
        node.left,
        node.right,
        node.condition,
        node.thenExpression,
        node.elseExpression,
        ...node.values,
      ]) {
        if (child != null && protectedExpression(child, fields)) return true;
      }
      return false;
    }

    if (calculation.type == 'multiply') {
      return protectedField(calculation.leftField, scope) ||
          protectedField(calculation.rightField, scope);
    }
    if (calculation.type == 'sum') {
      final table =
          scope.where((item) => item.name == calculation.rowsField).firstOrNull;
      if (table?.readPermission != null) return true;
      final child = table?.childDocType;
      return child != null &&
          protectedField(calculation.valueField, child.fields);
    }
    return calculation.type == 'expression' &&
        protectedExpression(calculation.expression!, scope);
  } finally {
    path.remove(field);
  }
}

_ExpressionType _validateExpression(
  CalculationExpression expression,
  List<FieldDefinition> scope, {
  required bool childScope,
}) {
  _ExpressionType visit(
    CalculationExpression node,
    List<FieldDefinition> current, {
    bool allowAggregate = true,
  }) {
    final fieldsByName = {for (final field in current) field.name: field};
    switch (node.op) {
      case 'literal':
        return _ExpressionType.numeric;
      case 'field':
        final field = fieldsByName[node.name];
        if (field == null)
          throw const ContractError(
            'INVALID_CALCULATION',
            'Expression references an unknown field.',
          );
        if (_hasProtectedCalculationInput(field, current)) {
          throw const ContractError(
            'INVALID_CALCULATION',
            'Expression fields cannot reference a protected field or calculation input.',
          );
        }
        if (field.type == 'boolean') return _ExpressionType.boolean;
        if ({'integer', 'decimal'}.contains(field.type))
          return _ExpressionType.numeric;
        throw const ContractError(
          'INVALID_CALCULATION',
          'Expression field must be numeric or boolean.',
        );
      case 'add':
      case 'subtract':
      case 'multiply':
      case 'divide':
        if (visit(node.left!, current) != _ExpressionType.numeric ||
            visit(node.right!, current) != _ExpressionType.numeric) {
          throw const ContractError(
            'INVALID_CALCULATION',
            'Arithmetic operands must be numeric.',
          );
        }
        return _ExpressionType.numeric;
      case 'equal':
      case 'notEqual':
      case 'lessThan':
      case 'lessThanOrEqual':
      case 'greaterThan':
      case 'greaterThanOrEqual':
        if (visit(node.left!, current) != _ExpressionType.numeric ||
            visit(node.right!, current) != _ExpressionType.numeric) {
          throw const ContractError(
            'INVALID_CALCULATION',
            'Comparison operands must be numeric.',
          );
        }
        return _ExpressionType.boolean;
      case 'and':
      case 'or':
        if (node.values.any(
          (item) => visit(item, current) != _ExpressionType.boolean,
        )) {
          throw const ContractError(
            'INVALID_CALCULATION',
            'Boolean operands must have boolean type.',
          );
        }
        return _ExpressionType.boolean;
      case 'not':
        if (visit(node.left!, current) != _ExpressionType.boolean)
          throw const ContractError(
            'INVALID_CALCULATION',
            'not requires a boolean operand.',
          );
        return _ExpressionType.boolean;
      case 'if':
        if (visit(node.condition!, current) != _ExpressionType.boolean ||
            visit(node.thenExpression!, current) != _ExpressionType.numeric ||
            visit(node.elseExpression!, current) != _ExpressionType.numeric) {
          throw const ContractError(
            'INVALID_CALCULATION',
            'Conditional requires a boolean condition and numeric branches.',
          );
        }
        return _ExpressionType.numeric;
      case 'sum':
        if (childScope || !allowAggregate)
          throw const ContractError(
            'INVALID_CALCULATION',
            'Child aggregates are allowed only from parent expressions.',
          );
        final table = fieldsByName[node.rowsField];
        if (table?.readPermission != null) {
          throw const ContractError(
            'INVALID_CALCULATION',
            'Expression aggregates cannot reference a table with a read permission.',
          );
        }
        if (table?.type != 'table' ||
            table?.childDocType == null ||
            visit(
                  node.childValue!,
                  table!.childDocType!.fields,
                  allowAggregate: false,
                ) !=
                _ExpressionType.numeric) {
          throw const ContractError(
            'INVALID_CALCULATION',
            'Aggregate requires a typed child table and numeric row expression.',
          );
        }
        return _ExpressionType.numeric;
      default:
        throw const ContractError(
          'INVALID_CALCULATION',
          'Expression operation is unsupported.',
        );
    }
  }

  final result = visit(expression, scope);
  if (result != _ExpressionType.numeric)
    throw const ContractError(
      'INVALID_CALCULATION',
      'Calculated expression target must be numeric.',
    );
  return result;
}

List<FieldDefinition> _calculationOrder(List<FieldDefinition> fields) {
  final calculated =
      fields.where((field) => field.calculation != null).toList();
  final byName = {for (final field in fields) field.name: field};
  final dependencies = <String, Set<String>>{};
  void collect(CalculationExpression node, Set<String> names) {
    if (node.op == 'field') names.add(node.name!);
    if (node.op == 'sum') return;
    if (node.left != null) collect(node.left!, names);
    if (node.right != null) collect(node.right!, names);
    for (final value in node.values) {
      collect(value, names);
    }
    if (node.condition != null) collect(node.condition!, names);
    if (node.thenExpression != null) collect(node.thenExpression!, names);
    if (node.elseExpression != null) collect(node.elseExpression!, names);
    if (node.childValue != null) collect(node.childValue!, names);
  }

  for (final field in calculated) {
    final calculation = field.calculation!;
    final refs = <String>{};
    if (calculation.type == 'multiply')
      refs.addAll([calculation.leftField!, calculation.rightField!]);
    if (calculation.type == 'expression')
      collect(calculation.expression!, refs);
    dependencies[field.name] =
        refs.where((name) => byName[name]?.calculation != null).toSet();
  }
  final result = <FieldDefinition>[];
  final active = <String>{};
  final done = <String>{};
  void visit(String name) {
    if (done.contains(name)) return;
    if (!active.add(name))
      throw const ContractError(
        'INVALID_CALCULATION',
        'Calculated field dependencies contain a cycle.',
      );
    final deps = dependencies[name]!.toList()..sort();
    for (final dep in deps) visit(dep);
    active.remove(name);
    done.add(name);
    result.add(byName[name]!);
  }

  final names = dependencies.keys.toList()..sort();
  for (final name in names) visit(name);
  return List.unmodifiable(result);
}

/// A non-executable, bounded schema migration supported by both SQLite and
/// PostgreSQL. Migrations can only rename a field or populate a constant
/// scalar default; they cannot run code, SQL, or delete data.
class DocTypeMigration {
  const DocTypeMigration({
    required this.fromVersion,
    required this.toVersion,
    required this.steps,
  });

  final int fromVersion;
  final int toVersion;
  final List<DocTypeMigrationStep> steps;

  factory DocTypeMigration.fromJson(Map<String, dynamic> json) {
    if (json.keys.toSet().difference(const {
      'fromVersion',
      'toVersion',
      'steps',
    }).isNotEmpty) {
      throw const ContractError('INVALID_MIGRATION', 'Unknown migration key.');
    }
    final fromVersion = requireInt(json, 'fromVersion', min: 1);
    final toVersion = requireInt(json, 'toVersion', min: 2);
    if (toVersion != fromVersion + 1) {
      throw const ContractError(
        'INVALID_MIGRATION',
        'A migration must advance exactly one schema version.',
      );
    }
    final rawSteps = requireList(json, 'steps');
    if (rawSteps.length > 32) {
      throw const ContractError(
        'INVALID_MIGRATION',
        'A schema migration may contain at most 32 operations.',
      );
    }
    return DocTypeMigration(
      fromVersion: fromVersion,
      toVersion: toVersion,
      steps: List.unmodifiable(
        rawSteps.map(
          (raw) => DocTypeMigrationStep.fromJson(requireMap(raw, 'steps[]')),
        ),
      ),
    );
  }

  Map<String, dynamic> toJson() => {
        'fromVersion': fromVersion,
        'toVersion': toVersion,
        'steps': steps.map((step) => step.toJson()).toList(growable: false),
      };
}

class DocTypeMigrationStep {
  const DocTypeMigrationStep.rename({required this.from, required this.to})
      : operation = 'renameField',
        field = null,
        value = null;

  const DocTypeMigrationStep.setDefault({
    required this.field,
    required this.value,
  })  : operation = 'setDefault',
        from = null,
        to = null;

  final String operation;
  final String? from;
  final String? to;
  final String? field;
  final Object? value;

  factory DocTypeMigrationStep.fromJson(Map<String, dynamic> json) {
    final operation = requireString(json, 'op');
    if (operation == 'renameField') {
      if (json.keys.toSet().difference(const {'op', 'from', 'to'}).isNotEmpty) {
        throw const ContractError('INVALID_MIGRATION', 'Unknown rename key.');
      }
      final from = requireString(json, 'from');
      final to = requireString(json, 'to');
      if (!_fieldIdentifier.hasMatch(from) ||
          !_fieldIdentifier.hasMatch(to) ||
          from == to) {
        throw const ContractError('INVALID_MIGRATION', 'Invalid field rename.');
      }
      return DocTypeMigrationStep.rename(from: from, to: to);
    }
    if (operation == 'setDefault') {
      if (json.keys.toSet().difference(const {
        'op',
        'field',
        'value',
      }).isNotEmpty) {
        throw const ContractError('INVALID_MIGRATION', 'Unknown default key.');
      }
      final field = requireString(json, 'field');
      final value = json['value'];
      if (!_fieldIdentifier.hasMatch(field) ||
          value == null ||
          value is List ||
          value is Map ||
          (value is num && !value.isFinite) ||
          !(value is String || value is num || value is bool)) {
        throw const ContractError(
          'INVALID_MIGRATION',
          'A field default must be a non-null JSON scalar.',
        );
      }
      return DocTypeMigrationStep.setDefault(field: field, value: value);
    }
    throw const ContractError(
      'INVALID_MIGRATION',
      'Unsupported migration operation.',
    );
  }

  Map<String, dynamic> toJson() => switch (operation) {
        'renameField' => {'op': operation, 'from': from, 'to': to},
        'setDefault' => {'op': operation, 'field': field, 'value': value},
        _ => throw StateError('Unsupported migration operation: $operation'),
      };
}

final RegExp _fieldIdentifier = RegExp(r'^[a-z][a-z0-9_]{0,79}$');

/// Checks that an upgrade preserves all existing values and that any newly
/// required field can be populated by the trusted migration DSL.
void validateDocTypeUpgrade(
  DocTypeDefinition previous,
  DocTypeDefinition next, {
  // Opt in only at a storage boundary that recomputes and validates every
  // existing record before committing the schema and data atomically.
  bool recomputeNewDerivedFields = false,
}) {
  final path = <DocTypeMigration>[];
  final migrationsByFrom = {
    for (final migration in next.migrations) migration.fromVersion: migration,
  };
  var cursor = previous.schemaVersion;
  while (cursor < next.schemaVersion && migrationsByFrom.containsKey(cursor)) {
    final migration = migrationsByFrom[cursor]!;
    path.add(migration);
    cursor = migration.toVersion;
  }
  if (cursor != previous.schemaVersion && cursor != next.schemaVersion) {
    throw const ContractError(
      'INVALID_MIGRATION_CHAIN',
      'Schema migrations must form a consecutive path from the installed version.',
    );
  }
  if (path.isNotEmpty && cursor != next.schemaVersion) {
    throw const ContractError(
      'INVALID_MIGRATION_CHAIN',
      'Schema migrations do not reach the new schema version.',
    );
  }

  final names = previous.fields.map((field) => field.name).toSet();
  final renamed = <String, String>{
    for (final field in previous.fields) field.name: field.name,
  };
  final defaults = <String, Object>{};
  for (final migration in path) {
    for (final step in migration.steps) {
      if (step.operation == 'renameField') {
        final source = step.from!;
        final destination = step.to!;
        if (!names.contains(source) || names.contains(destination)) {
          throw ContractError(
            'INVALID_MIGRATION',
            'Cannot safely rename $source to $destination in schema version ${migration.fromVersion}.',
          );
        }
        names.remove(source);
        names.add(destination);
        for (final original in renamed.keys.toList()) {
          if (renamed[original] == source) renamed[original] = destination;
        }
      } else {
        final field = step.field!;
        if (!next.fields.any((definition) => definition.name == field)) {
          throw ContractError(
            'INVALID_MIGRATION',
            'Default target $field is absent from the new schema.',
          );
        }
        defaults[field] = step.value!;
      }
    }
  }

  final nextByName = {for (final field in next.fields) field.name: field};
  final oldByName = {for (final field in previous.fields) field.name: field};
  for (final old in previous.fields) {
    final targetName = renamed[old.name]!;
    final updated = nextByName[targetName];
    if (updated == null) {
      throw ContractError(
        'DESTRUCTIVE_SCHEMA_CHANGE',
        'Removing ${old.name} requires a supported rename migration.',
      );
    }
    if (updated.type != old.type || updated.referenceTo != old.referenceTo) {
      throw ContractError(
        'DESTRUCTIVE_SCHEMA_CHANGE',
        'Changing the type or relation of ${old.name} requires a data conversion that is not supported.',
      );
    }
    if (!_constraintsWidened(old, updated)) {
      throw ContractError(
        'DESTRUCTIVE_SCHEMA_CHANGE',
        'Tightening constraints for ${old.name} could invalidate saved values.',
      );
    }
    if (!old.required &&
        updated.required &&
        !defaults.containsKey(targetName)) {
      throw ContractError(
        'DESTRUCTIVE_SCHEMA_CHANGE',
        'Making ${targetName} required needs a validated setDefault migration.',
      );
    }
  }
  for (final field in next.fields) {
    final derivesOnUpgrade = recomputeNewDerivedFields &&
        field.readOnly &&
        field.calculation != null;
    if (!names.contains(field.name) &&
        field.required &&
        !derivesOnUpgrade &&
        !defaults.containsKey(field.name)) {
      throw ContractError(
        'DESTRUCTIVE_SCHEMA_CHANGE',
        'New required field ${field.name} needs a validated setDefault migration.',
      );
    }
    final defaultValue = defaults[field.name];
    if (defaultValue != null && field.validate(defaultValue) != null) {
      throw ContractError(
        'INVALID_MIGRATION',
        'Default value does not satisfy field ${field.name}.',
      );
    }
  }
  // Prevent accidental schema-field replacement after a rename.
  if (nextByName.keys.toSet().difference(names).any(oldByName.containsKey)) {
    throw const ContractError(
      'INVALID_MIGRATION',
      'Invalid field rename path.',
    );
  }
}

Map<String, dynamic> applyDocTypeMigrations(
  Map<String, dynamic> values,
  List<DocTypeMigration> migrations, {
  required int fromVersion,
  required int toVersion,
}) {
  if (fromVersion > toVersion) {
    throw const ContractError(
      'SCHEMA_VERSION_DOWNGRADE',
      'Saved records cannot use a schema newer than the package definition.',
    );
  }
  final current = Map<String, dynamic>.from(values);
  final path = migrations
      .where(
        (migration) =>
            migration.fromVersion >= fromVersion &&
            migration.toVersion <= toVersion,
      )
      .toList()
    ..sort((left, right) => left.fromVersion.compareTo(right.fromVersion));
  var cursor = fromVersion;
  for (final migration in path) {
    if (migration.fromVersion != cursor) {
      throw const ContractError(
        'INVALID_MIGRATION_CHAIN',
        'Migration path has a gap.',
      );
    }
    for (final step in migration.steps) {
      if (step.operation == 'renameField') {
        if (current.containsKey(step.to) && current.containsKey(step.from)) {
          throw ContractError(
            'MIGRATION_CONFLICT',
            'Record contains both ${step.from} and ${step.to}.',
          );
        }
        if (current.containsKey(step.from)) {
          current[step.to!] = current.remove(step.from);
        }
      } else if (!current.containsKey(step.field) ||
          current[step.field] == null) {
        current[step.field!] = step.value;
      }
    }
    cursor = migration.toVersion;
  }
  if (path.isNotEmpty && cursor != toVersion) {
    throw const ContractError(
      'INVALID_MIGRATION_CHAIN',
      'Migration path is incomplete.',
    );
  }
  return current;
}

bool _constraintsWidened(FieldDefinition old, FieldDefinition updated) {
  return (updated.minValue == null ||
          (old.minValue != null && updated.minValue! <= old.minValue!)) &&
      (updated.maxValue == null ||
          (old.maxValue != null && updated.maxValue! >= old.maxValue!)) &&
      (updated.precision == null ||
          (old.precision != null && updated.precision! >= old.precision!)) &&
      (updated.minLength == null ||
          (old.minLength != null && updated.minLength! <= old.minLength!)) &&
      (updated.maxLength == null ||
          (old.maxLength != null && updated.maxLength! >= old.maxLength!)) &&
      updated.enumValues.toSet().containsAll(old.enumValues);
}

class DocTypeRegistry {
  final Map<String, DocTypeDefinition> _types = {};

  void validateRegistrations(List<DocTypeDefinition> definitions) {
    final seen = <String>{};
    for (final docType in definitions) {
      if (!seen.add(docType.name) || _types.containsKey(docType.name)) {
        throw ContractError('DUPLICATE_DOCTYPE', docType.name);
      }
    }
  }

  void register(DocTypeDefinition docType) {
    validateRegistrations([docType]);
    _types[docType.name] = docType;
  }

  void registerAll(List<DocTypeDefinition> definitions) {
    validateRegistrations(definitions);
    for (final docType in definitions) {
      _types[docType.name] = docType;
    }
  }

  DocTypeDefinition? get(String name) => _types[name];
  List<DocTypeDefinition> get all => List.unmodifiable(_types.values);
}
