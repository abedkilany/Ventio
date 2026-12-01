import 'dart:math';

import 'package:sqflite_common/sqlite_api.dart';
import 'package:ventio_core/ventio_core.dart';

import '../local_data/local_store_contracts.dart';

const localWorkspaceTableName = 'local_workspace';
const localUsersTableName = 'local_users';
const localRolesTableName = 'local_roles';
const localRoleAssignmentsTableName = 'local_role_assignments';
const localRolePermissionsTableName = 'local_role_permissions';

class LocalWorkspaceInfo {
  const LocalWorkspaceInfo({
    required this.workspaceId,
    required this.workspaceName,
    required this.ownerUserId,
    required this.ownerUsername,
    required this.ownerDisplayName,
    required this.createdAtUtc,
  });

  final String workspaceId;
  final String workspaceName;
  final String ownerUserId;
  final String ownerUsername;
  final String ownerDisplayName;
  final DateTime createdAtUtc;
}

/// In-memory owner capability bound to one repository instance.
class LocalWorkspaceSession {
  const LocalWorkspaceSession._({
    required this.workspaceId,
    required this.userId,
    required this.displayName,
    required this.permissions,
    required this._token,
  });

  final String workspaceId;
  final String userId;
  final String displayName;
  final Set<String> permissions;
  final Object _token;
}

/// Public, credential-free view of one local account.
class LocalUserSummary {
  LocalUserSummary({
    required this.userId,
    required this.username,
    required this.displayName,
    required Iterable<String> roles,
    required bool isOwner,
    required this.state,
    required this.createdAtUtc,
    required this.updatedAtUtc,
  }) : roles = Set.unmodifiable(roles),
       role = isOwner ? 'OWNER' : 'MEMBER';

  final String userId;
  final String username;
  final String displayName;

  /// Normalized role names currently assigned to this identity.
  final Set<String> roles;

  /// S037 compatibility projection. Authorization must use [roles] and the
  /// immutable workspace owner pointer, not this account-kind label.
  final String role;
  final String state;
  final DateTime createdAtUtc;
  final DateTime updatedAtUtc;

  bool get isEnabled => state == 'ACTIVE';
}

class LocalRoleSummary {
  LocalRoleSummary({
    required this.roleId,
    required this.name,
    required this.isReserved,
    required this.isDefaultMemberRole,
    required Iterable<String> grants,
    required Iterable<String> denies,
    required this.createdAtUtc,
    required this.updatedAtUtc,
  }) : grants = Set.unmodifiable(grants),
       denies = Set.unmodifiable(denies);

  final String roleId;
  final String name;
  final bool isReserved;
  final bool isDefaultMemberRole;
  final Set<String> grants;
  final Set<String> denies;
  final DateTime createdAtUtc;
  final DateTime updatedAtUtc;
}

enum LocalPermissionEffect { allow, deny }

class LocalPermissionResolution {
  LocalPermissionResolution({
    required this.isOwner,
    required Iterable<String> grants,
    required Iterable<String> denies,
  }) : grants = Set.unmodifiable(grants),
       denies = Set.unmodifiable(denies);

  final bool isOwner;
  final Set<String> grants;
  final Set<String> denies;

  bool allows(String permission) =>
      isOwner || (grants.contains(permission) && !denies.contains(permission));
}

/// Owner-authorized administration of local account identities.
abstract interface class LocalUserAdministrationPort {
  Future<List<LocalUserSummary>> listLocalUsers();
  Future<LocalUserSummary> createLocalUser({
    required String username,
    required String displayName,
    required String password,
  });
  Future<LocalUserSummary> setLocalUserEnabled({
    required String userId,
    required bool enabled,
  });
}

/// Owner-authorized persistence and resolution of local role policy.
abstract interface class LocalRoleAdministrationPort {
  Future<List<LocalRoleSummary>> listLocalRoles();
  Future<LocalRoleSummary> createLocalRole({required String name});
  Future<LocalRoleSummary> renameLocalRole({
    required String roleId,
    required String name,
  });
  Future<void> deleteLocalRole({required String roleId});
  Future<void> assignLocalRole({
    required String userId,
    required String roleId,
  });
  Future<void> revokeLocalRole({
    required String userId,
    required String roleId,
  });
  Future<LocalRoleSummary> setLocalRolePermission({
    required String roleId,
    required String permission,
    required LocalPermissionEffect effect,
  });
  Future<LocalRoleSummary> removeLocalRolePermission({
    required String roleId,
    required String permission,
  });
  Future<LocalPermissionResolution> resolveLocalUserPermissions({
    required String userId,
  });
}

