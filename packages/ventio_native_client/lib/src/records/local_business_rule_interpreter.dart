import 'package:ventio_core/ventio_core.dart';

final _aliasPattern = RegExp(r'^[a-z][a-z0-9_-]{0,63}$');
final _docTypePattern = RegExp(r'^[A-Z][A-Za-z0-9_]{0,79}$');
final _fieldPattern = RegExp(r'^[a-z][A-Za-z0-9_]{0,79}$');

/// Immutable result from evaluating a bounded Core plan over already
/// authorized record snapshots. Patches are empty when the top-level
/// condition is false. A failed assertion throws a bounded typed exception.
class LocalBusinessRuleEvaluation {
  LocalBusinessRuleEvaluation({
    required this.conditionMatched,
    required Map<String, Map<String, dynamic>> patchesByAlias,
  }) : patchesByAlias = Map.unmodifiable({
         for (final entry in patchesByAlias.entries)
           entry.key: Map<String, dynamic>.unmodifiable(entry.value),
       });

  final bool conditionMatched;

  /// Final value per alias/field. Both map levels retain first declaration
  /// order; later assignments to a field replace its value deterministically.
  final Map<String, Map<String, dynamic>> patchesByAlias;
}

class LocalBusinessRuleEvaluationException implements Exception {
  const LocalBusinessRuleEvaluationException(this.code, this.message);

  final String code;
  final String message;

  @override
  String toString() => 'LocalBusinessRuleEvaluationException($code, $message)';
}

/// Pure interpreter for the finite, typed S071 Core plan. This class has no
/// storage, permission, transaction, I/O, or mutation dependencies.
class LocalBusinessRuleInterpreter {
  const LocalBusinessRuleInterpreter();

  LocalBusinessRuleEvaluation evaluate(
    ValidatedBusinessRulePlan plan,
    Map<String, Map<String, dynamic>> recordsByAlias,
  ) {
    final snapshots = _freezeSnapshots(recordsByAlias);
    _validatePlan(plan, snapshots, _EvaluationBudget());
    final budget = _EvaluationBudget();

    final condition = _evaluateExpression(plan.condition, snapshots, budget, 1);
    if (condition is! bool) {
      _invalidSnapshot('The top-level condition did not produce a boolean.');
    }
    if (!condition) {
      return LocalBusinessRuleEvaluation(
        conditionMatched: false,
        patchesByAlias: const {},
      );
    }

    final pending = <String, Map<String, dynamic>>{};
    for (final operation in plan.operations) {
      switch (operation) {
        case TypedBusinessRuleAssert(:final condition, :final errorCode):
          final value = _evaluateExpression(condition, snapshots, budget, 1);
          if (value is! bool) {
            _invalidPlan('An assert condition did not produce a boolean.');
          }
          if (!value) {
            throw LocalBusinessRuleEvaluationException(
              errorCode,
              'A business rule assertion failed.',
            );
          }
          break;
        case TypedBusinessRuleSetField(:final target, :final value):
          final resolved = _evaluateExpression(value, snapshots, budget, 1);
          pending.putIfAbsent(
            target.recordAlias,
            () => <String, dynamic>{},
          )[target.fieldName] = resolved;
          break;
      }
    }
    return LocalBusinessRuleEvaluation(
      conditionMatched: true,
      patchesByAlias: pending,
    );
  }
}

class _EvaluationBudget {
  int nodes = 0;

  void consumeNode(int depth) {
    if (depth > maxBusinessRuleExpressionDepth ||
        ++nodes > maxBusinessRuleExpressionNodes) {
      _invalidPlan('The validated plan exceeds interpreter bounds.');
    }
  }
}

