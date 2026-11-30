import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/platform/applications/local_application_service.dart';
import 'package:ventio_native_client/src/platform/attachments/local_record_attachment_service.dart';
import 'package:ventio_native_client/src/platform/backup/local_workspace_restore_service.dart';

const _moduleId = 'com.example.stage030_protection';
const _scope = RecordScope(
  organizationId: 'protection-org',
  companyId: 'protection-company',
  branchId: 'protection-branch',
);

Map<String, dynamic> _docType() => {
  'name': 'Asset',
  'moduleId': _moduleId,
  'schemaVersion': 1,
  'kind': 'operational',
  'label': 'Asset',
  'labelKey': 'extension.com_example_stage030_protection.asset.label',
  'operations': ['read', 'create', 'update'],
  'permissions': {
    'read': 'extension.com_example_stage030_protection.asset.read',
    'create': 'extension.com_example_stage030_protection.asset.create',
    'update': 'extension.com_example_stage030_protection.asset.update',
  },
  'fields': [
    {
      'name': 'name',
      'type': 'text',
      'required': true,
      'maxLength': 80,
      'label': 'Name',
      'labelKey': 'extension.com_example_stage030_protection.asset.name',
    },
  ],
  'ui': {
    'listColumns': ['name'],
    'formFields': ['name'],
    'detailFields': ['name'],
  },
};

