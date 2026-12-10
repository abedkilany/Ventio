// S074 Native repository/store integration coverage with synthetic packages.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/records/local_data_mapping_executor.dart';
import 'package:crypto/crypto.dart';
import 'package:ventio_native_client/src/records/local_data_mapping_reference_binding_repository.dart';
import 'package:ventio_native_client/src/platform/audit/local_audit_trail_service.dart';
import 'package:ventio_native_client/src/platform/records/local_record_revision_history_service.dart';

const _moduleId = 'com.example.s074_mapping_runtime';
const _customerModuleId = 'com.example.s074_mapping_customers';
const _quoteModuleId = 'com.example.s074_mapping_quotes';
const _scope = RecordScope(
  organizationId: 's074-runtime-org',
  companyId: 's074-runtime-company',
  branchId: 's074-runtime-branch',
);
const _customerId = '4d9a0740-0001-4000-8000-000000000001';
const _invoiceId = '4d9a0740-0002-4000-8000-000000000002';

Map<String, dynamic> _docType({
  required String name,
  required List<Map<String, dynamic>> fields,
  String moduleId = _moduleId,
}) => {
  'name': name,
  'moduleId': moduleId,
  'schemaVersion': 1,
  'kind': 'operational',
  'operations': ['read', 'create', 'update', 'delete'],
  'fields': fields,
  'permissions': {
    'read': 'extension.${moduleId.replaceAll('.', '_')}.$name.read',
    'create': 'extension.${moduleId.replaceAll('.', '_')}.$name.create',
    'update': 'extension.${moduleId.replaceAll('.', '_')}.$name.update',
    'delete': 'extension.${moduleId.replaceAll('.', '_')}.$name.delete',
  },
  'ui': {
    'listColumns': [fields.first['name']],
    'formFields': fields.map((field) => field['name']).toList(),
    'detailFields': fields.map((field) => field['name']).toList(),
  },
  'label': name,
  'labelKey':
      'extension.${moduleId.replaceAll('.', '_')}.${name.toLowerCase()}.title',
};

Map<String, dynamic> _textField(
  String name, {
  bool readOnly = false,
  String moduleId = _moduleId,
}) => {
  'name': name,
  'type': 'text',
  'required': false,
  'readOnly': readOnly,
  'maxLength': 120,
  'label': name,
  'labelKey':
      'extension.${moduleId.replaceAll('.', '_')}.field.${name.toLowerCase()}',
};

Map<String, dynamic> _referenceFieldTo(
  String name,
  String relatedDocType,
  String relatedModuleId, {
  String ownerModuleId = _moduleId,
}) => {
  'name': name,
  'type': 'reference',
  'referenceTo': relatedDocType,
  'referenceModuleId': relatedModuleId,
  'required': false,
  'label': name,
  'labelKey':
      'extension.${ownerModuleId.replaceAll('.', '_')}.field.${name.toLowerCase()}',
};

Map<String, dynamic> _referenceField() =>
    _referenceFieldTo('customer', 'Customer', _customerModuleId);

DataMappingDefinition _snapshotMapping() => DataMappingDefinition.fromJson({
  'id': 'customer_snapshot',
  'version': 1,
  'rules': [
    {
      'id': 'copy_display_name',
      'reference': {
        'record': 'invoice',
        'moduleId': _moduleId,
        'docType': 'Invoice',
        'field': 'customer',
      },
      'source': {
        'record': 'customer',
        'moduleId': _customerModuleId,
        'docType': 'Customer',
        'field': 'displayName',
      },
      'target': {
        'record': 'invoice',
        'moduleId': _moduleId,
        'docType': 'Invoice',
        'field': 'customerName',
      },
      'cardinality': 'one',
      'semantics': 'snapshot',
      'refresh': 'onReferenceSelection',
    },
  ],
});

