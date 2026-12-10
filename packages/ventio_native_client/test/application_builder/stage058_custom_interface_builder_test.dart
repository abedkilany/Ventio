// S058 builder component configuration assertions. Source-only; NOT_RUN.
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_builder/doctype_builder_page.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';

const _moduleId = 'com.example.s058_builder';

Map<String, dynamic> _doctype() => {
  'name': 'WorkItem',
  'moduleId': _moduleId,
  'schemaVersion': 1,
  'kind': 'operational',
  'label': 'Work item',
  'labelKey': 'extension.com_example_s058_builder.work_item.label',
  'operations': ['read', 'create', 'update'],
  'permissions': {
    'read': 'extension.com_example_s058_builder.work_item.read',
    'create': 'extension.com_example_s058_builder.work_item.create',
    'update': 'extension.com_example_s058_builder.work_item.update',
  },
  'fields': [
    {
      'name': 'title',
      'type': 'text',
      'required': true,
      'maxLength': 120,
      'label': 'Title',
      'labelKey': 'extension.com_example_s058_builder.work_item.title',
    },
    {
      'name': 'amount',
      'type': 'decimal',
      'required': false,
      'precision': 2,
      'label': 'Amount',
      'labelKey': 'extension.com_example_s058_builder.work_item.amount',
    },
  ],
  'ui': {
    'listColumns': ['title', 'amount'],
    'formFields': ['title', 'amount'],
    'detailFields': ['title', 'amount'],
  },
};

Future<({Directory directory, LocalExtensionStore store})>
_openFixture() async {
  final directory = await Directory.systemTemp.createTemp('s058-builder-');
  final store = await LocalExtensionStore.open(
    factory: databaseFactoryFfiNoIsolate,
    path: '${directory.path}/workspace.sqlite3',
    enforceLocalIdentity: false,
    singleInstance: false,
  );
  await store.createExtension(
    moduleId: _moduleId,
    displayName: 'S058 builder fixture',
    description: 'Synthetic page-layout builder fixture.',
  );
  await store.saveDocType(_doctype());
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
  Map<String, dynamic>? metadata;
  while (deadline.elapsed < const Duration(seconds: 8)) {
    final remaining = const Duration(seconds: 8) - deadline.elapsed;
    if (remaining <= Duration.zero) break;
    metadata = await tester.runAsync<Map<String, dynamic>?>(() async {
      try {
        return await store.getDocType(_moduleId, 'WorkItem').timeout(remaining);
      } on TimeoutException {
        return null;
      }
    });
    final layout = (metadata?['ui'] as Map?)?['pageLayout'];
    final children = layout is Map
        ? ((layout['root'] as Map?)?['children'] as List?)
        : null;
    if (children?.length == 3) return metadata!;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 20));
  }
  fail('The S058 builder did not persist its configured components.');
}

void main() {
  setUpAll(sqfliteFfiInit);

  testWidgets(
    'S058-BUILDER01 configures reusable sections metrics and table columns',
    (tester) async {
      final fixture = (await tester.runAsync(_openFixture))!;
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
        () => fixture.store.getDocType(_moduleId, 'WorkItem'),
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

      await _show(tester, find.byKey(const ValueKey('s056-add-section')));
      await tester.tap(find.byKey(const ValueKey('s056-add-section')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('s058-section-title')),
        'Financial summary',
      );
      await tester.tap(find.byKey(const ValueKey('s058-section-add')));
      await tester.pumpAndSettle();

      await _show(tester, find.byKey(const ValueKey('s056-add-metric')));
      await tester.tap(find.byKey(const ValueKey('s056-add-metric')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('s058-metric-aggregation')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sum').last);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('s058-metric-add')));
      await tester.pumpAndSettle();

      await _show(tester, find.byKey(const ValueKey('s056-add-table')));
      await tester.tap(find.byKey(const ValueKey('s056-add-table')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('s058-table-add')));
      await tester.pumpAndSettle();

      await _show(tester, find.byKey(const ValueKey('s055-action-save')));
      await tester.runAsync(
        () => tester.tap(find.byKey(const ValueKey('s055-action-save'))),
      );
      final saved = await _waitForSavedLayout(tester, fixture.store);
      final layout = PageLayoutDefinition.fromJson(
        (saved['ui'] as Map)['pageLayout'],
        actions: const [],
      );
      expect(layout.root.children.map((node) => node.type), [
        'section',
        'metric',
        'table',
      ]);
      expect(layout.root.children.first.title, 'Financial summary');
      expect(layout.root.children[1].metricAggregation, 'sum');
      expect(layout.root.children[1].metricField, 'amount');
      expect(layout.root.children.last.columns, ['title', 'amount']);

      final package = await tester.runAsync(
        () => fixture.store.exportLocalPackage(_moduleId),
      );
      final roundTrip = fixture.store.parseLocalPackage(package!);
      expect(
        canonicalJson(
          (roundTrip.docTypeJson.single['ui'] as Map)['pageLayout'],
        ),
        canonicalJson((saved['ui'] as Map)['pageLayout']),
      );
    },
  );
}
