// S070 lifecycle integration coverage for local detail actions, S063 Kanban,
// and S068 CSV import.
// Authored source only; NOT_RUN under D-W02-003.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/application_runtime/dynamic_record_details_page.dart';
import 'package:ventio_native_client/src/application_runtime/dynamic_record_kanban_page.dart';
import 'package:ventio_native_client/src/platform/audit/local_audit_trail_service.dart';
import 'package:ventio_native_client/src/platform/records/local_record_revision_history_service.dart';
import 'package:ventio_native_client/src/records/local_csv_import_dialog.dart';
import 'package:ventio_native_client/src/records/local_record_field_permissions_repository.dart';

const _moduleId = 'com.example.s070_lifecycle';
const _username = 's070_lifecycle_owner';
const _password = 'S070-document-lifecycle-owner-password';
const _scope = RecordScope(
  organizationId: 's070-org',
  companyId: 's070-company',
  branchId: 's070-branch',
);

Map<String, dynamic> _documentLifecycle() => {
  'stateField': 'documentState',
  'initialState': 'draft',
  'states': [
    {'id': 'draft', 'mutable': true, 'deletable': true},
    {'id': 'submitted', 'mutable': false, 'deletable': false},
    {'id': 'cancelled', 'mutable': false, 'deletable': false},
    {'id': 'archived', 'mutable': false, 'deletable': false},
  ],
  'transitions': [
    {
      'id': 'submit',
      'from': 'draft',
      'to': 'submitted',
      'permission': 'extension.com_example_s070_lifecycle.document.submit',
    },
    {
      'id': 'cancel',
      'from': 'submitted',
      'to': 'cancelled',
      'permission': 'extension.com_example_s070_lifecycle.document.cancel',
    },
    {
      'id': 'archive',
      'from': 'cancelled',
      'to': 'archived',
      'permission': 'extension.com_example_s070_lifecycle.document.archive',
    },
  ],
};

