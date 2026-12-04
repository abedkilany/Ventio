import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/application_runtime/dynamic_record_form_page.dart';
import 'package:ventio_native_client/src/identity/local_identity_repository.dart';
import 'package:ventio_native_client/src/local_data/local_store_transaction.dart';
import 'package:ventio_native_client/src/records/local_record_field_permissions_repository.dart';
import 'package:ventio_native_client/src/records/local_record_permissions_repository.dart';
import 'package:ventio_native_client/src/platform/applications/local_application_service.dart';
import 'package:ventio_native_client/src/schema/local_schema_repository.dart';

// S054 runtime form source assertions. Member access is composed through the
// internal verified-session path and real S043 projection. All remain NOT_RUN.
const _module = 'com.example.s054_form';
const _scope = RecordScope(
  organizationId: 's054-form-org',
  companyId: 's054-form-company',
  branchId: 's054-form-branch',
);
const _ownerPassword = 'S054-Form-Owner-2026!';
const _memberPassword = 'S054-Form-Member-2026!';
const _protectedSentinel = 'S054-PROTECTED-DEPENDENCY-SENTINEL';
const _alternateProtectedSentinel = 'S054-ALTERNATE-PRIVATE-VALUE';
const _draftSentinel = 'S054-HIDDEN-DRAFT-RETAINED';

Map<String, dynamic> _leaf(String op, String field, [Object? value]) => {
  'version': 1,
  'op': op,
  'field': field,
  if (op == 'eq' || op == 'ne') 'value': value,
};

List<Map<String, dynamic>> _conditions({
  required String source,
  required String op,
  Object? value,
  bool requireWhenVisible = true,
}) => [
  {
    'field': 'details',
    'visibleWhen': _leaf(op, source, value),
    'enabledWhen': _leaf('eq', 'status', 'open'),
    if (requireWhenVisible) 'requiredWhen': _leaf(op, source, value),
  },
];

Map<String, dynamic> _docType({
  required List<Map<String, dynamic>> conditions,
}) => {
  'name': 'Order',
  'moduleId': _module,
  'schemaVersion': 1,
  'kind': 'operational',
  'label': 'Order',
  'labelKey': 'extension.com_example_s054_form.order.label',
  'operations': ['read', 'create', 'update'],
  'permissions': {
    'read': 'extension.com_example_s054_form.order.read',
    'create': 'extension.com_example_s054_form.order.create',
    'update': 'extension.com_example_s054_form.order.update',
  },
  'fields': [
    {
      'name': 'status',
      'type': 'text',
      'required': true,
      'maxLength': 40,
      'label': 'Status',
      'labelKey': 'extension.com_example_s054_form.order.status',
    },
    {
      'name': 'details',
      'type': 'text',
      'required': false,
      'maxLength': 120,
      'label': 'Details',
      'labelKey': 'extension.com_example_s054_form.order.details',
    },
    {
      'name': 'secret',
      'type': 'text',
      'required': false,
      'maxLength': 120,
      'label': 'Private gate',
      'labelKey': 'extension.com_example_s054_form.order.private_gate',
    },
  ],
  'ui': {
    'listColumns': ['status'],
    'formFields': ['status', 'details', 'secret'],
    'formSections': [
      {
        'id': 'overview',
        'label': 'Overview',
        'labelKey': 'extension.com_example_s054_form.order.section.overview',
        'fields': ['status'],
      },
      {
        'id': 'additional',
        'label': 'Additional details',
        'labelKey': 'extension.com_example_s054_form.order.section.additional',
        'fields': ['details', 'secret'],
      },
    ],
    'detailFields': ['status', 'details', 'secret'],
    'formFieldConditions': conditions,
  },
};

