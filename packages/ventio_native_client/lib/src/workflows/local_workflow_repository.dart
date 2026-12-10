import 'dart:convert';

import 'package:sqflite_common/sqlite_api.dart';
import 'package:ventio_core/ventio_core.dart';

/// Evaluates an inline condition or pinned S072 condition graph against the
/// current record snapshot. Implementations must fail closed when a declared
/// graph is missing or cannot be authorized.
typedef WorkflowConditionEvaluator =
    Future<bool> Function(
      DatabaseExecutor transaction,
      WorkflowInstanceReference instance,
      WorkflowTransitionDefinition transition,
    );

/// Evaluates the exact S072 condition graph pinned by the transition. The
/// implementation must use this executor and fail closed on missing/stale
/// graph, permission, schema or identity checks.
typedef WorkflowConditionGraphEvaluator =
    Future<bool> Function(
      DatabaseExecutor transaction,
      WorkflowInstanceReference instance,
      WorkflowTransitionDefinition transition,
    );

/// Validates a pinned S072 condition-only profile before publication. The
/// implementation must use the caller transaction and fail closed for a
/// missing, stale, malformed, or action-bearing graph.
typedef WorkflowConditionGraphProfileValidator =
    Future<void> Function(
      DatabaseExecutor transaction,
      String graphId,
      int graphVersion,
    );

/// Runs explicitly configured effects inside the transition transaction.
/// Throwing aborts the state update and its durable lifecycle event.
typedef WorkflowTransitionAction =
    Future<void> Function(
      DatabaseExecutor transaction,
      WorkflowInstanceReference before,
      WorkflowInstanceReference after,
      WorkflowTransitionDefinition transition,
      String eventId,
    );

/// Bridges the repository to the authenticated workspace session and live
/// record policy. The adapter must reject a caller ID that is not the current
/// local account and resolve roles/record access from current policy state.
abstract interface class LocalWorkflowAccessPort {
  Future<void> requireCurrentUser(DatabaseExecutor transaction, String userId);

  Future<void> requirePermission(
    DatabaseExecutor transaction,
    String permission,
  );

  Future<Set<String>> currentRoleIds(
    DatabaseExecutor transaction,
    String currentUserId,
  );

  Future<void> requireRecordPermission(
    DatabaseExecutor transaction,
    WorkflowInstanceReference instance,
    String permission,
  );
}

/// Installs the local, durable workflow tables. Call from the owning workspace
/// migration; all effects and events are kept in the same SQLite transaction.
Future<void> createWorkflowTables(DatabaseExecutor database) async {
  await database.execute('''
    CREATE TABLE IF NOT EXISTS local_workflow_definitions (
      workflow_id TEXT NOT NULL,
      version INTEGER NOT NULL,
      definition_json TEXT NOT NULL,
      published_at_utc TEXT NOT NULL,
      published_by_user_id TEXT NOT NULL,
      PRIMARY KEY (workflow_id, version)
    )
  ''');
  await database.execute('''
    CREATE TABLE IF NOT EXISTS local_workflow_instances (
      instance_id TEXT PRIMARY KEY,
      workflow_id TEXT NOT NULL,
      workflow_version INTEGER NOT NULL,
      state_id TEXT NOT NULL,
      revision INTEGER NOT NULL,
      module_id TEXT NOT NULL,
      doc_type_name TEXT NOT NULL,
      record_id TEXT NOT NULL,
      organization_id TEXT NOT NULL,
      company_id TEXT NOT NULL,
      branch_id TEXT NOT NULL,
      updated_at_utc TEXT NOT NULL,
      FOREIGN KEY (workflow_id, workflow_version)
        REFERENCES local_workflow_definitions(workflow_id, version)
    )
  ''');
  await database.execute('''
    CREATE TABLE IF NOT EXISTS local_workflow_events (
      event_id TEXT PRIMARY KEY,
      instance_id TEXT NOT NULL,
      workflow_version INTEGER NOT NULL,
      transition_id TEXT NOT NULL,
      from_state_id TEXT NOT NULL,
      to_state_id TEXT NOT NULL,
      actor_user_id TEXT NOT NULL,
      prior_revision INTEGER NOT NULL,
      resulting_revision INTEGER NOT NULL,
      occurred_at_utc TEXT NOT NULL,
      FOREIGN KEY (instance_id) REFERENCES local_workflow_instances(instance_id)
    )
  ''');
  await database.execute('''
    CREATE TABLE IF NOT EXISTS local_workflow_approvals (
      request_id TEXT PRIMARY KEY,
      instance_id TEXT NOT NULL,
      workflow_version INTEGER NOT NULL,
      transition_id TEXT NOT NULL,
      status TEXT NOT NULL,
      revision INTEGER NOT NULL,
      request_json TEXT NOT NULL,
      updated_at_utc TEXT NOT NULL,
      FOREIGN KEY (instance_id) REFERENCES local_workflow_instances(instance_id)
    )
  ''');
  await database.execute('''
    CREATE TABLE IF NOT EXISTS local_workflow_approval_events (
      event_id TEXT PRIMARY KEY,
      request_id TEXT NOT NULL,
      actor_user_id TEXT NOT NULL,
      event_type TEXT NOT NULL,
      revision INTEGER NOT NULL,
      occurred_at_utc TEXT NOT NULL,
      FOREIGN KEY (request_id) REFERENCES local_workflow_approvals(request_id)
    )
  ''');
  await database.execute('''
    CREATE INDEX IF NOT EXISTS local_workflow_instance_record_idx
    ON local_workflow_instances(module_id, doc_type_name, record_id)
  ''');
  await database.execute('''
    CREATE INDEX IF NOT EXISTS local_workflow_approval_assignee_idx
    ON local_workflow_approvals(status, updated_at_utc)
  ''');
}

