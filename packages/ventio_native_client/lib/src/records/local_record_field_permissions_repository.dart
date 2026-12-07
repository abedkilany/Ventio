import 'package:sqflite_common/sqlite_api.dart';
import 'package:ventio_core/ventio_core.dart';

import '../identity/local_identity_repository.dart';
import '../local_data/local_store_contracts.dart';
import '../local_data/local_store_transaction.dart';
import '../schema/local_schema_repository.dart';

const localRecordFieldPoliciesTableName = 'local_record_field_policies';

/// The private field-policy surface used only by trusted record services.
abstract interface class LocalRecordFieldPermissionPort {
  Future<bool> allowsField({
    required String moduleId,
    required String docTypeName,
    required String fieldPath,
    required String operation,
  });
}

/// Executor-aware extension used for authorization rechecks inside writes.
abstract interface class LocalRecordFieldTransactionPermissionPort
    implements LocalRecordFieldPermissionPort {
  Future<bool> allowsFieldWithin(
    DatabaseExecutor executor, {
    required String moduleId,
    required String docTypeName,
    required String fieldPath,
    required String operation,
  });
}

/// Workspace-local owner-managed field rights. Subject and roles come only
/// from the current internal identity repository; callers cannot select them.
final class LocalRecordFieldPermissionsRepository
    implements LocalRecordFieldTransactionPermissionPort {
  const LocalRecordFieldPermissionsRepository({
    required this._transactions,
    required this._identity,
    required this._schema,
  });

  static const operations = {'read', 'create', 'update'};
  static const effects = {'ALLOW', 'DENY'};

  final LocalStoreTransactionCoordinator _transactions;
  final LocalIdentityRepository _identity;
  final LocalSchemaRepository _schema;

  Future<void> setPolicy({
    required String roleId,
    required String moduleId,
    required String docTypeName,
    required String fieldPath,
    required String operation,
    required String effect,
  }) async {
    _transactions.ensureOpen();
    await _identity.requireLocalOwnerAuthority();
    _validateKey(
      roleId: roleId,
      moduleId: moduleId,
      docTypeName: docTypeName,
      fieldPath: fieldPath,
      operation: operation,
      effect: effect,
    );
    await _transactions.runRetryingWrite((transaction) async {
      final session = _identity.authenticatedLocalSession;
      if (session == null) throw _invalidPolicy();
      await _requireCurrentOwner(transaction, session);
      await _requireRole(transaction, session.workspaceId, roleId);
      final definition = DocTypeDefinition.fromJson(
        await _schema.loadActiveDocType(transaction, moduleId, docTypeName),
      );
      if (!_isCanonicalFieldPath(definition, fieldPath)) {
        throw _invalidPolicy();
      }
      await transaction.insert(
        localRecordFieldPoliciesTableName,
        {
          'workspace_id': session.workspaceId,
          'role_id': roleId,
          'module_id': moduleId,
          'doctype_name': docTypeName,
          'field_path': fieldPath,
          'operation': operation,
          'effect': effect,
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    });
  }

  Future<void> removePolicy({
    required String roleId,
    required String moduleId,
    required String docTypeName,
    required String fieldPath,
    required String operation,
  }) async {
    _transactions.ensureOpen();
    await _identity.requireLocalOwnerAuthority();
    if (roleId.isEmpty ||
        moduleId.isEmpty ||
        docTypeName.isEmpty ||
        fieldPath.isEmpty ||
        !operations.contains(operation)) {
      throw _invalidPolicy();
    }
    await _transactions.runRetryingWrite((transaction) async {
      final session = _identity.authenticatedLocalSession;
      if (session == null) throw _invalidPolicy();
      await _requireCurrentOwner(transaction, session);
      await _requireRole(transaction, session.workspaceId, roleId);
      final definition = DocTypeDefinition.fromJson(
        await _schema.loadActiveDocType(transaction, moduleId, docTypeName),
      );
      if (!_isCanonicalFieldPath(definition, fieldPath)) {
        throw _invalidPolicy();
      }
      await transaction.delete(
        localRecordFieldPoliciesTableName,
        where: '''workspace_id = ? AND role_id = ? AND module_id = ?
          AND doctype_name = ? AND field_path = ? AND operation = ?''',
        whereArgs: [
          session.workspaceId,
          roleId,
          moduleId,
          docTypeName,
          fieldPath,
          operation,
        ],
      );
    });
  }

  @override
  Future<bool> allowsField({
    required String moduleId,
    required String docTypeName,
    required String fieldPath,
    required String operation,
  }) async {
    _transactions.ensureOpen();
    if (!operations.contains(operation)) return false;
    await _identity.requireLocalPermission('platform.records.$operation');
    return _transactions.withDatabaseExecutor(
      (executor) => _allowsField(
        executor,
        moduleId: moduleId,
        docTypeName: docTypeName,
        fieldPath: fieldPath,
        operation: operation,
      ),
    );
  }

  @override
  Future<bool> allowsFieldWithin(
    DatabaseExecutor executor, {
    required String moduleId,
    required String docTypeName,
    required String fieldPath,
    required String operation,
  }) async {
    _transactions.ensureOpen();
    if (!operations.contains(operation)) return false;
    await _identity.requireLocalPermissionWithin(
      executor,
      'platform.records.$operation',
    );
    return _allowsField(
      executor,
      moduleId: moduleId,
      docTypeName: docTypeName,
      fieldPath: fieldPath,
      operation: operation,
    );
  }

  Future<bool> _allowsField(
    DatabaseExecutor executor, {
    required String moduleId,
    required String docTypeName,
    required String fieldPath,
    required String operation,
  }) async {
    final session = _identity.authenticatedLocalSession;
    if (session == null) return false;
    final workspaceRows = await executor.query(
      localWorkspaceTableName,
      columns: const ['owner_user_id'],
      where: 'workspace_id = ? AND singleton = 1',
      whereArgs: [session.workspaceId],
      limit: 1,
    );
    if (workspaceRows.isEmpty) return false;
    try {
      final definition = DocTypeDefinition.fromJson(
        await _schema.loadActiveDocType(executor, moduleId, docTypeName),
      );
      if (!_isCanonicalFieldPath(definition, fieldPath)) return false;
    } on Object {
      return false;
    }
    if (workspaceRows.single['owner_user_id'] == session.userId) return true;

    final assignments = await executor.query(
      localRoleAssignmentsTableName,
      columns: const ['role_id'],
      where: 'workspace_id = ? AND user_id = ?',
      whereArgs: [session.workspaceId, session.userId],
    );
    final roleIds = assignments
        .map((row) => row['role_id'])
        .whereType<String>()
        .toSet();
    if (roleIds.isEmpty) return false;
    final rows = await executor.query(
      localRecordFieldPoliciesTableName,
      columns: const ['role_id', 'effect'],
      where: '''workspace_id = ? AND module_id = ? AND doctype_name = ?
        AND field_path = ? AND operation = ?''',
      whereArgs: [
        session.workspaceId,
        moduleId,
        docTypeName,
        fieldPath,
        operation,
      ],
    );
    var allowed = false;
    for (final row in rows) {
      final roleId = row['role_id'];
      if (roleId is! String || !roleIds.contains(roleId)) continue;
      final effect = row['effect'];
      if (effect == 'DENY') return false;
      if (effect == 'ALLOW') {
        allowed = true;
      } else {
        // Corrupt or unsupported declarations fail closed.
        return false;
      }
    }
    return allowed;
  }

  /// Evaluates field read eligibility for a separately identified active
  /// user using live workspace role assignments, without changing session.
  Future<bool> allowsUserFieldWithin(
    DatabaseExecutor executor, {
    required String workspaceId,
    required String userId,
    required String moduleId,
    required String docTypeName,
    required String fieldPath,
    required String operation,
  }) async {
    if (!operations.contains(operation) || userId.trim().isEmpty ||
        userId.length > 256) return false;
    final workspace = await executor.query(
      localWorkspaceTableName,
      columns: const ['owner_user_id'],
      where: 'workspace_id = ? AND singleton = 1',
      whereArgs: [workspaceId],
      limit: 1,
    );
    final user = await executor.query(
      localUsersTableName,
      columns: const ['state'],
      where: 'workspace_id = ? AND user_id = ?',
      whereArgs: [workspaceId, userId],
      limit: 1,
    );
    if (workspace.isEmpty || user.isEmpty || user.single['state'] != 'ACTIVE') {
      return false;
    }
    try {
      final definition = DocTypeDefinition.fromJson(
        await _schema.loadActiveDocType(executor, moduleId, docTypeName),
      );
      if (!_isCanonicalFieldPath(definition, fieldPath)) return false;
    } on Object {
      return false;
    }
    if (workspace.single['owner_user_id'] == userId) return true;
    final assignments = await executor.rawQuery('''
      SELECT a.role_id FROM $localRoleAssignmentsTableName a
      JOIN $localRolesTableName r
        ON r.workspace_id = a.workspace_id AND r.role_id = a.role_id
      WHERE a.workspace_id = ? AND a.user_id = ?
        AND r.role_kind IN ('MEMBER', 'CUSTOM')
      ORDER BY a.role_id ASC LIMIT 65
    ''', [workspaceId, userId]);
    if (assignments.isEmpty || assignments.length > 64) return false;
    final roleIds = assignments.map((row) => row['role_id']).whereType<String>().toSet();
    if (roleIds.length != assignments.length) return false;
    final rows = await executor.query(
      localRecordFieldPoliciesTableName,
      columns: const ['role_id', 'effect'],
      where: '''workspace_id = ? AND module_id = ? AND doctype_name = ?
        AND field_path = ? AND operation = ?''',
      whereArgs: [workspaceId, moduleId, docTypeName, fieldPath, operation],
      orderBy: 'role_id ASC',
      limit: 65,
    );
    if (rows.length > 64) return false;
    var allowed = false;
    for (final row in rows) {
      if (!roleIds.contains(row['role_id'])) continue;
      if (row['effect'] == 'DENY') return false;
      if (row['effect'] == 'ALLOW') {
        allowed = true;
      } else {
        return false;
      }
    }
    return allowed;
  }

  static void _validateKey({
    required String roleId,
    required String moduleId,
    required String docTypeName,
    required String fieldPath,
    required String operation,
    required String effect,
  }) {
    if (roleId.isEmpty ||
        moduleId.isEmpty ||
        docTypeName.isEmpty ||
        fieldPath.isEmpty ||
        !operations.contains(operation) ||
        !effects.contains(effect)) {
      throw _invalidPolicy();
    }
  }

  static bool _isCanonicalFieldPath(DocTypeDefinition definition, String path) {
    final segments = path.split('.');
    if (segments.isEmpty ||
        segments.any(
          (segment) => segment.isEmpty || segment == childRowIdentityKey,
        )) {
      return false;
    }
    Iterable<FieldDefinition> fields = definition.fields;
    for (var index = 0; index < segments.length; index++) {
      final matches = fields.where((field) => field.name == segments[index]);
      if (matches.length != 1) return false;
      final field = matches.single;
      if (index == segments.length - 1) return true;
      final child = field.childDocType;
      if (child == null) return false;
      fields = child.fields;
    }
    return false;
  }

  static Future<void> _requireRole(
    DatabaseExecutor executor,
    String workspaceId,
    String roleId,
  ) async {
    final roles = await executor.query(
      localRolesTableName,
      columns: const ['role_kind'],
      where: 'workspace_id = ? AND role_id = ?',
      whereArgs: [workspaceId, roleId],
      limit: 1,
    );
    if (roles.isEmpty || roles.single['role_kind'] == 'OWNER') {
      throw _invalidPolicy();
    }
  }

  Future<void> _requireCurrentOwner(
    DatabaseExecutor executor,
    LocalWorkspaceSession session,
  ) async {
    final workspace = await executor.query(
      localWorkspaceTableName,
      columns: const ['owner_user_id'],
      where: 'workspace_id = ? AND singleton = 1',
      whereArgs: [session.workspaceId],
      limit: 1,
    );
    final users = await executor.query(
      localUsersTableName,
      columns: const ['state'],
      where: 'workspace_id = ? AND user_id = ?',
      whereArgs: [session.workspaceId, session.userId],
      limit: 1,
    );
    if (workspace.isEmpty ||
        workspace.single['owner_user_id'] != session.userId ||
        users.isEmpty ||
        users.single['state'] != 'ACTIVE') {
      throw _invalidPolicy();
    }
  }

  static ExtensionStoreException _invalidPolicy() =>
      const ExtensionStoreException(
        'LOCAL_FIELD_PERMISSION_DENIED',
        'The requested local field operation is unavailable.',
      );
}
