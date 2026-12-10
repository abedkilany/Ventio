import 'business_rules.dart';
import 'condition_action_graph.dart';
import 'contracts.dart';

final _evaluationAlias = RegExp(r'^[a-z][a-z0-9_-]{0,63}$');
final _evaluationField = RegExp(r'^[a-z][A-Za-z0-9_]{0,79}$');
final _evaluationDate = RegExp(r'^\d{4}-\d{2}-\d{2}$');

const int maxConditionActionEvaluationNodes = maxConditionActionGraphNodes;
const int maxConditionActionEvaluationSnapshotFields =
    maxBusinessRuleExpressionNodes;

/// Pure result of walking one validated graph path.
///
/// [actionNodes] contains only actions reached along the selected true/false/
/// null branch edges, in execution order. It is a plan only: no action is
/// authorized, persisted, messaged, or executed by this evaluator.
class ConditionActionGraphEvaluation {
  ConditionActionGraphEvaluation._({
    required Iterable<String> visitedNodeIds,
    required Iterable<ConditionActionPerformNode> actionNodes,
    required this.terminalNodeId,
  })  : visitedNodeIds = List.unmodifiable(visitedNodeIds),
        actionNodes = List.unmodifiable(actionNodes);

  final List<String> visitedNodeIds;
  final List<ConditionActionPerformNode> actionNodes;
  final String terminalNodeId;
}

/// Deterministic, side-effect-free evaluator for a bounded Core graph.
///
/// Resource definitions provide field types for snapshot validation. Callers
/// must provide only values already authorized for the current identity; this
/// type performs no authorization and is not a persistence or execution API.
class ConditionActionGraphEvaluator {
  ConditionActionGraphEvaluator(
    Iterable<BusinessRuleResourceDefinition> resources,
  ) : _resources = List.unmodifiable(resources) {
    if (_resources.isEmpty ||
        _resources.length > maxBusinessRuleResources ||
        _resources.map((resource) => resource.recordAlias).toSet().length !=
            _resources.length) {
      _invalidEvaluation('The graph resource catalog is invalid.');
    }
    _resourcesByAlias = {
      for (final resource in _resources) resource.recordAlias: resource,
    };
  }

  final List<BusinessRuleResourceDefinition> _resources;
  late final Map<String, BusinessRuleResourceDefinition> _resourcesByAlias;

  ConditionActionGraphEvaluation evaluate({
    required ConditionActionGraph graph,
    required Map<String, Map<String, Object?>> snapshotsByAlias,
  }) {
    // Revalidate at the evaluation boundary so hand-built or stale inputs do
    // not bypass the Core graph/schema contract.
    final validatedGraph = ConditionActionGraphValidator(
      _resources,
    ).validate(graph).graph;
    final snapshots = _freezeSnapshots(snapshotsByAlias);
    final nodesById = {for (final node in validatedGraph.nodes) node.id: node};
    final visited = <String>[];
    final visitedSet = <String>{};
    final actions = <ConditionActionPerformNode>[];
    final budget = _EvaluationBudget();
    var currentNodeId = validatedGraph.entryNodeId;

    for (var step = 0; step < maxConditionActionEvaluationNodes; step++) {
      if (!visitedSet.add(currentNodeId)) {
        _invalidEvaluation('The selected graph path contains a cycle.');
      }
      final node = nodesById[currentNodeId];
      if (node == null) {
        _invalidEvaluation('The selected graph path has a missing node.');
      }
      visited.add(currentNodeId);
      switch (node) {
        case ConditionActionBranchNode(:final condition):
          final value = _evaluateExpression(condition, snapshots, budget, 1);
          if (value != null && value is! bool) {
            _invalidEvaluation('A branch condition is not boolean or null.');
          }
          currentNodeId = switch (value) {
            true => node.whenTrue,
            false => node.whenFalse,
            null => node.whenNull,
            _ => _invalidEvaluation(
                'A branch condition is not boolean or null.',
              ),
          };
          break;
        case ConditionActionPerformNode():
          actions.add(node);
          currentNodeId = node.next;
          break;
        case ConditionActionEndNode():
          return ConditionActionGraphEvaluation._(
            visitedNodeIds: visited,
            actionNodes: actions,
            terminalNodeId: node.id,
          );
      }
    }
    _invalidEvaluation('The selected graph path exceeds its node budget.');
  }

