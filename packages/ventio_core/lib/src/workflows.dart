import 'contracts.dart';
import 'business_rules.dart';

const int maxWorkflowStates = 64;
const int maxWorkflowTransitions = 128;

final _workflowIdPattern = RegExp(r'^[a-z][a-z0-9_-]{0,63}$');
final _workflowEntityIdPattern = RegExp(
  r'^(?:[a-z][a-z0-9_-]{0,63}|[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12})$',
);
final _workflowRolePattern = RegExp(r'^[a-z][a-z0-9_-]{0,63}$');

/// One named state in a declarative local workflow.
class WorkflowStateDefinition {
  WorkflowStateDefinition({
    required this.id,
    required this.label,
    this.terminal = false,
  });

  final String id;
  final String label;
  final bool terminal;

  factory WorkflowStateDefinition.fromJson(Object? value) {
    final json = requireMap(value, 'workflow state');
    _workflowRejectUnknown(json, const {'id', 'label', 'terminal'});
    final id = requireString(json, 'id');
    final label = requireString(json, 'label');
    final terminal = json['terminal'];
    if (!_workflowIdPattern.hasMatch(id) ||
        label.trim().isEmpty ||
        label.length > 120 ||
        terminal is! bool) {
      _invalidWorkflow('A workflow state is invalid.');
    }
    return WorkflowStateDefinition(id: id, label: label, terminal: terminal);
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'label': label,
        'terminal': terminal,
      };
}

/// One explicit edge. Effects can reference only an approved, versioned S072
/// condition/action graph; this metadata never carries executable code.
class WorkflowTransitionDefinition {
  WorkflowTransitionDefinition({
    required this.id,
    required this.fromStateId,
    required this.toStateId,
    required Iterable<String> requiredRoleIds,
    this.condition,
    this.conditionGraphId,
    this.conditionGraphVersion,
    this.actionGraphId,
    this.actionGraphVersion,
    this.allowRequesterDecision = false,
  }) : requiredRoleIds = List.unmodifiable(requiredRoleIds);

  final String id;
  final String fromStateId;
  final String toStateId;
  final List<String> requiredRoleIds;
  final BusinessRuleExpression? condition;
  final String? conditionGraphId;
  final int? conditionGraphVersion;
  final String? actionGraphId;
  final int? actionGraphVersion;

  /// Whether the requester may perform this transition when also authorized
  /// for it. The value is part of the immutable workflow version.
  final bool allowRequesterDecision;

