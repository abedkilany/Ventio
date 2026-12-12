import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_builder/doctype_builder_page.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';

// S054 Builder source assertion. D-005 prohibits execution; this definition is
// retained as NOT_RUN evidence until the authorized acceptance batch.
const _moduleId = 'com.example.s054_conditions';
const _namespace = 'extension.com_example_s054_conditions.order';

Map<String, dynamic> _docType() => {
  'name': 'Order',
  'moduleId': _moduleId,
  'schemaVersion': 1,
  'kind': 'operational',
  'label': 'Order',
  'labelKey': '$_namespace.label',
  'operations': ['read', 'create', 'update'],
  'permissions': {
    'read': '$_namespace.read',
    'create': '$_namespace.create',
    'update': '$_namespace.update',
  },
  'fields': [
    {
      'name': 'status',
      'type': 'text',
      'required': true,
      'maxLength': 40,
      'label': 'Status',
      'labelKey': '$_namespace.status',
    },
    {
      'name': 'active',
      'type': 'boolean',
      'required': false,
      'label': 'Active',
      'labelKey': '$_namespace.active',
    },
    {
      'name': 'details',
      'type': 'long_text',
      'required': false,
      'label': 'Details',
      'labelKey': '$_namespace.details',
    },
  ],
  'ui': <String, dynamic>{
    'listColumns': ['status'],
    'formFields': ['status', 'active', 'details'],
    'detailFields': ['status', 'active', 'details'],
  },
};

Future<void> _reveal(WidgetTester tester, Finder finder) async {
  if (finder.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      finder,
      260,
      scrollable: find.byType(Scrollable).first,
    );
  }
  await Scrollable.ensureVisible(tester.element(finder), alignment: 0.5);
  await tester.pumpAndSettle();
  expect(finder.hitTestable(), findsOneWidget);
}

Future<LocalExtensionStore> _seed(
  WidgetTester tester,
  Map<String, dynamic> metadata,
  String description,
) async {
  return (await tester.runAsync(() async {
    final temporary = await Directory.systemTemp.createTemp('s054_builder_');
    addTearDown(() async {
      await temporary.delete(recursive: true);
    });
    final store = await LocalExtensionStore.open(
      factory: databaseFactoryFfiNoIsolate,
      path: '${temporary.path}${Platform.pathSeparator}workspace.sqlite3',
      enforceLocalIdentity: false,
    );
    addTearDown(store.close);
    await store.createExtension(
      moduleId: _moduleId,
      displayName: 'S054 Conditions',
      description: description,
    );
    await store.saveDocType(metadata);
    return store;
  }))!;
}