void main() {
  late Directory directory;
  late Directory supportDirectory;
  late Directory attachmentsRoot;
  late Directory archives;
  late String databasePath;
  late LocalExtensionStore store;
  late LocalApplicationService applications;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('ventio_stage030_');
    supportDirectory = await Directory.systemTemp.createTemp(
      'ventio_stage030_support_',
    );
    attachmentsRoot = Directory('${directory.path}/attachments');
    archives = await Directory.systemTemp.createTemp(
      'ventio_stage030_archives_',
    );
    databasePath = '${directory.path}/extensions.sqlite3';
    store = await LocalExtensionStore.open(
      factory: databaseFactoryFfiNoIsolate,
      path: databasePath,
      enforceLocalIdentity: true,
    );
    await store.createLocalWorkspace(
      workspaceName: 'Removal protection',
      ownerDisplayName: 'Local owner',
      username: 'owner',
      password: 'Stage030-Local-Owner-Password!',
    );
    applications = LocalApplicationService(
      store,
      databaseFactory: databaseFactoryFfiNoIsolate,
      attachmentRoot: attachmentsRoot,
      supportDirectory: supportDirectory,
    );
    await store.createExtension(
      moduleId: _moduleId,
      displayName: 'Protected assets',
      description: 'Removal fixture.',
    );
    await store.saveDocType(_docType());
    await store.activate(_moduleId);
    await store.createRecord(
      moduleId: _moduleId,
      docTypeName: 'Asset',
      scope: _scope,
      values: const {'name': 'Archive press'},
      recordId: 'asset-1',
    );
  });

  tearDown(() async {
    await store.close();
    await directory.delete(recursive: true);
    await archives.delete(recursive: true);
    await supportDirectory.delete(recursive: true);
  });

  test(
    'retention and attachment impact are visible; archive is verified',
    () async {
      var impact = await applications.previewExtensionRemoval(_moduleId);
      expect(impact.impact.recordCount, 1);
      expect(impact.attachmentCount, 0);

      final attachments = await LocalRecordAttachmentService.open(
        records: store,
        factory: databaseFactoryFfiNoIsolate,
        root: attachmentsRoot,
      );
      final record = (await store.getRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        recordId: 'asset-1',
        scope: _scope,
      ))!;
      final saved = await attachments.upload(
        record: record,
        scope: _scope,
        filename: 'equipment.txt',
        contentType: 'text/plain',
        bytes: [97, 114, 99, 104, 105, 118, 101],
      );
      await attachments.close();

      impact = await applications.previewExtensionRemoval(_moduleId);
      expect(impact.impact.recordCount, 1);
      expect(impact.attachmentCount, 1);
      expect(impact.canPurgeRecords, isFalse);

      final archive = await applications.createLocalBackup(
        destinationParent: archives,
      );
      await LocalWorkspaceRestoreService(
        factory: databaseFactoryFfiNoIsolate,
      ).preflight(
        backup: archive.directory,
        supportDirectory: supportDirectory,
      );
      expect(archive.fileCount, greaterThan(1));
      expect(archive.manifestSha256, hasLength(64));

      // Attachment removal is a separate, record-scoped operation. Business
      // data remains present after attachment removal and after disable.
      final attachmentService = await LocalRecordAttachmentService.open(
        records: store,
        factory: databaseFactoryFfiNoIsolate,
        root: attachmentsRoot,
      );
      await attachmentService.remove(
        record: record,
        scope: _scope,
        id: saved.id,
      );
      await attachmentService.close();
      await store.disable(_moduleId);
      expect(
        (await applications.previewExtensionRemoval(
          _moduleId,
        )).impact.recordCount,
        1,
      );
      expect(
        (await store.getExtension(_moduleId))!.state,
        ExtensionState.disabled,
      );
    },
  );

  test(
    'purge requires confirmation and failure leaves records intact',
    () async {
      await store.disable(_moduleId);
      await expectLater(
        applications.purgeExtensionRecords(
          moduleId: _moduleId,
          archiveParent: archives,
          confirmed: false,
        ),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'PURGE_CONFIRMATION_REQUIRED',
          ),
        ),
      );

      final injector = await databaseFactoryFfiNoIsolate.openDatabase(
        databasePath,
        options: OpenDatabaseOptions(singleInstance: false),
      );
      try {
        await injector.execute('''
        CREATE TRIGGER stage030_abort_record_purge
        BEFORE DELETE ON local_extension_records
        WHEN OLD.module_id = '$_moduleId'
        BEGIN SELECT RAISE(ABORT, 'injected purge failure'); END
      ''');
        await expectLater(
          applications.purgeExtensionRecords(
            moduleId: _moduleId,
            archiveParent: archives,
            confirmed: true,
          ),
          throwsA(isA<Object>()),
        );
        expect(
          (await applications.previewExtensionRemoval(
            _moduleId,
          )).impact.recordCount,
          1,
        );
        await injector.execute('DROP TRIGGER stage030_abort_record_purge');
      } finally {
        await injector.close();
      }
      final result = await applications.purgeExtensionRecords(
        moduleId: _moduleId,
        archiveParent: archives,
        confirmed: true,
      );
      expect(result.purgedRecordCount, 1);
      expect(result.verifiedArchive.directory.existsSync(), isTrue);
      expect(
        (await applications.previewExtensionRemoval(
          _moduleId,
        )).impact.recordCount,
        0,
      );
    },
  );

  test('direct persistence purge rejects an unverified archive', () async {
    await store.disable(_moduleId);
    await expectLater(
      store.purgeExtensionRecords(
        _moduleId,
        confirmed: true,
        verifiedArchive: Directory('${archives.path}/not-a-backup'),
      ),
      throwsA(isA<Object>()),
    );
    expect(
      (await applications.previewExtensionRemoval(
        _moduleId,
      )).impact.recordCount,
      1,
    );
  });

  test('purge rejects records changed after archive creation', () async {
    final archive = await applications.createLocalBackup(
      destinationParent: archives,
    );
    final current = (await store.getRecord(
      moduleId: _moduleId,
      docTypeName: 'Asset',
      recordId: 'asset-1',
      scope: _scope,
    ))!;
    await store.updateRecord(
      moduleId: _moduleId,
      docTypeName: 'Asset',
      recordId: current.recordId,
      scope: _scope,
      expectedRevision: current.revision,
      values: const {'name': 'Changed after archive'},
    );
    await store.disable(_moduleId);
    await expectLater(
      store.purgeExtensionRecords(
        _moduleId,
        confirmed: true,
        verifiedArchive: archive.directory,
      ),
      throwsA(
        isA<ExtensionStoreException>().having(
          (error) => error.code,
          'code',
          'REMOVAL_IMPACT_CHANGED',
        ),
      ),
    );
    expect(
      (await applications.previewExtensionRemoval(
        _moduleId,
      )).impact.recordCount,
      1,
    );
    await store.activate(_moduleId);
    expect(
      (await store.getRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        recordId: 'asset-1',
        scope: _scope,
      ))?.values['name'],
      'Changed after archive',
    );
  });

  test('dependent applications block destructive data purge', () async {
    await store.createExtension(
      moduleId: 'com.example.stage030_dependent',
      displayName: 'Dependent application',
      description: 'Removal dependency fixture.',
      dependencies: const {_moduleId: '0.1.0'},
    );
    await store.disable(_moduleId);
    final impact = await applications.previewExtensionRemoval(_moduleId);
    expect(impact.impact.dependentModuleIds, [
      'com.example.stage030_dependent',
    ]);
    expect(impact.canPurgeRecords, isFalse);
    await expectLater(
      applications.purgeExtensionRecords(
        moduleId: _moduleId,
        archiveParent: archives,
        confirmed: true,
      ),
      throwsA(
        isA<ExtensionStoreException>().having(
          (error) => error.code,
          'code',
          'DEPENDENT_APPLICATIONS',
        ),
      ),
    );
    expect(
      (await applications.previewExtensionRemoval(
        _moduleId,
      )).impact.recordCount,
      1,
    );
  });
}
