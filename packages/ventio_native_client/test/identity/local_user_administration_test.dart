import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';

const _ownerPassword = 'Local-owner-password-2026!';
const _memberPassword = 'Local-member-password-2026!';

void main() {
  late Directory temporary;
  late String databasePath;
  late LocalExtensionStore store;
  late DateTime clockNow;

  DateTime nextTime() => clockNow = clockNow.add(const Duration(seconds: 1));

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    temporary = await Directory.systemTemp.createTemp('ventio_s037_users_');
    databasePath =
        '${temporary.path}${Platform.pathSeparator}workspace.sqlite3';
    clockNow = DateTime.utc(2026, 12, 1);
    store = await _openStore(databasePath, clock: nextTime);
  });

  tearDown(() async {
    await store.close();
    await temporary.delete(recursive: true);
  });

  test(
    'owner identity survives reopen and blocks a second workspace',
    () async {
      final ownerSession = await _createOwner(store);
      final before = (await store.listLocalUsers()).single;
      expect(before.userId, ownerSession.userId);
      expect(before.role, 'OWNER');
      expect(before.state, 'ACTIVE');

      await store.close();
      store = await _openStore(databasePath, clock: nextTime);
      final workspace = await store.getLocalWorkspaceInfo();
      expect(workspace?.ownerUserId, before.userId);
      expect(workspace?.ownerUsername, 'workspace-owner');
      expect(
        await store.authenticateLocalOwner(
          username: 'WORKSPACE-OWNER',
          password: _ownerPassword,
        ),
        isNotNull,
      );
      expect((await store.listLocalUsers()).single.userId, before.userId);

      await expectLater(
        store.createLocalWorkspace(
          workspaceName: 'Second workspace',
          ownerDisplayName: 'Second owner',
          username: 'second-owner',
          password: _ownerPassword,
        ),
        throwsA(isA<StateError>()),
      );
      expect((await store.getLocalWorkspaceInfo())?.ownerUserId, before.userId);
    },
  );

  test(
    'owner can add, disable and reopen a member without enabling sign-in',
    () async {
      await _createOwner(store);
      final member = await store.createLocalUser(
        username: 'Local.Member',
        displayName: 'Local Member',
        password: _memberPassword,
      );
      expect(member.role, 'MEMBER');
      expect(member.isEnabled, isTrue);
      expect(member.userId, isNotEmpty);

      await expectLater(
        store.createLocalUser(
          username: ' local.member ',
          displayName: 'Duplicate Member',
          password: _memberPassword,
        ),
        throwsA(isA<StateError>()),
      );

      final disabled = await store.setLocalUserEnabled(
        userId: member.userId,
        enabled: false,
      );
      expect(disabled.state, 'DISABLED');
      expect(disabled.updatedAtUtc.isAfter(member.updatedAtUtc), isTrue);
      expect(
        await store.authenticateLocalOwner(
          username: 'Local.Member',
          password: _memberPassword,
        ),
        isNull,
      );
      final reenabled = await store.setLocalUserEnabled(
        userId: member.userId,
        enabled: true,
      );
      expect(reenabled.state, 'ACTIVE');
      final disabledAgain = await store.setLocalUserEnabled(
        userId: member.userId,
        enabled: false,
      );
      expect(disabledAgain.state, 'DISABLED');

      await store.close();
      store = await _openStore(databasePath, clock: nextTime);
      expect(
        await store.authenticateLocalOwner(
          username: 'workspace-owner',
          password: _ownerPassword,
        ),
        isNotNull,
      );
      final reopened = await store.listLocalUsers();
      expect(reopened.map((user) => user.userId), contains(member.userId));
      expect(
        reopened.singleWhere((user) => user.userId == member.userId).state,
        'DISABLED',
      );
      expect(
        await store.authenticateLocalOwner(
          username: 'Local.Member',
          password: _memberPassword,
        ),
        isNull,
      );
    },
    // Real credential verification and database reopen exceeded 30s on Windows.
    timeout: const Timeout(Duration(seconds: 90)),
  );

  test(
    'user administration requires an active owner and preserves owner floor',
    () async {
      final owner = await _createOwner(store);
      final member = await store.createLocalUser(
        username: 'member-one',
        displayName: 'Member One',
        password: _memberPassword,
      );

      await expectLater(
        store.setLocalUserEnabled(userId: owner.userId, enabled: false),
        throwsA(isA<StateError>()),
      );
      expect(
        (await store.listLocalUsers())
            .singleWhere((user) => user.userId == owner.userId)
            .state,
        'ACTIVE',
      );
      expect(
        (await store.listLocalUsers())
            .singleWhere((user) => user.userId == member.userId)
            .isEnabled,
        isTrue,
      );

      store.signOutLocalOwner();
      await expectLater(
        store.listLocalUsers(),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'LOCAL_AUTH_REQUIRED',
          ),
        ),
      );
      await expectLater(
        store.createLocalUser(
          username: 'member-two',
          displayName: 'Member Two',
          password: _memberPassword,
        ),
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

  test(
    'v25 upgrade preserves owner credentials and unrelated Host data',
    () async {
      await _createOwner(store);
      await store.close();
      final originalOwner = await _readOwnerRow(databasePath);
      await _installV25Schema(databasePath);

      store = await _openStore(databasePath, clock: nextTime);
      final upgradedOwner = await _readOwnerRow(databasePath);
      expect(upgradedOwner, originalOwner);
      expect((await _readUserVersion(databasePath)), 28);
      expect(await _readHostFixture(databasePath), 'Synthetic Branch');
      expect(
        (await store.getLocalWorkspaceInfo())?.ownerUserId,
        originalOwner['user_id'],
      );
      expect(
        await store.authenticateLocalOwner(
          username: 'workspace-owner',
          password: _ownerPassword,
        ),
        isNotNull,
      );
      expect((await store.listLocalUsers()).single.role, 'OWNER');
    },
  );

  test('failed v25 migration rolls back before a successful retry', () async {
    await _createOwner(store);
    await store.close();
    final originalOwner = await _readOwnerRow(databasePath);
    await _installV25Schema(databasePath);
    final database = await databaseFactoryFfiNoIsolate.openDatabase(
      databasePath,
      options: OpenDatabaseOptions(singleInstance: false),
    );
    await database.execute(
      'CREATE TABLE local_users_migration_v26 (collision INTEGER)',
    );
    await database.close();

    await expectLater(
      _openStore(databasePath),
      throwsA(isA<DatabaseException>()),
    );
    expect(await _readUserVersion(databasePath), 25);
    expect(await _readOwnerRow(databasePath), originalOwner);
    expect(await _readHostFixture(databasePath), 'Synthetic Branch');

    final recoveryDatabase = await databaseFactoryFfiNoIsolate.openDatabase(
      databasePath,
      options: OpenDatabaseOptions(singleInstance: false),
    );
    await recoveryDatabase.execute('DROP TABLE local_users_migration_v26');
    await recoveryDatabase.close();
    store = await _openStore(databasePath, clock: nextTime);
    expect(await _readUserVersion(databasePath), 28);
    expect(await _readOwnerRow(databasePath), originalOwner);
    expect(
      (await store.getLocalWorkspaceInfo())?.ownerUserId,
      originalOwner['user_id'],
    );
  });
}

