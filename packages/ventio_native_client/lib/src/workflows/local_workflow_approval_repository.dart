import 'dart:convert';

import 'package:sqflite_common/sqlite_api.dart';
import 'package:ventio_core/ventio_core.dart';

import 'local_workflow_repository.dart';

/// Durable maker/checker approval repository. Current role membership and the
/// configured separation-of-duties policy are resolved from trusted sources.
final class LocalWorkflowApprovalRepository {
  LocalWorkflowApprovalRepository({
    required this._database,
    required this._access,
  });

  final Database _database;
  final LocalWorkflowAccessPort _access;

  Future<WorkflowTransitionDefinition> _resolvePinnedTransition(
    DatabaseExecutor transaction,
    WorkflowInstanceReference target,
    WorkflowTransitionDefinition supplied,
  ) async {
    final definitions = await transaction.query(
      'local_workflow_definitions',
      columns: ['definition_json'],
      where: 'workflow_id = ? AND version = ?',
      whereArgs: [target.workflowId, target.workflowVersion],
      limit: 1,
    );
    if (definitions.isEmpty) {
      throw const ContractError(
        'WORKFLOW_VERSION_MISSING',
        'Pinned workflow definition is missing.',
      );
    }
    final raw = jsonDecode(definitions.single['definition_json']! as String);
    final definition = WorkflowDefinition.fromJson(raw as Map<String, dynamic>);
    final pinned = definition.transition(supplied.id);
    if (pinned == null ||
        jsonEncode(pinned.toJson()) != jsonEncode(supplied.toJson())) {
      throw const ContractError(
        'WORKFLOW_TRANSITION_STALE',
        'The approval transition does not match its pinned workflow version.',
      );
    }
    return pinned;
  }

  Future<void> submit({
    required WorkflowApprovalRequest request,
    required String actorUserId,
    required DateTime occurredAtUtc,
  }) async {
    request.validate();
    if (request.requesterUserId != actorUserId ||
        request.status != WorkflowApprovalStatus.pending ||
        request.revision != 1 ||
        !occurredAtUtc.isUtc) {
      throw const ContractError(
        'WORKFLOW_APPROVAL_DENIED',
        'Only the current requester can submit an approval.',
      );
    }
    await _database.transaction((txn) async {
      await _access.requireCurrentUser(txn, actorUserId);
      await _access.requirePermission(txn, 'platform.records.update');
      final instance = await txn.query(
        'local_workflow_instances',
        where: 'instance_id = ? AND workflow_version = ?',
        whereArgs: [request.workflowInstanceId, request.workflowVersion],
        limit: 1,
      );
      if (instance.isEmpty) {
        throw const ContractError(
          'WORKFLOW_INSTANCE_MISSING',
          'Approval target does not exist at the pinned version.',
        );
      }
      final instanceRow = instance.single;
      await _access.requireRecordPermission(
        txn,
        WorkflowInstanceReference.fromJson({
          'instanceId': instanceRow['instance_id'],
          'workflowId': instanceRow['workflow_id'],
          'workflowVersion': instanceRow['workflow_version'],
          'stateId': instanceRow['state_id'],
          'revision': instanceRow['revision'],
          'moduleId': instanceRow['module_id'],
          'docTypeName': instanceRow['doc_type_name'],
          'recordId': instanceRow['record_id'],
          'organizationId': instanceRow['organization_id'],
          'companyId': instanceRow['company_id'],
          'branchId': instanceRow['branch_id'],
        }),
        'platform.records.update',
      );
      final definitions = await txn.query(
        'local_workflow_definitions',
        columns: ['definition_json'],
        where: 'workflow_id = ? AND version = ?',
        whereArgs: [instance.single['workflow_id'], request.workflowVersion],
        limit: 1,
      );
      if (definitions.isEmpty) {
        throw const ContractError(
          'WORKFLOW_VERSION_MISSING',
          'Pinned workflow definition is missing.',
        );
      }
      final rawDefinition = jsonDecode(
        definitions.single['definition_json']! as String,
      );
      final definition = WorkflowDefinition.fromJson(
        rawDefinition as Map<String, dynamic>,
      );
      final transition = definition.transition(request.transitionId);
      if (transition == null ||
          instanceRow['state_id'] != transition.fromStateId ||
          (request.assignedRoleId != null &&
              !transition.requiredRoleIds.contains(request.assignedRoleId))) {
        throw const ContractError(
          'INVALID_WORKFLOW_APPROVAL',
          'Approval assignment is outside the requested transition.',
        );
      }
      await txn.insert('local_workflow_approvals', {
        'request_id': request.requestId,
        'instance_id': request.workflowInstanceId,
        'workflow_version': request.workflowVersion,
        'transition_id': request.transitionId,
        'status': request.status.name,
        'revision': request.revision,
        'request_json': jsonEncode(request.toJson()),
        'updated_at_utc': occurredAtUtc.toIso8601String(),
      });
      await txn.insert('local_workflow_approval_events', {
        'event_id': '${request.requestId}:1',
        'request_id': request.requestId,
        'actor_user_id': actorUserId,
        'event_type': 'submitted',
        'revision': request.revision,
        'occurred_at_utc': occurredAtUtc.toIso8601String(),
      });
    }, exclusive: true);
  }

