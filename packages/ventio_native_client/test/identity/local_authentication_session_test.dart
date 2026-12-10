import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/identity/local_identity_repository.dart';
import 'package:ventio_native_client/src/local_data/local_store_transaction.dart';
import 'package:ventio_native_client/src/local_data/local_store_contracts.dart';

const _ownerPassword = 'Local-owner-password-2026!';
const _memberPassword = 'Local-member-password-2026!';
const _workspaceId = 'workspace-one';
const _ownerId = 'user-owner';
const _memberId = 'user-member';

void main() {
  late Directory temporary;
  late String databasePath;
  late Database database;
  late LocalStoreTransactionCoordinator transactions;
  late _TestTransactions testTransactions;
  late LocalIdentityRepository identity;
  late List<LocalIdentityRepository> identities;
  late DateTime now;
  late String ownerVerifier;
  late String memberVerifier;

  LocalIdentityRepository newIdentity() {
    final repository = LocalIdentityRepository(
      transactions: testTransactions,
      enforceIdentity: true,
      clock: () => now,
    );
    identities.add(repository);
    return repository;
  }

  setUpAll(() async {
    sqfliteFfiInit();
    ownerVerifier = await AccountPassword.hash(_ownerPassword);
    memberVerifier = await AccountPassword.hash(_memberPassword);
  });

  setUp(() async {
    temporary = await Directory.systemTemp.createTemp('ventio_s039_auth_');
    databasePath =
        '${temporary.path}${Platform.pathSeparator}workspace.sqlite3';
    now = DateTime.utc(2026, 12, 1);
    identities = [];
    database = await databaseFactoryFfiNoIsolate.openDatabase(
      databasePath,
      options: OpenDatabaseOptions(singleInstance: false),
    );
    transactions = LocalStoreTransactionCoordinator(database, databasePath);
    testTransactions = _TestTransactions(transactions);
    await _createIdentitySchema(database);
    await _insertUser(
      database,
      userId: _ownerId,
      username: 'workspace-owner',
      displayName: 'Workspace Owner',
      passwordVerifier: ownerVerifier,
    );
    await _insertUser(
      database,
      userId: _memberId,
      username: 'Local.Member',
      displayName: 'Local Member',
      passwordVerifier: memberVerifier,
    );
    await database.insert('local_workspace', {
      'singleton': 1,
      'workspace_id': _workspaceId,
      'display_name': 'Test Workspace',
      'owner_user_id': _ownerId,
      'created_at_utc': now.toIso8601String(),
    });
    await database.insert('local_roles', {
      'role_id': 'role-owner',
      'workspace_id': _workspaceId,
      'name': 'owner',
      'name_key': 'owner',
      'role_kind': 'OWNER',
      'is_reserved': 1,
      'created_at_utc': now.toIso8601String(),
      'updated_at_utc': now.toIso8601String(),
    });
    await database.insert('local_roles', {
      'role_id': 'role-member',
      'workspace_id': _workspaceId,
      'name': 'member',
      'name_key': 'member',
      'role_kind': 'MEMBER',
      'is_reserved': 1,
      'created_at_utc': now.toIso8601String(),
      'updated_at_utc': now.toIso8601String(),
    });
    await database.insert('local_role_assignments', {
      'workspace_id': _workspaceId,
      'user_id': _ownerId,
      'role_id': 'role-owner',
      'assigned_at_utc': now.toIso8601String(),
    });
    await database.insert('local_role_assignments', {
      'workspace_id': _workspaceId,
      'user_id': _memberId,
      'role_id': 'role-member',
      'assigned_at_utc': now.toIso8601String(),
    });
    identity = newIdentity();
  });

  tearDown(() async {
    for (final repository in identities) {
      repository.signOutLocalOwner();
    }
    await transactions.close();
    await temporary.delete(recursive: true);
  });

  test(
    'owner sign-in is preserved and internal member sign-in is least privilege',
    () async {
      final ownerSession = await identity.authenticateLocalOwner(
        username: 'WORKSPACE-OWNER',
        password: _ownerPassword,
      );
      expect(ownerSession?.userId, _ownerId);
      expect(ownerSession?.workspaceId, _workspaceId);
      expect(ownerSession?.permissions, contains('*'));

      // The public owner-only operation does not turn member credentials into
      // local account switching before S037–S045 pass.
      expect(
        await identity.authenticateLocalOwner(
          username: 'LOCAL.MEMBER',
          password: _memberPassword,
        ),
        isNull,
      );
      expect(
        await identity.authenticateLocalUser(
          username: 'missing-user',
          password: _ownerPassword,
        ),
        isNull,
      );
      expect(
        identical(identity.authenticatedLocalSession, ownerSession),
        isTrue,
      );

      final memberSession = await identity.authenticateLocalUser(
        username: ' local.member ',
        password: _memberPassword,
      );
      expect(memberSession?.userId, _memberId);
      expect(memberSession?.workspaceId, _workspaceId);
      expect(memberSession?.permissions, isEmpty);
      expect(
        identical(identity.authenticatedLocalSession, memberSession),
        isTrue,
      );
      expect(identical(memberSession, ownerSession), isFalse);
    },
  );

  test(
    'operation grants are live, deny wins, and unknown keys fail closed',
    () async {
      await expectLater(
        identity.requireLocalPermission('platform.records.read'),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'LOCAL_AUTH_REQUIRED',
          ),
        ),
      );

      await identity.authenticateLocalOwner(
        username: 'workspace-owner',
        password: _ownerPassword,
      );
      final reader = await identity.createLocalRole(name: 'Record Reader');
      final deny = await identity.createLocalRole(name: 'Reader Denial');
      await identity.assignLocalRole(userId: _memberId, roleId: reader.roleId);
      final memberIdentity = newIdentity();
      await memberIdentity.authenticateLocalUser(
        username: 'Local.Member',
        password: _memberPassword,
      );
      await expectLater(
        memberIdentity.requireLocalPermission('platform.records.read'),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'LOCAL_PERMISSION_DENIED',
          ),
        ),
      );
      await identity.setLocalRolePermission(
        roleId: reader.roleId,
        permission: 'platform.records.read',
        effect: LocalPermissionEffect.allow,
      );
      await identity.setLocalRolePermission(
        roleId: reader.roleId,
        permission: 'platform.extensions.manage',
        effect: LocalPermissionEffect.allow,
      );
      await expectLater(
        identity.setLocalRolePermission(
          roleId: reader.roleId,
          permission: 'platform.records.export',
          effect: LocalPermissionEffect.allow,
        ),
        throwsArgumentError,
      );

      await memberIdentity.requireLocalPermission('platform.records.read');
      await expectLater(
        memberIdentity.createLocalRole(name: 'Member Cannot Administer Roles'),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'LOCAL_OWNER_REQUIRED',
          ),
        ),
      );

      // A second store sees policy updates at the next operation without a
      // session refresh or a role-resolution cache.
      await identity.removeLocalRolePermission(
        roleId: reader.roleId,
        permission: 'platform.records.read',
      );
      await expectLater(
        memberIdentity.requireLocalPermission('platform.records.read'),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'LOCAL_PERMISSION_DENIED',
          ),
        ),
      );

      await identity.setLocalRolePermission(
        roleId: reader.roleId,
        permission: 'platform.records.read',
        effect: LocalPermissionEffect.allow,
      );
      await identity.assignLocalRole(userId: _memberId, roleId: deny.roleId);
      await identity.setLocalRolePermission(
        roleId: deny.roleId,
        permission: 'platform.records.read',
        effect: LocalPermissionEffect.deny,
      );
      await expectLater(
        memberIdentity.requireLocalPermission('platform.records.read'),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'LOCAL_PERMISSION_DENIED',
          ),
        ),
      );
      await expectLater(
        memberIdentity.requireLocalPermission('platform.records.export'),
        throwsA(isA<ExtensionStoreException>()),
      );
    },
  );

  test(
    'wrong credentials preserve the existing session without extending it',
    () async {
      final ownerSession = await identity.authenticateLocalOwner(
        username: 'workspace-owner',
        password: _ownerPassword,
      );
      expect(
        await identity.authenticateLocalUser(
          username: 'workspace-owner',
          password: _memberPassword,
        ),
        isNull,
      );
      expect(
        identical(identity.authenticatedLocalSession, ownerSession),
        isTrue,
      );

      now = now.add(const Duration(minutes: 29));
      expect(
        await identity.authenticateLocalUser(
          username: 'workspace-owner',
          password: _memberPassword,
        ),
        isNull,
      );

      // Failed attempts did not refresh idle time: the exact 30-minute boundary
      // from the successful sign-in has expired the original session.
      now = now.add(const Duration(minutes: 1));
      expect(identity.authenticatedLocalSession, isNull);
      expect(ownerSession?.userId, _ownerId);
    },
  );

  test(
    'verified sign-in replaces the active session and binds identity to credentials',
    () async {
      final ownerSession = await identity.authenticateLocalOwner(
        username: 'workspace-owner',
        password: _ownerPassword,
      );
      final memberSession = await identity.authenticateLocalUser(
        username: 'Local.Member',
        password: _memberPassword,
      );

      expect(memberSession?.userId, _memberId);
      expect(
        identical(identity.authenticatedLocalSession, memberSession),
        isTrue,
      );
      expect(
        identical(identity.authenticatedLocalSession, ownerSession),
        isFalse,
      );
      expect(
        await identity.authenticateLocalUser(
          username: 'Local.Member',
          password: _ownerPassword,
        ),
        isNull,
      );
      expect(
        identical(identity.authenticatedLocalSession, memberSession),
        isTrue,
      );
    },
  );

  test(
    'disabled users cannot sign in after owner disables the account',
    () async {
      final memberIdentity = newIdentity();
      final activeMemberSession = await memberIdentity.authenticateLocalUser(
        username: 'Local.Member',
        password: _memberPassword,
      );
      expect(activeMemberSession?.userId, _memberId);

      await identity.authenticateLocalOwner(
        username: 'workspace-owner',
        password: _ownerPassword,
      );
      expect(
        identical(
          memberIdentity.authenticatedLocalSession,
          activeMemberSession,
        ),
        isTrue,
      );
      await identity.setLocalUserEnabled(userId: _memberId, enabled: false);

      expect(memberIdentity.authenticatedLocalSession, isNull);
      await expectLater(
        memberIdentity.requireLocalPermission('platform.records.read'),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'LOCAL_AUTH_REQUIRED',
          ),
        ),
      );
      expect(
        await identity.authenticateLocalUser(
          username: 'Local.Member',
          password: _memberPassword,
        ),
        isNull,
      );
      expect((await _userRow(database, _memberId))['state'], 'DISABLED');
    },
  );

  test(
    'account revocation cancels pending sign-in without clearing another account',
    () async {
      final memberIdentity = newIdentity();
      testTransactions.blockNextExecutorCall(afterCalls: 1);
      final pendingMemberSignIn = memberIdentity.authenticateLocalUser(
        username: 'Local.Member',
        password: _memberPassword,
      );
      await testTransactions.executorCallBlocked;

      final ownerSession = await identity.authenticateLocalOwner(
        username: 'workspace-owner',
        password: _ownerPassword,
      );
      await identity.setLocalUserEnabled(userId: _memberId, enabled: false);
      testTransactions.releaseBlockedExecutorCall();

      expect(await pendingMemberSignIn, isNull);
      expect(
        identical(identity.authenticatedLocalSession, ownerSession),
        isTrue,
      );
      expect(memberIdentity.authenticatedLocalSession, isNull);
    },
  );

  test(
    'logout during verifier work cannot be undone by late authentication',
    () async {
      await identity.authenticateLocalOwner(
        username: 'workspace-owner',
        password: _ownerPassword,
      );
      testTransactions.blockNextExecutorCall();
      final pendingSignIn = identity.authenticateLocalUser(
        username: 'Local.Member',
        password: _memberPassword,
      );
      await testTransactions.executorCallBlocked;

      identity.signOutLocalOwner();
      testTransactions.releaseBlockedExecutorCall();

      expect(await pendingSignIn, isNull);
      expect(identity.authenticatedLocalSession, isNull);
    },
  );

  test('idle expiry is enforced at the exact 30-minute boundary', () async {
    await identity.authenticateLocalOwner(
      username: 'workspace-owner',
      password: _ownerPassword,
    );
    now = now.add(const Duration(minutes: 29, seconds: 59));
    expect(identity.authenticatedLocalSession, isNotNull);

    now = now.add(const Duration(minutes: 30));
    expect(identity.authenticatedLocalSession, isNull);
  });

  test(
    'session listeners observe sign-in, sign-out and timeout invalidation',
    () async {
      final changes = <LocalWorkspaceSession?>[];
      void listener(LocalWorkspaceSession? session) => changes.add(session);
      identity.addAuthenticatedSessionListener(listener);

      final first = await identity.authenticateLocalOwner(
        username: 'workspace-owner',
        password: _ownerPassword,
      );
      expect(identical(changes.last, first), isTrue);

      final member = await identity.authenticateLocalUser(
        username: 'Local.Member',
        password: _memberPassword,
      );
      expect(identical(changes.last, member), isTrue);

      identity.signOutLocalOwner();
      expect(changes.last, isNull);

      await identity.authenticateLocalOwner(
        username: 'workspace-owner',
        password: _ownerPassword,
      );
      now = now.add(const Duration(minutes: 30));
      expect(identity.authenticatedLocalSession, isNull);
      expect(changes.last, isNull);
      identity.removeAuthenticatedSessionListener(listener);
    },
  );

  test(
    'absolute expiry wins despite activity and clock reversal expires',
    () async {
      await identity.authenticateLocalOwner(
        username: 'workspace-owner',
        password: _ownerPassword,
      );
      for (var interval = 0; interval < 24; interval++) {
        now = now.add(const Duration(minutes: 29));
        expect(identity.authenticatedLocalSession, isNotNull);
      }
      now = now.add(const Duration(minutes: 24));
      expect(identity.authenticatedLocalSession, isNull);

      final reauthenticated = await identity.authenticateLocalOwner(
        username: 'workspace-owner',
        password: _ownerPassword,
      );
      expect(reauthenticated, isNotNull);
      now = now.subtract(const Duration(seconds: 1));
      expect(identity.authenticatedLocalSession, isNull);
    },
  );

  test('session state is lost when its repository is reopened', () async {
    await identity.authenticateLocalOwner(
      username: 'workspace-owner',
      password: _ownerPassword,
    );
    await transactions.close();

    database = await databaseFactoryFfiNoIsolate.openDatabase(
      databasePath,
      options: OpenDatabaseOptions(singleInstance: false),
    );
    transactions = LocalStoreTransactionCoordinator(database, databasePath);
    testTransactions = _TestTransactions(transactions);
    identity = newIdentity();

    expect(identity.authenticatedLocalSession, isNull);
    expect(
      (await identity.authenticateLocalOwner(
        username: 'workspace-owner',
        password: _ownerPassword,
      ))?.userId,
      _ownerId,
    );
  });

  test('locking invalidates the session token immediately', () async {
    final session = await identity.authenticateLocalOwner(
      username: 'workspace-owner',
      password: _ownerPassword,
    );
    expect(session, isNotNull);

    identity.lockLocalSession();

    expect(identity.authenticatedLocalSession, isNull);
  });
}