Future<Completer<bool?>> _openBuilder(
  WidgetTester tester,
  LocalExtensionStore store,
  Map<String, dynamic> metadata,
) async {
  final result = Completer<bool?>();
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () async {
              result.complete(
                await Navigator.of(context).push<bool>(
                  MaterialPageRoute<bool>(
                    builder: (_) => DocTypeBuilderPage(
                      store: store,
                      moduleId: _moduleId,
                      existing: metadata,
                    ),
                  ),
                ),
              );
            },
            child: const Text('Open S054 Builder'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open S054 Builder'));
  await tester.pumpAndSettle();
  return result;
}

Future<void> _saveBuilder(WidgetTester tester, Completer<bool?> result) async {
  final save = find.byKey(const ValueKey('s055-action-save'));
  await _reveal(tester, save);
  await tester.runAsync(() => tester.tap(save.hitTestable()));
  final deadline = Stopwatch()..start();
  while (!result.isCompleted && deadline.elapsed < const Duration(seconds: 8)) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 20));
    final snackbars = find.byType(SnackBar).evaluate().toList();
    if (snackbars.isNotEmpty) {
      fail(
        'Builder rejected save: ${(snackbars.first.widget as SnackBar).content}',
      );
    }
    if (find.byType(AlertDialog).evaluate().isNotEmpty) {
      fail('Unexpected schema review while editing an empty DocType.');
    }
  }
  expect(result.isCompleted, isTrue, reason: 'Builder did not finish saving.');
  expect(await result.future, isTrue);
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(sqfliteFfiInit);

  testWidgets(
    'S054-BUILDER-01 Builder saves typed declarative conditions and rejects scripts',
    (tester) async {
      final original = _docType();
      final store = await _seed(
        tester,
        original,
        'Synthetic conditional visibility fixture.',
      );
      tester.view.physicalSize = const Size(1200, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final saveResult = await _openBuilder(tester, store, original);

      Future<void> select(String key, String displayedOption) async {
        final control = find.byKey(ValueKey(key));
        await _reveal(tester, control);
        await tester.tap(control.hitTestable());
        await tester.pumpAndSettle();
        final option = find.text(displayedOption).hitTestable().last;
        await tester.tap(option);
        await tester.pumpAndSettle();
      }

      await select('s054-condition-target', 'details');
      await select('s054-condition-property', 'Visible when');
      await select('s054-condition-source', 'status');
      await select('s054-condition-operator', 'Equals');
      final value = find.byKey(const ValueKey('s054-condition-value'));
      await _reveal(tester, value);
      await tester.enterText(value, 'open');
      final add = find.byKey(const ValueKey('s054-condition-add'));
      await _reveal(tester, add);
      expect(tester.widget<FilledButton>(add).onPressed, isNotNull);
      await tester.tap(add.hitTestable());
      await tester.pumpAndSettle();

      await select('s054-condition-target', 'details');
      await select('s054-condition-property', 'Enabled when');
      await select('s054-condition-source', 'active');
      await select('s054-condition-operator', 'Is null');
      final nullOperand = tester.widget<TextFormField>(value);
      expect(nullOperand.enabled, isFalse);
      await _reveal(tester, add);
      expect(tester.widget<FilledButton>(add).onPressed, isNotNull);
      await tester.tap(add.hitTestable());
      await tester.pumpAndSettle();

      // Authoring is a typed selector plus a scalar operand. There is no
      // arbitrary condition/script editor or executable-input control.
      expect(
        find.byKey(const ValueKey('s054-condition-expression')),
        findsNothing,
      );
      expect(find.byKey(const ValueKey('s054-condition-script')), findsNothing);

      await _saveBuilder(tester, saveResult);

      final saved = (await tester.runAsync(
        () => store.getDocType(_moduleId, 'Order'),
      ))!;
      expect(saved['ui']['formFieldConditions'], [
        {
          'field': 'details',
          'visibleWhen': {
            'version': 1,
            'op': 'eq',
            'field': 'status',
            'value': 'open',
          },
          'enabledWhen': {'version': 1, 'op': 'isNull', 'field': 'active'},
        },
      ]);

      final forged = jsonDecode(jsonEncode(saved)) as Map<String, dynamic>;
      final forgedRule = forged['ui']['formFieldConditions'][0]['visibleWhen'];
      forgedRule['script'] = 'return true;';
      expect(
        () => DocTypeDefinition.fromJson(forged),
        throwsA(isA<ContractError>()),
      );
      await tester.runAsync(() async {
        await expectLater(
          store.saveDocType(forged),
          throwsA(isA<ContractError>()),
        );
        expect(await store.getDocType(_moduleId, 'Order'), saved);
      });
    },
  );

  testWidgets(
    'S054-BUILDER-02 preserves untouched nested condition groups on save',
    (tester) async {
      final nestedConditions = [
        {
          'field': 'details',
          'visibleWhen': {
            'version': 1,
            'op': 'and',
            'children': [
              {'version': 1, 'op': 'eq', 'field': 'status', 'value': 'open'},
              {
                'version': 1,
                'op': 'or',
                'children': [
                  {'version': 1, 'op': 'eq', 'field': 'active', 'value': true},
                  {'version': 1, 'op': 'isNull', 'field': 'active'},
                ],
              },
            ],
          },
          'enabledWhen': {'version': 1, 'op': 'notNull', 'field': 'status'},
        },
      ];
      final original = _docType();
      (original['ui'] as Map<String, dynamic>)['formFieldConditions'] =
          nestedConditions;
      final store = await _seed(
        tester,
        original,
        'Synthetic nested condition round-trip fixture.',
      );
      tester.view.physicalSize = const Size(1200, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final saveResult = await _openBuilder(tester, store, original);

      await _saveBuilder(tester, saveResult);

      final saved = (await tester.runAsync(
        () => store.getDocType(_moduleId, 'Order'),
      ))!;
      expect(saved['ui']['formFieldConditions'], nestedConditions);
    },
  );
}