  Future<WorkflowApprovalRequest?> get({
    required String requestId,
    required String actorUserId,
  }) async {
    return _database.transaction((txn) async {
      await _access.requireCurrentUser(txn, actorUserId);
      await _access.requirePermission(txn, 'platform.records.read');
      final rows = await txn.query(
        'local_workflow_approvals',
        columns: ['request_json'],
        where: 'request_id = ?',
        whereArgs: [requestId],
        limit: 1,
      );
      if (rows.isEmpty) return null;
      final request = _decodeRequest(rows.single['request_json']);
      await _requireTargetPermission(txn, request, 'platform.records.read');
      return request;
    });
  }

  Future<WorkflowApprovalRequest> decide({
    required String requestId,
    required WorkflowApprovalDecision decision,
    required String actorUserId,
    required int expectedRevision,
    required DateTime decidedAtUtc,
    required String eventId,
    String? reason,
  }) async {
    return _database.transaction((txn) async {
      await _access.requireCurrentUser(txn, actorUserId);
      await _access.requirePermission(txn, 'platform.records.update');
      if (!decidedAtUtc.isUtc || eventId.trim().isEmpty) {
        throw const ContractError(
          'INVALID_WORKFLOW_APPROVAL',
          'Approval decision timestamp or event identity is invalid.',
        );
      }
      final rows = await txn.query(
        'local_workflow_approvals',
        where: 'request_id = ?',
        whereArgs: [requestId],
        limit: 1,
      );
      if (rows.isEmpty) {
        throw const ContractError(
          'WORKFLOW_APPROVAL_MISSING',
          'Approval request was not found.',
        );
      }
      final request = _decodeRequest(rows.single['request_json']);
      final target = await _requireTargetPermission(
        txn,
        request,
        'platform.records.update',
      );
      final definitions = await txn.query(
        'local_workflow_definitions',
        columns: ['definition_json'],
        where: 'workflow_id = ? AND version = ?',
        whereArgs: [target['workflow_id'], request.workflowVersion],
        limit: 1,
      );
      if (definitions.isEmpty) {
        throw const ContractError(
          'WORKFLOW_VERSION_MISSING',
          'Pinned workflow definition is missing.',
        );
      }
      final rawDefinition = jsonDecode(
        definitions.single['definition_json']! as String,
      );
      final definition = WorkflowDefinition.fromJson(
        rawDefinition as Map<String, dynamic>,
      );
      final transition = definition.transition(request.transitionId);
      if (transition == null ||
          target['state_id'] != transition.fromStateId ||
          (request.assignedRoleId != null &&
              !transition.requiredRoleIds.contains(request.assignedRoleId))) {
        throw const ContractError(
          'INVALID_WORKFLOW_APPROVAL',
          'Approval no longer matches the active transition.',
        );
      }
      final pinnedTransition = await _resolvePinnedTransition(
        txn,
        WorkflowInstanceReference.fromJson({
          'instanceId': target['instance_id'],
          'workflowId': target['workflow_id'],
          'workflowVersion': target['workflow_version'],
          'stateId': target['state_id'],
          'revision': target['revision'],
          'moduleId': target['module_id'],
          'docTypeName': target['doc_type_name'],
          'recordId': target['record_id'],
          'organizationId': target['organization_id'],
          'companyId': target['company_id'],
          'branchId': target['branch_id'],
        }),
        transition,
      );
      final policy = WorkflowApprovalPolicy(
        requiredRoleIds: pinnedTransition.requiredRoleIds.toSet(),
        allowRequesterDecision: pinnedTransition.allowRequesterDecision,
      );
      final currentRoleIds = await _access.currentRoleIds(txn, actorUserId);
      final decided = request.decide(
        decision: decision,
        actorUserId: actorUserId,
        actorRoleIds: currentRoleIds,
        policy: policy,
        expectedRevision: expectedRevision,
        decidedAtUtc: decidedAtUtc,
        reason: reason,
      );
      final changed = await txn.update(
        'local_workflow_approvals',
        {
          'status': decided.status.name,
          'revision': decided.revision,
          'request_json': jsonEncode(decided.toJson()),
          'updated_at_utc': decidedAtUtc.toIso8601String(),
        },
        where: 'request_id = ? AND revision = ? AND status = ?',
        whereArgs: [
          requestId,
          expectedRevision,
          WorkflowApprovalStatus.pending.name,
        ],
      );
      if (changed != 1) {
        throw const ContractError(
          'STALE_WORKFLOW_APPROVAL',
          'Approval was decided concurrently.',
        );
      }
      await txn.insert('local_workflow_approval_events', {
        'event_id': eventId,
        'request_id': requestId,
        'actor_user_id': actorUserId,
        'event_type': decided.status.name,
        'revision': decided.revision,
        'occurred_at_utc': decidedAtUtc.toIso8601String(),
      });
      return decided;
    }, exclusive: true);
  }

