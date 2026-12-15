import 'dart:convert';

import 'package:sqflite_common/sqlite_api.dart';
import 'package:ventio_core/ventio_core.dart';

import '../identity/local_identity_repository.dart';
import '../local_data/local_store_contracts.dart';
import '../local_data/local_store_transaction.dart';
import '../schema/local_schema_repository.dart';

const localRecordFieldPoliciesTableName = 'local_record_field_policies';

typedef LocalRecordFieldMetadataCacheObserver =
    void Function(LocalRecordFieldMetadataCacheStats stats);

final class LocalRecordFieldMetadataCacheStats {
  const LocalRecordFieldMetadataCacheStats({
    required this.hits,
    required this.misses,
    required this.admissions,
    required this.admissionBypasses,
    required this.evictions,
    required this.peakEstimatedBytes,
    required this.disposals,
  });

  final int hits;
  final int misses;
  final int admissions;
  final int admissionBypasses;
  final int evictions;
  final int peakEstimatedBytes;
  final int disposals;
}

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
    LocalRecordFieldMetadataCache? metadataCache,
  });
}

/// Bounded, transaction-local structural metadata for repeated field checks.
/// It intentionally stores no authorization result. The byte limit is a
/// conservative estimate: serialized schemas are charged at four times their
/// UTF-8 size plus 128 bytes for decoded objects and map/list overhead; other
/// entries include UTF-8 payload bytes plus fixed per-entry/row overhead.
/// Callers must dispose it when the read transaction ends, including on error.
final class LocalRecordFieldMetadataCache {
  LocalRecordFieldMetadataCache(this._transaction);

  static const _maxEntries = 128;
  static const _maxBytes = 256 * 1024;

  Transaction? _transaction;

  final Map<String, String?> _workspaceOwners = {};
  final Map<String, DocTypeDefinition> _schemas = {};
  final Map<String, Set<String>> _roleAssignments = {};
  final Map<String, List<Map<String, Object?>>> _policies = {};
  final List<({String key, _MetadataKind kind, int bytes})> _insertionOrder =
      [];
  int _estimatedBytes = 0;
  int _hits = 0;
  int _misses = 0;
  int _admissions = 0;
  int _admissionBypasses = 0;
  int _evictions = 0;
  int _peakEstimatedBytes = 0;
  int _disposals = 0;
  bool _disposed = false;

  bool get disposed => _disposed;

  bool isBoundTo(DatabaseExecutor executor) =>
      !_disposed && identical(_transaction, executor);

  bool hasWorkspaceOwner(String key) => _has(_workspaceOwners, key);
  String? workspaceOwner(String key) =>
      _disposed ? null : _workspaceOwners[key];

  void cacheWorkspaceOwner(String key, String? value) => _put(
    _workspaceOwners,
    key,
    value,
    _estimatedStringBytes(key) + _estimatedStringBytes(value) + 32,
    _MetadataKind.workspaceOwner,
  );

  DocTypeDefinition? schema(String key) => _disposed ? null : _schemas[key];
  bool hasSchema(String key) => _has(_schemas, key);
  void cacheSchema(String key, DocTypeDefinition value, int estimatedBytes) =>
      _put(
        _schemas,
        key,
        value,
        estimatedBytes * 4 + 128 + _estimatedStringBytes(key),
        _MetadataKind.schema,
      );

  Set<String>? roleAssignments(String key) =>
      _disposed ? null : _roleAssignments[key];
  bool hasRoleAssignments(String key) => _has(_roleAssignments, key);
  void cacheRoleAssignments(String key, Set<String> value) => _put(
    _roleAssignments,
    key,
    Set<String>.unmodifiable(value),
    _estimatedStringBytes(key) +
        value.fold<int>(32, (size, role) => size + _estimatedStringBytes(role)),
    _MetadataKind.roleAssignments,
  );

  List<Map<String, Object?>>? policies(String key) =>
      _disposed ? null : _policies[key];
  bool hasPolicies(String key) => _has(_policies, key);
  void cachePolicies(String key, List<Map<String, Object?>> value) {
    if (value.length > 64) {
      _admissionBypasses++;
      return;
    }
    _put(
      _policies,
      key,
      List<Map<String, Object?>>.unmodifiable(
        value.map((row) => Map<String, Object?>.unmodifiable(row)),
      ),
      _estimatedStringBytes(key) +
          value.fold<int>(32, (size, row) {
            final roleId = row['role_id'];
            final effect = row['effect'];
            return size +
                (roleId is String ? _estimatedStringBytes(roleId) : 8) +
                (effect is String ? _estimatedStringBytes(effect) : 8) +
                32;
          }),
      _MetadataKind.policies,
    );
  }

