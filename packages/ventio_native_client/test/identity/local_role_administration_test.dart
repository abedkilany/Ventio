import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';

const _password = 'Local-owner-password-2026!';

void main() {
  late Directory temporary;
  late String databasePath;
  late LocalExtensionStore store;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    temporary = await Directory.systemTemp.createTemp('ventio_s038_roles_');
    databasePath =
        '${temporary.path}${Platform.pathSeparator}workspace.sqlite3';
    store = await _openStore(databasePath);
  });

  tearDown(() async {
    await store.close();
    await temporary.delete(recursive: true);
  });

  test('v27 seeds owner and least-privilege member roles', () async {
    final owner = await _createOwner(store);
    final member = await store.createLocalUser(
      username: 'role-member',
      displayName: 'Role Member',
      password: _password,
    );
    final roles = await store.listLocalRoles();
    final ownerRole = roles.singleWhere((role) => role.name == 'owner');
    final memberRole = roles.singleWhere((role) => role.name == 'member');

    expect(ownerRole.isReserved, isTrue);
    expect(ownerRole.grants, isEmpty);
    expect(owner.roles, contains('owner'));
    expect(memberRole.isDefaultMemberRole, isTrue);
    expect(memberRole.grants, isEmpty);
    expect(memberRole.denies, isEmpty);
    expect(member.roles, contains('member'));
    expect(
      (await store.resolveLocalUserPermissions(userId: owner.userId)).isOwner,
      isTrue,
    );
    expect(
      (await store.resolveLocalUserPermissions(
        userId: member.userId,
      )).allows('platform.records.read'),
      isFalse,
    );
  });

  test(
    'v26 migration assigns every existing user and preserves identity data',
    () async {
      final owner = await _createOwner(store);
      final member = await store.createLocalUser(
        username: 'migrated-member',
        displayName: 'Migrated Member',
        password: _password,
      );
      final before = await store.listLocalUsers();
      await store.close();
      await _installV26Schema(databasePath);

      store = await _openStore(databasePath);
      await store.authenticateLocalOwner(
        username: 'workspace-owner',
        password: _password,
      );
      expect(await _readUserVersion(databasePath), 28);
      final after = await store.listLocalUsers();
      expect(
        after.map((user) => user.userId),
        before.map((user) => user.userId),
      );
      expect(
        after.map((user) => user.createdAtUtc),
        before.map((user) => user.createdAtUtc),
      );
      expect(
        after.singleWhere((user) => user.userId == owner.userId).roles,
        contains('owner'),
      );
      expect(
        after.singleWhere((user) => user.userId == member.userId).roles,
        contains('member'),
      );
      expect(
        await store.authenticateLocalOwner(
          username: 'migrated-member',
          password: _password,
        ),
        isNull,
      );
    },
    // Real credential verification and database reopen exceeded 30s on Windows.
    timeout: const Timeout(Duration(seconds: 90)),
  );

  test(
    'multiple role resolution unions grants and deny overrides allow',
    () async {
      final member = await _createMember(store);
      final reader = await store.createLocalRole(name: ' Reader ');
      final restricted = await store.createLocalRole(name: 'Restricted');
      await store.assignLocalRole(userId: member.userId, roleId: reader.roleId);
      await store.assignLocalRole(
        userId: member.userId,
        roleId: restricted.roleId,
      );
      await store.setLocalRolePermission(
        roleId: reader.roleId,
        permission: 'platform.records.read',
        effect: LocalPermissionEffect.allow,
      );
      await store.setLocalRolePermission(
        roleId: restricted.roleId,
        permission: 'platform.records.read',
        effect: LocalPermissionEffect.deny,
      );
      await store.setLocalRolePermission(
        roleId: reader.roleId,
        permission: 'platform.extensions.read',
        effect: LocalPermissionEffect.allow,
      );

      final resolved = await store.resolveLocalUserPermissions(
        userId: member.userId,
      );
      expect(
        resolved.grants,
        containsAll(['platform.records.read', 'platform.extensions.read']),
      );
      expect(resolved.denies, contains('platform.records.read'));
      expect(resolved.allows('platform.extensions.read'), isTrue);
      expect(resolved.allows('platform.records.read'), isFalse);
      expect(resolved.allows('platform.records.export'), isFalse);
      expect(resolved.allows('missing.permission'), isFalse);

      await store.close();
      store = await _openStore(databasePath);
      await store.authenticateLocalOwner(
        username: 'workspace-owner',
        password: _password,
      );
      final reopened = await store.resolveLocalUserPermissions(
        userId: member.userId,
      );
      expect(reopened.allows('platform.extensions.read'), isTrue);
      expect(reopened.allows('platform.records.read'), isFalse);
      expect(
        (await store.listLocalUsers())
            .singleWhere((user) => user.userId == member.userId)
            .roles,
        containsAll(['member', 'Reader', 'Restricted']),
      );
    },
    // Real credential verification and database reopen exceeded 30s on Windows.
    timeout: const Timeout(Duration(seconds: 90)),
  );

  test(
    'role names normalize, assigned roles are protected, owner role is immutable',
    () async {
      final member = await _createMember(store);
      final role = await store.createLocalRole(name: 'Finance');
      await store.assignLocalRole(userId: member.userId, roleId: role.roleId);
      await store.setLocalRolePermission(
        roleId: role.roleId,
        permission: 'platform.extensions.manage',
        effect: LocalPermissionEffect.allow,
      );
      await store.removeLocalRolePermission(
        roleId: role.roleId,
        permission: 'platform.extensions.manage',
      );
      final renamed = await store.renameLocalRole(
        roleId: role.roleId,
        name: 'Finance Team',
      );
      expect(renamed.roleId, role.roleId);
      expect(renamed.name, 'Finance Team');
      await expectLater(
        store.createLocalRole(name: ' finance team '),
        throwsA(isA<StateError>()),
      );
      await expectLater(
        store.deleteLocalRole(roleId: role.roleId),
        throwsA(isA<StateError>()),
      );

      final ownerRole = (await store.listLocalRoles()).singleWhere(
        (candidate) => candidate.name == 'owner',
      );
      await expectLater(
        store.renameLocalRole(roleId: ownerRole.roleId, name: 'root'),
        throwsA(isA<StateError>()),
      );
      await expectLater(
        store.deleteLocalRole(roleId: ownerRole.roleId),
        throwsA(isA<StateError>()),
      );
      await expectLater(
        store.setLocalRolePermission(
          roleId: ownerRole.roleId,
          permission: 'platform.records.read',
          effect: LocalPermissionEffect.deny,
        ),
        throwsA(isA<StateError>()),
      );
      final owner = (await store.listLocalUsers()).singleWhere(
        (u) => u.role == 'OWNER',
      );
      await expectLater(
        store.revokeLocalRole(userId: owner.userId, roleId: ownerRole.roleId),
        throwsA(isA<StateError>()),
      );
      await expectLater(
        store.assignLocalRole(userId: owner.userId, roleId: role.roleId),
        throwsA(isA<StateError>()),
      );

      await store.revokeLocalRole(userId: member.userId, roleId: role.roleId);
      await store.deleteLocalRole(roleId: role.roleId);
      expect(
        (await store.listLocalRoles()).any((r) => r.roleId == role.roleId),
        isFalse,
      );
    },
  );

  test(
    'Wave01 security member cannot assign a grant bearing role to self',
    () async {
      final member = await _createMember(store);
      final role = await store.createLocalRole(name: 'Privileged Role');
      const permission = 'platform.extensions.manage';
      await store.setLocalRolePermission(
        roleId: role.roleId,
        permission: permission,
        effect: LocalPermissionEffect.allow,
      );
      final before = await store.resolveLocalUserPermissions(
        userId: member.userId,
      );
      expect(before.allows(permission), isFalse);

      store.signOutLocalOwner();
      expect(
        await store.internalAuthenticateLocalUser(
          username: 'role-member',
          password: _password,
        ),
        isNotNull,
      );
      await expectLater(
        store.assignLocalRole(userId: member.userId, roleId: role.roleId),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'LOCAL_OWNER_REQUIRED',
          ),
        ),
      );
      store.signOutLocalOwner();
      expect(
        await store.authenticateLocalOwner(
          username: 'workspace-owner',
          password: _password,
        ),
        isNotNull,
      );
      final after = await store.resolveLocalUserPermissions(
        userId: member.userId,
      );
      expect(after.allows(permission), isFalse);
      expect(
        (await store.listLocalUsers())
            .singleWhere((user) => user.userId == member.userId)
            .roles,
        isNot(contains('Privileged Role')),
      );

      // Positive control: the same assignment works for the real owner.
      await store.assignLocalRole(userId: member.userId, roleId: role.roleId);
      expect(
        (await store.resolveLocalUserPermissions(
          userId: member.userId,
        )).allows(permission),
        isTrue,
      );
    },
    timeout: const Timeout(Duration(seconds: 120)),
  );

  test(
    'role administration requires the authenticated owner session',
    () async {
      await _createMember(store);
      store.signOutLocalOwner();
      await expectLater(
        store.listLocalRoles(),
        throwsA(isA<ExtensionStoreException>()),
      );
      await expectLater(
        store.createLocalRole(name: 'No owner'),
        throwsA(isA<ExtensionStoreException>()),
      );
    },
  );

  test(
    'permission resolution requires the authenticated owner session',
    () async {
      final member = await _createMember(store);
      store.signOutLocalOwner();

      await expectLater(
        store.resolveLocalUserPermissions(userId: member.userId),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'LOCAL_AUTH_REQUIRED',
          ),
        ),
      );
    },
  );
}

