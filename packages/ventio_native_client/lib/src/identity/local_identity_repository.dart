import 'dart:math';

import 'package:sqflite_common/sqlite_api.dart';
import 'package:ventio_core/ventio_core.dart';

import '../local_data/local_store_contracts.dart';

const localWorkspaceTableName = 'local_workspace';
const localUsersTableName = 'local_users';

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
    required Object token,
  }) : _token = token;

  final String workspaceId;
  final String userId;
  final String displayName;
  final Set<String> permissions;
  final Object _token;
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
    implements LocalIdentityStorePort, LocalIdentityGenerationPort {
  LocalIdentityRepository({
    required LocalStoreTransactionBoundary transactions,
    required bool enforceIdentity,
    required DateTime Function() clock,
  }) : _clock = clock,
       _transactions = transactions,
       _enforceIdentity = enforceIdentity;

  final DateTime Function() _clock;
  final LocalStoreTransactionBoundary _transactions;
  final bool _enforceIdentity;
  final Object _sessionToken = Object();
  LocalWorkspaceSession? _localSession;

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
      WHERE w.singleton = 1 AND u.role = 'OWNER' AND u.state = 'ACTIVE'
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
          'role': 'OWNER',
          'state': 'ACTIVE',
          'created_at_utc': now,
          'updated_at_utc': now,
        });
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
        where: "role = 'OWNER' AND state = 'ACTIVE'",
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
        'role': 'OWNER',
        'state': 'ACTIVE',
        'created_at_utc': now,
        'updated_at_utc': now,
      }, conflictAlgorithm: ConflictAlgorithm.abort);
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
        where: "username_key = ? AND role = 'OWNER' AND state = 'ACTIVE'",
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
    if (session == null || !identical(session._token, _sessionToken))
      return null;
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
