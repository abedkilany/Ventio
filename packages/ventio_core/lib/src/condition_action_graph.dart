import 'business_rules.dart';
import 'contracts.dart';

const int maxConditionActionGraphNodes = 128;
const int maxConditionActionGraphActions = 32;
const int maxConditionActionGraphOperations = 32;
const int maxConditionActionAssignments = 32;

final _graphId = RegExp(r'^[a-z][a-z0-9_-]{0,63}$');
final _graphDocType = RegExp(r'^[A-Z][A-Za-z0-9_]{0,79}$');
final _graphPermission = RegExp(r'^[a-z][a-z0-9_]*(\.[a-z][a-z0-9_]*){2,}$');
final _graphMessageKey = RegExp(r'^[a-z][a-z0-9_]*(\.[a-z][a-z0-9_]*){2,}$');

/// Versioned, non-executable conditional action graph.
///
/// Nodes are stored in execution order. Every edge must target a later node,
/// which makes loops and recursive re-entry impossible. This Core contract
/// validates shape and schema types only; Native owns activation, permission
/// checks, scope resolution, transactions, and execution.
class ConditionActionGraph {
  ConditionActionGraph._({
    required this.version,
    required this.entryNodeId,
    required Iterable<ConditionActionNode> nodes,
  }) : nodes = List.unmodifiable(nodes) {
    if (version != 1 ||
        this.nodes.isEmpty ||
        this.nodes.length > maxConditionActionGraphNodes) {
      _invalidGraph('The graph version or node count is invalid.');
    }
    final ids = this.nodes.map((node) => node.id).toList(growable: false);
    if (ids.toSet().length != ids.length ||
        ids.any((id) => !_graphId.hasMatch(id))) {
      _invalidGraph('Graph node IDs must be unique and valid.');
    }
    final indexById = {
      for (var index = 0; index < this.nodes.length; index++)
        this.nodes[index].id: index,
    };
    if (entryNodeId != this.nodes.first.id) {
      _invalidGraph('The graph entry must be the first node.');
    }
    var actionCount = 0;
    var operationCount = 0;
    var expressionCount = 0;
    for (var index = 0; index < this.nodes.length; index++) {
      final node = this.nodes[index];
      for (final target in node.nextNodeIds) {
        final targetIndex = indexById[target];
        if (targetIndex == null || targetIndex <= index) {
          _invalidGraph(
            'Every graph edge must point to a later declared node.',
          );
        }
      }
      switch (node) {
        case ConditionActionBranchNode(:final condition):
          expressionCount += _expressionNodeCount(condition, 1);
        case ConditionActionPerformNode(:final action):
          actionCount++;
          operationCount += action.operationCount;
          expressionCount += action.expressionNodeCount;
        case ConditionActionEndNode():
          break;
      }
    }
    if (actionCount > maxConditionActionGraphActions) {
      _invalidGraph('The action count exceeds the deterministic budget.');
    }
    if (operationCount > maxConditionActionGraphOperations) {
      _invalidGraph('The operation budget is exceeded.');
    }
    if (expressionCount > maxBusinessRuleExpressionNodes) {
      _invalidGraph('The graph expression budget is exceeded.');
    }
    if (!indexById.containsKey(entryNodeId)) {
      _invalidGraph('The graph entry node is unavailable.');
    }

    final reachable = <String>{entryNodeId};
    for (var index = 0; index < this.nodes.length; index++) {
      final node = this.nodes[index];
      if (!reachable.contains(node.id)) continue;
      reachable.addAll(node.nextNodeIds);
    }
    if (reachable.length != this.nodes.length ||
        this.nodes.whereType<ConditionActionEndNode>().isEmpty) {
      _invalidGraph('Every graph node must be reachable and terminate.');
    }
  }

  final int version;
  final String entryNodeId;
  final List<ConditionActionNode> nodes;

  factory ConditionActionGraph.fromJson(Map<String, dynamic> json) {
    _rejectUnknownKeys(json, const {'version', 'entry', 'nodes'});
    final rawNodes = requireList(json, 'nodes');
    if (rawNodes.length > maxConditionActionGraphNodes) {
      _invalidGraph('The graph node count exceeds its bound.');
    }
    return ConditionActionGraph._(
      version: requireInt(json, 'version', min: 1),
      entryNodeId: requireString(json, 'entry'),
      nodes: rawNodes.map(ConditionActionNode.fromJson),
    );
  }

