import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_builder/doctype_builder_page.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';

// S055 Builder source assertions for frozen L-031 keys and metadata. All
// assertions remain NOT_RUN under D-005.
const _moduleId = 'com.example.s055_actions_builder';
const _namespace = 'extension.com_example_s055_actions_builder';

Map<String, dynamic> _docType(String name) => {
  'name': name,
  'moduleId': _moduleId,
  'schemaVersion': 1,
  'kind': 'operational',
  'label': name,
  'labelKey': '$_namespace.${name.toLowerCase()}.label',
  'operations': ['read', 'create', 'update', 'delete'],
  'permissions': {
    'read': '$_namespace.${name.toLowerCase()}.read',
    'create': '$_namespace.${name.toLowerCase()}.create',
    'update': '$_namespace.${name.toLowerCase()}.update',
    'delete': '$_namespace.${name.toLowerCase()}.delete',
  },
  'fields': [
    {
      'name': 'title',
      'type': 'text',
      'required': true,
      'maxLength': 80,
      'label': 'Title',
      'labelKey': '$_namespace.${name.toLowerCase()}.title',
    },
  ],
  'ui': {
    'listColumns': ['title'],
    'formFields': ['title'],
    'detailFields': ['title'],
  },
};

Future<({Directory directory, LocalExtensionStore store})> _openStore(
  String suffix,
) async {
  final directory = Directory.systemTemp.createTempSync('s055_$suffix-');
  final store = await LocalExtensionStore.open(
    factory: databaseFactoryFfiNoIsolate,
    path: '${directory.path}${Platform.pathSeparator}workspace.sqlite3',
    enforceLocalIdentity: false,
  );
  await store.createExtension(
    moduleId: _moduleId,
    displayName: 'S055 Builder fixture',
    description: 'Disposable declarative action fixture.',
  );
  await store.saveDocType(_docType('Order'));
  await store.saveDocType(_docType('Invoice'));
  return (directory: directory, store: store);
}

void _selectValue<T>(WidgetTester tester, String key, T value) {
  final dropdown = tester.widget<DropdownButton<T>>(
    find.descendant(
      of: find.byKey(ValueKey(key)),
      matching: find.byType(DropdownButton<T>),
    ),
  );
  expect(dropdown.onChanged, isNotNull);
  dropdown.onChanged!(value);
}

Future<void> _showBuilderControl(WidgetTester tester, Finder control) async {
  final builderScrollable = find.descendant(
    of: find.byKey(const ValueKey('doctype-builder-scroll')),
    matching: find.byType(Scrollable),
  ).first;
  expect(builderScrollable, findsOneWidget);
  await tester.scrollUntilVisible(
    control,
    300,
    scrollable: builderScrollable,
    maxScrolls: 40,
  );
}

Set<String> _actionTargetOptions(WidgetTester tester) => tester
    .widget<DropdownButton<String>>(
      find.descendant(
        of: find.byKey(const ValueKey('s055-action-target-doctype')),
        matching: find.byType(DropdownButton<String>),
      ),
    )
    .items!
    .map((item) => item.value)
    .whereType<String>()
    .toSet();

Future<void> _waitForActionTarget(
  WidgetTester tester,
  String target,
) async {
  final deadline = Stopwatch()..start();
  while (!_actionTargetOptions(tester).contains(target) &&
      deadline.elapsed < const Duration(seconds: 8)) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 20));
  }
  expect(
    _actionTargetOptions(tester),
    contains(target),
    reason: 'The action target catalog did not load before editing.',
  );
}

Future<Map<String, dynamic>> _waitForSavedAction(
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
        return await store
            .getDocType(_moduleId, 'Order')
            .timeout(remaining);
      } on TimeoutException {
        return null;
      }
    });
    final actions = saved?['ui']?['actions'];
    if (actions is Map &&
        actions['items'] is List &&
        (actions['items'] as List).any(
          (item) => item is Map && item['id'] == 'open-invoices',
        )) {
      return saved!;
    }
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 20));
  }
  fail('The Builder did not persist the action before the deadline.');
}