  factory WorkflowTransitionDefinition.fromJson(Object? value) {
    final json = requireMap(value, 'workflow transition');
    _workflowRejectUnknown(json, const {
      'id',
      'from',
      'to',
      'roles',
      'condition',
      'conditionGraphId',
      'conditionGraphVersion',
      'actionGraphId',
      'actionGraphVersion',
      'allowRequesterDecision',
    });
    final id = requireString(json, 'id');
    final from = requireString(json, 'from');
    final to = requireString(json, 'to');
    final rawRoles = requireList(json, 'roles');
    final roles = rawRoles.map((role) {
      if (role is! String) _invalidWorkflow('A workflow role is invalid.');
      return role;
    }).toList(growable: false);
    final graphId = json['conditionGraphId'];
    final graphVersion = json['conditionGraphVersion'];
    final actionGraphId = json['actionGraphId'];
    final actionGraphVersion = json['actionGraphVersion'];
    final allowRequesterDecisionValue = json['allowRequesterDecision'];
    if (!_workflowIdPattern.hasMatch(id) ||
        !_workflowIdPattern.hasMatch(from) ||
        !_workflowIdPattern.hasMatch(to) ||
        from == to ||
        roles.isEmpty ||
        roles.length > 32 ||
        roles.toSet().length != roles.length ||
        roles.any((role) => !_workflowRolePattern.hasMatch(role)) ||
        ((graphId == null) != (graphVersion == null)) ||
        (graphId != null &&
            (graphId is! String || !_workflowIdPattern.hasMatch(graphId))) ||
        (graphVersion != null &&
            (graphVersion is! int ||
                graphVersion < 1 ||
                graphVersion > 2147483647)) ||
        ((actionGraphId == null) != (actionGraphVersion == null)) ||
        (actionGraphId != null &&
            (actionGraphId is! String ||
                !_workflowIdPattern.hasMatch(actionGraphId))) ||
        (actionGraphVersion != null &&
            (actionGraphVersion is! int ||
                actionGraphVersion < 1 ||
                actionGraphVersion > 2147483647)) ||
        (json.containsKey('allowRequesterDecision') &&
            allowRequesterDecisionValue is! bool)) {
      _invalidWorkflow('A workflow transition is invalid.');
    }
    return WorkflowTransitionDefinition(
      id: id,
      fromStateId: from,
      toStateId: to,
      requiredRoleIds: roles,
      condition: json['condition'] == null
          ? null
          : BusinessRuleExpression.fromJson(json['condition']),
      conditionGraphId: graphId as String?,
      conditionGraphVersion: graphVersion as int?,
      actionGraphId: actionGraphId as String?,
      actionGraphVersion: actionGraphVersion as int?,
      allowRequesterDecision: allowRequesterDecisionValue is bool
          ? allowRequesterDecisionValue
          : false,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'from': fromStateId,
        'to': toStateId,
        'roles': requiredRoleIds,
        if (condition != null) 'condition': condition!.toJson(),
        if (conditionGraphId != null) 'conditionGraphId': conditionGraphId,
        if (conditionGraphVersion != null)
          'conditionGraphVersion': conditionGraphVersion,
        if (actionGraphId != null) 'actionGraphId': actionGraphId,
        if (actionGraphVersion != null)
          'actionGraphVersion': actionGraphVersion,
        if (allowRequesterDecision) 'allowRequesterDecision': true,
      };
}

/// Versioned bounded workflow graph. Deployments are immutable; an instance
/// keeps the version it started with so upgrades never silently rewrite work
/// already in flight.
class WorkflowDefinition {
  WorkflowDefinition._({
    required this.id,
    required this.version,
    required this.initialStateId,
    required Iterable<WorkflowStateDefinition> states,
    required Iterable<WorkflowTransitionDefinition> transitions,
  })  : states = List.unmodifiable(states),
        transitions = List.unmodifiable(transitions);

  final String id;
  final int version;
  final String initialStateId;
  final List<WorkflowStateDefinition> states;
  final List<WorkflowTransitionDefinition> transitions;

  WorkflowStateDefinition? state(String id) {
    for (final state in states) {
      if (state.id == id) return state;
    }
    return null;
  }

  WorkflowTransitionDefinition? transition(String id) {
    for (final transition in transitions) {
      if (transition.id == id) return transition;
    }
    return null;
  }