  Future<WorkflowApprovalRequest> cancel({
    required String requestId,
    required String actorUserId,
    required int expectedRevision,
    required DateTime occurredAtUtc,
    required String eventId,
  }) async {
    return _database.transaction((txn) async {
      await _access.requireCurrentUser(txn, actorUserId);
      await _access.requirePermission(txn, 'platform.records.update');
      if (!occurredAtUtc.isUtc || eventId.trim().isEmpty) {
        throw const ContractError(
          'INVALID_WORKFLOW_APPROVAL',
          'Approval cancellation timestamp or event identity is invalid.',
        );
      }
      final rows = await txn.query(
        'local_workflow_approvals',
        where: 'request_id = ?',
        whereArgs: [requestId],
        limit: 1,
      );
      if (rows.isEmpty) {
        throw const ContractError(
          'WORKFLOW_APPROVAL_MISSING',
          'Approval request was not found.',
        );
      }
      final raw = jsonDecode(rows.single['request_json']! as String);
      final request = WorkflowApprovalRequest.fromJson(
        raw as Map<String, dynamic>,
      );
      await _requireTargetPermission(txn, request, 'platform.records.update');
      final cancelled = request.cancel(
        actorUserId: actorUserId,
        expectedRevision: expectedRevision,
      );
      final changed = await txn.update(
        'local_workflow_approvals',
        {
          'status': cancelled.status.name,
          'revision': cancelled.revision,
          'request_json': jsonEncode(cancelled.toJson()),
          'updated_at_utc': occurredAtUtc.toIso8601String(),
        },
        where: 'request_id = ? AND revision = ? AND status = ?',
        whereArgs: [
          requestId,
          expectedRevision,
          WorkflowApprovalStatus.pending.name,
        ],
      );
      if (changed != 1) {
        throw const ContractError(
          'STALE_WORKFLOW_APPROVAL',
          'Approval was changed concurrently.',
        );
      }
      await txn.insert('local_workflow_approval_events', {
        'event_id': eventId,
        'request_id': requestId,
        'actor_user_id': actorUserId,
        'event_type': 'cancelled',
        'revision': cancelled.revision,
        'occurred_at_utc': occurredAtUtc.toIso8601String(),
      });
      return cancelled;
    }, exclusive: true);
  }

  Future<List<Map<String, Object?>>> events({
    required String requestId,
    required String actorUserId,
  }) => _database.transaction((txn) async {
    await _access.requireCurrentUser(txn, actorUserId);
    await _access.requirePermission(txn, 'platform.records.read');
    final approvals = await txn.query(
      'local_workflow_approvals',
      columns: ['request_json'],
      where: 'request_id = ?',
      whereArgs: [requestId],
      limit: 1,
    );
    if (approvals.isEmpty) {
      throw const ContractError(
        'WORKFLOW_APPROVAL_MISSING',
        'Approval request was not found.',
      );
    }
    final request = _decodeRequest(approvals.single['request_json']);
    await _requireTargetPermission(txn, request, 'platform.records.read');
    return txn.query(
      'local_workflow_approval_events',
      where: 'request_id = ?',
      whereArgs: [requestId],
      orderBy: 'revision ASC',
    );
  });

  WorkflowApprovalRequest _decodeRequest(Object? encoded) {
    final json = jsonDecode(encoded! as String);
    return WorkflowApprovalRequest.fromJson(json as Map<String, dynamic>);
  }

  Future<Map<String, Object?>> _requireTargetPermission(
    DatabaseExecutor txn,
    WorkflowApprovalRequest request,
    String permission,
  ) async {
    final instances = await txn.query(
      'local_workflow_instances',
      where: 'instance_id = ? AND workflow_version = ?',
      whereArgs: [request.workflowInstanceId, request.workflowVersion],
      limit: 1,
    );
    if (instances.isEmpty) {
      throw const ContractError(
        'WORKFLOW_INSTANCE_MISSING',
        'Approval target does not exist at the pinned version.',
      );
    }
    final row = instances.single;
    await _access.requireRecordPermission(
      txn,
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
      }),
      permission,
    );
    return row;
  }
}
