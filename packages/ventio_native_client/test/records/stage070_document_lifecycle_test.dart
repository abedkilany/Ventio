// S070 lifecycle integration coverage for S063 Kanban and S068 CSV import.
// Authored source only; NOT_RUN under D-W02-003.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/application_runtime/dynamic_record_kanban_page.dart';
import 'package:ventio_native_client/src/platform/applications/local_application_service.dart';
import 'package:ventio_native_client/src/platform/audit/local_audit_trail_service.dart';
import 'package:ventio_native_client/src/platform/records/local_record_revision_history_service.dart';
import 'package:ventio_native_client/src/records/local_csv_import_dialog.dart';
import 'package:ventio_native_client/src/records/local_record_models.dart';

const _moduleId = 'com.example.s070_lifecycle';
const _username = 's070_lifecycle_owner';
const _password = 'S070-document-lifecycle-owner-password';
const _scope = RecordScope(
  organizationId: 's070-org',
  companyId: 's070-company',
  branchId: 's070-branch',
);

Map<String, dynamic> _taskDefinition() => {
  'name': 'Task',
  'moduleId': _moduleId,
  'schemaVersion': 1,
  'kind': 'operational',
  'label': 'Task',
  'labelKey': 'extension.com_example_s070_lifecycle.task.label',
  'operations': ['read', 'create', 'update', 'delete'],
  'permissions': {
    'read': 'extension.com_example_s070_lifecycle.task.read',
    'create': 'extension.com_example_s070_lifecycle.task.create',
    'update': 'extension.com_example_s070_lifecycle.task.update',
    'delete': 'extension.com_example_s070_lifecycle.task.delete',
  },
  'fields': [
    {
      'name': 'title',
      'type': 'text',
      'required': true,
      'maxLength': 120,
      'label': 'Title',
      'labelKey': 'extension.com_example_s070_lifecycle.task.title',
    },
    {
      'name': 'status',
      'type': 'enum',
      'required': true,
      'label': 'Status',
      'labelKey': 'extension.com_example_s070_lifecycle.task.status',
      'enumValues': ['todo', 'doing'],
      'enumLabels': {
        'todo': {
          'label': 'To do',
          'labelKey': 'extension.com_example_s070_lifecycle.task.todo',
        },
        'doing': {
          'label': 'Doing',
          'labelKey': 'extension.com_example_s070_lifecycle.task.doing',
        },
      },
    },
  ],
  'ui': {
    'listColumns': ['title', 'status'],
    'formFields': ['title', 'status'],
    'detailFields': ['title', 'status'],
  },
};

Map<String, dynamic> _assetDefinition() => {
  'name': 'Asset',
  'moduleId': _moduleId,
  'schemaVersion': 1,
  'kind': 'operational',
  'label': 'Asset',
  'labelKey': 'extension.com_example_s070_lifecycle.asset.label',
  'operations': ['read', 'create', 'update', 'delete'],
  'permissions': {
    'read': 'extension.com_example_s070_lifecycle.asset.read',
    'create': 'extension.com_example_s070_lifecycle.asset.create',
    'update': 'extension.com_example_s070_lifecycle.asset.update',
    'delete': 'extension.com_example_s070_lifecycle.asset.delete',
  },
  'fields': [
    {
      'name': 'name',
      'type': 'text',
      'required': true,
      'maxLength': 120,
      'label': 'Name',
      'labelKey': 'extension.com_example_s070_lifecycle.asset.name',
    },
    {
      'name': 'amount',
      'type': 'integer',
      'required': false,
      'label': 'Amount',
      'labelKey': 'extension.com_example_s070_lifecycle.asset.amount',
    },
  ],
  'ui': {
    'listColumns': ['name'],
    'formFields': ['name', 'amount'],
    'detailFields': ['name', 'amount'],
  },
};

class _Fixture {
  _Fixture(this.directory, this.databasePath, this.store);

  final Directory directory;
  final String databasePath;
  LocalExtensionStore store;
}

Future<_Fixture> _openFixture() async {
  final directory = await Directory.systemTemp.createTemp('s070_lifecycle_');
  final databasePath =
      '${directory.path}${Platform.pathSeparator}workspace.sqlite3';
  final store = await LocalExtensionStore.open(
    factory: databaseFactoryFfiNoIsolate,
    path: databasePath,
    enforceLocalIdentity: true,
    singleInstance: false,
  );
  await store.createLocalWorkspace(
    workspaceName: 'S070 lifecycle workspace',
    ownerDisplayName: 'S070 Owner',
    username: _username,
    password: _password,
  );
  await store.authenticateLocalOwner(username: _username, password: _password);
  await store.createExtension(
    moduleId: _moduleId,
    displayName: 'S070 lifecycle fixture',
    description: 'Synthetic lifecycle integration fixture.',
  );
  await store.saveDocType(_taskDefinition());
  await store.saveDocType(_assetDefinition());
  await store.activate(_moduleId);
  return _Fixture(directory, databasePath, store);
}

