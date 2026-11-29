import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/application_builder/extension_studio_page.dart';

const _module = 'com.example.hierarchy';
const _password = 'Hierarchy-owner-password-2026!';
const _scope = RecordScope(
  organizationId: 'hierarchy-org',
  companyId: 'hierarchy-company',
  branchId: 'hierarchy-branch',
);

Map<String, Object?> _definition({
  int maxDepth = 3,
  bool includeHierarchy = true,
}) => {
  'name': 'Category',
  'moduleId': _module,
  'schemaVersion': 1,
  'kind': 'operational',
  if (includeHierarchy)
    'hierarchy': {'parentField': 'parent', 'maxDepth': maxDepth},
  'operations': ['read', 'create', 'update', 'delete'],
  'fields': [
    {
      'name': 'title',
      'type': 'text',
      'required': true,
      'maxLength': 80,
      'label': 'Title',
      'labelKey': 'extension.com_example_hierarchy.category.title',
    },
    {
      'name': 'parent',
      'type': 'reference',
      'referenceTo': 'Category',
      'required': false,
      'label': 'Parent',
      'labelKey': 'extension.com_example_hierarchy.category.parent',
    },
  ],
  'permissions': {
    'read': 'extension.com_example_hierarchy.category.read',
    'create': 'extension.com_example_hierarchy.category.create',
    'update': 'extension.com_example_hierarchy.category.update',
    'delete': 'extension.com_example_hierarchy.category.delete',
  },
  'ui': {
    'listColumns': ['title'],
    'formFields': ['title', 'parent'],
    'detailFields': ['title', 'parent'],
  },
  'label': 'Category',
  'labelKey': 'extension.com_example_hierarchy.category.label',
};

