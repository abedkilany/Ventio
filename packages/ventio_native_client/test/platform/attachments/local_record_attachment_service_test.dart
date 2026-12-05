import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_builder/extension_studio_page.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/database/app_database.dart';
import 'package:ventio_native_client/src/platform/attachments/local_attachment_store.dart';
import 'package:ventio_native_client/src/platform/attachments/local_record_attachment_service.dart';

const _moduleId = 'com.example.attachment_records';
const _recordId = 'attachment-record-1';
const _scope = RecordScope(
  organizationId: 'local-organization',
  companyId: 'local-company',
  branchId: 'local-branch',
);
const _password = 'willow-stone-river-window-2026';

Map<String, dynamic> _docType() => {
  'name': 'Asset',
  'moduleId': _moduleId,
  'schemaVersion': 1,
  'kind': 'operational',
  'fields': [
    {
      'name': 'name',
      'type': 'text',
      'required': true,
      'maxLength': 120,
      'label': 'Name',
      'labelKey': 'attachments.asset.name',
    },
  ],
  'permissions': {
    'read': 'extension.com_example_attachment_records.asset.read',
    'create': 'extension.com_example_attachment_records.asset.create',
    'update': 'extension.com_example_attachment_records.asset.update',
    'delete': 'extension.com_example_attachment_records.asset.delete',
  },
  'operations': ['read', 'create', 'update', 'delete'],
  'ui': {
    'listColumns': ['name'],
    'formFields': ['name'],
    'detailFields': ['name'],
  },
  'label': 'Asset',
  'labelKey': 'attachments.asset.label',
};