DataMappingDefinition _manualMapping() => DataMappingDefinition.fromJson({
  'id': 'customer_manual_refresh',
  'version': 1,
  'rules': [
    {
      'id': 'copy_display_name',
      'reference': {
        'record': 'invoice',
        'moduleId': _moduleId,
        'docType': 'Invoice',
        'field': 'customer',
      },
      'source': {
        'record': 'customer',
        'moduleId': _customerModuleId,
        'docType': 'Customer',
        'field': 'displayName',
      },
      'target': {
        'record': 'invoice',
        'moduleId': _moduleId,
        'docType': 'Invoice',
        'field': 'customerName',
      },
      'cardinality': 'one',
      'semantics': 'live',
      'refresh': 'manual',
    },
  ],
});

DataMappingDefinition _sourceChangeMapping() => DataMappingDefinition.fromJson({
  'id': 'customer_live_source_change',
  'version': 1,
  'rules': [
    {
      'id': 'copy_display_name',
      'reference': {
        'record': 'invoice',
        'moduleId': _moduleId,
        'docType': 'Invoice',
        'field': 'customer',
      },
      'source': {
        'record': 'customer',
        'moduleId': _customerModuleId,
        'docType': 'Customer',
        'field': 'displayName',
      },
      'target': {
        'record': 'invoice',
        'moduleId': _moduleId,
        'docType': 'Invoice',
        'field': 'customerName',
      },
      'cardinality': 'one',
      'semantics': 'live',
      'refresh': 'onSourceChange',
    },
  ],
});

DataMappingDefinition _invoiceToQuoteMapping() =>
    DataMappingDefinition.fromJson({
      'id': 'invoice_live_source_change',
      'version': 1,
      'rules': [
        {
          'id': 'copy_invoice_customer_name',
          'reference': {
            'record': 'quote',
            'moduleId': _quoteModuleId,
            'docType': 'Quote',
            'field': 'invoice',
          },
          'source': {
            'record': 'invoice_source',
            'moduleId': _moduleId,
            'docType': 'Invoice',
            'field': 'customerName',
          },
          'target': {
            'record': 'quote',
            'moduleId': _quoteModuleId,
            'docType': 'Quote',
            'field': 'invoiceCustomerName',
          },
          'cardinality': 'one',
          'semantics': 'live',
          'refresh': 'onSourceChange',
        },
      ],
    });

Future<void> _installAndActivate(
  LocalExtensionStore store,
  String moduleId,
  List<String> entryPoints,
) async {
  final exported = await store.exportLocalPackage(moduleId);
  final payload = Map<String, dynamic>.from(exported)..remove('packageSha256');
  final manifest = Map<String, dynamic>.from(payload['manifest'] as Map)
    ..['entryPoints'] = entryPoints;
  payload['manifest'] = manifest;
  final package = {
    ...payload,
    'packageSha256': sha256
        .convert(utf8.encode(canonicalJson(payload)))
        .toString(),
  };
  await store.remove(moduleId);
  await store.installLocalPackage(package);
  await store.activate(moduleId);
}