Map<String, dynamic> _falseZeroDocType() {
  final json = _docType(conditions: const []);
  json['fields'] = <Map<String, dynamic>>[
    ...(json['fields'] as List).cast<Map<String, dynamic>>(),
    {
      'name': 'enabled',
      'type': 'boolean',
      'required': false,
      'label': 'Enabled',
      'labelKey': 'extension.com_example_s054_form.order.enabled',
    },
    {
      'name': 'retryCount',
      'type': 'integer',
      'required': false,
      'label': 'Retry count',
      'labelKey': 'extension.com_example_s054_form.order.retry_count',
    },
    {
      'name': 'rate',
      'type': 'decimal',
      'required': false,
      'precision': 2,
      'label': 'Rate',
      'labelKey': 'extension.com_example_s054_form.order.rate',
    },
    {
      'name': 'textZero',
      'type': 'text',
      'required': false,
      'maxLength': 40,
      'label': 'Text zero',
      'labelKey': 'extension.com_example_s054_form.order.text_zero',
    },
    {
      'name': 'longTextFalse',
      'type': 'long_text',
      'required': false,
      'maxLength': 120,
      'label': 'Long text false',
      'labelKey': 'extension.com_example_s054_form.order.long_text_false',
    },
    {
      'name': 'enumZero',
      'type': 'enum',
      'required': false,
      'enumValues': ['0', 'false'],
      'enumLabels': {
        '0': {
          'label': 'Zero',
          'labelKey': 'extension.com_example_s054_form.order.enum_zero.zero',
        },
        'false': {
          'label': 'False',
          'labelKey': 'extension.com_example_s054_form.order.enum_zero.false',
        },
      },
      'label': 'Enum zero',
      'labelKey': 'extension.com_example_s054_form.order.enum_zero',
    },
    {
      'name': 'epochDate',
      'type': 'date',
      'required': false,
      'label': 'Epoch date',
      'labelKey': 'extension.com_example_s054_form.order.epoch_date',
    },
    {
      'name': 'epochDateTime',
      'type': 'datetime',
      'required': false,
      'label': 'Epoch date time',
      'labelKey': 'extension.com_example_s054_form.order.epoch_date_time',
    },
    {
      'name': 'retryDetails',
      'type': 'text',
      'required': false,
      'maxLength': 120,
      'label': 'Retry details',
      'labelKey': 'extension.com_example_s054_form.order.retry_details',
    },
    {
      'name': 'rateDetails',
      'type': 'text',
      'required': false,
      'maxLength': 120,
      'label': 'Rate details',
      'labelKey': 'extension.com_example_s054_form.order.rate_details',
    },
    {
      'name': 'textDetails',
      'type': 'text',
      'required': false,
      'maxLength': 120,
      'label': 'Text details',
      'labelKey': 'extension.com_example_s054_form.order.text_details',
    },
    {
      'name': 'longTextDetails',
      'type': 'text',
      'required': false,
      'maxLength': 120,
      'label': 'Long text details',
      'labelKey': 'extension.com_example_s054_form.order.long_text_details',
    },
    {
      'name': 'enumDetails',
      'type': 'text',
      'required': false,
      'maxLength': 120,
      'label': 'Enum details',
      'labelKey': 'extension.com_example_s054_form.order.enum_details',
    },
    {
      'name': 'dateDetails',
      'type': 'text',
      'required': false,
      'maxLength': 120,
      'label': 'Date details',
      'labelKey': 'extension.com_example_s054_form.order.date_details',
    },
    {
      'name': 'dateTimeDetails',
      'type': 'text',
      'required': false,
      'maxLength': 120,
      'label': 'Date time details',
      'labelKey': 'extension.com_example_s054_form.order.date_time_details',
    },
  ];
  (json['ui'] as Map<String, dynamic>)
    ..remove('formSections')
    ..['formFields'] = [
      'status',
      'enabled',
      'retryCount',
      'rate',
      'textZero',
      'longTextFalse',
      'enumZero',
      'epochDate',
      'epochDateTime',
      'details',
      'retryDetails',
      'rateDetails',
      'textDetails',
      'longTextDetails',
      'enumDetails',
      'dateDetails',
      'dateTimeDetails',
      'secret',
    ]
    ..['detailFields'] = [
      'status',
      'enabled',
      'retryCount',
      'rate',
      'textZero',
      'longTextFalse',
      'enumZero',
      'epochDate',
      'epochDateTime',
      'details',
      'retryDetails',
      'rateDetails',
      'textDetails',
      'longTextDetails',
      'enumDetails',
      'dateDetails',
      'dateTimeDetails',
      'secret',
    ]
    ..['formFieldConditions'] = [
      {'field': 'details', 'visibleWhen': _leaf('eq', 'enabled', false)},
      {'field': 'retryDetails', 'visibleWhen': _leaf('eq', 'retryCount', 0)},
      {'field': 'rateDetails', 'visibleWhen': _leaf('eq', 'rate', 0.0)},
      {'field': 'textDetails', 'visibleWhen': _leaf('eq', 'textZero', '0')},
      {
        'field': 'longTextDetails',
        'visibleWhen': _leaf('eq', 'longTextFalse', 'false'),
      },
      {'field': 'enumDetails', 'visibleWhen': _leaf('eq', 'enumZero', '0')},
      {
        'field': 'dateDetails',
        'visibleWhen': _leaf('eq', 'epochDate', '1970-01-01'),
      },
      {
        'field': 'dateTimeDetails',
        'visibleWhen': _leaf('eq', 'epochDateTime', '1970-01-01T00:00:00Z'),
      },
    ];
  return json;
}

Future<LocalExtensionStore> _createOwnerStore(
  String path, {
  Map<String, dynamic>? docType,
}) async {
  final store = await LocalExtensionStore.open(
    factory: databaseFactoryFfiNoIsolate,
    path: path,
    enforceLocalIdentity: true,
    singleInstance: false,
  );
  await store.createLocalWorkspace(
    workspaceName: 'S054 form workspace',
    ownerDisplayName: 'Workspace Owner',
    username: 's054-form-owner',
    password: _ownerPassword,
  );
  await store.createExtension(
    moduleId: _module,
    displayName: 'S054 Form Conditions',
    description: 'Synthetic local conditional form.',
  );
  await store.saveDocType(
    docType ??
        _docType(
          conditions: [
            {
              'field': 'details',
              'visibleWhen': _leaf('ne', 'status', 'closed'),
              'enabledWhen': _leaf('eq', 'status', 'open'),
              'requiredWhen': _leaf('eq', 'status', 'open'),
            },
          ],
        ),
  );
  await store.activate(_module);
  return store;
}