  factory WorkflowDefinition.fromJson(Map<String, dynamic> json) {
    _workflowRejectUnknown(json, const {
      'id',
      'version',
      'initialState',
      'states',
      'transitions',
    });
    final id = requireString(json, 'id');
    final version = requireInt(json, 'version', min: 1);
    final initial = requireString(json, 'initialState');
    final rawStates = requireList(json, 'states');
    final rawTransitions = requireList(json, 'transitions');
    if (!_workflowIdPattern.hasMatch(id) ||
        version > 2147483647 ||
        rawStates.isEmpty ||
        rawStates.length > maxWorkflowStates ||
        rawTransitions.isEmpty ||
        rawTransitions.length > maxWorkflowTransitions) {
      _invalidWorkflow('Workflow identity or graph size is invalid.');
    }
    final states = rawStates.map(WorkflowStateDefinition.fromJson).toList();
    final transitions =
        rawTransitions.map(WorkflowTransitionDefinition.fromJson).toList();
    if (states.map((state) => state.id).toSet().length != states.length ||
        transitions.map((transition) => transition.id).toSet().length !=
            transitions.length) {
      _invalidWorkflow('Workflow state and transition IDs must be unique.');
    }
    final statesById = {for (final state in states) state.id: state};
    if (!statesById.containsKey(initial) ||
        transitions.any(
          (transition) =>
              !statesById.containsKey(transition.fromStateId) ||
              !statesById.containsKey(transition.toStateId) ||
              statesById[transition.fromStateId]!.terminal,
        )) {
      _invalidWorkflow('A workflow transition references an invalid state.');
    }
    if (!states.any((state) => state.terminal)) {
      _invalidWorkflow('A workflow requires a terminal state.');
    }
    final reachable = <String>{initial};
    var changed = true;
    while (changed) {
      changed = false;
      for (final transition in transitions) {
        if (reachable.contains(transition.fromStateId) &&
            reachable.add(transition.toStateId)) {
          changed = true;
        }
      }
    }
    if (reachable.length != states.length ||
        states.where((state) => !state.terminal).any(
              (state) => !transitions.any((t) => t.fromStateId == state.id),
            )) {
      _invalidWorkflow(
        'Every workflow state must be reachable and able to advance.',
      );
    }
    return WorkflowDefinition._(
      id: id,
      version: version,
      initialStateId: initial,
      states: states,
      transitions: transitions,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'version': version,
        'initialState': initialStateId,
        'states': states.map((state) => state.toJson()).toList(growable: false),
        'transitions': transitions
            .map((transition) => transition.toJson())
            .toList(growable: false),
      };
}

/// Immutable identity for a local record's pinned workflow revision. Tasks and
/// notifications store this reference only; they never copy record contents.
class WorkflowInstanceReference {
  const WorkflowInstanceReference({
    required this.instanceId,
    required this.workflowId,
    required this.workflowVersion,
    required this.stateId,
    required this.revision,
    required this.moduleId,
    required this.docTypeName,
    required this.recordId,
    required this.organizationId,
    required this.companyId,
    required this.branchId,
  });

  final String instanceId;
  final String workflowId;
  final int workflowVersion;
  final String stateId;
  final int revision;
  final String moduleId;
  final String docTypeName;
  final String recordId;
  final String organizationId;
  final String companyId;
  final String branchId;

  factory WorkflowInstanceReference.fromJson(Object? value) {
    final json = requireMap(value, 'workflow instance reference');
    _workflowRejectUnknown(json, const {
      'instanceId',
      'workflowId',
      'workflowVersion',
      'stateId',
      'revision',
      'moduleId',
      'docTypeName',
      'recordId',
      'organizationId',
      'companyId',
      'branchId',
    });
    final result = WorkflowInstanceReference(
      instanceId: requireString(json, 'instanceId'),
      workflowId: requireString(json, 'workflowId'),
      workflowVersion: requireInt(json, 'workflowVersion', min: 1),
      stateId: requireString(json, 'stateId'),
      revision: requireInt(json, 'revision', min: 1),
      moduleId: requireString(json, 'moduleId'),
      docTypeName: requireString(json, 'docTypeName'),
      recordId: requireString(json, 'recordId'),
      organizationId: requireString(json, 'organizationId'),
      companyId: requireString(json, 'companyId'),
      branchId: requireString(json, 'branchId'),
    );
    result.validate();
    return result;
  }

  void validate() {
    if (!_workflowEntityIdPattern.hasMatch(instanceId) ||
        !_workflowIdPattern.hasMatch(workflowId) ||
        !_workflowIdPattern.hasMatch(stateId) ||
        workflowVersion > 2147483647 ||
        revision > 2147483647 ||
        !isValidModuleId(moduleId) ||
        !RegExp(r'^[A-Z][A-Za-z0-9_]{0,79}$').hasMatch(docTypeName) ||
        recordId.trim().isEmpty ||
        organizationId.trim().isEmpty ||
        companyId.trim().isEmpty ||
        branchId.trim().isEmpty) {
      _invalidWorkflow('Workflow instance reference is invalid.');
    }
  }

