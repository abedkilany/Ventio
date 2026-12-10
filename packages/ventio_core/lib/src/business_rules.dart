import 'contracts.dart';
import 'metadata.dart';

const int maxBusinessRuleExpressionNodes = 256;
const int maxBusinessRuleExpressionDepth = 16;
const int maxBusinessRuleOperations = 32;
const int maxBusinessRuleResources = 32;
const int maxBusinessRuleFieldsPerResource = 256;

final _ruleIdentifier = RegExp(r'^[a-z][a-z0-9_-]{0,63}$');
final _ruleDocTypeIdentifier = RegExp(r'^[A-Z][A-Za-z0-9_]{0,79}$');
final _ruleFieldIdentifier = RegExp(r'^[a-z][A-Za-z0-9_]{0,79}$');
final _rulePermission = RegExp(r'^[a-z][a-z0-9_]*(\.[a-z][a-z0-9_]*){2,}$');
final _ruleDate = RegExp(r'^\d{4}-\d{2}-\d{2}$');

/// Scalar types admitted by the portable rule expression language.
/// Table fields, executable expressions, and unknown metadata types are out.
enum BusinessRuleValueType {
  boolean,
  text,
  longText,
  integer,
  decimal,
  date,
  datetime,
  enumeration,
  reference;

  String get wireName => switch (this) {
        BusinessRuleValueType.boolean => 'boolean',
        BusinessRuleValueType.text => 'text',
        BusinessRuleValueType.longText => 'long_text',
        BusinessRuleValueType.integer => 'integer',
        BusinessRuleValueType.decimal => 'decimal',
        BusinessRuleValueType.date => 'date',
        BusinessRuleValueType.datetime => 'datetime',
        BusinessRuleValueType.enumeration => 'enum',
        BusinessRuleValueType.reference => 'reference',
      };

  static BusinessRuleValueType? fromFieldType(String value) => switch (value) {
        'boolean' => BusinessRuleValueType.boolean,
        'text' => BusinessRuleValueType.text,
        'long_text' => BusinessRuleValueType.longText,
        'integer' => BusinessRuleValueType.integer,
        'decimal' => BusinessRuleValueType.decimal,
        'date' => BusinessRuleValueType.date,
        'datetime' => BusinessRuleValueType.datetime,
        'enum' => BusinessRuleValueType.enumeration,
        'reference' => BusinessRuleValueType.reference,
        _ => null,
      };
}

/// Bounded finite operator catalog. No member names, scripts, SQL, or dynamic
/// function lookup are accepted by the reader.
enum BusinessRuleOperator {
  and,
  or,
  not,
  equal,
  notEqual,
  greaterThan,
  greaterThanOrEqual,
  lessThan,
  lessThanOrEqual,
  contains,
  isNull;

  String get wireName => switch (this) {
        BusinessRuleOperator.and => 'and',
        BusinessRuleOperator.or => 'or',
        BusinessRuleOperator.not => 'not',
        BusinessRuleOperator.equal => 'eq',
        BusinessRuleOperator.notEqual => 'neq',
        BusinessRuleOperator.greaterThan => 'gt',
        BusinessRuleOperator.greaterThanOrEqual => 'gte',
        BusinessRuleOperator.lessThan => 'lt',
        BusinessRuleOperator.lessThanOrEqual => 'lte',
        BusinessRuleOperator.contains => 'contains',
        BusinessRuleOperator.isNull => 'isNull',
      };

  static BusinessRuleOperator? parse(Object? value) => switch (value) {
        'and' => BusinessRuleOperator.and,
        'or' => BusinessRuleOperator.or,
        'not' => BusinessRuleOperator.not,
        'eq' => BusinessRuleOperator.equal,
        'neq' => BusinessRuleOperator.notEqual,
        'gt' => BusinessRuleOperator.greaterThan,
        'gte' => BusinessRuleOperator.greaterThanOrEqual,
        'lt' => BusinessRuleOperator.lessThan,
        'lte' => BusinessRuleOperator.lessThanOrEqual,
        'contains' => BusinessRuleOperator.contains,
        'isNull' => BusinessRuleOperator.isNull,
        _ => null,
      };
}

/// A stable reference to one named record binding and one field.
class BusinessRuleFieldReference {
  const BusinessRuleFieldReference({
    required this.recordAlias,
    required this.moduleId,
    required this.docTypeName,
    required this.fieldName,
  });

