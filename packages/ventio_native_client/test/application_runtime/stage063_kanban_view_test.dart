import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common/sqlite_api.dart' show ConflictAlgorithm;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/application_runtime/dynamic_record_kanban_page.dart';
import 'package:ventio_native_client/src/platform/applications/local_application_service.dart';
import 'package:ventio_native_client/src/records/local_record_field_permissions_repository.dart';
import 'package:ventio_native_client/src/records/local_record_models.dart';

const _moduleId = 'com.example.s063_kanban';
const _scope = RecordScope(
  organizationId: 's063-org',
  companyId: 's063-company',
  branchId: 's063-branch',
);
const _owner = 's063-kanban-owner';
const _password = 'S063-Kanban-Owner-Password-2026!';

Map<String, dynamic> _metadata({bool update = true}) => {
  'name': 'Task',
  'moduleId': _moduleId,
  'schemaVersion': 1,
  'kind': 'operational',
  'label': 'Task',
  'labelKey': 'extension.com_example_s063_kanban.task.label',
  'operations': ['read', 'create', if (update) 'update'],
  'permissions': {
    'read': 'extension.com_example_s063_kanban.task.read',
    'create': 'extension.com_example_s063_kanban.task.create',
    if (update) 'update': 'extension.com_example_s063_kanban.task.update',
  },
  'fields': [
    {
      'name': 'title',
      'type': 'text',
      'required': true,
      'maxLength': 120,
      'label': 'Title',
      'labelKey': 'extension.com_example_s063_kanban.task.title',
    },
    {
      'name': 'status',
      'type': 'enum',
      'required': true,
      'label': 'Status',
      'labelKey': 'extension.com_example_s063_kanban.task.status',
      'enumValues': ['todo', 'doing', 'done'],
      'enumLabels': {
        'todo': {
          'label': 'To do',
          'labelKey': 'extension.com_example_s063_kanban.task.todo',
        },
        'doing': {
          'label': 'Doing',
          'labelKey': 'extension.com_example_s063_kanban.task.doing',
        },
        'done': {
          'label': 'Done',
          'labelKey': 'extension.com_example_s063_kanban.task.done',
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

Future<LocalExtensionStore> _openStore(String path) => LocalExtensionStore.open(
  factory: databaseFactoryFfiNoIsolate,
  path: path,
  enforceLocalIdentity: true,
  singleInstance: false,
);

Future<void> _prepare(LocalExtensionStore store) async {
  await store.createLocalWorkspace(
    workspaceName: 'S063 Kanban workspace',
    ownerDisplayName: 'S063 Kanban Owner',
    username: _owner,
    password: _password,
  );
  await store.authenticateLocalOwner(username: _owner, password: _password);
  await store.createExtension(
    moduleId: _moduleId,
    displayName: 'S063 Kanban',
    description: 'Synthetic S063 Kanban fixture.',
  );
  await store.saveDocType(_metadata());
  await store.activate(_moduleId);
  await LocalApplicationService(store).createRecord(
    moduleId: _moduleId,
    docTypeName: 'Task',
    scope: _scope,
    recordId: 'task-1',
    values: {'title': 'Prepare release', 'status': 'todo'},
  );
  await LocalApplicationService(store).createRecord(
    moduleId: _moduleId,
    docTypeName: 'Task',
    scope: const RecordScope(
      organizationId: 's063-org',
      companyId: 's063-company',
      branchId: 'other-branch',
    ),
    recordId: 'task-hidden-branch',
    values: {'title': 'Hidden branch task', 'status': 'todo'},
  );
}

Future<({Directory directory, LocalExtensionStore store})>
_openFixture() async {
  final directory = await Directory.systemTemp.createTemp('s063-kanban-');
  final store = await _openStore('${directory.path}/kanban.sqlite');
  await _prepare(store);
  return (directory: directory, store: store);
}

Future<void> _closeFixture(
  WidgetTester tester,
  ({Directory directory, LocalExtensionStore store}) fixture,
) async {
  await tester.runAsync(() async {
    fixture.store.signOutLocalOwner();
    await fixture.store.close();
    await fixture.directory.delete(recursive: true);
  });
}

Future<void> _pumpUntilFound(
  WidgetTester tester,
  Finder finder, {
  String reason = 'The Kanban view did not finish loading.',
}) async {
  final deadline = Stopwatch()..start();
  while (finder.evaluate().isEmpty &&
      deadline.elapsed < const Duration(seconds: 8)) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 20));
  }
  expect(finder, findsOneWidget, reason: reason);
}

Future<LocalExtensionRecord?> _readRecord(
  WidgetTester tester,
  LocalExtensionStore store,
) => tester.runAsync<LocalExtensionRecord?>(
  () => LocalApplicationService(store).getRecord(
    moduleId: _moduleId,
    docTypeName: 'Task',
    recordId: 'task-1',
    scope: _scope,
  ),
);

Future<void> _pumpUntilStatus(
  WidgetTester tester,
  LocalExtensionStore store,
  String status,
) async {
  final deadline = Stopwatch()..start();
  LocalExtensionRecord? record;
  while (deadline.elapsed < const Duration(seconds: 8)) {
    record = await _readRecord(tester, store);
    if (record?.values['status'] == status) break;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 20));
  }
  expect(record?.values['status'], status);
}

