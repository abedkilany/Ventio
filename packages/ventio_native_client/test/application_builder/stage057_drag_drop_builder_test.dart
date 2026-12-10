// S057 builder interaction coverage. Source-only under D-W02-003; NOT_RUN.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_builder/doctype_builder_page.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';

const _moduleId = 'com.example.s057_layout';
const _namespace = 'extension.com_example_s057_layout';

Map<String, dynamic> _docType() => {
  'name': 'Order',
  'moduleId': _moduleId,
  'schemaVersion': 1,
  'kind': 'operational',
  'label': 'Order',
  'labelKey': '$_namespace.order.label',
  'operations': ['read', 'create', 'update'],
  'permissions': {
    'read': '$_namespace.order.read',
    'create': '$_namespace.order.create',
    'update': '$_namespace.order.update',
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
    {
      'name': 'notes',
      'type': 'text',
      'required': false,
      'maxLength': 120,
      'label': 'Notes',
      'labelKey': '$_namespace.order.notes',
    },
    {
      'name': 'priority',
      'type': 'text',
      'required': false,
      'maxLength': 40,
      'label': 'Priority',
      'labelKey': '$_namespace.order.priority',
    },
  ],
  'ui': {
    'listColumns': ['title', 'notes'],
    'formFields': ['title', 'notes', 'priority'],
    'formSections': [
      {
        'id': 'general',
        'label': 'General',
        'labelKey': '$_namespace.order.section.general.label',
        'fields': ['title', 'notes'],
      },
      {
        'id': 'secondary',
        'label': 'Secondary',
        'labelKey': '$_namespace.order.section.secondary.label',
        'fields': ['priority'],
      },
    ],
    'detailFields': ['title', 'notes', 'priority'],
    'pageTitle': 'Order',
    'pageTitleKey': '$_namespace.order.page_title',
    'pageIcon': 'list',
    'pageOrder': 0,
    'pageLayout': {
      'version': 1,
      'root': {
        'id': 'root',
        'type': 'container',
        'direction': 'row',
        'children': [
          {'id': 'text-one', 'type': 'text', 'value': 'One'},
          {'id': 'text-two', 'type': 'text', 'value': 'Two'},
          {
            'id': 'outer',
            'type': 'container',
            'direction': 'column',
            'children': [
              {
                'id': 'inner',
                'type': 'container',
                'direction': 'row',
                'children': [
                  {'id': 'nested-text', 'type': 'text', 'value': 'Nested'},
                ],
              },
            ],
          },
        ],
      },
    },
  },
};

Future<({Directory directory, LocalExtensionStore store})>
_openFixture() async {
  final directory = await Directory.systemTemp.createTemp('s057-builder-');
  final store = await LocalExtensionStore.open(
    factory: databaseFactoryFfiNoIsolate,
    path: '${directory.path}/workspace.sqlite3',
    enforceLocalIdentity: false,
    singleInstance: false,
  );
  await store.createExtension(
    moduleId: _moduleId,
    displayName: 'S057 builder',
    description: 'Disposable layout editor fixture.',
  );
  await store.saveDocType(_docType());
  return (directory: directory, store: store);
}

Future<void> _closeFixture(
  WidgetTester tester,
  ({Directory directory, LocalExtensionStore store}) fixture,
) async {
  await tester.runAsync(() async {
    await fixture.store.close();
    await fixture.directory.delete(recursive: true);
  });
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
    maxScrolls: 50,
  );
  await Scrollable.ensureVisible(tester.element(control), alignment: 0.5);
  await tester.pumpAndSettle();
  expect(control.hitTestable(), findsOneWidget);
}

Future<Map<String, dynamic>?> _readDocType(
  WidgetTester tester,
  LocalExtensionStore store,
) => tester.runAsync<Map<String, dynamic>?>(
  () => store.getDocType(_moduleId, 'Order'),
);

Future<void> _saveAndWait(
  WidgetTester tester,
  LocalExtensionStore store,
) async {
  final save = find.byKey(const ValueKey('s055-action-save'));
  await _show(tester, save);
  await tester.runAsync(() => tester.tap(save));
  final deadline = Stopwatch()..start();
  while (deadline.elapsed < const Duration(seconds: 8)) {
    if (find.text('Layout fixture saved').evaluate().isNotEmpty) {
      expect(await _readDocType(tester, store), isNotNull);
      return;
    }
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 20));
  }
  fail('The builder did not save its metadata before the deadline.');
}