  Map<String, Object> toJson() => {
        'instanceId': instanceId,
        'workflowId': workflowId,
        'workflowVersion': workflowVersion,
        'stateId': stateId,
        'revision': revision,
        'moduleId': moduleId,
        'docTypeName': docTypeName,
        'recordId': recordId,
        'organizationId': organizationId,
        'companyId': companyId,
        'branchId': branchId,
      };
}

enum WorkflowApprovalDecision { approve, reject }

enum WorkflowApprovalStatus { pending, approved, rejected, cancelled }

/// Durable approval request value. The Native repository persists each new
/// revision with its decision timestamp and audit event in one transaction.
class WorkflowApprovalRequest {
  const WorkflowApprovalRequest({
    required this.requestId,
    required this.workflowInstanceId,
    required this.workflowVersion,
    required this.transitionId,
    required this.requesterUserId,
    required this.createdAtUtc,
    this.requestComment,
    this.assignedUserId,
    this.assignedRoleId,
    this.status = WorkflowApprovalStatus.pending,
    this.decision,
    this.decidedByUserId,
    this.decisionReason,
    this.decidedAtUtc,
    this.revision = 1,
  });

  final String requestId;
  final String workflowInstanceId;
  final int workflowVersion;
  final String transitionId;
  final String requesterUserId;
  final DateTime createdAtUtc;
  final String? requestComment;
  final String? assignedUserId;
  final String? assignedRoleId;
  final WorkflowApprovalStatus status;
  final WorkflowApprovalDecision? decision;
  final String? decidedByUserId;
  final String? decisionReason;
  final DateTime? decidedAtUtc;
  final int revision;

  void validate() {
    final terminalDecision = status == WorkflowApprovalStatus.approved ||
        status == WorkflowApprovalStatus.rejected;
    final hasDecision =
        decision != null && decidedByUserId != null && decidedAtUtc != null;
    if (!_workflowEntityIdPattern.hasMatch(requestId) ||
        !_workflowEntityIdPattern.hasMatch(workflowInstanceId) ||
        !_workflowIdPattern.hasMatch(transitionId) ||
        !_workflowEntityIdPattern.hasMatch(requesterUserId) ||
        workflowVersion < 1 ||
        workflowVersion > 2147483647 ||
        revision < 1 ||
        revision > 2147483647 ||
        ((assignedUserId == null) == (assignedRoleId == null)) ||
        (assignedUserId != null &&
            !_workflowEntityIdPattern.hasMatch(assignedUserId!)) ||
        (assignedRoleId != null &&
            !_workflowRolePattern.hasMatch(assignedRoleId!)) ||
        (decidedByUserId != null &&
            !_workflowEntityIdPattern.hasMatch(decidedByUserId!)) ||
        !createdAtUtc.isUtc ||
        (terminalDecision != hasDecision) ||
        (!terminalDecision &&
            (decision != null ||
                decidedByUserId != null ||
                decisionReason != null ||
                decidedAtUtc != null)) ||
        (terminalDecision && !decidedAtUtc!.isUtc) ||
        (status == WorkflowApprovalStatus.approved &&
            decision != WorkflowApprovalDecision.approve) ||
        (status == WorkflowApprovalStatus.rejected &&
            decision != WorkflowApprovalDecision.reject)) {
      throw const ContractError(
        'INVALID_WORKFLOW_APPROVAL',
        'Workflow approval request is invalid.',
      );
    }
    if (requestComment != null && requestComment!.length > 1000) {
      throw const ContractError(
        'INVALID_WORKFLOW_APPROVAL',
        'Approval request comment is too long.',
      );
    }
    final reason = decisionReason;
    if (reason != null && (reason.trim().isEmpty || reason.length > 1000)) {
      throw const ContractError(
        'INVALID_WORKFLOW_APPROVAL',
        'Approval decision reason is invalid.',
      );
    }
  }

