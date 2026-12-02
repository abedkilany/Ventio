import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/application_runtime/dynamic_record_form_page.dart';
import 'package:ventio_native_client/src/records/local_record_models.dart';

const _moduleId = 'com.example.runtime_calculation_form';
const _scope = RecordScope(
  organizationId: 'runtime-org',
  companyId: 'runtime-company',
  branchId: 'runtime-branch',
);
const _namespace = 'extension.com_example_runtime_calculation_form.order';

Map<String, dynamic> _baseDocType(List<Map<String, dynamic>> fields) => {
  'name': 'Order',
  'moduleId': _moduleId,
  'schemaVersion': 1,
  'kind': 'operational',
  'operations': ['read', 'create', 'update'],
  'fields': fields,
  'permissions': {
    'read': '$_namespace.read',
    'create': '$_namespace.create',
    'update': '$_namespace.update',
  },
  'ui': {
    'listColumns': [fields.first['name']],
    'formFields': fields.map((field) => field['name']).toList(),
    'detailFields': fields.map((field) => field['name']).toList(),
  },
  'label': 'Order',
  'labelKey': '$_namespace.label',
};

Map<String, dynamic> _inputField(String name, String type) => {
  'name': name,
  'type': type,
  'required': true,
  if (type == 'decimal') 'precision': 2,
  'label': name,
  'labelKey': '$_namespace.${name.toLowerCase()}',
};

Map<String, dynamic> _expressionField(
  String name,
  String type,
  Map<String, dynamic> expression,
) => {
  'name': name,
  'type': type,
  'required': true,
  'readOnly': true,
  if (type == 'decimal') 'precision': 2,
  'calculation': {
    'type': 'expression',
    'version': 1,
    'expression': expression,
    'rounding': 'reject',
  },
  'label': name,
  'labelKey': '$_namespace.${name.toLowerCase()}',
};

