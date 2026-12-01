import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common/sqlite_api.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/platform/attachments/local_record_attachment_service.dart';
import 'package:ventio_native_client/src/platform/backup/local_workspace_backup_service.dart';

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
    databasePath = '${temporary.path}${Platform.pathSeparator}workspace.sqlite3';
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

  test('setup stores only verifiers and returns 256-bit recovery material once', () async {
    final firstVerifier = await AccountPassword.hash(_ownerPassword);
    final secondVerifier = await AccountPassword.hash(_ownerPassword);
    expect(firstVerifier, isNot(secondVerifier));
    expect(await AccountPassword.verify(_ownerPassword, firstVerifier), isTrue);
    expect(await AccountPassword.verify(_ownerPassword, secondVerifier), isTrue);
    expect(await AccountPassword.verify(_replacementPassword, firstVerifier), isFalse);
    expect(await AccountPassword.verify(_ownerPassword, 'sha256:weak'), isFalse);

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
      expect(recovery['recovery_verifier'], startsWith('pbkdf2-sha256:600000:'));
      expect(await database.query('local_auth_attempts'), isEmpty);
      expect(await database.rawQuery('PRAGMA user_version'), [
        {'user_version': 28},
      ]);
    } finally {
      await database.close();
    }
  });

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
      ownerVerifier = (await database.query('local_users')).single[
        'password_verifier'
      ]! as String;
      recoveryVerifier = (await database.query('local_owner_recovery')).single[
        'recovery_verifier'
      ]! as String;
    } finally {
      await database.close();
    }

    final attachmentRoot = Directory(p.join(temporary.path, 'attachments'));
    final backupRoot = Directory(p.join(temporary.path, 'backups'));
    await attachmentRoot.create();
    await backupRoot.create();
    final attachments = await LocalRecordAttachmentService.open(
      records: store,
      factory: databaseFactoryFfiNoIsolate,
      root: attachmentRoot,
    );
    try {
      final backup = await LocalWorkspaceBackupService(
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
      final snapshotText = String.fromCharCodes(await snapshot.readAsBytes());
      expect(snapshotText, isNot(contains(ownerVerifier)));
      expect(snapshotText, isNot(contains(recoveryVerifier)));
      expect(snapshotText, isNot(contains(code)));
    } finally {
      await attachments.close();
    }
  });

  test('failed owner attempts share a workspace lockout that survives reopen', () async {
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
  });

  test('password change verifies current secret and revokes open owner sessions', () async {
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
  });

  test('owner recovery preserves workspace and rotates single-use material', () async {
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
    expect(recoveredWorkspace?.workspaceName, originalWorkspace?.workspaceName);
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
      expect(recovery['recovery_verifier'], isNot(recovered.ownerRecoveryCode));
    } finally {
      await database.close();
    }
  });
}