Map<String, Map<String, Object?>> _freezeSnapshots(
  Map<String, Map<String, Object?>> snapshotsByAlias,
) {
  if (snapshotsByAlias.isEmpty ||
      snapshotsByAlias.length > maxBusinessRuleResources) {
    _invalidSnapshot('The record snapshot set is empty or exceeds its bound.');
  }
  final frozen = <String, Map<String, Object?>>{};
  for (final entry in snapshotsByAlias.entries) {
    if (!_aliasPattern.hasMatch(entry.key) ||
        entry.value.length > maxBusinessRuleFieldsPerResource) {
      _invalidSnapshot('A record snapshot exceeds its bound.');
    }
    final values = <String, Object?>{};
    for (final field in entry.value.entries) {
      if (!_fieldPattern.hasMatch(field.key)) {
        _invalidSnapshot('A record snapshot field name is invalid.');
      }
      values[field.key] = field.value;
    }
    frozen[entry.key] = Map.unmodifiable(values);
  }
  return Map.unmodifiable(frozen);
}

void _validatePlan(
  ValidatedBusinessRulePlan plan,
  Map<String, Map<String, Object?>> snapshots,
  _EvaluationBudget budget,
) {
  if (!_validIdentifier(plan.ruleId) ||
      plan.ruleVersion != 1 ||
      plan.operations.isEmpty ||
      plan.operations.length > maxBusinessRuleOperations) {
    _invalidPlan('Rule identity, version, or operation count is invalid.');
  }
  if (plan.condition.valueType != BusinessRuleValueType.boolean) {
    _invalidPlan('The top-level condition must have boolean type.');
  }
  _validateExpression(plan.condition, snapshots, budget, 1);
  for (final operation in plan.operations) {
    switch (operation) {
      case TypedBusinessRuleAssert(:final condition, :final errorCode):
        if (condition.valueType != BusinessRuleValueType.boolean ||
            !_validIdentifier(errorCode)) {
          _invalidPlan('An assert operation is malformed.');
        }
        _validateExpression(condition, snapshots, budget, 1);
        break;
      case TypedBusinessRuleSetField(
        :final target,
        :final value,
        :final permission,
      ):
        if (!_validPermission(permission) || !_validReference(target)) {
          _invalidPlan('A set-field operation is malformed.');
        }
        final targetValues = snapshots[target.recordAlias];
        if (targetValues == null ||
            !targetValues.containsKey(target.fieldName)) {
          _invalidSnapshot(
            'A set-field target is absent from its record snapshot.',
          );
        }
        _validateRuntimeValue(value.valueType, targetValues[target.fieldName]);
        _validateExpression(value, snapshots, budget, 1);
        break;
    }
  }
}

void _validateExpression(
  TypedBusinessRuleExpression expression,
  Map<String, Map<String, Object?>> snapshots,
  _EvaluationBudget budget,
  int depth,
) {
  budget.consumeNode(depth);
  final node = expression.node;
  if (expression.field != null) {
    if (!_validReference(expression.field!) ||
        node is! BusinessRuleFieldExpression ||
        node.reference != expression.field ||
        expression.literal != null ||
        expression.operator != null ||
        expression.arguments.isNotEmpty) {
      _invalidPlan('A typed field expression is malformed.');
    }
    final values = snapshots[expression.field!.recordAlias];
    if (values == null || !values.containsKey(expression.field!.fieldName)) {
      _invalidSnapshot('A referenced record or field is missing.');
    }
    _validateRuntimeValue(
      expression.valueType,
      values[expression.field!.fieldName],
    );
    return;
  }
  if (node is BusinessRuleLiteralExpression) {
    if (expression.valueType != node.type ||
        expression.literal != node.value ||
        expression.operator != null ||
        expression.arguments.isNotEmpty) {
      _invalidPlan('A typed literal expression is malformed.');
    }
    _validateRuntimeValue(expression.valueType, expression.literal);
    return;
  }
  if (node is! BusinessRuleCallExpression ||
      expression.operator != node.operator ||
      expression.arguments.length != node.arguments.length ||
      expression.arguments.length > 16 ||
      expression.literal != null) {
    _invalidPlan('A typed operator expression is malformed.');
  }
  for (var index = 0; index < expression.arguments.length; index++) {
    if (expression.arguments[index].node != node.arguments[index]) {
      _invalidPlan('The typed expression tree does not match its source node.');
    }
    _validateExpression(
      expression.arguments[index],
      snapshots,
      budget,
      depth + 1,
    );
  }
  if (expression.valueType != BusinessRuleValueType.boolean) {
    _invalidPlan('A boolean operator has an invalid result type.');
  }
  _validateOperatorShape(node.operator, expression.arguments);
}