Future<LocalRecordPermissionsRepository> _ownerRowPermissions({
  required LocalStoreTransactionCoordinator transactions,
  required LocalIdentityRepository identity,
  required LocalSchemaRepository schema,
}) async {
  return LocalRecordPermissionsRepository(
    transactions: transactions,
    identity: identity,
    schema: schema,
  );
}

// Real SQLite authorization must complete outside the widget fake clock.
Future<T> _real<T>(WidgetTester tester, Future<T> Function() action) async =>
    (await tester.runAsync(action)) as T;

void _configureViewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(1200, 2600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Finder _formSaveAction() => find.ancestor(
  of: find.byIcon(Icons.save_outlined),
  matching: find.byWidgetPredicate((widget) => widget is FilledButton),
);

Future<void> _settleAuthorizedForm(
  WidgetTester tester, {
  bool allowClosed = false,
  bool denied = false,
}) async {
  final save = _formSaveAction();
  bool ready() {
    final page = find.byType(DynamicRecordFormPage);
    if (allowClosed && page.evaluate().isEmpty) return true;
    if (denied) {
      return page.evaluate().length == 1 &&
          find.byType(Form).evaluate().isEmpty;
    }
    return save.evaluate().length == 1 &&
        tester.widget<FilledButton>(save).onPressed != null &&
        find.byType(LinearProgressIndicator).evaluate().isEmpty;
  }

  final deadline = Stopwatch()..start();
  await tester.pump();
  while (!ready() && deadline.elapsed < const Duration(seconds: 8)) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 20));
  }
  expect(ready(), isTrue, reason: 'Real form authorization must finish.');
  await tester.pumpAndSettle();
}

Future<void> _enterReal(WidgetTester tester, Finder field, String value) async {
  await tester.ensureVisible(field);
  await tester.runAsync(() => tester.enterText(field, value));
}

Future<void> _tapReal(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  expect(finder.hitTestable(), findsOneWidget);
  await tester.runAsync(() => tester.tap(finder.hitTestable()));
}

