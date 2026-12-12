// S074 per-record form mapping action. Authored source-only; NOT_RUN.
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/application_runtime/dynamic_record_form_page.dart';
import 'package:ventio_native_client/src/platform/applications/local_application_service.dart';
import 'package:ventio_native_client/src/records/local_data_mapping_executor.dart';

const _moduleId = 'com.example.s074_form_action';
const _scope = RecordScope(
  organizationId: 's074-form-org',
  companyId: 's074-form-company',
  branchId: 's074-form-branch',
);
const _owner = 's074-form-owner';
const _password = 'S074-Form-Owner-Password-2026!';

DataMappingDefinition _mapping({
  String id = 'copy_supplier',
  DataMappingSemantics semantics = DataMappingSemantics.snapshot,
  DataMappingRefresh refresh = DataMappingRefresh.onReferenceSelection,
}) => DataMappingDefinition.fromJson({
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
      'semantics': semantics.wireName,
      'refresh': refresh.wireName,
    },
  ],
});

final _definition = DocTypeDefinition.fromJson({
  'name': 'Order',
  'label': 'Order',
  'labelKey': 's074.form.order',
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
      'labelKey': 's074.form.supplier',
    },
    {
      'name': 'supplierName',
      'type': 'text',
      'required': false,
      'label': 'Supplier name',
      'labelKey': 's074.form.supplier_name',
    },
    {
      'name': 'note',
      'type': 'text',
      'required': false,
      'label': 'Note',
      'labelKey': 's074.form.note',
    },
  ],
  'permissions': {'read': 'order.read', 'update': 'order.update'},
  'ui': {
    'listColumns': ['supplierName'],
    'formFields': ['supplier', 'supplierName', 'note'],
    'detailFields': ['supplierName'],
  },
});

Map<String, Object?> _supplierDefinition() => {
  'name': 'Supplier',
  'label': 'Supplier',
  'labelKey': 's074.form.supplier_doctype',
  'moduleId': _moduleId,
  'schemaVersion': 1,
  'kind': 'operational',
  'operations': ['read', 'create', 'update', 'delete'],
  'fields': [
    {
      'name': 'displayName',
      'type': 'text',
      'required': false,
      'maxLength': 80,
      'label': 'Display name',
      'labelKey': 's074.form.supplier.display_name',
    },
  ],
  'permissions': {
    'read': 'extension.com_example_s074_form_action.supplier.read',
    'create': 'extension.com_example_s074_form_action.supplier.create',
    'update': 'extension.com_example_s074_form_action.supplier.update',
    'delete': 'extension.com_example_s074_form_action.supplier.delete',
  },
  'ui': {
    'listColumns': ['displayName'],
    'formFields': ['displayName'],
    'detailFields': ['displayName'],
    'titleField': 'displayName',
  },
};