void _validateOperatorShape(
  BusinessRuleOperator operator,
  List<TypedBusinessRuleExpression> arguments,
) {
  bool all(BusinessRuleValueType type) =>
      arguments.every((argument) => argument.valueType == type);
  final valid = switch (operator) {
    BusinessRuleOperator.and || BusinessRuleOperator.or =>
      arguments.length >= 2 &&
          arguments.length <= 16 &&
          all(BusinessRuleValueType.boolean),
    BusinessRuleOperator.not =>
      arguments.length == 1 && all(BusinessRuleValueType.boolean),
    BusinessRuleOperator.isNull => arguments.length == 1,
    BusinessRuleOperator.equal || BusinessRuleOperator.notEqual =>
      arguments.length == 2 &&
          arguments.first.valueType == arguments.last.valueType,
    BusinessRuleOperator.greaterThan ||
    BusinessRuleOperator.greaterThanOrEqual ||
    BusinessRuleOperator.lessThan ||
    BusinessRuleOperator.lessThanOrEqual =>
      arguments.length == 2 &&
          arguments.first.valueType == arguments.last.valueType &&
          const {
            BusinessRuleValueType.integer,
            BusinessRuleValueType.decimal,
            BusinessRuleValueType.date,
            BusinessRuleValueType.datetime,
          }.contains(arguments.first.valueType),
    BusinessRuleOperator.contains =>
      arguments.length == 2 && all(BusinessRuleValueType.text),
  };
  if (!valid) _invalidPlan('An operator does not match the Core type rules.');
}

Object? _evaluateExpression(
  TypedBusinessRuleExpression expression,
  Map<String, Map<String, Object?>> snapshots,
  _EvaluationBudget budget,
  int depth,
) {
  budget.consumeNode(depth);
  if (expression.field != null) {
    final values = snapshots[expression.field!.recordAlias];
    if (values == null || !values.containsKey(expression.field!.fieldName)) {
      _invalidSnapshot('A referenced record or field is missing.');
    }
    final value = values[expression.field!.fieldName];
    _validateRuntimeValue(expression.valueType, value);
    return value;
  }
  if (expression.node is BusinessRuleLiteralExpression) {
    _validateRuntimeValue(expression.valueType, expression.literal);
    return expression.literal;
  }
  final operator = expression.operator;
  if (operator == null) _invalidPlan('An expression has no operator.');
  // Evaluate every operand, even for and/or, so a missing or malformed value
  // cannot be hidden behind a short-circuit result.
  final arguments = [
    for (final argument in expression.arguments)
      _evaluateExpression(argument, snapshots, budget, depth + 1),
  ];
  switch (operator) {
    case BusinessRuleOperator.and:
      if (arguments.any((value) => value is! bool)) {
        _invalidSnapshot('A logical operand is null or not a boolean.');
      }
      return arguments.every((value) => value == true);
    case BusinessRuleOperator.or:
      if (arguments.any((value) => value is! bool)) {
        _invalidSnapshot('A logical operand is null or not a boolean.');
      }
      return arguments.any((value) => value == true);
    case BusinessRuleOperator.not:
      final value = arguments.single;
      if (value is! bool) {
        _invalidSnapshot('A logical operand is null or not a boolean.');
      }
      return !value;
    case BusinessRuleOperator.isNull:
      return arguments.single == null;
    case BusinessRuleOperator.equal:
      return _equal(
        arguments.first,
        arguments.last,
        expression.arguments.first.valueType,
      );
    case BusinessRuleOperator.notEqual:
      return !_equal(
        arguments.first,
        arguments.last,
        expression.arguments.first.valueType,
      );
    case BusinessRuleOperator.greaterThan:
      return _compare(
            arguments.first,
            arguments.last,
            expression.arguments.first.valueType,
          ) >
          0;
    case BusinessRuleOperator.greaterThanOrEqual:
      return _compare(
            arguments.first,
            arguments.last,
            expression.arguments.first.valueType,
          ) >=
          0;
    case BusinessRuleOperator.lessThan:
      return _compare(
            arguments.first,
            arguments.last,
            expression.arguments.first.valueType,
          ) <
          0;
    case BusinessRuleOperator.lessThanOrEqual:
      return _compare(
            arguments.first,
            arguments.last,
            expression.arguments.first.valueType,
          ) <=
          0;
    case BusinessRuleOperator.contains:
      final container = arguments.first;
      final search = arguments.last;
      return container is String && search is String
          ? container.contains(search)
          : false;
  }
}