  Map<String, Map<String, Object?>> _freezeSnapshots(
    Map<String, Map<String, Object?>> snapshotsByAlias,
  ) {
    if (snapshotsByAlias.length > _resources.length ||
        snapshotsByAlias.length > maxBusinessRuleResources) {
      _invalidEvaluation('The snapshot set exceeds its resource bound.');
    }
    final frozen = <String, Map<String, Object?>>{};
    var totalFields = 0;
    for (final entry in snapshotsByAlias.entries) {
      final resource = _resourcesByAlias[entry.key];
      if (!_evaluationAlias.hasMatch(entry.key) ||
          resource == null ||
          entry.value.length > maxBusinessRuleFieldsPerResource ||
          totalFields + entry.value.length >
              maxConditionActionEvaluationSnapshotFields) {
        _invalidEvaluation('A snapshot alias or field count is invalid.');
      }
      totalFields += entry.value.length;
      final values = <String, Object?>{};
      for (final fieldEntry in entry.value.entries) {
        if (!_evaluationField.hasMatch(fieldEntry.key)) {
          _invalidEvaluation('A snapshot field name is invalid.');
        }
        final definition = resource.field(fieldEntry.key);
        if (definition == null) {
          _invalidEvaluation('A snapshot contains an undeclared field.');
        }
        _validateRuntimeValue(
          definition.valueType,
          fieldEntry.value,
          enumValues: definition.enumValues,
        );
        values[fieldEntry.key] = fieldEntry.value;
      }
      frozen[entry.key] = Map.unmodifiable(values);
    }
    return Map.unmodifiable(frozen);
  }

  Object? _evaluateExpression(
    BusinessRuleExpression expression,
    Map<String, Map<String, Object?>> snapshots,
    _EvaluationBudget budget,
    int depth,
  ) {
    budget.consumeNode(depth);
    switch (expression) {
      case BusinessRuleFieldExpression(:final reference):
        final resource = _resourcesByAlias[reference.recordAlias];
        if (resource == null ||
            resource.moduleId != reference.moduleId ||
            resource.docTypeName != reference.docTypeName) {
          _invalidEvaluation(
            'A condition field is outside its resource catalog.',
          );
        }
        final field = resource.field(reference.fieldName);
        final values = snapshots[reference.recordAlias];
        if (field == null ||
            values == null ||
            !values.containsKey(reference.fieldName)) {
          _invalidEvaluation('A condition snapshot field is unavailable.');
        }
        return values[reference.fieldName];
      case BusinessRuleLiteralExpression(:final value):
        return value;
      case BusinessRuleCallExpression(:final operator, :final arguments):
        // Evaluate every input so an invalid or missing value cannot be hidden
        // by a short-circuit path.
        final values = [
          for (final argument in arguments)
            _evaluateExpression(argument, snapshots, budget, depth + 1),
        ];
        switch (operator) {
          case BusinessRuleOperator.and:
            if (values.any((value) => value is! bool)) {
              _invalidEvaluation(
                'A logical condition contains null or non-boolean data.',
              );
            }
            return values.every((value) => value == true);
          case BusinessRuleOperator.or:
            if (values.any((value) => value is! bool)) {
              _invalidEvaluation(
                'A logical condition contains null or non-boolean data.',
              );
            }
            return values.any((value) => value == true);
          case BusinessRuleOperator.not:
            final value = values.single;
            if (value is! bool) {
              _invalidEvaluation(
                'A logical condition contains null or non-boolean data.',
              );
            }
            return !value;
          case BusinessRuleOperator.isNull:
            return values.single == null;
          case BusinessRuleOperator.equal:
            return _equal(
              values.first,
              values.last,
              _expressionType(arguments.first),
            );
          case BusinessRuleOperator.notEqual:
            return !_equal(
              values.first,
              values.last,
              _expressionType(arguments.first),
            );
          case BusinessRuleOperator.greaterThan:
            if (values.any((value) => value == null)) return null;
            return _compare(
                  values.first,
                  values.last,
                  _expressionType(arguments.first),
                ) >
                0;
          case BusinessRuleOperator.greaterThanOrEqual:
            if (values.any((value) => value == null)) return null;
            return _compare(
                  values.first,
                  values.last,
                  _expressionType(arguments.first),
                ) >=
                0;
          case BusinessRuleOperator.lessThan:
            if (values.any((value) => value == null)) return null;
            return _compare(
                  values.first,
                  values.last,
                  _expressionType(arguments.first),
                ) <
                0;
          case BusinessRuleOperator.lessThanOrEqual:
            if (values.any((value) => value == null)) return null;
            return _compare(
                  values.first,
                  values.last,
                  _expressionType(arguments.first),
                ) <=
                0;
          case BusinessRuleOperator.contains:
            final container = values.first;
            final search = values.last;
            return container is String && search is String
                ? container.contains(search)
                : false;
        }
    }
  }

