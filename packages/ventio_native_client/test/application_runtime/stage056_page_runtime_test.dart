// S056 installed-page rendering assertions. Source only; execution is NOT_RUN.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/application_runtime/page_layout_renderer.dart';
import 'package:ventio_native_client/src/platform/applications/local_application_service.dart';

const _moduleId = 'com.example.s056_runtime';
const _namespace = 'extension.com_example_s056_runtime';
const _scope = RecordScope(
  organizationId: 's056-org',
  companyId: 's056-company',
  branchId: 's056-branch',
);

Map<String, dynamic> _docType() => {
  'name': 'Order',
  'moduleId': _moduleId,
  'schemaVersion': 1,
  'kind': 'operational',
  'label': 'Order',
  'labelKey': '$_namespace.order.label',
  'operations': ['read', 'create', 'update', 'delete'],
  'permissions': {
    'read': '$_namespace.order.read',
    'create': '$_namespace.order.create',
    'update': '$_namespace.order.update',
    'delete': '$_namespace.order.delete',
  },
  'fields': [
    {
      'name': 'title',
      'type': 'text',
      'required': true,
      'maxLength': 80,
      'label': 'Title',
      'labelKey': '$_namespace.order.title',
    },
  ],
  'ui': {
    'listColumns': ['title'],
    'formFields': ['title'],
    'detailFields': ['title'],
    'actions': {
      'version': 1,
      'items': [
        {
          'id': 'create-order',
          'labelKey': '$_namespace.order.actions.label_4e6577206f72646572',
          'placement': 'listToolbar',
          'kind': 'createRecord',
          'targetDocType': 'Order',
        },
      ],
    },
    'pageLayout': {
      'version': 1,
      'root': {
        'id': 'root',
        'type': 'container',
        'direction': 'row',
        'children': [
          {
            'id': 'orders',
            'type': 'list',
            'binding': {'moduleId': _moduleId, 'docType': 'Order'},
          },
          {
            'id': 'create-form',
            'type': 'form',
            'binding': {'moduleId': _moduleId, 'docType': 'Order'},
          },
          {'id': 'caption', 'type': 'text', 'value': 'Installed orders'},
          {'id': 'create-action', 'type': 'action', 'actionId': 'create-order'},
        ],
      },
    },
  },
};

Future<
  ({
    Directory directory,
    LocalExtensionStore store,
    DocTypeDefinition definition,
  })
>
_openInstalledPage() async {
  final directory = await Directory.systemTemp.createTemp('s056-runtime-');
  final store = await LocalExtensionStore.open(
    factory: databaseFactoryFfiNoIsolate,
    path: '${directory.path}${Platform.pathSeparator}workspace.sqlite3',
    enforceLocalIdentity: true,
  );
  await store.createLocalWorkspace(
    workspaceName: 'S056 runtime workspace',
    ownerDisplayName: 'Workspace Owner',
    username: 'workspace-owner',
    password: 'S056-Local-Owner-Password-2026!',
  );
  await store.authenticateLocalOwner(
    username: 'workspace-owner',
    password: 'S056-Local-Owner-Password-2026!',
  );
  await store.createExtension(
    moduleId: _moduleId,
    displayName: 'S056 runtime',
    description: 'Disposable page runtime fixture.',
  );
  await store.saveDocType(_docType());
  final package = await store.exportLocalPackage(_moduleId);
  await store.remove(_moduleId);
  await store.installLocalPackage(package);
  await store.activate(_moduleId);
  final bundle = await store.readInstalledBundle(_moduleId);
  return (
    directory: directory,
    store: store,
    definition: bundle.docTypes.single,
  );
}