  Map<String, dynamic> toJson() => {
        'version': version,
        'entry': entryNodeId,
        'nodes': nodes.map((node) => node.toJson()).toList(growable: false),
      };
}

sealed class ConditionActionNode {
  const ConditionActionNode({required this.id});

  final String id;
  List<String> get nextNodeIds;
  Map<String, dynamic> toJson();

  factory ConditionActionNode.fromJson(Object? value) {
    final json = requireMap(value, 'nodes[]');
    final id = requireString(json, 'id');
    return switch (json['kind']) {
      'branch' => _parseBranchNode(json, id),
      'action' => _parsePerformNode(json, id),
      'end' => _parseEndNode(json, id),
      _ => throw const ContractError(
          'INVALID_CONDITION_ACTION_GRAPH',
          'Unknown graph node kind.',
        ),
    };
  }
}

class ConditionActionBranchNode extends ConditionActionNode {
  const ConditionActionBranchNode({
    required super.id,
    required this.condition,
    required this.whenTrue,
    required this.whenFalse,
    required this.whenNull,
  });

  final BusinessRuleExpression condition;
  final String whenTrue;
  final String whenFalse;
  final String whenNull;

  @override
  List<String> get nextNodeIds => [whenTrue, whenFalse, whenNull];

  @override
  Map<String, dynamic> toJson() => {
        'id': id,
        'kind': 'branch',
        'condition': condition.toJson(),
        'whenTrue': whenTrue,
        'whenFalse': whenFalse,
        'whenNull': whenNull,
      };
}

class ConditionActionPerformNode extends ConditionActionNode {
  const ConditionActionPerformNode({
    required super.id,
    required this.action,
    required this.next,
  });

  final ConditionActionDefinition action;
  final String next;

  @override
  List<String> get nextNodeIds => [next];

  @override
  Map<String, dynamic> toJson() => {
        'id': id,
        'kind': 'action',
        'action': action.toJson(),
        'next': next,
      };
}

class ConditionActionEndNode extends ConditionActionNode {
  const ConditionActionEndNode({required super.id});

  @override
  List<String> get nextNodeIds => const [];

  @override
  Map<String, dynamic> toJson() => {'id': id, 'kind': 'end'};
}

class ConditionActionTarget {
  const ConditionActionTarget({
    required this.recordAlias,
    required this.moduleId,
    required this.docTypeName,
  });

  final String recordAlias;
  final String moduleId;
  final String docTypeName;

  factory ConditionActionTarget.fromJson(Object? value) {
    final json = requireMap(value, 'target');
    _rejectUnknownKeys(json, const {'record', 'moduleId', 'docType'});
    final target = ConditionActionTarget(
      recordAlias: requireString(json, 'record'),
      moduleId: requireString(json, 'moduleId'),
      docTypeName: requireString(json, 'docType'),
    );
    if (!_graphId.hasMatch(target.recordAlias) ||
        !isValidModuleId(target.moduleId) ||
        !_graphDocType.hasMatch(target.docTypeName)) {
      _invalidGraph('The action target is invalid.');
    }
    return target;
  }

  Map<String, dynamic> toJson() => {
        'record': recordAlias,
        'moduleId': moduleId,
        'docType': docTypeName,
      };

  bool matches(BusinessRuleFieldReference reference) =>
      recordAlias == reference.recordAlias &&
      moduleId == reference.moduleId &&
      docTypeName == reference.docTypeName;
}

class ConditionActionAssignment {
  const ConditionActionAssignment({required this.field, required this.value});

  final BusinessRuleFieldReference field;
  final BusinessRuleExpression value;

  factory ConditionActionAssignment.fromJson(Object? value) {
    final json = requireMap(value, 'assignments[]');
    _rejectUnknownKeys(json, const {'field', 'value'});
    return ConditionActionAssignment(
      field: BusinessRuleFieldReference.fromJson(json['field']),
      value: BusinessRuleExpression.fromJson(json['value']),
    );
  }

  Map<String, dynamic> toJson() => {
        'field': field.toJson(),
        'value': value.toJson(),
      };
}

sealed class ConditionActionDefinition {
  const ConditionActionDefinition();

