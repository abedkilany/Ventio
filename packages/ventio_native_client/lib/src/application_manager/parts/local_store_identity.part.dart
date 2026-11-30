part of '../local_extension_store.dart';

extension _LocalStoreIdentityOperations on LocalExtensionStore {
  /// Returns the one local workspace and its owner, if initial setup finished.
  /// The password verifier is intentionally never exposed by this projection.
  Future<LocalWorkspaceInfo?> getLocalWorkspaceInfo() async {
    _ensureOpen();
    final rows = await _database.rawQuery('''
      SELECT w.workspace_id, w.display_name AS workspace_name,
        w.created_at_utc, u.user_id, u.username, u.display_name AS owner_name
      FROM $_localWorkspaceTable w
      JOIN $_localUsersTable u ON u.user_id = w.owner_user_id
      WHERE w.singleton = 1 AND u.role = 'OWNER' AND u.state = 'ACTIVE'
    ''');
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

  /// Atomically creates the local workspace and its first (owner) identity.
  /// Password hashing uses Core's versioned PBKDF2 verifier and never stores
  /// the supplied password.
  Future<LocalWorkspaceSession> createLocalWorkspace({
    required String workspaceName,
    required String ownerDisplayName,
    required String username,
    required String password,
  }) async {
    _ensureOpen();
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
    if ((await _database.query(_localWorkspaceTable, limit: 1)).isNotEmpty) {
      throw StateError('A local workspace has already been created.');
    }

    final verifier = await AccountPassword.hash(password);
    final workspaceId = _newLocalIdentityId();
    final ownerId = _newLocalIdentityId();
    final now = _now();
    try {
      await _runLocalWriteTransaction((transaction) async {
        if ((await transaction.query(
          _localWorkspaceTable,
          limit: 1,
        )).isNotEmpty) {
          throw StateError('A local workspace has already been created.');
        }
        await transaction.insert(_localWorkspaceTable, {
          'singleton': 1,
          'workspace_id': workspaceId,
          'display_name': normalizedWorkspace,
          'owner_user_id': ownerId,
          'created_at_utc': now,
        });
        await transaction.insert(_localUsersTable, {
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

  Future<bool> requiresLocalOwnerReauthentication() async {
    _ensureOpen();
    final workspace = await _database.query(_localWorkspaceTable, limit: 1);
    if (workspace.isEmpty) return false;
    final owners = await _database.query(
      _localUsersTable,
      where: "role = 'OWNER' AND state = 'ACTIVE'",
      limit: 1,
    );
    return owners.isEmpty;
  }

  /// Recreates only the local owner credential row after a backup restore.
  /// Existing workspace identity and data remain intact; this cannot replace
  /// credentials for a workspace that still has an active owner.
  Future<LocalWorkspaceSession> reconfigureRestoredLocalOwner({
    required String ownerDisplayName,
    required String username,
    required String password,
  }) async {
    _ensureOpen();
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
    final workspaces = await _database.query(
      _localWorkspaceTable,
      where: 'singleton = 1',
      limit: 1,
    );
    if (workspaces.isEmpty ||
        (await _database.query(_localUsersTable, limit: 1)).isNotEmpty) {
      throw StateError('The restored workspace is not awaiting owner setup.');
    }
    final workspace = workspaces.single;
    final workspaceId = workspace['workspace_id']! as String;
    final userId = workspace['owner_user_id']! as String;
    final verifier = await AccountPassword.hash(password);
    final now = _now();
    await _runLocalWriteTransaction((transaction) async {
      await transaction.insert(_localUsersTable, {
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

  /// Authenticates the single local owner. Returns null for an invalid login.
  Future<LocalWorkspaceSession?> authenticateLocalOwner({
    required String username,
    required String password,
  }) async {
    _ensureOpen();
    final key = username.trim().toLowerCase();
    final rows = await _database.query(
      _localUsersTable,
      where: "username_key = ? AND role = 'OWNER' AND state = 'ACTIVE'",
      whereArgs: [key],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    final row = rows.single;
    final verifier = row['password_verifier']! as String;
    if (!await AccountPassword.verify(password, verifier)) return null;
    final workspaceId = row['workspace_id']! as String;
    final workspace = await _database.query(
      _localWorkspaceTable,
      where: 'workspace_id = ? AND singleton = 1',
      whereArgs: [workspaceId],
      limit: 1,
    );
    if (workspace.isEmpty ||
        workspace.single['owner_user_id'] != row['user_id']) {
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

  void signOutLocalOwner() {
    _localSession = null;
  }

  /// The current session is an in-memory capability bound to this exact store
  /// handle. Consumers must not construct a session from persisted identity
  /// rows or retain it after sign-out.
  LocalWorkspaceSession? get authenticatedLocalSession {
    _ensureOpen();
    final session = _localSession;
    if (session == null || !identical(session._token, _sessionToken)) {
      return null;
    }
    return session;
  }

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

  /// Public service-boundary check for capabilities that live outside this
  /// repository, such as local attachment storage.
  void requireLocalPermission(String permission) {
    _ensureOpen();
    _requireLocalPermission(permission);
  }

  void _requireLocalPermission(String permission) {
    if (!enforceLocalIdentity) return;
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

  void _requireHostOperationsEnabled() {
    if (enforceLocalIdentity) {
      throw const ExtensionStoreException(
        'HOST_OPERATION_DISABLED',
        'Host operations are disabled in standalone workspace mode.',
      );
    }
  }



  Future<void> createExtension({
    required String moduleId,
    required String displayName,
    required String description,
    String version = '0.1.0',
    Map<String, String> dependencies = const {},
  }) async {
    _ensureOpen();
    _requireLocalPermission('platform.extensions.manage');
    final id = moduleId.trim();
    final name = displayName.trim();
    final summary = description.trim();
    if (!_moduleId.hasMatch(id) || id.length > 128 || isReservedModuleId(id)) {
      throw const ExtensionStoreException(
        'INVALID_MODULE_ID',
        'Use a non-reserved lowercase namespaced ID such as com.example.asset_register.',
      );
    }
    if (name.isEmpty || name.length > 120) {
      throw const ExtensionStoreException(
        'INVALID_DISPLAY_NAME',
        'The extension name must contain 1 to 120 characters.',
      );
    }
    if (summary.length > 2000) {
      throw const ExtensionStoreException(
        'INVALID_DESCRIPTION',
        'The description cannot exceed 2,000 characters.',
      );
    }
    semverParts(version);
    final normalizedDependencies = _normalizeDependencies(id, dependencies);
    final now = _now();
    try {
      await _runLocalWriteTransaction((transaction) async {
        await _validateDependencyGraph(
          transaction,
          moduleId: id,
          dependencies: normalizedDependencies,
        );
        await _validateDependencyTargets(transaction, normalizedDependencies);
        await transaction.insert(_extensionsTable, {
          'module_id': id,
          'display_name': name,
          'description': summary,
          'version': version,
          'dependencies_json': canonicalJson(normalizedDependencies),
          'reports_json': '[]',
          'print_formats_json': '[]',
          'state': ExtensionState.draft.databaseValue,
          'created_at_utc': now,
          'updated_at_utc': now,
        }, conflictAlgorithm: ConflictAlgorithm.abort);
      });
    } on DatabaseException catch (error) {
      if (error.isUniqueConstraintError()) {
        throw const ExtensionStoreException(
          'DUPLICATE_MODULE',
          'An extension with this ID already exists on this device.',
        );
      }
      rethrow;
    }
  }

  Future<List<LocalExtension>> listExtensions() async {
    _ensureOpen();
    _requireLocalPermission('platform.extensions.read');
    final rows = await _database.query(
      _extensionsTable,
      where: "installation_state = 'INSTALLED'",
      orderBy: 'display_name COLLATE NOCASE, module_id',
    );
    return List.unmodifiable(rows.map(LocalExtension.fromRow));
  }

  Future<List<LocalExtension>> listUninstalledExtensions() async {
    _ensureOpen();
    _requireLocalPermission('platform.extensions.read');
    final rows = await _database.query(
      _extensionsTable,
      where: "installation_state = 'UNINSTALLED'",
      orderBy: 'display_name COLLATE NOCASE, module_id',
    );
    return List.unmodifiable(rows.map(LocalExtension.fromRow));
  }



  Future<LocalExtension?> getExtension(String moduleId) async {
    _ensureOpen();
    _requireLocalPermission('platform.extensions.read');
    final rows = await _database.query(
      _extensionsTable,
      where: 'module_id = ?',
      whereArgs: [moduleId],
      limit: 1,
    );
    return rows.isEmpty ? null : LocalExtension.fromRow(rows.single);
  }



  Future<void> updateExtensionDetails({
    required String moduleId,
    required String displayName,
    required String description,
    required String version,
    Map<String, String>? dependencies,
  }) async {
    _ensureOpen();
    _requireLocalPermission('platform.extensions.manage');
    final name = displayName.trim();
    final summary = description.trim();
    semverParts(version);
    if (name.isEmpty || name.length > 120 || summary.length > 2000) {
      throw const ExtensionStoreException(
        'INVALID_EXTENSION_DETAILS',
        'Enter a name up to 120 characters and a description up to 2,000 characters.',
      );
    }
    await _runLocalWriteTransaction((transaction) async {
      final rows = await transaction.query(
        _extensionsTable,
        where: 'module_id = ?',
        whereArgs: [moduleId],
        limit: 1,
      );
      if (rows.isEmpty) throw StateError('Unknown extension: $moduleId');
      final existing = LocalExtension.fromRow(rows.single);
      if (compareSemver(version, existing.version) < 0) {
        throw const ExtensionStoreException(
          'VERSION_DOWNGRADE',
          'Extension versions cannot move backwards.',
        );
      }
      final nextDependencies = _normalizeDependencies(
        moduleId,
        dependencies ?? existing.dependencies,
      );
      if (existing.state == ExtensionState.active &&
          !_sameDependencies(existing.dependencies, nextDependencies)) {
        throw const ExtensionStoreException(
          'DISABLE_BEFORE_DEPENDENCY_CHANGE',
          'Disable the extension before changing its dependencies.',
        );
      }
      await _validateDependencyGraph(
        transaction,
        moduleId: moduleId,
        dependencies: nextDependencies,
      );
      await _validateDependencyTargets(transaction, nextDependencies);
      await _validateDependentsForVersion(transaction, moduleId, version);
      await transaction.update(
        _extensionsTable,
        {
          'display_name': name,
          'description': summary,
          'version': version,
          'dependencies_json': canonicalJson(nextDependencies),
          'updated_at_utc': _now(),
        },
        where: 'module_id = ?',
        whereArgs: [moduleId],
      );
    });
  }
}