Future<void> _pumpUntilFound(
  WidgetTester tester,
  Finder finder, {
  Finder? alsoFind,
  Finder? mustNotFind,
  required String reason,
}) async {
  final deadline = Stopwatch()..start();
  bool found() =>
      finder.evaluate().isNotEmpty &&
      (alsoFind == null || alsoFind.evaluate().isNotEmpty) &&
      (mustNotFind == null || mustNotFind.evaluate().isEmpty);
  while (!found() && deadline.elapsed < const Duration(seconds: 8)) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 20));
  }
  expect(finder, findsWidgets, reason: reason);
  if (alsoFind != null) expect(alsoFind, findsWidgets, reason: reason);
  if (mustNotFind != null) expect(mustNotFind, findsNothing, reason: reason);
}

void main() {
  setUpAll(sqfliteFfiInit);

  testWidgets(
    'S056-RUNTIME01 installed layout responds to resizing and dispatches trusted actions',
    (tester) async {
      final fixture = (await tester.runAsync(_openInstalledPage))!;
      addTearDown(() async {
        await tester.runAsync(() async {
          await fixture.store.close();
          await fixture.directory.delete(recursive: true);
        });
      });
      tester.view.physicalSize = const Size(1280, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          home: PageLayoutRenderer(
            store: fixture.store,
            applicationService: LocalApplicationService(fixture.store),
            moduleId: _moduleId,
            definition: fixture.definition,
            scope: _scope,
          ),
        ),
      );
      await _pumpUntilFound(
        tester,
        find.text('Installed orders'),
        reason: 'The installed page did not finish loading.',
      );
      await tester.pumpAndSettle();
      expect(find.text('Installed orders'), findsOneWidget);
      expect(find.text('Order'), findsWidgets);
      expect(
        find.byKey(const ValueKey('s056-action:create-action')),
        findsOneWidget,
      );
      tester.view.physicalSize = const Size(480, 900);
      await tester.pump();
      expect(find.text('Installed orders'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('s056-action:create-action')),
        findsOneWidget,
      );
      await tester.runAsync(
        () =>
            tester.tap(find.byKey(const ValueKey('s056-action:create-action'))),
      );
      await _pumpUntilFound(
        tester,
        find.text('Title'),
        reason: 'The trusted action did not open its form.',
      );
      await tester.pumpAndSettle();
      expect(find.text('Title'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'S056-FORM01 declarative form save returns to the page and refreshes its list',
    (tester) async {
      final fixture = (await tester.runAsync(_openInstalledPage))!;
      addTearDown(() async {
        await tester.runAsync(() async {
          await fixture.store.close();
          await fixture.directory.delete(recursive: true);
        });
      });
      tester.view.physicalSize = const Size(1280, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          home: PageLayoutRenderer(
            store: fixture.store,
            applicationService: LocalApplicationService(fixture.store),
            moduleId: _moduleId,
            definition: fixture.definition,
            scope: _scope,
          ),
        ),
      );
      await _pumpUntilFound(
        tester,
        find.text('Installed orders'),
        reason: 'The installed page did not finish loading.',
      );
      await tester.pumpAndSettle();
      await tester.runAsync(
        () => tester.tap(
          find.byKey(const ValueKey('s056-form-open:create-form')),
        ),
      );
      await _pumpUntilFound(
        tester,
        find.text('Title'),
        reason: 'The declarative form did not open.',
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byType(TextFormField).first,
        'Saved from page',
      );
      await tester.ensureVisible(find.text('Save on device'));
      await tester.runAsync(() => tester.tap(find.text('Save on device')));
      await _pumpUntilFound(
        tester,
        find.text('Saved from page'),
        alsoFind: find.byKey(const ValueKey('s056-form-open:create-form')),
        mustNotFind: find.byType(TextFormField),
        reason: 'The page did not return with the newly saved record.',
      );
      await tester.pumpAndSettle();

      expect(find.text('Installed orders'), findsOneWidget);
      expect(find.text('Saved from page'), findsOneWidget);
      final records = (await tester.runAsync(
        () => fixture.store.listRecords(
          moduleId: _moduleId,
          docTypeName: 'Order',
          scope: _scope,
        ),
      ))!;
      expect(records.single.values['title'], 'Saved from page');
      expect(tester.takeException(), isNull);
    },
  );
}
