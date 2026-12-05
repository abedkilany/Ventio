import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/platform/attachments/local_record_attachment_service.dart';
import 'package:ventio_native_client/src/platform/backup/local_workspace_backup_service.dart';
import 'package:ventio_native_client/src/platform/backup/local_workspace_restore_service.dart';
import 'package:ventio_native_client/src/platform/system_settings/system_settings_store.dart';

// S045-A07 source assertion. Intentionally NOT_RUN under D-005.
const _ownerPassword = 'S045-Secret-Restore-Owner-Password-2026!';
const _replacementPassword = 'S045-Secret-Restore-New-Password-2026!';
const _platformSecret = 'S045-EXTERNAL-PLATFORM-SECRET-SENTINEL-924E';

class _ExternalSecretStore implements SettingsSecretStore {
  final values = <String, String>{};
  var writes = 0;
  var deletes = 0;

  @override
  Future<void> write(String name, String value) async {
    writes++;
    values[name] = value;
  }

  @override
  Future<String?> read(String name) async => values[name];

  @override
  Future<void> delete(String name) async {
    deletes++;
    values.remove(name);
  }
}

Future<void> _expectNoSecretInTree(Directory root, String secret) async {
  await for (final entity in root.list(recursive: true, followLinks: false)) {
    if (entity is! File) continue;
    final contents = latin1.decode(await entity.readAsBytes());
    expect(contents, isNot(contains(secret)), reason: entity.path);
  }
}