Map<String, Object?> _orderDefinition() => {
  'name': 'Order',
  'label': 'Order',
  'labelKey': 's074.form.order',
  'moduleId': _moduleId,
  'schemaVersion': 1,
  'kind': 'operational',
  'operations': ['read', 'create', 'update', 'delete'],
  'fields': [
    {
      'name': 'supplier',
      'type': 'reference',
      'required': false,
      'referenceTo': 'Supplier',
      'label': 'Supplier',
      'labelKey': 's074.form.supplier',
    },
    {
      'name': 'supplierName',
      'type': 'text',
      'required': false,
      'maxLength': 80,
      'label': 'Supplier name',
      'labelKey': 's074.form.supplier_name',
    },
    {
      'name': 'note',
      'type': 'text',
      'required': false,
      'maxLength': 80,
      'label': 'Note',
      'labelKey': 's074.form.note',
    },
  ],
  'permissions': {
    'read': 'extension.com_example_s074_form_action.order.read',
    'create': 'extension.com_example_s074_form_action.order.create',
    'update': 'extension.com_example_s074_form_action.order.update',
    'delete': 'extension.com_example_s074_form_action.order.delete',
  },
  'ui': {
    'listColumns': ['supplierName'],
    'formFields': ['supplier', 'supplierName', 'note'],
    'detailFields': ['supplierName'],
  },
};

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
  LocalExtensionRecord? currentTargetOverride;
  int selectionCalls = 0;
  final List<Object?> selectionArguments = [];
  int refreshCalls = 0;
  final List<Object?> refreshArguments = [];
  Object? refreshError;
  bool denySourceRead = false;
  int sourceReads = 0;

  @override
  Future<List<DataMappingDefinition>> listActiveLocalDataMappings({
    required String moduleId,
    required String docTypeName,
    required RecordScope scope,
  }) async => List.unmodifiable(mappings);

  @override
  Future<LocalExtensionRecord?> getRecord({
    required String moduleId,
    required String docTypeName,
    required String recordId,
    required RecordScope scope,
  }) async {
    if (moduleId == source.moduleId &&
        docTypeName == source.docTypeName &&
        recordId == source.recordId) {
      sourceReads++;
      if (denySourceRead) return null;
      return super.getRecord(
        moduleId: moduleId,
        docTypeName: docTypeName,
        recordId: recordId,
        scope: scope,
      );
    }
    if (moduleId == target.moduleId &&
        docTypeName == target.docTypeName &&
        recordId == target.recordId) {
      return currentTargetOverride ?? target;
    }
    return null;
  }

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

  @override
  Future<LocalDataMappingExecutionResult> refreshLocalDataMapping({
    required String moduleId,
    required String docTypeName,
    required String mappingId,
    required int mappingVersion,
    required String targetRecordId,
    required RecordScope scope,
    required int expectedTargetRevision,
    required int expectedSourceRevision,
    String? selectedReferenceRecordId,
  }) async {
    refreshCalls++;
    refreshArguments.addAll([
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
    if (refreshError case final error?) throw error;
    return LocalDataMappingExecutionResult(
      mappingId: mappingId,
      targetModuleId: moduleId,
      targetDocTypeName: docTypeName,
      targetRecordId: targetRecordId,
      targetRevision: expectedTargetRevision + 1,
      referenceRecordId: selectedReferenceRecordId!,
      copiedFieldNames: const ['supplierName'],
      trigger: LocalDataMappingRefreshTrigger.manualRefresh,
    );
  }
}

LocalExtensionRecord _record({
  required Object session,
  required String id,
  required String docType,
  required Map<String, dynamic> values,
  required int revision,
  Set<String> readableFields = const {'supplier', 'supplierName', 'note'},
  Set<String> writableFields = const {'supplier', 'supplierName', 'note'},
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
    readableFields: readableFields,
    writableFields: writableFields,
    creatableFields: const {},
  ),
);

Widget _host(
  LocalExtensionStore store,
  _Applications applications,
  LocalExtensionRecord target,
) => MaterialApp(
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
    await store.createExtension(
      moduleId: _moduleId,
      displayName: 'S074 Mapping Fixture',
      description: 'Authorized local reference picker fixture.',
    );
    await store.saveDocType(_supplierDefinition());
    await store.saveDocType(_orderDefinition());
    await store.activate(_moduleId);
    target = _record(
      session: session,
      id: 'order-1',
      docType: 'Order',
      values: const {'supplier': null, 'supplierName': null, 'note': null},
      revision: 4,
    );
    source = await store.createRecord(
      moduleId: _moduleId,
      docTypeName: 'Supplier',
      scope: _scope,
      recordId: 'supplier-1',
      values: const {'displayName': 'Northwind'},
    );
  });

  tearDown(() async {
    await store.close();
    await directory.delete(recursive: true);
  });

  testWidgets(
    'S074-FORM01 applies one active mapping only after explicit selection',
    (tester) async {
      final applications = _Applications(
        store: store,
        target: target,
        source: source,
        mappings: [_mapping()],
      );
      await tester.pumpWidget(_host(store, applications, target));
      await tester.tap(find.text('Open form'));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('s074-apply-mapping-supplier')),
        findsNothing,
      );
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
        source.revision,
        'supplier-1',
      ]);
      expect(find.byType(DynamicRecordFormPage), findsNothing);
    },
  );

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
    expect(
      find.byKey(const ValueKey('s074-apply-mapping-supplier')),
      findsNothing,
    );
    expect(applications.selectionCalls, 0);
  });

  testWidgets(
    'S074-REG01 existing reference has one hidden placeholder while loading',
    (tester) async {
      target = _record(
        session: store.authenticatedLocalSession!,
        id: 'order-1',
        docType: 'Order',
        values: {
          'supplier': source.recordId,
          'supplierName': null,
          'note': null,
        },
        revision: 4,
      );
      final pending = Completer<List<LocalExtensionRecord>>();
      final applications = _Applications(
        store: store,
        target: target,
        source: source,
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
            referenceLoader: (_) => pending.future,
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      final dropdown = find.byType(DropdownButton<String?>);
      expect(dropdown, findsOneWidget);
      final loading = tester.widget<DropdownButton<String?>>(dropdown);
      expect(loading.value, source.recordId);
      expect(
        loading.items!.where((item) => item.value == source.recordId),
        hasLength(1),
      );
      expect(loading.onChanged, isNull);
      expect(find.text(source.recordId), findsNothing);

      pending.complete([source]);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final loaded = tester.widget<DropdownButton<String?>>(dropdown);
      expect(loaded.value, source.recordId);
      expect(
        loaded.items!.where((item) => item.value == source.recordId),
        hasLength(1),
      );
      expect(find.text('Northwind'), findsOneWidget);
      expect(applications.selectionCalls, 0);
    },
  );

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
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Note'),
      'unsaved',
    );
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
      mappings: [
        _mapping(),
        _mapping(id: 'copy_supplier_alt'),
      ],
    );
    await tester.pumpWidget(_host(store, applications, target));
    await tester.tap(find.text('Open form'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButtonFormField<String?>).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Northwind').last);
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('s074-apply-mapping-supplier')),
      findsNothing,
    );
    expect(applications.selectionCalls, 0);
  });

  testWidgets(
    'S074-FORM05 manual live mapping refresh is explicit and uses current scoped revisions',
    (tester) async {
      target = _record(
        session: store.authenticatedLocalSession!,
        id: 'order-1',
        docType: 'Order',
        values: const {
          'supplier': 'supplier-1',
          'supplierName': 'Old name',
          'note': null,
        },
        revision: 4,
      );
      final applications = _Applications(
        store: store,
        target: target,
        source: source,
        mappings: [
          _mapping(
            semantics: DataMappingSemantics.live,
            refresh: DataMappingRefresh.manual,
          ),
        ],
      );
      await tester.pumpWidget(_host(store, applications, target));
      await tester.tap(find.text('Open form'));
      await tester.pumpAndSettle();
      final action = find.byKey(
        const ValueKey('s074-refresh-mapping-supplier'),
      );
      expect(action, findsOneWidget);
      expect(applications.refreshCalls, 0);
      final readsBeforeRefresh = applications.sourceReads;
      await tester.tap(action);
      await tester.pumpAndSettle();

      expect(applications.sourceReads, readsBeforeRefresh + 1);
      expect(applications.refreshCalls, 1);
      expect(applications.refreshArguments, [
        _moduleId,
        'Order',
        'copy_supplier',
        1,
        'order-1',
        _scope,
        4,
        source.revision,
        'supplier-1',
      ]);
      expect(find.byType(DynamicRecordFormPage), findsNothing);
    },
  );

  testWidgets(
    'S074-FORM06 snapshot and source-change policies never show manual refresh',
    (tester) async {
      target = _record(
        session: store.authenticatedLocalSession!,
        id: 'order-1',
        docType: 'Order',
        values: const {
          'supplier': 'supplier-1',
          'supplierName': null,
          'note': null,
        },
        revision: 4,
      );
      final policies = [
        _mapping(),
        _mapping(
          semantics: DataMappingSemantics.live,
          refresh: DataMappingRefresh.onSourceChange,
        ),
      ];
      for (final mapping in policies) {
        final applications = _Applications(
          store: store,
          target: target,
          source: source,
          mappings: [mapping],
        );
        await tester.pumpWidget(_host(store, applications, target));
        await tester.tap(find.text('Open form'));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('s074-refresh-mapping-supplier')),
          findsNothing,
        );
        expect(applications.refreshCalls, 0);
        await tester.pumpWidget(const SizedBox.shrink());
      }
    },
  );

  testWidgets('S074-FORM07 unrelated unsaved edits disable manual refresh', (
    tester,
  ) async {
    target = _record(
      session: store.authenticatedLocalSession!,
      id: 'order-1',
      docType: 'Order',
      values: const {
        'supplier': 'supplier-1',
        'supplierName': null,
        'note': null,
      },
      revision: 4,
    );
    final applications = _Applications(
      store: store,
      target: target,
      source: source,
      mappings: [
        _mapping(
          semantics: DataMappingSemantics.live,
          refresh: DataMappingRefresh.manual,
        ),
      ],
    );
    await tester.pumpWidget(_host(store, applications, target));
    await tester.tap(find.text('Open form'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Note'),
      'unsaved',
    );
    await tester.pumpAndSettle();

    final action = find.byKey(const ValueKey('s074-refresh-mapping-supplier'));
    expect(action, findsOneWidget);
    expect(tester.widget<TextButton>(action).onPressed, isNull);
    expect(applications.refreshCalls, 0);
  });

  testWidgets(
    'S074-FORM08 stale or revoked manual refresh fails closed in the form',
    (tester) async {
      target = _record(
        session: store.authenticatedLocalSession!,
        id: 'order-1',
        docType: 'Order',
        values: const {
          'supplier': 'supplier-1',
          'supplierName': null,
          'note': null,
        },
        revision: 4,
      );
      final applications = _Applications(
        store: store,
        target: target,
        source: source,
        mappings: [
          _mapping(
            semantics: DataMappingSemantics.live,
            refresh: DataMappingRefresh.manual,
          ),
        ],
      );
      applications.currentTargetOverride = _record(
        session: store.authenticatedLocalSession!,
        id: 'order-1',
        docType: 'Order',
        values: const {
          'supplier': 'supplier-1',
          'supplierName': null,
          'note': null,
        },
        revision: 5,
      );
      await tester.pumpWidget(_host(store, applications, target));
      await tester.tap(find.text('Open form'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('s074-refresh-mapping-supplier')),
      );
      await tester.pumpAndSettle();

      expect(applications.refreshCalls, 0);
      expect(find.byType(DynamicRecordFormPage), findsOneWidget);
      expect(
        find.text('No active data mapping is available for this record.'),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox.shrink());

      final deniedSourceApplications = _Applications(
        store: store,
        target: target,
        source: source,
        mappings: [
          _mapping(
            semantics: DataMappingSemantics.live,
            refresh: DataMappingRefresh.manual,
          ),
        ],
      );
      await tester.pumpWidget(_host(store, deniedSourceApplications, target));
      await tester.tap(find.text('Open form'));
      await tester.pumpAndSettle();
      final refreshAction = find.byKey(
        const ValueKey('s074-refresh-mapping-supplier'),
      );
      expect(refreshAction, findsOneWidget);
      final readsBeforeDenial = deniedSourceApplications.sourceReads;
      // Simulate access being withdrawn after the authorized option list
      // was loaded, but before the fresh source lookup at action time.
      deniedSourceApplications.denySourceRead = true;
      await tester.tap(refreshAction);
      await tester.pumpAndSettle();
      expect(deniedSourceApplications.sourceReads, readsBeforeDenial + 1);
      expect(deniedSourceApplications.refreshCalls, 0);
      expect(find.byType(DynamicRecordFormPage), findsOneWidget);
      expect(
        find.text('No active data mapping is available for this record.'),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox.shrink());

      final staleApplications =
          _Applications(
              store: store,
              target: target,
              source: source,
              mappings: [
                _mapping(
                  semantics: DataMappingSemantics.live,
                  refresh: DataMappingRefresh.manual,
                ),
              ],
            )
            ..refreshError = const LocalDataMappingException(
              'DATA_MAPPING_STALE_SOURCE',
              'The current source revision is unavailable.',
            );
      await tester.pumpWidget(_host(store, staleApplications, target));
      await tester.tap(find.text('Open form'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('s074-refresh-mapping-supplier')),
      );
      await tester.pumpAndSettle();
      expect(staleApplications.refreshCalls, 1);
      expect(find.byType(DynamicRecordFormPage), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());

      final revokedApplications =
          _Applications(
              store: store,
              target: target,
              source: source,
              mappings: [
                _mapping(
                  semantics: DataMappingSemantics.live,
                  refresh: DataMappingRefresh.manual,
                ),
              ],
            )
            ..refreshError = const ExtensionStoreException(
              'LOCAL_PERMISSION_DENIED',
              'Current record access was revoked.',
            );
      await tester.pumpWidget(_host(store, revokedApplications, target));
      await tester.tap(find.text('Open form'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('s074-refresh-mapping-supplier')),
      );
      await tester.pumpAndSettle();
      expect(find.byType(DynamicRecordFormPage), findsNothing);
    },
  );
}
