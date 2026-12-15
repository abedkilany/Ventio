import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:sqflite_common/sqlite_api.dart';
import 'package:ventio_core/ventio_core.dart';

import '../audit/local_audit_event_repository.dart';
import '../local_data/local_store_contracts.dart';
import 'local_password_policy.dart';

const localWorkspaceTableName = 'local_workspace';
const localUsersTableName = 'local_users';
const localRolesTableName = 'local_roles';
const localRoleAssignmentsTableName = 'local_role_assignments';
const localRolePermissionsTableName = 'local_role_permissions';
const _extensionRolePermissionPrefix = 'local-extension:';

/// Revokes only the action grants for the exact module being uninstalled or
/// removed. The caller owns the authorized package lifecycle transaction.
/// Temporary disable/enable does not revoke grants.
Future<void> revokeExtensionActionGrantsForRemovalWithin(
  DatabaseExecutor executor,
  String moduleId,
) async {
  final prefix = '$_extensionRolePermissionPrefix[${jsonEncode(moduleId)},';
  await executor.delete(
    localRolePermissionsTableName,
    where:
        'workspace_id IN (SELECT workspace_id FROM '
        '$localWorkspaceTableName WHERE singleton = 1) '
        'AND substr(permission_key, 1, ?) = ?',
    whereArgs: [prefix.length, prefix],
  );
}

const localOperationPermissionKeys = <String>{
  'platform.records.read',
  'platform.records.create',
  'platform.records.update',
  'platform.records.delete',
  'platform.records.internal_notes.read',
  'platform.records.internal_notes.manage',
  'platform.records.internal_notes.export',
  'platform.extensions.read',
  'platform.extensions.manage',
};
const localAuthAttemptsTableName = 'local_auth_attempts';
const localRememberedOwnerTableName = 'local_remembered_owner';
const localOwnerRecoveryTableName = 'local_owner_recovery';
const localPasswordPolicyTableName = 'local_password_policy';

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
  LocalWorkspaceSession._({
    required this.workspaceId,
    required this.userId,
    required this.displayName,
    required Iterable<String> permissions,
    required this._token,
    this._ownerRecoveryCode,
  }) : permissions = Set.unmodifiable(permissions);

  final String workspaceId;
  final String userId;
  final String displayName;
  final Set<String> permissions;
  final Object _token;
  String? _ownerRecoveryCode;

  /// Returns first-run recovery material once to the onboarding surface.
  String? takeOwnerRecoveryCode() {
    final code = _ownerRecoveryCode;
    _ownerRecoveryCode = null;
    return code;
  }
}

typedef LocalAuthenticatedSessionListener =
    void Function(LocalWorkspaceSession? session);

class LocalWorkspaceSetupResult {
  const LocalWorkspaceSetupResult({
    required this.session,
    required this.ownerRecoveryCode,
  });

  final LocalWorkspaceSession session;
  final String ownerRecoveryCode;
}

class LocalOwnerRecoveryResult {
  const LocalOwnerRecoveryResult({required this.ownerRecoveryCode});

  final String ownerRecoveryCode;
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
      localOperationPermissionKeys.contains(permission) &&
      (isOwner ||
          (grants.contains(permission) && !denies.contains(permission)));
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
  Future<void> requireLocalOwnerAuthority();
  Future<void> requireLocalPermission(String permission);
}

abstract interface class LocalPasswordPolicyPort {
  Future<LocalPasswordPolicy> readLocalPasswordPolicy();
  Future<LocalPasswordPolicy> readPasswordPolicyForCredentialSetup();
  Future<LocalPasswordPolicy> updateLocalPasswordPolicy({
    required int expectedRevision,
    required int minimumLength,
    required bool requireUppercase,
    required bool requireLowercase,
    required bool requireNumber,
    required bool requireSpecialCharacter,
  });
}

abstract interface class LocalOperationAuthorizationPort
    implements LocalIdentityStorePort {
  Future<void> requireLocalPermissionWithin(
    DatabaseExecutor executor,
    String permission,
  );
}

abstract interface class LocalIdentityGenerationPort {
  String newLocalIdentityId();
}

/// Owner credential maintenance that does not expose member sign-in.
abstract interface class LocalOwnerSecurityPort {
  Future<LocalWorkspaceSetupResult> createLocalWorkspaceWithRecovery({
    required String workspaceName,
    required String ownerDisplayName,
    required String username,
    required String password,
  });
  Future<void> changeAuthenticatedOwnerPassword({
    required String currentPassword,
    required String newPassword,
  });
  Future<String?> provisionOwnerRecoveryCodeIfMissing();
  Future<LocalOwnerRecoveryResult?> recoverLocalOwner({
    required String username,
    required String recoveryCode,
    required String newPassword,
  });
}