  static int _estimatedStringBytes(String? value) =>
      value == null ? 0 : utf8.encode(value).length;

  bool _has<T>(Map<String, T> entries, String key) {
    if (_disposed) return false;
    final found = entries.containsKey(key);
    if (found) {
      _hits++;
    } else {
      _misses++;
    }
    return found;
  }

  LocalRecordFieldMetadataCacheStats get stats =>
      LocalRecordFieldMetadataCacheStats(
        hits: _hits,
        misses: _misses,
        admissions: _admissions,
        admissionBypasses: _admissionBypasses,
        evictions: _evictions,
        peakEstimatedBytes: _peakEstimatedBytes,
        disposals: _disposals,
      );

  void _put<T>(
    Map<String, T> target,
    String key,
    T value,
    int bytes,
    _MetadataKind kind,
  ) {
    if (_disposed ||
        target.containsKey(key) ||
        bytes < 0 ||
        bytes > _maxBytes) {
      _admissionBypasses++;
      return;
    }
    while (_insertionOrder.length >= _maxEntries ||
        _estimatedBytes + bytes > _maxBytes) {
      _evictOldest();
    }
    target[key] = value;
    _estimatedBytes += bytes;
    _admissions++;
    if (_estimatedBytes > _peakEstimatedBytes) {
      _peakEstimatedBytes = _estimatedBytes;
    }
    _insertionOrder.add((key: key, kind: kind, bytes: bytes));
  }

  void _evictOldest() {
    if (_insertionOrder.isEmpty) return;
    final oldest = _insertionOrder.removeAt(0);
    switch (oldest.kind) {
      case _MetadataKind.workspaceOwner:
        _workspaceOwners.remove(oldest.key);
      case _MetadataKind.schema:
        _schemas.remove(oldest.key);
      case _MetadataKind.roleAssignments:
        _roleAssignments.remove(oldest.key);
      case _MetadataKind.policies:
        _policies.remove(oldest.key);
    }
    _estimatedBytes -= oldest.bytes;
    _evictions++;
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _workspaceOwners.clear();
    _schemas.clear();
    _roleAssignments.clear();
    _policies.clear();
    _insertionOrder.clear();
    _estimatedBytes = 0;
    _transaction = null;
    _disposals++;
  }
}

enum _MetadataKind { workspaceOwner, schema, roleAssignments, policies }

