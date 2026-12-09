import 'package:ventio_core/ventio_core.dart';

import 'local_business_rule_models.dart';
import 'local_record_models.dart';

final _conditionActionId = RegExp(r'^[a-z][a-z0-9_-]{0,63}$');
final _conditionActionDocType = RegExp(r'^[A-Z][A-Za-z0-9_]{0,79}$');
const maxLocalConditionActionAutomaticActions = 64;

/// Local activation input for one immutable, versioned S072 graph.
class LocalConditionActionActivationRequest {
  LocalConditionActionActivationRequest({
    required this.moduleId,
    required this.docTypeName,
    required this.graphId,
    required this.graphVersion,
    required this.graph,
    Iterable<AutomaticActionDefinition> automaticActions = const [],
    this.automaticActionScope,
  }) : automaticActions = List.unmodifiable(automaticActions);

  final String moduleId;
  final String docTypeName;
  final String graphId;
  final int graphVersion;
  final ConditionActionGraph graph;
  final List<AutomaticActionDefinition> automaticActions;

  /// Exact tenant scope for every S073 binding in [automaticActions]. This is
  /// never inferred from the authenticated user or treated as a wildcard.
  final RecordScope? automaticActionScope;

  void validate() {
    if (!isValidModuleId(moduleId) ||
        !_conditionActionDocType.hasMatch(docTypeName) ||
        !_conditionActionId.hasMatch(graphId) ||
        graphVersion < 1 ||
        graphVersion > 2147483647) {
      throw const ContractError(
        'INVALID_CONDITION_ACTION_IDENTITY',
        'The local condition/action graph identity is invalid.',
      );
    }
    ConditionActionGraph.fromJson(graph.toJson());
    if (automaticActions.length > maxLocalConditionActionAutomaticActions) {
      throw const ContractError(
        'INVALID_CONDITION_ACTION_AUTOMATION',
        'The activation contains more automatic bindings than the local limit.',
      );
    }
    if (automaticActions.isEmpty) {
      _validateAutomaticActionScope(automaticActionScope);
      return;
    }
    final scope = automaticActionScope;
    if (scope == null) {
      throw const ContractError(
        'INVALID_CONDITION_ACTION_SCOPE',
        'Automatic action bindings require an explicit tenant scope.',
      );
    }
    _validateAutomaticActionScope(scope);
    final triggerIds = <String>{};
    final automationVersions = <String>{};
    final approvedGraph = AutomaticActionGraphIdentity(
      id: graphId,
      version: graphVersion,
    );
    for (final definition in automaticActions) {
      if (!definition.enabled ||
          (definition.eventKind == LocalLifecycleEventKind.recordDeleted &&
              definition.phase == LocalLifecycleEventPhase.afterCommit) ||
          definition.graph != approvedGraph ||
          !triggerIds.add(definition.triggerId) ||
          !automationVersions.add('${definition.id}:${definition.version}')) {
        throw const ContractError(
          'INVALID_CONDITION_ACTION_AUTOMATION',
          'Automatic bindings must be unique, enabled, phase-supported definitions of this graph revision.',
        );
      }
      AutomaticActionValidator().validate(
        definition,
        approvedGraph: approvedGraph,
      );
    }
  }

  void _validateAutomaticActionScope(RecordScope? scope) {
    if (scope == null) return;
    try {
      scope.validate();
    } on ArgumentError {
      throw const ContractError(
        'INVALID_CONDITION_ACTION_SCOPE',
        'Automatic action bindings require a valid tenant scope.',
      );
    }
  }
}

/// Manual invocation of one active graph against bounded current bindings.
class LocalConditionActionRunRequest {
  LocalConditionActionRunRequest({
    required this.moduleId,
    required this.docTypeName,
    required this.graphId,
    required this.graphVersion,
    required this.executionId,
    required this.scope,
    required Iterable<LocalBusinessRuleInvocation> invocations,
  }) : invocations = List.unmodifiable(invocations);

  final String moduleId;
  final String docTypeName;
  final String graphId;
  final int graphVersion;
  final String executionId;
  final RecordScope scope;
  final List<LocalBusinessRuleInvocation> invocations;

  void validate() {
    if (!isValidModuleId(moduleId) ||
        !_conditionActionDocType.hasMatch(docTypeName) ||
        !_conditionActionId.hasMatch(graphId) ||
        graphVersion < 1 ||
        graphVersion > 2147483647 ||
        !_conditionActionId.hasMatch(executionId) ||
        invocations.isEmpty ||
        invocations.length > 100) {
      throw const ContractError(
        'INVALID_CONDITION_ACTION_IDENTITY',
        'The local condition/action run identity or batch bound is invalid.',
      );
    }
    scope.validate();
  }
}