  Iterable<BusinessRuleExpression> get expressions;
  int get operationCount;
  int get expressionNodeCount => expressions.fold(
        0,
        (sum, expression) => sum + _expressionNodeCount(expression, 1),
      );
  Map<String, dynamic> toJson();

  factory ConditionActionDefinition.fromJson(Object? value) {
    final json = requireMap(value, 'action');
    return switch (json['kind']) {
      'setField' => _parseSetField(json),
      'createRecord' => _parseCreateRecord(json),
      'updateRecord' => _parseUpdateRecord(json),
      'showMessage' => _parseShowMessage(json),
      _ => throw const ContractError(
          'UNSAFE_CONDITION_ACTION',
          'The requested action kind is not supported.',
        ),
    };
  }
}

class ConditionActionSetField extends ConditionActionDefinition {
  const ConditionActionSetField({
    required this.target,
    required this.value,
    required this.permission,
  });

  final BusinessRuleFieldReference target;
  final BusinessRuleExpression value;
  final String permission;

  @override
  int get operationCount => 1;

  @override
  Iterable<BusinessRuleExpression> get expressions => [value];

  @override
  Map<String, dynamic> toJson() => {
        'kind': 'setField',
        'target': target.toJson(),
        'value': value.toJson(),
        'permission': permission,
      };
}

class ConditionActionCreateRecord extends ConditionActionDefinition {
  ConditionActionCreateRecord({
    required this.target,
    required Iterable<ConditionActionAssignment> assignments,
    required this.permission,
  }) : assignments = List.unmodifiable(assignments);

  final ConditionActionTarget target;
  final List<ConditionActionAssignment> assignments;
  final String permission;

  @override
  int get operationCount => assignments.length;

  @override
  Iterable<BusinessRuleExpression> get expressions =>
      assignments.map((assignment) => assignment.value);

  @override
  Map<String, dynamic> toJson() => {
        'kind': 'createRecord',
        'target': target.toJson(),
        'assignments': assignments
            .map((assignment) => assignment.toJson())
            .toList(growable: false),
        'permission': permission,
      };
}

class ConditionActionUpdateRecord extends ConditionActionDefinition {
  ConditionActionUpdateRecord({
    required this.target,
    required this.recordId,
    required Iterable<ConditionActionAssignment> assignments,
    required this.permission,
  }) : assignments = List.unmodifiable(assignments);

  final ConditionActionTarget target;
  final BusinessRuleExpression recordId;
  final List<ConditionActionAssignment> assignments;
  final String permission;

  @override
  int get operationCount => assignments.length;

  @override
  Iterable<BusinessRuleExpression> get expressions sync* {
    yield recordId;
    for (final assignment in assignments) {
      yield assignment.value;
    }
  }

  @override
  Map<String, dynamic> toJson() => {
        'kind': 'updateRecord',
        'target': target.toJson(),
        'recordId': recordId.toJson(),
        'assignments': assignments
            .map((assignment) => assignment.toJson())
            .toList(growable: false),
        'permission': permission,
      };
}

class ConditionActionShowMessage extends ConditionActionDefinition {
  const ConditionActionShowMessage(this.messageKey);

  final String messageKey;

  @override
  int get operationCount => 1;

  @override
  Iterable<BusinessRuleExpression> get expressions => const [];

  @override
  Map<String, dynamic> toJson() => {
        'kind': 'showMessage',
        'messageKey': messageKey,
      };
}

/// Schema-aware validation plan with no evaluator, persistence, or executor.
class ValidatedConditionActionGraph {
  const ValidatedConditionActionGraph(this.graph);

  final ConditionActionGraph graph;
  int get maxNodeVisits => graph.nodes.length;
  int get maxActions => maxConditionActionGraphActions;
}

class ConditionActionGraphValidator {
  factory ConditionActionGraphValidator(
    Iterable<BusinessRuleResourceDefinition> resources,
  ) {
    final frozenResources = List<BusinessRuleResourceDefinition>.unmodifiable(
      resources,
    );
    return ConditionActionGraphValidator._(frozenResources);
  }

  ConditionActionGraphValidator._(
    List<BusinessRuleResourceDefinition> resources,
  )   : _resources = resources,
        _ruleValidator = BusinessRuleValidator(resources) {
    _resourcesByAlias = {
      for (final resource in _resources) resource.recordAlias: resource,
    };
  }

