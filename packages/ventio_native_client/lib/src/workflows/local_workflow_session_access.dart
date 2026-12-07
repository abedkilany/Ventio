import 'package:sqflite_common/sqlite_api.dart';
import 'package:ventio_core/ventio_core.dart';

import '../identity/local_identity_repository.dart';
import '../records/local_record_permissions_repository.dart';
import 'local_workflow_repository.dart';

typedef WorkflowRecordSnapshotReader = Future<Map<String, dynamic>> Function(
  DatabaseExecutor transaction,
  WorkflowInstanceReference instance,
);

/// Binds workflow operations to the active local account and live row policy.
/// The snapshot reader must read from the supplied transaction and return only
/// the target record's fields; it is never exposed to the caller.
final class LocalWorkflowSessionAccess implements LocalWorkflowAccessPort {
  const LocalWorkflowSessionAccess({
    required LocalOperationAuthorizationPort identity,
    required LocalRecordPermissionsRepository recordPermissions,
    required WorkflowRecordSnapshotReader readRecordSnapshot,
  }) : _identity = identity,
       _recordPermissions = recordPermissions,
       _readRecordSnapshot = readRecordSnapshot;

  final LocalOperationAuthorizationPort _identity;
  final LocalRecordPermissionsRepository _recordPermissions;
  final WorkflowRecordSnapshotReader _readRecordSnapshot;

  @override
  Future<void> requireCurrentUser(
    DatabaseExecutor transaction,
    String userId,
  ) async {
    final session = _identity.authenticatedLocalSession;
    if (session == null || session.userId != userId) _deny();
    final users = await transaction.query(
      localUsersTableName,
      columns: const ['state'],
      where: 'workspace_id = ? AND user_id = ?',
      whereArgs: [session.workspaceId, session.userId],
      limit: 1,
    );
    if (!identical(session, _identity.authenticatedLocalSession) ||
        users.isEmpty ||
        users.single['state'] != 'ACTIVE') {
      _deny();
    }
  }

  @override
  Future<void> requirePermission(
    DatabaseExecutor transaction,
    String permission,
  ) async {
    final session = _identity.authenticatedLocalSession;
    if (session == null) _deny();
    await _identity.requireLocalPermissionWithin(transaction, permission);
    if (!identical(session, _identity.authenticatedLocalSession)) _deny();
  }

  @override
  Future<Set<String>> currentRoleIds(
    DatabaseExecutor transaction,
    String currentUserId,
  ) async {
    final session = _identity.authenticatedLocalSession;
    if (session == null || session.userId != currentUserId) _deny();
    await requireCurrentUser(transaction, currentUserId);
    if (!identical(session, _identity.authenticatedLocalSession)) _deny();
    final roles = await transaction.query(
      localRoleAssignmentsTableName,
      columns: const ['role_id'],
      where: 'workspace_id = ? AND user_id = ?',
      whereArgs: [session.workspaceId, session.userId],
    );
    if (!identical(session, _identity.authenticatedLocalSession)) _deny();
    return roles.map((row) => row['role_id']).whereType<String>().toSet();
  }

  @override
  Future<void> requireRecordPermission(
    DatabaseExecutor transaction,
    WorkflowInstanceReference instance,
    String permission,
  ) async {
    final session = _identity.authenticatedLocalSession;
    if (session == null) _deny();
    final snapshot = await _readRecordSnapshot(transaction, instance);
    if (!identical(session, _identity.authenticatedLocalSession)) _deny();
    await _recordPermissions.requireRowAccess(
      transaction,
      moduleId: instance.moduleId,
      docTypeName: instance.docTypeName,
      operation: switch (permission) {
        'platform.records.read' => 'read',
        'platform.records.create' => 'create',
        _ => 'update',
      },
      values: snapshot,
    );
    if (!identical(session, _identity.authenticatedLocalSession)) _deny();
  }

  Never _deny() => throw StateError('The current local session cannot access this workflow.');
}