bool _equal(Object? left, Object? right, BusinessRuleValueType type) {
  if (left == null || right == null) return left == null && right == null;
  if (type == BusinessRuleValueType.datetime) {
    return DateTime.parse(left as String).toUtc() ==
        DateTime.parse(right as String).toUtc();
  }
  if (type == BusinessRuleValueType.decimal) {
    return (left as num).compareTo(right as num) == 0;
  }
  return left == right;
}

int _compare(Object? left, Object? right, BusinessRuleValueType type) {
  if (left == null || right == null) {
    _invalidSnapshot('Ordered comparisons cannot use null values.');
  }
  return switch (type) {
    BusinessRuleValueType.integer => (left as int).compareTo(right as int),
    BusinessRuleValueType.decimal => (left as num).compareTo(right as num),
    BusinessRuleValueType.date => (left as String).compareTo(right as String),
    BusinessRuleValueType.datetime => DateTime.parse(
      left as String,
    ).toUtc().compareTo(DateTime.parse(right as String).toUtc()),
    _ => throw const LocalBusinessRuleEvaluationException(
      'INVALID_BUSINESS_RULE_PLAN',
      'The ordered comparison type is unsupported.',
    ),
  };
}

void _validateRuntimeValue(BusinessRuleValueType type, Object? value) {
  if (value == null) return;
  final valid = switch (type) {
    BusinessRuleValueType.boolean => value is bool,
    BusinessRuleValueType.integer =>
      value is int && value.abs() <= 1000000000000,
    BusinessRuleValueType.decimal =>
      value is num && value.isFinite && value.abs() <= 1000000000000,
    BusinessRuleValueType.text ||
    BusinessRuleValueType.longText => value is String && value.length <= 4096,
    BusinessRuleValueType.date => value is String && _validDate(value),
    BusinessRuleValueType.datetime =>
      value is String && value.length <= 40 && DateTime.tryParse(value) != null,
    BusinessRuleValueType.enumeration ||
    BusinessRuleValueType.reference => value is String && value.length <= 128,
  };
  if (!valid) {
    _invalidSnapshot('A record value does not match its validated field type.');
  }
}

bool _validDate(String value) {
  if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value)) return false;
  final parts = value.split('-').map(int.parse).toList(growable: false);
  final date = DateTime.utc(parts[0], parts[1], parts[2]);
  return date.year == parts[0] &&
      date.month == parts[1] &&
      date.day == parts[2];
}

bool _validIdentifier(String value) =>
    RegExp(r'^[a-z][a-z0-9_-]{0,63}$').hasMatch(value);

bool _validReference(BusinessRuleFieldReference reference) =>
    _aliasPattern.hasMatch(reference.recordAlias) &&
    isValidModuleId(reference.moduleId) &&
    _docTypePattern.hasMatch(reference.docTypeName) &&
    _fieldPattern.hasMatch(reference.fieldName);

bool _validPermission(String value) =>
    RegExp(r'^[a-z][a-z0-9_]*(\.[a-z][a-z0-9_]*){2,}$').hasMatch(value);

Never _invalidPlan(String message) =>
    throw LocalBusinessRuleEvaluationException(
      'INVALID_BUSINESS_RULE_PLAN',
      message,
    );

Never _invalidSnapshot(String message) =>
    throw LocalBusinessRuleEvaluationException(
      'INVALID_BUSINESS_RULE_SNAPSHOT',
      message,
    );
