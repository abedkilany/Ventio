// S074 per-record form mapping action. Authored source-only; NOT_RUN.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/application_runtime/dynamic_record_form_page.dart';
import 'package:ventio_native_client/src/platform/applications/local_application_service.dart';
import 'package:ventio_native_client/src/records/local_data_mapping_executor.dart';
import 'package:ventio_native_client/src/records/local_record_condition.dart';
import 'package:ventio_native_client/src/records/local_record_models.dart';

const _moduleId = 'com.example.s074_form_action';
const _scope = RecordScope(
  organizationId: 's074-form-org',
  companyId: 's074-form-company',
  branchId: 's074-form-branch',
);
const _owner = 's074-form-owner';
const _password = 'S074-Form-Owner-Password-2026!';

DataMappingDefinition _mapping({String id = 'copy_supplier'}) =>
    DataMappingDefinition.fromJson({
      'id': id,
      'version': 1,
      'rules': [
        {
          'id': 'supplier_name',
          'reference': {
            'record': 'order',
            'moduleId': _moduleId,
            'docType': 'Order',
            'field': 'supplier',
          },
          'source': {
            'record': 'supplier',
            'moduleId': _moduleId,
            'docType': 'Supplier',
            'field': 'displayName',
          },
          'target': {
            'record': 'order',
            'moduleId': _moduleId,
            'docType': 'Order',
            'field': 'supplierName',
          },
          'cardinality': 'one',
          'semantics': 'snapshot',
          'refresh': 'onReferenceSelection',
        },
      ],
    });

final _definition = DocTypeDefinition.fromJson({
  'name': 'Order',
  'moduleId': _moduleId,
  'schemaVersion': 1,
  'kind': 'operational',
  'operations': ['read', 'update'],
  'fields': [
    {
      'name': 'supplier',
      'type': 'reference',
      'required': false,
      'referenceTo': 'Supplier',
      'label': 'Supplier',
      'labelKey': 's074.supplier',
    },
    {
      'name': 'supplierName',
      'type': 'text',
      'required': false,
      'label': 'Supplier name',
      'labelKey': 's074.supplier_name',
    },
    {
      'name': 'note',
      'type': 'text',
      'required': false,
      'label': 'Note',
      'labelKey': 's074.note',
    },
  ],
  'permissions': {'read': 'order.read', 'update': 'order.update'},
  'ui': {
    'listColumns': ['supplierName'],
    'formFields': ['supplier', 'supplierName', 'note'],
    'detailFields': ['supplierName'],
  },
});

class _Applications extends LocalApplicationService {
  _Applications({
    required LocalExtensionStore store,
    required this.target,
    required this.source,
    this.mappings = const [],
  }) : super(store);

  final LocalExtensionRecord target;
  final LocalExtensionRecord source;
  final List<DataMappingDefinition> mappings;
  int selectionCalls = 0;
  final List<Object?> selectionArguments = [];

  @override
  Future<List<DataMappingDefinition>> listActiveLocalDataMappings({
    required String moduleId,
    required String docTypeName,
    required RecordScope scope,
  }) async => List.unmodifiable(mappings);

  @override
  Future<List<LocalExtensionRecord>> listRecords({
    required String moduleId,
    required String docTypeName,
    required RecordScope scope,
    String search = '',
    String? filterField,
    String filterContains = '',
    String? sortField,
    bool ascending = true,
    int offset = 0,
    int limit = 200,
    Set<String>? readableFields,
    LocalRecordCondition? condition,
  }) async => [source];

  @override
  Future<LocalExtensionRecord?> getRecord({
    required String moduleId,
    required String docTypeName,
    required String recordId,
    required RecordScope scope,
  }) async => target;

  @override
  Future<LocalDataMappingExecutionResult> selectLocalDataMappingReference({
    required String moduleId,
    required String docTypeName,
    required String mappingId,
    required int mappingVersion,
    required String targetRecordId,
    required RecordScope scope,
    required int expectedTargetRevision,
    required int expectedSourceRevision,
    required String selectedReferenceRecordId,
  }) async {
    selectionCalls++;
    selectionArguments.addAll([
      moduleId,
      docTypeName,
      mappingId,
      mappingVersion,
      targetRecordId,
      scope,
      expectedTargetRevision,
      expectedSourceRevision,
      selectedReferenceRecordId,
    ]);
    return LocalDataMappingExecutionResult(
      mappingId: mappingId,
      targetModuleId: moduleId,
      targetDocTypeName: docTypeName,
      targetRecordId: targetRecordId,
      targetRevision: expectedTargetRevision + 1,
      referenceRecordId: selectedReferenceRecordId,
      copiedFieldNames: const ['supplierName'],
      trigger: LocalDataMappingRefreshTrigger.referenceSelection,
    );
  }
}