/// Durable local workflow deployment and transition service.
/// Definitions are immutable by (id, version); in-flight instances remain
/// pinned to the exact published version they started on.
final class LocalWorkflowRepository {
  LocalWorkflowRepository({
    required this._database,
    required this._access,
    required this._evaluateCondition,
    required this._evaluateConditionGraph,
    required this._runAction,
    required this._validateConditionGraphProfile,
  });

  final Database _database;
  final LocalWorkflowAccessPort _access;
  final WorkflowConditionEvaluator _evaluateCondition;
  final WorkflowConditionGraphEvaluator _evaluateConditionGraph;
  final WorkflowTransitionAction _runAction;
  final WorkflowConditionGraphProfileValidator _validateConditionGraphProfile;

  Future<void> publish({
    required WorkflowDefinition definition,
    required String actorUserId,
    required DateTime publishedAtUtc,
  }) async {
    definition = WorkflowDefinition.fromJson(definition.toJson());
    if (actorUserId.trim().isEmpty || !publishedAtUtc.isUtc) {
      throw const ContractError(
        'INVALID_WORKFLOW_PUBLISHER',
        'A current local publisher and UTC publication time are required.',
      );
    }
    await _database.transaction((txn) async {
      await _access.requireCurrentUser(txn, actorUserId);
      await _access.requirePermission(txn, 'platform.extensions.manage');
      for (final transition in definition.transitions) {
        final graphId = transition.conditionGraphId;
        final graphVersion = transition.conditionGraphVersion;
        if ((graphId == null) != (graphVersion == null)) {
          throw const ContractError(
            'INVALID_WORKFLOW_CONDITION_GRAPH',
            'A condition graph requires an exact ID and version.',
          );
        }
        if (graphId != null && graphVersion != null) {
          await _validateConditionGraphProfile(txn, graphId, graphVersion);
        }
      }
      final existing = await txn.query(
        'local_workflow_definitions',
        where: 'workflow_id = ? AND version = ?',
        whereArgs: [definition.id, definition.version],
        limit: 1,
      );
      if (existing.isNotEmpty) {
        final prior = jsonDecode(existing.single['definition_json']! as String);
        if (jsonEncode(prior) != jsonEncode(definition.toJson())) {
          throw const ContractError(
            'WORKFLOW_VERSION_IMMUTABLE',
            'A published workflow version cannot be replaced.',
          );
        }
        return;
      }
      final latest = await txn.rawQuery(
        'SELECT MAX(version) AS version FROM local_workflow_definitions WHERE workflow_id = ?',
        [definition.id],
      );
      final currentVersion = latest.single['version'] as int?;
      if (currentVersion != null && definition.version <= currentVersion) {
        throw const ContractError(
          'WORKFLOW_VERSION_STALE',
          'A new deployment must use a higher workflow version.',
        );
      }
      await txn.insert('local_workflow_definitions', {
        'workflow_id': definition.id,
        'version': definition.version,
        'definition_json': jsonEncode(definition.toJson()),
        'published_at_utc': publishedAtUtc.toIso8601String(),
        'published_by_user_id': actorUserId,
      });
    }, exclusive: true);
  }