  final String recordAlias;
  final String moduleId;
  final String docTypeName;
  final String fieldName;

  factory BusinessRuleFieldReference.fromJson(Object? value) {
    final json = requireMap(value, 'field');
    _rejectUnknownKeys(json, const {'record', 'moduleId', 'docType', 'field'});
    final result = BusinessRuleFieldReference(
      recordAlias: requireString(json, 'record'),
      moduleId: requireString(json, 'moduleId'),
      docTypeName: requireString(json, 'docType'),
      fieldName: requireString(json, 'field'),
    );
    if (!_ruleIdentifier.hasMatch(result.recordAlias) ||
        !isValidModuleId(result.moduleId) ||
        !_ruleDocTypeIdentifier.hasMatch(result.docTypeName) ||
        !_ruleFieldIdentifier.hasMatch(result.fieldName)) {
      throw const ContractError(
        'INVALID_BUSINESS_RULE',
        'A field reference is invalid.',
      );
    }
    return result;
  }

  Map<String, dynamic> toJson() => {
        'record': recordAlias,
        'moduleId': moduleId,
        'docType': docTypeName,
        'field': fieldName,
      };

  @override
  bool operator ==(Object other) =>
      other is BusinessRuleFieldReference &&
      other.recordAlias == recordAlias &&
      other.moduleId == moduleId &&
      other.docTypeName == docTypeName &&
      other.fieldName == fieldName;

  @override
  int get hashCode =>
      Object.hash(recordAlias, moduleId, docTypeName, fieldName);
}

sealed class BusinessRuleExpression {
  const BusinessRuleExpression();

  factory BusinessRuleExpression.fromJson(Object? value) =>
      BusinessRuleExpression._fromJson(value, 1);

  static BusinessRuleExpression _fromJson(Object? value, int depth) {
    if (depth > maxBusinessRuleExpressionDepth) {
      _invalidRule('Rule expression depth limit exceeded.');
    }
    final json = requireMap(value, 'expression');
    if (json.length == 1 && json.containsKey('field')) {
      return BusinessRuleFieldExpression(
        BusinessRuleFieldReference.fromJson(json['field']),
      );
    }
    if (json.length == 1 && json.containsKey('literal')) {
      final literal = requireMap(json['literal'], 'literal');
      _rejectUnknownKeys(literal, const {'type', 'value'});
      final type = BusinessRuleValueType.fromFieldType(
        requireString(literal, 'type'),
      );
      if (type == null) _invalidRule('Literal type is not supported.');
      return BusinessRuleLiteralExpression(type, literal['value']);
    }
    if (json.length == 2 &&
        json.containsKey('op') &&
        json.containsKey('args')) {
      final operator = BusinessRuleOperator.parse(json['op']);
      final rawArgs = json['args'];
      if (operator == null || rawArgs is! List) {
        _invalidRule('Expression operator or argument list is invalid.');
      }
      if (rawArgs.length > 16) _invalidRule('Too many operator arguments.');
      return BusinessRuleCallExpression(
        operator,
        rawArgs.map(
          (item) => BusinessRuleExpression._fromJson(item, depth + 1),
        ),
      );
    }
    _invalidRule('Expression shape is unknown or ambiguous.');
  }

  Map<String, dynamic> toJson();
}

class BusinessRuleFieldExpression extends BusinessRuleExpression {
  const BusinessRuleFieldExpression(this.reference);
  final BusinessRuleFieldReference reference;

  @override
  Map<String, dynamic> toJson() => {'field': reference.toJson()};
}

class BusinessRuleLiteralExpression extends BusinessRuleExpression {
  const BusinessRuleLiteralExpression(this.type, this.value);
  final BusinessRuleValueType type;
  final Object? value;

  @override
  Map<String, dynamic> toJson() => {
        'literal': {'type': type.wireName, 'value': value},
      };
}

class BusinessRuleCallExpression extends BusinessRuleExpression {
  BusinessRuleCallExpression(
    this.operator,
    Iterable<BusinessRuleExpression> arguments,
  ) : arguments = List.unmodifiable(arguments);

  final BusinessRuleOperator operator;
  final List<BusinessRuleExpression> arguments;

  @override
  Map<String, dynamic> toJson() => {
        'op': operator.wireName,
        'args': arguments.map((argument) => argument.toJson()).toList(),
      };
}

sealed class BusinessRuleOperation {
  const BusinessRuleOperation();