Future<void> _createIdentitySchema(Database database) async {
  await database.execute('''
    CREATE TABLE local_workspace (
      singleton INTEGER PRIMARY KEY,
      workspace_id TEXT NOT NULL UNIQUE,
      display_name TEXT NOT NULL,
      owner_user_id TEXT NOT NULL,
      created_at_utc TEXT NOT NULL
    )
  ''');
  await database.execute('''
    CREATE TABLE local_users (
      user_id TEXT PRIMARY KEY,
      workspace_id TEXT NOT NULL,
      username TEXT NOT NULL,
      username_key TEXT NOT NULL UNIQUE,
      display_name TEXT NOT NULL,
      password_verifier TEXT NOT NULL,
      state TEXT NOT NULL,
      created_at_utc TEXT NOT NULL,
      updated_at_utc TEXT NOT NULL,
      UNIQUE (workspace_id, user_id)
    )
  ''');
  await database.execute('''
    CREATE TABLE local_auth_attempts (
      workspace_id TEXT PRIMARY KEY NOT NULL,
      failure_count INTEGER NOT NULL CHECK (failure_count >= 0),
      locked_until_utc TEXT,
      updated_at_utc TEXT NOT NULL,
      FOREIGN KEY (workspace_id) REFERENCES local_workspace(workspace_id)
        ON DELETE CASCADE
    )
  ''');
  await database.execute('''
    CREATE TABLE local_owner_recovery (
      workspace_id TEXT PRIMARY KEY NOT NULL,
      owner_user_id TEXT NOT NULL,
      recovery_verifier TEXT NOT NULL,
      updated_at_utc TEXT NOT NULL,
      FOREIGN KEY (workspace_id, owner_user_id)
        REFERENCES local_users(workspace_id, user_id) ON DELETE CASCADE
    )
  ''');
  await database.execute('''
    CREATE TABLE local_roles (
      role_id TEXT PRIMARY KEY,
      workspace_id TEXT NOT NULL,
      name TEXT NOT NULL,
      name_key TEXT NOT NULL,
      role_kind TEXT NOT NULL,
      is_reserved INTEGER NOT NULL,
      created_at_utc TEXT NOT NULL,
      updated_at_utc TEXT NOT NULL,
      UNIQUE (workspace_id, role_id)
    )
  ''');
  await database.execute('''
    CREATE TABLE local_role_assignments (
      workspace_id TEXT NOT NULL,
      user_id TEXT NOT NULL,
      role_id TEXT NOT NULL,
      assigned_at_utc TEXT NOT NULL,
      PRIMARY KEY (workspace_id, user_id, role_id)
    )
  ''');
  await database.execute('''
    CREATE TABLE local_role_permissions (
      workspace_id TEXT NOT NULL,
      role_id TEXT NOT NULL,
      permission_key TEXT NOT NULL,
      effect TEXT NOT NULL CHECK (effect IN ('ALLOW', 'DENY')),
      created_at_utc TEXT NOT NULL,
      updated_at_utc TEXT NOT NULL,
      PRIMARY KEY (workspace_id, role_id, permission_key),
      FOREIGN KEY (workspace_id, role_id)
        REFERENCES local_roles(workspace_id, role_id) ON DELETE CASCADE
    )
  ''');
}

