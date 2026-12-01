import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/application_runtime/dynamic_record_form_page.dart';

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
  'labelKey': '$_namespace.$name',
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
  'labelKey': '$_namespace.$name',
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

    final quantityField = find.byWidgetPredicate(
      (widget) =>
          widget is TextFormField &&
          widget.decoration?.labelText == 'quantity',
    );
    await tester.enterText(quantityField, '5');
    await tester.pumpAndSettle();
    final totalField = find.byWidgetPredicate(
      (widget) =>
          widget is TextFormField &&
          widget.decoration?.labelText == 'total',
    );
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
        'labelKey': '$_namespace.$childName',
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
    final totalField = find.byWidgetPredicate(
      (widget) =>
          widget is TextFormField &&
          widget.controller?.text == '8.0' &&
          widget.readOnly,
    );
    expect(totalField, findsOneWidget);
    expect(tester.widget<TextFormField>(totalField).controller!.text, '8.0');
  });
}