  final List<BusinessRuleResourceDefinition> _resources;
  final BusinessRuleValidator _ruleValidator;
  late final Map<String, BusinessRuleResourceDefinition> _resourcesByAlias;

  ValidatedConditionActionGraph validate(ConditionActionGraph graph) {
    final mutations = <BusinessRuleOperation>[];
    for (final node in graph.nodes) {
      switch (node) {
        case ConditionActionBranchNode(:final condition):
          _validateBoolean(condition);
        case ConditionActionPerformNode(:final action):
          switch (action) {
            case ConditionActionSetField(
                :final target,
                :final value,
                :final permission,
              ):
              mutations.add(
                BusinessRuleSetFieldOperation(
                  target: target,
                  value: value,
                  permission: permission,
                ),
              );
            case ConditionActionCreateRecord(
                :final target,
                :final assignments,
                :final permission,
              ):
              _requireTargetResource(target);
              _requireAssignmentsTarget(target, assignments);
              mutations.addAll(
                _assignmentsToRuleOperations(assignments, permission),
              );
            case ConditionActionUpdateRecord(
                :final target,
                :final recordId,
                :final assignments,
                :final permission,
              ):
              _requireTargetResource(target);
              _requireReferenceExpression(recordId);
              _requireAssignmentsTarget(target, assignments);
              mutations.addAll(
                _assignmentsToRuleOperations(assignments, permission),
              );
            case ConditionActionShowMessage():
              break;
          }
        case ConditionActionEndNode():
          break;
      }
    }
    if (mutations.isNotEmpty) {
      _ruleValidator.validate(
        BusinessRuleDefinition(
          id: 'condition_action_validation',
          version: 1,
          condition: const BusinessRuleLiteralExpression(
            BusinessRuleValueType.boolean,
            true,
          ),
          operations: mutations,
        ),
      );
    }
    return ValidatedConditionActionGraph(graph);
  }

  void _validateBoolean(BusinessRuleExpression expression) {
    _ruleValidator.validate(
      BusinessRuleDefinition(
        id: 'condition_validation',
        version: 1,
        condition: expression,
        operations: const [
          BusinessRuleAssertOperation(
            BusinessRuleLiteralExpression(BusinessRuleValueType.boolean, true),
            'condition_valid',
          ),
        ],
      ),
    );
  }

  void _requireTargetResource(ConditionActionTarget target) {
    final resource = _resourcesByAlias[target.recordAlias];
    if (resource == null ||
        resource.moduleId != target.moduleId ||
        resource.docTypeName != target.docTypeName) {
      _invalidGraph(
        'An action target is outside the declared resource catalog.',
      );
    }
  }

  void _requireAssignmentsTarget(
    ConditionActionTarget target,
    List<ConditionActionAssignment> assignments,
  ) {
    if (assignments.isEmpty ||
        assignments.length > maxConditionActionAssignments) {
      _invalidGraph('An action assignment count is invalid.');
    }
    if (assignments.any((assignment) => !target.matches(assignment.field)) ||
        assignments
                .map((assignment) => assignment.field.fieldName)
                .toSet()
                .length !=
            assignments.length) {
      _invalidGraph(
        'Action assignments must be unique fields of their target.',
      );
    }
  }

  Iterable<BusinessRuleOperation> _assignmentsToRuleOperations(
    List<ConditionActionAssignment> assignments,
    String permission,
  ) =>
      assignments.map(
        (assignment) => BusinessRuleSetFieldOperation(
          target: assignment.field,
          value: assignment.value,
          permission: permission,
        ),
      );

  void _requireReferenceExpression(BusinessRuleExpression expression) {
    _ruleValidator.validate(
      BusinessRuleDefinition(
        id: 'record_id_validation',
        version: 1,
        condition: BusinessRuleCallExpression(BusinessRuleOperator.equal, [
          expression,
          const BusinessRuleLiteralExpression(
            BusinessRuleValueType.reference,
            'record',
          ),
        ]),
        operations: const [
          BusinessRuleAssertOperation(
            BusinessRuleLiteralExpression(BusinessRuleValueType.boolean, true),
            'record_id_valid',
          ),
        ],
      ),
    );
  }
}