Future<void> _insertUser(
  Database database, {
  required String userId,
  required String username,
  required String displayName,
  required String passwordVerifier,
}) async {
  final now = DateTime.utc(2026, 12, 1).toIso8601String();
  await database.insert('local_users', {
    'user_id': userId,
    'workspace_id': _workspaceId,
    'username': username,
    'username_key': username.toLowerCase(),
    'display_name': displayName,
    'password_verifier': passwordVerifier,
    'state': 'ACTIVE',
    'created_at_utc': now,
    'updated_at_utc': now,
  });
}

Future<Map<String, Object?>> _userRow(Database database, String userId) async =>
    (await database.query(
      'local_users',
      where: 'user_id = ?',
      whereArgs: [userId],
      limit: 1,
    )).single;

class _TestTransactions implements LocalStoreTransactionBoundary {
  _TestTransactions(this._delegate);

  final LocalStoreTransactionBoundary _delegate;
  Completer<void>? _blocked;
  Completer<void>? _release;
  int _executorCallsToSkip = 0;

  Future<void> get executorCallBlocked => _blocked!.future;

  void blockNextExecutorCall({int afterCalls = 0}) {
    _blocked = Completer<void>();
    _release = Completer<void>();
    _executorCallsToSkip = afterCalls;
  }

  void releaseBlockedExecutorCall() => _release!.complete();

  @override
  void ensureOpen() => _delegate.ensureOpen();

  @override
  Future<T> withDatabaseExecutor<T>(
    Future<T> Function(DatabaseExecutor executor) action,
  ) async {
    final blocked = _blocked;
    if (blocked != null && _executorCallsToSkip > 0) {
      _executorCallsToSkip--;
      return _delegate.withDatabaseExecutor(action);
    }
    if (blocked != null) {
      _blocked = null;
      blocked.complete();
      await _release!.future;
      _release = null;
    }
    return _delegate.withDatabaseExecutor(action);
  }

  @override
  Future<T> runReadTransaction<T>(
    Future<T> Function(Transaction transaction) action,
  ) => _delegate.runReadTransaction(action);

  @override
  Future<T> runRetryingWrite<T>(
    Future<T> Function(Transaction transaction) action,
  ) => _delegate.runRetryingWrite(action);

  @override
  Future<T> withWriteQueue<T>(
    String databaseKey,
    Future<T> Function() action,
  ) => _delegate.withWriteQueue(databaseKey, action);

  @override
  String get databasePath => _delegate.databasePath;

  @override
  String get writeQueueKey => _delegate.writeQueueKey;

  @override
  Future<void> close() => _delegate.close();
}