  Future<WorkflowDefinition?> definition({
    required String id,
    required int version,
    required String actorUserId,
  }) => _database.transaction((txn) async {
    await _access.requireCurrentUser(txn, actorUserId);
    await _access.requirePermission(txn, 'platform.records.read');
    final rows = await txn.query(
      'local_workflow_definitions',
      columns: ['definition_json'],
      where: 'workflow_id = ? AND version = ?',
      whereArgs: [id, version],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    final raw = jsonDecode(rows.single['definition_json']! as String);
    return WorkflowDefinition.fromJson(raw as Map<String, dynamic>);
  });

  Future<WorkflowInstanceReference> start({
    required String instanceId,
    required String workflowId,
    required int workflowVersion,
    required String moduleId,
    required String docTypeName,
    required String recordId,
    required String organizationId,
    required String companyId,
    required String branchId,
    required String actorUserId,
    required DateTime startedAtUtc,
  }) async {
    if (actorUserId.trim().isEmpty || !startedAtUtc.isUtc) {
      throw const ContractError(
        'INVALID_WORKFLOW_START',
        'A current local actor and UTC start time are required.',
      );
    }
    return _database.transaction((txn) async {
      await _access.requireCurrentUser(txn, actorUserId);
      await _access.requirePermission(txn, 'platform.records.update');
      final rows = await txn.query(
        'local_workflow_definitions',
        columns: ['definition_json'],
        where: 'workflow_id = ? AND version = ?',
        whereArgs: [workflowId, workflowVersion],
        limit: 1,
      );
      if (rows.isEmpty) {
        throw const ContractError(
          'WORKFLOW_NOT_PUBLISHED',
          'The selected workflow version is not published.',
        );
      }
      final json = jsonDecode(rows.single['definition_json']! as String);
      final definition = WorkflowDefinition.fromJson(
        json as Map<String, dynamic>,
      );
      final reference = WorkflowInstanceReference(
        instanceId: instanceId,
        workflowId: workflowId,
        workflowVersion: workflowVersion,
        stateId: definition.initialStateId,
        revision: 1,
        moduleId: moduleId,
        docTypeName: docTypeName,
        recordId: recordId,
        organizationId: organizationId,
        companyId: companyId,
        branchId: branchId,
      )..validate();
      await _access.requireRecordPermission(
        txn,
        reference,
        'platform.records.update',
      );
      await txn.insert('local_workflow_instances', {
        'instance_id': reference.instanceId,
        'workflow_id': reference.workflowId,
        'workflow_version': reference.workflowVersion,
        'state_id': reference.stateId,
        'revision': reference.revision,
        'module_id': reference.moduleId,
        'doc_type_name': reference.docTypeName,
        'record_id': reference.recordId,
        'organization_id': reference.organizationId,
        'company_id': reference.companyId,
        'branch_id': reference.branchId,
        'updated_at_utc': startedAtUtc.toIso8601String(),
      });
      return reference;
    }, exclusive: true);
  }

  Future<WorkflowInstanceReference> transition({
    required String instanceId,
    required String transitionId,
    required int expectedRevision,
    required String actorUserId,
    required String eventId,
    required DateTime occurredAtUtc,
  }) async {
    return _database.transaction(
      (transaction) => transitionWithin(
        transaction,
        instanceId: instanceId,
        transitionId: transitionId,
        expectedRevision: expectedRevision,
        actorUserId: actorUserId,
        eventId: eventId,
        occurredAtUtc: occurredAtUtc,
      ),
      exclusive: true,
    );
  }

  /// Executes a pinned transition on the caller's transaction. Durable job
  /// handlers use this seam so effects, event, and queue acknowledgement can
  /// commit atomically without a nested transaction.
  Future<WorkflowInstanceReference> transitionWithin(
    Transaction transaction, {
    required String instanceId,
    required String transitionId,
    required int expectedRevision,
    required String actorUserId,
    required String eventId,
    required DateTime occurredAtUtc,
  }) async {
    if (actorUserId.trim().isEmpty ||
        eventId.trim().isEmpty ||
        !occurredAtUtc.isUtc) {
      throw const ContractError(
        'INVALID_WORKFLOW_ACTOR',
        'A current local actor, event identity and UTC timestamp are required.',
      );
    }
    await _access.requireCurrentUser(transaction, actorUserId);
    await _access.requirePermission(transaction, 'platform.records.update');
    final rows = await transaction.query(
      'local_workflow_instances',
      where: 'instance_id = ?',
      whereArgs: [instanceId],
      limit: 1,
    );
    if (rows.isEmpty) {
      throw const ContractError(
        'WORKFLOW_INSTANCE_MISSING',
        'Workflow instance was not found.',
      );
    }
    final before = _referenceFromRow(rows.single);
    await _access.requireRecordPermission(
      transaction,
      before,
      'platform.records.update',
    );
    if (before.revision != expectedRevision) {
      throw const ContractError(
        'STALE_WORKFLOW_INSTANCE',
        'Workflow instance has changed.',
      );
    }
    final definitionRows = await transaction.query(
      'local_workflow_definitions',
      columns: ['definition_json'],
      where: 'workflow_id = ? AND version = ?',
      whereArgs: [before.workflowId, before.workflowVersion],
      limit: 1,
    );
    if (definitionRows.isEmpty) {
      throw const ContractError(
        'WORKFLOW_VERSION_MISSING',
        'Pinned workflow definition is missing.',
      );
    }
    final raw = jsonDecode(definitionRows.single['definition_json']! as String);
    final definition = WorkflowDefinition.fromJson(raw as Map<String, dynamic>);
    final edge = definition.transition(transitionId);
    if (edge == null || edge.fromStateId != before.stateId) {
      throw const ContractError(
        'INVALID_WORKFLOW_TRANSITION',
        'Transition does not leave the current state.',
      );
    }
    final roles = await _access.currentRoleIds(transaction, actorUserId);
    if (!edge.requiredRoleIds.any(roles.contains)) {
      throw const ContractError(
        'WORKFLOW_TRANSITION_DENIED',
        'Current user lacks a transition role.',
      );
    }
    if (edge.condition != null &&
        !await _evaluateCondition(transaction, before, edge)) {
      throw const ContractError(
        'WORKFLOW_CONDITION_FAILED',
        'Workflow condition is not satisfied.',
      );
    }
    if ((edge.conditionGraphId != null || edge.conditionGraphVersion != null) &&
        !await _evaluateConditionGraph(transaction, before, edge)) {
      throw const ContractError(
        'WORKFLOW_CONDITION_FAILED',
        'Workflow condition is not satisfied.',
      );
    }
    if (before.revision >= 2147483647) {
      throw const ContractError(
        'WORKFLOW_REVISION_EXHAUSTED',
        'Workflow revision limit was reached.',
      );
    }
    final after = WorkflowInstanceReference(
      instanceId: before.instanceId,
      workflowId: before.workflowId,
      workflowVersion: before.workflowVersion,
      stateId: edge.toStateId,
      revision: before.revision + 1,
      moduleId: before.moduleId,
      docTypeName: before.docTypeName,
      recordId: before.recordId,
      organizationId: before.organizationId,
      companyId: before.companyId,
      branchId: before.branchId,
    )..validate();
    await _runAction(transaction, before, after, edge, eventId);
    final updated = await transaction.update(
      'local_workflow_instances',
      {
        'state_id': after.stateId,
        'revision': after.revision,
        'updated_at_utc': occurredAtUtc.toIso8601String(),
      },
      where: 'instance_id = ? AND revision = ?',
      whereArgs: [instanceId, expectedRevision],
    );
    if (updated != 1) {
      throw const ContractError(
        'STALE_WORKFLOW_INSTANCE',
        'Workflow instance changed concurrently.',
      );
    }
    await transaction.insert('local_workflow_events', {
      'event_id': eventId,
      'instance_id': instanceId,
      'workflow_version': before.workflowVersion,
      'transition_id': edge.id,
      'from_state_id': before.stateId,
      'to_state_id': after.stateId,
      'actor_user_id': actorUserId,
      'prior_revision': before.revision,
      'resulting_revision': after.revision,
      'occurred_at_utc': occurredAtUtc.toIso8601String(),
    });
    return after;
  }

  Future<List<Map<String, Object?>>> events({
    required String instanceId,
    required String actorUserId,
  }) => _database.transaction((txn) async {
    await _access.requireCurrentUser(txn, actorUserId);
    await _access.requirePermission(txn, 'platform.records.read');
    final rows = await txn.query(
      'local_workflow_instances',
      where: 'instance_id = ?',
      whereArgs: [instanceId],
      limit: 1,
    );
    if (rows.isEmpty) {
      throw const ContractError(
        'WORKFLOW_INSTANCE_MISSING',
        'Workflow instance was not found.',
      );
    }
    final instance = _referenceFromRow(rows.single);
    await _access.requireRecordPermission(
      txn,
      instance,
      'platform.records.read',
    );
    return txn.query(
      'local_workflow_events',
      where: 'instance_id = ?',
      whereArgs: [instanceId],
      orderBy: 'resulting_revision ASC',
    );
  });

  WorkflowInstanceReference _referenceFromRow(Map<String, Object?> row) =>
      WorkflowInstanceReference.fromJson({
        'instanceId': row['instance_id'],
        'workflowId': row['workflow_id'],
        'workflowVersion': row['workflow_version'],
        'stateId': row['state_id'],
        'revision': row['revision'],
        'moduleId': row['module_id'],
        'docTypeName': row['doc_type_name'],
        'recordId': row['record_id'],
        'organizationId': row['organization_id'],
        'companyId': row['company_id'],
        'branchId': row['branch_id'],
      });
}