class LocalConditionActionEffectResult {
  const LocalConditionActionEffectResult({
    required this.actionNodeId,
    required this.kind,
    this.targetAlias,
    this.recordId,
    this.revision,
    this.messageKey,
    this.messageOrdinal,
  });

  final String actionNodeId;
  final String kind;
  final String? targetAlias;
  final String? recordId;
  final int? revision;
  final String? messageKey;
  final int? messageOrdinal;

  Map<String, dynamic> toJson() => {
    'actionNodeId': actionNodeId,
    'kind': kind,
    if (targetAlias != null) 'targetAlias': targetAlias,
    if (recordId != null) 'recordId': recordId,
    if (revision != null) 'revision': revision,
    if (messageKey != null) 'messageKey': messageKey,
    if (messageOrdinal != null) 'messageOrdinal': messageOrdinal,
  };

  factory LocalConditionActionEffectResult.fromJson(Object? value) {
    final json = requireMap(value, 'condition/action effect result');
    return LocalConditionActionEffectResult(
      actionNodeId: requireString(json, 'actionNodeId'),
      kind: requireString(json, 'kind'),
      targetAlias: json['targetAlias'] as String?,
      recordId: json['recordId'] as String?,
      revision: json['revision'] as int?,
      messageKey: json['messageKey'] as String?,
      messageOrdinal: json['messageOrdinal'] as int?,
    );
  }
}

class LocalConditionActionInvocationResult {
  LocalConditionActionInvocationResult({
    required this.index,
    required this.status,
    this.errorCode,
    required this.changedRecords,
    Iterable<LocalConditionActionEffectResult> effects = const [],
  }) : effects = List.unmodifiable(effects);

  final int index;
  final String status;
  final String? errorCode;
  final int changedRecords;
  final List<LocalConditionActionEffectResult> effects;

  Map<String, dynamic> toJson() => {
    'index': index,
    'status': status,
    if (errorCode != null) 'errorCode': errorCode,
    'changedRecords': changedRecords,
    'effects': effects.map((effect) => effect.toJson()).toList(),
  };

  factory LocalConditionActionInvocationResult.fromJson(Object? value) {
    final json = requireMap(value, 'condition/action invocation result');
    final effects = requireList(json, 'effects');
    return LocalConditionActionInvocationResult(
      index: requireInt(json, 'index', min: 0),
      status: requireString(json, 'status'),
      errorCode: json['errorCode'] as String?,
      changedRecords: requireInt(json, 'changedRecords', min: 0),
      effects: effects.map(LocalConditionActionEffectResult.fromJson),
    );
  }
}

/// Atomic manual S072 run response; includes no record field values.
class LocalConditionActionRunReport {
  LocalConditionActionRunReport({
    required this.receiptId,
    required this.attempted,
    required this.succeeded,
    required this.skipped,
    required this.failed,
    required this.committed,
    required this.replayed,
    required Iterable<LocalConditionActionInvocationResult> rows,
  }) : rows = List.unmodifiable(rows);

  final String receiptId;
  final int attempted;
  final int succeeded;
  final int skipped;
  final int failed;
  final bool committed;
  final bool replayed;
  final List<LocalConditionActionInvocationResult> rows;

  LocalConditionActionRunReport asReplay() => LocalConditionActionRunReport(
    receiptId: receiptId,
    attempted: attempted,
    succeeded: succeeded,
    skipped: skipped,
    failed: failed,
    committed: committed,
    replayed: true,
    rows: rows,
  );

  Map<String, dynamic> toJson() => {
    'version': 1,
    'receiptId': receiptId,
    'attempted': attempted,
    'succeeded': succeeded,
    'skipped': skipped,
    'failed': failed,
    'committed': committed,
    'replayed': replayed,
    'rows': rows.map((row) => row.toJson()).toList(),
  };

  factory LocalConditionActionRunReport.fromJson(Object? value) {
    final json = requireMap(value, 'condition/action run report');
    if (requireInt(json, 'version', min: 1, max: 1) != 1) {
      throw const ContractError(
        'INVALID_CONDITION_ACTION_RECEIPT',
        'The stored condition/action receipt version is unsupported.',
      );
    }
    final rows = requireList(json, 'rows');
    return LocalConditionActionRunReport(
      receiptId: requireString(json, 'receiptId'),
      attempted: requireInt(json, 'attempted', min: 0, max: 100),
      succeeded: requireInt(json, 'succeeded', min: 0, max: 100),
      skipped: requireInt(json, 'skipped', min: 0, max: 100),
      failed: requireInt(json, 'failed', min: 0, max: 100),
      committed: json['committed'] == true,
      replayed: json['replayed'] == true,
      rows: rows.map(LocalConditionActionInvocationResult.fromJson),
    );
  }
}