  WorkflowApprovalRequest decide({
    required WorkflowApprovalDecision decision,
    required String actorUserId,
    required Set<String> actorRoleIds,
    required WorkflowApprovalPolicy policy,
    required int expectedRevision,
    required DateTime decidedAtUtc,
    String? reason,
  }) {
    validate();
    if (status != WorkflowApprovalStatus.pending ||
        revision != expectedRevision ||
        revision >= 2147483647 ||
        !decidedAtUtc.isUtc ||
        !_workflowEntityIdPattern.hasMatch(actorUserId)) {
      throw const ContractError(
        'STALE_WORKFLOW_APPROVAL',
        'Approval is no longer pending or has changed.',
      );
    }
    if ((assignedUserId != null && assignedUserId != actorUserId) ||
        (assignedRoleId != null && !actorRoleIds.contains(assignedRoleId))) {
      throw const ContractError(
        'WORKFLOW_APPROVAL_DENIED',
        'The current user is not assigned to this approval.',
      );
    }
    policy.authorizeDecision(
      requesterUserId: requesterUserId,
      approverUserId: actorUserId,
      currentRoleIds: actorRoleIds,
    );
    final cleanReason = reason?.trim();
    if (decision == WorkflowApprovalDecision.reject &&
        (cleanReason == null || cleanReason.isEmpty)) {
      throw const ContractError(
        'WORKFLOW_APPROVAL_REASON_REQUIRED',
        'Rejection requires a reason.',
      );
    }
    final result = WorkflowApprovalRequest(
      requestId: requestId,
      workflowInstanceId: workflowInstanceId,
      workflowVersion: workflowVersion,
      transitionId: transitionId,
      requesterUserId: requesterUserId,
      requestComment: requestComment,
      assignedUserId: assignedUserId,
      assignedRoleId: assignedRoleId,
      status: decision == WorkflowApprovalDecision.approve
          ? WorkflowApprovalStatus.approved
          : WorkflowApprovalStatus.rejected,
      decision: decision,
      decidedByUserId: actorUserId,
      decisionReason: cleanReason,
      createdAtUtc: createdAtUtc,
      decidedAtUtc: decidedAtUtc,
      revision: revision + 1,
    );
    result.validate();
    return result;
  }

  WorkflowApprovalRequest cancel({
    required String actorUserId,
    required int expectedRevision,
  }) {
    validate();
    if (status != WorkflowApprovalStatus.pending ||
        revision != expectedRevision ||
        revision >= 2147483647) {
      throw const ContractError(
        'STALE_WORKFLOW_APPROVAL',
        'Approval is no longer pending or has changed.',
      );
    }
    if (actorUserId != requesterUserId) {
      throw const ContractError(
        'WORKFLOW_APPROVAL_DENIED',
        'Only the requester can cancel a pending approval.',
      );
    }
    return WorkflowApprovalRequest(
      requestId: requestId,
      workflowInstanceId: workflowInstanceId,
      workflowVersion: workflowVersion,
      transitionId: transitionId,
      requesterUserId: requesterUserId,
      assignedUserId: assignedUserId,
      assignedRoleId: assignedRoleId,
      status: WorkflowApprovalStatus.cancelled,
      createdAtUtc: createdAtUtc,
      revision: revision + 1,
    );
  }

  Map<String, Object?> toJson() => {
        'requestId': requestId,
        'workflowInstanceId': workflowInstanceId,
        'workflowVersion': workflowVersion,
        'transitionId': transitionId,
        'requesterUserId': requesterUserId,
        if (requestComment != null) 'requestComment': requestComment,
        if (assignedUserId != null) 'assignedUserId': assignedUserId,
        if (assignedRoleId != null) 'assignedRoleId': assignedRoleId,
        'status': status.name,
        if (decision != null) 'decision': decision!.name,
        if (decidedByUserId != null) 'decidedByUserId': decidedByUserId,
        if (decisionReason != null) 'decisionReason': decisionReason,
        'createdAtUtc': createdAtUtc.toIso8601String(),
        if (decidedAtUtc != null)
          'decidedAtUtc': decidedAtUtc!.toIso8601String(),
        'revision': revision,
      };