LocalExtensionRecord _record({
  required Object session,
  required String id,
  required String docType,
  required Map<String, dynamic> values,
  required int revision,
}) => LocalExtensionRecord(
  recordId: id,
  moduleId: _moduleId,
  docTypeName: docType,
  scope: _scope,
  schemaVersion: 1,
  revision: revision,
  values: values,
  updatedAtUtc: DateTime.utc(2026, 12, 5),
  localFormPermissionSession: session,
  localFormPermissions: LocalRecordFieldPermissions(
    readableFields: const {'supplier', 'supplierName', 'note'},
    writableFields: const {'supplier', 'supplierName', 'note'},
    creatableFields: const {},
  ),
);

Widget _host(
  LocalExtensionStore store,
  _Applications applications,
  LocalExtensionRecord target,
) =>
    MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => Center(
            child: ElevatedButton(
              onPressed: () => Navigator.of(context).push<bool>(
                MaterialPageRoute(
                  builder: (_) => DynamicRecordFormPage(
                    store: store,
                    applicationService: applications,
                    moduleId: _moduleId,
                    definition: _definition,
                    scope: _scope,
                    record: target,
                  ),
                ),
              ),
              child: const Text('Open form'),
            ),
          ),
        ),
      ),
    );

void main() {
  late Directory directory;
  late LocalExtensionStore store;
  late LocalExtensionRecord target;
  late LocalExtensionRecord source;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('s074_form_action_');
    store = await LocalExtensionStore.open(
      factory: databaseFactoryFfiNoIsolate,
      path: '${directory.path}${Platform.pathSeparator}workspace.sqlite3',
      enforceLocalIdentity: true,
    );
    await store.createLocalWorkspace(
      workspaceName: 'S074 form action workspace',
      ownerDisplayName: 'S074 Form Owner',
      username: _owner,
      password: _password,
    );
    await store.authenticateLocalOwner(username: _owner, password: _password);
    final session = store.authenticatedLocalSession!;
    target = _record(
      session: session,
      id: 'order-1',
      docType: 'Order',
      values: const {'supplier': null, 'supplierName': null, 'note': null},
      revision: 4,
    );
    source = _record(
      session: session,
      id: 'supplier-1',
      docType: 'Supplier',
      values: const {'displayName': 'Northwind'},
      revision: 9,
    );
  });

  tearDown(() async {
    await store.close();
    await directory.delete(recursive: true);
  });

  testWidgets('S074-FORM01 applies one active mapping only after explicit selection', (
    tester,
  ) async {
    final applications = _Applications(
      store: store,
      target: target,
      source: source,
      mappings: [_mapping()],
    );
    await tester.pumpWidget(_host(store, applications, target));
    await tester.tap(find.text('Open form'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('s074-apply-mapping-supplier')), findsNothing);
    expect(applications.selectionCalls, 0);

    await tester.tap(find.byType(DropdownButtonFormField<String?>).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Northwind').last);
    await tester.pumpAndSettle();
    final action = find.byKey(const ValueKey('s074-apply-mapping-supplier'));
    expect(action, findsOneWidget);
    await tester.tap(action);
    await tester.pumpAndSettle();

    expect(applications.selectionCalls, 1);
    expect(applications.selectionArguments, [
      _moduleId,
      'Order',
      'copy_supplier',
      1,
      'order-1',
      _scope,
      4,
      9,
      'supplier-1',
    ]);
    expect(find.byType(DynamicRecordFormPage), findsNothing);
  });

  testWidgets('S074-FORM02 preview forms never expose mapping actions', (
    tester,
  ) async {
    final applications = _Applications(
      store: store,
      target: target,
      source: source,
      mappings: [_mapping()],
    );
    await tester.pumpWidget(
      MaterialApp(
        home: DynamicRecordFormPage(
          store: store,
          applicationService: applications,
          moduleId: _moduleId,
          definition: _definition,
          scope: _scope,
          record: target,
          previewOnly: true,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('s074-apply-mapping-supplier')), findsNothing);
    expect(applications.selectionCalls, 0);
  });

  testWidgets('S074-FORM03 unrelated unsaved edits disable a mapping action', (
    tester,
  ) async {
    final applications = _Applications(
      store: store,
      target: target,
      source: source,
      mappings: [_mapping()],
    );
    await tester.pumpWidget(_host(store, applications, target));
    await tester.tap(find.text('Open form'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButtonFormField<String?>).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Northwind').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, 'Note'), 'unsaved');
    await tester.pumpAndSettle();

    final action = find.byKey(const ValueKey('s074-apply-mapping-supplier'));
    expect(action, findsOneWidget);
    expect(tester.widget<TextButton>(action).onPressed, isNull);
    expect(applications.selectionCalls, 0);
  });

  testWidgets('S074-FORM04 ambiguous active mappings fail closed', (
    tester,
  ) async {
    final applications = _Applications(
      store: store,
      target: target,
      source: source,
      mappings: [_mapping(), _mapping(id: 'copy_supplier_alt')],
    );
    await tester.pumpWidget(_host(store, applications, target));
    await tester.tap(find.text('Open form'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButtonFormField<String?>).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Northwind').last);
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('s074-apply-mapping-supplier')), findsNothing);
    expect(applications.selectionCalls, 0);
  });
}