/// Owns local workspace identity SQL and the per-store in-memory session.
/// It shares the application's transaction coordinator and never opens a DB.
class LocalIdentityRepository
    implements
        LocalOperationAuthorizationPort,
        LocalIdentityGenerationPort,
        LocalUserAdministrationPort,
        LocalRoleAdministrationPort,
        LocalOwnerSecurityPort,
        LocalAuditIdentityPort {
  LocalIdentityRepository({
    required this._transactions,
    required this._enforceIdentity,
    required this._clock,
    this._extensionSchema,
  });

  final DateTime Function() _clock;
  final LocalStoreTransactionBoundary _transactions;
  final bool _enforceIdentity;
  final Object _nonHumanActivityZoneKey = Object();
  final LocalSchemaReadPort Function()? _extensionSchema;
  LocalAuditEventPort? _auditEvents;
  static const _idleTimeout = Duration(minutes: 30);
  static const _absoluteTimeout = Duration(hours: 12);
  static const _authenticationFailureLimit = 5;
  static const _authenticationLockout = Duration(minutes: 15);
  static final Map<
    (String, String),
    Set<WeakReference<LocalIdentityRepository>>
  >
  _repositoriesByIdentity = {};
  Future<void> _sessionTransitionTail = Future<void>.value();
  final Set<(String, String)> _pendingAuthenticationIdentities = {};
  int _sessionGeneration = 0;
  Object? _sessionToken;
  LocalWorkspaceSession? _localSession;
  Timer? _sessionExpiryTimer;
  final Set<LocalAuthenticatedSessionListener> _sessionListeners = {};
  DateTime? _sessionStartedAtUtc;
  DateTime? _sessionLastActivityAtUtc;

  void attachAuditEventPort(LocalAuditEventPort events) {
    _auditEvents = events;
  }

  Future<LocalPasswordPolicy> readLocalPasswordPolicy() async {
    _transactions.ensureOpen();
    return _transactions.withDatabaseExecutor((database) async {
      final owner = await _requireCurrentOwner(database);
      return _readPasswordPolicyWithin(
        database,
        owner['workspace_id']! as String,
      );
    });
  }

  Future<LocalPasswordPolicy> readPasswordPolicyForCredentialSetup() async {
    _transactions.ensureOpen();
    return _transactions.withDatabaseExecutor((database) async {
      final workspace = await database.query(
        localWorkspaceTableName,
        columns: const ['workspace_id'],
        where: 'singleton = 1',
        limit: 1,
      );
      if (workspace.isEmpty) return LocalPasswordPolicy.defaults;
      return _readPasswordPolicyWithin(
        database,
        workspace.single['workspace_id']! as String,
      );
    });
  }

  Future<LocalPasswordPolicy> updateLocalPasswordPolicy({
    required int expectedRevision,
    required int minimumLength,
    required bool requireUppercase,
    required bool requireLowercase,
    required bool requireNumber,
    required bool requireSpecialCharacter,
  }) async {
    _transactions.ensureOpen();
    if (!LocalPasswordPolicy.isValidMinimumLength(minimumLength)) {
      throw ArgumentError(
        'Minimum password length must be between 1 and 1024.',
      );
    }
    final session = authenticatedLocalSession;
    final correlationId = generateLocalIdentityId();
    return _recordDeniedAuthorization(
      () => _transactions.runRetryingWrite((transaction) async {
        final owner = await _requireCurrentOwner(transaction);
        final workspaceId = owner['workspace_id']! as String;
        final current = await _readPasswordPolicyWithin(
          transaction,
          workspaceId,
        );
        if (current.revision != expectedRevision) {
          throw const ExtensionStoreException(
            'PASSWORD_POLICY_REVISION_CONFLICT',
            'The password policy changed elsewhere. Reload before saving.',
          );
        }
        final next = LocalPasswordPolicy(
          minimumLength: minimumLength,
          requireUppercase: requireUppercase,
          requireLowercase: requireLowercase,
          requireNumber: requireNumber,
          requireSpecialCharacter: requireSpecialCharacter,
          revision: current.revision + 1,
        );
        final now = _clock().toUtc().toIso8601String();
        await transaction.insert(
          localPasswordPolicyTableName,
          _passwordPolicyValues(workspaceId, next, now),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
        await _auditEvents?.appendSuccess(
          transaction,
          action: 'password_policy.update',
          targetKind: 'workspace',
          targetId: workspaceId,
          correlationId: correlationId,
        );
        final currentOwner = await _requireCurrentOwner(transaction);
        if (session == null ||
            !identical(session, authenticatedLocalSession) ||
            currentOwner['workspace_id'] != workspaceId ||
            currentOwner['owner_user_id'] != session.userId) {
          throw const ExtensionStoreException(
            'LOCAL_AUTH_REQUIRED',
            'The authenticated owner changed while saving the password policy.',
          );
        }
        return next;
      }),
      targetKind: 'workspace',
      correlationId: correlationId,
    );
  }

  Future<LocalPasswordPolicy> _readPasswordPolicyWithin(
    DatabaseExecutor executor,
    String workspaceId,
  ) async {
    final rows = await executor.query(
      localPasswordPolicyTableName,
      where: 'workspace_id = ?',
      whereArgs: [workspaceId],
      limit: 1,
    );
    if (rows.isEmpty) return LocalPasswordPolicy.defaults;
    final row = rows.single;
    final minimum = row['minimum_length'];
    final revision = row['revision'];
    final upper = row['require_uppercase'];
    final lower = row['require_lowercase'];
    final number = row['require_number'];
    final special = row['require_special_character'];
    if (minimum is! int ||
        revision is! int ||
        revision < 1 ||
        !LocalPasswordPolicy.isValidMinimumLength(minimum) ||
        upper is! int ||
        !{0, 1}.contains(upper) ||
        lower is! int ||
        !{0, 1}.contains(lower) ||
        number is! int ||
        !{0, 1}.contains(number) ||
        special is! int ||
        !{0, 1}.contains(special)) {
      throw const ExtensionStoreException(
        'PASSWORD_POLICY_UNAVAILABLE',
        'The local workspace password policy is unavailable.',
      );
    }
    return LocalPasswordPolicy(
      minimumLength: minimum,
      requireUppercase: upper == 1,
      requireLowercase: lower == 1,
      requireNumber: number == 1,
      requireSpecialCharacter: special == 1,
      revision: revision,
    );
  }

  Map<String, Object?> _passwordPolicyValues(
    String workspaceId,
    LocalPasswordPolicy policy,
    String now,
  ) => {
    'workspace_id': workspaceId,
    'minimum_length': policy.minimumLength,
    'require_uppercase': policy.requireUppercase ? 1 : 0,
    'require_lowercase': policy.requireLowercase ? 1 : 0,
    'require_number': policy.requireNumber ? 1 : 0,
    'require_special_character': policy.requireSpecialCharacter ? 1 : 0,
    'revision': policy.revision,
    'updated_at_utc': now,
  };

  Future<void> _requireUnchangedPasswordPolicy(
    DatabaseExecutor executor,
    String workspaceId,
    LocalPasswordPolicy captured,
  ) async {
    final current = await _readPasswordPolicyWithin(executor, workspaceId);
    if (current.revision != captured.revision) {
      throw const ExtensionStoreException(
        'PASSWORD_POLICY_REVISION_CONFLICT',
        'The password policy changed while the credential was being saved.',
      );
    }
  }

  void addAuthenticatedSessionListener(
    LocalAuthenticatedSessionListener listener,
  ) {
    if (_sessionListeners.add(listener)) _scheduleSessionExpiry();
  }

  void removeAuthenticatedSessionListener(
    LocalAuthenticatedSessionListener listener,
  ) {
    _sessionListeners.remove(listener);
    if (_sessionListeners.isEmpty) {
      _sessionExpiryTimer?.cancel();
      _sessionExpiryTimer = null;
    }
  }

  void _notifyAuthenticatedSessionListeners(LocalWorkspaceSession? session) {
    for (final listener in List<LocalAuthenticatedSessionListener>.of(
      _sessionListeners,
    )) {
      try {
        listener(session);
      } on Object {
        // A view observer cannot interrupt identity establishment or lockout.
      }
    }
  }

  void _scheduleSessionExpiry() {
    _sessionExpiryTimer?.cancel();
    if (_sessionListeners.isEmpty) return;
    final session = _localSession;
    final startedAt = _sessionStartedAtUtc;
    final lastActivityAt = _sessionLastActivityAtUtc;
    if (session == null || startedAt == null || lastActivityAt == null) return;
    final idleExpiry = lastActivityAt.add(_idleTimeout);
    final absoluteExpiry = startedAt.add(_absoluteTimeout);
    final expiry = idleExpiry.isBefore(absoluteExpiry)
        ? idleExpiry
        : absoluteExpiry;
    final now = _clock().toUtc();
    final remaining = expiry.difference(now);
    _sessionExpiryTimer = Timer(
      remaining.isNegative ? Duration.zero : remaining,
      () {
        if (!identical(session, _localSession)) return;
        final checkedNow = _clock().toUtc();
        if (checkedNow.isBefore(startedAt) ||
            checkedNow.isBefore(lastActivityAt) ||
            !checkedNow.isBefore(expiry)) {
          _invalidateLocalSession();
          return;
        }
        _scheduleSessionExpiry();
      },
    );
  }

  Future<T> _recordDeniedAuthorization<T>(
    Future<T> Function() action, {
    required String targetKind,
    String? targetId,
    required String correlationId,
  }) async {
    try {
      return await action();
    } on Object catch (error) {
      final reason = localAuditDenialReason(error);
      if (reason != null) {
        await recordLocalAuditDenialBestEffort(
          _auditEvents,
          targetKind: targetKind,
          targetId: targetId,
          reasonCode: reason,
          correlationId: correlationId,
        );
      }
      rethrow;
    }
  }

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
  }) async => (await createLocalWorkspaceWithRecovery(
    workspaceName: workspaceName,
    ownerDisplayName: ownerDisplayName,
    username: username,
    password: password,
  )).session;

  @override
  Future<LocalWorkspaceSetupResult> createLocalWorkspaceWithRecovery({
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
    final passwordPolicy = LocalPasswordPolicy.defaults;
    if (!passwordPolicy.accepts(password)) {
      throw ArgumentError(
        'Password does not meet the local workspace password policy.',
      );
    }
    final workspaceRows = await _transactions.withDatabaseExecutor(
      (database) => database.query(localWorkspaceTableName, limit: 1),
    );
    if (workspaceRows.isNotEmpty) {
      throw StateError('A local workspace has already been created.');
    }
    final verifier = await AccountPassword.hash(
      password,
      minimumLength: passwordPolicy.minimumLength,
    );
    final recoveryCode = _newRecoveryCode();
    final recoveryVerifier = await AccountPassword.hash(recoveryCode);
    final workspaceId = generateLocalIdentityId();
    final ownerId = generateLocalIdentityId();
    final correlationId = generateLocalIdentityId();
    final now = _clock().toUtc().toIso8601String();
    try {
      await _transactions.runRetryingWrite((transaction) async {
        if ((await transaction.query(
          localWorkspaceTableName,
          limit: 1,
        )).isNotEmpty) {
          throw StateError('A local workspace has already been created.');
        }
        await _requireUnchangedPasswordPolicy(
          transaction,
          workspaceId,
          passwordPolicy,
        );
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
        await transaction.insert(localOwnerRecoveryTableName, {
          'workspace_id': workspaceId,
          'owner_user_id': ownerId,
          'recovery_verifier': recoveryVerifier,
          'updated_at_utc': now,
        });
        await transaction.insert(
          localPasswordPolicyTableName,
          _passwordPolicyValues(workspaceId, passwordPolicy, now),
        );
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
        await _auditEvents?.appendSuccess(
          transaction,
          action: 'user.create',
          targetKind: 'user',
          targetId: ownerId,
          correlationId: correlationId,
        );
        await _auditEvents?.appendSuccess(
          transaction,
          action: 'role.create',
          targetKind: 'role',
          targetId: builtIns['OWNER'],
          correlationId: correlationId,
        );
        await _auditEvents?.appendSuccess(
          transaction,
          action: 'role.create',
          targetKind: 'role',
          targetId: builtIns['MEMBER'],
          correlationId: correlationId,
        );
        await _auditEvents?.appendSuccess(
          transaction,
          action: 'role.assign',
          targetKind: 'role_assignment',
          correlationId: correlationId,
        );
      });
    } on DatabaseException catch (error) {
      if (error.isUniqueConstraintError()) {
        throw StateError('A local workspace or owner already exists.');
      }
      rethrow;
    }
    final session = _establishLocalSession(
      workspaceId: workspaceId,
      userId: ownerId,
      displayName: normalizedDisplayName,
      ownerRecoveryCode: recoveryCode,
    );
    return LocalWorkspaceSetupResult(
      session: session,
      ownerRecoveryCode: recoveryCode,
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
    final passwordPolicy = await _transactions.withDatabaseExecutor(
      (database) => _readPasswordPolicyWithin(database, workspaceId),
    );
    if (!passwordPolicy.accepts(password)) {
      throw ArgumentError(
        'Password does not meet the local workspace password policy.',
      );
    }
    final verifier = await AccountPassword.hash(
      password,
      minimumLength: passwordPolicy.minimumLength,
    );
    final recoveryCode = _newRecoveryCode();
    final recoveryVerifier = await AccountPassword.hash(recoveryCode);
    final now = _clock().toUtc().toIso8601String();
    await _transactions.runRetryingWrite((transaction) async {
      await _requireUnchangedPasswordPolicy(
        transaction,
        workspaceId,
        passwordPolicy,
      );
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
      await transaction.insert(localOwnerRecoveryTableName, {
        'workspace_id': workspaceId,
        'owner_user_id': userId,
        'recovery_verifier': recoveryVerifier,
        'updated_at_utc': now,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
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
      ownerRecoveryCode: recoveryCode,
    );
  }

  static Future<void> createRememberedOwnerTable(DatabaseExecutor db) =>
      db.execute('''
        CREATE TABLE IF NOT EXISTS $localRememberedOwnerTableName (
          workspace_id TEXT PRIMARY KEY NOT NULL,
          user_id TEXT NOT NULL,
          token_hash TEXT NOT NULL UNIQUE,
          credential_hash TEXT NOT NULL,
          issued_at_utc TEXT NOT NULL,
          expires_at_utc TEXT NOT NULL,
          FOREIGN KEY (workspace_id, user_id)
            REFERENCES $localUsersTableName(workspace_id, user_id) ON DELETE CASCADE
        )
      ''');

  static String _rememberHash(String value) =>
      sha256.convert(utf8.encode(value)).toString();

  static bool _validRememberToken(String token) =>
      RegExp(r'^[A-Za-z0-9_-]{43}
    required String username,
    required String password,
  }) => _serializeSessionTransition(
    (generation) => _authenticateLocalUser(
      username: username,
      password: password,
      ownerOnly: true,
      generation: generation,
    ),
  );

  /// Internal S039 authentication boundary for local accounts.
  ///
  /// Keep this repository method out of [LocalIdentityStorePort], the public
  /// LocalExtensionStore facade, and application/UI composition until S037–
  /// S045 have passed. Non-owner sessions carry no operation permissions.
  Future<LocalWorkspaceSession?> authenticateLocalUser({
    required String username,
    required String password,
  }) => _serializeSessionTransition(
    (generation) => _authenticateLocalUser(
      username: username,
      password: password,
      ownerOnly: false,
      generation: generation,
    ),
  );

  Future<LocalWorkspaceSession?> _authenticateLocalUser({
    required String username,
    required String password,
    required bool ownerOnly,
    required int generation,
  }) async {
    _transactions.ensureOpen();
    final workspaceRows = await _transactions.withDatabaseExecutor(
      (database) => database.query(localWorkspaceTableName, limit: 1),
    );
    if (workspaceRows.isEmpty) return null;
    final workspaceId = workspaceRows.single['workspace_id']! as String;
    if (await _isAuthenticationLocked(workspaceId)) return null;
    final key = username.trim().toLowerCase();
    if (!AccountPassword.validUsername(key)) {
      await _recordAuthenticationFailure(workspaceId);
      return null;
    }
    final rows = await _transactions.withDatabaseExecutor(
      (database) => database.query(
        localUsersTableName,
        where: ownerOnly
            ? '''username_key = ? AND state = 'ACTIVE'
                AND user_id = (SELECT owner_user_id FROM $localWorkspaceTableName
                  WHERE singleton = 1)'''
            : '''username_key = ? AND state = 'ACTIVE'
                AND workspace_id = (SELECT workspace_id FROM $localWorkspaceTableName
                  WHERE singleton = 1)''',
        whereArgs: [key],
        limit: 1,
      ),
    );
    if (rows.isEmpty) {
      await _recordAuthenticationFailure(workspaceId);
      return null;
    }
    final row = rows.single;
    final userId = row['user_id']! as String;
    if (row['workspace_id'] != workspaceId) return null;
    final verifier = row['password_verifier']! as String;
    final identityKey = (workspaceId, userId);
    _pendingAuthenticationIdentities.add(identityKey);
    _registerIdentityInterest(identityKey);
    try {
      if (!await AccountPassword.verify(password, verifier)) {
        await _recordAuthenticationFailure(workspaceId);
        return null;
      }
      if (await _isAuthenticationLocked(workspaceId)) return null;

      // Re-read after verifier work so a concurrent disable or credential
      // replacement cannot authenticate the stale account row.
      final currentRows = await _transactions.withDatabaseExecutor(
        (database) => database.query(
          localUsersTableName,
          where: '''user_id = ? AND workspace_id = ? AND username_key = ?
            AND state = 'ACTIVE' AND password_verifier = ?''',
          whereArgs: [userId, workspaceId, key, verifier],
          limit: 1,
        ),
      );
      if (currentRows.isEmpty || generation != _sessionGeneration) return null;

      final workspaceRows = await _transactions.withDatabaseExecutor(
        (database) => database.query(
          localWorkspaceTableName,
          columns: const ['workspace_id', 'owner_user_id'],
          where: 'workspace_id = ? AND singleton = 1',
          whereArgs: [workspaceId],
          limit: 1,
        ),
      );
      if (workspaceRows.isEmpty) return null;
      final ownerUserId = workspaceRows.single['owner_user_id']! as String;
      if (ownerOnly && ownerUserId != userId) return null;
      if (generation != _sessionGeneration) return null;

      await _clearAuthenticationFailures(workspaceId);
      // Logout, lock, or credential revocation may occur while the database
      // write is awaiting completion. Never resurrect an invalidated session.
      if (generation != _sessionGeneration) return null;

      return _establishLocalSession(
        workspaceId: workspaceId,
        userId: userId,
        displayName: currentRows.single['display_name']! as String,
        isOwner: ownerUserId == userId,
      );
    } finally {
      _pendingAuthenticationIdentities.remove(identityKey);
      _unregisterIdentityInterest(identityKey);
    }
  }

  @override
  Future<void> changeAuthenticatedOwnerPassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    _transactions.ensureOpen();
    final session = authenticatedLocalSession;
    if (session == null) {
      throw const ExtensionStoreException(
        'LOCAL_AUTH_REQUIRED',
        'Sign in to the local workspace owner account before changing its password.',
      );
    }
    final rows = await _transactions.withDatabaseExecutor((database) async {
      await _requireCurrentOwner(database);
      return database.query(
        localUsersTableName,
        where: 'workspace_id = ? AND user_id = ? AND state = \'ACTIVE\'',
        whereArgs: [session.workspaceId, session.userId],
        limit: 1,
      );
    });
    if (rows.isEmpty ||
        !await AccountPassword.verify(
          currentPassword,
          rows.single['password_verifier']! as String,
        )) {
      throw const ExtensionStoreException(
        'LOCAL_CREDENTIAL_INVALID',
        'The current owner credential could not be verified.',
      );
    }
    final priorVerifier = rows.single['password_verifier']! as String;
    final passwordPolicy = await _transactions.withDatabaseExecutor(
      (database) => _readPasswordPolicyWithin(database, session.workspaceId),
    );
    if (!passwordPolicy.accepts(newPassword)) {
      throw ArgumentError(
        'Password does not meet the local workspace password policy.',
      );
    }
    final newVerifier = await AccountPassword.hash(
      newPassword,
      minimumLength: passwordPolicy.minimumLength,
    );
    final timestamp = _clock().toUtc().toIso8601String();
    await _transactions.runRetryingWrite((transaction) async {
      final owner = await _requireCurrentOwner(transaction);
      if (!identical(session, authenticatedLocalSession) ||
          owner['workspace_id'] != session.workspaceId ||
          owner['owner_user_id'] != session.userId) {
        throw const ExtensionStoreException(
          'LOCAL_AUTH_REQUIRED',
          'Sign in again before changing the owner password.',
        );
      }
      await _requireUnchangedPasswordPolicy(
        transaction,
        session.workspaceId,
        passwordPolicy,
      );
      final affected = await transaction.update(
        localUsersTableName,
        {'password_verifier': newVerifier, 'updated_at_utc': timestamp},
        where: '''workspace_id = ? AND user_id = ? AND state = 'ACTIVE'
          AND password_verifier = ?''',
        whereArgs: [session.workspaceId, session.userId, priorVerifier],
      );
      if (affected != 1) {
        throw const ExtensionStoreException(
          'LOCAL_CREDENTIAL_INVALID',
          'The owner credential changed while the request was in progress.',
        );
      }
      if (!identical(session, authenticatedLocalSession)) {
        throw const ExtensionStoreException(
          'LOCAL_AUTH_REQUIRED',
          'Sign in again before changing the owner password.',
        );
      }
    });
    await _clearAuthenticationFailures(session.workspaceId);
    _invalidateSessionsForIdentity(session.workspaceId, session.userId);
  }

  @override
  Future<String?> provisionOwnerRecoveryCodeIfMissing() async {
    _transactions.ensureOpen();
    final session = authenticatedLocalSession;
    if (session == null) {
      throw const ExtensionStoreException(
        'LOCAL_AUTH_REQUIRED',
        'Sign in to the local workspace owner account before creating recovery material.',
      );
    }
    final existing = await _transactions.withDatabaseExecutor((database) async {
      await _requireCurrentOwner(database);
      return database.query(
        localOwnerRecoveryTableName,
        where: 'workspace_id = ? AND owner_user_id = ?',
        whereArgs: [session.workspaceId, session.userId],
        limit: 1,
      );
    });
    if (existing.isNotEmpty) return null;

    final recoveryCode = _newRecoveryCode();
    final recoveryVerifier = await AccountPassword.hash(recoveryCode);
    final timestamp = _clock().toUtc().toIso8601String();
    final provisioned = await _transactions.runRetryingWrite((
      transaction,
    ) async {
      final owner = await _requireCurrentOwner(transaction);
      if (owner['workspace_id'] != session.workspaceId ||
          owner['owner_user_id'] != session.userId) {
        throw const ExtensionStoreException(
          'LOCAL_OWNER_REQUIRED',
          'Only the active local workspace owner can create recovery material.',
        );
      }
      final existingRows = await transaction.query(
        localOwnerRecoveryTableName,
        where: 'workspace_id = ? AND owner_user_id = ?',
        whereArgs: [session.workspaceId, session.userId],
        limit: 1,
      );
      if (existingRows.isNotEmpty) return false;
      await transaction.insert(localOwnerRecoveryTableName, {
        'workspace_id': session.workspaceId,
        'owner_user_id': session.userId,
        'recovery_verifier': recoveryVerifier,
        'updated_at_utc': timestamp,
      });
      return true;
    });
    return provisioned ? recoveryCode : null;
  }

  @override
  Future<LocalOwnerRecoveryResult?> recoverLocalOwner({
    required String username,
    required String recoveryCode,
    required String newPassword,
  }) async {
    _transactions.ensureOpen();
    final workspaceRows = await _transactions.withDatabaseExecutor(
      (database) => database.query(localWorkspaceTableName, limit: 1),
    );
    if (workspaceRows.isEmpty) return null;
    final workspace = workspaceRows.single;
    final workspaceId = workspace['workspace_id']! as String;
    final passwordPolicy = await _transactions.withDatabaseExecutor(
      (database) => _readPasswordPolicyWithin(database, workspaceId),
    );
    if (!passwordPolicy.accepts(newPassword)) {
      throw ArgumentError(
        'Password does not meet the local workspace password policy.',
      );
    }
    if (await _isAuthenticationLocked(workspaceId)) return null;
    final ownerId = workspace['owner_user_id']! as String;
    final rows = await _transactions.withDatabaseExecutor((database) async {
      return database.rawQuery(
        '''
        SELECT u.user_id, u.username_key, r.recovery_verifier
        FROM $localUsersTableName u
        JOIN $localOwnerRecoveryTableName r ON r.workspace_id = u.workspace_id
          AND r.owner_user_id = u.user_id
        WHERE u.workspace_id = ? AND u.user_id = ? AND u.state = 'ACTIVE'
      ''',
        [workspaceId, ownerId],
      );
    });
    if (rows.isEmpty ||
        (rows.single['username_key']! as String) !=
            username.trim().toLowerCase() ||
        !await AccountPassword.verify(
          recoveryCode,
          rows.single['recovery_verifier']! as String,
        )) {
      await _recordAuthenticationFailure(workspaceId);
      return null;
    }
    if (await _isAuthenticationLocked(workspaceId)) return null;
    final oldRecoveryVerifier = rows.single['recovery_verifier']! as String;
    final newVerifier = await AccountPassword.hash(
      newPassword,
      minimumLength: passwordPolicy.minimumLength,
    );
    final rotatedCode = _newRecoveryCode();
    final rotatedVerifier = await AccountPassword.hash(rotatedCode);
    final timestamp = _clock().toUtc().toIso8601String();
    await _transactions.runRetryingWrite((transaction) async {
      await _requireUnchangedPasswordPolicy(
        transaction,
        workspaceId,
        passwordPolicy,
      );
      final recoveryUpdate = await transaction.update(
        localOwnerRecoveryTableName,
        {'recovery_verifier': rotatedVerifier, 'updated_at_utc': timestamp},
        where:
            'workspace_id = ? AND owner_user_id = ? AND recovery_verifier = ?',
        whereArgs: [workspaceId, ownerId, oldRecoveryVerifier],
      );
      final userUpdate = await transaction.update(
        localUsersTableName,
        {'password_verifier': newVerifier, 'updated_at_utc': timestamp},
        where: 'workspace_id = ? AND user_id = ? AND state = \'ACTIVE\'',
        whereArgs: [workspaceId, ownerId],
      );
      if (recoveryUpdate != 1 || userUpdate != 1) {
        throw const ExtensionStoreException(
          'LOCAL_RECOVERY_INVALID',
          'Owner recovery material is no longer valid.',
        );
      }
    });
    await _clearAuthenticationFailures(workspaceId);
    _invalidateSessionsForIdentity(workspaceId, ownerId);
    return LocalOwnerRecoveryResult(ownerRecoveryCode: rotatedCode);
  }

  Future<bool> _isAuthenticationLocked(String workspaceId) async {
    final rows = await _transactions.withDatabaseExecutor(
      (database) => database.query(
        localAuthAttemptsTableName,
        where: 'workspace_id = ?',
        whereArgs: [workspaceId],
        limit: 1,
      ),
    );
    if (rows.isEmpty) return false;
    final lockValue = rows.single['locked_until_utc'] as String?;
    if (lockValue == null) return false;
    final lockedUntil = DateTime.parse(lockValue).toUtc();
    if (lockedUntil.isAfter(_clock().toUtc())) return true;
    await _clearAuthenticationFailures(workspaceId);
    return false;
  }

  Future<void> _recordAuthenticationFailure(String workspaceId) async {
    final now = _clock().toUtc();
    await _transactions.runRetryingWrite((transaction) async {
      final rows = await transaction.query(
        localAuthAttemptsTableName,
        where: 'workspace_id = ?',
        whereArgs: [workspaceId],
        limit: 1,
      );
      final current = rows.isEmpty ? 0 : rows.single['failure_count']! as int;
      final lockValue = rows.isEmpty
          ? null
          : rows.single['locked_until_utc'] as String?;
      if (lockValue != null && DateTime.parse(lockValue).toUtc().isAfter(now)) {
        return;
      }
      final count = lockValue != null ? 1 : current + 1;
      final lockedUntil = count >= _authenticationFailureLimit
          ? now.add(_authenticationLockout).toIso8601String()
          : null;
      await transaction.insert(localAuthAttemptsTableName, {
        'workspace_id': workspaceId,
        'failure_count': count,
        'locked_until_utc': lockedUntil,
        'updated_at_utc': now.toIso8601String(),
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    });
  }

  Future<void> _clearAuthenticationFailures(String workspaceId) async {
    await _transactions.runRetryingWrite((transaction) async {
      await transaction.delete(
        localAuthAttemptsTableName,
        where: 'workspace_id = ?',
        whereArgs: [workspaceId],
      );
    });
  }

  String _newRecoveryCode() {
    final random = Random.secure();
    final bytes = List<int>.generate(32, (_) => random.nextInt(256));
    return base64Url.encode(bytes).replaceAll('=', '');
  }

  Future<T> _serializeSessionTransition<T>(
    Future<T> Function(int generation) transition,
  ) {
    final requestedGeneration = _sessionGeneration;
    final previous = _sessionTransitionTail;
    final release = Completer<void>();
    _sessionTransitionTail = release.future;
    return () async {
      await previous;
      try {
        return await transition(requestedGeneration);
      } finally {
        release.complete();
      }
    }();
  }

  @override
  Future<List<LocalUserSummary>> listLocalUsers() async {
    _transactions.ensureOpen();
    return _transactions.withDatabaseExecutor((database) async {
      final owner = await _requireCurrentOwner(database);
      return List.unmodifiable(
        await _listUserSummaries(
          database,
          owner['workspace_id']! as String,
          owner['owner_user_id']! as String,
        ),
      );
    });
  }

  @override
  Future<LocalUserSummary> createLocalUser({
    required String username,
    required String displayName,
    required String password,
  }) async {
    _transactions.ensureOpen();
    final correlationId = generateLocalIdentityId();
    await _recordDeniedAuthorization(
      () => _transactions.withDatabaseExecutor(_requireCurrentOwner),
      targetKind: 'user',
      correlationId: correlationId,
    );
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
    final ownerBeforeHash = await _transactions.withDatabaseExecutor(
      _requireCurrentOwner,
    );
    final workspaceIdBeforeHash = ownerBeforeHash['workspace_id']! as String;
    final passwordPolicy = await _transactions.withDatabaseExecutor(
      (database) => _readPasswordPolicyWithin(database, workspaceIdBeforeHash),
    );
    if (!passwordPolicy.accepts(password)) {
      throw ArgumentError(
        'Password does not meet the local workspace password policy.',
      );
    }
    final verifier = await AccountPassword.hash(
      password,
      minimumLength: passwordPolicy.minimumLength,
    );
    final userId = generateLocalIdentityId();
    final now = _clock().toUtc().toIso8601String();
    try {
      return await _recordDeniedAuthorization(
        () => _transactions.runRetryingWrite((transaction) async {
          final owner = await _requireCurrentOwner(transaction);
          await _requireUnchangedPasswordPolicy(
            transaction,
            owner['workspace_id']! as String,
            passwordPolicy,
          );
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
          final memberRole = await _roleByKind(
            transaction,
            owner['workspace_id']! as String,
            'MEMBER',
          );
          await transaction.insert(localRoleAssignmentsTableName, {
            'workspace_id': owner['workspace_id'],
            'user_id': userId,
            'role_id': memberRole['role_id'],
            'assigned_at_utc': now,
          });
          await _auditEvents?.appendSuccess(
            transaction,
            action: 'user.create',
            targetKind: 'user',
            targetId: userId,
            correlationId: correlationId,
          );
          await _auditEvents?.appendSuccess(
            transaction,
            action: 'role.assign',
            targetKind: 'role_assignment',
            correlationId: correlationId,
          );
          return (await _listUserSummaries(
            transaction,
            owner['workspace_id']! as String,
            owner['owner_user_id']! as String,
          )).singleWhere((u) => u.userId == userId);
        }),
        targetKind: 'user',
        targetId: userId,
        correlationId: correlationId,
      );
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
      return List.unmodifiable(
        await _listRoleSummaries(database, owner['workspace_id']! as String),
      );
    });
  }

  @override
  Future<LocalRoleSummary> createLocalRole({required String name}) async {
    final normalized = _normalizeRoleName(name);
    final roleId = generateLocalIdentityId();
    final correlationId = generateLocalIdentityId();
    final now = _clock().toUtc().toIso8601String();
    try {
      return await _recordDeniedAuthorization(
        () => _transactions.runRetryingWrite((database) async {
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
          await _auditEvents?.appendSuccess(
            database,
            action: 'role.create',
            targetKind: 'role',
            targetId: roleId,
            correlationId: correlationId,
          );
          return (await _listRoleSummaries(
            database,
            owner['workspace_id']! as String,
          )).singleWhere((r) => r.roleId == roleId);
        }),
        targetKind: 'role',
        targetId: roleId,
        correlationId: correlationId,
      );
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
    final correlationId = generateLocalIdentityId();
    try {
      return await _recordDeniedAuthorization(
        () => _transactions.runRetryingWrite((database) async {
          final owner = await _requireCurrentOwner(database);
          final role = await _requireRole(
            database,
            owner['workspace_id']!,
            roleId,
          );
          if (role['is_reserved'] == 1 || role['role_kind'] == 'MEMBER') {
            throw StateError('A built-in local role cannot be renamed.');
          }
          if (role['name_key'] == normalized.$2) {
            return (await _listRoleSummaries(
              database,
              owner['workspace_id']! as String,
            )).singleWhere((r) => r.roleId == roleId);
          }
          await database.update(
            localRolesTableName,
            {
              'name': normalized.$1,
              'name_key': normalized.$2,
              'updated_at_utc': now,
            },
            where: 'workspace_id = ? AND role_id = ?',
            whereArgs: [owner['workspace_id'], roleId],
          );
          await _auditEvents?.appendSuccess(
            database,
            action: 'role.update',
            targetKind: 'role',
            targetId: roleId,
            correlationId: correlationId,
          );
          return (await _listRoleSummaries(
            database,
            owner['workspace_id']! as String,
          )).singleWhere((r) => r.roleId == roleId);
        }),
        targetKind: 'role',
        targetId: roleId,
        correlationId: correlationId,
      );
    } on DatabaseException catch (error) {
      if (error.isUniqueConstraintError()) {
        throw StateError('A local role with this name already exists.');
      }
      rethrow;
    }
  }

  @override
  Future<void> deleteLocalRole({required String roleId}) async {
    final correlationId = generateLocalIdentityId();
    await _recordDeniedAuthorization(
      () => _transactions.runRetryingWrite((database) async {
        final owner = await _requireCurrentOwner(database);
        final role = await _requireRole(
          database,
          owner['workspace_id']!,
          roleId,
        );
        if (role['is_reserved'] == 1 || role['role_kind'] == 'MEMBER') {
          throw StateError('A built-in local role cannot be deleted.');
        }
        final assigned = await database.query(
          localRoleAssignmentsTableName,
          columns: const ['user_id'],
          where: 'workspace_id = ? AND role_id = ?',
          whereArgs: [owner['workspace_id'], roleId],
          limit: 1,
        );
        if (assigned.isNotEmpty) {
          throw StateError('A local role assigned to users cannot be deleted.');
        }
        await database.delete(
          localRolesTableName,
          where: 'workspace_id = ? AND role_id = ?',
          whereArgs: [owner['workspace_id'], roleId],
        );
        await _auditEvents?.appendSuccess(
          database,
          action: 'role.delete',
          targetKind: 'role',
          targetId: roleId,
          correlationId: correlationId,
        );
      }),
      targetKind: 'role',
      targetId: roleId,
      correlationId: correlationId,
    );
  }

  @override
  Future<void> assignLocalRole({
    required String userId,
    required String roleId,
  }) async {
    final correlationId = generateLocalIdentityId();
    await _recordDeniedAuthorization(
      () => _transactions.runRetryingWrite((database) async {
        final owner = await _requireCurrentOwner(database);
        final workspaceId = owner['workspace_id']! as String;
        final session = authenticatedLocalSession!;
        if (session.userId == userId) {
          throw StateError('A local user cannot assign a role to themselves.');
        }
        final user = await database.query(
          localUsersTableName,
          columns: const ['user_id'],
          where: 'workspace_id = ? AND user_id = ?',
          whereArgs: [workspaceId, userId],
          limit: 1,
        );
        if (user.isEmpty) throw StateError('The local user does not exist.');
        final role = await _requireRole(database, workspaceId, roleId);
        if (role['role_kind'] == 'OWNER' && userId != owner['owner_user_id']) {
          throw StateError(
            'The owner role belongs only to the workspace owner.',
          );
        }
        await database.insert(localRoleAssignmentsTableName, {
          'workspace_id': workspaceId,
          'user_id': userId,
          'role_id': roleId,
          'assigned_at_utc': _clock().toUtc().toIso8601String(),
        });
        await _auditEvents?.appendSuccess(
          database,
          action: 'role.assign',
          targetKind: 'role_assignment',
          correlationId: correlationId,
        );
      }),
      targetKind: 'role_assignment',
      correlationId: correlationId,
    );
  }

  @override
  Future<void> revokeLocalRole({
    required String userId,
    required String roleId,
  }) async {
    final correlationId = generateLocalIdentityId();
    await _recordDeniedAuthorization(
      () => _transactions.runRetryingWrite((database) async {
        final owner = await _requireCurrentOwner(database);
        final role = await _requireRole(
          database,
          owner['workspace_id']!,
          roleId,
        );
        if (role['role_kind'] == 'OWNER' && userId == owner['owner_user_id']) {
          throw StateError('The workspace owner role cannot be revoked.');
        }
        final changed = await database.delete(
          localRoleAssignmentsTableName,
          where: 'workspace_id = ? AND user_id = ? AND role_id = ?',
          whereArgs: [owner['workspace_id'], userId, roleId],
        );
        if (changed > 0) {
          await _auditEvents?.appendSuccess(
            database,
            action: 'role.revoke',
            targetKind: 'role_assignment',
            correlationId: correlationId,
          );
        }
      }),
      targetKind: 'role_assignment',
      correlationId: correlationId,
    );
  }

  @override
  Future<LocalRoleSummary> setLocalRolePermission({
    required String roleId,
    required String permission,
    required LocalPermissionEffect effect,
  }) async {
    final key = _normalizePermission(permission);
    return _setRolePermission(roleId, effect, (_) async => key);
  }

  /// Grants or denies one active DocType action declaration for a local role.
  Future<void> setLocalExtensionRolePermission({
    required String roleId,
    required String moduleId,
    required String docTypeName,
    required String operation,
    required String permission,
    required LocalPermissionEffect effect,
  }) async {
    await _setRolePermission(
      roleId,
      effect,
      (database) => _declaredExtensionPermissionKey(
        database,
        moduleId: moduleId,
        docTypeName: docTypeName,
        operation: operation,
        permission: permission,
      ),
    );
  }

  Future<LocalRoleSummary> _setRolePermission(
    String roleId,
    LocalPermissionEffect effect,
    Future<String> Function(DatabaseExecutor) resolveKey,
  ) async {
    final session = authenticatedLocalSession;
    final now = _clock().toUtc().toIso8601String();
    final correlationId = generateLocalIdentityId();
    return _recordDeniedAuthorization(
      () => _transactions.runRetryingWrite((database) async {
        final owner = await _requireCurrentOwner(database);
        final role = await _requireRole(
          database,
          owner['workspace_id']!,
          roleId,
        );
        if (role['is_reserved'] == 1) {
          throw StateError(
            'The reserved owner role permissions cannot be edited.',
          );
        }
        final key = await resolveKey(database);
        _requireSamePermissionSession(session);
        final prior = await database.query(
          localRolePermissionsTableName,
          columns: const ['effect'],
          where: 'workspace_id = ? AND role_id = ? AND permission_key = ?',
          whereArgs: [owner['workspace_id'], roleId, key],
          limit: 1,
        );
        final effectName = effect == LocalPermissionEffect.allow
            ? 'ALLOW'
            : 'DENY';
        if (prior.isEmpty || prior.single['effect'] != effectName) {
          await database.insert(
            localRolePermissionsTableName,
            {
              'workspace_id': owner['workspace_id'],
              'role_id': roleId,
              'permission_key': key,
              'effect': effectName,
              'created_at_utc': now,
              'updated_at_utc': now,
            },
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
          await _auditEvents?.appendSuccess(
            database,
            action: effect == LocalPermissionEffect.allow
                ? 'permission.grant'
                : 'permission.deny',
            targetKind: 'permission',
            correlationId: correlationId,
          );
        }
        final roles = await _listRoleSummaries(
          database,
          owner['workspace_id']! as String,
        );
        _requireSamePermissionSession(session);
        return roles.singleWhere((r) => r.roleId == roleId);
      }),
      targetKind: 'permission',
      correlationId: correlationId,
    );
  }

  @override
  Future<LocalRoleSummary> removeLocalRolePermission({
    required String roleId,
    required String permission,
  }) async =>
      _removeRolePermission(roleId, _normalizePermissionForRemoval(permission));

  /// A previous grant can be removed even when its declaration is inactive.
  Future<void> removeLocalExtensionRolePermission({
    required String roleId,
    required String moduleId,
    required String docTypeName,
    required String operation,
    required String permission,
  }) async {
    await _removeRolePermission(
      roleId,
      _extensionPermissionKey(moduleId, docTypeName, operation, permission),
    );
  }

  Future<LocalRoleSummary> _removeRolePermission(
    String roleId,
    String key,
  ) async {
    final session = authenticatedLocalSession;
    final correlationId = generateLocalIdentityId();
    return _recordDeniedAuthorization(
      () => _transactions.runRetryingWrite((database) async {
        final owner = await _requireCurrentOwner(database);
        final role = await _requireRole(
          database,
          owner['workspace_id']!,
          roleId,
        );
        if (role['is_reserved'] == 1) {
          throw StateError(
            'The reserved owner role permissions cannot be edited.',
          );
        }
        _requireSamePermissionSession(session);
        final changed = await database.delete(
          localRolePermissionsTableName,
          where: 'workspace_id = ? AND role_id = ? AND permission_key = ?',
          whereArgs: [owner['workspace_id'], roleId, key],
        );
        if (changed > 0) {
          await _auditEvents?.appendSuccess(
            database,
            action: 'permission.remove',
            targetKind: 'permission',
            correlationId: correlationId,
          );
        }
        final roles = await _listRoleSummaries(
          database,
          owner['workspace_id']! as String,
        );
        _requireSamePermissionSession(session);
        return roles.singleWhere((r) => r.roleId == roleId);
      }),
      targetKind: 'permission',
      correlationId: correlationId,
    );
  }

  @override
  Future<LocalPermissionResolution> resolveLocalUserPermissions({
    required String userId,
  }) async => _transactions.withDatabaseExecutor((database) async {
    // Until S041 wires current-session role resolution, only an authenticated
    // current owner may read local permission policy.
    final owner = await _requireCurrentOwner(database);
    final workspaceId = owner['workspace_id']! as String;
    final user = await database.query(
      localUsersTableName,
      columns: const ['user_id'],
      where: 'workspace_id = ? AND user_id = ?',
      whereArgs: [workspaceId, userId],
      limit: 1,
    );
    if (user.isEmpty) throw StateError('The local user does not exist.');
    if (userId == owner['owner_user_id']) {
      return LocalPermissionResolution(
        isOwner: true,
        grants: const [],
        denies: const [],
      );
    }
    final rows = await database.rawQuery(
      '''
      SELECT p.permission_key, p.effect FROM $localRoleAssignmentsTableName a
      JOIN $localRolePermissionsTableName p ON p.workspace_id = a.workspace_id
        AND p.role_id = a.role_id
      WHERE a.workspace_id = ? AND a.user_id = ?
    ''',
      [workspaceId, userId],
    );
    final operationRows = rows.where(_isOperationPermissionRow);
    return LocalPermissionResolution(
      isOwner: false,
      grants: operationRows
          .where((r) => r['effect'] == 'ALLOW')
          .map((r) => r['permission_key']! as String),
      denies: operationRows
          .where((r) => r['effect'] == 'DENY')
          .map((r) => r['permission_key']! as String),
    );
  });

  Future<List<LocalRoleSummary>> _listRoleSummaries(
    DatabaseExecutor database,
    String workspaceId,
  ) async {
    final roles = await database.query(
      localRolesTableName,
      where: 'workspace_id = ?',
      whereArgs: [workspaceId],
      orderBy: 'role_kind, name_key',
    );
    final result = <LocalRoleSummary>[];
    for (final role in roles) {
      final permissionRows = await database.query(
        localRolePermissionsTableName,
        columns: const ['permission_key', 'effect'],
        where: 'workspace_id = ? AND role_id = ?',
        whereArgs: [workspaceId, role['role_id']],
      );
      final permissions = permissionRows.where(_isOperationPermissionRow);
      result.add(
        LocalRoleSummary(
          roleId: role['role_id']! as String,
          name: role['name']! as String,
          isReserved: role['is_reserved'] == 1,
          isDefaultMemberRole: role['role_kind'] == 'MEMBER',
          grants: permissions
              .where((p) => p['effect'] == 'ALLOW')
              .map((p) => p['permission_key']! as String),
          denies: permissions
              .where((p) => p['effect'] == 'DENY')
              .map((p) => p['permission_key']! as String),
          createdAtUtc: DateTime.parse(
            role['created_at_utc']! as String,
          ).toUtc(),
          updatedAtUtc: DateTime.parse(
            role['updated_at_utc']! as String,
          ).toUtc(),
        ),
      );
    }
    return result;
  }

  bool _isOperationPermissionRow(Map<String, Object?> row) =>
      !(row['permission_key']! as String).startsWith(
        _extensionRolePermissionPrefix,
      );

  Future<Map<String, Object?>> _requireRole(
    DatabaseExecutor database,
    Object workspaceId,
    String roleId,
  ) async {
    final rows = await database.query(
      localRolesTableName,
      where: 'workspace_id = ? AND role_id = ?',
      whereArgs: [workspaceId, roleId],
      limit: 1,
    );
    if (rows.isEmpty) throw StateError('The local role does not exist.');
    return rows.single;
  }

  Future<Map<String, Object?>> _roleByKind(
    DatabaseExecutor database,
    String workspaceId,
    String kind,
  ) async {
    final rows = await database.query(
      localRolesTableName,
      where: 'workspace_id = ? AND role_kind = ?',
      whereArgs: [workspaceId, kind],
      limit: 1,
    );
    if (rows.isEmpty) {
      throw StateError('The built-in local role is unavailable.');
    }
    return rows.single;
  }

  Future<Map<String, String>> _ensureBuiltInRoles(
    DatabaseExecutor database, {
    required String workspaceId,
    required String timestamp,
  }) async {
    final owner = await database.query(
      localRolesTableName,
      where: 'workspace_id = ? AND role_kind = \'OWNER\'',
      whereArgs: [workspaceId],
      limit: 1,
    );
    final ownerRoleId = owner.isEmpty
        ? generateLocalIdentityId()
        : owner.single['role_id']! as String;
    if (owner.isEmpty) {
      await database.insert(localRolesTableName, {
        'role_id': ownerRoleId,
        'workspace_id': workspaceId,
        'name': 'owner',
        'name_key': 'owner',
        'role_kind': 'OWNER',
        'is_reserved': 1,
        'created_at_utc': timestamp,
        'updated_at_utc': timestamp,
      });
    }
    final member = await database.query(
      localRolesTableName,
      where: 'workspace_id = ? AND role_kind = \'MEMBER\'',
      whereArgs: [workspaceId],
      limit: 1,
    );
    final memberRoleId = member.isEmpty
        ? generateLocalIdentityId()
        : member.single['role_id']! as String;
    if (member.isEmpty) {
      await database.insert(localRolesTableName, {
        'role_id': memberRoleId,
        'workspace_id': workspaceId,
        'name': 'member',
        'name_key': 'member',
        'role_kind': 'MEMBER',
        'is_reserved': 0,
        'created_at_utc': timestamp,
        'updated_at_utc': timestamp,
      });
    }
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
      'workspace_id': workspaceId,
      'user_id': ownerUserId,
      'role_id': ownerRoleId,
      'assigned_at_utc': timestamp,
    }, conflictAlgorithm: ConflictAlgorithm.ignore);
  }

  (String, String) _normalizeRoleName(String name) {
    final value = name.trim();
    if (value.isEmpty ||
        value.length > 64 ||
        !RegExp(r'^[A-Za-z0-9][A-Za-z0-9 _.-]*$').hasMatch(value)) {
      throw ArgumentError('Role names must be 1 to 64 supported characters.');
    }
    return (value, value.toLowerCase());
  }

  String _normalizePermission(String permission) {
    final value = permission.trim();
    if (!localOperationPermissionKeys.contains(value)) {
      throw ArgumentError('Unknown local operation permission key.');
    }
    return value;
  }

  String _normalizePermissionForRemoval(String permission) {
    final value = permission.trim();
    if (value.length > 256 || !RegExp(r'^[a-z][a-z0-9_.]+$').hasMatch(value)) {
      throw ArgumentError(
        'Permission keys must be stable lowercase identifiers.',
      );
    }
    return value;
  }

  static final _extensionPermissionPattern = RegExp(
    r'^extension\.[a-z][a-z0-9_]*(\.[a-z][a-z0-9_]*)+$',
  );

  static const _declaredExtensionPermissionDenied = ExtensionStoreException(
    'LOCAL_PERMISSION_DENIED',
    'The declared extension permission is unavailable locally.',
  );

  String _extensionPermissionKey(
    String moduleId,
    String docTypeName,
    String operation,
    String permission,
  ) {
    if (!const {'create', 'update'}.contains(operation) ||
        moduleId.isEmpty ||
        moduleId.length > 256 ||
        docTypeName.isEmpty ||
        docTypeName.length > 256 ||
        permission.length > 256 ||
        !_extensionPermissionPattern.hasMatch(permission) ||
        !permission.startsWith('extension.${moduleId.replaceAll('.', '_')}.')) {
      throw _declaredExtensionPermissionDenied;
    }
    // Keep the original platform keys and legacy unknown keys separate.
    // JSON preserves exact boundaries between module, DocType, and operation.
    return '$_extensionRolePermissionPrefix${jsonEncode([moduleId, docTypeName, operation, permission])}';
  }

  Future<String> _declaredExtensionPermissionKey(
    DatabaseExecutor executor, {
    required String moduleId,
    required String docTypeName,
    required String operation,
    required String permission,
  }) async {
    final key = _extensionPermissionKey(
      moduleId,
      docTypeName,
      operation,
      permission,
    );
    final schema = _extensionSchema?.call();
    if (!_enforceIdentity || schema == null) {
      throw _declaredExtensionPermissionDenied;
    }
    late final DocTypeDefinition definition;
    try {
      definition = DocTypeDefinition.fromJson(
        await schema.loadActiveDocType(executor, moduleId, docTypeName),
      );
    } on StateError {
      throw _declaredExtensionPermissionDenied;
    }
    if (definition.moduleId != moduleId ||
        definition.name != docTypeName ||
        definition.permissions[operation] != permission) {
      throw _declaredExtensionPermissionDenied;
    }
    return key;
  }

  void _requireSamePermissionSession(LocalWorkspaceSession? session) {
    if (session == null || !identical(session, authenticatedLocalSession)) {
      throw const ExtensionStoreException(
        'LOCAL_AUTH_REQUIRED',
        'The current local identity changed.',
      );
    }
  }

  @override
  Future<LocalUserSummary> setLocalUserEnabled({
    required String userId,
    required bool enabled,
  }) {
    final correlationId = generateLocalIdentityId();
    return _recordDeniedAuthorization(
      () => _serializeSessionTransition((_) async {
        _transactions.ensureOpen();
        String? targetWorkspaceId;
        try {
          final updated = await _transactions.runRetryingWrite((
            transaction,
          ) async {
            final owner = await _requireCurrentOwner(transaction);
            targetWorkspaceId = owner['workspace_id']! as String;
            final rows = await transaction.query(
              localUsersTableName,
              where: 'user_id = ? AND workspace_id = ?',
              whereArgs: [userId, owner['workspace_id']],
              limit: 1,
            );
            if (rows.isEmpty) {
              throw StateError('The local user does not exist.');
            }
            final current = rows.single;
            if (userId == owner['owner_user_id']) {
              if (!enabled) {
                throw StateError(
                  'The local workspace owner cannot be disabled.',
                );
              }
              return (await _listUserSummaries(
                transaction,
                owner['workspace_id']! as String,
                owner['owner_user_id']! as String,
              )).singleWhere((u) => u.userId == userId);
            }
            final state = enabled ? 'ACTIVE' : 'DISABLED';
            if (current['state'] == state) {
              return (await _listUserSummaries(
                transaction,
                owner['workspace_id']! as String,
                owner['owner_user_id']! as String,
              )).singleWhere((u) => u.userId == userId);
            }
            await transaction.update(
              localUsersTableName,
              {
                'state': state,
                'updated_at_utc': _clock().toUtc().toIso8601String(),
              },
              where: 'user_id = ? AND workspace_id = ?',
              whereArgs: [userId, owner['workspace_id']],
            );
            await _auditEvents?.appendSuccess(
              transaction,
              action: enabled ? 'user.enable' : 'user.disable',
              targetKind: 'user',
              targetId: userId,
              correlationId: correlationId,
            );
            return (await _listUserSummaries(
              transaction,
              owner['workspace_id']! as String,
              owner['owner_user_id']! as String,
            )).singleWhere((u) => u.userId == userId);
          });
          if (!enabled && targetWorkspaceId != null) {
            _invalidateSessionsForIdentity(targetWorkspaceId!, userId);
          }
          return updated;
        } on DatabaseException catch (error) {
          if (error.isUniqueConstraintError()) {
            throw StateError('The local owner account cannot be disabled.');
          }
          rethrow;
        }
      }),
      targetKind: 'user',
      targetId: userId,
      correlationId: correlationId,
    );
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
    if (!identical(session, authenticatedLocalSession)) {
      throw const ExtensionStoreException(
        'LOCAL_AUTH_REQUIRED',
        'The local sign-in changed while checking owner access.',
      );
    }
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
    DatabaseExecutor database,
    String workspaceId,
    String ownerUserId,
  ) async {
    final rows = await database.query(
      localUsersTableName,
      where: 'workspace_id = ?',
      whereArgs: [workspaceId],
      orderBy: 'created_at_utc ASC, user_id ASC',
    );
    final result = <LocalUserSummary>[];
    for (final row in rows) {
      final assignments = await database.rawQuery(
        '''
        SELECT r.name FROM $localRoleAssignmentsTableName a
        JOIN $localRolesTableName r ON r.workspace_id = a.workspace_id
          AND r.role_id = a.role_id
        WHERE a.workspace_id = ? AND a.user_id = ? ORDER BY r.name_key
      ''',
        [workspaceId, row['user_id']],
      );
      result.add(
        LocalUserSummary(
          userId: row['user_id']! as String,
          username: row['username']! as String,
          displayName: row['display_name']! as String,
          roles: assignments.map((r) => r['name']! as String),
          isOwner: row['user_id'] == ownerUserId,
          state: row['state']! as String,
          createdAtUtc: DateTime.parse(
            row['created_at_utc']! as String,
          ).toUtc(),
          updatedAtUtc: DateTime.parse(
            row['updated_at_utc']! as String,
          ).toUtc(),
        ),
      );
    }
    return result;
  }

  LocalWorkspaceSession _establishLocalSession({
    required String workspaceId,
    required String userId,
    required String displayName,
    bool isOwner = true,
    String? ownerRecoveryCode,
  }) {
    _unregisterActiveSession();
    final token = Object();
    final now = _clock().toUtc();
    final session = LocalWorkspaceSession._(
      workspaceId: workspaceId,
      userId: userId,
      displayName: displayName,
      permissions: isOwner ? const {'*'} : const <String>{},
      token: token,
      ownerRecoveryCode: ownerRecoveryCode,
    );
    _localSession = session;
    _sessionToken = token;
    _sessionStartedAtUtc = now;
    _sessionLastActivityAtUtc = now;
    _registerActiveSession(session);
    _scheduleSessionExpiry();
    _notifyAuthenticatedSessionListeners(session);
    return session;
  }

  @override
  void signOutLocalOwner() => _invalidateLocalSession();

  /// Clears local access immediately when the workspace is locked.
  void lockLocalSession() => _invalidateLocalSession();

  /// Invalidates the current session immediately, including authentication
  /// already awaiting verifier work. A queued later sign-in remains eligible.
  void _invalidateLocalSession() {
    _sessionGeneration++;
    _unregisterActiveSession();
    _sessionToken = null;
    _localSession = null;
    _sessionStartedAtUtc = null;
    _sessionLastActivityAtUtc = null;
    _sessionExpiryTimer?.cancel();
    _sessionExpiryTimer = null;
    _notifyAuthenticatedSessionListeners(null);
  }

  void _registerActiveSession(LocalWorkspaceSession session) {
    _registerIdentityInterest((session.workspaceId, session.userId));
  }

  void _unregisterActiveSession() {
    final session = _localSession;
    if (session == null) return;
    final key = (session.workspaceId, session.userId);
    if (_pendingAuthenticationIdentities.contains(key)) return;
    // This caller is removing the active session, but _localSession remains
    // populated until its caller finishes the transition. Bypass the generic
    // current-session guard while retaining any same-key pending auth interest.
    _removeIdentityInterest(key);
  }

  void _registerIdentityInterest((String, String) key) {
    final repositories = _repositoriesByIdentity.putIfAbsent(
      key,
      () => <WeakReference<LocalIdentityRepository>>{},
    );
    if (!repositories.any((reference) => identical(reference.target, this))) {
      repositories.add(WeakReference(this));
    }
  }

  void _unregisterIdentityInterest((String, String) key) {
    final session = _localSession;
    if (_pendingAuthenticationIdentities.contains(key) ||
        (session != null &&
            session.workspaceId == key.$1 &&
            session.userId == key.$2)) {
      return;
    }
    _removeIdentityInterest(key);
  }

  void _removeIdentityInterest((String, String) key) {
    final sessions = _repositoriesByIdentity[key];
    if (sessions == null) return;
    sessions.removeWhere((reference) {
      final repository = reference.target;
      return repository == null || identical(repository, this);
    });
    if (sessions.isEmpty) _repositoriesByIdentity.remove(key);
  }

  static void _invalidateSessionsForIdentity(
    String workspaceId,
    String userId,
  ) {
    final key = (workspaceId, userId);
    final sessions = _repositoriesByIdentity[key];
    if (sessions == null) return;
    for (final reference in sessions.toList()) {
      final repository = reference.target;
      if (repository == null) {
        sessions.remove(reference);
        continue;
      }
      final session = repository._localSession;
      if (session != null &&
          session.workspaceId == workspaceId &&
          session.userId == userId) {
        repository._invalidateLocalSession();
      } else if (repository._pendingAuthenticationIdentities.contains(key)) {
        // Cancel auth already verifying this account without disturbing an
        // unrelated current session held by the same repository.
        repository._sessionGeneration++;
      }
    }
    if (sessions.isEmpty) _repositoriesByIdentity.remove(key);
  }

  @override
  LocalWorkspaceSession? get authenticatedLocalSession {
    _transactions.ensureOpen();
    final session = _localSession;
    final token = _sessionToken;
    final startedAt = _sessionStartedAtUtc;
    final lastActivityAt = _sessionLastActivityAtUtc;
    if (session == null ||
        token == null ||
        startedAt == null ||
        lastActivityAt == null ||
        !identical(session._token, token)) {
      return null;
    }
    final now = _clock().toUtc();
    if (now.isBefore(startedAt) ||
        now.isBefore(lastActivityAt) ||
        !now.isBefore(startedAt.add(_absoluteTimeout)) ||
        !now.isBefore(lastActivityAt.add(_idleTimeout))) {
      _invalidateLocalSession();
      return null;
    }
    if (Zone.current[_nonHumanActivityZoneKey] != true) {
      _sessionLastActivityAtUtc = now;
      _scheduleSessionExpiry();
    }
    return session;
  }

  /// Runs service work without treating its session reads as human activity.
  /// Authentication, idle expiry, absolute expiry and revocation checks remain
  /// active inside the zone; only the idle timestamp update is suppressed.
  Future<T> runWithoutHumanActivity<T>(Future<T> Function() action) =>
      runZoned<Future<T>>(action, zoneValues: {_nonHumanActivityZoneKey: true});

  @override
  String? get localAuditActorUserId => authenticatedLocalSession?.userId;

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
  Future<void> requireLocalOwnerAuthority() async {
    _transactions.ensureOpen();
    await _transactions.withDatabaseExecutor(_requireCurrentOwner);
  }

  /// Verify owner authority in the caller's existing metadata transaction.
  Future<void> requireLocalOwnerAuthorityWithin(
    DatabaseExecutor executor,
  ) async {
    _transactions.ensureOpen();
    final session = authenticatedLocalSession;
    await _requireCurrentOwner(executor);
    if (session == null || !identical(session, authenticatedLocalSession)) {
      throw const ExtensionStoreException(
        'LOCAL_AUTH_REQUIRED',
        'The current local identity changed.',
      );
    }
  }

  @override
  Future<void> requireLocalPermission(String permission) async {
    _transactions.ensureOpen();
    await _requireLocalPermission(permission);
  }

  @override
  Future<void> requireLocalPermissionWithin(
    DatabaseExecutor executor,
    String permission,
  ) async {
    _transactions.ensureOpen();
    await _requireLocalPermission(permission, executor: executor);
  }

  /// Lifecycle edges retain their existing owner authority.
  Future<void> requireLocalLifecycleEdgePermission({
    required String moduleId,
    required String permission,
    DatabaseExecutor? executor,
  }) async {
    _transactions.ensureOpen();
    final session = authenticatedLocalSession;
    final prefix = 'extension.${moduleId.replaceAll('.', '_')}.';
    if (!_enforceIdentity ||
        session == null ||
        !permission.startsWith(prefix) ||
        permission.length <= prefix.length) {
      throw const ExtensionStoreException(
        'LOCAL_PERMISSION_DENIED',
        'The declared extension permission is unavailable locally.',
      );
    }
    Future<void> check(DatabaseExecutor database) async {
      try {
        await _requireCurrentOwner(database);
        if (!identical(session, authenticatedLocalSession)) {
          throw StateError('The authenticated identity changed.');
        }
      } on Object {
        throw const ExtensionStoreException(
          'LOCAL_PERMISSION_DENIED',
          'Only the authenticated workspace owner may use this extension permission.',
        );
      }
    }

    if (executor == null) {
      await _transactions.withDatabaseExecutor(check);
    } else {
      await check(executor);
    }
  }

  /// Checks the live S041 permission and the exact active extension declaration
  /// for the current session, within the caller's mutation transaction.
  Future<void> requireLocalDeclaredExtensionPermission({
    required String moduleId,
    required String docTypeName,
    required String operation,
    required String permission,
    required DatabaseExecutor executor,
  }) async {
    _transactions.ensureOpen();
    final session = authenticatedLocalSession;
    if (session == null) throw _declaredExtensionPermissionDenied;
    final key = await _declaredExtensionPermissionKey(
      executor,
      moduleId: moduleId,
      docTypeName: docTypeName,
      operation: operation,
      permission: permission,
    );
    await _checkSessionPermission(
      executor,
      session: session,
      permission: 'platform.records.$operation',
    );
    final allowed = await _userHasPermissionWithin(
      executor,
      workspaceId: session.workspaceId,
      userId: session.userId,
      permission: key,
    );
    if (!allowed || !identical(session, authenticatedLocalSession)) {
      throw _declaredExtensionPermissionDenied;
    }
  }

  /// Evaluates a permission for another active workspace identity in the
  /// caller's transaction. This is a pure authorization check; it never
  /// changes or impersonates the authenticated session.
  Future<bool> userHasPermissionWithin(
    DatabaseExecutor executor, {
    required String workspaceId,
    required String userId,
    required String permission,
  }) async {
    if (!_enforceIdentity ||
        !localOperationPermissionKeys.contains(permission)) {
      return false;
    }
    return _userHasPermissionWithin(
      executor,
      workspaceId: workspaceId,
      userId: userId,
      permission: permission,
    );
  }

  Future<bool> _userHasPermissionWithin(
    DatabaseExecutor executor, {
    required String workspaceId,
    required String userId,
    required String permission,
  }) async {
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
    if (workspace.single['owner_user_id'] == userId) return true;
    final rows = await executor.rawQuery(
      '''
      SELECT p.effect FROM $localRoleAssignmentsTableName a
      JOIN $localRolePermissionsTableName p
        ON p.workspace_id = a.workspace_id AND p.role_id = a.role_id
      JOIN $localRolesTableName r
        ON r.workspace_id = a.workspace_id AND r.role_id = a.role_id
      WHERE a.workspace_id = ? AND a.user_id = ?
        AND r.role_kind IN ('MEMBER', 'CUSTOM')
        AND p.permission_key = ?
      ORDER BY a.role_id ASC LIMIT 65
    ''',
      [workspaceId, userId, permission],
    );
    if (rows.length > 64) return false;
    if (rows.any((row) => !{'ALLOW', 'DENY'}.contains(row['effect']))) {
      return false;
    }
    if (rows.any((row) => row['effect'] == 'DENY')) return false;
    return rows.any((row) => row['effect'] == 'ALLOW');
  }

  Future<void> checkLocalPermission(String permission) =>
      _requireLocalPermission(permission);

  Future<void> _requireLocalPermission(
    String permission, {
    DatabaseExecutor? executor,
  }) async {
    if (!localOperationPermissionKeys.contains(permission)) {
      throw ExtensionStoreException(
        'LOCAL_PERMISSION_DENIED',
        'The local identity cannot perform an unknown permission.',
      );
    }
    if (!_enforceIdentity) return;
    final session = authenticatedLocalSession;
    if (session == null) {
      throw const ExtensionStoreException(
        'LOCAL_AUTH_REQUIRED',
        'Sign in to the local workspace before using local data.',
      );
    }
    await (executor == null
        ? _transactions.withDatabaseExecutor(
            (database) => _checkSessionPermission(
              database,
              session: session,
              permission: permission,
            ),
          )
        : _checkSessionPermission(
            executor,
            session: session,
            permission: permission,
          ));
  }

  Future<void> _checkSessionPermission(
    DatabaseExecutor database, {
    required LocalWorkspaceSession session,
    required String permission,
  }) async {
    final ownerRows = await database.query(
      localWorkspaceTableName,
      columns: const ['owner_user_id'],
      where: 'workspace_id = ? AND singleton = 1',
      whereArgs: [session.workspaceId],
      limit: 1,
    );
    final isOwner =
        ownerRows.isNotEmpty &&
        ownerRows.single['owner_user_id'] == session.userId;
    final userRows = await database.query(
      localUsersTableName,
      columns: const ['state'],
      where: 'workspace_id = ? AND user_id = ?',
      whereArgs: [session.workspaceId, session.userId],
      limit: 1,
    );
    if (userRows.isEmpty || userRows.single['state'] != 'ACTIVE') {
      throw const ExtensionStoreException(
        'LOCAL_AUTH_REQUIRED',
        'Sign in to the local workspace before using local data.',
      );
    }
    if (isOwner) return;
    final rows = await database.rawQuery(
      '''
      SELECT p.effect FROM $localRoleAssignmentsTableName a
      JOIN $localRolePermissionsTableName p ON p.workspace_id = a.workspace_id
        AND p.role_id = a.role_id
      WHERE a.workspace_id = ? AND a.user_id = ? AND p.permission_key = ?
    ''',
      [session.workspaceId, session.userId, permission],
    );
    final denied = rows.any((row) => row['effect'] == 'DENY');
    final allowed = rows.any((row) => row['effect'] == 'ALLOW');
    if (denied || !allowed) {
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
).hasMatch(token);

  // A password-authenticated owner explicitly opts into a bounded,
  // device-stored bearer credential. Only its digest is stored in SQLite.
  Future<String> issueRememberedOwnerGrant() async {
    _transactions.ensureOpen();
    final session = authenticatedLocalSession;
    if (!_enforceIdentity || session == null) {
      throw StateError('Local owner authentication is required.');
    }
    final token = _newRecoveryCode();
    final now = _clock().toUtc();
    await _transactions.runRetryingWrite((tx) async {
      final owner = await _requireCurrentOwner(tx);
      if (!identical(session, authenticatedLocalSession) ||
          owner['owner_user_id'] != session.userId) {
        throw StateError('Local owner authentication changed.');
      }
      final users = await tx.query(
        localUsersTableName,
        where: "workspace_id = ? AND user_id = ? AND state = 'ACTIVE'",
        whereArgs: [session.workspaceId, session.userId],
        limit: 1,
      );
      if (users.length != 1) throw StateError('Local owner is unavailable.');
      await tx.insert(localRememberedOwnerTableName, {
        'workspace_id': session.workspaceId,
        'user_id': session.userId,
        'token_hash': _rememberHash(token),
        'credential_hash': _rememberHash(users.single['password_verifier']! as String),
        'issued_at_utc': now.toIso8601String(),
        'expires_at_utc': now.add(const Duration(days: 30)).toIso8601String(),
      }, conflictAlgorithm: ConflictAlgorithm.replace);
      if (!identical(session, authenticatedLocalSession)) {
        throw StateError('Local owner authentication changed.');
      }
    });
    return token;
  }

  Future<LocalWorkspaceSession?> restoreRememberedOwnerGrant(String token) =>
      _serializeSessionTransition((generation) async {
        _transactions.ensureOpen();
        if (!_enforceIdentity || !_validRememberToken(token) ||
            generation != _sessionGeneration || _localSession != null) return null;
        final rows = await _transactions.runReadTransaction((tx) => tx.rawQuery('''
          SELECT g.*, u.password_verifier, u.display_name, a.locked_until_utc
          FROM $localRememberedOwnerTableName g
          JOIN $localWorkspaceTableName w ON w.workspace_id = g.workspace_id
            AND w.owner_user_id = g.user_id AND w.singleton = 1
          JOIN $localUsersTableName u ON u.workspace_id = g.workspace_id
            AND u.user_id = g.user_id AND u.state = 'ACTIVE'
          LEFT JOIN $localAuthAttemptsTableName a ON a.workspace_id = g.workspace_id
          WHERE g.token_hash = ?
        ''', [_rememberHash(token)]));
        if (rows.length != 1 || generation != _sessionGeneration) return null;
        final row = rows.single;
        final now = _clock().toUtc();
        final issued = DateTime.tryParse(row['issued_at_utc']! as String);
        final expires = DateTime.tryParse(row['expires_at_utc']! as String);
        final lockValue = row['locked_until_utc'] as String?;
        final lockedUntil = lockValue == null ? null : DateTime.tryParse(lockValue);
        if (issued == null || expires == null || now.isBefore(issued) ||
            !now.isBefore(expires) ||
            expires.difference(issued) != const Duration(days: 30) ||
            (lockValue != null && (lockedUntil == null || now.isBefore(lockedUntil))) ||
            row['credential_hash'] != _rememberHash(row['password_verifier']! as String)) {
          return null;
        }
        return _establishLocalSession(
          workspaceId: row['workspace_id']! as String,
          userId: row['user_id']! as String,
          displayName: row['display_name']! as String,
        );
      });

  // Capture the authenticated owner before awaiting database access so
  // explicit sign-out can revoke the grant even if secure storage is offline.
  Future<void> forgetRememberedOwnerForCurrentSession() async {
    final session = authenticatedLocalSession;
    if (!_enforceIdentity || session == null || !session.permissions.contains('*')) {
      throw StateError('Local owner authentication is required.');
    }
    await _transactions.runRetryingWrite((tx) async {
      await tx.delete(localRememberedOwnerTableName,
        where: 'workspace_id = ? AND user_id = ?',
        whereArgs: [session.workspaceId, session.userId],
      );
    });
  }

  // Token possession is sufficient to revoke only that exact grant.
  Future<void> revokeRememberedOwnerGrant(String token) async {
    _transactions.ensureOpen();
    if (!_validRememberToken(token)) return;
    await _transactions.runRetryingWrite((tx) => tx.delete(
      localRememberedOwnerTableName,
      where: 'token_hash = ?',
      whereArgs: [_rememberHash(token)],
    ));
  }

  @override
  Future<LocalWorkspaceSession?> authenticateLocalOwner({
    required String username,
    required String password,
  }) => _serializeSessionTransition(
    (generation) => _authenticateLocalUser(
      username: username,
      password: password,
      ownerOnly: true,
      generation: generation,
    ),
  );

  /// Internal S039 authentication boundary for local accounts.
  ///
  /// Keep this repository method out of [LocalIdentityStorePort], the public
  /// LocalExtensionStore facade, and application/UI composition until S037–
  /// S045 have passed. Non-owner sessions carry no operation permissions.
  Future<LocalWorkspaceSession?> authenticateLocalUser({
    required String username,
    required String password,
  }) => _serializeSessionTransition(
    (generation) => _authenticateLocalUser(
      username: username,
      password: password,
      ownerOnly: false,
      generation: generation,
    ),
  );

  Future<LocalWorkspaceSession?> _authenticateLocalUser({
    required String username,
    required String password,
    required bool ownerOnly,
    required int generation,
  }) async {
    _transactions.ensureOpen();
    final workspaceRows = await _transactions.withDatabaseExecutor(
      (database) => database.query(localWorkspaceTableName, limit: 1),
    );
    if (workspaceRows.isEmpty) return null;
    final workspaceId = workspaceRows.single['workspace_id']! as String;
    if (await _isAuthenticationLocked(workspaceId)) return null;
    final key = username.trim().toLowerCase();
    if (!AccountPassword.validUsername(key)) {
      await _recordAuthenticationFailure(workspaceId);
      return null;
    }
    final rows = await _transactions.withDatabaseExecutor(
      (database) => database.query(
        localUsersTableName,
        where: ownerOnly
            ? '''username_key = ? AND state = 'ACTIVE'
                AND user_id = (SELECT owner_user_id FROM $localWorkspaceTableName
                  WHERE singleton = 1)'''
            : '''username_key = ? AND state = 'ACTIVE'
                AND workspace_id = (SELECT workspace_id FROM $localWorkspaceTableName
                  WHERE singleton = 1)''',
        whereArgs: [key],
        limit: 1,
      ),
    );
    if (rows.isEmpty) {
      await _recordAuthenticationFailure(workspaceId);
      return null;
    }
    final row = rows.single;
    final userId = row['user_id']! as String;
    if (row['workspace_id'] != workspaceId) return null;
    final verifier = row['password_verifier']! as String;
    final identityKey = (workspaceId, userId);
    _pendingAuthenticationIdentities.add(identityKey);
    _registerIdentityInterest(identityKey);
    try {
      if (!await AccountPassword.verify(password, verifier)) {
        await _recordAuthenticationFailure(workspaceId);
        return null;
      }
      if (await _isAuthenticationLocked(workspaceId)) return null;

      // Re-read after verifier work so a concurrent disable or credential
      // replacement cannot authenticate the stale account row.
      final currentRows = await _transactions.withDatabaseExecutor(
        (database) => database.query(
          localUsersTableName,
          where: '''user_id = ? AND workspace_id = ? AND username_key = ?
            AND state = 'ACTIVE' AND password_verifier = ?''',
          whereArgs: [userId, workspaceId, key, verifier],
          limit: 1,
        ),
      );
      if (currentRows.isEmpty || generation != _sessionGeneration) return null;

      final workspaceRows = await _transactions.withDatabaseExecutor(
        (database) => database.query(
          localWorkspaceTableName,
          columns: const ['workspace_id', 'owner_user_id'],
          where: 'workspace_id = ? AND singleton = 1',
          whereArgs: [workspaceId],
          limit: 1,
        ),
      );
      if (workspaceRows.isEmpty) return null;
      final ownerUserId = workspaceRows.single['owner_user_id']! as String;
      if (ownerOnly && ownerUserId != userId) return null;
      if (generation != _sessionGeneration) return null;

      await _clearAuthenticationFailures(workspaceId);
      // Logout, lock, or credential revocation may occur while the database
      // write is awaiting completion. Never resurrect an invalidated session.
      if (generation != _sessionGeneration) return null;

      return _establishLocalSession(
        workspaceId: workspaceId,
        userId: userId,
        displayName: currentRows.single['display_name']! as String,
        isOwner: ownerUserId == userId,
      );
    } finally {
      _pendingAuthenticationIdentities.remove(identityKey);
      _unregisterIdentityInterest(identityKey);
    }
  }

  @override
  Future<void> changeAuthenticatedOwnerPassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    _transactions.ensureOpen();
    final session = authenticatedLocalSession;
    if (session == null) {
      throw const ExtensionStoreException(
        'LOCAL_AUTH_REQUIRED',
        'Sign in to the local workspace owner account before changing its password.',
      );
    }
    final rows = await _transactions.withDatabaseExecutor((database) async {
      await _requireCurrentOwner(database);
      return database.query(
        localUsersTableName,
        where: 'workspace_id = ? AND user_id = ? AND state = \'ACTIVE\'',
        whereArgs: [session.workspaceId, session.userId],
        limit: 1,
      );
    });
    if (rows.isEmpty ||
        !await AccountPassword.verify(
          currentPassword,
          rows.single['password_verifier']! as String,
        )) {
      throw const ExtensionStoreException(
        'LOCAL_CREDENTIAL_INVALID',
        'The current owner credential could not be verified.',
      );
    }
    final priorVerifier = rows.single['password_verifier']! as String;
    final passwordPolicy = await _transactions.withDatabaseExecutor(
      (database) => _readPasswordPolicyWithin(database, session.workspaceId),
    );
    if (!passwordPolicy.accepts(newPassword)) {
      throw ArgumentError(
        'Password does not meet the local workspace password policy.',
      );
    }
    final newVerifier = await AccountPassword.hash(
      newPassword,
      minimumLength: passwordPolicy.minimumLength,
    );
    final timestamp = _clock().toUtc().toIso8601String();
    await _transactions.runRetryingWrite((transaction) async {
      final owner = await _requireCurrentOwner(transaction);
      if (!identical(session, authenticatedLocalSession) ||
          owner['workspace_id'] != session.workspaceId ||
          owner['owner_user_id'] != session.userId) {
        throw const ExtensionStoreException(
          'LOCAL_AUTH_REQUIRED',
          'Sign in again before changing the owner password.',
        );
      }
      await _requireUnchangedPasswordPolicy(
        transaction,
        session.workspaceId,
        passwordPolicy,
      );
      final affected = await transaction.update(
        localUsersTableName,
        {'password_verifier': newVerifier, 'updated_at_utc': timestamp},
        where: '''workspace_id = ? AND user_id = ? AND state = 'ACTIVE'
          AND password_verifier = ?''',
        whereArgs: [session.workspaceId, session.userId, priorVerifier],
      );
      if (affected != 1) {
        throw const ExtensionStoreException(
          'LOCAL_CREDENTIAL_INVALID',
          'The owner credential changed while the request was in progress.',
        );
      }
      if (!identical(session, authenticatedLocalSession)) {
        throw const ExtensionStoreException(
          'LOCAL_AUTH_REQUIRED',
          'Sign in again before changing the owner password.',
        );
      }
    });
    await _clearAuthenticationFailures(session.workspaceId);
    _invalidateSessionsForIdentity(session.workspaceId, session.userId);
  }

  @override
  Future<String?> provisionOwnerRecoveryCodeIfMissing() async {
    _transactions.ensureOpen();
    final session = authenticatedLocalSession;
    if (session == null) {
      throw const ExtensionStoreException(
        'LOCAL_AUTH_REQUIRED',
        'Sign in to the local workspace owner account before creating recovery material.',
      );
    }
    final existing = await _transactions.withDatabaseExecutor((database) async {
      await _requireCurrentOwner(database);
      return database.query(
        localOwnerRecoveryTableName,
        where: 'workspace_id = ? AND owner_user_id = ?',
        whereArgs: [session.workspaceId, session.userId],
        limit: 1,
      );
    });
    if (existing.isNotEmpty) return null;

    final recoveryCode = _newRecoveryCode();
    final recoveryVerifier = await AccountPassword.hash(recoveryCode);
    final timestamp = _clock().toUtc().toIso8601String();
    final provisioned = await _transactions.runRetryingWrite((
      transaction,
    ) async {
      final owner = await _requireCurrentOwner(transaction);
      if (owner['workspace_id'] != session.workspaceId ||
          owner['owner_user_id'] != session.userId) {
        throw const ExtensionStoreException(
          'LOCAL_OWNER_REQUIRED',
          'Only the active local workspace owner can create recovery material.',
        );
      }
      final existingRows = await transaction.query(
        localOwnerRecoveryTableName,
        where: 'workspace_id = ? AND owner_user_id = ?',
        whereArgs: [session.workspaceId, session.userId],
        limit: 1,
      );
      if (existingRows.isNotEmpty) return false;
      await transaction.insert(localOwnerRecoveryTableName, {
        'workspace_id': session.workspaceId,
        'owner_user_id': session.userId,
        'recovery_verifier': recoveryVerifier,
        'updated_at_utc': timestamp,
      });
      return true;
    });
    return provisioned ? recoveryCode : null;
  }

  @override
  Future<LocalOwnerRecoveryResult?> recoverLocalOwner({
    required String username,
    required String recoveryCode,
    required String newPassword,
  }) async {
    _transactions.ensureOpen();
    final workspaceRows = await _transactions.withDatabaseExecutor(
      (database) => database.query(localWorkspaceTableName, limit: 1),
    );
    if (workspaceRows.isEmpty) return null;
    final workspace = workspaceRows.single;
    final workspaceId = workspace['workspace_id']! as String;
    final passwordPolicy = await _transactions.withDatabaseExecutor(
      (database) => _readPasswordPolicyWithin(database, workspaceId),
    );
    if (!passwordPolicy.accepts(newPassword)) {
      throw ArgumentError(
        'Password does not meet the local workspace password policy.',
      );
    }
    if (await _isAuthenticationLocked(workspaceId)) return null;
    final ownerId = workspace['owner_user_id']! as String;
    final rows = await _transactions.withDatabaseExecutor((database) async {
      return database.rawQuery(
        '''
        SELECT u.user_id, u.username_key, r.recovery_verifier
        FROM $localUsersTableName u
        JOIN $localOwnerRecoveryTableName r ON r.workspace_id = u.workspace_id
          AND r.owner_user_id = u.user_id
        WHERE u.workspace_id = ? AND u.user_id = ? AND u.state = 'ACTIVE'
      ''',
        [workspaceId, ownerId],
      );
    });
    if (rows.isEmpty ||
        (rows.single['username_key']! as String) !=
            username.trim().toLowerCase() ||
        !await AccountPassword.verify(
          recoveryCode,
          rows.single['recovery_verifier']! as String,
        )) {
      await _recordAuthenticationFailure(workspaceId);
      return null;
    }
    if (await _isAuthenticationLocked(workspaceId)) return null;
    final oldRecoveryVerifier = rows.single['recovery_verifier']! as String;
    final newVerifier = await AccountPassword.hash(
      newPassword,
      minimumLength: passwordPolicy.minimumLength,
    );
    final rotatedCode = _newRecoveryCode();
    final rotatedVerifier = await AccountPassword.hash(rotatedCode);
    final timestamp = _clock().toUtc().toIso8601String();
    await _transactions.runRetryingWrite((transaction) async {
      await _requireUnchangedPasswordPolicy(
        transaction,
        workspaceId,
        passwordPolicy,
      );
      final recoveryUpdate = await transaction.update(
        localOwnerRecoveryTableName,
        {'recovery_verifier': rotatedVerifier, 'updated_at_utc': timestamp},
        where:
            'workspace_id = ? AND owner_user_id = ? AND recovery_verifier = ?',
        whereArgs: [workspaceId, ownerId, oldRecoveryVerifier],
      );
      final userUpdate = await transaction.update(
        localUsersTableName,
        {'password_verifier': newVerifier, 'updated_at_utc': timestamp},
        where: 'workspace_id = ? AND user_id = ? AND state = \'ACTIVE\'',
        whereArgs: [workspaceId, ownerId],
      );
      if (recoveryUpdate != 1 || userUpdate != 1) {
        throw const ExtensionStoreException(
          'LOCAL_RECOVERY_INVALID',
          'Owner recovery material is no longer valid.',
        );
      }
    });
    await _clearAuthenticationFailures(workspaceId);
    _invalidateSessionsForIdentity(workspaceId, ownerId);
    return LocalOwnerRecoveryResult(ownerRecoveryCode: rotatedCode);
  }

  Future<bool> _isAuthenticationLocked(String workspaceId) async {
    final rows = await _transactions.withDatabaseExecutor(
      (database) => database.query(
        localAuthAttemptsTableName,
        where: 'workspace_id = ?',
        whereArgs: [workspaceId],
        limit: 1,
      ),
    );
    if (rows.isEmpty) return false;
    final lockValue = rows.single['locked_until_utc'] as String?;
    if (lockValue == null) return false;
    final lockedUntil = DateTime.parse(lockValue).toUtc();
    if (lockedUntil.isAfter(_clock().toUtc())) return true;
    await _clearAuthenticationFailures(workspaceId);
    return false;
  }

  Future<void> _recordAuthenticationFailure(String workspaceId) async {
    final now = _clock().toUtc();
    await _transactions.runRetryingWrite((transaction) async {
      final rows = await transaction.query(
        localAuthAttemptsTableName,
        where: 'workspace_id = ?',
        whereArgs: [workspaceId],
        limit: 1,
      );
      final current = rows.isEmpty ? 0 : rows.single['failure_count']! as int;
      final lockValue = rows.isEmpty
          ? null
          : rows.single['locked_until_utc'] as String?;
      if (lockValue != null && DateTime.parse(lockValue).toUtc().isAfter(now)) {
        return;
      }
      final count = lockValue != null ? 1 : current + 1;
      final lockedUntil = count >= _authenticationFailureLimit
          ? now.add(_authenticationLockout).toIso8601String()
          : null;
      await transaction.insert(localAuthAttemptsTableName, {
        'workspace_id': workspaceId,
        'failure_count': count,
        'locked_until_utc': lockedUntil,
        'updated_at_utc': now.toIso8601String(),
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    });
  }

  Future<void> _clearAuthenticationFailures(String workspaceId) async {
    await _transactions.runRetryingWrite((transaction) async {
      await transaction.delete(
        localAuthAttemptsTableName,
        where: 'workspace_id = ?',
        whereArgs: [workspaceId],
      );
    });
  }

  String _newRecoveryCode() {
    final random = Random.secure();
    final bytes = List<int>.generate(32, (_) => random.nextInt(256));
    return base64Url.encode(bytes).replaceAll('=', '');
  }

  Future<T> _serializeSessionTransition<T>(
    Future<T> Function(int generation) transition,
  ) {
    final requestedGeneration = _sessionGeneration;
    final previous = _sessionTransitionTail;
    final release = Completer<void>();
    _sessionTransitionTail = release.future;
    return () async {
      await previous;
      try {
        return await transition(requestedGeneration);
      } finally {
        release.complete();
      }
    }();
  }

  @override
  Future<List<LocalUserSummary>> listLocalUsers() async {
    _transactions.ensureOpen();
    return _transactions.withDatabaseExecutor((database) async {
      final owner = await _requireCurrentOwner(database);
      return List.unmodifiable(
        await _listUserSummaries(
          database,
          owner['workspace_id']! as String,
          owner['owner_user_id']! as String,
        ),
      );
    });
  }

  @override
  Future<LocalUserSummary> createLocalUser({
    required String username,
    required String displayName,
    required String password,
  }) async {
    _transactions.ensureOpen();
    final correlationId = generateLocalIdentityId();
    await _recordDeniedAuthorization(
      () => _transactions.withDatabaseExecutor(_requireCurrentOwner),
      targetKind: 'user',
      correlationId: correlationId,
    );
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
    final ownerBeforeHash = await _transactions.withDatabaseExecutor(
      _requireCurrentOwner,
    );
    final workspaceIdBeforeHash = ownerBeforeHash['workspace_id']! as String;
    final passwordPolicy = await _transactions.withDatabaseExecutor(
      (database) => _readPasswordPolicyWithin(database, workspaceIdBeforeHash),
    );
    if (!passwordPolicy.accepts(password)) {
      throw ArgumentError(
        'Password does not meet the local workspace password policy.',
      );
    }
    final verifier = await AccountPassword.hash(
      password,
      minimumLength: passwordPolicy.minimumLength,
    );
    final userId = generateLocalIdentityId();
    final now = _clock().toUtc().toIso8601String();
    try {
      return await _recordDeniedAuthorization(
        () => _transactions.runRetryingWrite((transaction) async {
          final owner = await _requireCurrentOwner(transaction);
          await _requireUnchangedPasswordPolicy(
            transaction,
            owner['workspace_id']! as String,
            passwordPolicy,
          );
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
          final memberRole = await _roleByKind(
            transaction,
            owner['workspace_id']! as String,
            'MEMBER',
          );
          await transaction.insert(localRoleAssignmentsTableName, {
            'workspace_id': owner['workspace_id'],
            'user_id': userId,
            'role_id': memberRole['role_id'],
            'assigned_at_utc': now,
          });
          await _auditEvents?.appendSuccess(
            transaction,
            action: 'user.create',
            targetKind: 'user',
            targetId: userId,
            correlationId: correlationId,
          );
          await _auditEvents?.appendSuccess(
            transaction,
            action: 'role.assign',
            targetKind: 'role_assignment',
            correlationId: correlationId,
          );
          return (await _listUserSummaries(
            transaction,
            owner['workspace_id']! as String,
            owner['owner_user_id']! as String,
          )).singleWhere((u) => u.userId == userId);
        }),
        targetKind: 'user',
        targetId: userId,
        correlationId: correlationId,
      );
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
      return List.unmodifiable(
        await _listRoleSummaries(database, owner['workspace_id']! as String),
      );
    });
  }

  @override
  Future<LocalRoleSummary> createLocalRole({required String name}) async {
    final normalized = _normalizeRoleName(name);
    final roleId = generateLocalIdentityId();
    final correlationId = generateLocalIdentityId();
    final now = _clock().toUtc().toIso8601String();
    try {
      return await _recordDeniedAuthorization(
        () => _transactions.runRetryingWrite((database) async {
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
          await _auditEvents?.appendSuccess(
            database,
            action: 'role.create',
            targetKind: 'role',
            targetId: roleId,
            correlationId: correlationId,
          );
          return (await _listRoleSummaries(
            database,
            owner['workspace_id']! as String,
          )).singleWhere((r) => r.roleId == roleId);
        }),
        targetKind: 'role',
        targetId: roleId,
        correlationId: correlationId,
      );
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
    final correlationId = generateLocalIdentityId();
    try {
      return await _recordDeniedAuthorization(
        () => _transactions.runRetryingWrite((database) async {
          final owner = await _requireCurrentOwner(database);
          final role = await _requireRole(
            database,
            owner['workspace_id']!,
            roleId,
          );
          if (role['is_reserved'] == 1 || role['role_kind'] == 'MEMBER') {
            throw StateError('A built-in local role cannot be renamed.');
          }
          if (role['name_key'] == normalized.$2) {
            return (await _listRoleSummaries(
              database,
              owner['workspace_id']! as String,
            )).singleWhere((r) => r.roleId == roleId);
          }
          await database.update(
            localRolesTableName,
            {
              'name': normalized.$1,
              'name_key': normalized.$2,
              'updated_at_utc': now,
            },
            where: 'workspace_id = ? AND role_id = ?',
            whereArgs: [owner['workspace_id'], roleId],
          );
          await _auditEvents?.appendSuccess(
            database,
            action: 'role.update',
            targetKind: 'role',
            targetId: roleId,
            correlationId: correlationId,
          );
          return (await _listRoleSummaries(
            database,
            owner['workspace_id']! as String,
          )).singleWhere((r) => r.roleId == roleId);
        }),
        targetKind: 'role',
        targetId: roleId,
        correlationId: correlationId,
      );
    } on DatabaseException catch (error) {
      if (error.isUniqueConstraintError()) {
        throw StateError('A local role with this name already exists.');
      }
      rethrow;
    }
  }

  @override
  Future<void> deleteLocalRole({required String roleId}) async {
    final correlationId = generateLocalIdentityId();
    await _recordDeniedAuthorization(
      () => _transactions.runRetryingWrite((database) async {
        final owner = await _requireCurrentOwner(database);
        final role = await _requireRole(
          database,
          owner['workspace_id']!,
          roleId,
        );
        if (role['is_reserved'] == 1 || role['role_kind'] == 'MEMBER') {
          throw StateError('A built-in local role cannot be deleted.');
        }
        final assigned = await database.query(
          localRoleAssignmentsTableName,
          columns: const ['user_id'],
          where: 'workspace_id = ? AND role_id = ?',
          whereArgs: [owner['workspace_id'], roleId],
          limit: 1,
        );
        if (assigned.isNotEmpty) {
          throw StateError('A local role assigned to users cannot be deleted.');
        }
        await database.delete(
          localRolesTableName,
          where: 'workspace_id = ? AND role_id = ?',
          whereArgs: [owner['workspace_id'], roleId],
        );
        await _auditEvents?.appendSuccess(
          database,
          action: 'role.delete',
          targetKind: 'role',
          targetId: roleId,
          correlationId: correlationId,
        );
      }),
      targetKind: 'role',
      targetId: roleId,
      correlationId: correlationId,
    );
  }

  @override
  Future<void> assignLocalRole({
    required String userId,
    required String roleId,
  }) async {
    final correlationId = generateLocalIdentityId();
    await _recordDeniedAuthorization(
      () => _transactions.runRetryingWrite((database) async {
        final owner = await _requireCurrentOwner(database);
        final workspaceId = owner['workspace_id']! as String;
        final session = authenticatedLocalSession!;
        if (session.userId == userId) {
          throw StateError('A local user cannot assign a role to themselves.');
        }
        final user = await database.query(
          localUsersTableName,
          columns: const ['user_id'],
          where: 'workspace_id = ? AND user_id = ?',
          whereArgs: [workspaceId, userId],
          limit: 1,
        );
        if (user.isEmpty) throw StateError('The local user does not exist.');
        final role = await _requireRole(database, workspaceId, roleId);
        if (role['role_kind'] == 'OWNER' && userId != owner['owner_user_id']) {
          throw StateError(
            'The owner role belongs only to the workspace owner.',
          );
        }
        await database.insert(localRoleAssignmentsTableName, {
          'workspace_id': workspaceId,
          'user_id': userId,
          'role_id': roleId,
          'assigned_at_utc': _clock().toUtc().toIso8601String(),
        });
        await _auditEvents?.appendSuccess(
          database,
          action: 'role.assign',
          targetKind: 'role_assignment',
          correlationId: correlationId,
        );
      }),
      targetKind: 'role_assignment',
      correlationId: correlationId,
    );
  }

  @override
  Future<void> revokeLocalRole({
    required String userId,
    required String roleId,
  }) async {
    final correlationId = generateLocalIdentityId();
    await _recordDeniedAuthorization(
      () => _transactions.runRetryingWrite((database) async {
        final owner = await _requireCurrentOwner(database);
        final role = await _requireRole(
          database,
          owner['workspace_id']!,
          roleId,
        );
        if (role['role_kind'] == 'OWNER' && userId == owner['owner_user_id']) {
          throw StateError('The workspace owner role cannot be revoked.');
        }
        final changed = await database.delete(
          localRoleAssignmentsTableName,
          where: 'workspace_id = ? AND user_id = ? AND role_id = ?',
          whereArgs: [owner['workspace_id'], userId, roleId],
        );
        if (changed > 0) {
          await _auditEvents?.appendSuccess(
            database,
            action: 'role.revoke',
            targetKind: 'role_assignment',
            correlationId: correlationId,
          );
        }
      }),
      targetKind: 'role_assignment',
      correlationId: correlationId,
    );
  }

  @override
  Future<LocalRoleSummary> setLocalRolePermission({
    required String roleId,
    required String permission,
    required LocalPermissionEffect effect,
  }) async {
    final key = _normalizePermission(permission);
    return _setRolePermission(roleId, effect, (_) async => key);
  }

  /// Grants or denies one active DocType action declaration for a local role.
  Future<void> setLocalExtensionRolePermission({
    required String roleId,
    required String moduleId,
    required String docTypeName,
    required String operation,
    required String permission,
    required LocalPermissionEffect effect,
  }) async {
    await _setRolePermission(
      roleId,
      effect,
      (database) => _declaredExtensionPermissionKey(
        database,
        moduleId: moduleId,
        docTypeName: docTypeName,
        operation: operation,
        permission: permission,
      ),
    );
  }

  Future<LocalRoleSummary> _setRolePermission(
    String roleId,
    LocalPermissionEffect effect,
    Future<String> Function(DatabaseExecutor) resolveKey,
  ) async {
    final session = authenticatedLocalSession;
    final now = _clock().toUtc().toIso8601String();
    final correlationId = generateLocalIdentityId();
    return _recordDeniedAuthorization(
      () => _transactions.runRetryingWrite((database) async {
        final owner = await _requireCurrentOwner(database);
        final role = await _requireRole(
          database,
          owner['workspace_id']!,
          roleId,
        );
        if (role['is_reserved'] == 1) {
          throw StateError(
            'The reserved owner role permissions cannot be edited.',
          );
        }
        final key = await resolveKey(database);
        _requireSamePermissionSession(session);
        final prior = await database.query(
          localRolePermissionsTableName,
          columns: const ['effect'],
          where: 'workspace_id = ? AND role_id = ? AND permission_key = ?',
          whereArgs: [owner['workspace_id'], roleId, key],
          limit: 1,
        );
        final effectName = effect == LocalPermissionEffect.allow
            ? 'ALLOW'
            : 'DENY';
        if (prior.isEmpty || prior.single['effect'] != effectName) {
          await database.insert(
            localRolePermissionsTableName,
            {
              'workspace_id': owner['workspace_id'],
              'role_id': roleId,
              'permission_key': key,
              'effect': effectName,
              'created_at_utc': now,
              'updated_at_utc': now,
            },
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
          await _auditEvents?.appendSuccess(
            database,
            action: effect == LocalPermissionEffect.allow
                ? 'permission.grant'
                : 'permission.deny',
            targetKind: 'permission',
            correlationId: correlationId,
          );
        }
        final roles = await _listRoleSummaries(
          database,
          owner['workspace_id']! as String,
        );
        _requireSamePermissionSession(session);
        return roles.singleWhere((r) => r.roleId == roleId);
      }),
      targetKind: 'permission',
      correlationId: correlationId,
    );
  }

  @override
  Future<LocalRoleSummary> removeLocalRolePermission({
    required String roleId,
    required String permission,
  }) async =>
      _removeRolePermission(roleId, _normalizePermissionForRemoval(permission));

  /// A previous grant can be removed even when its declaration is inactive.
  Future<void> removeLocalExtensionRolePermission({
    required String roleId,
    required String moduleId,
    required String docTypeName,
    required String operation,
    required String permission,
  }) async {
    await _removeRolePermission(
      roleId,
      _extensionPermissionKey(moduleId, docTypeName, operation, permission),
    );
  }

  Future<LocalRoleSummary> _removeRolePermission(
    String roleId,
    String key,
  ) async {
    final session = authenticatedLocalSession;
    final correlationId = generateLocalIdentityId();
    return _recordDeniedAuthorization(
      () => _transactions.runRetryingWrite((database) async {
        final owner = await _requireCurrentOwner(database);
        final role = await _requireRole(
          database,
          owner['workspace_id']!,
          roleId,
        );
        if (role['is_reserved'] == 1) {
          throw StateError(
            'The reserved owner role permissions cannot be edited.',
          );
        }
        _requireSamePermissionSession(session);
        final changed = await database.delete(
          localRolePermissionsTableName,
          where: 'workspace_id = ? AND role_id = ? AND permission_key = ?',
          whereArgs: [owner['workspace_id'], roleId, key],
        );
        if (changed > 0) {
          await _auditEvents?.appendSuccess(
            database,
            action: 'permission.remove',
            targetKind: 'permission',
            correlationId: correlationId,
          );
        }
        final roles = await _listRoleSummaries(
          database,
          owner['workspace_id']! as String,
        );
        _requireSamePermissionSession(session);
        return roles.singleWhere((r) => r.roleId == roleId);
      }),
      targetKind: 'permission',
      correlationId: correlationId,
    );
  }

  @override
  Future<LocalPermissionResolution> resolveLocalUserPermissions({
    required String userId,
  }) async => _transactions.withDatabaseExecutor((database) async {
    // Until S041 wires current-session role resolution, only an authenticated
    // current owner may read local permission policy.
    final owner = await _requireCurrentOwner(database);
    final workspaceId = owner['workspace_id']! as String;
    final user = await database.query(
      localUsersTableName,
      columns: const ['user_id'],
      where: 'workspace_id = ? AND user_id = ?',
      whereArgs: [workspaceId, userId],
      limit: 1,
    );
    if (user.isEmpty) throw StateError('The local user does not exist.');
    if (userId == owner['owner_user_id']) {
      return LocalPermissionResolution(
        isOwner: true,
        grants: const [],
        denies: const [],
      );
    }
    final rows = await database.rawQuery(
      '''
      SELECT p.permission_key, p.effect FROM $localRoleAssignmentsTableName a
      JOIN $localRolePermissionsTableName p ON p.workspace_id = a.workspace_id
        AND p.role_id = a.role_id
      WHERE a.workspace_id = ? AND a.user_id = ?
    ''',
      [workspaceId, userId],
    );
    final operationRows = rows.where(_isOperationPermissionRow);
    return LocalPermissionResolution(
      isOwner: false,
      grants: operationRows
          .where((r) => r['effect'] == 'ALLOW')
          .map((r) => r['permission_key']! as String),
      denies: operationRows
          .where((r) => r['effect'] == 'DENY')
          .map((r) => r['permission_key']! as String),
    );
  });

  Future<List<LocalRoleSummary>> _listRoleSummaries(
    DatabaseExecutor database,
    String workspaceId,
  ) async {
    final roles = await database.query(
      localRolesTableName,
      where: 'workspace_id = ?',
      whereArgs: [workspaceId],
      orderBy: 'role_kind, name_key',
    );
    final result = <LocalRoleSummary>[];
    for (final role in roles) {
      final permissionRows = await database.query(
        localRolePermissionsTableName,
        columns: const ['permission_key', 'effect'],
        where: 'workspace_id = ? AND role_id = ?',
        whereArgs: [workspaceId, role['role_id']],
      );
      final permissions = permissionRows.where(_isOperationPermissionRow);
      result.add(
        LocalRoleSummary(
          roleId: role['role_id']! as String,
          name: role['name']! as String,
          isReserved: role['is_reserved'] == 1,
          isDefaultMemberRole: role['role_kind'] == 'MEMBER',
          grants: permissions
              .where((p) => p['effect'] == 'ALLOW')
              .map((p) => p['permission_key']! as String),
          denies: permissions
              .where((p) => p['effect'] == 'DENY')
              .map((p) => p['permission_key']! as String),
          createdAtUtc: DateTime.parse(
            role['created_at_utc']! as String,
          ).toUtc(),
          updatedAtUtc: DateTime.parse(
            role['updated_at_utc']! as String,
          ).toUtc(),
        ),
      );
    }
    return result;
  }

  bool _isOperationPermissionRow(Map<String, Object?> row) =>
      !(row['permission_key']! as String).startsWith(
        _extensionRolePermissionPrefix,
      );

  Future<Map<String, Object?>> _requireRole(
    DatabaseExecutor database,
    Object workspaceId,
    String roleId,
  ) async {
    final rows = await database.query(
      localRolesTableName,
      where: 'workspace_id = ? AND role_id = ?',
      whereArgs: [workspaceId, roleId],
      limit: 1,
    );
    if (rows.isEmpty) throw StateError('The local role does not exist.');
    return rows.single;
  }

  Future<Map<String, Object?>> _roleByKind(
    DatabaseExecutor database,
    String workspaceId,
    String kind,
  ) async {
    final rows = await database.query(
      localRolesTableName,
      where: 'workspace_id = ? AND role_kind = ?',
      whereArgs: [workspaceId, kind],
      limit: 1,
    );
    if (rows.isEmpty) {
      throw StateError('The built-in local role is unavailable.');
    }
    return rows.single;
  }

  Future<Map<String, String>> _ensureBuiltInRoles(
    DatabaseExecutor database, {
    required String workspaceId,
    required String timestamp,
  }) async {
    final owner = await database.query(
      localRolesTableName,
      where: 'workspace_id = ? AND role_kind = \'OWNER\'',
      whereArgs: [workspaceId],
      limit: 1,
    );
    final ownerRoleId = owner.isEmpty
        ? generateLocalIdentityId()
        : owner.single['role_id']! as String;
    if (owner.isEmpty) {
      await database.insert(localRolesTableName, {
        'role_id': ownerRoleId,
        'workspace_id': workspaceId,
        'name': 'owner',
        'name_key': 'owner',
        'role_kind': 'OWNER',
        'is_reserved': 1,
        'created_at_utc': timestamp,
        'updated_at_utc': timestamp,
      });
    }
    final member = await database.query(
      localRolesTableName,
      where: 'workspace_id = ? AND role_kind = \'MEMBER\'',
      whereArgs: [workspaceId],
      limit: 1,
    );
    final memberRoleId = member.isEmpty
        ? generateLocalIdentityId()
        : member.single['role_id']! as String;
    if (member.isEmpty) {
      await database.insert(localRolesTableName, {
        'role_id': memberRoleId,
        'workspace_id': workspaceId,
        'name': 'member',
        'name_key': 'member',
        'role_kind': 'MEMBER',
        'is_reserved': 0,
        'created_at_utc': timestamp,
        'updated_at_utc': timestamp,
      });
    }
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
      'workspace_id': workspaceId,
      'user_id': ownerUserId,
      'role_id': ownerRoleId,
      'assigned_at_utc': timestamp,
    }, conflictAlgorithm: ConflictAlgorithm.ignore);
  }

  (String, String) _normalizeRoleName(String name) {
    final value = name.trim();
    if (value.isEmpty ||
        value.length > 64 ||
        !RegExp(r'^[A-Za-z0-9][A-Za-z0-9 _.-]*$').hasMatch(value)) {
      throw ArgumentError('Role names must be 1 to 64 supported characters.');
    }
    return (value, value.toLowerCase());
  }

  String _normalizePermission(String permission) {
    final value = permission.trim();
    if (!localOperationPermissionKeys.contains(value)) {
      throw ArgumentError('Unknown local operation permission key.');
    }
    return value;
  }

  String _normalizePermissionForRemoval(String permission) {
    final value = permission.trim();
    if (value.length > 256 || !RegExp(r'^[a-z][a-z0-9_.]+$').hasMatch(value)) {
      throw ArgumentError(
        'Permission keys must be stable lowercase identifiers.',
      );
    }
    return value;
  }

  static final _extensionPermissionPattern = RegExp(
    r'^extension\.[a-z][a-z0-9_]*(\.[a-z][a-z0-9_]*)+$',
  );

  static const _declaredExtensionPermissionDenied = ExtensionStoreException(
    'LOCAL_PERMISSION_DENIED',
    'The declared extension permission is unavailable locally.',
  );

  String _extensionPermissionKey(
    String moduleId,
    String docTypeName,
    String operation,
    String permission,
  ) {
    if (!const {'create', 'update'}.contains(operation) ||
        moduleId.isEmpty ||
        moduleId.length > 256 ||
        docTypeName.isEmpty ||
        docTypeName.length > 256 ||
        permission.length > 256 ||
        !_extensionPermissionPattern.hasMatch(permission) ||
        !permission.startsWith('extension.${moduleId.replaceAll('.', '_')}.')) {
      throw _declaredExtensionPermissionDenied;
    }
    // Keep the original platform keys and legacy unknown keys separate.
    // JSON preserves exact boundaries between module, DocType, and operation.
    return '$_extensionRolePermissionPrefix${jsonEncode([moduleId, docTypeName, operation, permission])}';
  }

  Future<String> _declaredExtensionPermissionKey(
    DatabaseExecutor executor, {
    required String moduleId,
    required String docTypeName,
    required String operation,
    required String permission,
  }) async {
    final key = _extensionPermissionKey(
      moduleId,
      docTypeName,
      operation,
      permission,
    );
    final schema = _extensionSchema?.call();
    if (!_enforceIdentity || schema == null) {
      throw _declaredExtensionPermissionDenied;
    }
    late final DocTypeDefinition definition;
    try {
      definition = DocTypeDefinition.fromJson(
        await schema.loadActiveDocType(executor, moduleId, docTypeName),
      );
    } on StateError {
      throw _declaredExtensionPermissionDenied;
    }
    if (definition.moduleId != moduleId ||
        definition.name != docTypeName ||
        definition.permissions[operation] != permission) {
      throw _declaredExtensionPermissionDenied;
    }
    return key;
  }

  void _requireSamePermissionSession(LocalWorkspaceSession? session) {
    if (session == null || !identical(session, authenticatedLocalSession)) {
      throw const ExtensionStoreException(
        'LOCAL_AUTH_REQUIRED',
        'The current local identity changed.',
      );
    }
  }

  @override
  Future<LocalUserSummary> setLocalUserEnabled({
    required String userId,
    required bool enabled,
  }) {
    final correlationId = generateLocalIdentityId();
    return _recordDeniedAuthorization(
      () => _serializeSessionTransition((_) async {
        _transactions.ensureOpen();
        String? targetWorkspaceId;
        try {
          final updated = await _transactions.runRetryingWrite((
            transaction,
          ) async {
            final owner = await _requireCurrentOwner(transaction);
            targetWorkspaceId = owner['workspace_id']! as String;
            final rows = await transaction.query(
              localUsersTableName,
              where: 'user_id = ? AND workspace_id = ?',
              whereArgs: [userId, owner['workspace_id']],
              limit: 1,
            );
            if (rows.isEmpty) {
              throw StateError('The local user does not exist.');
            }
            final current = rows.single;
            if (userId == owner['owner_user_id']) {
              if (!enabled) {
                throw StateError(
                  'The local workspace owner cannot be disabled.',
                );
              }
              return (await _listUserSummaries(
                transaction,
                owner['workspace_id']! as String,
                owner['owner_user_id']! as String,
              )).singleWhere((u) => u.userId == userId);
            }
            final state = enabled ? 'ACTIVE' : 'DISABLED';
            if (current['state'] == state) {
              return (await _listUserSummaries(
                transaction,
                owner['workspace_id']! as String,
                owner['owner_user_id']! as String,
              )).singleWhere((u) => u.userId == userId);
            }
            await transaction.update(
              localUsersTableName,
              {
                'state': state,
                'updated_at_utc': _clock().toUtc().toIso8601String(),
              },
              where: 'user_id = ? AND workspace_id = ?',
              whereArgs: [userId, owner['workspace_id']],
            );
            await _auditEvents?.appendSuccess(
              transaction,
              action: enabled ? 'user.enable' : 'user.disable',
              targetKind: 'user',
              targetId: userId,
              correlationId: correlationId,
            );
            return (await _listUserSummaries(
              transaction,
              owner['workspace_id']! as String,
              owner['owner_user_id']! as String,
            )).singleWhere((u) => u.userId == userId);
          });
          if (!enabled && targetWorkspaceId != null) {
            _invalidateSessionsForIdentity(targetWorkspaceId!, userId);
          }
          return updated;
        } on DatabaseException catch (error) {
          if (error.isUniqueConstraintError()) {
            throw StateError('The local owner account cannot be disabled.');
          }
          rethrow;
        }
      }),
      targetKind: 'user',
      targetId: userId,
      correlationId: correlationId,
    );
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
    if (!identical(session, authenticatedLocalSession)) {
      throw const ExtensionStoreException(
        'LOCAL_AUTH_REQUIRED',
        'The local sign-in changed while checking owner access.',
      );
    }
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
    DatabaseExecutor database,
    String workspaceId,
    String ownerUserId,
  ) async {
    final rows = await database.query(
      localUsersTableName,
      where: 'workspace_id = ?',
      whereArgs: [workspaceId],
      orderBy: 'created_at_utc ASC, user_id ASC',
    );
    final result = <LocalUserSummary>[];
    for (final row in rows) {
      final assignments = await database.rawQuery(
        '''
        SELECT r.name FROM $localRoleAssignmentsTableName a
        JOIN $localRolesTableName r ON r.workspace_id = a.workspace_id
          AND r.role_id = a.role_id
        WHERE a.workspace_id = ? AND a.user_id = ? ORDER BY r.name_key
      ''',
        [workspaceId, row['user_id']],
      );
      result.add(
        LocalUserSummary(
          userId: row['user_id']! as String,
          username: row['username']! as String,
          displayName: row['display_name']! as String,
          roles: assignments.map((r) => r['name']! as String),
          isOwner: row['user_id'] == ownerUserId,
          state: row['state']! as String,
          createdAtUtc: DateTime.parse(
            row['created_at_utc']! as String,
          ).toUtc(),
          updatedAtUtc: DateTime.parse(
            row['updated_at_utc']! as String,
          ).toUtc(),
        ),
      );
    }
    return result;
  }

  LocalWorkspaceSession _establishLocalSession({
    required String workspaceId,
    required String userId,
    required String displayName,
    bool isOwner = true,
    String? ownerRecoveryCode,
  }) {
    _unregisterActiveSession();
    final token = Object();
    final now = _clock().toUtc();
    final session = LocalWorkspaceSession._(
      workspaceId: workspaceId,
      userId: userId,
      displayName: displayName,
      permissions: isOwner ? const {'*'} : const <String>{},
      token: token,
      ownerRecoveryCode: ownerRecoveryCode,
    );
    _localSession = session;
    _sessionToken = token;
    _sessionStartedAtUtc = now;
    _sessionLastActivityAtUtc = now;
    _registerActiveSession(session);
    _scheduleSessionExpiry();
    _notifyAuthenticatedSessionListeners(session);
    return session;
  }

  @override
  void signOutLocalOwner() => _invalidateLocalSession();

  /// Clears local access immediately when the workspace is locked.
  void lockLocalSession() => _invalidateLocalSession();

  /// Invalidates the current session immediately, including authentication
  /// already awaiting verifier work. A queued later sign-in remains eligible.
  void _invalidateLocalSession() {
    _sessionGeneration++;
    _unregisterActiveSession();
    _sessionToken = null;
    _localSession = null;
    _sessionStartedAtUtc = null;
    _sessionLastActivityAtUtc = null;
    _sessionExpiryTimer?.cancel();
    _sessionExpiryTimer = null;
    _notifyAuthenticatedSessionListeners(null);
  }

  void _registerActiveSession(LocalWorkspaceSession session) {
    _registerIdentityInterest((session.workspaceId, session.userId));
  }

  void _unregisterActiveSession() {
    final session = _localSession;
    if (session == null) return;
    final key = (session.workspaceId, session.userId);
    if (_pendingAuthenticationIdentities.contains(key)) return;
    // This caller is removing the active session, but _localSession remains
    // populated until its caller finishes the transition. Bypass the generic
    // current-session guard while retaining any same-key pending auth interest.
    _removeIdentityInterest(key);
  }

  void _registerIdentityInterest((String, String) key) {
    final repositories = _repositoriesByIdentity.putIfAbsent(
      key,
      () => <WeakReference<LocalIdentityRepository>>{},
    );
    if (!repositories.any((reference) => identical(reference.target, this))) {
      repositories.add(WeakReference(this));
    }
  }

  void _unregisterIdentityInterest((String, String) key) {
    final session = _localSession;
    if (_pendingAuthenticationIdentities.contains(key) ||
        (session != null &&
            session.workspaceId == key.$1 &&
            session.userId == key.$2)) {
      return;
    }
    _removeIdentityInterest(key);
  }

  void _removeIdentityInterest((String, String) key) {
    final sessions = _repositoriesByIdentity[key];
    if (sessions == null) return;
    sessions.removeWhere((reference) {
      final repository = reference.target;
      return repository == null || identical(repository, this);
    });
    if (sessions.isEmpty) _repositoriesByIdentity.remove(key);
  }

  static void _invalidateSessionsForIdentity(
    String workspaceId,
    String userId,
  ) {
    final key = (workspaceId, userId);
    final sessions = _repositoriesByIdentity[key];
    if (sessions == null) return;
    for (final reference in sessions.toList()) {
      final repository = reference.target;
      if (repository == null) {
        sessions.remove(reference);
        continue;
      }
      final session = repository._localSession;
      if (session != null &&
          session.workspaceId == workspaceId &&
          session.userId == userId) {
        repository._invalidateLocalSession();
      } else if (repository._pendingAuthenticationIdentities.contains(key)) {
        // Cancel auth already verifying this account without disturbing an
        // unrelated current session held by the same repository.
        repository._sessionGeneration++;
      }
    }
    if (sessions.isEmpty) _repositoriesByIdentity.remove(key);
  }

  @override
  LocalWorkspaceSession? get authenticatedLocalSession {
    _transactions.ensureOpen();
    final session = _localSession;
    final token = _sessionToken;
    final startedAt = _sessionStartedAtUtc;
    final lastActivityAt = _sessionLastActivityAtUtc;
    if (session == null ||
        token == null ||
        startedAt == null ||
        lastActivityAt == null ||
        !identical(session._token, token)) {
      return null;
    }
    final now = _clock().toUtc();
    if (now.isBefore(startedAt) ||
        now.isBefore(lastActivityAt) ||
        !now.isBefore(startedAt.add(_absoluteTimeout)) ||
        !now.isBefore(lastActivityAt.add(_idleTimeout))) {
      _invalidateLocalSession();
      return null;
    }
    if (Zone.current[_nonHumanActivityZoneKey] != true) {
      _sessionLastActivityAtUtc = now;
      _scheduleSessionExpiry();
    }
    return session;
  }

  /// Runs service work without treating its session reads as human activity.
  /// Authentication, idle expiry, absolute expiry and revocation checks remain
  /// active inside the zone; only the idle timestamp update is suppressed.
  Future<T> runWithoutHumanActivity<T>(Future<T> Function() action) =>
      runZoned<Future<T>>(action, zoneValues: {_nonHumanActivityZoneKey: true});

  @override
  String? get localAuditActorUserId => authenticatedLocalSession?.userId;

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
  Future<void> requireLocalOwnerAuthority() async {
    _transactions.ensureOpen();
    await _transactions.withDatabaseExecutor(_requireCurrentOwner);
  }

  /// Verify owner authority in the caller's existing metadata transaction.
  Future<void> requireLocalOwnerAuthorityWithin(
    DatabaseExecutor executor,
  ) async {
    _transactions.ensureOpen();
    final session = authenticatedLocalSession;
    await _requireCurrentOwner(executor);
    if (session == null || !identical(session, authenticatedLocalSession)) {
      throw const ExtensionStoreException(
        'LOCAL_AUTH_REQUIRED',
        'The current local identity changed.',
      );
    }
  }

  @override
  Future<void> requireLocalPermission(String permission) async {
    _transactions.ensureOpen();
    await _requireLocalPermission(permission);
  }

  @override
  Future<void> requireLocalPermissionWithin(
    DatabaseExecutor executor,
    String permission,
  ) async {
    _transactions.ensureOpen();
    await _requireLocalPermission(permission, executor: executor);
  }

  /// Lifecycle edges retain their existing owner authority.
  Future<void> requireLocalLifecycleEdgePermission({
    required String moduleId,
    required String permission,
    DatabaseExecutor? executor,
  }) async {
    _transactions.ensureOpen();
    final session = authenticatedLocalSession;
    final prefix = 'extension.${moduleId.replaceAll('.', '_')}.';
    if (!_enforceIdentity ||
        session == null ||
        !permission.startsWith(prefix) ||
        permission.length <= prefix.length) {
      throw const ExtensionStoreException(
        'LOCAL_PERMISSION_DENIED',
        'The declared extension permission is unavailable locally.',
      );
    }
    Future<void> check(DatabaseExecutor database) async {
      try {
        await _requireCurrentOwner(database);
        if (!identical(session, authenticatedLocalSession)) {
          throw StateError('The authenticated identity changed.');
        }
      } on Object {
        throw const ExtensionStoreException(
          'LOCAL_PERMISSION_DENIED',
          'Only the authenticated workspace owner may use this extension permission.',
        );
      }
    }

    if (executor == null) {
      await _transactions.withDatabaseExecutor(check);
    } else {
      await check(executor);
    }
  }

  /// Checks the live S041 permission and the exact active extension declaration
  /// for the current session, within the caller's mutation transaction.
  Future<void> requireLocalDeclaredExtensionPermission({
    required String moduleId,
    required String docTypeName,
    required String operation,
    required String permission,
    required DatabaseExecutor executor,
  }) async {
    _transactions.ensureOpen();
    final session = authenticatedLocalSession;
    if (session == null) throw _declaredExtensionPermissionDenied;
    final key = await _declaredExtensionPermissionKey(
      executor,
      moduleId: moduleId,
      docTypeName: docTypeName,
      operation: operation,
      permission: permission,
    );
    await _checkSessionPermission(
      executor,
      session: session,
      permission: 'platform.records.$operation',
    );
    final allowed = await _userHasPermissionWithin(
      executor,
      workspaceId: session.workspaceId,
      userId: session.userId,
      permission: key,
    );
    if (!allowed || !identical(session, authenticatedLocalSession)) {
      throw _declaredExtensionPermissionDenied;
    }
  }

  /// Evaluates a permission for another active workspace identity in the
  /// caller's transaction. This is a pure authorization check; it never
  /// changes or impersonates the authenticated session.
  Future<bool> userHasPermissionWithin(
    DatabaseExecutor executor, {
    required String workspaceId,
    required String userId,
    required String permission,
  }) async {
    if (!_enforceIdentity ||
        !localOperationPermissionKeys.contains(permission)) {
      return false;
    }
    return _userHasPermissionWithin(
      executor,
      workspaceId: workspaceId,
      userId: userId,
      permission: permission,
    );
  }

  Future<bool> _userHasPermissionWithin(
    DatabaseExecutor executor, {
    required String workspaceId,
    required String userId,
    required String permission,
  }) async {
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
    if (workspace.single['owner_user_id'] == userId) return true;
    final rows = await executor.rawQuery(
      '''
      SELECT p.effect FROM $localRoleAssignmentsTableName a
      JOIN $localRolePermissionsTableName p
        ON p.workspace_id = a.workspace_id AND p.role_id = a.role_id
      JOIN $localRolesTableName r
        ON r.workspace_id = a.workspace_id AND r.role_id = a.role_id
      WHERE a.workspace_id = ? AND a.user_id = ?
        AND r.role_kind IN ('MEMBER', 'CUSTOM')
        AND p.permission_key = ?
      ORDER BY a.role_id ASC LIMIT 65
    ''',
      [workspaceId, userId, permission],
    );
    if (rows.length > 64) return false;
    if (rows.any((row) => !{'ALLOW', 'DENY'}.contains(row['effect']))) {
      return false;
    }
    if (rows.any((row) => row['effect'] == 'DENY')) return false;
    return rows.any((row) => row['effect'] == 'ALLOW');
  }

  Future<void> checkLocalPermission(String permission) =>
      _requireLocalPermission(permission);

  Future<void> _requireLocalPermission(
    String permission, {
    DatabaseExecutor? executor,
  }) async {
    if (!localOperationPermissionKeys.contains(permission)) {
      throw ExtensionStoreException(
        'LOCAL_PERMISSION_DENIED',
        'The local identity cannot perform an unknown permission.',
      );
    }
    if (!_enforceIdentity) return;
    final session = authenticatedLocalSession;
    if (session == null) {
      throw const ExtensionStoreException(
        'LOCAL_AUTH_REQUIRED',
        'Sign in to the local workspace before using local data.',
      );
    }
    await (executor == null
        ? _transactions.withDatabaseExecutor(
            (database) => _checkSessionPermission(
              database,
              session: session,
              permission: permission,
            ),
          )
        : _checkSessionPermission(
            executor,
            session: session,
            permission: permission,
          ));
  }

  Future<void> _checkSessionPermission(
    DatabaseExecutor database, {
    required LocalWorkspaceSession session,
    required String permission,
  }) async {
    final ownerRows = await database.query(
      localWorkspaceTableName,
      columns: const ['owner_user_id'],
      where: 'workspace_id = ? AND singleton = 1',
      whereArgs: [session.workspaceId],
      limit: 1,
    );
    final isOwner =
        ownerRows.isNotEmpty &&
        ownerRows.single['owner_user_id'] == session.userId;
    final userRows = await database.query(
      localUsersTableName,
      columns: const ['state'],
      where: 'workspace_id = ? AND user_id = ?',
      whereArgs: [session.workspaceId, session.userId],
      limit: 1,
    );
    if (userRows.isEmpty || userRows.single['state'] != 'ACTIVE') {
      throw const ExtensionStoreException(
        'LOCAL_AUTH_REQUIRED',
        'Sign in to the local workspace before using local data.',
      );
    }
    if (isOwner) return;
    final rows = await database.rawQuery(
      '''
      SELECT p.effect FROM $localRoleAssignmentsTableName a
      JOIN $localRolePermissionsTableName p ON p.workspace_id = a.workspace_id
        AND p.role_id = a.role_id
      WHERE a.workspace_id = ? AND a.user_id = ? AND p.permission_key = ?
    ''',
      [session.workspaceId, session.userId, permission],
    );
    final denied = rows.any((row) => row['effect'] == 'DENY');
    final allowed = rows.any((row) => row['effect'] == 'ALLOW');
    if (denied || !allowed) {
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