  factory BusinessRuleOperation.fromJson(Object? value) {
    final json = requireMap(value, 'operation');
    final kind = requireString(json, 'kind');
    return switch (kind) {
      'assert' => _parseAssertOperation(json),
      'setField' => _parseSetFieldOperation(json),
      _ => throw const ContractError(
          'UNSAFE_BUSINESS_RULE_OPERATION',
          'The requested business rule operation is not supported.',
        ),
    };
  }

  Map<String, dynamic> toJson();
}

class BusinessRuleAssertOperation extends BusinessRuleOperation {
  const BusinessRuleAssertOperation(this.condition, this.errorCode);
  final BusinessRuleExpression condition;
  final String errorCode;

  @override
  Map<String, dynamic> toJson() => {
        'kind': 'assert',
        'condition': condition.toJson(),
        'errorCode': errorCode,
      };
}

class BusinessRuleSetFieldOperation extends BusinessRuleOperation {
  const BusinessRuleSetFieldOperation({
    required this.target,
    required this.value,
    required this.permission,
  });
  final BusinessRuleFieldReference target;
  final BusinessRuleExpression value;
  final String permission;

  @override
  Map<String, dynamic> toJson() => {
        'kind': 'setField',
        'target': target.toJson(),
        'value': value.toJson(),
        'permission': permission,
      };
}

/// A named resource binding exposed to validation; only its declared fields
/// are referenceable. Authorization and row resolution remain Native work.
class BusinessRuleResourceDefinition {
  BusinessRuleResourceDefinition({
    required this.recordAlias,
    required this.moduleId,
    required this.docTypeName,
    required Iterable<BusinessRuleFieldDefinition> fields,
  }) : fields = List.unmodifiable(fields) {
    if (!_ruleIdentifier.hasMatch(recordAlias) ||
        !isValidModuleId(moduleId) ||
        !_ruleDocTypeIdentifier.hasMatch(docTypeName) ||
        this.fields.isEmpty ||
        this.fields.length > maxBusinessRuleFieldsPerResource) {
      _invalidRule('A resource declaration is invalid or exceeds its bounds.');
    }
    if (this.fields.map((field) => field.name).toSet().length !=
        this.fields.length) {
      _invalidRule('Resource field names must be unique.');
    }
  }

  final String recordAlias;
  final String moduleId;
  final String docTypeName;
  final List<BusinessRuleFieldDefinition> fields;

  BusinessRuleFieldDefinition? field(String name) {
    for (final item in fields) {
      if (item.name == name) return item;
    }
    return null;
  }

  factory BusinessRuleResourceDefinition.fromDocType({
    required String recordAlias,
    required String moduleId,
    required DocTypeDefinition definition,
  }) =>
      BusinessRuleResourceDefinition(
        recordAlias: recordAlias,
        moduleId: moduleId,
        docTypeName: definition.name,
        fields: definition.fields.map(BusinessRuleFieldDefinition.fromField),
      );
}

class BusinessRuleFieldDefinition {
  BusinessRuleFieldDefinition({
    required this.name,
    required this.type,
    required this.writable,
    Iterable<String> enumValues = const [],
  }) : enumValues = List.unmodifiable(enumValues) {
    if (!_ruleFieldIdentifier.hasMatch(name) ||
        BusinessRuleValueType.fromFieldType(type) == null ||
        this.enumValues.length > 256 ||
        this.enumValues.toSet().length != this.enumValues.length) {
      _invalidRule('A rule field declaration is invalid.');
    }
    if (type == 'enum' && this.enumValues.isEmpty) {
      _invalidRule('Enum fields must declare allowed values.');
    }
    if (type != 'enum' && this.enumValues.isNotEmpty) {
      _invalidRule('Only enum fields can declare enum values.');
    }
  }

  final String name;
  final String type;
  final bool writable;
  final List<String> enumValues;

  BusinessRuleValueType get valueType =>
      BusinessRuleValueType.fromFieldType(type)!;

  factory BusinessRuleFieldDefinition.fromField(FieldDefinition field) =>
      BusinessRuleFieldDefinition(
        name: field.name,
        type: field.type,
        writable: !field.readOnly && field.calculation == null,
        enumValues: field.enumValues,
      );
}

