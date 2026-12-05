import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/platform/attachments/local_record_attachment_service.dart';
import 'package:ventio_native_client/src/platform/backup/local_workspace_backup_service.dart';

const _password = 'backup-fixture-password-with-2026';
const _scope = RecordScope(
  organizationId: 'local-organization',
  companyId: 'local-company',
  branchId: 'local-branch',
);
const _modules = ['com.example.backup_alpha', 'com.example.backup_beta'];

String _namespace(String moduleId) => moduleId.replaceAll('.', '_');

Map<String, dynamic> _docType(String moduleId, {String kind = 'operational'}) {
  final namespace = _namespace(moduleId);
  return {
    'name': 'Item',
    'moduleId': moduleId,
    'schemaVersion': 1,
    'kind': kind,
    'label': 'Item',
    'labelKey': 'extension.$namespace.item.label',
    'operations': ['read', 'create', 'update'],
    'permissions': {
      'read': 'extension.$namespace.item.read',
      'create': 'extension.$namespace.item.create',
      'update': 'extension.$namespace.item.update',
    },
    'fields': [
      {
        'name': 'label',
        'type': 'text',
        'required': true,
        'maxLength': 100,
        'label': 'Label',
        'labelKey': 'extension.$namespace.item.field.label',
      },
    ],
    'ui': {
      'listColumns': ['label'],
      'formFields': ['label'],
      'detailFields': ['label'],
    },
  };
}

