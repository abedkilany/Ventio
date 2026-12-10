import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/application_runtime/dynamic_record_tree_page.dart';
import 'package:ventio_native_client/src/local_data/local_store_contracts.dart';
import 'package:ventio_native_client/src/platform/applications/local_application_service.dart';
import 'package:ventio_native_client/src/records/local_record_models.dart';

const _treeModule = 'com.example.s066_tree';
const _treeScope = RecordScope(
  organizationId: 's066-org',
  companyId: 's066-company',
  branchId: 's066-branch',
);
const _treeOwner = 's066-tree-owner';
const _treePassword = 'S066-Tree-Owner-Password-2026!';
const _treeReader = 's066-tree-reader';
const _treeReaderPassword = 'S066-Tree-Reader-Password-2026!';

Map<String, dynamic> _treeMetadata() => {
  'name': 'Category',
  'moduleId': _treeModule,
  'schemaVersion': 1,
  'kind': 'operational',
  'label': 'Category',
  'labelKey': 'extension.com_example_s066_tree.category.label',
  'hierarchy': {'parentField': 'parent', 'maxDepth': 8},
  'operations': ['read', 'create', 'update'],
  'permissions': {
    'read': 'extension.com_example_s066_tree.category.read',
    'create': 'extension.com_example_s066_tree.category.create',
    'update': 'extension.com_example_s066_tree.category.update',
  },
  'fields': [
    {
      'name': 'title',
      'type': 'text',
      'required': true,
      'maxLength': 100,
      'label': 'Title',
      'labelKey': 'extension.com_example_s066_tree.category.title',
    },
    {
      'name': 'parent',
      'type': 'reference',
      'referenceTo': 'Category',
      'required': false,
      'label': 'Parent',
      'labelKey': 'extension.com_example_s066_tree.category.parent',
    },
  ],
  'ui': {
    'listColumns': ['title'],
    'formFields': ['title', 'parent'],
    'detailFields': ['title', 'parent'],
  },
};

DocTypeDefinition _treeDefinition() =>
    DocTypeDefinition.fromJson(_treeMetadata());

Future<LocalExtensionStore> _openTreeStore(String path) =>
    LocalExtensionStore.open(
      factory: databaseFactoryFfiNoIsolate,
      path: path,
      enforceLocalIdentity: true,
      singleInstance: false,
    );

Future<void> _prepareTreeWorkspace(LocalExtensionStore store) async {
  await store.createLocalWorkspace(
    workspaceName: 'S066 tree workspace',
    ownerDisplayName: 'S066 Tree Owner',
    username: _treeOwner,
    password: _treePassword,
  );
  await store.authenticateLocalOwner(
    username: _treeOwner,
    password: _treePassword,
  );
  await store.createExtension(
    moduleId: _treeModule,
    displayName: 'S066 Tree',
    description: 'Synthetic hierarchy fixture for S066 tree behavior tests.',
  );
  await store.saveDocType(_treeMetadata());
  await store.activate(_treeModule);
}

Future<void> _addTreeRecord(
  LocalExtensionStore store, {
  required String id,
  required String title,
  String? parent,
}) async {
  await LocalApplicationService(store).createRecord(
    moduleId: _treeModule,
    docTypeName: 'Category',
    scope: _treeScope,
    recordId: id,
    values: {'title': title, 'parent': parent},
  );
}

Future<void> _pumpUntilFound(WidgetTester tester, Finder finder) async {
  for (var attempt = 0; attempt < 80; attempt++) {
    if (finder.evaluate().isNotEmpty) return;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 25)),
    );
    await tester.pump(const Duration(milliseconds: 25));
  }
  expect(finder, findsOneWidget);
}

Future<void> _pumpTree(WidgetTester tester, LocalExtensionStore store) async {
  await tester.pumpWidget(
    MaterialApp(
      home: DynamicRecordTreePage(
        store: store,
        moduleId: _treeModule,
        definition: _treeDefinition(),
        scope: _treeScope,
      ),
    ),
  );
  await _pumpUntilFound(tester, find.text('Root'));
}