Future<LocalUserSummary> _createOwner(LocalExtensionStore store) async {
  final session = await store.createLocalWorkspace(
    workspaceName: 'Role workspace',
    ownerDisplayName: 'Workspace Owner',
    username: 'workspace-owner',
    password: _password,
  );
  return (await store.listLocalUsers()).singleWhere(
    (user) => user.userId == session.userId,
  );
}

Future<LocalUserSummary> _createMember(LocalExtensionStore store) async {
  final owner = await _createOwner(store);
  expect(owner.role, 'OWNER');
  return store.createLocalUser(
    username: 'role-member',
    displayName: 'Role Member',
    password: _password,
  );
}

Future<LocalExtensionStore> _openStore(String path) => LocalExtensionStore.open(
  factory: databaseFactoryFfiNoIsolate,
  path: path,
  enforceLocalIdentity: true,
);

Future<void> _installV26Schema(String path) async {
  final database = await databaseFactoryFfiNoIsolate.openDatabase(
    path,
    options: OpenDatabaseOptions(singleInstance: false),
  );
  try {
    await database.execute('PRAGMA foreign_keys = OFF');
    await database.transaction((transaction) async {
      await transaction.execute('DROP TABLE local_role_permissions');
      await transaction.execute('DROP TABLE local_role_assignments');
      await transaction.execute('DROP TABLE local_roles');
      await transaction.execute('''
        CREATE TABLE local_users_v26 (
          user_id TEXT PRIMARY KEY NOT NULL,
          workspace_id TEXT NOT NULL,
          username TEXT NOT NULL,
          username_key TEXT NOT NULL UNIQUE,
          display_name TEXT NOT NULL,
          password_verifier TEXT NOT NULL,
          role TEXT NOT NULL CHECK (role IN ('OWNER', 'MEMBER')),
          state TEXT NOT NULL CHECK (state IN ('ACTIVE', 'DISABLED')),
          created_at_utc TEXT NOT NULL,
          updated_at_utc TEXT NOT NULL,
          FOREIGN KEY (workspace_id) REFERENCES local_workspace(workspace_id)
            ON DELETE CASCADE
        )
      ''');
      await transaction.execute('''
        INSERT INTO local_users_v26
        SELECT u.user_id, u.workspace_id, u.username, u.username_key,
          u.display_name, u.password_verifier,
          CASE WHEN u.user_id = w.owner_user_id THEN 'OWNER' ELSE 'MEMBER' END,
          u.state, u.created_at_utc, u.updated_at_utc
        FROM local_users u CROSS JOIN local_workspace w
        WHERE w.singleton = 1
      ''');
      await transaction.execute('DROP TABLE local_users');
      await transaction.execute(
        'ALTER TABLE local_users_v26 RENAME TO local_users',
      );
      await transaction.execute('PRAGMA user_version = 26');
    });
  } finally {
    await database.close();
  }
}

Future<int> _readUserVersion(String path) async {
  final database = await databaseFactoryFfiNoIsolate.openDatabase(
    path,
    options: OpenDatabaseOptions(singleInstance: false),
  );
  try {
    return (await database.rawQuery(
          'PRAGMA user_version',
        )).single['user_version']!
        as int;
  } finally {
    await database.close();
  }
}