Future<LocalExtensionStore> _openStore(
  String path, {
  DateTime Function()? clock,
}) => LocalExtensionStore.open(
  factory: databaseFactoryFfiNoIsolate,
  path: path,
  clock: clock,
  enforceLocalIdentity: true,
);

Future<LocalWorkspaceSession> _createOwner(LocalExtensionStore store) =>
    store.createLocalWorkspace(
      workspaceName: 'S037 local workspace',
      ownerDisplayName: 'Workspace Owner',
      username: 'workspace-owner',
      password: _ownerPassword,
    );

Future<Map<String, Object?>> _readOwnerRow(String path) async {
  final database = await databaseFactoryFfiNoIsolate.openDatabase(
    path,
    options: OpenDatabaseOptions(singleInstance: false),
  );
  try {
    return (await database.rawQuery('''
      SELECT u.user_id, u.workspace_id, u.username, u.username_key,
        u.display_name, u.password_verifier, u.state,
        u.created_at_utc, u.updated_at_utc, w.owner_user_id
      FROM local_users u JOIN local_workspace w ON w.owner_user_id = u.user_id
      WHERE w.singleton = 1
    ''')).single;
  } finally {
    await database.close();
  }
}

Future<void> _installV25Schema(String path) async {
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
        CREATE TABLE local_users_v25 (
          user_id TEXT PRIMARY KEY NOT NULL,
          workspace_id TEXT NOT NULL,
          username TEXT NOT NULL,
          username_key TEXT NOT NULL UNIQUE,
          display_name TEXT NOT NULL,
          password_verifier TEXT NOT NULL,
          role TEXT NOT NULL CHECK (role = 'OWNER'),
          state TEXT NOT NULL CHECK (state IN ('ACTIVE', 'DISABLED')),
          created_at_utc TEXT NOT NULL,
          updated_at_utc TEXT NOT NULL,
          FOREIGN KEY (workspace_id) REFERENCES local_workspace(workspace_id)
            ON DELETE CASCADE
        )
      ''');
      await transaction.execute('''
        INSERT INTO local_users_v25
        SELECT user_id, workspace_id, username, username_key, display_name,
          password_verifier, 'OWNER', state, created_at_utc, updated_at_utc
        FROM local_users
      ''');
      await transaction.execute('DROP TABLE local_users');
      await transaction.execute(
        'ALTER TABLE local_users_v25 RENAME TO local_users',
      );
      await transaction.insert('local_host_setup_draft', {
        'singleton': 1,
        'requester_sid': 'S-1-5-21-S037',
        'tenant_id': 'synthetic-tenant',
        'company_id': 'synthetic-company',
        'branch_id': 'synthetic-branch',
        'organization_name': 'Synthetic Organization',
        'company_name': 'Synthetic Company',
        'branch_name': 'Synthetic Branch',
        'created_at_utc': '2026-12-01T00:00:00.000Z',
      });
      await transaction.execute('PRAGMA user_version = 25');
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

Future<String?> _readHostFixture(String path) async {
  final database = await databaseFactoryFfiNoIsolate.openDatabase(
    path,
    options: OpenDatabaseOptions(singleInstance: false),
  );
  try {
    final exists = await database.rawQuery('''
      SELECT name FROM sqlite_master
      WHERE type = 'table' AND name = 'local_host_setup_draft'
    ''');
    if (exists.isEmpty) return null;
    final rows = await database.query(
      'local_host_setup_draft',
      columns: const ['branch_name'],
    );
    return rows.single['branch_name'] as String;
  } finally {
    await database.close();
  }
}