Future<void> _openBuilder(
  WidgetTester tester,
  LocalExtensionStore store, {
  Map<String, dynamic>? existing,
}) async {
  tester.view.physicalSize = const Size(1280, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final definition = existing ?? await _readDocType(tester, store);
  var didSave = false;
  await tester.pumpWidget(
    MaterialApp(
      key: UniqueKey(),
      home: StatefulBuilder(
        builder: (context, setState) => Scaffold(
          body: TextButton(
            onPressed: () async {
              final result = await Navigator.of(context).push<bool>(
                MaterialPageRoute<bool>(
                  builder: (_) => DocTypeBuilderPage(
                    store: store,
                    moduleId: _moduleId,
                    existing: definition,
                  ),
                ),
              );
              if (context.mounted) setState(() => didSave = result == true);
            },
            child: Text(
              didSave ? 'Layout fixture saved' : 'Open layout fixture',
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open layout fixture'));
  await tester.pumpAndSettle();
}

Future<void> _drag(WidgetTester tester, Finder source, Finder target) async {
  final gesture = await tester.startGesture(tester.getCenter(source));
  await tester.pump(const Duration(milliseconds: 600));
  await gesture.moveTo(tester.getCenter(target));
  await tester.pump(const Duration(milliseconds: 80));
  await gesture.up();
  await tester.pumpAndSettle();
}

Map<String, dynamic> _layout(Map<String, dynamic> metadata) =>
    Map<String, dynamic>.from(((metadata['ui'] as Map)['pageLayout'] as Map));

List<String> _rootOrder(Map<String, dynamic> metadata) =>
    (((_layout(metadata)['root'] as Map)['children'] as List)
        .map((node) => (node as Map)['id']! as String)
        .toList());

void main() {
  setUpAll(sqfliteFfiInit);

  group('S057 layout builder', () {
    testWidgets('S057-DRAG01 moves components within the same container', (
      tester,
    ) async {
      final fixture = (await tester.runAsync(_openFixture))!;
      addTearDown(() => _closeFixture(tester, fixture));
      await _openBuilder(tester, fixture.store);
      await _show(tester, find.byKey(const ValueKey('s056-node:text-one')));
      await _drag(
        tester,
        find.byKey(const ValueKey('s056-node:text-one')),
        find.byKey(const ValueKey('s057-drop-before:root:2')),
      );
      await _saveAndWait(tester, fixture.store);

      final saved = (await _readDocType(tester, fixture.store))!;
      expect(_rootOrder(saved), ['text-two', 'text-one', 'outer']);
    });

    testWidgets('S057-DRAG02 moves components into a valid nested container', (
      tester,
    ) async {
      final fixture = (await tester.runAsync(_openFixture))!;
      addTearDown(() => _closeFixture(tester, fixture));
      await _openBuilder(tester, fixture.store);
      await _show(tester, find.byKey(const ValueKey('s056-node:text-one')));
      await _drag(
        tester,
        find.byKey(const ValueKey('s056-node:text-one')),
        find.byKey(const ValueKey('s057-drop-end:outer')),
      );
      await _saveAndWait(tester, fixture.store);

      final saved = (await _readDocType(tester, fixture.store))!;
      final children = (_layout(saved)['root'] as Map)['children'] as List;
      final outer = children.whereType<Map>().singleWhere(
        (node) => node['id'] == 'outer',
      );
      expect((outer['children'] as List).map((node) => (node as Map)['id']), [
        'inner',
        'text-one',
      ]);
    });

    testWidgets(
      'S057-KEYBOARD01 reorders a component with accessible controls',
      (tester) async {
        final fixture = (await tester.runAsync(_openFixture))!;
        addTearDown(() => _closeFixture(tester, fixture));
        await _openBuilder(tester, fixture.store);
        final moveDown = find.byKey(const ValueKey('s057-move-down:text-one'));
        await _show(tester, moveDown);
        await tester.tap(moveDown);
        await tester.pump();
        await _saveAndWait(tester, fixture.store);

        expect(_rootOrder((await _readDocType(tester, fixture.store))!), [
          'text-two',
          'text-one',
          'outer',
        ]);
      },
    );

    testWidgets('S057-FIELD-DRAG01 moves a field between valid form sections', (
      tester,
    ) async {
      final fixture = (await tester.runAsync(_openFixture))!;
      addTearDown(() => _closeFixture(tester, fixture));
      await _openBuilder(tester, fixture.store);
      final field = find.byKey(
        const ValueKey('s051-section-field:general:title'),
      );
      final target = find.byKey(
        const ValueKey('s057-field-drop-end:secondary'),
      );
      await _show(tester, field);
      await _drag(tester, field, target);
      await _saveAndWait(tester, fixture.store);

      final saved = (await _readDocType(tester, fixture.store))!;
      final sections = (saved['ui'] as Map)['formSections'] as List;
      expect((sections[0] as Map)['fields'], ['notes']);
      expect((sections[1] as Map)['fields'], ['priority', 'title']);
    });

    testWidgets(
      'S057-FIELD-KEYBOARD01 keeps keyboard field ordering available',
      (tester) async {
        final fixture = (await tester.runAsync(_openFixture))!;
        addTearDown(() => _closeFixture(tester, fixture));
        await _openBuilder(tester, fixture.store);
        final moveDown = find.byKey(
          const ValueKey('s051-section-field-move-down:general:title'),
        );
        await _show(tester, moveDown);
        await tester.tap(moveDown);
        await tester.pump();
        await _saveAndWait(tester, fixture.store);

        final sections =
            ((await _readDocType(tester, fixture.store))!['ui']
                    as Map)['formSections']
                as List;
        expect((sections[0] as Map)['fields'], ['notes', 'title']);
      },
    );

    testWidgets('S057-CANCEL01 restores the original tree before save', (
      tester,
    ) async {
      final fixture = (await tester.runAsync(_openFixture))!;
      addTearDown(() => _closeFixture(tester, fixture));
      final original = (await _readDocType(tester, fixture.store))!;
      await _openBuilder(tester, fixture.store);
      final moveDown = find.byKey(const ValueKey('s057-move-down:text-one'));
      await _show(tester, moveDown);
      await tester.tap(moveDown);
      await tester.pump();
      final cancel = find.byKey(const ValueKey('s057-layout-cancel'));
      await _show(tester, cancel);
      await tester.tap(cancel);
      await tester.pump();
      await _saveAndWait(tester, fixture.store);

      expect(
        canonicalJson(_layout((await _readDocType(tester, fixture.store))!)),
        canonicalJson(_layout(original)),
      );
    });

    testWidgets(
      'S057-INVALID01 rejects dropping a container into its descendant',
      (tester) async {
        final fixture = (await tester.runAsync(_openFixture))!;
        addTearDown(() => _closeFixture(tester, fixture));
        final original = (await _readDocType(tester, fixture.store))!;
        await _openBuilder(tester, fixture.store);
        final source = find.byKey(const ValueKey('s056-node:outer'));
        final descendant = find.byKey(
          const ValueKey('s057-drop-before:inner:0'),
        );
        await _show(tester, source);
        await _drag(tester, source, descendant);
        await _saveAndWait(tester, fixture.store);

        final saved = (await _readDocType(tester, fixture.store))!;
        expect(canonicalJson(_layout(saved)), canonicalJson(_layout(original)));
      },
    );

    testWidgets('S057-UNDO01 restores the prior layout order', (tester) async {
      final fixture = (await tester.runAsync(_openFixture))!;
      addTearDown(() => _closeFixture(tester, fixture));
      await _openBuilder(tester, fixture.store);
      final moveDown = find.byKey(const ValueKey('s057-move-down:text-one'));
      await _show(tester, moveDown);
      await tester.tap(moveDown);
      await tester.pump();
      final undo = find.byKey(const ValueKey('s057-layout-undo'));
      await _show(tester, undo);
      await tester.tap(undo);
      await tester.pump();
      await _saveAndWait(tester, fixture.store);

      expect(_rootOrder((await _readDocType(tester, fixture.store))!), [
        'text-one',
        'text-two',
        'outer',
      ]);
    });

    testWidgets(
      'S057-REOPEN01 preserves deterministic layout metadata equality',
      (tester) async {
        final fixture = (await tester.runAsync(_openFixture))!;
        addTearDown(() => _closeFixture(tester, fixture));
        await _openBuilder(tester, fixture.store);
        final moveDown = find.byKey(const ValueKey('s057-move-down:text-one'));
        await _show(tester, moveDown);
        await tester.tap(moveDown);
        await tester.pump();
        await _saveAndWait(tester, fixture.store);
        final saved = (await _readDocType(tester, fixture.store))!;
        final savedUi = Map<String, dynamic>.from(saved['ui'] as Map);

        await _openBuilder(tester, fixture.store, existing: saved);
        await _saveAndWait(tester, fixture.store);
        final reopened = (await _readDocType(tester, fixture.store))!;
        final reopenedUi = Map<String, dynamic>.from(reopened['ui'] as Map);

        expect(canonicalJson(reopenedUi), canonicalJson(savedUi));
        expect(
          PageLayoutDefinition.fromJson(
            reopenedUi['pageLayout'],
            actions: const [],
          ).toJson(),
          _layout(reopened),
        );
      },
    );
  });
}