/// Workspace-local owner-managed field rights. Subject and roles come only
/// from the current internal identity repository; callers cannot select them.
final class LocalRecordFieldPermissionsRepository
    implements LocalRecordFieldTransactionPermissionPort {
  const LocalRecordFieldPermissionsRepository({
    required this._transactions,
    required this._identity,
    required this._schema,
    this.enableTransactionMetadataCache = true,
    this.metadataCacheObserver,
  });

  static const operations = {'read', 'create', 'update'};
  static const effects = {'ALLOW', 'DENY'};

  final LocalStoreTransactionCoordinator _transactions;
  final LocalIdentityRepository _identity;
  final LocalSchemaRepository _schema;
  final bool enableTransactionMetadataCache;
  final LocalRecordFieldMetadataCacheObserver? metadataCacheObserver;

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
        metadataCache: null,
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
    LocalRecordFieldMetadataCache? metadataCache,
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
      metadataCache:
          enableTransactionMetadataCache &&
              metadataCache?.isBoundTo(executor) == true
          ? metadataCache
          : null,
    );
  }

  /// Evaluates a bounded set of field choices in one caller-owned snapshot.
  /// Operation permission is checked once for the batch; every field still
  /// passes canonical path validation and its own live snapshot policy.
  /// No permission result survives this method or its transaction.
  Future<Set<String>> allowedFieldPathsWithin(
    Transaction transaction, {
    required String moduleId,
    required String docTypeName,
    required Iterable<String> fieldPaths,
    required String operation,
  }) async {
    _transactions.ensureOpen();
    if (!operations.contains(operation)) return const <String>{};
    final session = _identity.authenticatedLocalSession;
    await _identity.requireLocalPermissionWithin(
      transaction, 'platform.records.$operation',
    );
    if (session == null ||
        !identical(session, _identity.authenticatedLocalSession)) {
      return const <String>{};
    }
    final cache = enableTransactionMetadataCache
        ? LocalRecordFieldMetadataCache(transaction)
        : null;
    try {
      final allowed = <String>{};
      for (final path in fieldPaths) {
        if (!identical(session, _identity.authenticatedLocalSession)) {
          return const <String>{};
        }
        final permitted = cache == null
            ? await allowsFieldWithin(
                transaction,
                moduleId: moduleId,
                docTypeName: docTypeName,
                fieldPath: path,
                operation: operation,
              )
            : await _allowsField(
                transaction,
                moduleId: moduleId,
                docTypeName: docTypeName,
                fieldPath: path,
                operation: operation,
                metadataCache: cache,
              );
        if (permitted) allowed.add(path);
      }
      if (!identical(session, _identity.authenticatedLocalSession)) {
        return const <String>{};
      }
      return Set<String>.unmodifiable(allowed);
    } finally {
      cache?.dispose();
    }
  }

  Future<bool> _allowsField(
    DatabaseExecutor executor, {
    required String moduleId,
    required String docTypeName,
    required String fieldPath,
    required String operation,
    LocalRecordFieldMetadataCache? metadataCache,
  }) async {
    final session = _identity.authenticatedLocalSession;
    if (session == null) return false;
    final workspaceKey = jsonEncode([session.workspaceId]);
    String? ownerUserId;
    if (metadataCache?.hasWorkspaceOwner(workspaceKey) ?? false) {
      ownerUserId = metadataCache!.workspaceOwner(workspaceKey);
    } else {
      final workspaceRows = await executor.query(
        localWorkspaceTableName,
        columns: const ['owner_user_id'],
        where: 'workspace_id = ? AND singleton = 1',
        whereArgs: [session.workspaceId],
        limit: 1,
      );
      if (workspaceRows.isEmpty) return false;
      final owner = workspaceRows.single['owner_user_id'];
      ownerUserId = owner is String ? owner : null;
      metadataCache?.cacheWorkspaceOwner(workspaceKey, ownerUserId);
    }
    try {
      final schemaKey = jsonEncode([
        session.workspaceId,
        moduleId,
        docTypeName,
      ]);
      late final DocTypeDefinition definition;
      if (metadataCache?.hasSchema(schemaKey) ?? false) {
        definition = metadataCache!.schema(schemaKey)!;
      } else {
        final metadata = await _schema.loadActiveDocType(
          executor,
          moduleId,
          docTypeName,
        );
        definition = DocTypeDefinition.fromJson(metadata);
        metadataCache?.cacheSchema(
          schemaKey,
          definition,
          utf8.encode(jsonEncode(metadata)).length,
        );
      }
      if (!_isCanonicalFieldPath(definition, fieldPath)) return false;
    } on Object {
      return false;
    }
    if (ownerUserId == session.userId) return true;

    final roleKey = jsonEncode([session.workspaceId, session.userId]);
    late final Set<String> roleIds;
    if (metadataCache?.hasRoleAssignments(roleKey) ?? false) {
      roleIds = metadataCache!.roleAssignments(roleKey)!;
    } else {
      final assignments = await executor.query(
        localRoleAssignmentsTableName,
        columns: const ['role_id'],
        where: 'workspace_id = ? AND user_id = ?',
        whereArgs: [session.workspaceId, session.userId],
      );
      roleIds = assignments
          .map((row) => row['role_id'])
          .whereType<String>()
          .toSet();
      metadataCache?.cacheRoleAssignments(roleKey, roleIds);
    }
    if (roleIds.isEmpty) return false;
    final policyKey = jsonEncode([
      session.workspaceId,
      moduleId,
      docTypeName,
      fieldPath,
      operation,
    ]);
    late final List<Map<String, Object?>> rows;
    if (metadataCache?.hasPolicies(policyKey) ?? false) {
      rows = metadataCache!.policies(policyKey)!;
    } else {
      final queried = await executor.query(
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
      rows = queried.map((row) => Map<String, Object?>.from(row)).toList();
      metadataCache?.cachePolicies(policyKey, rows);
    }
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
    if (!operations.contains(operation) ||
        userId.trim().isEmpty ||
        userId.length > 256) {
      return false;
    }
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
    final assignments = await executor.rawQuery(
      '''
      SELECT a.role_id FROM $localRoleAssignmentsTableName a
      JOIN $localRolesTableName r
        ON r.workspace_id = a.workspace_id AND r.role_id = a.role_id
      WHERE a.workspace_id = ? AND a.user_id = ?
        AND r.role_kind IN ('MEMBER', 'CUSTOM')
      ORDER BY a.role_id ASC LIMIT 65
    ''',
      [workspaceId, userId],
    );
    if (assignments.isEmpty || assignments.length > 64) return false;
    final roleIds = assignments
        .map((row) => row['role_id'])
        .whereType<String>()
        .toSet();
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
