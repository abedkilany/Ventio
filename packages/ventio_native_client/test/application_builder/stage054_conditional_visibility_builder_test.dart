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
  'ui': {
    'listColumns': ['status'],
    'formFields': ['status', 'active', 'details'],
    'detailFields': ['status', 'active', 'details'],
  },
};

void main() {
  setUpAll(sqfliteFfiInit);

  testWidgets(
    'S054-BUILDER-01 Builder saves typed declarative conditions and rejects scripts',
    (tester) async {
      final temporary = await Directory.systemTemp.createTemp('s054_builder_');
      final store = await LocalExtensionStore.open(
        factory: databaseFactoryFfiNoIsolate,
        path: '${temporary.path}${Platform.pathSeparator}workspace.sqlite3',
        enforceLocalIdentity: false,
      );
      addTearDown(() async {
        await store.close();
        await temporary.delete(recursive: true);
      });
      tester.view.physicalSize = const Size(1200, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await store.createExtension(
        moduleId: _moduleId,
        displayName: 'S054 Conditions',
        description: 'Synthetic conditional visibility fixture.',
      );
      final original = _docType();
      await store.saveDocType(original);

      await tester.pumpWidget(
        MaterialApp(
          home: DocTypeBuilderPage(
            store: store,
            moduleId: _moduleId,
            existing: original,
          ),
        ),
      );
      await tester.pumpAndSettle();

      Future<void> select(String key, String displayedOption) async {
        final control = find.byKey(ValueKey(key));
        await tester.ensureVisible(control);
        await tester.tap(control);
        await tester.pumpAndSettle();
        await tester.tap(find.text(displayedOption).last);
        await tester.pumpAndSettle();
      }

      await select('s054-condition-target', 'details');
      await select('s054-condition-property', 'Visible when');
      await select('s054-condition-source', 'status');
      await select('s054-condition-operator', 'Equals');
      final value = find.byKey(const ValueKey('s054-condition-value'));
      await tester.ensureVisible(value);
      await tester.enterText(value, 'open');
      await tester.tap(find.byKey(const ValueKey('s054-condition-add')));
      await tester.pumpAndSettle();

      await select('s054-condition-target', 'details');
      await select('s054-condition-property', 'Enabled when');
      await select('s054-condition-source', 'active');
      await select('s054-condition-operator', 'Is null');
      final nullOperand = tester.widget<TextFormField>(value);
      expect(nullOperand.enabled, isFalse);
      await tester.tap(find.byKey(const ValueKey('s054-condition-add')));
      await tester.pumpAndSettle();

      // Authoring is a typed selector plus a scalar operand. There is no
      // arbitrary condition/script editor or executable-input control.
      expect(find.byKey(const ValueKey('s054-condition-expression')), findsNothing);
      expect(find.byKey(const ValueKey('s054-condition-script')), findsNothing);

      final save = find.text('Save DocType');
      await tester.scrollUntilVisible(
        save,
        260,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(save);
      await tester.pumpAndSettle();

      final saved = (await store.getDocType(_moduleId, 'Order'))!;
      expect(saved['ui']['formFieldConditions'], [
        {
          'field': 'details',
          'visibleWhen': {
            'version': 1,
            'op': 'eq',
            'field': 'status',
            'value': 'open',
          },
          'enabledWhen': {
            'version': 1,
            'op': 'isNull',
            'field': 'active',
          },
        },
      ]);

      final forged = jsonDecode(jsonEncode(saved)) as Map<String, dynamic>;
      final forgedRule = forged['ui']['formFieldConditions'][0]['visibleWhen'];
      forgedRule['script'] = 'return true;';
      expect(
        () => DocTypeDefinition.fromJson(forged),
        throwsA(isA<ContractError>()),
      );
      await expectLater(
        store.saveDocType(forged),
        throwsA(isA<ContractError>()),
      );
      expect(await store.getDocType(_moduleId, 'Order'), saved);
    },
  );

  testWidgets(
    'S054-BUILDER-02 preserves untouched nested condition groups on save',
    (tester) async {
      final temporary = await Directory.systemTemp.createTemp(
        's054_builder_ast_',
      );
      final store = await LocalExtensionStore.open(
        factory: databaseFactoryFfiNoIsolate,
        path: '${temporary.path}${Platform.pathSeparator}workspace.sqlite3',
        enforceLocalIdentity: false,
      );
      addTearDown(() async {
        await store.close();
        await temporary.delete(recursive: true);
      });
      tester.view.physicalSize = const Size(1200, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await store.createExtension(
        moduleId: _moduleId,
        displayName: 'S054 Conditions',
        description: 'Synthetic nested condition round-trip fixture.',
      );
      final nestedConditions = [
        {
          'field': 'details',
          'visibleWhen': {
            'version': 1,
            'op': 'and',
            'children': [
              {
                'version': 1,
                'op': 'eq',
                'field': 'status',
                'value': 'open',
              },
              {
                'version': 1,
                'op': 'or',
                'children': [
                  {
                    'version': 1,
                    'op': 'eq',
                    'field': 'active',
                    'value': true,
                  },
                  {
                    'version': 1,
                    'op': 'isNull',
                    'field': 'active',
                  },
                ],
              },
            ],
          },
          'enabledWhen': {
            'version': 1,
            'op': 'notNull',
            'field': 'status',
          },
        },
      ];
      final original = _docType();
      (original['ui'] as Map<String, dynamic>)['formFieldConditions'] =
          nestedConditions;
      await store.saveDocType(original);

      await tester.pumpWidget(
        MaterialApp(
          home: DocTypeBuilderPage(
            store: store,
            moduleId: _moduleId,
            existing: original,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final save = find.text('Save DocType');
      await tester.scrollUntilVisible(
        save,
        260,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(save);
      await tester.pumpAndSettle();

      final saved = (await store.getDocType(_moduleId, 'Order'))!;
      expect(saved['ui']['formFieldConditions'], nestedConditions);
    },
  );
}