Future<void> _dragCard(
  WidgetTester tester,
  String recordId,
  String value,
) async {
  final gesture = await tester.startGesture(
    tester.getCenter(find.byKey(ValueKey('kanban-card-$recordId'))),
  );
  await tester.pump(const Duration(milliseconds: 600));
  await gesture.moveTo(
    tester.getCenter(find.byKey(ValueKey('kanban-column-$value'))),
  );
  await tester.pump(const Duration(milliseconds: 100));
  await gesture.up();
  await tester.pump(const Duration(milliseconds: 20));
}

void main() {
  setUpAll(sqfliteFfiInit);

  group('S063 Kanban view', () {
    testWidgets(
      'S063-KANBAN-BOARD01 renders metadata enum columns and projected cards',
      (tester) async {
        final fixture = (await tester.runAsync(_openFixture))!;
        addTearDown(() => _closeFixture(tester, fixture));

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: DynamicRecordKanbanPage(
                store: fixture.store,
                moduleId: _moduleId,
                definition: DocTypeDefinition.fromJson(_metadata()),
                scope: _scope,
              ),
            ),
          ),
        );
        await _pumpUntilFound(
          tester,
          find.byKey(const ValueKey('kanban-card-task-1')),
        );

        expect(
          find.byKey(const ValueKey('kanban-heading-todo')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('kanban-heading-doing')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('kanban-heading-done')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('kanban-card-task-1')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('kanban-card-task-hidden-branch')),
          findsNothing,
        );
        expect(find.text('Prepare release'), findsOneWidget);
        expect(find.text('Hidden branch task'), findsNothing);
      },
    );

    testWidgets(
      'S063-KANBAN-MOVE01 persists an allowed drag through local service',
      (tester) async {
        final fixture = (await tester.runAsync(_openFixture))!;
        addTearDown(() => _closeFixture(tester, fixture));
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: DynamicRecordKanbanPage(
                store: fixture.store,
                moduleId: _moduleId,
                definition: DocTypeDefinition.fromJson(_metadata()),
                scope: _scope,
              ),
            ),
          ),
        );
        await _pumpUntilFound(
          tester,
          find.byKey(const ValueKey('kanban-card-task-1')),
        );

        await _dragCard(tester, 'task-1', 'doing');
        await _pumpUntilStatus(tester, fixture.store, 'doing');
        final record = await _readRecord(tester, fixture.store);
        expect(record?.values['status'], 'doing');
        expect(record?.revision, 2);
        expect(
          find.byKey(const ValueKey('kanban-card-task-1')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('kanban-column-doing')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'S063-KANBAN-STALE01 rejects stale drag and restores original column',
      (tester) async {
        final fixture = (await tester.runAsync(_openFixture))!;
        addTearDown(() => _closeFixture(tester, fixture));
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: DynamicRecordKanbanPage(
                store: fixture.store,
                moduleId: _moduleId,
                definition: DocTypeDefinition.fromJson(_metadata()),
                scope: _scope,
              ),
            ),
          ),
        );
        await _pumpUntilFound(
          tester,
          find.byKey(const ValueKey('kanban-card-task-1')),
        );
        await tester.runAsync(
          () => LocalApplicationService(fixture.store).updateRecord(
            moduleId: _moduleId,
            docTypeName: 'Task',
            recordId: 'task-1',
            scope: _scope,
            expectedRevision: 1,
            values: {'title': 'Changed elsewhere'},
          ),
        );

        await _dragCard(tester, 'task-1', 'doing');

        await _pumpUntilFound(
          tester,
          find.byKey(const ValueKey('kanban-move-error')),
          reason: 'A stale move did not report that the board was refreshed.',
        );
        expect(
          find.byKey(const ValueKey('kanban-card-task-1')),
          findsOneWidget,
        );
        final record = await _readRecord(tester, fixture.store);
        expect(record?.values['status'], 'todo');
        expect(record?.values['title'], 'Changed elsewhere');
        expect(record?.revision, 2);
      },
    );

    testWidgets(
      'S063-KANBAN-STATUS01 hides board when status field is not readable',
      (tester) async {
        final directory = (await tester.runAsync(
          () => Directory.systemTemp.createTemp('s063-kanban-'),
        ))!;
        final store = (await tester.runAsync(
          () => _openStore('${directory.path}/kanban.sqlite'),
        ))!;
        addTearDown(() async {
          await tester.runAsync(() async {
            store.signOutLocalOwner();
            await store.close();
            await directory.delete(recursive: true);
          });
        });
        await tester.runAsync(() async {
          await _prepare(store);
          final reader = await store.createLocalUser(
            username: 's063-kanban-reader',
            displayName: 'S063 Kanban Reader',
            password: 'S063-Kanban-Reader-Password-2026!',
          );
          final role = await store.createLocalRole(name: 'S063 Kanban Reader');
          await store.assignLocalRole(
            userId: reader.userId,
            roleId: role.roleId,
          );
          await store.setLocalRolePermission(
            roleId: role.roleId,
            permission: 'platform.records.read',
            effect: LocalPermissionEffect.allow,
          );
          final workspace = await store.getLocalWorkspaceInfo();
          final database = await databaseFactoryFfiNoIsolate.openDatabase(
            '${directory.path}/kanban.sqlite',
          );
          await database.insert(
            localRecordFieldPoliciesTableName,
            {
              'workspace_id': workspace!.workspaceId,
              'role_id': role.roleId,
              'module_id': _moduleId,
              'doctype_name': 'Task',
              'field_path': 'status',
              'operation': 'read',
              'effect': 'DENY',
            },
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
          await database.close();
          await store.internalAuthenticateLocalUser(
            username: 's063-kanban-reader',
            password: 'S063-Kanban-Reader-Password-2026!',
          );
        });

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: DynamicRecordKanbanPage(
                store: store,
                moduleId: _moduleId,
                definition: DocTypeDefinition.fromJson(_metadata()),
                scope: _scope,
              ),
            ),
          ),
        );
        await _pumpUntilFound(
          tester,
          find.byKey(const Key('kanban-unavailable')),
        );
        expect(find.byKey(const ValueKey('kanban-card-task-1')), findsNothing);
        expect(find.byKey(const ValueKey('kanban-heading-todo')), findsNothing);
      },
    );
  });
}