  factory WorkflowApprovalRequest.fromJson(Object? value) {
    final json = requireMap(value, 'workflow approval request');
    const allowedKeys = {
      'requestId',
      'workflowInstanceId',
      'workflowVersion',
      'transitionId',
      'requesterUserId',
      'requestComment',
      'assignedUserId',
      'assignedRoleId',
      'status',
      'decision',
      'decidedByUserId',
      'decisionReason',
      'createdAtUtc',
      'decidedAtUtc',
      'revision',
    };
    if (json.keys.any((key) => !allowedKeys.contains(key))) {
      throw const ContractError(
        'INVALID_WORKFLOW_APPROVAL',
        'Workflow approval request has an unsupported property.',
      );
    }
    final statusName = requireString(json, 'status');
    final status = WorkflowApprovalStatus.values
        .where((value) => value.name == statusName)
        .firstOrNull;
    final decisionName = json['decision'] as String?;
    final decision = decisionName == null
        ? null
        : WorkflowApprovalDecision.values
            .where((value) => value.name == decisionName)
            .firstOrNull;
    final createdAt = DateTime.tryParse(requireString(json, 'createdAtUtc'));
    final decidedAtValue = json['decidedAtUtc'];
    final decidedAt = decidedAtValue == null
        ? null
        : decidedAtValue is String
            ? DateTime.tryParse(decidedAtValue)
            : null;
    if (status == null ||
        (decisionName != null && decision == null) ||
        createdAt == null ||
        !createdAt.isUtc ||
        (decidedAtValue != null && decidedAt == null) ||
        (decidedAt != null && !decidedAt.isUtc) ||
        (json['requestComment'] != null && json['requestComment'] is! String) ||
        (json['assignedUserId'] != null && json['assignedUserId'] is! String) ||
        (json['assignedRoleId'] != null && json['assignedRoleId'] is! String) ||
        (json['decidedByUserId'] != null &&
            json['decidedByUserId'] is! String) ||
        (json['decisionReason'] != null && json['decisionReason'] is! String)) {
      throw const ContractError(
        'INVALID_WORKFLOW_APPROVAL',
        'Workflow approval request has an invalid shape.',
      );
    }
    final request = WorkflowApprovalRequest(
      requestId: requireString(json, 'requestId'),
      workflowInstanceId: requireString(json, 'workflowInstanceId'),
      workflowVersion: requireInt(json, 'workflowVersion', min: 1),
      transitionId: requireString(json, 'transitionId'),
      requesterUserId: requireString(json, 'requesterUserId'),
      requestComment: json['requestComment'] as String?,
      assignedUserId: json['assignedUserId'] as String?,
      assignedRoleId: json['assignedRoleId'] as String?,
      status: status,
      decision: decision,
      decidedByUserId: json['decidedByUserId'] as String?,
      decisionReason: json['decisionReason'] as String?,
      createdAtUtc: createdAt.toUtc(),
      decidedAtUtc: decidedAt?.toUtc(),
      revision: requireInt(json, 'revision', min: 1),
    );
    request.validate();
    return request;
  }
}

/// Pure decision policy for a durable local approval request. Persistence and
/// current-role resolution are owned by Native inside a transaction.
class WorkflowApprovalPolicy {
  const WorkflowApprovalPolicy({
    required this.requiredRoleIds,
    required this.allowRequesterDecision,
  });

  final Set<String> requiredRoleIds;
  final bool allowRequesterDecision;

  void authorizeDecision({
    required String requesterUserId,
    required String approverUserId,
    required Set<String> currentRoleIds,
  }) {
    if (approverUserId.isEmpty ||
        !currentRoleIds.intersection(requiredRoleIds).isNotEmpty ||
        (!allowRequesterDecision && approverUserId == requesterUserId)) {
      throw const ContractError(
        'WORKFLOW_APPROVAL_DENIED',
        'The current user cannot decide this approval.',
      );
    }
  }
}

Never _invalidWorkflow(String message) =>
    throw ContractError('INVALID_WORKFLOW', message);

void _workflowRejectUnknown(Map<String, dynamic> json, Set<String> allowed) {
  if (json.keys.any((key) => !allowed.contains(key))) {
    _invalidWorkflow('Workflow metadata contains an unsupported property.');
  }
}