void main() {
  setUpAll(sqfliteFfiInit);

  final runtime = File('lib/src/application_runtime/dynamic_record_tree_page.dart');
  final records = File('lib/src/records/local_record_repository.dart');

  test('S066-TREE-IDENTITY-001 uses the declared typed hierarchy field', () {
    final source = runtime.readAsStringSync();
    expect(source, contains('widget.definition.hierarchy!.parentField'));
    expect(source, contains("'field': _parentField"));
    expect(source, contains("'op': 'eq'"));
    expect(source, contains("'op': 'isNull'"));
    expect(source, isNot(contains('hardcodedParentField')));
  });

  test('S066-TREE-IDENTITY-002 loads children only after expansion', () {
    final source = runtime.readAsStringSync();
    expect(source, contains('Future<void> _toggle('));
    expect(source, contains('Future<_TreeBranch> _queryBranch('));
    expect(source, contains(': () => _toggle(record)'));
    expect(source, contains("_branches[record.recordId]?.expanded == true"));
  });

  test('S066-TREE-IDENTITY-003 bounds each branch query and paginates', () {
    final source = runtime.readAsStringSync();
    expect(source, contains('const _treePageSize = 50;'));
    expect(source, contains('limit: _treePageSize + 1'));
    expect(source, contains('offset: branch.offset'));
    expect(source, contains("ValueKey('tree-more-"));
  });

  test('S066-TREE-IDENTITY-004 delegates move authorization and cycle checks', () {
    final pageSource = runtime.readAsStringSync();
    final repositorySource = records.readAsStringSync();
    expect(pageSource, contains('listHierarchyParentCandidates('));
    expect(pageSource, contains('expectedRevision: record.revision'));
    expect(pageSource, contains('values: {_parentField:'));
    expect(repositorySource, contains("'HIERARCHY_CYCLE'"));
    expect(repositorySource, contains('_validateHierarchyCandidate('));
  });

  test('S066-TREE-IDENTITY-005 fails closed when parent access is unavailable', () {
    final source = runtime.readAsStringSync();
    expect(source, contains('if (!readable.contains(_parentField))'));
    expect(source, contains("_error = 'This tree is not available.'"));
    expect(source, contains("'This branch is not available.'"));
  });

  test('S066-TREE-IDENTITY-006 exposes stable selection and move controls', () {
    final source = runtime.readAsStringSync();
    expect(source, contains("ValueKey('tree-node-"));
    expect(source, contains("ValueKey('tree-move-selected')"));
    expect(source, contains("'tree-move-to-root'"));
  });

  testWidgets(
    'S066-BEHAVIOR-001 expands and collapses a multi-depth authorized tree',
    (tester) async {
      final temporary = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('s066-tree-'),
      ))!;
      final store = (await tester.runAsync(
        () => _openTreeStore('${temporary.path}/tree.sqlite'),
      ))!;
      addTearDown(() async {
        await tester.runAsync(() async {
          store.signOutLocalOwner();
          await store.close();
          await temporary.delete(recursive: true);
        });
      });
      await tester.runAsync(() async {
        await _prepareTreeWorkspace(store);
        debugPrint('S066 orphan workspace ready');
        await _addTreeRecord(store, id: 'root', title: 'Root');
        await _addTreeRecord(
          store,
          id: 'branch',
          title: 'Branch',
          parent: 'root',
        );
        await _addTreeRecord(
          store,
          id: 'leaf',
          title: 'Leaf',
          parent: 'branch',
        );
        debugPrint('S066 orphan rows ready');
      });

      await _pumpTree(tester, store);
      expect(find.text('Branch'), findsNothing);
      await tester.tap(find.byTooltip('Expand').first);
      await _pumpUntilFound(tester, find.text('Branch'));
      expect(find.text('Leaf'), findsNothing);
      await tester.tap(find.byTooltip('Expand').last);
      await _pumpUntilFound(tester, find.text('Leaf'));

      await tester.tap(find.byTooltip('Collapse').last);
      await tester.pump();
      expect(find.text('Leaf'), findsNothing);
      await tester.tap(find.byTooltip('Collapse').first);
      await tester.pump();
      expect(find.text('Branch'), findsNothing);
    },
  );

  testWidgets(
    'S066-BEHAVIOR-002 persists an authorized move and rejects a cycle',
    (tester) async {
      final temporary = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('s066-tree-move-'),
      ))!;
      final store = (await tester.runAsync(
        () => _openTreeStore('${temporary.path}/tree.sqlite'),
      ))!;
      addTearDown(() async {
        await tester.runAsync(() async {
          store.signOutLocalOwner();
          await store.close();
          await temporary.delete(recursive: true);
        });
      });
      await tester.runAsync(() async {
        await _prepareTreeWorkspace(store);
        await _addTreeRecord(store, id: 'root', title: 'Root');
        await _addTreeRecord(store, id: 'other', title: 'Other root');
        await _addTreeRecord(
          store,
          id: 'branch',
          title: 'Branch',
          parent: 'root',
        );
        await _addTreeRecord(
          store,
          id: 'leaf',
          title: 'Leaf',
          parent: 'branch',
        );
      });

      await _pumpTree(tester, store);
      await tester.tap(find.byTooltip('Expand').first);
      await _pumpUntilFound(tester, find.text('Branch'));
      await tester.tap(find.byKey(const ValueKey('tree-node-branch')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('tree-move-selected')));
      await _pumpUntilFound(
        tester,
        find.byKey(const ValueKey('tree-move-parent-other')),
      );
      await tester.tap(find.byKey(const ValueKey('tree-move-parent-other')));
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );

      final service = LocalApplicationService(store);
      final moved = await tester.runAsync(
        () => service.getRecord(
          moduleId: _treeModule,
          docTypeName: 'Category',
          recordId: 'branch',
          scope: _treeScope,
        ),
      );
      expect(moved!.values['parent'], 'other');

      final cycleError = await tester.runAsync(() async {
        try {
          await service.updateRecord(
            moduleId: _treeModule,
            docTypeName: 'Category',
            recordId: 'branch',
            scope: _treeScope,
            expectedRevision: moved.revision,
            values: const {'parent': 'leaf'},
          );
        } on Object catch (error) {
          return error;
        }
        return null;
      });
      expect(cycleError, isA<ExtensionStoreException>());
    },
  );

  testWidgets(
    'S066-BEHAVIOR-003 omits a record with a missing parent without disclosure',
    (tester) async {
      final temporary = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('s066-tree-orphan-'),
      ))!;
      var store = (await tester.runAsync(
        () => _openTreeStore('${temporary.path}/tree.sqlite'),
      ))!;
      final path = '${temporary.path}/tree.sqlite';
      var storeOpen = true;
      addTearDown(() async {
        await tester.runAsync(() async {
          if (storeOpen) {
            store.signOutLocalOwner();
            await store.close();
          }
          await temporary.delete(recursive: true);
        });
      });
      await tester.runAsync(() async {
        await _prepareTreeWorkspace(store);
        await _addTreeRecord(store, id: 'root', title: 'Root');
        await _addTreeRecord(
          store,
          id: 'orphan',
          title: 'Orphan title',
          parent: 'root',
        );
      });

      // Insert the orphan with a valid parent first, then model stale legacy
      // data whose former parent no longer exists. Close the application
      // connection so the fixture never has overlapping writable SQLite
      // handles, and run all direct database work outside fake async time.
      await tester.runAsync(() async {
        store.signOutLocalOwner();
        await store.close();
        storeOpen = false;
      });
      await tester.runAsync(() async {
        final db = await databaseFactoryFfi.openDatabase(
          path,
          options: OpenDatabaseOptions(singleInstance: false),
        );
        try {
          await db.update(
            localRecordsTableName,
            {
              'data_json':
                  '{"title":"Orphan title","parent":"missing-parent-secret"}',
            },
            where: 'record_id = ?',
            whereArgs: const ['orphan'],
          );
        } finally {
          await db.close();
        }
      });
      store = (await tester.runAsync(() => _openTreeStore(path)))!;
      storeOpen = true;
      await tester.runAsync(
        () => store.authenticateLocalOwner(
          username: _treeOwner,
          password: _treePassword,
        ),
      );

      await _pumpTree(tester, store);
      expect(find.text('Root'), findsOneWidget);
      expect(find.text('Orphan title'), findsNothing);
      expect(find.text('missing-parent-secret'), findsNothing);
      expect(find.text('This tree is not available.'), findsNothing);
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );

  testWidgets(
    'S066-BEHAVIOR-004 hides the tree when the parent field is inaccessible',
    (tester) async {
      final temporary = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('s066-tree-private-'),
      ))!;
      final store = (await tester.runAsync(
        () => _openTreeStore('${temporary.path}/tree.sqlite'),
      ))!;
      addTearDown(() async {
        await tester.runAsync(() async {
          store.signOutLocalOwner();
          await store.close();
          await temporary.delete(recursive: true);
        });
      });
      await tester.runAsync(() async {
        await _prepareTreeWorkspace(store);
        await _addTreeRecord(store, id: 'private-root', title: 'Private root');
        final reader = await store.createLocalUser(
          username: _treeReader,
          displayName: 'S066 Tree Reader',
          password: _treeReaderPassword,
        );
        final role = await store.createLocalRole(name: 'S066 Tree Reader');
        await store.assignLocalRole(userId: reader.userId, roleId: role.roleId);
        await store.setLocalRolePermission(
          roleId: role.roleId,
          permission: 'platform.records.read',
          effect: LocalPermissionEffect.allow,
        );
      });
      store.signOutLocalOwner();
      await tester.runAsync(
        () => store.internalAuthenticateLocalUser(
          username: _treeReader,
          password: _treeReaderPassword,
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: DynamicRecordTreePage(
            store: store,
            moduleId: _treeModule,
            definition: _treeDefinition(),
            scope: _treeScope,
          ),
        ),
      );
      await _pumpUntilFound(tester, find.text('This tree is not available.'));
      expect(find.text('Private root'), findsNothing);
      expect(find.text('parent'), findsNothing);
      expect(find.text('private-root'), findsNothing);
    },
  );

  testWidgets(
    'S066-BEHAVIOR-005 preserves the hierarchy after store reopen',
    (tester) async {
      final temporary = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('s066-tree-reopen-'),
      ))!;
      final path = '${temporary.path}/tree.sqlite';
      late LocalExtensionStore store;
      store = (await tester.runAsync(() => _openTreeStore(path)))!;
      addTearDown(() async {
        await tester.runAsync(() async {
          store.signOutLocalOwner();
          await store.close();
          await temporary.delete(recursive: true);
        });
      });
      await tester.runAsync(() async {
        await _prepareTreeWorkspace(store);
        await _addTreeRecord(store, id: 'root', title: 'Root');
        await _addTreeRecord(
          store,
          id: 'branch',
          title: 'Branch',
          parent: 'root',
        );
        await _addTreeRecord(
          store,
          id: 'leaf',
          title: 'Leaf',
          parent: 'branch',
        );
        await store.close();
      });
      store = (await tester.runAsync(() => _openTreeStore(path)))!;
      await tester.runAsync(
        () => store.authenticateLocalOwner(
          username: _treeOwner,
          password: _treePassword,
        ),
      );

      await _pumpTree(tester, store);
      await tester.tap(find.byTooltip('Expand').first);
      await _pumpUntilFound(tester, find.text('Branch'));
      await tester.tap(find.byTooltip('Expand').last);
      await _pumpUntilFound(tester, find.text('Leaf'));
      expect(find.text('Root'), findsOneWidget);
      expect(find.text('Branch'), findsOneWidget);
      expect(find.text('Leaf'), findsOneWidget);
    },
  );
}