Future<void> _closeFixture(_Fixture fixture) async {
  fixture.store.signOutLocalOwner();
  await fixture.store.close();
  await fixture.directory.delete(recursive: true);
}

Future<void> _setDocumentStatus(
  _Fixture fixture, {
  required String docTypeName,
  required String recordId,
  required int status,
}) async {
  final database = await databaseFactoryFfiNoIsolate.openDatabase(
    fixture.databasePath,
  );
  final changed = await database.update(
    localRecordsTableName,
    {'document_status': status},
    where: '''record_id = ? AND module_id = ? AND doctype_name = ?
      AND organization_id = ? AND company_id = ? AND branch_id = ?''',
    whereArgs: [
      recordId,
      _moduleId,
      docTypeName,
      _scope.organizationId,
      _scope.companyId,
      _scope.branchId,
    ],
  );
  await database.close();
  if (changed != 1) throw StateError('Lifecycle fixture row was not updated.');
}

Future<void> _pumpUntilFound(WidgetTester tester, Finder finder) async {
  final deadline = Stopwatch()..start();
  while (finder.evaluate().isEmpty &&
      deadline.elapsed < const Duration(seconds: 8)) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 20));
  }
  expect(finder, findsOneWidget);
}

Future<void> _dragTask(WidgetTester tester) async {
  final gesture = await tester.startGesture(
    tester.getCenter(find.byKey(const ValueKey('kanban-card-task-locked'))),
  );
  await tester.pump(const Duration(milliseconds: 600));
  await gesture.moveTo(
    tester.getCenter(find.byKey(const ValueKey('kanban-column-doing'))),
  );
  await tester.pump(const Duration(milliseconds: 100));
  await gesture.up();
  await tester.pump(const Duration(milliseconds: 20));
}