void main() {
  late Directory temporary;
  late Directory sourceRoot;
  late Directory attachmentRoot;
  late Directory backupParent;
  late String databasePath;
  late LocalExtensionStore records;
  late LocalRecordAttachmentService attachments;
  late LocalWorkspaceBackupService backupService;
  late Map<String, LocalExtensionRecord> fixtureRecords;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    temporary = await Directory.systemTemp.createTemp('ventio_backup_s019_');
    sourceRoot = Directory(p.join(temporary.path, 'source'));
    attachmentRoot = Directory(p.join(sourceRoot.path, 'ventio_attachments'));
    backupParent = Directory(p.join(temporary.path, 'backups'));
    await sourceRoot.create();
    await backupParent.create();
    databasePath = p.join(sourceRoot.path, 'ventio_extensions.sqlite3');
    records = await LocalExtensionStore.open(
      factory: databaseFactoryFfiNoIsolate,
      path: databasePath,
      enforceLocalIdentity: true,
    );
    await records.createLocalWorkspace(
      workspaceName: 'Disposable backup fixture',
      ownerDisplayName: 'Fixture owner',
      username: 'owner',
      password: _password,
    );
    fixtureRecords = {};
    for (final moduleId in _modules) {
      await records.createExtension(
        moduleId: moduleId,
        displayName: moduleId.endsWith('alpha') ? 'Alpha' : 'Beta',
        description: 'Backup package fixture.',
      );
      await records.saveDocType(_docType(moduleId));
      final package = await records.exportLocalPackage(moduleId);
      await records.remove(moduleId);
      await records.installLocalPackage(package);
      await records.activate(moduleId);
      fixtureRecords[moduleId] = await records.createRecord(
        moduleId: moduleId,
        docTypeName: 'Item',
        scope: _scope,
        values: {'label': 'Record for $moduleId'},
        recordId: 'record-${moduleId.endsWith('alpha') ? 'alpha' : 'beta'}',
      );
    }
    attachments = await LocalRecordAttachmentService.open(
      records: records,
      factory: databaseFactoryFfiNoIsolate,
      root: attachmentRoot,
    );
    backupService = LocalWorkspaceBackupService(
      factory: databaseFactoryFfiNoIsolate,
    );
  });

  tearDown(() async {
    await attachments.close();
    await records.close();
    await temporary.delete(recursive: true);
  });

  test(
    'backs up active writes as a verified package, record and attachment snapshot',
    () async {
      final uploaded = await attachments.upload(
        record: fixtureRecords[_modules.first]!,
        scope: _scope,
        filename: 'notes.txt',
        contentType: 'text/plain',
        bytes: utf8.encode('backup attachment bytes'),
      );
      final originalDatabaseDigest = sha256
          .convert(await File(databasePath).readAsBytes())
          .toString();
      final snapshotReached = Completer<void>();
      final releaseBackup = Completer<void>();
      backupService = LocalWorkspaceBackupService(
        factory: databaseFactoryFfiNoIsolate,
        writeProbe: (relativePath) async {
          if (relativePath == 'data/ventio_extensions.sqlite3' &&
              !snapshotReached.isCompleted) {
            snapshotReached.complete();
            await releaseBackup.future;
          }
        },
      );
      final backupFuture = backupService.create(
        records: records,
        attachments: attachments,
        destinationParent: backupParent,
        clock: () => DateTime.utc(2026, 11, 29, 12),
      );
      await snapshotReached.future;

      var writeCompleted = false;
      final concurrentWrite = records
          .updateExtensionDetails(
            moduleId: _modules.first,
            displayName: 'Alpha after snapshot',
            description: 'The write waits for the maintenance snapshot lock.',
            version: '0.2.0',
            dependencies: const {},
          )
          .whenComplete(() => writeCompleted = true);
      var attachmentWriteCompleted = false;
      final concurrentAttachmentWrite = attachments
          .upload(
            record: fixtureRecords[_modules.first]!,
            scope: _scope,
            filename: 'late-notes.txt',
            contentType: 'text/plain',
            bytes: utf8.encode('written after backup snapshot'),
          )
          .whenComplete(() => attachmentWriteCompleted = true);
      await Future<void>.delayed(const Duration(milliseconds: 5));
      expect(writeCompleted, isFalse);
      expect(attachmentWriteCompleted, isFalse);
      expect(
        sha256.convert(await File(databasePath).readAsBytes()).toString(),
        originalDatabaseDigest,
      );

      releaseBackup.complete();
      final result = await backupFuture;
      await concurrentWrite;
      await concurrentAttachmentWrite;
      expect(result.packageCount, 2);
      expect(result.fileCount, 3);
      await backupService.verify(result.directory);

      final manifest =
          jsonDecode(
                await File(
                  p.join(result.directory.path, 'manifest.json'),
                ).readAsString(),
              )
              as Map<String, dynamic>;
      expect(manifest['attachmentCount'], 1);
      expect(
        manifest['configuration']['ownerReauthenticationRequired'],
        isTrue,
      );
      final packageRows = manifest['packages'] as List;
      expect(
        packageRows.map((row) => row['moduleId']).toSet(),
        _modules.toSet(),
      );
      expect(
        packageRows.every((row) => row['packageSha256'] is String),
        isTrue,
      );

      final snapshot = await databaseFactoryFfiNoIsolate.openDatabase(
        p.join(result.directory.path, 'data', 'ventio_extensions.sqlite3'),
        options: OpenDatabaseOptions(singleInstance: false),
      );
      try {
        final app = await snapshot.query(
          'local_extensions',
          columns: const ['display_name', 'version', 'state'],
          where: 'module_id = ?',
          whereArgs: [_modules.first],
          limit: 1,
        );
        expect(app.single['display_name'], 'Alpha');
        expect(app.single['version'], '0.1.0');
        expect(app.single['state'], 'ACTIVE_LOCAL');
        expect(
          await snapshot.rawQuery('SELECT user_id FROM local_users'),
          isEmpty,
        );
        expect(
          await snapshot.query(
            'local_extension_records',
            where: 'module_id = ?',
            whereArgs: [_modules.first],
          ),
          hasLength(1),
        );
      } finally {
        await snapshot.close();
      }

      final attachmentCopy = File(
        p.join(
          result.directory.path,
          'data',
          'ventio_attachments',
          'files',
          '${uploaded.id}.blob',
        ),
      );
      expect(await attachmentCopy.readAsString(), 'backup attachment bytes');
      await attachmentCopy.writeAsString('tampered');
      await expectLater(
        backupService.verify(result.directory),
        throwsA(
          isA<LocalWorkspaceBackupException>().having(
            (error) => error.code,
            'code',
            'BACKUP_FILE_TAMPERED',
          ),
        ),
      );
    },
  );

  test(
    'verified workspace backup retains sensitive local package metadata',
    () async {
      const moduleId = 'com.example.backup_sensitive';
      await records.createExtension(
        moduleId: moduleId,
        displayName: 'Sensitive local package',
        description: 'Synthetic local sensitive metadata.',
      );
      await records.saveDocType(_docType(moduleId, kind: 'sensitive'));
      final package = await records.exportLocalPackage(moduleId);
      await records.remove(moduleId);
      await records.installLocalPackage(package);
      await records.activate(moduleId);

      final created = await backupService.create(
        records: records,
        attachments: attachments,
        destinationParent: backupParent,
      );
      await backupService.verify(created.directory);
      final manifest =
          jsonDecode(
                await File(
                  p.join(created.directory.path, 'manifest.json'),
                ).readAsString(),
              )
              as Map<String, dynamic>;
      final packageRows = manifest['packages'] as List;
      final row =
          packageRows.singleWhere(
                (item) => (item as Map)['moduleId'] == moduleId,
              )
              as Map;
      expect(row['packageSha256'], isA<String>());
      expect(
        (await records.readInstalledBundle(moduleId)).docTypes.single.kind,
        'sensitive',
      );
    },
  );

  test(
    'cancellation, disk failure and unsafe destination never report success',
    () async {
      await expectLater(
        backupService.create(
          records: records,
          attachments: attachments,
          destinationParent: backupParent,
          isCancelled: () => true,
        ),
        throwsA(
          isA<LocalWorkspaceBackupException>().having(
            (error) => error.code,
            'code',
            'BACKUP_CANCELLED',
          ),
        ),
      );
      final unavailable = Directory(
        p.join(temporary.path, 'missing-destination'),
      );
      await expectLater(
        backupService.create(
          records: records,
          attachments: attachments,
          destinationParent: unavailable,
        ),
        throwsA(isA<LocalWorkspaceBackupException>()),
      );

      final failing = LocalWorkspaceBackupService(
        factory: databaseFactoryFfiNoIsolate,
        writeProbe: (relativePath) {
          if (relativePath == 'data/ventio_extensions.sqlite3') {
            throw const FileSystemException('injected disk full');
          }
        },
      );
      await expectLater(
        failing.create(
          records: records,
          attachments: attachments,
          destinationParent: backupParent,
          clock: () => DateTime.utc(2026, 11, 29, 12),
        ),
        throwsA(isA<FileSystemException>()),
      );
      expect(await backupParent.list().toList(), isEmpty);
    },
  );

  test(
    'backup snapshot cannot recover excluded owner verifier from free pages',
    () async {
      final sourceDb = await databaseFactoryFfiNoIsolate.openDatabase(
        databasePath,
        options: OpenDatabaseOptions(singleInstance: false),
      );
      late String verifier;
      try {
        verifier =
            (await sourceDb.query(
                  'local_users',
                  columns: const ['password_verifier'],
                )).single['password_verifier']!
                as String;
      } finally {
        await sourceDb.close();
      }

      final result = await backupService.create(
        records: records,
        attachments: attachments,
        destinationParent: backupParent,
      );
      final snapshotBytes = await File(
        p.join(result.directory.path, 'data', 'ventio_extensions.sqlite3'),
      ).readAsBytes();
      expect(
        latin1.decode(snapshotBytes).contains(verifier),
        isFalse,
        reason: 'The excluded verifier must not survive in a free SQLite page.',
      );
      expect(
        await FileSystemEntity.type(
          p.join(
            result.directory.path,
            'data',
            'ventio_extensions.sqlite3-journal',
          ),
          followLinks: false,
        ),
        FileSystemEntityType.notFound,
      );
    },
  );
}