  BusinessRuleValueType _expressionType(BusinessRuleExpression expression) {
    switch (expression) {
      case BusinessRuleFieldExpression(:final reference):
        final resource = _resourcesByAlias[reference.recordAlias];
        final field = resource?.field(reference.fieldName);
        if (resource == null ||
            field == null ||
            resource.moduleId != reference.moduleId ||
            resource.docTypeName != reference.docTypeName) {
          _invalidEvaluation('A condition field type is unavailable.');
        }
        return field.valueType;
      case BusinessRuleLiteralExpression(:final type):
        return type;
      case BusinessRuleCallExpression():
        return BusinessRuleValueType.boolean;
    }
  }
}

class _EvaluationBudget {
  int _nodes = 0;

  void consumeNode(int depth) {
    if (depth > maxBusinessRuleExpressionDepth ||
        ++_nodes > maxBusinessRuleExpressionNodes) {
      _invalidEvaluation('The evaluated expression exceeds its budget.');
    }
  }
}

void _validateRuntimeValue(
  BusinessRuleValueType type,
  Object? value, {
  List<String> enumValues = const [],
}) {
  if (value == null) return;
  final valid = switch (type) {
    BusinessRuleValueType.boolean => value is bool,
    BusinessRuleValueType.integer =>
      value is int && value.abs() <= 1000000000000,
    BusinessRuleValueType.decimal =>
      value is num && value.isFinite && value.abs() <= 1000000000000,
    BusinessRuleValueType.text ||
    BusinessRuleValueType.longText =>
      value is String && value.length <= 4096,
    BusinessRuleValueType.date => value is String && _validDate(value),
    BusinessRuleValueType.datetime =>
      value is String && value.length <= 40 && DateTime.tryParse(value) != null,
    BusinessRuleValueType.enumeration =>
      value is String && value.length <= 128 && enumValues.contains(value),
    BusinessRuleValueType.reference => value is String && value.length <= 128,
  };
  if (!valid)
    _invalidEvaluation('A snapshot value does not match its field type.');
}

bool _validDate(String value) {
  if (!_evaluationDate.hasMatch(value)) return false;
  final parts = value.split('-').map(int.parse).toList(growable: false);
  final date = DateTime.utc(parts[0], parts[1], parts[2]);
  return date.year == parts[0] &&
      date.month == parts[1] &&
      date.day == parts[2];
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
    _invalidEvaluation('Ordered comparisons cannot use null values.');
  }
  return switch (type) {
    BusinessRuleValueType.integer => (left as int).compareTo(right as int),
    BusinessRuleValueType.decimal => (left as num).compareTo(right as num),
    BusinessRuleValueType.date => (left as String).compareTo(right as String),
    BusinessRuleValueType.datetime => DateTime.parse(
        left as String,
      ).toUtc().compareTo(DateTime.parse(right as String).toUtc()),
    _ => throw const ContractError(
        'INVALID_CONDITION_ACTION_EVALUATION',
        'The ordered comparison type is unsupported.',
      ),
  };
}

Never _invalidEvaluation(String message) =>
    throw ContractError('INVALID_CONDITION_ACTION_EVALUATION', message);