void main() {
  setUpAll(sqfliteFfiInit);

  test(
    'S070-RECORD-LOCK01 trusted update rejects locked documents after reopen',
    () async {
      final fixture = await _openFixture();
      try {
        final record = await fixture.store.createRecord(
          moduleId: _moduleId,
          docTypeName: 'Task',
          scope: _scope,
          recordId: 'task-locked',
          values: const {'title': 'Keep title', 'status': 'todo'},
        );
        await _setDocumentStatus(
          fixture,
          docTypeName: 'Task',
          recordId: record.recordId,
          status: 1,
        );

        await expectLater(
          fixture.store.updateRecord(
            moduleId: _moduleId,
            docTypeName: 'Task',
            recordId: record.recordId,
            scope: _scope,
            expectedRevision: record.revision,
            values: const {'title': 'Unauthorized edit'},
          ),
          throwsA(
            isA<ExtensionStoreException>().having(
              (error) => error.code,
              'code',
              'DOCUMENT_NOT_DRAFT',
            ),
          ),
        );

        fixture.store.signOutLocalOwner();
        await fixture.store.close();
        fixture.store = await LocalExtensionStore.open(
          factory: databaseFactoryFfiNoIsolate,
          path: fixture.databasePath,
          enforceLocalIdentity: true,
          singleInstance: false,
        );
        await fixture.store.authenticateLocalOwner(
          username: _username,
          password: _password,
        );
        final reopened = await fixture.store.getRecord(
          moduleId: _moduleId,
          docTypeName: 'Task',
          recordId: record.recordId,
          scope: _scope,
        );
        expect(reopened?.documentStatus, 1);
        expect(reopened?.revision, record.revision);
        expect(reopened?.values['title'], 'Keep title');
      } finally {
        await _closeFixture(fixture);
      }
    },
  );

  test(
    'S070-DELETE-LOCK01 direct delete cannot bypass a submitted lifecycle lock',
    () async {
      final fixture = await _openFixture();
      try {
        final record = await fixture.store.createRecord(
          moduleId: _moduleId,
          docTypeName: 'Task',
          scope: _scope,
          recordId: 'task-delete-locked',
          values: const {'title': 'Retain submitted task', 'status': 'todo'},
        );
        await _setDocumentStatus(
          fixture,
          docTypeName: 'Task',
          recordId: record.recordId,
          status: 1,
        );

        await expectLater(
          fixture.store.deleteLocalRecord(
            moduleId: _moduleId,
            docTypeName: 'Task',
            recordId: record.recordId,
            scope: _scope,
            expectedRevision: record.revision,
          ),
          throwsA(
            isA<ExtensionStoreException>().having(
              (error) => error.code,
              'code',
              'DOCUMENT_NOT_DRAFT',
            ),
          ),
        );
        final retained = await fixture.store.getRecord(
          moduleId: _moduleId,
          docTypeName: 'Task',
          recordId: record.recordId,
          scope: _scope,
        );
        expect(retained?.documentStatus, 1);
        expect(retained?.revision, record.revision);
      } finally {
        await _closeFixture(fixture);
      }
    },
  );

  testWidgets(
    'S070-KANBAN-LOCK01 Kanban restores a card when lifecycle blocks its move',
    (tester) async {
      final fixture = (await tester.runAsync(_openFixture))!;
      addTearDown(() => tester.runAsync(() => _closeFixture(fixture)));
      final record = (await tester.runAsync(
        () => fixture.store.createRecord(
          moduleId: _moduleId,
          docTypeName: 'Task',
          scope: _scope,
          recordId: 'task-locked',
          values: const {'title': 'Locked task', 'status': 'todo'},
        ),
      ))!;
      await tester.runAsync(
        () => _setDocumentStatus(
          fixture,
          docTypeName: 'Task',
          recordId: record.recordId,
          status: 1,
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DynamicRecordKanbanPage(
              store: fixture.store,
              moduleId: _moduleId,
              definition: DocTypeDefinition.fromJson(_taskDefinition()),
              scope: _scope,
            ),
          ),
        ),
      );
      await _pumpUntilFound(
        tester,
        find.byKey(const ValueKey('kanban-card-task-locked')),
      );
      await _dragTask(tester);
      await _pumpUntilFound(
        tester,
        find.byKey(const ValueKey('kanban-move-error')),
      );

      final after = await tester.runAsync(
        () => fixture.store.getRecord(
          moduleId: _moduleId,
          docTypeName: 'Task',
          recordId: 'task-locked',
          scope: _scope,
        ),
      );
      expect(after?.values['status'], 'todo');
      expect(after?.documentStatus, 1);
      expect(after?.revision, record.revision);
      expect(
        find.byKey(const ValueKey('kanban-card-task-locked')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  test(
    'S070-IMPORT-LOCK01 CSV lifecycle failure rolls back the entire batch',
    () async {
      final fixture = await _openFixture();
      try {
        await fixture.store.createRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          scope: _scope,
          recordId: 'asset-locked',
          values: const {'name': 'Original', 'amount': 1},
        );
        await _setDocumentStatus(
          fixture,
          docTypeName: 'Asset',
          recordId: 'asset-locked',
          status: 1,
        );
        final source = utf8.encode(
          'id,Name,Amount\nasset-new,New,2\nasset-locked,Changed,3',
        );
        final definition = DocTypeDefinition.fromJson(_assetDefinition());
        final preview = await LocalCsvImportService.preview(
          store: fixture.store,
          moduleId: _moduleId,
          definition: definition,
          scope: _scope,
          sourceBytes: source,
          delimiter: CsvImportDelimiter.comma,
          recordIdHeader: 'id',
          mapping: const {'Name': 'name', 'Amount': 'amount'},
          matchMode: CsvImportMatchMode.createOrUpdateByRecordId,
          writableFields: const {'name', 'amount'},
        );
        expect(preview.canApply, isTrue);

        final report = await fixture.store.applyLocalCsvImport(
          preview: preview,
          scope: _scope,
        );
        expect(report.committed, isFalse);
        expect(report.attempted, 2);
        expect(report.succeeded, 0);
        expect(report.failed, 2);
        expect(report.rows.map((row) => row.status), ['ROLLED_BACK', 'FAILED']);
        expect(report.rows.last.errorCode, 'DOCUMENT_NOT_DRAFT');
        expect(
          await fixture.store.getRecord(
            moduleId: _moduleId,
            docTypeName: 'Asset',
            recordId: 'asset-new',
            scope: _scope,
          ),
          isNull,
        );
        final locked = await fixture.store.getRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: 'asset-locked',
          scope: _scope,
        );
        expect(locked?.values, {'name': 'Original', 'amount': 1});
        expect(locked?.revision, 1);
        expect(locked?.documentStatus, 1);
        final history = await LocalRecordRevisionHistoryService(
          fixture.store,
        ).readHistory(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: 'asset-locked',
        );
        expect(history.map((entry) => entry.reason), ['record.create']);
        final events = await LocalAuditTrailService(
          fixture.store,
        ).readRecent(limit: 100);
        expect(
          events.where((event) => event.targetId == 'asset-new'),
          isEmpty,
        );
        expect(
          events
              .where((event) => event.targetId == 'asset-locked')
              .map((event) => event.action),
          ['record.update', 'record.create'],
        );
      } finally {
        await _closeFixture(fixture);
      }
    },
  );
}