abstract interface class LocalIdentityStorePort {
  Future<LocalWorkspaceInfo?> getLocalWorkspaceInfo();
  Future<LocalWorkspaceSession> createLocalWorkspace({
    required String workspaceName,
    required String ownerDisplayName,
    required String username,
    required String password,
  });
  Future<bool> requiresLocalOwnerReauthentication();
  Future<LocalWorkspaceSession> reconfigureRestoredLocalOwner({
    required String ownerDisplayName,
    required String username,
    required String password,
  });
  Future<LocalWorkspaceSession?> authenticateLocalOwner({
    required String username,
    required String password,
  });
  void signOutLocalOwner();
  LocalWorkspaceSession? get authenticatedLocalSession;
  LocalWorkspaceSession requireAuthenticatedLocalOwner();
  void requireLocalPermission(String permission);
}

abstract interface class LocalIdentityGenerationPort {
  String newLocalIdentityId();
}

/// Owns local workspace identity SQL and the per-store in-memory session.
/// It shares the application's transaction coordinator and never opens a DB.
class LocalIdentityRepository
    implements
        LocalIdentityStorePort,
        LocalIdentityGenerationPort,
        LocalUserAdministrationPort,
        LocalRoleAdministrationPort {
  LocalIdentityRepository({
    required this._transactions,
    required this._enforceIdentity,
    required this._clock,
  });

  final DateTime Function() _clock;
  final LocalStoreTransactionBoundary _transactions;
  final bool _enforceIdentity;
  final Object _sessionToken = Object();
  LocalWorkspaceSession? _localSession;

  @override
  String newLocalIdentityId() => generateLocalIdentityId();

  @override
  Future<LocalWorkspaceInfo?> getLocalWorkspaceInfo() async {
    _transactions.ensureOpen();
    final rows = await _transactions.withDatabaseExecutor(
      (database) => database.rawQuery('''
      SELECT w.workspace_id, w.display_name AS workspace_name,
        w.created_at_utc, u.user_id, u.username, u.display_name AS owner_name
      FROM $localWorkspaceTableName w
      JOIN $localUsersTableName u ON u.user_id = w.owner_user_id
      WHERE w.singleton = 1 AND u.user_id = w.owner_user_id
        AND u.state = 'ACTIVE'
    '''),
    );
    if (rows.isEmpty) return null;
    final row = rows.single;
    return LocalWorkspaceInfo(
      workspaceId: row['workspace_id']! as String,
      workspaceName: row['workspace_name']! as String,
      ownerUserId: row['user_id']! as String,
      ownerUsername: row['username']! as String,
      ownerDisplayName: row['owner_name']! as String,
      createdAtUtc: DateTime.parse(row['created_at_utc']! as String).toUtc(),
    );
  }

  @override
  Future<LocalWorkspaceSession> createLocalWorkspace({
    required String workspaceName,
    required String ownerDisplayName,
    required String username,
    required String password,
  }) async {
    _transactions.ensureOpen();
    final normalizedWorkspace = workspaceName.trim();
    final normalizedDisplayName = ownerDisplayName.trim();
    final normalizedUsername = username.trim();
    final usernameKey = normalizedUsername.toLowerCase();
    if (normalizedWorkspace.isEmpty || normalizedWorkspace.length > 120) {
      throw ArgumentError('Workspace name must contain 1 to 120 characters.');
    }
    if (normalizedDisplayName.isEmpty || normalizedDisplayName.length > 120) {
      throw ArgumentError('Owner name must contain 1 to 120 characters.');
    }
    if (!AccountPassword.validUsername(normalizedUsername)) {
      throw ArgumentError(
        'Username must contain 3 to 64 supported letters, numbers or symbols.',
      );
    }
    if (!AccountPassword.validPassword(password)) {
      throw ArgumentError(
        'Password must contain at least 15 characters and no more than 1,024 UTF-8 bytes.',
      );
    }
    final workspaceRows = await _transactions.withDatabaseExecutor(
      (database) => database.query(localWorkspaceTableName, limit: 1),
    );
    if (workspaceRows.isNotEmpty) {
      throw StateError('A local workspace has already been created.');
    }
    final verifier = await AccountPassword.hash(password);
    final workspaceId = generateLocalIdentityId();
    final ownerId = generateLocalIdentityId();
    final now = _clock().toUtc().toIso8601String();
    try {
      await _transactions.runRetryingWrite((transaction) async {
        if ((await transaction.query(
          localWorkspaceTableName,
          limit: 1,
        )).isNotEmpty) {
          throw StateError('A local workspace has already been created.');
        }
        await transaction.insert(localWorkspaceTableName, {
          'singleton': 1,
          'workspace_id': workspaceId,
          'display_name': normalizedWorkspace,
          'owner_user_id': ownerId,
          'created_at_utc': now,
        });
        await transaction.insert(localUsersTableName, {
          'user_id': ownerId,
          'workspace_id': workspaceId,
          'username': normalizedUsername,
          'username_key': usernameKey,
          'display_name': normalizedDisplayName,
          'password_verifier': verifier,
          'state': 'ACTIVE',
          'created_at_utc': now,
          'updated_at_utc': now,
        });
        final builtIns = await _ensureBuiltInRoles(
          transaction,
          workspaceId: workspaceId,
          timestamp: now,
        );
        await _ensureOwnerRoleAssignment(
          transaction,
          workspaceId: workspaceId,
          ownerUserId: ownerId,
          ownerRoleId: builtIns['OWNER']!,
          timestamp: now,
        );
      });
    } on DatabaseException catch (error) {
      if (error.isUniqueConstraintError()) {
        throw StateError('A local workspace or owner already exists.');
      }
      rethrow;
    }
    return _establishLocalSession(
      workspaceId: workspaceId,
      userId: ownerId,
      displayName: normalizedDisplayName,
    );
  }

  @override
  Future<bool> requiresLocalOwnerReauthentication() async {
    _transactions.ensureOpen();
    final workspace = await _transactions.withDatabaseExecutor(
      (database) => database.query(localWorkspaceTableName, limit: 1),
    );
    if (workspace.isEmpty) return false;
    final owners = await _transactions.withDatabaseExecutor(
      (database) => database.query(
        localUsersTableName,
        where: "user_id = ? AND state = 'ACTIVE'",
        whereArgs: [workspace.single['owner_user_id']],
        limit: 1,
      ),
    );
    return owners.isEmpty;
  }

  @override
  Future<LocalWorkspaceSession> reconfigureRestoredLocalOwner({
    required String ownerDisplayName,
    required String username,
    required String password,
  }) async {
    _transactions.ensureOpen();
    final displayName = ownerDisplayName.trim();
    final normalizedUsername = username.trim();
    if (displayName.isEmpty || displayName.length > 120) {
      throw ArgumentError('Owner name must contain 1 to 120 characters.');
    }
    if (!AccountPassword.validUsername(normalizedUsername)) {
      throw ArgumentError(
        'Username must contain 3 to 64 supported letters, numbers or symbols.',
      );
    }
    if (!AccountPassword.validPassword(password)) {
      throw ArgumentError(
        'Password must contain at least 15 characters and no more than 1,024 UTF-8 bytes.',
      );
    }
    final workspaces = await _transactions.withDatabaseExecutor(
      (database) => database.query(
        localWorkspaceTableName,
        where: 'singleton = 1',
        limit: 1,
      ),
    );
    final users = await _transactions.withDatabaseExecutor(
      (database) => database.query(localUsersTableName, limit: 1),
    );
    if (workspaces.isEmpty || users.isNotEmpty) {
      throw StateError('The restored workspace is not awaiting owner setup.');
    }
    final workspace = workspaces.single;
    final workspaceId = workspace['workspace_id']! as String;
    final userId = workspace['owner_user_id']! as String;
    final verifier = await AccountPassword.hash(password);
    final now = _clock().toUtc().toIso8601String();
    await _transactions.runRetryingWrite((transaction) async {
      await transaction.insert(localUsersTableName, {
        'user_id': userId,
        'workspace_id': workspaceId,
        'username': normalizedUsername,
        'username_key': normalizedUsername.toLowerCase(),
        'display_name': displayName,
        'password_verifier': verifier,
        'state': 'ACTIVE',
        'created_at_utc': now,
        'updated_at_utc': now,
      }, conflictAlgorithm: ConflictAlgorithm.abort);
      final builtIns = await _ensureBuiltInRoles(
        transaction,
        workspaceId: workspaceId,
        timestamp: now,
      );
      await _ensureOwnerRoleAssignment(
        transaction,
        workspaceId: workspaceId,
        ownerUserId: userId,
        ownerRoleId: builtIns['OWNER']!,
        timestamp: now,
      );
    });
    return _establishLocalSession(
      workspaceId: workspaceId,
      userId: userId,
      displayName: displayName,
    );
  }

  @override
  Future<LocalWorkspaceSession?> authenticateLocalOwner({
    required String username,
    required String password,
  }) async {
    _transactions.ensureOpen();
    final key = username.trim().toLowerCase();
    final rows = await _transactions.withDatabaseExecutor(
      (database) => database.query(
        localUsersTableName,
        where: '''username_key = ? AND state = 'ACTIVE'
          AND user_id = (SELECT owner_user_id FROM $localWorkspaceTableName
            WHERE singleton = 1)''',
        whereArgs: [key],
        limit: 1,
      ),
    );
    if (rows.isEmpty) return null;
    final row = rows.single;
    final verifier = row['password_verifier']! as String;
    if (!await AccountPassword.verify(password, verifier)) return null;
    final workspaceId = row['workspace_id']! as String;
    final workspaceRows = await _transactions.withDatabaseExecutor(
      (database) => database.query(
        localWorkspaceTableName,
        where: 'workspace_id = ? AND singleton = 1',
        whereArgs: [workspaceId],
        limit: 1,
      ),
    );
    if (workspaceRows.isEmpty ||
        workspaceRows.single['owner_user_id'] != row['user_id']) {
      throw const FormatException('The local owner/workspace link is invalid.');
    }
    return _establishLocalSession(
      workspaceId: workspaceId,
      userId: row['user_id']! as String,
      displayName: row['display_name']! as String,
    );
  }

  @override
  Future<List<LocalUserSummary>> listLocalUsers() async {
    _transactions.ensureOpen();
    return _transactions.withDatabaseExecutor((database) async {
      final owner = await _requireCurrentOwner(database);
      return List.unmodifiable(await _listUserSummaries(
        database,
        owner['workspace_id']! as String,
        owner['owner_user_id']! as String,
      ));
    });
  }

  @override
  Future<LocalUserSummary> createLocalUser({
    required String username,
    required String displayName,
    required String password,
  }) async {
    _transactions.ensureOpen();
    await _transactions.withDatabaseExecutor(_requireCurrentOwner);
    final normalizedUsername = username.trim();
    final usernameKey = normalizedUsername.toLowerCase();
    final normalizedDisplayName = displayName.trim();
    if (!AccountPassword.validUsername(normalizedUsername)) {
      throw ArgumentError(
        'Username must contain 3 to 64 supported letters, numbers or symbols.',
      );
    }
    if (normalizedDisplayName.isEmpty || normalizedDisplayName.length > 120) {
      throw ArgumentError('User name must contain 1 to 120 characters.');
    }
    if (!AccountPassword.validPassword(password)) {
      throw ArgumentError(
        'Password must contain at least 15 characters and no more than 1,024 UTF-8 bytes.',
      );
    }
    final verifier = await AccountPassword.hash(password);
    final userId = generateLocalIdentityId();
    final now = _clock().toUtc().toIso8601String();
    try {
      return await _transactions.runRetryingWrite((transaction) async {
        final owner = await _requireCurrentOwner(transaction);
        await transaction.insert(localUsersTableName, {
          'user_id': userId,
          'workspace_id': owner['workspace_id'],
          'username': normalizedUsername,
          'username_key': usernameKey,
          'display_name': normalizedDisplayName,
          'password_verifier': verifier,
          'state': 'ACTIVE',
          'created_at_utc': now,
          'updated_at_utc': now,
        }, conflictAlgorithm: ConflictAlgorithm.abort);
        final memberRole = await _roleByKind(transaction,
          owner['workspace_id']! as String, 'MEMBER');
        await transaction.insert(localRoleAssignmentsTableName, {
          'workspace_id': owner['workspace_id'],
          'user_id': userId,
          'role_id': memberRole['role_id'],
          'assigned_at_utc': now,
        });
        return (await _listUserSummaries(transaction,
          owner['workspace_id']! as String,
          owner['owner_user_id']! as String)).singleWhere((u) => u.userId == userId);
      });
    } on DatabaseException catch (error) {
      if (error.isUniqueConstraintError()) {
        throw StateError('A local user with this username already exists.');
      }
      rethrow;
    }
  }

  @override
  Future<List<LocalRoleSummary>> listLocalRoles() async {
    _transactions.ensureOpen();
    return _transactions.withDatabaseExecutor((database) async {
      final owner = await _requireCurrentOwner(database);
      return List.unmodifiable(await _listRoleSummaries(
        database, owner['workspace_id']! as String,
      ));
    });
  }

  @override
  Future<LocalRoleSummary> createLocalRole({required String name}) async {
    final normalized = _normalizeRoleName(name);
    final roleId = generateLocalIdentityId();
    final now = _clock().toUtc().toIso8601String();
    try {
      return await _transactions.runRetryingWrite((database) async {
        final owner = await _requireCurrentOwner(database);
        await database.insert(localRolesTableName, {
          'role_id': roleId,
          'workspace_id': owner['workspace_id'],
          'name': normalized.$1,
          'name_key': normalized.$2,
          'role_kind': 'CUSTOM',
          'is_reserved': 0,
          'created_at_utc': now,
          'updated_at_utc': now,
        });
        return (await _listRoleSummaries(database,
          owner['workspace_id']! as String)).singleWhere((r) => r.roleId == roleId);
      });
    } on DatabaseException catch (error) {
      if (error.isUniqueConstraintError()) {
        throw StateError('A local role with this name already exists.');
      }
      rethrow;
    }
  }

  @override
  Future<LocalRoleSummary> renameLocalRole({
    required String roleId,
    required String name,
  }) async {
    final normalized = _normalizeRoleName(name);
    final now = _clock().toUtc().toIso8601String();
    try {
      return await _transactions.runRetryingWrite((database) async {
        final owner = await _requireCurrentOwner(database);
        final role = await _requireRole(database, owner['workspace_id']!, roleId);
        if (role['is_reserved'] == 1 || role['role_kind'] == 'MEMBER') {
          throw StateError('A built-in local role cannot be renamed.');
        }
        await database.update(localRolesTableName, {
          'name': normalized.$1,
          'name_key': normalized.$2,
          'updated_at_utc': now,
        }, where: 'workspace_id = ? AND role_id = ?',
          whereArgs: [owner['workspace_id'], roleId]);
        return (await _listRoleSummaries(database,
          owner['workspace_id']! as String)).singleWhere((r) => r.roleId == roleId);
      });
    } on DatabaseException catch (error) {
      if (error.isUniqueConstraintError()) {
        throw StateError('A local role with this name already exists.');
      }
      rethrow;
    }
  }

  @override
  Future<void> deleteLocalRole({required String roleId}) async {
    await _transactions.runRetryingWrite((database) async {
      final owner = await _requireCurrentOwner(database);
      final role = await _requireRole(database, owner['workspace_id']!, roleId);
      if (role['is_reserved'] == 1 || role['role_kind'] == 'MEMBER') {
        throw StateError('A built-in local role cannot be deleted.');
      }
      final assigned = await database.query(localRoleAssignmentsTableName,
        columns: const ['user_id'], where: 'workspace_id = ? AND role_id = ?',
        whereArgs: [owner['workspace_id'], roleId], limit: 1);
      if (assigned.isNotEmpty) {
        throw StateError('A local role assigned to users cannot be deleted.');
      }
      await database.delete(localRolesTableName,
        where: 'workspace_id = ? AND role_id = ?',
        whereArgs: [owner['workspace_id'], roleId]);
    });
  }

  @override
  Future<void> assignLocalRole({
    required String userId,
    required String roleId,
  }) async {
    await _transactions.runRetryingWrite((database) async {
      final owner = await _requireCurrentOwner(database);
      final workspaceId = owner['workspace_id']! as String;
      final session = authenticatedLocalSession!;
      if (session.userId == userId) {
        throw StateError('A local user cannot assign a role to themselves.');
      }
      final user = await database.query(localUsersTableName,
        columns: const ['user_id'], where: 'workspace_id = ? AND user_id = ?',
        whereArgs: [workspaceId, userId], limit: 1);
      if (user.isEmpty) throw StateError('The local user does not exist.');
      final role = await _requireRole(database, workspaceId, roleId);
      if (role['role_kind'] == 'OWNER' && userId != owner['owner_user_id']) {
        throw StateError('The owner role belongs only to the workspace owner.');
      }
      await database.insert(localRoleAssignmentsTableName, {
        'workspace_id': workspaceId,
        'user_id': userId,
        'role_id': roleId,
        'assigned_at_utc': _clock().toUtc().toIso8601String(),
      });
    });
  }

  @override
  Future<void> revokeLocalRole({
    required String userId,
    required String roleId,
  }) async {
    await _transactions.runRetryingWrite((database) async {
      final owner = await _requireCurrentOwner(database);
      final role = await _requireRole(database, owner['workspace_id']!, roleId);
      if (role['role_kind'] == 'OWNER' &&
          userId == owner['owner_user_id']) {
        throw StateError('The workspace owner role cannot be revoked.');
      }
      await database.delete(localRoleAssignmentsTableName,
        where: 'workspace_id = ? AND user_id = ? AND role_id = ?',
        whereArgs: [owner['workspace_id'], userId, roleId]);
    });
  }

  @override
  Future<LocalRoleSummary> setLocalRolePermission({
    required String roleId,
    required String permission,
    required LocalPermissionEffect effect,
  }) async {
    final key = _normalizePermission(permission);
    final now = _clock().toUtc().toIso8601String();
    return _transactions.runRetryingWrite((database) async {
      final owner = await _requireCurrentOwner(database);
      final role = await _requireRole(database, owner['workspace_id']!, roleId);
      if (role['is_reserved'] == 1) {
        throw StateError('The reserved owner role permissions cannot be edited.');
      }
      await database.insert(localRolePermissionsTableName, {
        'workspace_id': owner['workspace_id'],
        'role_id': roleId,
        'permission_key': key,
        'effect': effect == LocalPermissionEffect.allow ? 'ALLOW' : 'DENY',
        'created_at_utc': now,
        'updated_at_utc': now,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
      return (await _listRoleSummaries(database,
        owner['workspace_id']! as String)).singleWhere((r) => r.roleId == roleId);
    });
  }

  @override
  Future<LocalRoleSummary> removeLocalRolePermission({
    required String roleId,
    required String permission,
  }) async {
    final key = _normalizePermission(permission);
    return _transactions.runRetryingWrite((database) async {
      final owner = await _requireCurrentOwner(database);
      final role = await _requireRole(database, owner['workspace_id']!, roleId);
      if (role['is_reserved'] == 1) {
        throw StateError('The reserved owner role permissions cannot be edited.');
      }
      await database.delete(localRolePermissionsTableName,
        where: 'workspace_id = ? AND role_id = ? AND permission_key = ?',
        whereArgs: [owner['workspace_id'], roleId, key]);
      return (await _listRoleSummaries(database,
        owner['workspace_id']! as String)).singleWhere((r) => r.roleId == roleId);
    });
  }

  @override
  Future<LocalPermissionResolution> resolveLocalUserPermissions({
    required String userId,
  }) async => _transactions.withDatabaseExecutor((database) async {
    // Until S041 wires current-session role resolution, only an authenticated
    // current owner may read local permission policy.
    final owner = await _requireCurrentOwner(database);
    final workspaceId = owner['workspace_id']! as String;
    final user = await database.query(localUsersTableName,
      columns: const ['user_id'], where: 'workspace_id = ? AND user_id = ?',
      whereArgs: [workspaceId, userId], limit: 1);
    if (user.isEmpty) throw StateError('The local user does not exist.');
    if (userId == owner['owner_user_id']) {
      return LocalPermissionResolution(isOwner: true, grants: const [], denies: const []);
    }
    final rows = await database.rawQuery('''
      SELECT p.permission_key, p.effect FROM $localRoleAssignmentsTableName a
      JOIN $localRolePermissionsTableName p ON p.workspace_id = a.workspace_id
        AND p.role_id = a.role_id
      WHERE a.workspace_id = ? AND a.user_id = ?
    ''', [workspaceId, userId]);
    return LocalPermissionResolution(
      isOwner: false,
      grants: rows.where((r) => r['effect'] == 'ALLOW').map((r) => r['permission_key']! as String),
      denies: rows.where((r) => r['effect'] == 'DENY').map((r) => r['permission_key']! as String),
    );
  });

  Future<List<LocalRoleSummary>> _listRoleSummaries(
    DatabaseExecutor database, String workspaceId,
  ) async {
    final roles = await database.query(localRolesTableName,
      where: 'workspace_id = ?', whereArgs: [workspaceId],
      orderBy: 'role_kind, name_key');
    final result = <LocalRoleSummary>[];
    for (final role in roles) {
      final permissions = await database.query(localRolePermissionsTableName,
        columns: const ['permission_key', 'effect'],
        where: 'workspace_id = ? AND role_id = ?',
        whereArgs: [workspaceId, role['role_id']]);
      result.add(LocalRoleSummary(
        roleId: role['role_id']! as String,
        name: role['name']! as String,
        isReserved: role['is_reserved'] == 1,
        isDefaultMemberRole: role['role_kind'] == 'MEMBER',
        grants: permissions.where((p) => p['effect'] == 'ALLOW').map((p) => p['permission_key']! as String),
        denies: permissions.where((p) => p['effect'] == 'DENY').map((p) => p['permission_key']! as String),
        createdAtUtc: DateTime.parse(role['created_at_utc']! as String).toUtc(),
        updatedAtUtc: DateTime.parse(role['updated_at_utc']! as String).toUtc(),
      ));
    }
    return result;
  }

  Future<Map<String, Object?>> _requireRole(
    DatabaseExecutor database, Object workspaceId, String roleId,
  ) async {
    final rows = await database.query(localRolesTableName,
      where: 'workspace_id = ? AND role_id = ?',
      whereArgs: [workspaceId, roleId], limit: 1);
    if (rows.isEmpty) throw StateError('The local role does not exist.');
    return rows.single;
  }

  Future<Map<String, Object?>> _roleByKind(
    DatabaseExecutor database, String workspaceId, String kind,
  ) async {
    final rows = await database.query(localRolesTableName,
      where: 'workspace_id = ? AND role_kind = ?',
      whereArgs: [workspaceId, kind], limit: 1);
    if (rows.isEmpty) throw StateError('The built-in local role is unavailable.');
    return rows.single;
  }

  Future<Map<String, String>> _ensureBuiltInRoles(
    DatabaseExecutor database, {
    required String workspaceId,
    required String timestamp,
  }) async {
    final owner = await database.query(localRolesTableName,
      where: 'workspace_id = ? AND role_kind = \'OWNER\'',
      whereArgs: [workspaceId], limit: 1);
    final ownerRoleId = owner.isEmpty ? generateLocalIdentityId() : owner.single['role_id']! as String;
    if (owner.isEmpty) await database.insert(localRolesTableName, {
      'role_id': ownerRoleId, 'workspace_id': workspaceId, 'name': 'owner',
      'name_key': 'owner', 'role_kind': 'OWNER', 'is_reserved': 1,
      'created_at_utc': timestamp, 'updated_at_utc': timestamp,
    });
    final member = await database.query(localRolesTableName,
      where: 'workspace_id = ? AND role_kind = \'MEMBER\'',
      whereArgs: [workspaceId], limit: 1);
    final memberRoleId = member.isEmpty ? generateLocalIdentityId() : member.single['role_id']! as String;
    if (member.isEmpty) await database.insert(localRolesTableName, {
      'role_id': memberRoleId, 'workspace_id': workspaceId, 'name': 'member',
      'name_key': 'member', 'role_kind': 'MEMBER', 'is_reserved': 0,
      'created_at_utc': timestamp, 'updated_at_utc': timestamp,
    });
    return {'OWNER': ownerRoleId, 'MEMBER': memberRoleId};
  }

  Future<void> _ensureOwnerRoleAssignment(
    DatabaseExecutor database, {
    required String workspaceId,
    required String ownerUserId,
    required String ownerRoleId,
    required String timestamp,
  }) async {
    await database.insert(localRoleAssignmentsTableName, {
      'workspace_id': workspaceId, 'user_id': ownerUserId,
      'role_id': ownerRoleId, 'assigned_at_utc': timestamp,
    }, conflictAlgorithm: ConflictAlgorithm.ignore);
  }

  (String, String) _normalizeRoleName(String name) {
    final value = name.trim();
    if (value.isEmpty || value.length > 64 ||
        !RegExp(r'^[A-Za-z0-9][A-Za-z0-9 _.-]*$').hasMatch(value)) {
      throw ArgumentError('Role names must be 1 to 64 supported characters.');
    }
    return (value, value.toLowerCase());
  }

  String _normalizePermission(String permission) {
    final value = permission.trim();
    if (value.length > 256 ||
        !RegExp(r'^[a-z][a-z0-9_.]+$').hasMatch(value)) {
      throw ArgumentError('Permission keys must be stable lowercase identifiers.');
    }
    return value;
  }

  @override
  Future<LocalUserSummary> setLocalUserEnabled({
    required String userId,
    required bool enabled,
  }) async {
    _transactions.ensureOpen();
    try {
      return await _transactions.runRetryingWrite((transaction) async {
        final owner = await _requireCurrentOwner(transaction);
        final rows = await transaction.query(
          localUsersTableName,
          where: 'user_id = ? AND workspace_id = ?',
          whereArgs: [userId, owner['workspace_id']],
          limit: 1,
        );
        if (rows.isEmpty) throw StateError('The local user does not exist.');
        final current = rows.single;
        if (userId == owner['owner_user_id']) {
          if (!enabled) {
            throw StateError('The local workspace owner cannot be disabled.');
          }
          return (await _listUserSummaries(transaction,
            owner['workspace_id']! as String,
            owner['owner_user_id']! as String)).singleWhere((u) => u.userId == userId);
        }
        final state = enabled ? 'ACTIVE' : 'DISABLED';
        if (current['state'] == state) {
          return (await _listUserSummaries(transaction,
            owner['workspace_id']! as String,
            owner['owner_user_id']! as String)).singleWhere((u) => u.userId == userId);
        }
        await transaction.update(
          localUsersTableName,
          {'state': state, 'updated_at_utc': _clock().toUtc().toIso8601String()},
          where: 'user_id = ? AND workspace_id = ?',
          whereArgs: [userId, owner['workspace_id']],
        );
        return (await _listUserSummaries(transaction,
          owner['workspace_id']! as String,
          owner['owner_user_id']! as String)).singleWhere((u) => u.userId == userId);
      });
    } on DatabaseException catch (error) {
      if (error.isUniqueConstraintError()) {
        throw StateError('The local owner account cannot be disabled.');
      }
      rethrow;
    }
  }

  Future<Map<String, Object?>> _requireCurrentOwner(
    DatabaseExecutor database,
  ) async {
    final session = authenticatedLocalSession;
    if (session == null) {
      throw const ExtensionStoreException(
        'LOCAL_AUTH_REQUIRED',
        'Sign in to the local workspace owner account before managing users.',
      );
    }
    final owner = await _ownerPointer(database);
    if (session.workspaceId != owner['workspace_id'] ||
        session.userId != owner['owner_user_id'] ||
        owner['state'] != 'ACTIVE') {
      throw const ExtensionStoreException(
        'LOCAL_OWNER_REQUIRED',
        'Only the active local workspace owner can manage users.',
      );
    }
    return owner;
  }

  Future<Map<String, Object?>> _ownerPointer(DatabaseExecutor database) async {
    final rows = await database.rawQuery('''
      SELECT w.workspace_id, w.owner_user_id, u.state
      FROM $localWorkspaceTableName w
      LEFT JOIN $localUsersTableName u ON u.user_id = w.owner_user_id
        AND u.workspace_id = w.workspace_id
      WHERE w.singleton = 1
      LIMIT 1
    ''');
    if (rows.isEmpty) {
      throw const ExtensionStoreException(
        'LOCAL_OWNER_REQUIRED',
        'The local workspace owner record is unavailable.',
      );
    }
    return rows.single;
  }

  Future<List<LocalUserSummary>> _listUserSummaries(
    DatabaseExecutor database, String workspaceId, String ownerUserId,
  ) async {
    final rows = await database.query(localUsersTableName,
      where: 'workspace_id = ?', whereArgs: [workspaceId],
      orderBy: 'created_at_utc ASC, user_id ASC');
    final result = <LocalUserSummary>[];
    for (final row in rows) {
      final assignments = await database.rawQuery('''
        SELECT r.name FROM $localRoleAssignmentsTableName a
        JOIN $localRolesTableName r ON r.workspace_id = a.workspace_id
          AND r.role_id = a.role_id
        WHERE a.workspace_id = ? AND a.user_id = ? ORDER BY r.name_key
      ''', [workspaceId, row['user_id']]);
      result.add(LocalUserSummary(
        userId: row['user_id']! as String,
        username: row['username']! as String,
        displayName: row['display_name']! as String,
        roles: assignments.map((r) => r['name']! as String),
        isOwner: row['user_id'] == ownerUserId,
        state: row['state']! as String,
        createdAtUtc: DateTime.parse(row['created_at_utc']! as String).toUtc(),
        updatedAtUtc: DateTime.parse(row['updated_at_utc']! as String).toUtc(),
      ));
    }
    return result;
  }

  LocalWorkspaceSession _establishLocalSession({
    required String workspaceId,
    required String userId,
    required String displayName,
  }) {
    final session = LocalWorkspaceSession._(
      workspaceId: workspaceId,
      userId: userId,
      displayName: displayName,
      permissions: const {'*'},
      token: _sessionToken,
    );
    _localSession = session;
    return session;
  }

  @override
  void signOutLocalOwner() => _localSession = null;

  @override
  LocalWorkspaceSession? get authenticatedLocalSession {
    _transactions.ensureOpen();
    final session = _localSession;
    if (session == null || !identical(session._token, _sessionToken)) {
      return null;
    }
    return session;
  }

  @override
  LocalWorkspaceSession requireAuthenticatedLocalOwner() {
    final session = authenticatedLocalSession;
    if (session == null) {
      throw const ExtensionStoreException(
        'LOCAL_AUTH_REQUIRED',
        'Sign in to the local workspace before using local data.',
      );
    }
    return session;
  }

  @override
  void requireLocalPermission(String permission) {
    _transactions.ensureOpen();
    _requireLocalPermission(permission);
  }

  void checkLocalPermission(String permission) =>
      _requireLocalPermission(permission);

  void _requireLocalPermission(String permission) {
    if (!_enforceIdentity) return;
    final session = _localSession;
    if (session == null || !identical(session._token, _sessionToken)) {
      throw const ExtensionStoreException(
        'LOCAL_AUTH_REQUIRED',
        'Sign in to the local workspace before using local data.',
      );
    }
    if (!session.permissions.contains('*') &&
        !session.permissions.contains(permission)) {
      throw ExtensionStoreException(
        'LOCAL_PERMISSION_DENIED',
        'The local identity cannot perform $permission.',
      );
    }
  }
}

String generateLocalIdentityId() {
  final random = Random.secure();
  final bytes = List<int>.generate(16, (_) => random.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  final hex = bytes
      .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
      .join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
      '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
}