ConditionActionBranchNode _parseBranchNode(
  Map<String, dynamic> json,
  String id,
) {
  _rejectUnknownKeys(json, const {
    'id',
    'kind',
    'condition',
    'whenTrue',
    'whenFalse',
    'whenNull',
  });
  return ConditionActionBranchNode(
    id: id,
    condition: BusinessRuleExpression.fromJson(json['condition']),
    whenTrue: requireString(json, 'whenTrue'),
    whenFalse: requireString(json, 'whenFalse'),
    whenNull: requireString(json, 'whenNull'),
  );
}

ConditionActionPerformNode _parsePerformNode(
  Map<String, dynamic> json,
  String id,
) {
  _rejectUnknownKeys(json, const {'id', 'kind', 'action', 'next'});
  return ConditionActionPerformNode(
    id: id,
    action: ConditionActionDefinition.fromJson(json['action']),
    next: requireString(json, 'next'),
  );
}

ConditionActionEndNode _parseEndNode(Map<String, dynamic> json, String id) {
  _rejectUnknownKeys(json, const {'id', 'kind'});
  return ConditionActionEndNode(id: id);
}

ConditionActionSetField _parseSetField(Map<String, dynamic> json) {
  _rejectUnknownKeys(json, const {'kind', 'target', 'value', 'permission'});
  final permission = requireString(json, 'permission');
  if (!_graphPermission.hasMatch(permission)) {
    _invalidGraph('A set-field action permission is invalid.');
  }
  return ConditionActionSetField(
    target: BusinessRuleFieldReference.fromJson(json['target']),
    value: BusinessRuleExpression.fromJson(json['value']),
    permission: permission,
  );
}

ConditionActionCreateRecord _parseCreateRecord(Map<String, dynamic> json) {
  _rejectUnknownKeys(json, const {
    'kind',
    'target',
    'assignments',
    'permission',
  });
  final permission = requireString(json, 'permission');
  if (!_graphPermission.hasMatch(permission)) {
    _invalidGraph('A create-record action permission is invalid.');
  }
  final rawAssignments = requireList(json, 'assignments');
  _checkAssignmentCount(rawAssignments.length);
  return ConditionActionCreateRecord(
    target: ConditionActionTarget.fromJson(json['target']),
    assignments: rawAssignments.map(ConditionActionAssignment.fromJson),
    permission: permission,
  );
}

ConditionActionUpdateRecord _parseUpdateRecord(Map<String, dynamic> json) {
  _rejectUnknownKeys(json, const {
    'kind',
    'target',
    'recordId',
    'assignments',
    'permission',
  });
  final permission = requireString(json, 'permission');
  if (!_graphPermission.hasMatch(permission)) {
    _invalidGraph('An update-record action permission is invalid.');
  }
  final rawAssignments = requireList(json, 'assignments');
  _checkAssignmentCount(rawAssignments.length);
  return ConditionActionUpdateRecord(
    target: ConditionActionTarget.fromJson(json['target']),
    recordId: BusinessRuleExpression.fromJson(json['recordId']),
    assignments: rawAssignments.map(ConditionActionAssignment.fromJson),
    permission: permission,
  );
}

ConditionActionShowMessage _parseShowMessage(Map<String, dynamic> json) {
  _rejectUnknownKeys(json, const {'kind', 'messageKey'});
  final messageKey = requireString(json, 'messageKey');
  if (messageKey.length > 512 || !_graphMessageKey.hasMatch(messageKey)) {
    _invalidGraph('A show-message action requires a stable message key.');
  }
  return ConditionActionShowMessage(messageKey);
}

int _expressionNodeCount(BusinessRuleExpression expression, int depth) {
  if (depth > maxBusinessRuleExpressionDepth) {
    _invalidGraph('Expression depth exceeds the S071 contract limit.');
  }
  return switch (expression) {
    BusinessRuleCallExpression(:final arguments) => 1 +
        arguments.fold<int>(
          0,
          (sum, child) => sum + _expressionNodeCount(child, depth + 1),
        ),
    _ => 1,
  };
}

void _checkAssignmentCount(int count) {
  if (count == 0 || count > maxConditionActionAssignments) {
    _invalidGraph('An action assignment count is invalid.');
  }
}

void _rejectUnknownKeys(Map<String, dynamic> json, Set<String> allowed) {
  if (json.keys.any((key) => !allowed.contains(key))) {
    _invalidGraph('Unknown graph properties are not allowed.');
  }
}

Never _invalidGraph(String message) =>
    throw ContractError('INVALID_CONDITION_ACTION_GRAPH', message);