/// Versioned, finite rule program. Loading does syntactic/bounds checks;
/// schema-aware type checking is explicit in [BusinessRuleValidator].
class BusinessRuleDefinition {
  BusinessRuleDefinition({
    required this.id,
    required this.version,
    required this.condition,
    required Iterable<BusinessRuleOperation> operations,
  }) : operations = List.unmodifiable(operations) {
    if (!_ruleIdentifier.hasMatch(id) ||
        version != 1 ||
        this.operations.isEmpty ||
        this.operations.length > maxBusinessRuleOperations) {
      _invalidRule('Rule identity, version, or operation count is invalid.');
    }
    var nodes = _nodeCount(condition, 1);
    for (final operation in this.operations) {
      nodes += switch (operation) {
        BusinessRuleAssertOperation(:final condition) => _nodeCount(
            condition,
            1,
          ),
        BusinessRuleSetFieldOperation(:final value) => _nodeCount(value, 1),
      };
    }
    if (nodes > maxBusinessRuleExpressionNodes) {
      _invalidRule('Rule expression node limit exceeded.');
    }
  }

  final String id;
  final int version;
  final BusinessRuleExpression condition;
  final List<BusinessRuleOperation> operations;

  factory BusinessRuleDefinition.fromJson(Map<String, dynamic> json) {
    _rejectUnknownKeys(json, const {
      'id',
      'version',
      'condition',
      'operations',
    });
    final version = requireInt(json, 'version', min: 1);
    final rawOperations = requireList(json, 'operations');
    if (rawOperations.length > maxBusinessRuleOperations) {
      _invalidRule('Rule operation limit exceeded.');
    }
    return BusinessRuleDefinition(
      id: requireString(json, 'id'),
      version: version,
      condition: BusinessRuleExpression.fromJson(json['condition']),
      operations: rawOperations.map(BusinessRuleOperation.fromJson),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'version': version,
        'condition': condition.toJson(),
        'operations':
            operations.map((operation) => operation.toJson()).toList(),
      };
}

class TypedBusinessRuleExpression {
  const TypedBusinessRuleExpression({
    required this.valueType,
    required this.node,
    this.field,
    this.literal,
    this.operator,
    this.arguments = const [],
  });

  final BusinessRuleValueType valueType;
  final BusinessRuleExpression node;
  final BusinessRuleFieldReference? field;
  final Object? literal;
  final BusinessRuleOperator? operator;
  final List<TypedBusinessRuleExpression> arguments;
}

sealed class TypedBusinessRuleOperation {
  const TypedBusinessRuleOperation();
}

class TypedBusinessRuleAssert extends TypedBusinessRuleOperation {
  const TypedBusinessRuleAssert(this.condition, this.errorCode);
  final TypedBusinessRuleExpression condition;
  final String errorCode;
}

class TypedBusinessRuleSetField extends TypedBusinessRuleOperation {
  const TypedBusinessRuleSetField({
    required this.target,
    required this.value,
    required this.permission,
  });
  final BusinessRuleFieldReference target;
  final TypedBusinessRuleExpression value;
  final String permission;
}

/// Immutable validated plan. It contains no adapter, code, SQL, transaction,
/// or authorization executor; Native must reauthorize and execute atomically.
class ValidatedBusinessRulePlan {
  ValidatedBusinessRulePlan({
    required this.ruleId,
    required this.ruleVersion,
    required this.condition,
    required Iterable<TypedBusinessRuleOperation> operations,
  }) : operations = List.unmodifiable(operations);

  final String ruleId;
  final int ruleVersion;
  final TypedBusinessRuleExpression condition;
  final List<TypedBusinessRuleOperation> operations;
}

class BusinessRuleValidator {
  BusinessRuleValidator(Iterable<BusinessRuleResourceDefinition> resources)
      : _resources = List.unmodifiable(resources) {
    if (_resources.isEmpty || _resources.length > maxBusinessRuleResources) {
      _invalidRule('The rule resource catalog is empty or exceeds its bound.');
    }
    if (_resources.map((resource) => resource.recordAlias).toSet().length !=
        _resources.length) {
      _invalidRule('Rule resource aliases must be unique.');
    }
  }

  final List<BusinessRuleResourceDefinition> _resources;