void main() {
  late Directory directory;
  late LocalExtensionStore store;
  setUpAll(sqfliteFfiInit);

  Future<void> openStore({bool readOnlyTarget = false}) async {
    store = await LocalExtensionStore.open(
      factory: databaseFactoryFfi,
      path: '${directory.path}${Platform.pathSeparator}workspace.sqlite3',
      clock: () => DateTime.utc(2026, 12, 5),
    );
    await store.createLocalWorkspace(
      workspaceName: 'S074 mapping integration',
      ownerDisplayName: 'S074 Owner',
      username: 's074_mapping_owner',
      password: 'S074-local-mapping-owner-password',
    );
    await store.authenticateLocalOwner(
      username: 's074_mapping_owner',
      password: 'S074-local-mapping-owner-password',
    );
    await store.createExtension(
      moduleId: _customerModuleId,
      displayName: 'S074 customers',
      description: 'Synthetic local mapping source fixture.',
    );
    await store.saveDocType(
      _docType(
        name: 'Customer',
        moduleId: _customerModuleId,
        fields: [_textField('displayName', moduleId: _customerModuleId)],
      ),
    );
    await _installAndActivate(store, _customerModuleId, const ['Customer']);
    await store.createExtension(
      moduleId: _moduleId,
      displayName: 'S074 invoices',
      description: 'Synthetic local mapping target fixture.',
      dependencies: {_customerModuleId: '0.1.0'},
    );
    await store.saveDocType(
      _docType(
        name: 'Invoice',
        fields: [
          _referenceField(),
          _textField('customerName', readOnly: readOnlyTarget),
        ],
      ),
    );
    await _installAndActivate(store, _moduleId, const ['Invoice']);
    await store.createExtension(
      moduleId: _quoteModuleId,
      displayName: 'S074 quotes',
      description: 'Synthetic local mapping chained target fixture.',
      dependencies: {_moduleId: '0.1.0'},
    );
    await store.saveDocType(
      _docType(
        name: 'Quote',
        fields: [
          _referenceFieldTo(
            'invoice',
            'Invoice',
            _moduleId,
            ownerModuleId: _quoteModuleId,
          ),
          _textField('invoiceCustomerName', moduleId: _quoteModuleId),
        ],
        moduleId: _quoteModuleId,
      ),
    );
    await _installAndActivate(store, _quoteModuleId, const ['Quote']);
    await store.createRecord(
      moduleId: _customerModuleId,
      docTypeName: 'Customer',
      scope: _scope,
      recordId: _customerId,
      values: const {'displayName': 'Northwind'},
    );
    await store.createRecord(
      moduleId: _moduleId,
      docTypeName: 'Invoice',
      scope: _scope,
      recordId: _invoiceId,
      values: const {},
    );
  }

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('ventio_s074_mapping_');
  });

  tearDown(() async {
    await store.close();
    await directory.delete(recursive: true);
  });

  test(
    'S074-NATIVE10 reference selection commits reference and copied values as one update',
    () async {
      await openStore();
      await store.activateLocalDataMapping(
        mapping: _snapshotMapping(),
        scope: _scope,
      );
      final result = await store.selectLocalDataMappingReference(
        moduleId: _moduleId,
        docTypeName: 'Invoice',
        mappingId: 'customer_snapshot',
        mappingVersion: 1,
        targetRecordId: _invoiceId,
        scope: _scope,
        expectedTargetRevision: 1,
        expectedSourceRevision: 1,
        selectedReferenceRecordId: _customerId,
      );
      final invoice = await store.getRecord(
        moduleId: _moduleId,
        docTypeName: 'Invoice',
        recordId: _invoiceId,
        scope: _scope,
      );
      expect(result.targetRevision, 2);
      expect(result.referenceRecordId, _customerId);
      expect(invoice?.revision, 2);
      expect(invoice?.values, {
        'customer': _customerId,
        'customerName': 'Northwind',
      });
      expect(
        (await LocalRecordRevisionHistoryService(store).readHistory(
          moduleId: _moduleId,
          docTypeName: 'Invoice',
          recordId: _invoiceId,
        )).map((item) => item.reason),
        ['record.update', 'record.create'],
      );
      expect(
        (await LocalAuditTrailService(store).readRecent(limit: 100))
            .where((event) => event.targetId == _invoiceId)
            .map((event) => event.action),
        ['record.update', 'record.create'],
      );
    },
  );

  test(
    'S074-NATIVE11 manual refresh copies current source values without changing the reference',
    () async {
      await openStore();
      await store.activateLocalDataMapping(
        mapping: _manualMapping(),
        scope: _scope,
      );
      await store.updateRecord(
        moduleId: _moduleId,
        docTypeName: 'Invoice',
        recordId: _invoiceId,
        scope: _scope,
        expectedRevision: 1,
        values: const {'customer': _customerId},
      );
      await store.updateRecord(
        moduleId: _customerModuleId,
        docTypeName: 'Customer',
        recordId: _customerId,
        scope: _scope,
        expectedRevision: 1,
        values: const {'displayName': 'Northwind Trading'},
      );
      final result = await store.refreshLocalDataMapping(
        moduleId: _moduleId,
        docTypeName: 'Invoice',
        mappingId: 'customer_manual_refresh',
        mappingVersion: 1,
        targetRecordId: _invoiceId,
        scope: _scope,
        expectedTargetRevision: 2,
        expectedSourceRevision: 2,
        selectedReferenceRecordId: _customerId,
      );
      final invoice = await store.getRecord(
        moduleId: _moduleId,
        docTypeName: 'Invoice',
        recordId: _invoiceId,
        scope: _scope,
      );
      expect(result.targetRevision, 3);
      expect(invoice?.values, {
        'customer': _customerId,
        'customerName': 'Northwind Trading',
      });
    },
  );

  test(
    'S074-NATIVE12 stale target revision leaves all target fields unchanged',
    () async {
      await openStore();
      await store.activateLocalDataMapping(
        mapping: _snapshotMapping(),
        scope: _scope,
      );
      await store.updateRecord(
        moduleId: _moduleId,
        docTypeName: 'Invoice',
        recordId: _invoiceId,
        scope: _scope,
        expectedRevision: 1,
        values: const {'customerName': 'Concurrent edit'},
      );
      await expectLater(
        store.selectLocalDataMappingReference(
          moduleId: _moduleId,
          docTypeName: 'Invoice',
          mappingId: 'customer_snapshot',
          mappingVersion: 1,
          targetRecordId: _invoiceId,
          scope: _scope,
          expectedTargetRevision: 1,
          expectedSourceRevision: 1,
          selectedReferenceRecordId: _customerId,
        ),
        throwsA(isA<LocalDataMappingException>()),
      );
      final invoice = await store.getRecord(
        moduleId: _moduleId,
        docTypeName: 'Invoice',
        recordId: _invoiceId,
        scope: _scope,
      );
      expect(invoice?.values, {'customerName': 'Concurrent edit'});
      expect(invoice?.revision, 2);
    },
  );

  test(
    'S074-NATIVE13 a mismatched selected reference is rejected before mutation',
    () async {
      await openStore();
      await store.activateLocalDataMapping(
        mapping: _manualMapping(),
        scope: _scope,
      );
      await expectLater(
        store.refreshLocalDataMapping(
          moduleId: _moduleId,
          docTypeName: 'Invoice',
          mappingId: 'customer_manual_refresh',
          mappingVersion: 1,
          targetRecordId: _invoiceId,
          scope: _scope,
          expectedTargetRevision: 1,
          expectedSourceRevision: 1,
          selectedReferenceRecordId: _customerId,
        ),
        throwsA(isA<LocalDataMappingException>()),
      );
      final invoice = await store.getRecord(
        moduleId: _moduleId,
        docTypeName: 'Invoice',
        recordId: _invoiceId,
        scope: _scope,
      );
      expect(invoice?.values, isEmpty);
      expect(invoice?.revision, 1);
    },
  );

  test(
    'S074-NATIVE14 a source outside the exact scope is inaccessible',
    () async {
      await openStore();
      await store.activateLocalDataMapping(
        mapping: _snapshotMapping(),
        scope: _scope,
      );
      final otherScope = RecordScope(
        organizationId: 'other-org',
        companyId: _scope.companyId,
        branchId: _scope.branchId,
      );
      await store.createRecord(
        moduleId: _customerModuleId,
        docTypeName: 'Customer',
        scope: otherScope,
        recordId: 'customer-other-scope',
        values: const {'displayName': 'Other'},
      );
      await expectLater(
        store.selectLocalDataMappingReference(
          moduleId: _moduleId,
          docTypeName: 'Invoice',
          mappingId: 'customer_snapshot',
          mappingVersion: 1,
          targetRecordId: _invoiceId,
          scope: _scope,
          expectedTargetRevision: 1,
          expectedSourceRevision: 1,
          selectedReferenceRecordId: 'customer-other-scope',
        ),
        throwsA(isA<LocalDataMappingException>()),
      );
      final invoice = await store.getRecord(
        moduleId: _moduleId,
        docTypeName: 'Invoice',
        recordId: _invoiceId,
        scope: _scope,
      );
      expect(invoice?.values, isEmpty);
      expect(invoice?.revision, 1);
    },
  );

  test(
    'S074-NATIVE15 an unchanged reference selection is a semantic no-op',
    () async {
      await openStore();
      await store.activateLocalDataMapping(
        mapping: _snapshotMapping(),
        scope: _scope,
      );
      await store.updateRecord(
        moduleId: _moduleId,
        docTypeName: 'Invoice',
        recordId: _invoiceId,
        scope: _scope,
        expectedRevision: 1,
        values: const {'customer': _customerId, 'customerName': 'Northwind'},
      );
      final result = await store.selectLocalDataMappingReference(
        moduleId: _moduleId,
        docTypeName: 'Invoice',
        mappingId: 'customer_snapshot',
        mappingVersion: 1,
        targetRecordId: _invoiceId,
        scope: _scope,
        expectedTargetRevision: 2,
        expectedSourceRevision: 1,
        selectedReferenceRecordId: _customerId,
      );
      expect(result.targetRevision, 2);
      final invoiceHistory = await LocalRecordRevisionHistoryService(store)
          .readHistory(
            moduleId: _moduleId,
            docTypeName: 'Invoice',
            recordId: _invoiceId,
          );
      expect(invoiceHistory.map((entry) => entry.reason), [
        'record.update',
        'record.create',
      ]);
      final invoiceEvents = await LocalAuditTrailService(
        store,
      ).readRecent(limit: 100);
      expect(
        invoiceEvents
            .where((event) => event.targetId == _invoiceId)
            .map((event) => event.action),
        ['record.update', 'record.create'],
      );
      final invoice = await store.getRecord(
        moduleId: _moduleId,
        docTypeName: 'Invoice',
        recordId: _invoiceId,
        scope: _scope,
      );
      expect(invoice?.revision, 2);
      expect(invoice?.values, {
        'customer': _customerId,
        'customerName': 'Northwind',
      });
    },
  );

  test(
    'S074-NATIVE26 a current schema read-only target field blocks activation',
    () async {
      await openStore(readOnlyTarget: true);
      await expectLater(
        store.activateLocalDataMapping(
          mapping: _snapshotMapping(),
          scope: _scope,
        ),
        throwsA(
          isA<LocalDataMappingBindingException>().having(
            (error) => error.code,
            'code',
            'DATA_MAPPING_UNAVAILABLE',
          ),
        ),
      );
      final invoice = await store.getRecord(
        moduleId: _moduleId,
        docTypeName: 'Invoice',
        recordId: _invoiceId,
        scope: _scope,
      );
      expect(invoice?.values, isEmpty);
      expect(invoice?.revision, 1);
    },
  );

  test(
    'S074-NATIVE27 deactivation removes active discovery and blocks execution',
    () async {
      await openStore();
      await store.activateLocalDataMapping(
        mapping: _snapshotMapping(),
        scope: _scope,
      );
      expect(
        (await store.listActiveLocalDataMappings(
          moduleId: _moduleId,
          docTypeName: 'Invoice',
          scope: _scope,
        )).map((mapping) => mapping.id),
        ['customer_snapshot'],
      );
      await store.deactivateLocalDataMapping(
        moduleId: _moduleId,
        docTypeName: 'Invoice',
        mappingId: 'customer_snapshot',
        scope: _scope,
      );
      expect(
        await store.listActiveLocalDataMappings(
          moduleId: _moduleId,
          docTypeName: 'Invoice',
          scope: _scope,
        ),
        isEmpty,
      );
      await expectLater(
        store.selectLocalDataMappingReference(
          moduleId: _moduleId,
          docTypeName: 'Invoice',
          mappingId: 'customer_snapshot',
          mappingVersion: 1,
          targetRecordId: _invoiceId,
          scope: _scope,
          expectedTargetRevision: 1,
          expectedSourceRevision: 1,
          selectedReferenceRecordId: _customerId,
        ),
        throwsA(
          isA<LocalDataMappingBindingException>().having(
            (error) => error.code,
            'code',
            'DATA_MAPPING_INACTIVE',
          ),
        ),
      );
      final invoice = await store.getRecord(
        moduleId: _moduleId,
        docTypeName: 'Invoice',
        recordId: _invoiceId,
        scope: _scope,
      );
      expect(invoice?.values, isEmpty);
      expect(invoice?.revision, 1);
    },
  );

  test(
    'S074-NATIVE31 a changed source field refreshes its bound target before commit',
    () async {
      await openStore();
      await store.activateLocalDataMapping(
        mapping: _sourceChangeMapping(),
        scope: _scope,
      );
      await store.selectLocalDataMappingReference(
        moduleId: _moduleId,
        docTypeName: 'Invoice',
        mappingId: 'customer_live_source_change',
        mappingVersion: 1,
        targetRecordId: _invoiceId,
        scope: _scope,
        expectedTargetRevision: 1,
        expectedSourceRevision: 1,
        selectedReferenceRecordId: _customerId,
      );
      final updatedSource = await store.updateRecord(
        moduleId: _customerModuleId,
        docTypeName: 'Customer',
        recordId: _customerId,
        scope: _scope,
        expectedRevision: 1,
        values: const {'displayName': 'Northwind Trading'},
      );
      final invoice = await store.getRecord(
        moduleId: _moduleId,
        docTypeName: 'Invoice',
        recordId: _invoiceId,
        scope: _scope,
      );
      expect(updatedSource.revision, 2);
      expect(invoice?.revision, 3);
      expect(invoice?.values, {
        'customer': _customerId,
        'customerName': 'Northwind Trading',
      });
    },
  );

  test(
    'S074-NATIVE32 a stale bound target rolls back the source update',
    () async {
      await openStore();
      await store.activateLocalDataMapping(
        mapping: _sourceChangeMapping(),
        scope: _scope,
      );
      await store.selectLocalDataMappingReference(
        moduleId: _moduleId,
        docTypeName: 'Invoice',
        mappingId: 'customer_live_source_change',
        mappingVersion: 1,
        targetRecordId: _invoiceId,
        scope: _scope,
        expectedTargetRevision: 1,
        expectedSourceRevision: 1,
        selectedReferenceRecordId: _customerId,
      );
      await store.updateRecord(
        moduleId: _moduleId,
        docTypeName: 'Invoice',
        recordId: _invoiceId,
        scope: _scope,
        expectedRevision: 2,
        values: const {'customerName': 'Independent edit'},
      );
      await expectLater(
        store.updateRecord(
          moduleId: _customerModuleId,
          docTypeName: 'Customer',
          recordId: _customerId,
          scope: _scope,
          expectedRevision: 1,
          values: const {'displayName': 'Northwind Trading'},
        ),
        throwsA(
          isA<LocalDataMappingBindingException>().having(
            (error) => error.code,
            'code',
            'DATA_MAPPING_STALE_TARGET',
          ),
        ),
      );
      final customer = await store.getRecord(
        moduleId: _customerModuleId,
        docTypeName: 'Customer',
        recordId: _customerId,
        scope: _scope,
      );
      final invoice = await store.getRecord(
        moduleId: _moduleId,
        docTypeName: 'Invoice',
        recordId: _invoiceId,
        scope: _scope,
      );
      expect(customer?.revision, 1);
      expect(customer?.values, {'displayName': 'Northwind'});
      expect(
        (await LocalRecordRevisionHistoryService(store).readHistory(
          moduleId: _customerModuleId,
          docTypeName: 'Customer',
          recordId: _customerId,
        )).map((entry) => entry.reason),
        ['record.create'],
      );
      expect(
        (await LocalAuditTrailService(store).readRecent(limit: 100))
            .where((event) => event.targetId == _customerId)
            .map((event) => event.action),
        ['record.create'],
      );
      expect(invoice?.revision, 3);
      expect(invoice?.values, {
        'customer': _customerId,
        'customerName': 'Independent edit',
      });
    },
  );

  test(
    'S074-NATIVE33 a semantic source no-op does not dispatch a refresh',
    () async {
      await openStore();
      await store.activateLocalDataMapping(
        mapping: _sourceChangeMapping(),
        scope: _scope,
      );
      await store.selectLocalDataMappingReference(
        moduleId: _moduleId,
        docTypeName: 'Invoice',
        mappingId: 'customer_live_source_change',
        mappingVersion: 1,
        targetRecordId: _invoiceId,
        scope: _scope,
        expectedTargetRevision: 1,
        expectedSourceRevision: 1,
        selectedReferenceRecordId: _customerId,
      );
      final noOp = await store.updateRecord(
        moduleId: _customerModuleId,
        docTypeName: 'Customer',
        recordId: _customerId,
        scope: _scope,
        expectedRevision: 1,
        values: const {'displayName': 'Northwind'},
      );
      final invoice = await store.getRecord(
        moduleId: _moduleId,
        docTypeName: 'Invoice',
        recordId: _invoiceId,
        scope: _scope,
      );
      expect(noOp.revision, 1);
      expect(invoice?.revision, 2);
      expect(invoice?.values['customerName'], 'Northwind');
    },
  );

  test(
    'S074-NATIVE34 mapped target updates do not recursively refresh mappings',
    () async {
      await openStore();
      await store.activateLocalDataMapping(
        mapping: _sourceChangeMapping(),
        scope: _scope,
      );
      await store.activateLocalDataMapping(
        mapping: _invoiceToQuoteMapping(),
        scope: _scope,
      );
      await store.createRecord(
        moduleId: _quoteModuleId,
        docTypeName: 'Quote',
        scope: _scope,
        recordId: 'quote-runtime-01',
        values: const {},
      );
      await store.selectLocalDataMappingReference(
        moduleId: _moduleId,
        docTypeName: 'Invoice',
        mappingId: 'customer_live_source_change',
        mappingVersion: 1,
        targetRecordId: _invoiceId,
        scope: _scope,
        expectedTargetRevision: 1,
        expectedSourceRevision: 1,
        selectedReferenceRecordId: _customerId,
      );
      await store.selectLocalDataMappingReference(
        moduleId: _quoteModuleId,
        docTypeName: 'Quote',
        mappingId: 'invoice_live_source_change',
        mappingVersion: 1,
        targetRecordId: 'quote-runtime-01',
        scope: _scope,
        expectedTargetRevision: 1,
        expectedSourceRevision: 2,
        selectedReferenceRecordId: _invoiceId,
      );
      await store.updateRecord(
        moduleId: _customerModuleId,
        docTypeName: 'Customer',
        recordId: _customerId,
        scope: _scope,
        expectedRevision: 1,
        values: const {'displayName': 'Northwind Trading'},
      );
      final invoice = await store.getRecord(
        moduleId: _moduleId,
        docTypeName: 'Invoice',
        recordId: _invoiceId,
        scope: _scope,
      );
      final quote = await store.getRecord(
        moduleId: _quoteModuleId,
        docTypeName: 'Quote',
        recordId: 'quote-runtime-01',
        scope: _scope,
      );
      expect(invoice?.values['customerName'], 'Northwind Trading');
      expect(quote?.revision, 2);
      expect(quote?.values['invoiceCustomerName'], 'Northwind');
    },
  );

  test(
    'S074-NATIVE39 selecting a missing source row leaves the target unchanged',
    () async {
      await openStore();
      await store.activateLocalDataMapping(
        mapping: _snapshotMapping(),
        scope: _scope,
      );

      await expectLater(
        store.selectLocalDataMappingReference(
          moduleId: _moduleId,
          docTypeName: 'Invoice',
          mappingId: 'customer_snapshot',
          mappingVersion: 1,
          targetRecordId: _invoiceId,
          scope: _scope,
          expectedTargetRevision: 1,
          expectedSourceRevision: 1,
          selectedReferenceRecordId: 'customer-missing-runtime-01',
        ),
        throwsA(isA<LocalDataMappingException>()),
      );

      final invoice = await store.getRecord(
        moduleId: _moduleId,
        docTypeName: 'Invoice',
        recordId: _invoiceId,
        scope: _scope,
      );
      final missingCustomer = await store.getRecord(
        moduleId: _customerModuleId,
        docTypeName: 'Customer',
        recordId: 'customer-missing-runtime-01',
        scope: _scope,
      );
      expect(invoice?.revision, 1);
      expect(invoice?.values, isEmpty);
      expect(missingCustomer, isNull);
    },
  );

  test(
    'S074-NATIVE40 selecting a reference for a missing target row does not create it',
    () async {
      await openStore();
      await store.activateLocalDataMapping(
        mapping: _snapshotMapping(),
        scope: _scope,
      );

      await expectLater(
        store.selectLocalDataMappingReference(
          moduleId: _moduleId,
          docTypeName: 'Invoice',
          mappingId: 'customer_snapshot',
          mappingVersion: 1,
          targetRecordId: 'invoice-missing-runtime-01',
          scope: _scope,
          expectedTargetRevision: 1,
          expectedSourceRevision: 1,
          selectedReferenceRecordId: _customerId,
        ),
        throwsA(isA<LocalDataMappingException>()),
      );

      final invoice = await store.getRecord(
        moduleId: _moduleId,
        docTypeName: 'Invoice',
        recordId: _invoiceId,
        scope: _scope,
      );
      final missingInvoice = await store.getRecord(
        moduleId: _moduleId,
        docTypeName: 'Invoice',
        recordId: 'invoice-missing-runtime-01',
        scope: _scope,
      );
      expect(invoice?.revision, 1);
      expect(invoice?.values, isEmpty);
      expect(missingInvoice, isNull);
    },
  );

  test(
    'S074-NATIVE41 manual and source-change refreshes use their declared store boundaries',
    () async {
      await openStore();
      await store.createRecord(
        moduleId: _moduleId,
        docTypeName: 'Invoice',
        scope: _scope,
        recordId: 'invoice-runtime-02',
        values: const {},
      );
      await store.activateLocalDataMapping(
        mapping: _sourceChangeMapping(),
        scope: _scope,
      );
      await store.activateLocalDataMapping(
        mapping: _manualMapping(),
        scope: _scope,
      );
      await store.selectLocalDataMappingReference(
        moduleId: _moduleId,
        docTypeName: 'Invoice',
        mappingId: 'customer_live_source_change',
        mappingVersion: 1,
        targetRecordId: _invoiceId,
        scope: _scope,
        expectedTargetRevision: 1,
        expectedSourceRevision: 1,
        selectedReferenceRecordId: _customerId,
      );
      await store.selectLocalDataMappingReference(
        moduleId: _moduleId,
        docTypeName: 'Invoice',
        mappingId: 'customer_manual_refresh',
        mappingVersion: 1,
        targetRecordId: 'invoice-runtime-02',
        scope: _scope,
        expectedTargetRevision: 1,
        expectedSourceRevision: 1,
        selectedReferenceRecordId: _customerId,
      );

      final updatedCustomer = await store.updateRecord(
        moduleId: _customerModuleId,
        docTypeName: 'Customer',
        recordId: _customerId,
        scope: _scope,
        expectedRevision: 1,
        values: const {'displayName': 'Northwind Trading'},
      );
      final liveInvoiceAfterSourceChange = await store.getRecord(
        moduleId: _moduleId,
        docTypeName: 'Invoice',
        recordId: _invoiceId,
        scope: _scope,
      );
      final manualInvoiceBeforeRefresh = await store.getRecord(
        moduleId: _moduleId,
        docTypeName: 'Invoice',
        recordId: 'invoice-runtime-02',
        scope: _scope,
      );
      expect(updatedCustomer.revision, 2);
      expect(liveInvoiceAfterSourceChange?.revision, 3);
      expect(
        liveInvoiceAfterSourceChange?.values['customerName'],
        'Northwind Trading',
      );
      expect(manualInvoiceBeforeRefresh?.revision, 2);
      expect(manualInvoiceBeforeRefresh?.values['customerName'], 'Northwind');

      await store.refreshLocalDataMapping(
        moduleId: _moduleId,
        docTypeName: 'Invoice',
        mappingId: 'customer_manual_refresh',
        mappingVersion: 1,
        targetRecordId: 'invoice-runtime-02',
        scope: _scope,
        expectedTargetRevision: 2,
        expectedSourceRevision: 2,
        selectedReferenceRecordId: _customerId,
      );
      final manualInvoiceAfterRefresh = await store.getRecord(
        moduleId: _moduleId,
        docTypeName: 'Invoice',
        recordId: 'invoice-runtime-02',
        scope: _scope,
      );
      expect(manualInvoiceAfterRefresh?.revision, 3);
      expect(manualInvoiceAfterRefresh?.values, {
        'customer': _customerId,
        'customerName': 'Northwind Trading',
      });
    },
  );
}