Map<String, dynamic> _taskDefinition() => {
  'name': 'Task',
  'moduleId': _moduleId,
  'schemaVersion': 1,
  'kind': 'operational',
  'label': 'Task',
  'labelKey': 'extension.com_example_s070_lifecycle.task.label',
  'operations': ['read', 'create', 'update', 'delete'],
  'documentLifecycle': _documentLifecycle(),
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
    {
      'name': 'documentState',
      'type': 'enum',
      'required': true,
      'readOnly': true,
      'default': 'draft',
      'label': 'Document state',
      'labelKey': 'extension.com_example_s070_lifecycle.task.document_state',
      'enumValues': ['draft', 'submitted', 'cancelled', 'archived'],
      'enumLabels': {
        'draft': {
          'label': 'Draft',
          'labelKey': 'extension.com_example_s070_lifecycle.task.draft',
        },
        'submitted': {
          'label': 'Submitted',
          'labelKey': 'extension.com_example_s070_lifecycle.task.submitted',
        },
        'cancelled': {
          'label': 'Cancelled',
          'labelKey': 'extension.com_example_s070_lifecycle.task.cancelled',
        },
        'archived': {
          'label': 'Archived',
          'labelKey': 'extension.com_example_s070_lifecycle.task.archived',
        },
      },
    },
  ],
  'ui': {
    'listColumns': ['title', 'status'],
    'formFields': ['title', 'status', 'documentState'],
    'detailFields': ['title', 'status', 'documentState'],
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
  'documentLifecycle': _documentLifecycle(),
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
    {
      'name': 'documentState',
      'type': 'enum',
      'required': true,
      'readOnly': true,
      'default': 'draft',
      'label': 'Document state',
      'labelKey': 'extension.com_example_s070_lifecycle.asset.document_state',
      'enumValues': ['draft', 'submitted', 'cancelled', 'archived'],
      'enumLabels': {
        'draft': {
          'label': 'Draft',
          'labelKey': 'extension.com_example_s070_lifecycle.asset.draft',
        },
        'submitted': {
          'label': 'Submitted',
          'labelKey': 'extension.com_example_s070_lifecycle.asset.submitted',
        },
        'cancelled': {
          'label': 'Cancelled',
          'labelKey': 'extension.com_example_s070_lifecycle.asset.cancelled',
        },
        'archived': {
          'label': 'Archived',
          'labelKey': 'extension.com_example_s070_lifecycle.asset.archived',
        },
      },
    },
  ],
  'ui': {
    'listColumns': ['name'],
    'formFields': ['name', 'amount', 'documentState'],
    'detailFields': ['name', 'amount', 'documentState'],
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

Future<LocalExtensionRecord> _submitDocument(
  LocalExtensionStore store, {
  required String docTypeName,
  required String recordId,
  required int expectedRevision,
}) => store.transitionDocument(
  moduleId: _moduleId,
  docTypeName: docTypeName,
  recordId: recordId,
  scope: _scope,
  transitionId: 'submit',
  expectedRevision: expectedRevision,
);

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

Future<void> _pumpDetailsPage(
  WidgetTester tester,
  _Fixture fixture,
  LocalExtensionRecord record,
) async {
  await tester.runAsync(
    () => tester.pumpWidget(
      MaterialApp(
        home: DynamicRecordDetailsPage(
          store: fixture.store,
          moduleId: _moduleId,
          definition: DocTypeDefinition.fromJson(_taskDefinition()),
          scope: _scope,
          record: record,
          attachmentServiceFactory: (_) async =>
              throw StateError('Attachments are outside this lifecycle test.'),
        ),
      ),
    ),
  );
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
        expect(record.values['documentState'], 'draft');
        final submitted = await _submitDocument(
          fixture.store,
          docTypeName: 'Task',
          recordId: record.recordId,
          expectedRevision: record.revision,
        );
        expect(submitted.values['documentState'], 'submitted');
        expect(submitted.revision, record.revision + 1);
        final audit = await LocalAuditTrailService(
          fixture.store,
        ).readRecent(limit: 100);
        expect(
          audit
              .where(
                (event) =>
                    event.targetKind == 'record' &&
                    event.action == 'record.update',
              )
              .map((event) => event.action)
              .first,
          'record.update',
        );
        final history = await LocalRecordRevisionHistoryService(fixture.store)
            .readHistory(
              moduleId: _moduleId,
              docTypeName: 'Task',
              recordId: record.recordId,
            );
        expect(history.first.reason, 'record.update');
        expect(history.first.changes, hasLength(1));
        expect(history.first.changes.single.fieldPath, 'documentState');
        expect(history.first.changes.single.beforeValue, 'draft');
        expect(history.first.changes.single.afterValue, 'submitted');

        await expectLater(
          fixture.store.transitionDocument(
            moduleId: _moduleId,
            docTypeName: 'Task',
            recordId: record.recordId,
            scope: _scope,
            transitionId: 'submit',
            expectedRevision: submitted.revision,
          ),
          throwsA(
            isA<ExtensionStoreException>().having(
              (error) => error.code,
              'code',
              'DOCUMENT_TRANSITION_NOT_ALLOWED',
            ),
          ),
        );
        await expectLater(
          fixture.store.transitionDocument(
            moduleId: _moduleId,
            docTypeName: 'Task',
            recordId: record.recordId,
            scope: _scope,
            transitionId: 'cancel',
            expectedRevision: record.revision,
          ),
          throwsA(
            isA<ExtensionStoreException>().having(
              (error) => error.code,
              'code',
              'REVISION_CONFLICT',
            ),
          ),
        );
        final cancelled = await fixture.store.transitionDocument(
          moduleId: _moduleId,
          docTypeName: 'Task',
          recordId: record.recordId,
          scope: _scope,
          transitionId: 'cancel',
          expectedRevision: submitted.revision,
        );
        expect(cancelled.values['documentState'], 'cancelled');
        expect(cancelled.revision, submitted.revision + 1);

        await expectLater(
          fixture.store.updateRecord(
            moduleId: _moduleId,
            docTypeName: 'Task',
            recordId: record.recordId,
            scope: _scope,
            expectedRevision: cancelled.revision,
            values: const {'title': 'Unauthorized edit'},
          ),
          throwsA(
            isA<ExtensionStoreException>().having(
              (error) => error.code,
              'code',
              'DOCUMENT_NOT_MUTABLE',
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
        expect(reopened?.values['documentState'], 'cancelled');
        expect(reopened?.revision, cancelled.revision);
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
        final submitted = await _submitDocument(
          fixture.store,
          docTypeName: 'Task',
          recordId: record.recordId,
          expectedRevision: record.revision,
        );

        await expectLater(
          fixture.store.deleteLocalRecord(
            moduleId: _moduleId,
            docTypeName: 'Task',
            recordId: record.recordId,
            scope: _scope,
            expectedRevision: submitted.revision,
          ),
          throwsA(
            isA<ExtensionStoreException>().having(
              (error) => error.code,
              'code',
              'DOCUMENT_DELETE_NOT_ALLOWED',
            ),
          ),
        );
        final retained = await fixture.store.getRecord(
          moduleId: _moduleId,
          docTypeName: 'Task',
          recordId: record.recordId,
          scope: _scope,
        );
        expect(retained?.values['documentState'], 'submitted');
        expect(retained?.revision, submitted.revision);
      } finally {
        await _closeFixture(fixture);
      }
    },
  );

  test(
    'S070-PERMISSION01 transitions require the declared edge permission',
    () async {
      final fixture = await _openFixture();
      try {
        final record = await fixture.store.createRecord(
          moduleId: _moduleId,
          docTypeName: 'Task',
          scope: _scope,
          recordId: 'task-permission',
          values: const {'title': 'Permission check', 'status': 'todo'},
        );
        final member = await fixture.store.createLocalUser(
          username: 's070_lifecycle_member',
          displayName: 'S070 Member',
          password: 'S070-member-password',
        );
        final role = await fixture.store.createLocalRole(
          name: 'S070 Record Updater',
        );
        await fixture.store.assignLocalRole(
          userId: member.userId,
          roleId: role.roleId,
        );
        await fixture.store.setLocalRolePermission(
          roleId: role.roleId,
          permission: 'platform.records.update',
          effect: LocalPermissionEffect.allow,
        );
        await fixture.store.setLocalRecordPolicy(
          roleId: role.roleId,
          moduleId: _moduleId,
          docTypeName: 'Task',
          operation: 'update',
          effect: 'ALLOW',
          predicate: const {'op': 'true'},
        );
        fixture.store.signOutLocalOwner();
        await fixture.store.internalAuthenticateLocalUser(
          username: 's070_lifecycle_member',
          password: 'S070-member-password',
        );

        await expectLater(
          fixture.store.transitionDocument(
            moduleId: _moduleId,
            docTypeName: 'Task',
            recordId: record.recordId,
            scope: _scope,
            transitionId: 'submit',
            expectedRevision: record.revision,
          ),
          throwsA(
            isA<ExtensionStoreException>().having(
              (error) => error.code,
              'code',
              'LOCAL_PERMISSION_DENIED',
            ),
          ),
        );

        fixture.store.signOutLocalOwner();
        await fixture.store.authenticateLocalOwner(
          username: _username,
          password: _password,
        );
        final unchanged = await fixture.store.getRecord(
          moduleId: _moduleId,
          docTypeName: 'Task',
          recordId: record.recordId,
          scope: _scope,
        );
        expect(unchanged?.values['documentState'], 'draft');
        expect(unchanged?.revision, record.revision);
      } finally {
        await _closeFixture(fixture);
      }
    },
  );

  test(
    'S070-ROLLBACK01 failed history append rolls back state and audit together',
    () async {
      final fixture = await _openFixture();
      try {
        final record = await fixture.store.createRecord(
          moduleId: _moduleId,
          docTypeName: 'Task',
          scope: _scope,
          recordId: 'task-transition-rollback',
          values: const {'title': 'Keep draft', 'status': 'todo'},
        );
        final database = await databaseFactoryFfiNoIsolate.openDatabase(
          fixture.databasePath,
        );
        await database.execute('''
          CREATE TRIGGER fail_s070_revision_append
          BEFORE INSERT ON local_record_revision_history
          BEGIN
            SELECT RAISE(ABORT, 'S070 revision history fault');
          END
        ''');
        await database.close();

        await expectLater(
          _submitDocument(
            fixture.store,
            docTypeName: 'Task',
            recordId: record.recordId,
            expectedRevision: record.revision,
          ),
          throwsA(isA<Exception>()),
        );
        final unchanged = await fixture.store.getRecord(
          moduleId: _moduleId,
          docTypeName: 'Task',
          recordId: record.recordId,
          scope: _scope,
        );
        expect(unchanged?.values['documentState'], 'draft');
        expect(unchanged?.revision, record.revision);
        final history = await LocalRecordRevisionHistoryService(fixture.store)
            .readHistory(
              moduleId: _moduleId,
              docTypeName: 'Task',
              recordId: record.recordId,
            );
        expect(history.map((entry) => entry.reason), ['record.create']);
        final events = await LocalAuditTrailService(
          fixture.store,
        ).readRecent(limit: 100);
        expect(
          events
              .where(
                (event) =>
                    event.targetKind == 'record' &&
                    event.action == 'record.create',
              )
              .map((event) => event.action),
          ['record.create'],
        );
      } finally {
        await _closeFixture(fixture);
      }
    },
  );

  testWidgets(
    'S070-UI01 detail action applies an allowed local transition and refreshes',
    (tester) async {
      final fixture = (await tester.runAsync(_openFixture))!;
      addTearDown(() => tester.runAsync(() => _closeFixture(fixture)));
      final record = (await tester.runAsync(
        () => fixture.store.createRecord(
          moduleId: _moduleId,
          docTypeName: 'Task',
          scope: _scope,
          recordId: 'task-ui-transition',
          values: const {'title': 'UI transition', 'status': 'todo'},
        ),
      ))!;

      await _pumpDetailsPage(tester, fixture, record);
      final submit = find.byKey(
        const ValueKey('document-lifecycle-transition:submit'),
      );
      await _pumpUntilFound(tester, submit);
      await tester.runAsync(() => tester.tap(submit));
      final cancel = find.byKey(
        const ValueKey('document-lifecycle-transition:cancel'),
      );
      await _pumpUntilFound(tester, cancel);

      final latest = await tester.runAsync(
        () => fixture.store.getRecord(
          moduleId: _moduleId,
          docTypeName: 'Task',
          recordId: record.recordId,
          scope: _scope,
        ),
      );
      expect(latest?.values['documentState'], 'submitted');
      expect(latest?.revision, record.revision + 1);
      expect(submit, findsNothing);
      expect(cancel, findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'S070-UI02 detail actions hide transitions without edge permission',
    (tester) async {
      final fixture = (await tester.runAsync(_openFixture))!;
      addTearDown(() => tester.runAsync(() => _closeFixture(fixture)));
      final record = (await tester.runAsync(
        () => fixture.store.createRecord(
          moduleId: _moduleId,
          docTypeName: 'Task',
          scope: _scope,
          recordId: 'task-ui-permission',
          values: const {'title': 'UI permission', 'status': 'todo'},
        ),
      ))!;
      final member = await tester.runAsync(
        () => fixture.store.createLocalUser(
          username: 's070_ui_member',
          displayName: 'S070 UI Member',
          password: 'S070-UI-member-password',
        ),
      );
      final role = await tester.runAsync(
        () => fixture.store.createLocalRole(name: 'S070 UI Reader Updater'),
      );
      final memberUser = member!;
      final memberRole = role!;
      await tester.runAsync(() async {
        await fixture.store.assignLocalRole(
          userId: memberUser.userId,
          roleId: memberRole.roleId,
        );
        await fixture.store.setLocalRolePermission(
          roleId: memberRole.roleId,
          permission: 'platform.extensions.read',
          effect: LocalPermissionEffect.allow,
        );
        await fixture.store.setLocalRolePermission(
          roleId: memberRole.roleId,
          permission: 'platform.records.read',
          effect: LocalPermissionEffect.allow,
        );
        await fixture.store.setLocalRolePermission(
          roleId: memberRole.roleId,
          permission: 'platform.records.update',
          effect: LocalPermissionEffect.allow,
        );
        for (final operation in ['read', 'update']) {
          await fixture.store.setLocalRecordPolicy(
            roleId: memberRole.roleId,
            moduleId: _moduleId,
            docTypeName: 'Task',
            operation: operation,
            effect: 'ALLOW',
            predicate: const {'op': 'true'},
          );
        }
        // Seed the owner-controlled field projection needed to display the
        // record title and lifecycle state; keep the edge permission absent.
        final database = await databaseFactoryFfiNoIsolate.openDatabase(
          fixture.databasePath,
          options: OpenDatabaseOptions(singleInstance: false),
        );
        try {
          for (final fieldPath in ['title', 'documentState']) {
            await database.insert(localRecordFieldPoliciesTableName, {
              'workspace_id':
                  fixture.store.authenticatedLocalSession!.workspaceId,
              'role_id': memberRole.roleId,
              'module_id': _moduleId,
              'doctype_name': 'Task',
              'field_path': fieldPath,
              'operation': 'read',
              'effect': 'ALLOW',
            });
          }
        } finally {
          await database.close();
        }
        fixture.store.signOutLocalOwner();
        await fixture.store.internalAuthenticateLocalUser(
          username: 's070_ui_member',
          password: 'S070-UI-member-password',
        );
      });

      await _pumpDetailsPage(tester, fixture, record);
      await _pumpUntilFound(tester, find.text('UI permission'));
      expect(
        find.byKey(const ValueKey('document-lifecycle-transition:submit')),
        findsNothing,
      );
      final latest = await tester.runAsync(
        () => fixture.store.getRecord(
          moduleId: _moduleId,
          docTypeName: 'Task',
          recordId: record.recordId,
          scope: _scope,
        ),
      );
      expect(latest?.values['documentState'], 'draft');
      expect(latest?.revision, record.revision);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'S070-UI03 stale detail transition reloads current state safely',
    (tester) async {
      final fixture = (await tester.runAsync(_openFixture))!;
      addTearDown(() => tester.runAsync(() => _closeFixture(fixture)));
      final record = (await tester.runAsync(
        () => fixture.store.createRecord(
          moduleId: _moduleId,
          docTypeName: 'Task',
          scope: _scope,
          recordId: 'task-ui-stale',
          values: const {'title': 'UI stale transition', 'status': 'todo'},
        ),
      ))!;
      await _pumpDetailsPage(tester, fixture, record);
      final submit = find.byKey(
        const ValueKey('document-lifecycle-transition:submit'),
      );
      await _pumpUntilFound(tester, submit);

      await tester.runAsync(
        () => _submitDocument(
          fixture.store,
          docTypeName: 'Task',
          recordId: record.recordId,
          expectedRevision: record.revision,
        ),
      );
      await tester.runAsync(() => tester.tap(submit));
      final cancel = find.byKey(
        const ValueKey('document-lifecycle-transition:cancel'),
      );
      await _pumpUntilFound(tester, cancel);
      await _pumpUntilFound(tester, find.textContaining('record changed'));

      final latest = await tester.runAsync(
        () => fixture.store.getRecord(
          moduleId: _moduleId,
          docTypeName: 'Task',
          recordId: record.recordId,
          scope: _scope,
        ),
      );
      expect(latest?.values['documentState'], 'submitted');
      expect(latest?.revision, record.revision + 1);
      expect(submit, findsNothing);
      expect(cancel, findsOneWidget);
      expect(tester.takeException(), isNull);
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
      final submitted = await tester.runAsync(
        () => _submitDocument(
          fixture.store,
          docTypeName: 'Task',
          recordId: record.recordId,
          expectedRevision: record.revision,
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
      expect(after?.values['documentState'], 'submitted');
      expect(after?.revision, submitted?.revision);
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
        final submitted = await _submitDocument(
          fixture.store,
          docTypeName: 'Asset',
          recordId: 'asset-locked',
          expectedRevision: 1,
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
        expect(report.rows.last.errorCode, 'DOCUMENT_NOT_MUTABLE');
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
        expect(locked?.values, {
          'name': 'Original',
          'amount': 1,
          'documentState': 'submitted',
        });
        expect(locked?.revision, submitted.revision);
        expect(locked?.values['documentState'], 'submitted');
        final history = await LocalRecordRevisionHistoryService(fixture.store)
            .readHistory(
              moduleId: _moduleId,
              docTypeName: 'Asset',
              recordId: 'asset-locked',
            );
        expect(history.map((entry) => entry.reason), [
          'record.update',
          'record.create',
        ]);
        final events = await LocalAuditTrailService(
          fixture.store,
        ).readRecent(limit: 100);
        expect(
          events.where(
            (event) =>
                event.targetKind == 'record' && event.action == 'record.create',
          ),
          hasLength(1),
        );
        expect(
          events
              .where((event) => event.targetKind == 'record')
              .map((event) => event.action),
          ['record.update', 'record.create'],
        );
      } finally {
        await _closeFixture(fixture);
      }
    },
  );
}