  ValidatedBusinessRulePlan validate(BusinessRuleDefinition rule) {
    final condition = _typeExpression(rule.condition, 1);
    if (condition.valueType != BusinessRuleValueType.boolean) {
      _invalidRule('The rule condition must be boolean.');
    }
    final operations = <TypedBusinessRuleOperation>[];
    for (final operation in rule.operations) {
      switch (operation) {
        case BusinessRuleAssertOperation(
            condition: final assertionCondition,
            errorCode: final errorCode,
          ):
          if (!_ruleIdentifier.hasMatch(errorCode)) {
            _invalidRule('Assertion error code is invalid.');
          }
          final typed = _typeExpression(assertionCondition, 1);
          if (typed.valueType != BusinessRuleValueType.boolean) {
            _invalidRule('An assertion condition must be boolean.');
          }
          operations.add(TypedBusinessRuleAssert(typed, errorCode));
          break;
        case BusinessRuleSetFieldOperation(
            :final target,
            :final value,
            :final permission,
          ):
          if (!_rulePermission.hasMatch(permission) ||
              permission.startsWith('platform.')) {
            _invalidRule(
              'A set-field permission is invalid or reserved for the platform.',
            );
          }
          final targetField = _resolve(target);
          if (!targetField.writable) {
            _invalidRule('Rules cannot write a protected field.');
          }
          final typed = _typeExpression(value, 1);
          if (typed.valueType != targetField.valueType) {
            _invalidRule('Set-field value type does not match its target.');
          }
          _validateEnumDomain(targetField, typed);
          operations.add(
            TypedBusinessRuleSetField(
              target: target,
              value: typed,
              permission: permission,
            ),
          );
          break;
      }
    }
    return ValidatedBusinessRulePlan(
      ruleId: rule.id,
      ruleVersion: rule.version,
      condition: condition,
      operations: operations,
    );
  }

  TypedBusinessRuleExpression _typeExpression(
    BusinessRuleExpression expression,
    int depth,
  ) {
    if (depth > maxBusinessRuleExpressionDepth) {
      _invalidRule('Rule expression depth limit exceeded.');
    }
    switch (expression) {
      case BusinessRuleFieldExpression(:final reference):
        final field = _resolve(reference);
        return TypedBusinessRuleExpression(
          valueType: field.valueType,
          node: expression,
          field: reference,
        );
      case BusinessRuleLiteralExpression(:final type, :final value):
        _validateLiteral(type, value);
        return TypedBusinessRuleExpression(
          valueType: type,
          node: expression,
          literal: value,
        );
      case BusinessRuleCallExpression(:final operator, :final arguments):
        final typedArgs = arguments
            .map((argument) => _typeExpression(argument, depth + 1))
            .toList(growable: false);
        final resultType = _operatorResult(operator, typedArgs);
        return TypedBusinessRuleExpression(
          valueType: resultType,
          node: expression,
          operator: operator,
          arguments: List.unmodifiable(typedArgs),
        );
    }
  }

  BusinessRuleFieldDefinition _resolve(BusinessRuleFieldReference reference) {
    for (final resource in _resources) {
      if (resource.recordAlias == reference.recordAlias &&
          resource.moduleId == reference.moduleId &&
          resource.docTypeName == reference.docTypeName) {
        final field = resource.field(reference.fieldName);
        if (field != null) return field;
      }
    }
    _invalidRule('A field reference is outside the declared resource catalog.');
  }

  void _validateEnumDomain(
    BusinessRuleFieldDefinition target,
    TypedBusinessRuleExpression value,
  ) {
    if (target.type != 'enum') return;
    if (value.literal != null && !target.enumValues.contains(value.literal)) {
      _invalidRule('Enum assignment is outside the target field domain.');
    }
    if (value.field != null) {
      final source = _resolve(value.field!);
      if (source.type != 'enum' ||
          !target.enumValues.toSet().containsAll(source.enumValues)) {
        _invalidRule('Enum source does not cover the target field domain.');
      }
    }
  }