void main() {
  late Directory directory;
  late LocalExtensionStore store;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('runtime_calc_form_');
    store = await LocalExtensionStore.open(
      factory: databaseFactoryFfiNoIsolate,
      path: '${directory.path}${Platform.pathSeparator}workspace.sqlite3',
      enforceLocalIdentity: false,
    );
  });

  tearDown(() async {
    await store.close();
    await directory.delete(recursive: true);
  });

  testWidgets('editing a source refreshes top-level expression fields', (
    tester,
  ) async {
    final definition = DocTypeDefinition.fromJson(
      _baseDocType([
        _inputField('quantity', 'integer'),
        (_inputField('offset', 'integer')..['readOnly'] = true),
        _expressionField('total', 'integer', {
          'op': 'add',
          'left': {'op': 'field', 'name': 'quantity'},
          'right': {'op': 'field', 'name': 'offset'},
        }),
      ]),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: DynamicRecordFormPage(
          store: store,
          moduleId: _moduleId,
          definition: definition,
          scope: _scope,
          previewOnly: true,
          initialValues: const {'quantity': 2, 'offset': 1},
        ),
      ),
    );
    await tester.pumpAndSettle();

    final quantityField = find.widgetWithText(TextFormField, 'quantity');
    await tester.enterText(quantityField, '5');
    await tester.pumpAndSettle();
    final totalField = find.widgetWithText(TextFormField, 'total');
    expect(tester.widget<TextFormField>(totalField).controller!.text, '6');
  });

  testWidgets('child edits recompute all row formulas and parent aggregates', (
    tester,
  ) async {
    Map<String, dynamic> tableField(String name, String childName) => {
      'name': name,
      'type': 'table',
      'required': true,
      'label': name,
      'labelKey': '$_namespace.$name',
      'childDocType': {
        'name': childName,
        'label': childName,
        'labelKey': '$_namespace.${childName.toLowerCase()}',
        'fields': [
          _inputField('quantity', 'integer'),
          _inputField('unitPrice', 'decimal'),
          _expressionField('lineTotal', 'decimal', {
            'op': 'multiply',
            'left': {'op': 'field', 'name': 'quantity'},
            'right': {'op': 'field', 'name': 'unitPrice'},
          }),
        ],
      },
    };
    final definition = DocTypeDefinition.fromJson(
      _baseDocType([
        tableField('lines', 'OrderLine'),
        tableField('fees', 'OrderFee'),
        _expressionField('total', 'decimal', {
          'op': 'add',
          'left': {
            'op': 'sum',
            'rowsField': 'lines',
            'value': {'op': 'field', 'name': 'lineTotal'},
          },
          'right': {
            'op': 'sum',
            'rowsField': 'fees',
            'value': {'op': 'field', 'name': 'lineTotal'},
          },
        }),
      ]),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: DynamicRecordFormPage(
          store: store,
          moduleId: _moduleId,
          definition: definition,
          scope: _scope,
          previewOnly: true,
          initialValues: const {
            'lines': [
              {'quantity': 1, 'unitPrice': 3},
            ],
            'fees': [
              {'quantity': 1, 'unitPrice': 2},
            ],
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    final quantityCell = find.byWidgetPredicate(
      (widget) => widget is TextFormField && widget.initialValue == '1',
    );
    await tester.enterText(quantityCell.first, '2');
    await tester.pumpAndSettle();

    expect(find.text('6.0'), findsOneWidget);
    final totalField = find.widgetWithText(TextFormField, 'total');
    expect(totalField, findsOneWidget);
    expect(tester.widget<TextFormField>(totalField).controller!.text, '8.0');
    final totalEditor = find.descendant(
      of: totalField,
      matching: find.byType(EditableText),
    );
    expect(tester.widget<EditableText>(totalEditor).readOnly, isTrue);
  });

  testWidgets('record form renders only fields in an authorized projection', (
    tester,
  ) async {
    const visibleValue = 'S043-AUTHORIZED-PROJECTION-SENTINEL';
    const protectedValue = 'S043-PROTECTED-FIELD-SENTINEL';
    final definition = DocTypeDefinition.fromJson(
      _baseDocType([
        _inputField('visibleNote', 'text'),
        _inputField('protectedNote', 'text'),
      ]),
    );
    // This value map represents data already projected by the trusted local
    // field boundary. The legacy masks below only further restrict rendering;
    // they do not authorize access to local fields.
    final authorizedProjection = LocalExtensionRecord(
      recordId: 'projected-order',
      moduleId: _moduleId,
      docTypeName: 'Order',
      scope: _scope,
      schemaVersion: 1,
      revision: 3,
      values: const {'visibleNote': visibleValue},
      updatedAtUtc: DateTime.utc(2026, 12, 2),
      readableFields: const {'visibleNote'},
      writableFields: const {'visibleNote'},
    );

    await tester.pumpWidget(
      MaterialApp(
        home: DynamicRecordFormPage(
          store: store,
          moduleId: _moduleId,
          definition: definition,
          scope: _scope,
          record: authorizedProjection,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text(visibleValue), findsOneWidget);
    expect(find.text('visibleNote'), findsOneWidget);
    expect(find.text('protectedNote'), findsNothing);
    expect(find.text(protectedValue), findsNothing);
    expect(
      tester.widgetList<EditableText>(find.byType(EditableText)).every(
        (editor) => !editor.controller.text.contains(protectedValue),
      ),
      isTrue,
    );
  });

  testWidgets('record form clears values when projection becomes redacted', (
    tester,
  ) async {
    const originalValue = 'S043-FULL-PROJECTION-VALUE';
    const protectedValue = 'S043-FULL-PROJECTION-SECRET';
    const unsavedEdit = 'S043-UNSAVED-OLD-PROJECTION-EDIT';
    const redactedValue = 'S043-REDACTED-PROJECTION-VALUE';
    final definition = DocTypeDefinition.fromJson(
      _baseDocType([
        _inputField('visibleNote', 'text'),
        _inputField('protectedNote', 'text'),
      ]),
    );
    LocalExtensionRecord projection({
      required int revision,
      required Map<String, dynamic> values,
      required Set<String> readableFields,
      required Set<String> writableFields,
    }) => LocalExtensionRecord(
      recordId: 'projection-switch-order',
      moduleId: _moduleId,
      docTypeName: 'Order',
      scope: _scope,
      schemaVersion: 1,
      revision: revision,
      values: values,
      updatedAtUtc: DateTime.utc(2026, 12, 2),
      readableFields: readableFields,
      writableFields: writableFields,
    );

    Widget page(LocalExtensionRecord record) => MaterialApp(
      home: DynamicRecordFormPage(
        store: store,
        moduleId: _moduleId,
        definition: definition,
        scope: _scope,
        record: record,
      ),
    );

    await tester.pumpWidget(
      page(
        projection(
          revision: 1,
          values: const {
            'visibleNote': originalValue,
            'protectedNote': protectedValue,
          },
          readableFields: const {'visibleNote', 'protectedNote'},
          writableFields: const {'visibleNote', 'protectedNote'},
        ),
      ),
    );
    await tester.pumpAndSettle();

    final visibleField = find.widgetWithText(TextFormField, 'visibleNote');
    await tester.enterText(visibleField, unsavedEdit);
    await tester.pump();
    expect(find.text(unsavedEdit), findsOneWidget);
    expect(find.text(protectedValue), findsOneWidget);

    await tester.pumpWidget(
      page(
        projection(
          revision: 2,
          values: const {'visibleNote': redactedValue},
          readableFields: const {'visibleNote'},
          writableFields: const {'visibleNote'},
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text(redactedValue), findsOneWidget);
    expect(find.text(unsavedEdit), findsNothing);
    expect(find.text(originalValue), findsNothing);
    expect(find.text(protectedValue), findsNothing);
    expect(find.text('protectedNote'), findsNothing);
    expect(
      tester.widgetList<EditableText>(find.byType(EditableText)).every(
        (editor) =>
            !editor.controller.text.contains(unsavedEdit) &&
            !editor.controller.text.contains(protectedValue),
      ),
      isTrue,
    );
  });
}
