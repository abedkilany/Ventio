import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_native_client/src/application_builder/doctype_builder_page.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/platform/applications/local_application_service.dart';

// S049 local standalone widget assertions. These use an owner fixture and the
// real local service/detail path; no public non-owner app/page exposure occurs.
// All cases remain NOT_RUN under D-005.
const _moduleId = 'com.example.s049_local_list_page';
const _ownerPassword = 'S049-List-Page-Owner-Password-2026!';
const _scope = RecordScope(
  organizationId: 's049-widget-org',
  companyId: 's049-widget-company',
  branchId: 's049-widget-branch',
);

Map<String, dynamic> _itemDocType() => {
  'name': 'Item',
  'moduleId': _moduleId,
  'schemaVersion': 1,
  'kind': 'operational',
  'label': 'Item',
  'labelKey': 'extension.com_example_s049_local_list_page.item.label',
  'operations': ['read', 'create', 'update', 'delete'],
  'permissions': {
    'read': 'extension.com_example_s049_local_list_page.item.read',
    'create': 'extension.com_example_s049_local_list_page.item.create',
    'update': 'extension.com_example_s049_local_list_page.item.update',
    'delete': 'extension.com_example_s049_local_list_page.item.delete',
  },
  'fields': [
    {
      'name': 'name',
      'type': 'text',
      'required': true,
      'maxLength': 120,
      'label': 'Name',
      'labelKey': 'extension.com_example_s049_local_list_page.item.name',
    },
  ],
  'ui': {
    'listColumns': ['name'],
    'formFields': ['name'],
    'detailFields': ['name'],
    'pageTitle': 'Items',
    'pageTitleKey':
        'extension.com_example_s049_local_list_page.item.page_title',
    'pageIcon': 'list',
    'pageOrder': 0,
  },
};

