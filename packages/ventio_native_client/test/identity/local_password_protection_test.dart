import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/diagnostics/local_diagnostics.dart';
import 'package:ventio_native_client/src/platform/workspaces/local_workspace_service.dart';
import 'package:ventio_native_client/src/platform/attachments/local_record_attachment_service.dart';
import 'package:ventio_native_client/src/platform/backup/local_workspace_backup_service.dart';
import 'package:ventio_native_client/src/platform/backup/local_workspace_restore_service.dart';

const _ownerPassword = 'Local-owner-password-2026!';
const _replacementPassword = 'Replacement-owner-password-2026!';
const _finalPassword = 'Final-owner-password-2026!';

void main() {
  late Directory temporary;
  late String databasePath;
  late LocalExtensionStore store;
  late DateTime now;
  final openStores = <LocalExtensionStore>[];

  Future<LocalExtensionStore> openStore() async {
    final opened = await LocalExtensionStore.open(
      factory: databaseFactoryFfiNoIsolate,
      path: databasePath,
      clock: () => now,
      enforceLocalIdentity: true,
      singleInstance: false,
    );
    openStores.add(opened);
    return opened;
  }

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    temporary = await Directory.systemTemp.createTemp('ventio_s040_password_');
    databasePath =
        '${temporary.path}${Platform.pathSeparator}workspace.sqlite3';
    now = DateTime.utc(2026, 12, 1);
    openStores.clear();
    store = await openStore();
  });

  tearDown(() async {
    for (final opened in openStores) {
      await opened.close();
    }
    await temporary.delete(recursive: true);
  });

  test('BETA-020 policy persists and governs future credentials', () async {
    await store.createLocalWorkspaceWithRecovery(
      workspaceName: 'Beta policy workspace',
      ownerDisplayName: 'Workspace Owner',
      username: 'workspace-owner',
      password: _ownerPassword,
    );
    final defaults = await store.readLocalPasswordPolicy();
    expect(defaults.minimumLength, 15);
    final relaxed = await store.updateLocalPasswordPolicy(
      expectedRevision: defaults.revision,
      minimumLength: 1,
      requireUppercase: false,
      requireLowercase: false,
      requireNumber: false,
      requireSpecialCharacter: false,
    );
    expect(relaxed.accepts('x'), isTrue);
    await store.createLocalUser(
      username: 'beta.member',
      displayName: 'Beta member',
      password: 'x',
    );
    final strict = await store.updateLocalPasswordPolicy(
      expectedRevision: relaxed.revision,
      minimumLength: 20,
      requireUppercase: true,
      requireLowercase: true,
      requireNumber: true,
      requireSpecialCharacter: true,
    );
    expect(strict.accepts('lowercase-only-password'), isFalse);
    expect(strict.accepts('Valid-Password-2026!'), isTrue);
    await expectLater(
      store.createLocalUser(
        username: 'beta.rejected',
        displayName: 'Rejected member',
        password: 'x',
      ),
      throwsA(isA<ArgumentError>()),
    );
    await expectLater(
      store.updateLocalPasswordPolicy(
        expectedRevision: relaxed.revision,
        minimumLength: 1,
        requireUppercase: false,
        requireLowercase: false,
        requireNumber: false,
        requireSpecialCharacter: false,
      ),
      throwsA(
        isA<ExtensionStoreException>().having(
          (error) => error.code,
          'code',
          'PASSWORD_POLICY_REVISION_CONFLICT',
        ),
      ),
    );
    final reopened = await openStore();
    expect(
      await reopened.authenticateLocalOwner(
        username: 'workspace-owner',
        password: _ownerPassword,
      ),
      isNotNull,
    );
    final persisted = await reopened.readLocalPasswordPolicy();
    expect(persisted.minimumLength, 20);
    expect(persisted.revision, strict.revision);
    expect(
      persisted.requireUppercase &&
          persisted.requireLowercase &&
          persisted.requireNumber &&
          persisted.requireSpecialCharacter,
      isTrue,
    );
    expect(
      (await reopened.listLocalUsers()).any(
        (user) => user.username.toLowerCase() == 'beta.member',
      ),
      isTrue,
    );
  });

  test(
    'setup stores only verifiers and returns 256-bit recovery material once',
    () async {
      final firstVerifier = await AccountPassword.hash(_ownerPassword);
      final secondVerifier = await AccountPassword.hash(_ownerPassword);
      expect(firstVerifier, isNot(secondVerifier));
      expect(
        await AccountPassword.verify(_ownerPassword, firstVerifier),
        isTrue,
      );
      expect(
        await AccountPassword.verify(_ownerPassword, secondVerifier),
        isTrue,
      );
      expect(
        await AccountPassword.verify(_replacementPassword, firstVerifier),
        isFalse,
      );
      expect(
        await AccountPassword.verify(_ownerPassword, 'sha256:weak'),
        isFalse,
      );

      final setup = await store.createLocalWorkspaceWithRecovery(
        workspaceName: 'Password test workspace',
        ownerDisplayName: 'Workspace Owner',
        username: 'workspace-owner',
        password: _ownerPassword,
      );
      final code = setup.ownerRecoveryCode;
      expect(code.length, 43);
      expect(setup.session.takeOwnerRecoveryCode(), code);
      expect(setup.session.takeOwnerRecoveryCode(), isNull);

      final database = await databaseFactoryFfiNoIsolate.openDatabase(
        databasePath,
        options: OpenDatabaseOptions(singleInstance: false),
      );
      try {
        final owner = (await database.query('local_users')).single;
        final recovery = (await database.query('local_owner_recovery')).single;
        expect(owner['password_verifier'], isNot(_ownerPassword));
        expect(recovery['recovery_verifier'], isNot(code));
        expect(owner['password_verifier'], startsWith('pbkdf2-sha256:600000:'));
        expect(
          recovery['recovery_verifier'],
          startsWith('pbkdf2-sha256:600000:'),
        );
        expect(await database.query('local_auth_attempts'), isEmpty);
        expect(await database.rawQuery('PRAGMA user_version'), [
          {'user_version': 28},
        ]);
      } finally {
        await database.close();
      }
    },
  );

  test('workspace backup excludes owner and recovery verifiers', () async {
    final setup = await store.createLocalWorkspaceWithRecovery(
      workspaceName: 'Password test workspace',
      ownerDisplayName: 'Workspace Owner',
      username: 'workspace-owner',
      password: _ownerPassword,
    );
    final code = setup.ownerRecoveryCode;
    final database = await databaseFactoryFfiNoIsolate.openDatabase(
      databasePath,
      options: OpenDatabaseOptions(singleInstance: false),
    );
    late String ownerVerifier;
    late String recoveryVerifier;
    try {
      ownerVerifier =
          (await database.query('local_users')).single['password_verifier']!
              as String;
      recoveryVerifier =
          (await database.query(
                'local_owner_recovery',
              )).single['recovery_verifier']!
              as String;
    } finally {
      await database.close();
    }

    const wrongPassword = 'Wave01-rejected-password-sentinel-2026!';
    final secrets = [
      _ownerPassword,
      _replacementPassword,
      wrongPassword,
      code,
      ownerVerifier,
      recoveryVerifier,
    ];
    final diagnosticsPath = p.join(temporary.path, 'diagnostics.sqlite3');
    final diagnostics = await LocalDiagnosticsStore.open(
      factory: databaseFactoryFfiNoIsolate,
      path: diagnosticsPath,
    );
    try {
      final service = LocalWorkspaceService(
        store,
        diagnosticEventSource: diagnostics,
      );
      await expectLater(
        service.changeOwnerPassword(
          currentPassword: wrongPassword,
          newPassword: _replacementPassword,
        ),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'LOCAL_CREDENTIAL_INVALID',
          ),
        ),
      );
      expect(
        (await diagnostics.recent()).single.code,
        'LOCAL_CREDENTIAL_INVALID',
      );
      final exported = await diagnostics.exportJson();
      expect(exported, contains('LOCAL_CREDENTIAL_INVALID'));
      for (final secret in secrets) {
        expect(exported.contains(secret), isFalse);
      }
    } finally {
      await diagnostics.close();
    }
    for (final suffix in ['', '-wal', '-shm']) {
      final file = File('$diagnosticsPath$suffix');
      if (await file.exists()) {
        final contents = String.fromCharCodes(await file.readAsBytes());
        for (final secret in secrets) {
          expect(contents.contains(secret), isFalse);
        }
      }
    }

    const moduleId = 'com.example.wave01_redaction';
    await store.createExtension(
      moduleId: moduleId,
      displayName: 'Wave01 Redaction',
      description: 'Synthetic export control',
    );
    await store.saveDocType({
      'name': 'Entry',
      'moduleId': moduleId,
      'schemaVersion': 1,
      'kind': 'operational',
      'label': 'Entry',
      'labelKey': 'extension.com_example_wave01_redaction.entry.label',
      'operations': ['read'],
      'permissions': {
        'read': 'extension.com_example_wave01_redaction.entry.read',
      },
      'fields': [
        {
          'name': 'title',
          'type': 'text',
          'required': true,
          'maxLength': 80,
          'label': 'Title',
          'labelKey': 'extension.com_example_wave01_redaction.entry.title',
        },
      ],
      'ui': {
        'listColumns': ['title'],
        'formFields': ['title'],
        'detailFields': ['title'],
      },
    });
    final exportedBundle = canonicalJson(
      (await store.exportBundle(moduleId)).toJson(),
    );
    expect(exportedBundle, contains(moduleId));
    for (final secret in secrets) {
      expect(exportedBundle.contains(secret), isFalse);
    }

    final attachmentRoot = Directory(p.join(temporary.path, 'attachments'));
    final backupRoot = await Directory.systemTemp.createTemp(
      'ventio_s040_backups_',
    );
    addTearDown(() => backupRoot.delete(recursive: true));
    await attachmentRoot.create();
    final attachments = await LocalRecordAttachmentService.open(
      records: store,
      factory: databaseFactoryFfiNoIsolate,
      root: attachmentRoot,
    );
    try {
      final backup =
          await LocalWorkspaceBackupService(
            factory: databaseFactoryFfiNoIsolate,
          ).create(
            records: store,
            attachments: attachments,
            destinationParent: backupRoot,
            clock: () => now,
          );
      final snapshot = File(
        p.join(backup.directory.path, 'data', 'ventio_extensions.sqlite3'),
      );
      await for (final entry in backup.directory.list(recursive: true)) {
        if (entry is File) {
          final contents = String.fromCharCodes(await entry.readAsBytes());
          for (final secret in secrets) {
            expect(contents.contains(secret), isFalse);
          }
        }
      }
      final snapshotText = String.fromCharCodes(await snapshot.readAsBytes());
      expect(snapshotText, isNot(contains(ownerVerifier)));
      expect(snapshotText, isNot(contains(recoveryVerifier)));
      expect(snapshotText, isNot(contains(code)));

      final snapshotDatabase = await databaseFactoryFfiNoIsolate.openDatabase(
        snapshot.path,
        options: OpenDatabaseOptions(singleInstance: false),
      );
      try {
        expect(
          await snapshotDatabase.rawQuery('PRAGMA foreign_key_check'),
          isEmpty,
        );
        expect(await snapshotDatabase.rawQuery('PRAGMA integrity_check'), [
          {'integrity_check': 'ok'},
        ]);
      } finally {
        await snapshotDatabase.close();
      }

      final restoreRoot = Directory(p.join(temporary.path, 'restore-target'));
      await restoreRoot.create();
      final restore = LocalWorkspaceRestoreService(
        factory: databaseFactoryFfiNoIsolate,
      );
      await restore.preflight(
        backup: backup.directory,
        supportDirectory: restoreRoot,
      );
      await restore.restore(
        backup: backup.directory,
        supportDirectory: restoreRoot,
      );
      final restoredPath = p.join(
        restoreRoot.path,
        'ventio_extensions.sqlite3',
      );
      final restored = await LocalExtensionStore.open(
        factory: databaseFactoryFfiNoIsolate,
        path: restoredPath,
        enforceLocalIdentity: true,
        singleInstance: false,
      );
      openStores.add(restored);
      expect(await restored.requiresLocalOwnerReauthentication(), isTrue);
      final ownerPointer = await _readOwnerPointer(restoredPath);
      final reconfigured = await restored.reconfigureRestoredLocalOwner(
        ownerDisplayName: 'Restored owner',
        username: 'restored-owner',
        password: _replacementPassword,
      );
      expect(reconfigured.userId, ownerPointer);
      expect(reconfigured.takeOwnerRecoveryCode(), isNotNull);
    } finally {
      await attachments.close();
    }
  });

  test(
    'upgraded workspace provisions one recovery code under concurrent sign-in sessions',
    () async {
      final initial = await store.createLocalWorkspaceWithRecovery(
        workspaceName: 'Upgraded workspace',
        ownerDisplayName: 'Workspace Owner',
        username: 'workspace-owner',
        password: _ownerPassword,
      );
      final workspaceId = initial.session.workspaceId;
      final ownerId = initial.session.userId;
      await store.close();
      openStores.remove(store);
      final legacyDb = await databaseFactoryFfiNoIsolate.openDatabase(
        databasePath,
        options: OpenDatabaseOptions(singleInstance: false),
      );
      try {
        await legacyDb.execute('DROP TABLE local_auth_attempts');
        await legacyDb.delete('local_owner_recovery');
        await legacyDb.execute('DROP TABLE local_owner_recovery');
        await legacyDb.execute('PRAGMA user_version = 27');
      } finally {
        await legacyDb.close();
      }
      store = await openStore();
      final upgradedDb = await databaseFactoryFfiNoIsolate.openDatabase(
        databasePath,
        options: OpenDatabaseOptions(singleInstance: false),
      );
      try {
        expect(await upgradedDb.rawQuery('PRAGMA user_version'), [
          {'user_version': 28},
        ]);
        final addedTables = await upgradedDb.rawQuery(
          '''
        SELECT name FROM sqlite_master
        WHERE type = 'table' AND name IN (?, ?)
        ORDER BY name
      ''',
          ['local_auth_attempts', 'local_owner_recovery'],
        );
        expect(addedTables.map((row) => row['name']), [
          'local_auth_attempts',
          'local_owner_recovery',
        ]);
      } finally {
        await upgradedDb.close();
      }
      expect(
        await store.authenticateLocalOwner(
          username: 'workspace-owner',
          password: _ownerPassword,
        ),
        isNotNull,
      );
      final otherStore = await openStore();
      expect(
        await otherStore.authenticateLocalOwner(
          username: 'workspace-owner',
          password: _ownerPassword,
        ),
        isNotNull,
      );

      final results = await Future.wait<String?>([
        store.provisionOwnerRecoveryCodeIfMissing(),
        otherStore.provisionOwnerRecoveryCodeIfMissing(),
      ]);
      final issuedCodes = results.whereType<String>().toList();
      expect(issuedCodes, hasLength(1));
      expect(results.where((code) => code == null), hasLength(1));
      final recoveryDb = await databaseFactoryFfiNoIsolate.openDatabase(
        databasePath,
        options: OpenDatabaseOptions(singleInstance: false),
      );
      try {
        final workspace = (await recoveryDb.query('local_workspace')).single;
        expect(workspace['workspace_id'], workspaceId);
        expect(workspace['owner_user_id'], ownerId);
        final recovery = (await recoveryDb.query(
          'local_owner_recovery',
        )).single;
        expect(recovery['recovery_verifier'], isNot(issuedCodes.single));
      } finally {
        await recoveryDb.close();
      }
      final recovered = await store.recoverLocalOwner(
        username: 'workspace-owner',
        recoveryCode: issuedCodes.single,
        newPassword: _replacementPassword,
      );
      expect(recovered, isNotNull);
      expect(
        await store.authenticateLocalOwner(
          username: 'workspace-owner',
          password: _replacementPassword,
        ),
        isNotNull,
      );
    },
    timeout: Timeout(const Duration(minutes: 2)),
  );

  test(
    'failed owner attempts share a workspace lockout that survives reopen',
    () async {
      await store.createLocalWorkspaceWithRecovery(
        workspaceName: 'Password test workspace',
        ownerDisplayName: 'Workspace Owner',
        username: 'workspace-owner',
        password: _ownerPassword,
      );
      for (var attempt = 0; attempt < 5; attempt++) {
        expect(
          await store.authenticateLocalOwner(
            username: attempt.isEven ? 'workspace-owner' : 'missing-owner',
            password: 'Wrong-owner-password-2026!',
          ),
          isNull,
        );
      }
      expect(
        await store.authenticateLocalOwner(
          username: 'workspace-owner',
          password: _ownerPassword,
        ),
        isNull,
      );

      await store.close();
      openStores.remove(store);
      store = await openStore();
      expect(
        await store.authenticateLocalOwner(
          username: 'workspace-owner',
          password: _ownerPassword,
        ),
        isNull,
      );
      now = now.add(const Duration(minutes: 16));
      expect(
        await store.authenticateLocalOwner(
          username: 'workspace-owner',
          password: _ownerPassword,
        ),
        isNotNull,
      );
    },
  );

  test(
    'password change verifies current secret and revokes open owner sessions',
    () async {
      final setup = await store.createLocalWorkspaceWithRecovery(
        workspaceName: 'Password test workspace',
        ownerDisplayName: 'Workspace Owner',
        username: 'workspace-owner',
        password: _ownerPassword,
      );
      final secondStore = await openStore();
      final otherSession = await secondStore.authenticateLocalOwner(
        username: 'workspace-owner',
        password: _ownerPassword,
      );
      expect(otherSession, isNotNull);

      await expectLater(
        store.changeAuthenticatedOwnerPassword(
          currentPassword: 'Wrong-owner-password-2026!',
          newPassword: _replacementPassword,
        ),
        throwsA(isA<ExtensionStoreException>()),
      );
      expect(identical(store.authenticatedLocalSession, setup.session), isTrue);
      await store.changeAuthenticatedOwnerPassword(
        currentPassword: _ownerPassword,
        newPassword: _replacementPassword,
      );
      expect(store.authenticatedLocalSession, isNull);
      expect(secondStore.authenticatedLocalSession, isNull);
      expect(
        await secondStore.authenticateLocalOwner(
          username: 'workspace-owner',
          password: _ownerPassword,
        ),
        isNull,
      );
      expect(
        await secondStore.authenticateLocalOwner(
          username: 'workspace-owner',
          password: _replacementPassword,
        ),
        isNotNull,
      );
    },
  );

  test(
    'owner recovery preserves workspace and rotates single-use material',
    () async {
      final setup = await store.createLocalWorkspaceWithRecovery(
        workspaceName: 'Password test workspace',
        ownerDisplayName: 'Workspace Owner',
        username: 'workspace-owner',
        password: _ownerPassword,
      );
      final originalWorkspace = await store.getLocalWorkspaceInfo();
      final otherStore = await openStore();
      expect(
        await otherStore.authenticateLocalOwner(
          username: 'workspace-owner',
          password: _ownerPassword,
        ),
        isNotNull,
      );

      final recovered = await store.recoverLocalOwner(
        username: 'workspace-owner',
        recoveryCode: setup.ownerRecoveryCode,
        newPassword: _replacementPassword,
      );
      expect(recovered, isNotNull);
      expect(recovered!.ownerRecoveryCode, isNot(setup.ownerRecoveryCode));
      expect(store.authenticatedLocalSession, isNull);
      expect(otherStore.authenticatedLocalSession, isNull);
      final recoveredWorkspace = await store.getLocalWorkspaceInfo();
      expect(recoveredWorkspace?.workspaceId, originalWorkspace?.workspaceId);
      expect(recoveredWorkspace?.ownerUserId, originalWorkspace?.ownerUserId);
      expect(
        recoveredWorkspace?.workspaceName,
        originalWorkspace?.workspaceName,
      );
      expect(
        await store.recoverLocalOwner(
          username: 'workspace-owner',
          recoveryCode: setup.ownerRecoveryCode,
          newPassword: _ownerPassword,
        ),
        isNull,
      );
      expect(
        await store.recoverLocalOwner(
          username: 'workspace-owner',
          recoveryCode: recovered.ownerRecoveryCode,
          newPassword: _finalPassword,
        ),
        isNotNull,
      );
      expect(
        await store.authenticateLocalOwner(
          username: 'workspace-owner',
          password: _finalPassword,
        ),
        isNotNull,
      );
      final database = await databaseFactoryFfiNoIsolate.openDatabase(
        databasePath,
        options: OpenDatabaseOptions(singleInstance: false),
      );
      try {
        final recovery = (await database.query('local_owner_recovery')).single;
        expect(recovery['recovery_verifier'], isNot(setup.ownerRecoveryCode));
        expect(
          recovery['recovery_verifier'],
          isNot(recovered.ownerRecoveryCode),
        );
      } finally {
        await database.close();
      }
    },
    timeout: Timeout(const Duration(minutes: 2)),
  );
}

Future<String> _readOwnerPointer(String path) async {
  final database = await databaseFactoryFfiNoIsolate.openDatabase(
    path,
    options: OpenDatabaseOptions(singleInstance: false),
  );
  try {
    return (await database.query(
          'local_workspace',
          columns: const ['owner_user_id'],
          limit: 1,
        )).single['owner_user_id']!
        as String;
  } finally {
    await database.close();
  }
}