void main() {
  late Directory temporary;
  late Directory attachmentRoot;
  late Directory exportRoot;
  late LocalExtensionStore records;
  late LocalExtensionRecord record;
  LocalRecordAttachmentService? service;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    temporary = await Directory.systemTemp.createTemp('ventio_s015_app_');
    attachmentRoot = Directory(p.join(temporary.path, 'attachments'));
    exportRoot = Directory(p.join(temporary.path, 'exports'));
    await exportRoot.create();
    records = await LocalExtensionStore.open(
      factory: databaseFactoryFfiNoIsolate,
      path: p.join(temporary.path, 'extensions.sqlite3'),
      enforceLocalIdentity: true,
    );
    await records.createLocalWorkspace(
      workspaceName: 'Disposable workspace',
      ownerDisplayName: 'Local owner',
      username: 'owner',
      password: _password,
    );
    await records.createExtension(
      moduleId: _moduleId,
      displayName: 'Attachment records',
      description: 'Disposable attachment acceptance fixture.',
    );
    await records.saveDocType(_docType());
    await records.activate(_moduleId);
    record = await records.createRecord(
      moduleId: _moduleId,
      docTypeName: 'Asset',
      scope: _scope,
      values: const {'name': 'Pump'},
      recordId: _recordId,
    );
  });

  tearDown(() async {
    await service?.close();
    service = null;
    await records.close();
    await temporary.delete(recursive: true);
  });

  Future<LocalRecordAttachmentService> openService() async {
    final opened = await LocalRecordAttachmentService.open(
      records: records,
      factory: databaseFactoryFfiNoIsolate,
      root: attachmentRoot,
    );
    service = opened;
    return opened;
  }

  AttachmentScope currentAttachmentScope() {
    final session = records.requireAuthenticatedLocalOwner();
    return AttachmentScope(
      workspaceId: session.workspaceId,
      applicationId: _moduleId,
      docTypeId: 'Asset',
      recordId: _recordId,
      ownerId: session.userId,
    );
  }

  Future<LocalAttachmentStore> openJournalStore() => LocalAttachmentStore.open(
    factory: databaseFactoryFfiNoIsolate,
    root: attachmentRoot,
    authorize: (action, scope) async {
      final session = records.authenticatedLocalSession;
      if (session == null ||
          session.workspaceId != scope.workspaceId ||
          session.userId != scope.ownerId) {
        return false;
      }
      final permission = switch (action) {
        AttachmentAction.read ||
        AttachmentAction.export => 'platform.records.read',
        AttachmentAction.upload ||
        AttachmentAction.remove => 'platform.records.update',
        AttachmentAction.deleteRecord ||
        AttachmentAction.cleanup => 'platform.records.delete',
      };
      try {
        await records.requireLocalPermission(permission);
        return true;
      } on Object {
        return false;
      }
    },
  );

  test('service authorization follows the live local owner session', () async {
    final attachments = await openService();
    records.signOutLocalOwner();
    await expectLater(
      attachments.list(record: record, scope: _scope),
      throwsA(
        isA<ExtensionStoreException>().having(
          (error) => error.code,
          'code',
          'LOCAL_AUTH_REQUIRED',
        ),
      ),
    );
    await expectLater(
      LocalRecordAttachmentService.open(
        records: records,
        factory: databaseFactoryFfiNoIsolate,
        root: attachmentRoot,
      ),
      throwsA(isA<ExtensionStoreException>()),
    );
  });

  test('record access rejects a snapshot outside its current scope', () async {
    final attachments = await openService();
    const otherScope = RecordScope(
      organizationId: 'other-organization',
      companyId: 'local-company',
      branchId: 'local-branch',
    );

    await expectLater(
      attachments.list(record: record, scope: otherScope),
      throwsA(
        isA<AttachmentException>().having(
          (error) => error.code,
          'code',
          AttachmentError.notFound,
        ),
      ),
    );
  });

  test(
    'record deletion removes attachments through a durable cleanup intent',
    () async {
      final attachments = await openService();
      final metadata = await attachments.upload(
        record: record,
        scope: _scope,
        filename: 'service-note.txt',
        contentType: 'text/plain',
        bytes: utf8.encode('Local record attachment'),
      );

      await attachments.deleteLocalRecord(record: record, scope: _scope);

      expect(
        await records.getRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: _recordId,
          scope: _scope,
        ),
        isNull,
      );
      expect(await attachments.recoverPendingRecordDeletions(), 0);
      await expectLater(
        attachments.list(record: record, scope: _scope),
        throwsA(
          isA<AttachmentException>().having(
            (error) => error.code,
            'code',
            AttachmentError.notFound,
          ),
        ),
      );
      expect(
        await Directory(
          p.join(attachmentRoot.path, 'files'),
        ).list(followLinks: false).toList(),
        isEmpty,
      );
      expect(metadata.id, matches(RegExp(r'^[0-9a-f]{32}$')));
    },
  );

  test(
    'failed SQLite deletion keeps intent until recovery confirms the record',
    () async {
      final attachments = await openService();
      final original = utf8.encode('Preserve this while the record is active.');
      final metadata = await attachments.upload(
        record: record,
        scope: _scope,
        filename: 'failed-delete.txt',
        contentType: 'text/plain',
        bytes: original,
      );
      final path = p.join(temporary.path, 'extensions.sqlite3');
      final triggerDatabase = await databaseFactoryFfiNoIsolate.openDatabase(
        path,
        options: OpenDatabaseOptions(version: 16, singleInstance: false),
      );
      await triggerDatabase.execute('''
      CREATE TRIGGER fail_record_soft_delete
      BEFORE UPDATE OF is_deleted ON local_extension_records
      WHEN NEW.is_deleted = 1
      BEGIN
        SELECT RAISE(ABORT, 'synthetic record delete failure');
      END
    ''');
      await triggerDatabase.close();

      await expectLater(
        attachments.deleteLocalRecord(record: record, scope: _scope),
        throwsA(isA<DatabaseException>()),
      );
      final journal = await openJournalStore();
      expect(
        await journal.pendingRecordDeletions(
          workspaceId: records.requireAuthenticatedLocalOwner().workspaceId,
          ownerId: records.requireAuthenticatedLocalOwner().userId,
        ),
        hasLength(1),
      );
      await journal.close();

      expect(await attachments.recoverPendingRecordDeletions(), 0);
      expect(
        (await attachments.read(
          record: record,
          scope: _scope,
          id: metadata.id,
        )).bytes,
        orderedEquals(original),
      );
      final clearTrigger = await databaseFactoryFfiNoIsolate.openDatabase(
        path,
        options: OpenDatabaseOptions(version: 16, singleInstance: false),
      );
      await clearTrigger.execute('DROP TRIGGER fail_record_soft_delete');
      await clearTrigger.close();

      await attachments.deleteLocalRecord(record: record, scope: _scope);
      expect(
        await Directory(
          p.join(attachmentRoot.path, 'files'),
        ).list(followLinks: false).toList(),
        isEmpty,
      );
    },
  );

  test(
    'recovery preserves active records and cleans deleted records',
    () async {
      final attachments = await openService();
      final metadata = await attachments.upload(
        record: record,
        scope: _scope,
        filename: 'survives-recovery.txt',
        contentType: 'text/plain',
        bytes: utf8.encode('keep until the record is deleted'),
      );
      await attachments.close();
      service = null;

      var journal = await openJournalStore();
      await journal.prepareRecordDeletion(currentAttachmentScope());
      await journal.close();

      final afterActiveRestart = await openService();
      expect(await afterActiveRestart.recoverPendingRecordDeletions(), 0);
      expect(
        (await afterActiveRestart.read(
          record: record,
          scope: _scope,
          id: metadata.id,
        )).bytes,
        orderedEquals(utf8.encode('keep until the record is deleted')),
      );
      await afterActiveRestart.close();
      service = null;

      journal = await openJournalStore();
      await journal.prepareRecordDeletion(currentAttachmentScope());
      await journal.close();
      await records.deleteLocalRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        recordId: _recordId,
        scope: _scope,
      );

      final afterDeletedRestart = await openService();
      expect(await afterDeletedRestart.recoverPendingRecordDeletions(), 1);
      expect(
        await Directory(
          p.join(attachmentRoot.path, 'files'),
        ).list(followLinks: false).toList(),
        isEmpty,
      );
      expect(await afterDeletedRestart.recoverPendingRecordDeletions(), 0);
    },
  );

  testWidgets(
    'local record detail renders attachments for the signed-in owner',
    (tester) async {
      var attachmentFactoryCalls = 0;
      await tester.runAsync(() async {
        service = await LocalRecordAttachmentService.open(
          records: records,
          factory: databaseFactoryFfiNoIsolate,
          root: attachmentRoot,
        );
      });
      await tester.pumpWidget(
        MaterialApp(
          home: DynamicRecordDetailsPage(
            store: records,
            moduleId: _moduleId,
            definition: DocTypeDefinition.fromJson(_docType()),
            scope: _scope,
            record: record,
            attachmentServiceFactory: (store) {
              attachmentFactoryCalls++;
              return Future.value(service!);
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(attachmentFactoryCalls, 1);
      expect(
        find.byKey(const ValueKey('local-record-attachments')),
        findsOneWidget,
      );

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(seconds: 1)),
      );
      service = null;
    },
  );

  testWidgets('standalone workspace retries attachment cleanup after startup', (
    tester,
  ) async {
    final queue = await tester.runAsync(openStandaloneCommandQueue);
    expect(queue, isNotNull);
    var attempts = 0;

    await tester.pumpWidget(
      MaterialApp(
        home: ExtensionStudioPage(
          store: records,
          queue: queue!,
          standaloneMode: true,
          recoverPendingAttachmentDeletions: (store) async {
            expect(identical(store, records), isTrue);
            attempts++;
            if (attempts == 1) throw StateError('Simulated cleanup failure.');
            return 1;
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(attempts, 1);
    expect(find.text('Attachment cleanup needs attention'), findsOneWidget);
    expect(find.text('Retry cleanup'), findsOneWidget);

    await tester.ensureVisible(find.text('Retry cleanup'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Retry cleanup'));
    await tester.pumpAndSettle();
    expect(attempts, 2);
    expect(find.text('Attachment cleanup needs attention'), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await tester.runAsync(queue.close);
  });
}