void main() {
  setUpAll(sqfliteFfiInit);

  test('S055-ALLOW02 metadata without actions preserves legacy shape', () {
    final legacy = _docType('Order');
    expect(DocTypeDefinition.fromJson(legacy).actions, isEmpty);
    final ui = legacy['ui'] as Map<String, dynamic>;
    expect(ui.containsKey('actions'), isFalse);
  });

  testWidgets(
    'S055-BUILD01 allowed placement and kind matrix has no executable inputs',
    (tester) async {
      final fixture =
          (await tester.runAsync(() => _openStore('matrix')))!;
      addTearDown(() async {
        await tester.runAsync(() async {
          await fixture.store.close();
          await fixture.directory.delete(recursive: true);
        });
      });
      tester.view.physicalSize = const Size(1200, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          home: DocTypeBuilderPage(
            store: fixture.store,
            moduleId: _moduleId,
            existing: _docType('Order'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await _showBuilderControl(
        tester,
        find.byKey(const ValueKey('s055-action-add')),
      );
      await tester.tap(find.byKey(const ValueKey('s055-action-add')));
      await tester.pumpAndSettle();

      const expected = <String, Set<String>>{
        'listToolbar': {'openList', 'createRecord'},
        'listRow': {'openRecord', 'editRecord', 'deleteRecord'},
        'recordDetails': {'openList', 'editRecord', 'deleteRecord'},
      };
      for (final entry in expected.entries) {
        _selectValue<String>(tester, 's055-action-placement', entry.key);
        await tester.pumpAndSettle();
        final kinds = tester
            .widget<DropdownButton<String>>(
              find.descendant(
                of: find.byKey(const ValueKey('s055-action-kind')),
                matching: find.byType(DropdownButton<String>),
              ),
            )
            .items!
            .map((item) => item.value)
            .whereType<String>()
            .toSet();
        expect(kinds, entry.value);
      }

      final actionKeys = <String>{
        's055-action-add',
        's055-action-id',
        's055-action-label',
        's055-action-placement',
        's055-action-kind',
        's055-action-target-doctype',
      };
      for (final key in actionKeys) {
        expect(find.byKey(ValueKey(key)), findsOneWidget);
      }
      await _showBuilderControl(
        tester,
        find.byKey(const ValueKey('s055-action-save')),
      );
      expect(find.byKey(const ValueKey('s055-action-save')), findsOneWidget);
      expect(find.byKey(const ValueKey('s055-action-script')), findsNothing);
      expect(find.byKey(const ValueKey('s055-action-callback')), findsNothing);
      expect(find.byKey(const ValueKey('s055-action-url')), findsNothing);
      expect(find.byKey(const ValueKey('s055-action-sql')), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'S055-BUILD02 saves, reopens, exports and installs one same-app action',
    (tester) async {
      final source = (await tester.runAsync(() => _openStore('source')))!;
      final target =
          (await tester.runAsync(
            () => LocalExtensionStore.open(
              factory: databaseFactoryFfiNoIsolate,
              path:
                  '${source.directory.path}${Platform.pathSeparator}target.sqlite3',
              enforceLocalIdentity: false,
            ),
          ))!;
      addTearDown(() async {
        await tester.runAsync(() async {
          await source.store.close();
          await target.close();
          await source.directory.delete(recursive: true);
        });
      });
      tester.view.physicalSize = const Size(1200, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          home: DocTypeBuilderPage(
            store: source.store,
            moduleId: _moduleId,
            existing: _docType('Order'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await _showBuilderControl(
        tester,
        find.byKey(const ValueKey('s055-action-add')),
      );
      await tester.tap(find.byKey(const ValueKey('s055-action-add')));
      await tester.pumpAndSettle();
      await _waitForActionTarget(tester, 'Invoice');
      await tester.enterText(
        find.byKey(const ValueKey('s055-action-id')),
        'open-invoices',
      );
      await tester.enterText(
        find.byKey(const ValueKey('s055-action-label')),
        'Open invoices',
      );
      _selectValue<String>(tester, 's055-action-placement', 'listToolbar');
      await tester.pumpAndSettle();
      _selectValue<String>(tester, 's055-action-kind', 'openList');
      _selectValue<String>(tester, 's055-action-target-doctype', 'Invoice');
      await _showBuilderControl(
        tester,
        find.byKey(const ValueKey('s055-action-add')),
      );
      await tester.tap(find.byKey(const ValueKey('s055-action-add')));
      await tester.pumpAndSettle();
      await _showBuilderControl(
        tester,
        find.byKey(const ValueKey('s055-action-save')),
      );
      await tester.runAsync(
        () => tester.tap(
          find.byKey(const ValueKey('s055-action-save')).hitTestable(),
        ),
      );
      await tester.pumpAndSettle();

      final saved = await _waitForSavedAction(tester, source.store);
      final actions = saved['ui']['actions'] as Map<String, dynamic>;
      expect(actions.keys.toSet(), {'version', 'items'});
      expect(actions['version'], 1);
      final items = (actions['items'] as List).cast<Map<String, dynamic>>();
      expect(items, hasLength(1));
      expect(items.single.keys.toSet(), {
        'id',
        'labelKey',
        'placement',
        'kind',
        'targetDocType',
      });
      expect(items.single, {
        'id': 'open-invoices',
        'labelKey': items.single['labelKey'],
        'placement': 'listToolbar',
        'kind': 'openList',
        'targetDocType': 'Invoice',
      });
      final labelKey = items.single['labelKey'] as String;

      await tester.pumpWidget(
        MaterialApp(
          key: const ValueKey('s055-reopened-builder-app'),
          home: DocTypeBuilderPage(
            store: source.store,
            moduleId: _moduleId,
            existing: saved,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await _showBuilderControl(
        tester,
        find.byKey(const ValueKey('s055-action-remove:open-invoices')),
      );
      expect(
        find.byKey(const ValueKey('s055-action-remove:open-invoices')),
        findsOneWidget,
      );

      final exported =
          (await tester.runAsync(
            () => source.store.exportLocalPackage(_moduleId),
          ))!;
      final bundle = source.store.parseLocalPackage(exported);
      expect(bundle.englishCatalog[labelKey], 'Open invoices');
      final decoded =
          jsonDecode(jsonEncode(bundle.toJson())) as Map<String, dynamic>;
      final missingActionLabel =
          jsonDecode(jsonEncode(decoded)) as Map<String, dynamic>;
      (missingActionLabel['englishCatalog'] as Map<String, dynamic>).remove(
        labelKey,
      );
      expect(
        () => ExtensionBundle.fromJson(missingActionLabel),
        throwsA(isA<ContractError>()),
      );
      final unknownTarget =
          jsonDecode(jsonEncode(decoded)) as Map<String, dynamic>;
      final targetDocType = (unknownTarget['docTypes'] as List)
          .cast<Map<String, dynamic>>()
          .singleWhere((type) => type['name'] == 'Order');
      final targetUi = targetDocType['ui'] as Map<String, dynamic>;
      final targetActions = targetUi['actions'] as Map<String, dynamic>;
      final targetItems = (targetActions['items'] as List)
          .cast<Map<String, dynamic>>();
      targetItems.single['targetDocType'] = 'Missing';
      expect(
        () => ExtensionBundle.fromJson(unknownTarget),
        throwsA(isA<ContractError>()),
      );
      await tester.runAsync(() => target.installLocalPackage(exported));
      final reopened =
          (await tester.runAsync(
            () => target.getDocType(_moduleId, 'Order'),
          ))!;
      expect(
        canonicalJson(reopened['ui']['actions']),
        canonicalJson(saved['ui']['actions']),
      );
      final exportedAgain =
          (await tester.runAsync(() => target.exportBundle(_moduleId)))!;
      expect(exportedAgain.englishCatalog[labelKey], 'Open invoices');
      expect(tester.takeException(), isNull);
    },
  );

  test(
    'S055-ALLOW01 action metadata rejects executable or invalid declarations',
    () {
      final base = _docType('Order');
      Map<String, dynamic> action({
        String id = 'open-invoices',
        String kind = 'openList',
        String placement = 'listToolbar',
      }) => {
        'id': id,
        'labelKey': '$_namespace.open_invoices',
        'placement': placement,
        'kind': kind,
        'targetDocType': 'Invoice',
      };
      final invalid = <Map<String, dynamic>>[
        action(id: 'bad-action', kind: 'deleteRecord'),
        action(id: 'unknown-action-kind', kind: 'runCustomCode'),
        {...action(id: 'bad-action'), 'script': 'delete everything'},
        {
          ...action(id: 'bad-action'),
          'targetDocType': '../Invoice',
          'callback': 'arbitrary-handler',
        },
        action(id: 'open invoices'),
        action(id: 'οpen-invoices'),
      ];
      for (final item in invalid) {
        final candidate = jsonDecode(jsonEncode(base)) as Map<String, dynamic>;
        (candidate['ui'] as Map<String, dynamic>)['actions'] = {
          'version': 1,
          'items': [item],
        };
        expect(
          () => DocTypeDefinition.fromJson(candidate),
          throwsA(isA<ContractError>()),
        );
      }

      final nullWrapper = jsonDecode(jsonEncode(base)) as Map<String, dynamic>;
      (nullWrapper['ui'] as Map<String, dynamic>)['actions'] = null;
      expect(
        () => DocTypeDefinition.fromJson(nullWrapper),
        throwsA(isA<ContractError>()),
      );

      final invalidWrappers = <Map<String, dynamic>>[
        // The ui.actions wrapper must declare both version and items.
        {
          'items': [action()],
        },
        {
          'version': 2,
          'items': [action()],
        },
        {'version': 1},
        {
          'version': 1,
          'items': [action()],
          'script': 'not metadata',
        },
      ];
      for (final wrapper in invalidWrappers) {
        final candidate = jsonDecode(jsonEncode(base)) as Map<String, dynamic>;
        (candidate['ui'] as Map<String, dynamic>)['actions'] = wrapper;
        expect(
          () => DocTypeDefinition.fromJson(candidate),
          throwsA(isA<ContractError>()),
        );
      }

      final duplicateIds = jsonDecode(jsonEncode(base)) as Map<String, dynamic>;
      (duplicateIds['ui'] as Map<String, dynamic>)['actions'] = {
        'version': 1,
        'items': [
          action(),
          action(placement: 'recordDetails', kind: 'editRecord'),
        ],
      };
      expect(
        () => DocTypeDefinition.fromJson(duplicateIds),
        throwsA(isA<ContractError>()),
      );

      final tooMany = jsonDecode(jsonEncode(base)) as Map<String, dynamic>;
      (tooMany['ui'] as Map<String, dynamic>)['actions'] = {
        'version': 1,
        'items': [
          for (var index = 0; index < 17; index++) action(id: 'action-$index'),
        ],
      };
      expect(
        () => DocTypeDefinition.fromJson(tooMany),
        throwsA(isA<ContractError>()),
      );
    },
  );
}
