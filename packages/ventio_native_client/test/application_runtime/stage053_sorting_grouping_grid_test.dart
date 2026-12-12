import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/application_runtime/dynamic_record_grid_page.dart';
import 'package:ventio_native_client/src/platform/applications/local_application_service.dart';

// S053/S050 widget source assertions compose the production standalone-local
// grid with its real store-owned service. All assertions remain NOT_RUN.
const _moduleId = 'com.example.s053_grid';
const _ownerUsername = 's053-grid-owner';
const _ownerPassword = 'S053-Grid-Owner-Password-2026!';
const _scope = RecordScope(
  organizationId: 's053-grid-org',
  companyId: 's053-grid-company',
  branchId: 's053-grid-branch',
);

Map<String, dynamic> _itemDocType() => {
  'name': 'Item',
  'moduleId': _moduleId,
  'schemaVersion': 1,
  'kind': 'operational',
  'label': 'Item',
  'labelKey': 'extension.com_example_s053_grid.item.label',
  'operations': ['read', 'create', 'update', 'delete'],
  'permissions': {
    'read': 'extension.com_example_s053_grid.item.read',
    'create': 'extension.com_example_s053_grid.item.create',
    'update': 'extension.com_example_s053_grid.item.update',
    'delete': 'extension.com_example_s053_grid.item.delete',
  },
  'fields': [
    {
      'name': 'name',
      'type': 'text',
      'required': true,
      'label': 'Name',
      'labelKey': 'extension.com_example_s053_grid.item.name',
    },
    {
      'name': 'amount',
      'type': 'integer',
      'required': true,
      'label': 'Amount',
      'labelKey': 'extension.com_example_s053_grid.item.amount',
    },
    {
      'name': 'bucket',
      'type': 'text',
      'required': false,
      'label': 'Bucket',
      'labelKey': 'extension.com_example_s053_grid.item.bucket',
    },
  ],
  'ui': {
    'listColumns': ['name', 'amount'],
    'formFields': ['name', 'amount', 'bucket'],
    'detailFields': ['name', 'amount', 'bucket'],
  },
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(sqfliteFfiInit);

  late Directory temporary;
  late String databasePath;
  late LocalExtensionStore store;
  late Map<String, dynamic> definitionJson;

  setUp(() async {
    temporary = await Directory.systemTemp.createTemp('ventio_s053_grid_ui_');
    databasePath =
        '${temporary.path}${Platform.pathSeparator}workspace.sqlite3';
    store = await LocalExtensionStore.open(
      factory: databaseFactoryFfiNoIsolate,
      path: databasePath,
      singleInstance: false,
      clock: () => DateTime.utc(2026, 12, 2, 10),
    );
    definitionJson = _itemDocType();
    await store.createLocalWorkspace(
      workspaceName: 'S053 local grid workspace',
      ownerDisplayName: 'S053 Grid Owner',
      username: _ownerUsername,
      password: _ownerPassword,
    );
    await store.createExtension(
      moduleId: _moduleId,
      displayName: 'S053 Local Grid',
      description: 'Synthetic sort and group UI fixture.',
    );
    await store.saveDocType(definitionJson);
    await store.activate(_moduleId);
    for (final row in [
      ('row-a', 'Alpha', 1, 'blue'),
      ('row-b', 'Zulu', 1, 'blue'),
      ('row-c', 'Bravo', 2, ''),
    ]) {
      await store.createRecord(
        moduleId: _moduleId,
        docTypeName: 'Item',
        recordId: row.$1,
        scope: _scope,
        values: {'name': row.$2, 'amount': row.$3, 'bucket': row.$4},
      );
    }
    await store.createRecord(
      moduleId: _moduleId,
      docTypeName: 'Item',
      recordId: 'row-null',
      scope: _scope,
      values: {'name': 'Null key', 'amount': 3},
    );
  });

  tearDown(() async {
    store.signOutLocalOwner();
    await store.close();
    await temporary.delete(recursive: true);
  });

  Widget app() => MaterialApp(
    home: DynamicRecordGridPage(
      store: store,
      applicationService: LocalApplicationService(store),
      moduleId: _moduleId,
      definition: DocTypeDefinition.fromJson(definitionJson),
      scope: _scope,
    ),
  );

  Future<void> selectField(
    WidgetTester tester, {
    required String key,
    required String field,
  }) async {
    await tester.tap(find.byKey(ValueKey(key)));
    await tester.pumpAndSettle();
    final option = find
        .byKey(
          ValueKey(
            key == 's053-group-field'
                ? 's053-group-option-label:$field'
                : 's053-sort-option-label:${key.split(':').last}:$field',
          ),
        )
        .hitTestable()
        .last;
    expect(option, findsOneWidget);
    await tester.tap(option);
    await tester.pumpAndSettle();
  }

  testWidgets(
    'S053-GRID01 selectors drive local multi-sort and full group chips',
    (tester) async {
      await tester.pumpWidget(app());
      await tester.pumpAndSettle();

      await selectField(tester, key: 's053-sort-field:0', field: 'amount');
      await tester.tap(find.byKey(const ValueKey('s053-sort-add')));
      await tester.pumpAndSettle();
      await selectField(tester, key: 's053-sort-field:1', field: 'name');
      await tester.tap(find.byKey(const ValueKey('s053-sort-direction:1')));
      await tester.pumpAndSettle();

      final zulu = find.byKey(const ValueKey('s050-grid-cell:row-b:name'));
      final alpha = find.byKey(const ValueKey('s050-grid-cell:row-a:name'));
      final bravo = find.byKey(const ValueKey('s050-grid-cell:row-c:name'));
      expect(zulu, findsOneWidget);
      expect(alpha, findsOneWidget);
      expect(bravo, findsOneWidget);
      expect(tester.getTopLeft(zulu).dy, lessThan(tester.getTopLeft(alpha).dy));
      expect(
        tester.getTopLeft(alpha).dy,
        lessThan(tester.getTopLeft(bravo).dy),
      );

      await selectField(tester, key: 's053-group-field', field: 'bucket');
      final summary = find.byKey(const ValueKey('s053-group-counts'));
      expect(summary, findsOneWidget);
      expect(
        find.descendant(
          of: summary,
          matching: find.byKey(const ValueKey('s053-group-count:0')),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: summary,
          matching: find.byKey(const ValueKey('s053-group-count:1')),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(of: summary, matching: find.byType(Chip)),
        findsNWidgets(3),
      );
      expect(
        find.descendant(of: summary, matching: find.textContaining('blue')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: summary,
          matching: find.textContaining('2 records'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: summary,
          matching: find.textContaining('Empty text value'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(of: summary, matching: find.textContaining('None')),
        findsOneWidget,
        reason: 'the missing/null group has its own label beside empty text',
      );
    },
  );

  testWidgets(
    'S053-GRID02 existing S050 local cell editing survives query controls',
    (tester) async {
      await tester.pumpWidget(app());
      await tester.pumpAndSettle();
      await selectField(tester, key: 's053-sort-field:0', field: 'amount');
      await selectField(tester, key: 's053-group-field', field: 'bucket');

      final cell = find.byKey(const ValueKey('s050-grid-cell:row-a:name'));
      await tester.ensureVisible(cell);
      await tester.pumpAndSettle();
      await tester.tap(cell);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      final editor = find.byKey(const ValueKey('s050-grid-editor:row-a:name'));
      expect(editor, findsOneWidget);
      await tester.enterText(editor, 'Updated after sorting and grouping');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();

      final persisted = await store.getRecord(
        moduleId: _moduleId,
        docTypeName: 'Item',
        recordId: 'row-a',
        scope: _scope,
      );
      expect(persisted?.values['name'], 'Updated after sorting and grouping');
    },
  );
}