  BusinessRuleValueType _operatorResult(
    BusinessRuleOperator operator,
    List<TypedBusinessRuleExpression> args,
  ) {
    bool all(BusinessRuleValueType type) =>
        args.every((arg) => arg.valueType == type);
    switch (operator) {
      case BusinessRuleOperator.and:
      case BusinessRuleOperator.or:
        if (args.length < 2 ||
            args.length > 16 ||
            !all(BusinessRuleValueType.boolean)) {
          _invalidRule('Logical operators require two to sixteen booleans.');
        }
        break;
      case BusinessRuleOperator.not:
        if (args.length != 1 || !all(BusinessRuleValueType.boolean)) {
          _invalidRule('not requires one boolean.');
        }
        break;
      case BusinessRuleOperator.isNull:
        if (args.length != 1) _invalidRule('isNull requires one value.');
        break;
      case BusinessRuleOperator.equal:
      case BusinessRuleOperator.notEqual:
        if (args.length != 2 || args[0].valueType != args[1].valueType) {
          _invalidRule('Equality requires two values of the same type.');
        }
        if (args[0].valueType == BusinessRuleValueType.enumeration) {
          _validateEnumComparison(args[0], args[1]);
          _validateEnumComparison(args[1], args[0]);
        }
        break;
      case BusinessRuleOperator.greaterThan:
      case BusinessRuleOperator.greaterThanOrEqual:
      case BusinessRuleOperator.lessThan:
      case BusinessRuleOperator.lessThanOrEqual:
        if (args.length != 2 ||
            args[0].valueType != args[1].valueType ||
            !const {
              BusinessRuleValueType.integer,
              BusinessRuleValueType.decimal,
              BusinessRuleValueType.date,
              BusinessRuleValueType.datetime,
            }.contains(args.first.valueType)) {
          _invalidRule('Ordered comparison types or arity are invalid.');
        }
        break;
      case BusinessRuleOperator.contains:
        if (args.length != 2 || !all(BusinessRuleValueType.text)) {
          _invalidRule('contains requires two short-text values.');
        }
        break;
    }
    return BusinessRuleValueType.boolean;
  }

  void _validateEnumComparison(
    TypedBusinessRuleExpression value,
    TypedBusinessRuleExpression other,
  ) {
    if (value.field == null || other.literal is! String) return;
    final field = _resolve(value.field!);
    if (!field.enumValues.contains(other.literal)) {
      _invalidRule('Enum comparison literal is outside the field domain.');
    }
  }
}

BusinessRuleAssertOperation _parseAssertOperation(Map<String, dynamic> json) {
  _rejectUnknownKeys(json, const {'kind', 'condition', 'errorCode'});
  return BusinessRuleAssertOperation(
    BusinessRuleExpression.fromJson(json['condition']),
    requireString(json, 'errorCode'),
  );
}

BusinessRuleSetFieldOperation _parseSetFieldOperation(
  Map<String, dynamic> json,
) {
  _rejectUnknownKeys(json, const {'kind', 'target', 'value', 'permission'});
  return BusinessRuleSetFieldOperation(
    target: BusinessRuleFieldReference.fromJson(json['target']),
    value: BusinessRuleExpression.fromJson(json['value']),
    permission: requireString(json, 'permission'),
  );
}

void _validateLiteral(BusinessRuleValueType type, Object? value) {
  final valid = switch (type) {
    BusinessRuleValueType.boolean => value is bool,
    BusinessRuleValueType.integer =>
      value is int && value.abs() <= 1000000000000,
    BusinessRuleValueType.decimal =>
      value is num && value.isFinite && value.abs() <= 1000000000000,
    BusinessRuleValueType.text ||
    BusinessRuleValueType.longText =>
      value is String && value.length <= 4096,
    BusinessRuleValueType.date =>
      value is String && _ruleDate.hasMatch(value) && _validDate(value),
    BusinessRuleValueType.datetime =>
      value is String && value.length <= 40 && DateTime.tryParse(value) != null,
    BusinessRuleValueType.enumeration => value is String && value.length <= 128,
    BusinessRuleValueType.reference => value is String && value.length <= 128,
  };
  if (!valid)
    _invalidRule('A literal value does not match its declared type or bound.');
}

bool _validDate(String value) {
  final parts = value.split('-').map(int.parse).toList(growable: false);
  final date = DateTime.utc(parts[0], parts[1], parts[2]);
  return date.year == parts[0] &&
      date.month == parts[1] &&
      date.day == parts[2];
}

int _nodeCount(BusinessRuleExpression expression, int depth) {
  if (depth > maxBusinessRuleExpressionDepth) {
    _invalidRule('Rule expression depth limit exceeded.');
  }
  return switch (expression) {
    BusinessRuleCallExpression(:final arguments) => 1 +
        arguments.fold<int>(
          0,
          (sum, child) => sum + _nodeCount(child, depth + 1),
        ),
    _ => 1,
  };
}

void _rejectUnknownKeys(Map<String, dynamic> json, Set<String> allowed) {
  if (json.keys.any((key) => !allowed.contains(key))) {
    _invalidRule('Unknown business rule properties are not allowed.');
  }
}

Never _invalidRule(String message) =>
    throw ContractError('INVALID_BUSINESS_RULE', message);
