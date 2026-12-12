// S056 builder and package assertions. Source only; execution is NOT_RUN.
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_builder/doctype_builder_page.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';

const _moduleId = 'com.example.s056_pages';
const _namespace = 'extension.com_example_s056_pages';

Map<String, dynamic> _docType({
  List<Map<String, dynamic>> actions = const [],
}) => {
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
    if (actions.isNotEmpty) 'actions': {'version': 1, 'items': actions},
  },
};

Map<String, dynamic> _action() => {
  'id': 'create-order',
  'labelKey': '$_namespace.order.actions.label_4e6577206f72646572',
  'placement': 'listToolbar',
  'kind': 'createRecord',
  'targetDocType': 'Order',
};

Future<({Directory directory, LocalExtensionStore store})> _openStore() async {
  final directory = await Directory.systemTemp.createTemp('s056-builder-');
  final store = await LocalExtensionStore.open(
    factory: databaseFactoryFfiNoIsolate,
    path: '${directory.path}${Platform.pathSeparator}workspace.sqlite3',
    enforceLocalIdentity: false,
  );
  await store.createExtension(
    moduleId: _moduleId,
    displayName: 'S056 pages',
    description: 'Disposable S056 fixture.',
  );
  await store.saveDocType(_docType(actions: [_action()]));
  return (directory: directory, store: store);
}

Future<void> _show(WidgetTester tester, Finder control) async {
  final scrollable = find
      .descendant(
        of: find.byKey(const ValueKey('doctype-builder-scroll')),
        matching: find.byType(Scrollable),
      )
      .first;
  await tester.scrollUntilVisible(
    control,
    300,
    scrollable: scrollable,
    maxScrolls: 40,
  );
  await Scrollable.ensureVisible(tester.element(control), alignment: 0.5);
  await tester.pumpAndSettle();
  expect(control.hitTestable(), findsOneWidget);
}

Future<Map<String, dynamic>> _waitForSavedLayout(
  WidgetTester tester,
  LocalExtensionStore store,
) async {
  final deadline = Stopwatch()..start();
  Map<String, dynamic>? saved;
  while (deadline.elapsed < const Duration(seconds: 8)) {
    final remaining = const Duration(seconds: 8) - deadline.elapsed;
    if (remaining <= Duration.zero) break;
    saved = await tester.runAsync<Map<String, dynamic>?>(() async {
      try {
        return await store.getDocType(_moduleId, 'Order').timeout(remaining);
      } on TimeoutException {
        return null;
      }
    });
    final layout = (saved?['ui'] as Map?)?['pageLayout'];
    final children = layout is Map
        ? ((layout['root'] as Map?)?['children'] as List?)
        : null;
    if (children?.length == 4) return saved!;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 20));
  }
  fail('The Builder did not persist the page layout before the deadline.');
}

void main() {
  setUpAll(sqfliteFfiInit);

  testWidgets(
    'S056-BUILDER01 composes previews saves reopens and packages supported components',
    (tester) async {
      final fixture = (await tester.runAsync(() => _openStore()))!;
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

      final existing = (await tester.runAsync(
        () => fixture.store.getDocType(_moduleId, 'Order'),
      ))!;
      await tester.pumpWidget(
        MaterialApp(
          home: DocTypeBuilderPage(
            store: fixture.store,
            moduleId: _moduleId,
            existing: existing,
          ),
        ),
      );
      await tester.pumpAndSettle();
      for (final type in const ['list', 'form']) {
        await _show(tester, find.byKey(ValueKey('s056-add-$type')));
        await tester.tap(find.byKey(ValueKey('s056-add-$type')));
        await tester.pumpAndSettle();
      }
      await _show(tester, find.byKey(const ValueKey('s056-add-text')));
      await tester.tap(find.byKey(const ValueKey('s056-add-text')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('s056-text-value')),
        'Orders for review',
      );
      await tester.tap(find.text('Add').last);
      await tester.pumpAndSettle();
      await _show(tester, find.byKey(const ValueKey('s056-add-action')));
      await tester.tap(find.byKey(const ValueKey('s056-add-action')));
      await tester.pumpAndSettle();

      await _show(tester, find.byKey(const ValueKey('s056-preview-layout')));
      await tester.tap(find.byKey(const ValueKey('s056-preview-layout')));
      await tester.pumpAndSettle();
      expect(find.text('Orders for review'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('s058-list-preview:s056-list-1')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('s056-form-preview:s056-form-2')),
        findsOneWidget,
      );
      expect(find.text('Sample data only · Preview'), findsNWidgets(2));
      expect(
        find.byKey(const ValueKey('s056-action:s056-action-4')),
        findsOneWidget,
      );
      await tester.pageBack();
      await tester.pumpAndSettle();

      await _show(tester, find.byKey(const ValueKey('s055-action-save')));
      await tester.runAsync(
        () => tester.tap(find.byKey(const ValueKey('s055-action-save'))),
      );
      final saved = await _waitForSavedLayout(tester, fixture.store);
      await tester.pumpAndSettle();
      final rawLayout = (saved['ui'] as Map)['pageLayout'] as Map;
      expect(rawLayout['version'], 1);
      final children = (rawLayout['root'] as Map)['children'] as List;
      expect(children.map((node) => (node as Map)['type']).toList(), [
        'list',
        'form',
        'text',
        'action',
      ]);
      final package = (await tester.runAsync(
        () => fixture.store.exportLocalPackage(_moduleId),
      ))!;
      final parsed = fixture.store.parseLocalPackage(package);
      expect(
        canonicalJson((parsed.docTypeJson.single['ui'] as Map)['pageLayout']),
        canonicalJson(rawLayout),
      );
      expect(tester.takeException(), isNull);
    },
  );

  test(
    'S056-BUILDER02 legacy metadata remains without implicit page layout',
    () {
      final legacy = DocTypeDefinition.fromJson(_docType());
      expect(legacy.pageLayout, isNull);
      expect(((_docType()['ui']) as Map).containsKey('pageLayout'), isFalse);
    },
  );
}