void main() {
  setUpAll(sqfliteFfiInit);
  late Directory temp;
  late String path;
  late LocalExtensionStore store;

  Future<LocalExtensionStore> open() => LocalExtensionStore.open(
    factory: databaseFactoryFfi,
    path: path,
    enforceLocalIdentity: true,
    singleInstance: false,
  );

  Future<void> setup() async {
    await store.createLocalWorkspace(
      workspaceName: 'Hierarchy test workspace',
      ownerDisplayName: 'Test owner',
      username: 'hierarchy-owner',
      password: _password,
    );
    await store.createExtension(
      moduleId: _module,
      displayName: 'Hierarchy fixture',
      description: '',
    );
    await store.saveDocType(_definition());
    await store.activate(_module);
  }

  Future<LocalExtensionRecord> create(String id, {String? parent}) =>
      store.createRecord(
        moduleId: _module,
        docTypeName: 'Category',
        scope: _scope,
        recordId: id,
        values: {'title': id, 'parent': parent},
      );

  Future<LocalExtensionRecord> move(
    LocalExtensionRecord record,
    String? parent,
  ) => store.updateRecord(
    moduleId: _module,
    docTypeName: 'Category',
    recordId: record.recordId,
    scope: _scope,
    expectedRevision: record.revision,
    values: {'parent': parent},
  );

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('s012-hierarchy-');
    path = '${temp.path}/workspace.sqlite3';
    store = await open();
  });

  tearDown(() async {
    await store.close();
    await temp.delete(recursive: true);
  });

  test('hierarchy metadata survives package export and install', () async {
    await setup();
    final package = await store.exportLocalPackage(_module);
    await store.disable(_module);
    await store.remove(_module);
    await store.installLocalPackage(package);
    await store.activate(_module);
    final installed = await store.exportBundle(_module);
    expect(installed.docTypeJson.single['hierarchy'], {
      'parentField': 'parent',
      'maxDepth': 3,
    });
    expect(
      (await store.listHierarchyParentCandidates(
        moduleId: _module,
        docTypeName: 'Category',
        scope: _scope,
      )),
      isEmpty,
    );
  });

  test('declarative hierarchy validates and survives restart', () async {
    await setup();
    final root = await create('root');
    final child = await create('child', parent: root.recordId);
    final grandchild = await create('grandchild', parent: child.recordId);
    expect(grandchild.recordId, 'grandchild');
    expect(
      (await store.getHierarchyDescendants(
        moduleId: _module,
        docTypeName: 'Category',
        recordId: 'root',
        scope: _scope,
      )).map((record) => record.recordId),
      ['child', 'grandchild'],
    );
    await store.close();
    store = await open();
    await store.authenticateLocalOwner(
      username: 'hierarchy-owner',
      password: _password,
    );
    expect(
      (await store.getHierarchyDescendants(
        moduleId: _module,
        docTypeName: 'Category',
        recordId: 'root',
        scope: _scope,
      )).map((record) => record.recordId),
      ['child', 'grandchild'],
    );
  });

  test(
    'moves preserve descendants and reject cycles and depth overflow',
    () async {
      await setup();
      final root = await create('root');
      final parent = await create('parent');
      final otherRoot = await create('other-root');
      final child = await create('child', parent: otherRoot.recordId);
      await create('grandchild', parent: child.recordId);

      final moved = await move(child, parent.recordId);
      expect(moved.values['parent'], parent.recordId);
      await expectLater(
        move(parent, 'grandchild'),
        throwsA(isA<ExtensionStoreException>()),
      );
      await expectLater(
        move(parent, 'parent'),
        throwsA(isA<ExtensionStoreException>()),
      );
      await expectLater(
        move(parent, root.recordId),
        throwsA(isA<ExtensionStoreException>()),
      );
      expect(
        (await store.getRecord(
          moduleId: _module,
          docTypeName: 'Category',
          recordId: 'child',
          scope: _scope,
        ))!.values['parent'],
        parent.recordId,
      );
    },
  );

  test(
    'parent selector excludes self, descendants, and depth overflow',
    () async {
      await setup();
      final root = await create('root');
      final child = await create('child', parent: root.recordId);
      final grandchild = await create('grandchild', parent: child.recordId);
      await create('other');

      final candidates = await store.listHierarchyParentCandidates(
        moduleId: _module,
        docTypeName: 'Category',
        scope: _scope,
        currentRecordId: child.recordId,
      );
      expect(candidates.map((record) => record.recordId).toSet(), {
        'other',
        'root',
      });

      final newRecordCandidates = await store.listHierarchyParentCandidates(
        moduleId: _module,
        docTypeName: 'Category',
        scope: _scope,
      );
      expect(newRecordCandidates.map((record) => record.recordId).toSet(), {
        'child',
        'other',
        'root',
      });
      expect(grandchild.recordId, 'grandchild');
    },
  );

  test(
    'missing and cross-scope parents fail; non-leaf deletion is restricted',
    () async {
      await setup();
      final root = await create('root');
      await create('child', parent: root.recordId);
      await expectLater(
        create('missing-parent', parent: 'does-not-exist'),
        throwsA(isA<ExtensionStoreException>()),
      );
      await expectLater(
        store.createRecord(
          moduleId: _module,
          docTypeName: 'Category',
          scope: const RecordScope(
            organizationId: 'elsewhere',
            companyId: 'elsewhere',
            branchId: 'elsewhere',
          ),
          recordId: 'cross-scope',
          values: {'title': 'Cross scope', 'parent': root.recordId},
        ),
        throwsA(isA<ExtensionStoreException>()),
      );
      await expectLater(
        store.deleteLocalRecord(
          moduleId: _module,
          docTypeName: 'Category',
          recordId: root.recordId,
          scope: _scope,
        ),
        throwsA(isA<ExtensionStoreException>()),
      );
    },
  );

  test(
    'invalid legacy graph cannot activate hierarchy schema partially',
    () async {
      await store.createLocalWorkspace(
        workspaceName: 'Legacy hierarchy workspace',
        ownerDisplayName: 'Test owner',
        username: 'hierarchy-owner',
        password: _password,
      );
      await store.createExtension(
        moduleId: _module,
        displayName: 'Hierarchy fixture',
        description: '',
      );
      final legacyDefinition = _definition(includeHierarchy: false);
      await store.saveDocType(legacyDefinition);
      await store.activate(_module);
      final legacyRoot = await create('legacy-root');
      await store.updateRecord(
        moduleId: _module,
        docTypeName: 'Category',
        recordId: legacyRoot.recordId,
        scope: _scope,
        expectedRevision: legacyRoot.revision,
        values: {'parent': legacyRoot.recordId},
      );

      final hierarchyDefinition = Map<String, dynamic>.from(legacyDefinition)
        ..['schemaVersion'] = 2
        ..['hierarchy'] = {'parentField': 'parent', 'maxDepth': 3};
      await expectLater(
        store.saveDocType(hierarchyDefinition),
        throwsA(isA<ExtensionStoreException>()),
      );
      expect(await store.getDocType(_module, 'Category'), legacyDefinition);
      expect(
        (await store.getRecord(
          moduleId: _module,
          docTypeName: 'Category',
          recordId: legacyRoot.recordId,
          scope: _scope,
        ))!.values['parent'],
        legacyRoot.recordId,
      );
    },
  );

  testWidgets('native parent selector only shows valid hierarchy choices', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    late LocalExtensionRecord editableChild;
    await tester.runAsync(() async {
      await setup();
      final root = await create('root');
      final child = await create('child', parent: root.recordId);
      await create('grandchild', parent: child.recordId);
      await create('other');
      editableChild = (await store.getRecord(
        moduleId: _module,
        docTypeName: 'Category',
        recordId: child.recordId,
        scope: _scope,
      ))!;
    });
    await tester.pumpWidget(
      MaterialApp(
        home: DynamicRecordFormPage(
          store: store,
          moduleId: _module,
          definition: DocTypeDefinition.fromJson(_definition()),
          scope: _scope,
          record: editableChild,
        ),
      ),
    );
    for (
      var attempt = 0;
      attempt < 20 &&
          find.byType(LinearProgressIndicator).evaluate().isNotEmpty;
      attempt++
    ) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
    }
    final parentField = find.byWidgetPredicate(
      (widget) =>
          widget is DropdownButtonFormField<String?> &&
          widget.decoration.labelText == 'Parent',
    );
    expect(parentField, findsOneWidget);
    await tester.ensureVisible(parentField);
    await tester.tap(parentField);
    await tester.pumpAndSettle();
    Finder menuItem(String id) => find.byWidgetPredicate(
      (widget) => widget is DropdownMenuItem<String?> && widget.value == id,
    );
    expect(menuItem('root'), findsWidgets);
    expect(menuItem('other'), findsWidgets);
    expect(menuItem('grandchild'), findsNothing);
    expect(menuItem('child'), findsNothing);
  });

  test('concurrent opposing moves cannot commit a cycle', () async {
    await setup();
    final a = await create('a');
    final b = await create('b');
    final secondHandle = await open();
    await secondHandle.authenticateLocalOwner(
      username: 'hierarchy-owner',
      password: _password,
    );
    final results = await Future.wait<Object?>([
      move(a, b.recordId).then<Object?>((value) => value, onError: (e) => e),
      secondHandle
          .updateRecord(
            moduleId: _module,
            docTypeName: 'Category',
            recordId: b.recordId,
            scope: _scope,
            expectedRevision: b.revision,
            values: {'parent': a.recordId},
          )
          .then<Object?>((value) => value, onError: (e) => e),
    ]);
    await secondHandle.close();
    expect(results.whereType<LocalExtensionRecord>(), hasLength(1));
    expect(results.whereType<ExtensionStoreException>(), hasLength(1));
    final descendants = await store.getHierarchyDescendants(
      moduleId: _module,
      docTypeName: 'Category',
      recordId: 'a',
      scope: _scope,
    );
    final fromA = descendants.length;
    final fromB = await store.getHierarchyDescendants(
      moduleId: _module,
      docTypeName: 'Category',
      recordId: 'b',
      scope: _scope,
    );
    expect(fromA + fromB.length, 1);
  });
}
