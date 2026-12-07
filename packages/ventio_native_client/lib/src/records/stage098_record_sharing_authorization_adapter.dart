import 'package:sqflite_common/sqlite_api.dart';
import 'package:ventio_core/ventio_core.dart';

import '../identity/local_identity_repository.dart';
import '../schema/schema_models.dart';
import 'local_record_models.dart';
import 'local_record_permissions_repository.dart';
import 'local_record_repository.dart';
import 'stage098_local_record_sharing.dart';

/// Production authorization adapter for local record share lifecycle.
/// Share management is restricted to the active workspace owner. Shared
/// operation resolution only reports existing canonical read access until the
/// record repositories have an explicit no-ALLOW-vs-DENY decision path.
final class Stage098LocalRecordSharingAuthorizationAdapter
    implements LocalRecordSharingAuthorizationPort {
  const Stage098LocalRecordSharingAuthorizationAdapter({
    required LocalIdentityRepository identity,
    required LocalSchemaReadPort schema,
    required LocalRecordPermissionsRepository rowPermissions,
    required LocalRecordRepository records,
  }) : _identity = identity,
       _schema = schema,
       _rowPermissions = rowPermissions,
       _records = records;

  final LocalIdentityRepository _identity;
  final LocalSchemaReadPort _schema;
  final LocalRecordPermissionsRepository _rowPermissions;
  final LocalRecordRepository _records;

  @override
  Object? captureSessionToken() => _identity.authenticatedLocalSession;

  @override
  bool isSessionCurrent(Object token, String workspaceId, String userId) {
    final session = _identity.authenticatedLocalSession;
    return identical(token, session) && session?.workspaceId == workspaceId &&
        session?.userId == userId;
  }

  @override
  Future<String> requireAuthenticatedUserId(DatabaseExecutor executor) async {
    final session = _identity.authenticatedLocalSession;
    if (session == null) throw _denied();
    final users = await executor.query(
      localUsersTableName,
      columns: const ['user_id'],
      where: "workspace_id = ? AND user_id = ? AND state = 'ACTIVE'",
      whereArgs: [session.workspaceId, session.userId],
      limit: 1,
    );
    if (users.isEmpty) throw _denied();
    return session.userId;
  }

  @override
  Future<void> requireGrantAuthority(
    DatabaseExecutor executor,
    LocalRecordSharingTarget target,
    String actorUserId, {
    LocalRecordShareAccess requestedAccess = LocalRecordShareAccess.read,
    bool lifecycleOnly = false,
  }) async {
    final session = _identity.authenticatedLocalSession;
    if (session == null || session.workspaceId != target.workspaceId ||
        session.userId != actorUserId) throw _denied();
    final workspace = await executor.query(
      localWorkspaceTableName,
      columns: const ['owner_user_id'],
      where: 'workspace_id = ? AND singleton = 1',
      whereArgs: [target.workspaceId],
      limit: 1,
    );
    if (workspace.isEmpty || workspace.single['owner_user_id'] != actorUserId) {
      throw _denied();
    }
    if (await requireAuthenticatedUserId(executor) != actorUserId) throw _denied();
    // Owner cleanup of exact grant metadata is not record access or creation.
    if (lifecycleOnly) return;
    await _identity.requireLocalPermissionWithin(executor,
      requestedAccess == LocalRecordShareAccess.write
          ? 'platform.records.update'
          : 'platform.records.read');
    final definition = DocTypeDefinition.fromJson(await _schema.loadActiveDocType(
      executor, target.moduleId, target.docTypeName,
    ));
    _schema.requireOperation(definition, 'read');
    final rows = await executor.query(
      localRecordsTableName,
      where: '''record_id = ? AND module_id = ? AND doctype_name = ?
        AND organization_id = ? AND company_id = ? AND branch_id = ?
        AND is_deleted = 0 AND authority_state = 'LOCAL_ONLY'
        AND pending_command_id IS NULL''',
      whereArgs: [
        target.recordId, target.moduleId, target.docTypeName,
        target.scope.organizationId, target.scope.companyId,
        target.scope.branchId,
      ],
      limit: 1,
    );
    if (rows.isEmpty) throw _denied();
    final record = LocalExtensionRecord.fromRow(rows.single);
    await _rowPermissions.requireRowAccess(
      executor,
      moduleId: target.moduleId,
      docTypeName: target.docTypeName,
      operation: 'read',
      values: record.values,
    );
    if (requestedAccess == LocalRecordShareAccess.write) {
      if (record.documentStatus != 0) throw _denied();
      _schema.requireOperation(definition, 'update');
      await _rowPermissions.requireRowAccess(
        executor,
        moduleId: target.moduleId,
        docTypeName: target.docTypeName,
        operation: 'update',
        values: record.values,
      );
    }
  }

  @override
  Future<void> requireGrantManagementAuthority(
    DatabaseExecutor executor,
    LocalRecordSharingTarget target,
    String actorUserId,
  ) async {
    final session = _identity.authenticatedLocalSession;
    if (session == null || session.workspaceId != target.workspaceId ||
        session.userId != actorUserId) {
      throw _denied();
    }
    final workspace = await executor.query(
      localWorkspaceTableName,
      columns: const ['owner_user_id'],
      where: 'workspace_id = ? AND singleton = 1',
      whereArgs: [target.workspaceId],
      limit: 1,
    );
    final users = await executor.query(
      localUsersTableName,
      columns: const ['user_id'],
      where: "workspace_id = ? AND user_id = ? AND state = 'ACTIVE'",
      whereArgs: [target.workspaceId, actorUserId],
      limit: 1,
    );
    if (workspace.isEmpty || workspace.single['owner_user_id'] != actorUserId ||
        users.isEmpty) {
      throw _denied();
    }
    await _identity.requireLocalPermissionWithin(
      executor,
      'platform.records.read',
    );
    final definition = DocTypeDefinition.fromJson(
      await _schema.loadActiveDocType(
        executor,
        target.moduleId,
        target.docTypeName,
      ),
    );
    _schema.requireOperation(definition, 'read');
    final rows = await executor.query(
      localRecordsTableName,
      columns: const ['record_id'],
      where: '''record_id = ? AND module_id = ? AND doctype_name = ?
        AND organization_id = ? AND company_id = ? AND branch_id = ?
        AND is_deleted = 0''',
      whereArgs: [
        target.recordId,
        target.moduleId,
        target.docTypeName,
        target.scope.organizationId,
        target.scope.companyId,
        target.scope.branchId,
      ],
      limit: 1,
    );
    if (rows.isEmpty ||
        !identical(session, _identity.authenticatedLocalSession) ||
        session.workspaceId != target.workspaceId ||
        session.userId != actorUserId) {
      throw _denied();
    }
  }

  @override
  Future<bool> originalGrantorStillEligible(
    DatabaseExecutor executor, {
    required LocalRecordSharingTarget target,
    required String grantorUserId,
    required LocalRecordShareAccess requestedAccess,
  }) async {
    if (grantorUserId.trim().isEmpty || grantorUserId.length > 256) {
      return false;
    }
    // This adapter's existing grant policy is owner-only. Check the original
    // principal directly in the current database snapshot; never replace the
    // recipient's authenticated session or recursively invoke share access.
    final workspace = await executor.query(
      localWorkspaceTableName,
      columns: const ['owner_user_id'],
      where: 'workspace_id = ? AND singleton = 1',
      whereArgs: [target.workspaceId],
      limit: 1,
    );
    final user = await executor.query(
      localUsersTableName,
      columns: const ['state'],
      where: 'workspace_id = ? AND user_id = ?',
      whereArgs: [target.workspaceId, grantorUserId],
      limit: 1,
    );
    if (workspace.isEmpty ||
        workspace.single['owner_user_id'] != grantorUserId ||
        user.isEmpty ||
        user.single['state'] != 'ACTIVE') {
      return false;
    }
    final definition = DocTypeDefinition.fromJson(
      await _schema.loadActiveDocType(
        executor,
        target.moduleId,
        target.docTypeName,
      ),
    );
    _schema.requireOperation(definition, 'read');
    if (requestedAccess == LocalRecordShareAccess.write) {
      _schema.requireOperation(definition, 'update');
    }
    final rows = await executor.query(
      localRecordsTableName,
      where: '''record_id = ? AND module_id = ? AND doctype_name = ?
        AND organization_id = ? AND company_id = ? AND branch_id = ?
        AND is_deleted = 0 AND authority_state = 'LOCAL_ONLY'
        AND pending_command_id IS NULL''',
      whereArgs: [
        target.recordId,
        target.moduleId,
        target.docTypeName,
        target.scope.organizationId,
        target.scope.companyId,
        target.scope.branchId,
      ],
      limit: 1,
    );
    if (rows.isEmpty) return false;
    final record = LocalExtensionRecord.fromRow(rows.single);
    if (!await _rowPermissions.allowsUserRowWithin(
      executor,
      workspaceId: target.workspaceId,
      userId: grantorUserId,
      moduleId: target.moduleId,
      docTypeName: target.docTypeName,
      operation: 'read',
      values: record.values,
    )) {
      return false;
    }
    if (requestedAccess == LocalRecordShareAccess.write) {
      if (record.documentStatus != 0 ||
          !await _rowPermissions.allowsUserRowWithin(
            executor,
            workspaceId: target.workspaceId,
            userId: grantorUserId,
            moduleId: target.moduleId,
            docTypeName: target.docTypeName,
            operation: 'update',
            values: record.values,
          )) {
        return false;
      }
    }
    // The grantor's live read policy is part of continued eligibility. A
    // WRITE grant also requires live update policy; this resolves the stored
    // principal directly and never switches the current recipient session.
    return true;
  }

  @override
  Future<void> requireEligibleRecipient(
    DatabaseExecutor executor, {
    required String workspaceId,
    required String recipientUserId,
  }) async {
    final rows = await executor.query(
      localUsersTableName,
      columns: const ['user_id'],
      where: "workspace_id = ? AND user_id = ? AND state = 'ACTIVE'",
      whereArgs: [workspaceId, recipientUserId],
      limit: 1,
    );
    if (rows.isEmpty) throw _denied();
  }

  @override
  Future<void> requireEligibleRoleRecipient(
    DatabaseExecutor executor, {
    required String workspaceId,
    required String recipientRoleId,
  }) async {
    final rows = await executor.query(
      localRolesTableName,
      columns: const ['role_kind'],
      where: 'workspace_id = ? AND role_id = ?',
      whereArgs: [workspaceId, recipientRoleId],
      limit: 1,
    );
    if (rows.isEmpty ||
        !{'MEMBER', 'CUSTOM'}.contains(rows.single['role_kind'])) {
      throw _denied();
    }
  }

  @override
  Future<Set<String>> activeRoleIdsForUser(
    DatabaseExecutor executor, {
    required String workspaceId,
    required String userId,
  }) async {
    final rows = await executor.rawQuery('''
      SELECT a.role_id FROM $localRoleAssignmentsTableName a
      JOIN $localUsersTableName u
        ON u.workspace_id = a.workspace_id AND u.user_id = a.user_id
      JOIN $localRolesTableName r
        ON r.workspace_id = a.workspace_id AND r.role_id = a.role_id
      WHERE a.workspace_id = ? AND a.user_id = ?
        AND u.state = 'ACTIVE' AND r.role_kind IN ('MEMBER', 'CUSTOM')
      ORDER BY a.role_id ASC LIMIT 65
    ''', [workspaceId, userId]);
    if (rows.length > 64) return const {};
    return rows.map((row) => row['role_id']).whereType<String>().toSet();
  }

  @override
  Future<bool> permitsSharedOperation(
    DatabaseExecutor executor, {
    required LocalRecordSharingTarget target,
    required String userId,
    required String operation,
    required LocalRecordShareAccess grantAccess,
    String? recipientRoleId,
  }) async {
    final session = _identity.authenticatedLocalSession;
    if (session == null || session.workspaceId != target.workspaceId ||
        session.userId != userId ||
        (operation != 'read' && operation != 'write') ||
        (grantAccess != LocalRecordShareAccess.read &&
            grantAccess != LocalRecordShareAccess.write) ||
        (operation == 'write' && grantAccess != LocalRecordShareAccess.write)) {
      return false;
    }
    final permission = operation == 'read'
        ? 'platform.records.read'
        : 'platform.records.update';
    await _identity.requireLocalPermissionWithin(executor, permission);
    final definition = DocTypeDefinition.fromJson(await _schema.loadActiveDocType(
      executor, target.moduleId, target.docTypeName,
    ));
    final schemaOperation = operation == 'write' ? 'update' : 'read';
    _schema.requireOperation(definition, schemaOperation);
    if (operation == 'write') {
      final rows = await executor.query(
        localRecordsTableName,
        where: '''record_id = ? AND module_id = ? AND doctype_name = ?
          AND organization_id = ? AND company_id = ? AND branch_id = ?
          AND is_deleted = 0 AND authority_state = 'LOCAL_ONLY'
          AND pending_command_id IS NULL''',
        whereArgs: [
          target.recordId,
          target.moduleId,
          target.docTypeName,
          target.scope.organizationId,
          target.scope.companyId,
          target.scope.branchId,
        ],
        limit: 1,
      );
      if (rows.isEmpty) return false;
      final current = LocalExtensionRecord.fromRow(rows.single);
      if (current.documentStatus != 0) return false;
      // Explicit update DENY and corrupt policy still throw; only a missing
      // matching ALLOW may be supplied by the active write grant.
      await _rowPermissions.rowAccessAllowsShareWithUnknownFields(
        executor,
        moduleId: target.moduleId,
        docTypeName: target.docTypeName,
        operation: 'update',
        values: current.values,
        unknownFields: const {},
      );
    }
    // The canonical read path still applies active local state, exact scope,
    // field projection and explicit DENY policy. Only the absent matching
    // ALLOW check is deferred to the grant resolver.
    return _records.canReadTargetWithin(
      executor,
      moduleId: target.moduleId,
      docTypeName: target.docTypeName,
      recordId: target.recordId,
      scope: target.scope,
      allowWithoutMatchingRowPolicy: true,
    );
  }

  @override
  Future<bool> permitsSharedOperationForUser(
    DatabaseExecutor executor, {
    required LocalRecordSharingTarget target,
    required String userId,
    required String operation,
    required LocalRecordShareAccess grantAccess,
    String? recipientRoleId,
  }) async {
    if (operation != 'read' ||
        (grantAccess != LocalRecordShareAccess.read && grantAccess != LocalRecordShareAccess.write) ||
        userId.trim().isEmpty || userId.length > 256) {
      return false;
    }
    if (!await _identity.userHasPermissionWithin(
      executor,
      workspaceId: target.workspaceId,
      userId: userId,
      permission: 'platform.records.read',
    )) return false;
    final definition = DocTypeDefinition.fromJson(await _schema.loadActiveDocType(
      executor, target.moduleId, target.docTypeName,
    ));
    _schema.requireOperation(definition, 'read');
    final rows = await executor.query(
      localRecordsTableName,
      columns: const ['record_id'],
      where: '''record_id = ? AND module_id = ? AND doctype_name = ?
        AND organization_id = ? AND company_id = ? AND branch_id = ?
        AND is_deleted = 0 AND authority_state = 'LOCAL_ONLY'
        AND pending_command_id IS NULL''',
      whereArgs: [
        target.recordId,
        target.moduleId,
        target.docTypeName,
        target.scope.organizationId,
        target.scope.companyId,
        target.scope.branchId,
      ],
      limit: 1,
    );
    return rows.length == 1;
  }

  static ExtensionStoreException _denied() => const ExtensionStoreException(
    'LOCAL_RECORD_PERMISSION_DENIED', 'The record is not available.',
  );
}