void main() {
  setUpAll(sqfliteFfiInit);

  late Directory temporary;
  late LocalExtensionStore store;
  late Map<String, dynamic> definitionJson;

  setUp(() async {
    temporary = await Directory.systemTemp.createTemp('ventio_s049_list_ui_');
    store = await LocalExtensionStore.open(
      factory: databaseFactoryFfiNoIsolate,
      path: '${temporary.path}${Platform.pathSeparator}workspace.sqlite3',
      singleInstance: false,
    );
    await store.createLocalWorkspace(
      workspaceName: 'S049 list page workspace',
      ownerDisplayName: 'Workspace Owner',
      username: 'workspace-owner',
      password: _ownerPassword,
    );
    await store.createExtension(
      moduleId: _moduleId,
      displayName: 'S049 Local List',
      description: 'Synthetic local list pagination fixture.',
    );
    definitionJson = _itemDocType();
    await store.saveDocType(definitionJson);
    await store.activate(_moduleId);
    for (var index = 0; index < 101; index++) {
      final suffix = index.toString().padLeft(3, '0');
      await store.createRecord(
        moduleId: _moduleId,
        docTypeName: 'Item',
        recordId: 'item-$suffix',
        scope: _scope,
        values: {'name': 'Item $suffix'},
      );
    }
  });

  tearDown(() async {
    store.signOutLocalOwner();
    await store.close();
    await temporary.delete(recursive: true);
  });

  Widget app() => MaterialApp(
    home: DynamicDocTypePage(
      store: store,
      applicationService: LocalApplicationService(store),
      moduleId: _moduleId,
      metadata: definitionJson,
      scope: _scope,
    ),
  );

  Future<void> revealPageControls(WidgetTester tester) async {
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('record-list-next-page')),
      500,
    );
    await tester.pumpAndSettle();
  }

  Future<String> pagePosition(WidgetTester tester) async {
    final finder = find.byKey(const ValueKey('record-list-page-position'));
    await tester.scrollUntilVisible(finder, 500);
    await tester.pumpAndSettle();
    return tester.getSemantics(finder).label;
  }

  testWidgets('S049 local pages are bounded, deterministic and accessible', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    addTearDown(semantics.dispose);
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();

    expect(find.text('Item 000'), findsOneWidget);
    expect(find.text('Item 049'), findsOneWidget);
    expect(find.text('Item 050'), findsNothing);
    final firstPageLabel = await pagePosition(tester);
    expect(firstPageLabel, isNotEmpty);
    expect(
      tester
          .getSemantics(find.byKey(const ValueKey('record-list-next-page')))
          .label,
      isNotEmpty,
    );
    expect(
      tester
          .widget<IconButton>(
            find.byKey(const ValueKey('record-list-previous-page')),
          )
          .onPressed,
      isNull,
    );

    await tester.tap(find.byKey(const ValueKey('record-list-next-page')));
    await tester.pumpAndSettle();
    expect(find.text('Item 050'), findsOneWidget);
    expect(find.text('Item 099'), findsOneWidget);
    expect(find.text('Item 049'), findsNothing);
    final secondPageLabel = await pagePosition(tester);
    expect(secondPageLabel, isNotEmpty);
    expect(secondPageLabel, isNot(firstPageLabel));

    await revealPageControls(tester);
    await tester.tap(find.byKey(const ValueKey('record-list-next-page')));
    await tester.pumpAndSettle();
    expect(find.text('Item 100'), findsOneWidget);
    await revealPageControls(tester);
    expect(
      tester
          .widget<IconButton>(
            find.byKey(const ValueKey('record-list-next-page')),
          )
          .onPressed,
      isNull,
    );
    expect(
      tester
          .widget<IconButton>(
            find.byKey(const ValueKey('record-list-previous-page')),
          )
          .onPressed,
      isNotNull,
    );

    await tester.tap(find.byKey(const ValueKey('record-list-previous-page')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'Item 000');
    await tester.pumpAndSettle();
    expect(find.text('Item 000'), findsOneWidget);
    await revealPageControls(tester);
    expect(
      tester
          .widget<IconButton>(
            find.byKey(const ValueKey('record-list-previous-page')),
          )
          .onPressed,
      isNull,
      reason: 'changing the query resets the local page to the first page',
    );
    await tester.drag(find.byType(ListView).first, const Offset(0, 10000));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'No matching item');
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.inbox_outlined), findsOneWidget);
    expect(find.byKey(const ValueKey('record-list-next-page')), findsNothing);
  });

  testWidgets('S049 detail return keeps page and refresh reconciles delete', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    addTearDown(semantics.dispose);
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    await revealPageControls(tester);
    await tester.tap(find.byKey(const ValueKey('record-list-next-page')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('item-050')));
    await tester.pumpAndSettle();
    expect(find.text('Item 050'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    final pageTwoLabel = await pagePosition(tester);
    expect(pageTwoLabel, isNotEmpty);
    expect(find.text('Item 050'), findsOneWidget);

    final updated = (await store.getRecord(
      moduleId: _moduleId,
      docTypeName: 'Item',
      recordId: 'item-050',
      scope: _scope,
    ))!;
    await store.updateRecord(
      moduleId: _moduleId,
      docTypeName: 'Item',
      recordId: 'item-050',
      scope: _scope,
      expectedRevision: updated.revision,
      values: {'name': 'ZZZ updated item'},
    );
    await tester.tap(find.byIcon(Icons.refresh).first);
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView).first, const Offset(0, 10000));
    await tester.pumpAndSettle();
    expect(find.text('Item 050'), findsNothing);
    expect(find.text('Item 051'), findsOneWidget);

    await revealPageControls(tester);
    await tester.tap(find.byKey(const ValueKey('record-list-next-page')));
    await tester.pumpAndSettle();
    expect(find.text('ZZZ updated item'), findsOneWidget);
    await store.deleteLocalRecord(
      moduleId: _moduleId,
      docTypeName: 'Item',
      recordId: 'item-050',
      scope: _scope,
    );
    await tester.tap(find.byIcon(Icons.refresh).first);
    await tester.pumpAndSettle();
    expect(find.text('ZZZ updated item'), findsNothing);
    expect(find.text('Item 100'), findsOneWidget);
    final fallbackPageLabel = await pagePosition(tester);
    expect(fallbackPageLabel, isNotEmpty);
    expect(fallbackPageLabel, pageTwoLabel);
    expect(
      tester
          .widget<IconButton>(
            find.byKey(const ValueKey('record-list-next-page')),
          )
          .onPressed,
      isNull,
    );
  });
}