void main() {
  setUpAll(sqfliteFfiInit);

  late Directory temporary;
  late Directory sourceRoot;
  late Directory backupRoot;
  late Directory restoreRoot;
  late LocalExtensionStore source;
  late LocalRecordAttachmentService attachments;
  LocalExtensionStore? restored;

  setUp(() async {
    temporary = await Directory.systemTemp.createTemp(
      'ventio_s045_secret_restore_',
    );
    sourceRoot = Directory(p.join(temporary.path, 'source'));
    backupRoot = Directory(p.join(temporary.path, 'backups'));
    restoreRoot = Directory(p.join(temporary.path, 'restore-target'));
    await sourceRoot.create();
    await backupRoot.create();
    await restoreRoot.create();
    source = await LocalExtensionStore.open(
      factory: databaseFactoryFfiNoIsolate,
      path: p.join(sourceRoot.path, 'ventio_extensions.sqlite3'),
      enforceLocalIdentity: true,
      singleInstance: false,
    );
    await source.createLocalWorkspaceWithRecovery(
      workspaceName: 'S045 Secret Restore Workspace',
      ownerDisplayName: 'Workspace Owner',
      username: 'secret-restore-owner',
      password: _ownerPassword,
    );
    attachments = await LocalRecordAttachmentService.open(
      records: source,
      factory: databaseFactoryFfiNoIsolate,
      root: Directory(p.join(sourceRoot.path, 'ventio_attachments')),
    );
  });

  tearDown(() async {
    await restored?.close();
    await attachments.close();
    await source.close();
    await temporary.delete(recursive: true);
  });

  test(
    'S045-A07 workspace backup and restore leave external secret boundary untouched',
    () async {
      // This in-memory implementation exercises the existing secret-store
      // contract without claiming to simulate OS encryption or Windows DPAPI.
      // FlutterSettingsSecretStore delegates to flutter_secure_storage; the
      // workspace backup/restore APIs accept no SettingsSecretStore argument.
      final platformSecrets = _ExternalSecretStore();
      await platformSecrets.write('named-test-secret', _platformSecret);
      final secretWriteCount = platformSecrets.writes;
      final secretDeleteCount = platformSecrets.deletes;
      expect(await platformSecrets.read('named-test-secret'), _platformSecret);

      final result =
          await LocalWorkspaceBackupService(
            factory: databaseFactoryFfiNoIsolate,
          ).create(
            records: source,
            attachments: attachments,
            destinationParent: backupRoot,
            clock: () => DateTime.utc(2026, 12, 2),
          );
      final manifest = await LocalWorkspaceBackupService(
        factory: databaseFactoryFfiNoIsolate,
      ).verify(result.directory);
      expect(
        (manifest['configuration'] as Map)['secretCredentialsIncluded'],
        isFalse,
      );
      expect(
        (manifest['configuration'] as Map)['ownerReauthenticationRequired'],
        isTrue,
      );
      final manifestPaths = (manifest['files'] as List)
          .cast<Map>()
          .map((entry) => entry['path'] as String)
          .toList(growable: false);
      expect(manifestPaths, contains('data/ventio_extensions.sqlite3'));
      expect(
        manifestPaths,
        contains('data/ventio_attachments/attachments.sqlite3'),
      );
      expect(
        manifestPaths.every(
          (path) =>
              !path.contains('system_settings') &&
              !path.contains('secure_storage'),
        ),
        isTrue,
      );
      await _expectNoSecretInTree(result.directory, _platformSecret);

      final restore = LocalWorkspaceRestoreService(
        factory: databaseFactoryFfiNoIsolate,
        spaceProbe: (_, _) async => true,
      );
      await restore.preflight(
        backup: result.directory,
        supportDirectory: restoreRoot,
      );
      await restore.restore(
        backup: result.directory,
        supportDirectory: restoreRoot,
      );

      final restoredPath = p.join(
        restoreRoot.path,
        'ventio_extensions.sqlite3',
      );
      restored = await LocalExtensionStore.open(
        factory: databaseFactoryFfiNoIsolate,
        path: restoredPath,
        enforceLocalIdentity: true,
        singleInstance: false,
      );
      expect(await restored!.requiresLocalOwnerReauthentication(), isTrue);
      final restoredSession = await restored!.reconfigureRestoredLocalOwner(
        ownerDisplayName: 'Restored Workspace Owner',
        username: 'restored-secret-restore-owner',
        password: _replacementPassword,
      );
      expect(restoredSession.userId, isNotEmpty);
      expect(await restored!.requiresLocalOwnerReauthentication(), isFalse);

      expect(await platformSecrets.read('named-test-secret'), _platformSecret);
      expect(platformSecrets.writes, secretWriteCount);
      expect(platformSecrets.deletes, secretDeleteCount);
      await _expectNoSecretInTree(restoreRoot, _platformSecret);
    },
  );

  test(
    'S020 post-S045 restore cannot revive old member credentials or grants',
    () async {
      const memberPassword = 'S020-Old-Member-Password-2026!';
      const newMemberPassword = 'S020-New-Member-Password-2026!';
      const username = 'restore-member';
      const permission = 'platform.records.read';

      final member = await source.createLocalUser(
        username: username,
        displayName: 'Original Member',
        password: memberPassword,
      );
      final role = await source.createLocalRole(name: 'Restore reader');
      await source.assignLocalRole(userId: member.userId, roleId: role.roleId);
      await source.setLocalRolePermission(
        roleId: role.roleId,
        permission: permission,
        effect: LocalPermissionEffect.allow,
      );
      expect(
        await source.internalAuthenticateLocalUser(
          username: username,
          password: memberPassword,
        ),
        isNotNull,
      );
      await source.requireLocalPermission(permission);
      expect(
        await source.authenticateLocalOwner(
          username: 'secret-restore-owner',
          password: _ownerPassword,
        ),
        isNotNull,
      );

      final result =
          await LocalWorkspaceBackupService(
            factory: databaseFactoryFfiNoIsolate,
          ).create(
            records: source,
            attachments: attachments,
            destinationParent: backupRoot,
          );
      final restore = LocalWorkspaceRestoreService(
        factory: databaseFactoryFfiNoIsolate,
        spaceProbe: (_, _) async => true,
      );
      await restore.preflight(
        backup: result.directory,
        supportDirectory: restoreRoot,
      );
      await restore.restore(
        backup: result.directory,
        supportDirectory: restoreRoot,
      );
      final restoredPath = p.join(
        restoreRoot.path,
        'ventio_extensions.sqlite3',
      );
      restored = await LocalExtensionStore.open(
        factory: databaseFactoryFfiNoIsolate,
        path: restoredPath,
        enforceLocalIdentity: true,
        singleInstance: false,
      );
      expect(await restored!.requiresLocalOwnerReauthentication(), isTrue);
      expect(
        await restored!.internalAuthenticateLocalUser(
          username: username,
          password: memberPassword,
        ),
        isNull,
      );
      await expectLater(
        restored!.requireLocalPermission(permission),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'LOCAL_AUTH_REQUIRED',
          ),
        ),
      );
      await restored!.reconfigureRestoredLocalOwner(
        ownerDisplayName: 'Restored Workspace Owner',
        username: 'restored-secret-restore-owner',
        password: _replacementPassword,
      );
      expect(await restored!.requiresLocalOwnerReauthentication(), isFalse);
      expect(
        (await restored!.listLocalUsers()).any(
          (user) => user.userId == member.userId,
        ),
        isFalse,
      );

      // Recreating the same username must not resurrect old role assignments.
      final recreated = await restored!.createLocalUser(
        username: username,
        displayName: 'New Member',
        password: newMemberPassword,
      );
      expect(recreated.userId, isNot(member.userId));
      await restored!.close();
      restored = null;
      restored = await LocalExtensionStore.open(
        factory: databaseFactoryFfiNoIsolate,
        path: restoredPath,
        enforceLocalIdentity: true,
        singleInstance: false,
      );
      expect(
        await restored!.internalAuthenticateLocalUser(
          username: username,
          password: memberPassword,
        ),
        isNull,
      );
      expect(
        await restored!.internalAuthenticateLocalUser(
          username: username,
          password: newMemberPassword,
        ),
        isNotNull,
      );
      await expectLater(
        restored!.requireLocalPermission(permission),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'LOCAL_PERMISSION_DENIED',
          ),
        ),
      );
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );
}
