import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_native_client/src/application_builder/doctype_builder_page.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/application_runtime/dynamic_record_details_page.dart';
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
      attachmentServiceFactory: (_) async {
        throw StateError('Attachments are outside this grid test.');
      },
    ),
  );

  Future<void> revealPageControls(WidgetTester tester) async {
    await tester.ensureVisible(
      find.byKey(const ValueKey('s050-grid-page-next')),
    );
    await tester.pumpAndSettle();
  }

  Future<String> pagePosition(WidgetTester tester) async {
    final labels = tester
        .widgetList<Text>(find.byType(Text))
        .map((text) => text.data)
        .where(
          (label) => label != null && RegExp(r'^Page \d+$').hasMatch(label),
        )
        .toList();
    return labels.single!;
  }

  Future<void> pumpUntilReady(WidgetTester tester, Finder finder) async {
    for (var attempt = 0; attempt < 100; attempt++) {
      if (finder.evaluate().isNotEmpty) return;
      await tester.pump(const Duration(milliseconds: 100));
    }
    fail('Timed out waiting for the local record details projection.');
  }

  Future<void> pumpUntilGone(WidgetTester tester, Finder finder) async {
    for (var attempt = 0; attempt < 100; attempt++) {
      if (finder.evaluate().isEmpty) return;
      await tester.pump(const Duration(milliseconds: 100));
    }
    fail('Timed out waiting for the local record details route to close.');
  }

  Future<void> refreshGrid(
    WidgetTester tester, {
    required String staleValue,
  }) async {
    await tester.tap(find.byKey(const ValueKey('s055-actions-menu')));
    final refresh = find.text('Refresh records').hitTestable();
    for (
      var attempt = 0;
      refresh.evaluate().isEmpty && attempt < 100;
      attempt++
    ) {
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(refresh, findsOneWidget);
    await tester.tap(refresh);
    final staleText = find.text(staleValue);
    for (
      var attempt = 0;
      staleText.evaluate().isNotEmpty && attempt < 250;
      attempt++
    ) {
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(staleText, findsNothing);
  }

  testWidgets('S049 local pages are bounded, deterministic and accessible', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('s050-grid-cell:item-000:name')),
      findsOneWidget,
    );
    expect(find.text('Item 049'), findsOneWidget);
    expect(find.text('Item 050'), findsNothing);
    final firstPageLabel = await pagePosition(tester);
    expect(firstPageLabel, isNotEmpty);
    expect(
      tester
          .getSemantics(find.byKey(const ValueKey('s050-grid-page-next')))
          .label,
      isNotEmpty,
    );
    expect(
      tester
          .widget<IconButton>(
            find.byKey(const ValueKey('s050-grid-page-previous')),
          )
          .onPressed,
      isNull,
    );

    await tester.tap(find.byKey(const ValueKey('s050-grid-page-next')));
    await tester.pumpAndSettle();
    expect(find.text('Item 050'), findsOneWidget);
    expect(find.text('Item 099'), findsOneWidget);
    expect(find.text('Item 049'), findsNothing);
    final secondPageLabel = await pagePosition(tester);
    expect(secondPageLabel, isNotEmpty);
    expect(secondPageLabel, isNot(firstPageLabel));

    await revealPageControls(tester);
    await tester.tap(find.byKey(const ValueKey('s050-grid-page-next')));
    await tester.pumpAndSettle();
    expect(find.text('Item 100'), findsOneWidget);
    await revealPageControls(tester);
    expect(
      tester
          .widget<IconButton>(find.byKey(const ValueKey('s050-grid-page-next')))
          .onPressed,
      isNull,
    );
    expect(
      tester
          .widget<IconButton>(
            find.byKey(const ValueKey('s050-grid-page-previous')),
          )
          .onPressed,
      isNotNull,
    );

    await tester.tap(find.byKey(const ValueKey('s050-grid-page-previous')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'Item 000');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('s050-grid-cell:item-000:name')),
      findsOneWidget,
    );
    await revealPageControls(tester);
    expect(
      tester
          .widget<IconButton>(
            find.byKey(const ValueKey('s050-grid-page-previous')),
          )
          .onPressed,
      isNull,
      reason: 'changing the query resets the local page to the first page',
    );
    await tester.enterText(find.byType(TextField).first, 'No matching item');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(find.text('No matching records'), findsOneWidget);
    expect(
      tester
          .widget<IconButton>(find.byKey(const ValueKey('s050-grid-page-next')))
          .onPressed,
      isNull,
    );
    semantics.dispose();
  });

  testWidgets('S049 detail return keeps page and refresh reconciles delete', (
    tester,
  ) async {
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    await revealPageControls(tester);
    await tester.tap(find.byKey(const ValueKey('s050-grid-page-next')));
    await tester.pumpAndSettle();

    await tester.ensureVisible(
      find.byKey(const ValueKey('s050-grid-open-record:item-050')),
    );
    await tester.tap(
      find.byKey(const ValueKey('s050-grid-open-record:item-050')),
    );
    final detailsRoute = find.byKey(
      const ValueKey('dynamic-record-details:item-050'),
    );
    await pumpUntilReady(tester, detailsRoute);
    final details = find.byType(DynamicRecordDetailsPage);
    expect(details, findsOneWidget);
    final value = find.descendant(of: details, matching: find.text('Item 050'));
    await pumpUntilReady(tester, value);
    expect(value, findsOneWidget);
    await tester.tap(
      find.descendant(of: details, matching: find.byType(BackButton)),
    );
    await pumpUntilGone(tester, details);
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
    await refreshGrid(tester, staleValue: 'Item 050');
    await tester.ensureVisible(
      find.byKey(const ValueKey('s050-grid-open-record:item-051')),
    );
    await tester.pumpAndSettle();
    expect(find.text('Item 050'), findsNothing);
    expect(find.text('Item 051'), findsOneWidget);

    await revealPageControls(tester);
    await tester.tap(find.byKey(const ValueKey('s050-grid-page-next')));
    await tester.pumpAndSettle();
    expect(find.text('ZZZ updated item'), findsOneWidget);
    await store.deleteLocalRecord(
      moduleId: _moduleId,
      docTypeName: 'Item',
      recordId: 'item-050',
      scope: _scope,
    );
    await refreshGrid(tester, staleValue: 'ZZZ updated item');
    expect(find.text('ZZZ updated item'), findsNothing);
    expect(find.text('Item 100'), findsOneWidget);
    final fallbackPageLabel = await pagePosition(tester);
    expect(fallbackPageLabel, isNotEmpty);
    expect(fallbackPageLabel, pageTwoLabel);
    expect(
      tester
          .widget<IconButton>(find.byKey(const ValueKey('s050-grid-page-next')))
          .onPressed,
      isNull,
    );
  });
}