void main() {
  setUpAll(sqfliteFfiInit);

  testWidgets(
    'S054-TOGGLE-01 reevaluates visibility, enabled, and required state',
    (tester) async {
      _configureViewport(tester);
      final directory = await _real(
        tester,
        () => Directory.systemTemp.createTemp('s054_toggle_'),
      );
      final path =
          '${directory.path}${Platform.pathSeparator}workspace.sqlite3';
      final store = await _real(tester, () => _createOwnerStore(path));
      addTearDown(() async {
        await store.close();
        await directory.delete(recursive: true);
      });

      await tester.runAsync(() async {
        await tester.pumpWidget(
          MaterialApp(
            home: DynamicRecordFormPage(
              store: store,
              moduleId: _module,
              definition: DocTypeDefinition.fromJson(
                (await store.getDocType(_module, 'Order'))!,
              ),
              scope: _scope,
              initialValues: const {'status': 'closed'},
              initialRecordId: 's054-toggle-new',
            ),
          ),
        );
      });
      await _settleAuthorizedForm(tester);
      expect(find.text('Details'), findsNothing);
      expect(find.text('Private gate'), findsOneWidget);
      expect(
        tester
            .widget<TextFormField>(
              find.widgetWithText(TextFormField, 'Private gate'),
            )
            .enabled,
        isTrue,
        reason:
            'Fields without a condition keep default visible/enabled behavior.',
      );

      await _enterReal(
        tester,
        find.widgetWithText(TextFormField, 'Status'),
        'open',
      );
      await _settleAuthorizedForm(tester);
      expect(find.text('Details'), findsOneWidget);
      final detailsInput = find.descendant(
        of: find.widgetWithText(TextFormField, 'Details'),
        matching: find.byType(TextField),
      );
      expect(tester.widget<TextField>(detailsInput).readOnly, isFalse);

      await _enterReal(
        tester,
        find.widgetWithText(TextFormField, 'Details'),
        _draftSentinel,
      );
      await _enterReal(
        tester,
        find.widgetWithText(TextFormField, 'Status'),
        'locked',
      );
      await _settleAuthorizedForm(tester);
      expect(find.text('Details'), findsOneWidget);
      expect(tester.widget<TextField>(detailsInput).readOnly, isTrue);
      final editor = find.descendant(
        of: detailsInput,
        matching: find.byType(EditableText),
      );
      expect(tester.widget<EditableText>(editor).readOnly, isTrue);
      await _enterReal(
        tester,
        find.widgetWithText(TextFormField, 'Status'),
        'closed',
      );
      await _settleAuthorizedForm(tester);
      expect(find.text('Details'), findsNothing);

      await _enterReal(
        tester,
        find.widgetWithText(TextFormField, 'Status'),
        'open',
      );
      await _settleAuthorizedForm(tester);
      expect(
        tester
            .widget<TextFormField>(
              find.widgetWithText(TextFormField, 'Details'),
            )
            .controller!
            .text,
        _draftSentinel,
        reason: 'Hiding a readable field must retain its in-progress value.',
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('S054-NULL-01 missing and null match; empty remains distinct', (
    tester,
  ) async {
    _configureViewport(tester);
    final directory = await _real(
      tester,
      () => Directory.systemTemp.createTemp('s054_null_'),
    );
    final path = '${directory.path}${Platform.pathSeparator}workspace.sqlite3';
    final metadata = _docType(
      conditions: _conditions(
        source: 'secret',
        op: 'isNull',
        requireWhenVisible: false,
      ),
    );
    final store = await _real(
      tester,
      () => _createOwnerStore(path, docType: metadata),
    );
    addTearDown(() async {
      await store.close();
      await directory.delete(recursive: true);
    });
    final definition = DocTypeDefinition.fromJson(metadata);

    await tester.runAsync(() async {
      await tester.pumpWidget(
        MaterialApp(
          home: DynamicRecordFormPage(
            store: store,
            moduleId: _module,
            definition: definition,
            scope: _scope,
            initialValues: const {'status': 'open'},
            initialRecordId: 's054-null-new',
          ),
        ),
      );
    });
    await _settleAuthorizedForm(tester);
    expect(find.text('Details'), findsOneWidget);

    await _enterReal(
      tester,
      find.widgetWithText(TextFormField, 'Private gate'),
      'non-null',
    );
    await _settleAuthorizedForm(tester);
    expect(find.text('Details'), findsNothing);
    await _enterReal(
      tester,
      find.widgetWithText(TextFormField, 'Private gate'),
      '',
    );
    await _settleAuthorizedForm(tester);
    expect(
      find.text('Details'),
      findsNothing,
      reason: 'An empty string is a value, not null or missing.',
    );

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    await tester.runAsync(() async {
      await tester.pumpWidget(
        MaterialApp(
          home: DynamicRecordFormPage(
            store: store,
            moduleId: _module,
            definition: definition,
            scope: _scope,
            initialValues: const {'status': 'open', 'secret': null},
            initialRecordId: 's054-null-new',
          ),
        ),
      );
    });
    await _settleAuthorizedForm(tester);
    expect(find.text('Details'), findsOneWidget);

    // An explicitly supplied empty initial value is distinct from null.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    await tester.runAsync(() async {
      await tester.pumpWidget(
        MaterialApp(
          home: DynamicRecordFormPage(
            store: store,
            moduleId: _module,
            definition: definition,
            scope: _scope,
            initialValues: const {'status': 'open', 'secret': ''},
            initialRecordId: 's054-null-new',
          ),
        ),
      );
    });
    await _settleAuthorizedForm(tester);
    expect(find.text('Details'), findsNothing);
  });

  testWidgets(
    'S054-NULL-02 false, zero, and typed scalar values reevaluate at runtime',
    (tester) async {
      _configureViewport(tester);
      final directory = await _real(
        tester,
        () => Directory.systemTemp.createTemp('s054_false_zero_'),
      );
      final path =
          '${directory.path}${Platform.pathSeparator}workspace.sqlite3';
      final rawDefinition = _falseZeroDocType();
      final store = await _real(
        tester,
        () => _createOwnerStore(path, docType: rawDefinition),
      );
      addTearDown(() async {
        await store.close();
        await directory.delete(recursive: true);
      });
      final definition = DocTypeDefinition.fromJson(rawDefinition);

      await tester.runAsync(() async {
        await tester.pumpWidget(
          MaterialApp(
            home: DynamicRecordFormPage(
              store: store,
              moduleId: _module,
              definition: definition,
              scope: _scope,
              initialValues: const {
                'status': 'open',
                'enabled': false,
                'retryCount': 0,
                'rate': 0.0,
                'textZero': '0',
                'longTextFalse': 'false',
                'enumZero': '0',
                'epochDate': '1970-01-01',
                'epochDateTime': '1970-01-01T00:00:00Z',
              },
              initialRecordId: 's054-false-zero-new',
            ),
          ),
        );
      });
      await _settleAuthorizedForm(tester);

      expect(find.text('Details'), findsOneWidget);
      expect(find.text('Retry details'), findsOneWidget);
      expect(find.text('Rate details'), findsOneWidget);
      expect(find.text('Text details'), findsOneWidget);
      expect(find.text('Long text details'), findsOneWidget);
      expect(find.text('Enum details'), findsOneWidget);
      expect(find.text('Date details'), findsOneWidget);
      expect(find.text('Date time details'), findsOneWidget);

      await _tapReal(tester, find.widgetWithText(CheckboxListTile, 'Enabled'));
      await _settleAuthorizedForm(tester);
      expect(find.text('Details'), findsNothing);

      await _enterReal(
        tester,
        find.widgetWithText(TextFormField, 'Retry count'),
        '1',
      );
      await _settleAuthorizedForm(tester);
      expect(find.text('Retry details'), findsNothing);

      await _enterReal(
        tester,
        find.widgetWithText(TextFormField, 'Rate'),
        '0.01',
      );
      await _settleAuthorizedForm(tester);
      expect(find.text('Rate details'), findsNothing);

      await _enterReal(
        tester,
        find.widgetWithText(TextFormField, 'Text zero'),
        '1',
      );
      await _settleAuthorizedForm(tester);
      expect(find.text('Text details'), findsNothing);

      await _enterReal(
        tester,
        find.widgetWithText(TextFormField, 'Long text false'),
        'true',
      );
      await _settleAuthorizedForm(tester);
      expect(find.text('Long text details'), findsNothing);

      await _tapReal(tester, find.byType(DropdownButtonFormField<String?>));
      await tester.pumpAndSettle();
      await _tapReal(tester, find.text('False').last);
      await _settleAuthorizedForm(tester);
      expect(find.text('Enum details'), findsNothing);

      await _enterReal(
        tester,
        find.widgetWithText(TextFormField, 'Epoch date'),
        '1970-01-02',
      );
      await _settleAuthorizedForm(tester);
      expect(find.text('Date details'), findsNothing);

      await _enterReal(
        tester,
        find.widgetWithText(TextFormField, 'Epoch date time'),
        '1970-01-02T00:00:00Z',
      );
      await _settleAuthorizedForm(tester);
      expect(find.text('Date time details'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('S054-HIDE-01 hidden edit values persist and are not submitted', (
    tester,
  ) async {
    _configureViewport(tester);
    final directory = await _real(
      tester,
      () => Directory.systemTemp.createTemp('s054_hidden_'),
    );
    final path = '${directory.path}${Platform.pathSeparator}workspace.sqlite3';
    var store = await _real(tester, () => _createOwnerStore(path));
    addTearDown(() async {
      await store.close();
      await directory.delete(recursive: true);
    });
    final original = await _real(
      tester,
      () => store.createRecord(
        moduleId: _module,
        docTypeName: 'Order',
        recordId: 's054-hidden-existing',
        scope: _scope,
        values: {'status': 'open', 'details': 'Existing readable value'},
      ),
    );
    final editable = (await _real(
      tester,
      () => store.getRecord(
        moduleId: _module,
        docTypeName: 'Order',
        recordId: original.recordId,
        scope: _scope,
      ),
    ))!;

    await tester.runAsync(() async {
      await tester.pumpWidget(
        MaterialApp(
          home: DynamicRecordFormPage(
            store: store,
            moduleId: _module,
            definition: DocTypeDefinition.fromJson(
              (await store.getDocType(_module, 'Order'))!,
            ),
            scope: _scope,
            record: editable,
            readableFields: editable.readableFields,
            writableFields: editable.writableFields,
            creatableFields: editable.creatableFields,
          ),
        ),
      );
    });
    await _settleAuthorizedForm(tester);
    expect(find.text('Details'), findsOneWidget);
    await _enterReal(
      tester,
      find.widgetWithText(TextFormField, 'Details'),
      _draftSentinel,
    );
    await _settleAuthorizedForm(tester);
    await _enterReal(
      tester,
      find.widgetWithText(TextFormField, 'Status'),
      'closed',
    );
    await _settleAuthorizedForm(tester);
    expect(find.text('Details'), findsNothing);
    await _tapReal(tester, _formSaveAction());
    await _settleAuthorizedForm(tester, allowClosed: true);

    final saved = (await _real(
      tester,
      () => store.getRecord(
        moduleId: _module,
        docTypeName: 'Order',
        recordId: original.recordId,
        scope: _scope,
      ),
    ))!;
    expect(saved.values['status'], 'closed');
    expect(saved.values['details'], 'Existing readable value');
    expect(saved.revision, original.revision + 1);

    await tester.runAsync(() async {
      await tester.pumpWidget(const SizedBox.shrink());
    });
    await _settleAuthorizedForm(tester, allowClosed: true);
    await _real(tester, () => store.close());
    store = await _real(
      tester,
      () => LocalExtensionStore.open(
        factory: databaseFactoryFfiNoIsolate,
        path: path,
        enforceLocalIdentity: true,
        singleInstance: false,
      ),
    );
    await _real(
      tester,
      () => store.authenticateLocalOwner(
        username: 's054-form-owner',
        password: _ownerPassword,
      ),
    );
    final reopenedDefinition = DocTypeDefinition.fromJson(
      (await _real(tester, () => store.getDocType(_module, 'Order')))!,
    );
    final reopenedRecord = (await _real(
      tester,
      () => store.getRecord(
        moduleId: _module,
        docTypeName: 'Order',
        recordId: original.recordId,
        scope: _scope,
      ),
    ))!;
    expect(reopenedRecord.values['status'], 'closed');
    expect(reopenedRecord.values['details'], 'Existing readable value');

    await tester.runAsync(() async {
      await tester.pumpWidget(
        MaterialApp(
          home: DynamicRecordFormPage(
            store: store,
            moduleId: _module,
            definition: reopenedDefinition,
            scope: _scope,
            record: reopenedRecord,
            readableFields: reopenedRecord.readableFields,
            writableFields: reopenedRecord.writableFields,
            creatableFields: reopenedRecord.creatableFields,
          ),
        ),
      );
    });
    await _settleAuthorizedForm(tester);
    expect(find.text('Details'), findsNothing);
    await _enterReal(
      tester,
      find.widgetWithText(TextFormField, 'Status'),
      'open',
    );
    await _settleAuthorizedForm(tester);
    final reopenedDetailsField = tester.widget<TextFormField>(
      find.widgetWithText(TextFormField, 'Details'),
    );
    expect(reopenedDetailsField.enabled, isTrue);
    expect(
      reopenedDetailsField.controller!.text,
      'Existing readable value',
      reason: 'Reopening and reevaluating visibility must retain stored data.',
    );
    await _enterReal(tester, find.widgetWithText(TextFormField, 'Details'), '');
    await _settleAuthorizedForm(tester);
    await _tapReal(tester, _formSaveAction());
    await _settleAuthorizedForm(tester, allowClosed: true);
    final afterConditionalRequiredBlock = (await _real(
      tester,
      () => store.getRecord(
        moduleId: _module,
        docTypeName: 'Order',
        recordId: original.recordId,
        scope: _scope,
      ),
    ))!;
    expect(afterConditionalRequiredBlock.revision, reopenedRecord.revision);
    expect(afterConditionalRequiredBlock.values['status'], 'closed');
    expect(
      afterConditionalRequiredBlock.values['details'],
      'Existing readable value',
    );
  });

  testWidgets(
    'S054-REQ-01 requiredWhileVisible blocks UI save only while visible',
    (tester) async {
      _configureViewport(tester);
      final directory = await _real(
        tester,
        () => Directory.systemTemp.createTemp('s054_required_'),
      );
      final path =
          '${directory.path}${Platform.pathSeparator}workspace.sqlite3';
      final store = await _real(tester, () => _createOwnerStore(path));
      addTearDown(() async {
        await store.close();
        await directory.delete(recursive: true);
      });
      final definition = DocTypeDefinition.fromJson(
        (await _real(tester, () => store.getDocType(_module, 'Order')))!,
      );

      // A saved form pops its route. Keep a real parent route alive,
      // rather than mounting the form as the Navigator's only page.
      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: navigator,
          home: const Scaffold(body: Text('Conditional form test host')),
        ),
      );
      await tester.pumpAndSettle();

      Future<void> openForm(String status, String recordId) async {
        await tester.runAsync(() async {
          // Do not await push: its Future resolves only when the form closes.
          navigator.currentState!.push<bool>(
            MaterialPageRoute<bool>(
              builder: (_) => DynamicRecordFormPage(
                store: store,
                moduleId: _module,
                definition: definition,
                scope: _scope,
                initialValues: {'status': status},
                initialRecordId: recordId,
              ),
            ),
          );
          await tester.pump();
        });
        await _settleAuthorizedForm(tester);
      }

      await openForm('closed', 's054-required-hidden');
      expect(find.text('Details'), findsNothing);
      await _tapReal(tester, _formSaveAction());
      await _settleAuthorizedForm(tester, allowClosed: true);
      expect(find.byType(DynamicRecordFormPage), findsNothing);
      expect(find.text('Conditional form test host'), findsOneWidget);
      expect(
        await _real(
          tester,
          () => store.getRecord(
            moduleId: _module,
            docTypeName: 'Order',
            recordId: 's054-required-hidden',
            scope: _scope,
          ),
        ),
        isNotNull,
        reason:
            'A hidden conditional-required field must not block a valid create.',
      );

      await openForm('open', 's054-required-visible');
      expect(find.text('Details'), findsOneWidget);
      await _tapReal(tester, _formSaveAction());
      await _settleAuthorizedForm(tester);
      expect(find.byType(DynamicRecordFormPage), findsOneWidget);
      expect(
        await _real(
          tester,
          () => store.getRecord(
            moduleId: _module,
            docTypeName: 'Order',
            recordId: 's054-required-visible',
            scope: _scope,
          ),
        ),
        isNull,
        reason:
            'A visible conditional-required field must block an empty UI save.',
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('S054-PERM-01 unreadable S043 condition source fails closed', (
    tester,
  ) async {
    _configureViewport(tester);
    final (memberStore, memberRecord) = await _real(tester, () async {
      final directory = await Directory.systemTemp.createTemp('s054_policy_');
      final path =
          '${directory.path}${Platform.pathSeparator}workspace.sqlite3';
      final seed = await LocalExtensionStore.open(
        factory: databaseFactoryFfiNoIsolate,
        path: path,
        enforceLocalIdentity: false,
        singleInstance: false,
      );
      await seed.createLocalWorkspace(
        workspaceName: 'S054 policy workspace',
        ownerDisplayName: 'Workspace Owner',
        username: 's054-policy-owner',
        password: _ownerPassword,
      );
      await seed.createExtension(
        moduleId: _module,
        displayName: 'S054 Policy Conditions',
        description: '',
      );
      await seed.saveDocType(
        _docType(
          conditions: _conditions(
            source: 'secret',
            op: 'eq',
            value: _protectedSentinel,
            requireWhenVisible: false,
          ),
        ),
      );
      await seed.activate(_module);
      await seed.createRecord(
        moduleId: _module,
        docTypeName: 'Order',
        recordId: 's054-protected-dependency',
        scope: _scope,
        values: {
          'status': 'open',
          'details': 'Protected-dependent target value',
          'secret': _protectedSentinel,
        },
      );
      await seed.createRecord(
        moduleId: _module,
        docTypeName: 'Order',
        recordId: 's054-alternate-protected-dependency',
        scope: _scope,
        values: {
          'status': 'open',
          'details': 'Alternate protected-dependent target value',
          'secret': _alternateProtectedSentinel,
        },
      );
      final member = await seed.createLocalUser(
        username: 's054-form-member',
        displayName: 'S054 Member',
        password: _memberPassword,
      );
      final role = await seed.createLocalRole(name: 'S054 Form Member');
      await seed.assignLocalRole(userId: member.userId, roleId: role.roleId);
      await seed.close();

      final database = await databaseFactoryFfiNoIsolate.openDatabase(
        path,
        options: OpenDatabaseOptions(singleInstance: false),
      );
      final transactions = LocalStoreTransactionCoordinator(database, path);
      final ownerIdentity = LocalIdentityRepository(
        transactions: transactions,
        enforceIdentity: true,
        clock: () => DateTime.utc(2026, 12, 1),
      );
      await ownerIdentity.authenticateLocalOwner(
        username: 's054-policy-owner',
        password: _ownerPassword,
      );
      final ownerSchema = LocalSchemaRepository(
        transactions: transactions,
        identity: ownerIdentity,
      );
      final rowPermissions = await _ownerRowPermissions(
        transactions: transactions,
        identity: ownerIdentity,
        schema: ownerSchema,
      );
      for (final operation in ['read', 'update']) {
        await rowPermissions.setPolicy(
          roleId: role.roleId,
          moduleId: _module,
          docTypeName: 'Order',
          operation: operation,
          effect: 'ALLOW',
          predicate: {'op': 'true'},
        );
        await ownerIdentity.setLocalRolePermission(
          roleId: role.roleId,
          permission: 'platform.records.$operation',
          effect: LocalPermissionEffect.allow,
        );
      }
      final fieldPermissions = LocalRecordFieldPermissionsRepository(
        transactions: transactions,
        identity: ownerIdentity,
        schema: ownerSchema,
      );
      for (final field in ['status', 'details']) {
        for (final operation in ['read', 'update']) {
          await fieldPermissions.setPolicy(
            roleId: role.roleId,
            moduleId: _module,
            docTypeName: 'Order',
            fieldPath: field,
            operation: operation,
            effect: 'ALLOW',
          );
        }
      }
      // No `secret` read grant: the policy default is deny.

      final memberStore = await LocalExtensionStore.open(
        factory: databaseFactoryFfiNoIsolate,
        path: path,
        enforceLocalIdentity: true,
        singleInstance: false,
      );
      addTearDown(() async {
        memberStore.signOutLocalOwner();
        ownerIdentity.signOutLocalOwner();
        await memberStore.close();
        await transactions.close();
        await directory.delete(recursive: true);
      });
      await memberStore.internalAuthenticateLocalUser(
        username: 's054-form-member',
        password: _memberPassword,
      );

      final memberRecord = (await LocalApplicationService(memberStore)
          .getRecord(
            moduleId: _module,
            docTypeName: 'Order',
            recordId: 's054-protected-dependency',
            scope: _scope,
          ))!;
      expect(memberRecord.values, isNot(contains('secret')));
      expect(memberRecord.values, isNot(contains(_protectedSentinel)));

      ExtensionStoreException? deniedWrite;
      try {
        await memberStore.updateRecord(
          moduleId: _module,
          docTypeName: 'Order',
          recordId: memberRecord.recordId,
          scope: _scope,
          expectedRevision: memberRecord.revision,
          values: {'secret': 'forged S054 value'},
        );
      } on ExtensionStoreException catch (error) {
        deniedWrite = error;
      }
      expect(deniedWrite?.code, 'LOCAL_FIELD_PERMISSION_DENIED');
      final deniedText = deniedWrite?.toString() ?? '';
      expect(deniedText, isNot(contains('secret')));
      expect(deniedText, isNot(contains(_protectedSentinel)));
      expect(deniedText, isNot(contains('forged S054 value')));
      final unchanged = (await LocalApplicationService(memberStore).getRecord(
        moduleId: _module,
        docTypeName: 'Order',
        recordId: memberRecord.recordId,
        scope: _scope,
      ))!;
      expect(unchanged.values, memberRecord.values);
      expect(unchanged.revision, memberRecord.revision);
      expect(unchanged.updatedAtUtc, memberRecord.updatedAtUtc);
      return (memberStore, memberRecord);
    });

    await tester.runAsync(() async {
      await tester.pumpWidget(
        MaterialApp(
          home: DynamicRecordFormPage(
            store: memberStore,
            moduleId: _module,
            definition: DocTypeDefinition.fromJson(
              _docType(
                conditions: _conditions(
                  source: 'secret',
                  op: 'eq',
                  value: _protectedSentinel,
                  requireWhenVisible: false,
                ),
              ),
            ),
            scope: _scope,
            record: memberRecord,
            readableFields: memberRecord.readableFields,
            writableFields: memberRecord.writableFields,
            creatableFields: memberRecord.creatableFields,
          ),
        ),
      );
    });
    await _settleAuthorizedForm(tester, denied: true);
    expect(find.text('Private gate'), findsNothing);
    expect(find.text('Details'), findsNothing);
    expect(find.text(_protectedSentinel), findsNothing);
    expect(find.text('Protected-dependent target value'), findsNothing);
    expect(find.textContaining('secret'), findsNothing);
    final visibleControllerValues = tester
        .widgetList<TextFormField>(find.byType(TextFormField))
        .map((field) => field.controller?.text)
        .whereType<String>()
        .toList();
    expect(visibleControllerValues, isNot(contains(_protectedSentinel)));
    expect(
      visibleControllerValues,
      isNot(contains('Protected-dependent target value')),
    );
    expect(tester.takeException(), isNull);
    final firstDeniedPresentation = [
      find.text('Private gate').evaluate().isNotEmpty,
      find.text('Details').evaluate().isNotEmpty,
      find.text('Protected-dependent target value').evaluate().isNotEmpty,
    ];

    final alternateMemberRecord = (await _real(
      tester,
      () => LocalApplicationService(memberStore).getRecord(
        moduleId: _module,
        docTypeName: 'Order',
        recordId: 's054-alternate-protected-dependency',
        scope: _scope,
      ),
    ))!;
    expect(
      alternateMemberRecord.values,
      isNot(contains(_alternateProtectedSentinel)),
    );
    await tester.runAsync(() async {
      await tester.pumpWidget(
        MaterialApp(
          home: DynamicRecordFormPage(
            store: memberStore,
            moduleId: _module,
            definition: DocTypeDefinition.fromJson(
              _docType(
                conditions: _conditions(
                  source: 'secret',
                  op: 'eq',
                  value: _alternateProtectedSentinel,
                  requireWhenVisible: false,
                ),
              ),
            ),
            scope: _scope,
            record: alternateMemberRecord,
            readableFields: alternateMemberRecord.readableFields,
            writableFields: alternateMemberRecord.writableFields,
            creatableFields: alternateMemberRecord.creatableFields,
          ),
        ),
      );
    });
    await _settleAuthorizedForm(tester, denied: true);
    expect(find.text('Private gate'), findsNothing);
    expect(find.text('Details'), findsNothing);
    expect(find.text(_protectedSentinel), findsNothing);
    expect(find.text(_alternateProtectedSentinel), findsNothing);
    expect(find.text('Protected-dependent target value'), findsNothing);
    expect(
      find.text('Alternate protected-dependent target value'),
      findsNothing,
    );
    expect(find.textContaining('secret'), findsNothing);
    expect(
      [
        find.text('Private gate').evaluate().isNotEmpty,
        find.text('Details').evaluate().isNotEmpty,
        find
            .text('Alternate protected-dependent target value')
            .evaluate()
            .isNotEmpty,
      ],
      firstDeniedPresentation,
      reason:
          'Different protected values must yield the same generic form outcome.',
    );
    final alternateControllerValues = tester
        .widgetList<TextFormField>(find.byType(TextFormField))
        .map((field) => field.controller?.text)
        .whereType<String>()
        .toList();
    expect(
      alternateControllerValues,
      isNot(contains(_alternateProtectedSentinel)),
    );
    expect(
      alternateControllerValues,
      isNot(contains('Alternate protected-dependent target value')),
    );
    expect(tester.takeException(), isNull);
  });
}
