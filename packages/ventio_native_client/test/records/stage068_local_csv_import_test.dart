// S068 source-only native local-import tests. NOT_RUN pending Coordinator authorization.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/platform/audit/local_audit_trail_service.dart';
import 'package:ventio_native_client/src/records/local_csv_import_dialog.dart';
import 'package:ventio_native_client/src/platform/records/local_record_revision_history_service.dart';

const _moduleId = 'com.example.s068_import';
const _scope = RecordScope(
  organizationId: 'org-import',
  companyId: 'company-import',
  branchId: 'branch-import',
);
const _ownerUsername = 's068_owner';
const _ownerPassword = 'S068-local-import-owner-password';
const _newAssetId = '11111111-1111-4111-8111-111111111111';
const _existingAssetId = '22222222-2222-4222-8222-222222222222';
const _referenceTargetId = '33333333-3333-4333-8333-333333333333';

Map<String, dynamic> _docType({
  bool uniqueName = false,
  bool reference = false,
}) => {
  'name': 'Asset',
  'moduleId': _moduleId,
  'schemaVersion': 1,
  'kind': 'operational',
  'operations': ['read', 'create', 'update', 'delete'],
  'fields': [
    {
      'name': 'name',
      'type': 'text',
      'required': true,
      'maxLength': 120,
      'label': 'Name',
      'labelKey': 'extension.com_example_s068_import.asset.name',
    },
    {
      'name': 'amount',
      'type': 'integer',
      'required': false,
      'label': 'Amount',
      'labelKey': 'extension.com_example_s068_import.asset.amount',
    },
    if (reference)
      {
        'name': 'parent',
        'type': 'reference',
        'referenceTo': 'Asset',
        'required': false,
        'label': 'Parent',
        'labelKey': 'extension.com_example_s068_import.asset.parent',
      },
  ],
  if (uniqueName)
    'uniqueConstraints': [
      {
        'id': 'unique-name',
        'fields': ['name'],
        'collation': 'binary',
        'nullsDistinct': true,
      },
    ],
  'permissions': {
    'read': 'extension.com_example_s068_import.asset.read',
    'create': 'extension.com_example_s068_import.asset.create',
    'update': 'extension.com_example_s068_import.asset.update',
    'delete': 'extension.com_example_s068_import.asset.delete',
  },
  'ui': {
    'listColumns': ['name'],
    'formFields': ['name', 'amount', if (reference) 'parent'],
    'detailFields': ['name', 'amount', if (reference) 'parent'],
  },
  'label': 'Asset',
  'labelKey': 'extension.com_example_s068_import.asset.title',
};

void main() {
  late Directory directory;
  late LocalExtensionStore store;

  setUpAll(sqfliteFfiInit);

  Future<void> openStore({
    bool uniqueName = false,
    bool reference = false,
  }) async {
    store = await LocalExtensionStore.open(
      factory: databaseFactoryFfi,
      path: '${directory.path}${Platform.pathSeparator}workspace.sqlite3',
      enforceLocalIdentity: false,
      clock: () => DateTime.utc(2026, 12, 5),
    );
    await store.createLocalWorkspace(
      workspaceName: 'S068 local import workspace',
      ownerDisplayName: 'S068 Owner',
      username: _ownerUsername,
      password: _ownerPassword,
    );
    await store.authenticateLocalOwner(
      username: _ownerUsername,
      password: _ownerPassword,
    );
    await store.createExtension(
      moduleId: _moduleId,
      displayName: 'S068 local import',
      description: 'Synthetic S068 fixture.',
    );
    await store.saveDocType(
      _docType(uniqueName: uniqueName, reference: reference),
    );
    await store.activate(_moduleId);
  }

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('ventio_s068_import_');
  });

  tearDown(() async {
    await store.close();
    await directory.delete(recursive: true);
  });

  test(
    'S068-NATIVE-01 local import atomically creates and updates exact IDs',
    () async {
      await openStore();
      await store.createRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        scope: _scope,
        recordId: _existingAssetId,
        values: const {'name': 'Before', 'amount': 1},
      );
      final preview = await LocalCsvImportService.preview(
        store: store,
        moduleId: _moduleId,
        definition: DocTypeDefinition.fromJson(_docType()),
        scope: _scope,
        sourceBytes: utf8.encode(
          'id,Name,Amount\n$_newAssetId,New,2\n$_existingAssetId,After,3',
        ),
        delimiter: CsvImportDelimiter.comma,
        recordIdHeader: 'id',
        mapping: const {'Name': 'name', 'Amount': 'amount'},
        matchMode: CsvImportMatchMode.createOrUpdateByRecordId,
        writableFields: const {'name', 'amount'},
      );
      expect(preview.canApply, isTrue);
      expect(preview.rows.map((row) => row.operation), [
        CsvImportOperation.create,
        CsvImportOperation.update,
      ]);
      expect(preview.rows.last.expectedRevision, 1);

      final report = await store.applyLocalCsvImport(
        preview: preview,
        scope: _scope,
      );
      expect(report.committed, isTrue);
      expect(report.attempted, 2);
      expect(report.succeeded, 2);
      expect(report.failed, 0);
      final created = await store.getRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        recordId: _newAssetId,
        scope: _scope,
      );
      final updated = await store.getRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        recordId: _existingAssetId,
        scope: _scope,
      );
      expect(created?.values, {'name': 'New', 'amount': 2});
      expect(updated?.revision, 2);
      expect(updated?.values, {'name': 'After', 'amount': 3});
      final createdHistory = await LocalRecordRevisionHistoryService(store)
          .readHistory(
            moduleId: _moduleId,
            docTypeName: 'Asset',
            recordId: _newAssetId,
          );
      final updatedHistory = await LocalRecordRevisionHistoryService(store)
          .readHistory(
            moduleId: _moduleId,
            docTypeName: 'Asset',
            recordId: _existingAssetId,
          );
      expect(createdHistory.map((entry) => entry.reason), ['record.create']);
      expect(updatedHistory.map((entry) => entry.reason), [
        'record.update',
        'record.create',
      ]);
      final auditEvents = await LocalAuditTrailService(
        store,
      ).readRecent(limit: 100);
      expect(
        auditEvents
            .where((event) => event.targetId == _newAssetId)
            .map((event) => event.action),
        ['record.create'],
      );
      expect(
        auditEvents
            .where((event) => event.targetId == _existingAssetId)
            .map((event) => event.action),
        ['record.update', 'record.create'],
      );
    },
  );

  test(
    'S068-NATIVE-02 a changed revision invalidates preview before writes',
    () async {
      await openStore();
      final original = await store.createRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        scope: _scope,
        recordId: _existingAssetId,
        values: const {'name': 'Before'},
      );
      final preview = await LocalCsvImportService.preview(
        store: store,
        moduleId: _moduleId,
        definition: DocTypeDefinition.fromJson(_docType()),
        scope: _scope,
        sourceBytes: utf8.encode(
          'id,Name\n$_newAssetId,New\n$_existingAssetId,After',
        ),
        delimiter: CsvImportDelimiter.comma,
        recordIdHeader: 'id',
        mapping: const {'Name': 'name'},
        matchMode: CsvImportMatchMode.createOrUpdateByRecordId,
        writableFields: const {'name'},
      );
      await store.updateRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        recordId: original.recordId,
        scope: _scope,
        expectedRevision: 1,
        values: const {'name': 'Concurrent edit'},
      );

      final report = await store.applyLocalCsvImport(
        preview: preview,
        scope: _scope,
      );
      expect(report.committed, isFalse);
      expect(report.succeeded, 0);
      expect(report.failed, 2);
      expect(
        report.rows.map((row) => row.errorCode),
        everyElement('PREVIEW_STALE'),
      );
      expect(
        await store.getRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: _newAssetId,
          scope: _scope,
        ),
        isNull,
      );
    },
  );

  test(
    'S068-NATIVE-03 a later unique conflict rolls back all imported rows',
    () async {
      await openStore(uniqueName: true);
      final preview = await LocalCsvImportService.preview(
        store: store,
        moduleId: _moduleId,
        definition: DocTypeDefinition.fromJson(_docType(uniqueName: true)),
        scope: _scope,
        sourceBytes: utf8.encode('id,Name\nfirst,Same\nsecond,Same'),
        delimiter: CsvImportDelimiter.comma,
        recordIdHeader: 'id',
        mapping: const {'Name': 'name'},
        matchMode: CsvImportMatchMode.createOnly,
        writableFields: const {'name'},
      );
      expect(preview.canApply, isTrue);
      final report = await store.applyLocalCsvImport(
        preview: preview,
        scope: _scope,
      );
      expect(report.committed, isFalse);
      expect(report.attempted, 2);
      expect(report.succeeded, 0);
      expect(report.failed, 2);
      expect(report.rows.map((row) => row.status), ['ROLLED_BACK', 'FAILED']);
      expect(
        await store.getRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: 'first',
          scope: _scope,
        ),
        isNull,
      );
    },
  );

  test(
    'S068-NATIVE-04 reference errors roll back and a corrected import can retry',
    () async {
      await openStore(reference: true);
      final definition = DocTypeDefinition.fromJson(_docType(reference: true));
      const source = 'id,Name,Parent\n$_newAssetId,Imported,missing-parent';

      final invalidPreview = await LocalCsvImportService.preview(
        store: store,
        moduleId: _moduleId,
        definition: definition,
        scope: _scope,
        sourceBytes: utf8.encode(source),
        delimiter: CsvImportDelimiter.comma,
        recordIdHeader: 'id',
        mapping: const {'Name': 'name', 'Parent': 'parent'},
        matchMode: CsvImportMatchMode.createOnly,
        writableFields: const {'name', 'parent'},
      );
      expect(invalidPreview.canApply, isTrue);
      final rejected = await store.applyLocalCsvImport(
        preview: invalidPreview,
        scope: _scope,
      );
      expect(rejected.committed, isFalse);
      expect(rejected.attempted, 1);
      expect(rejected.failed, 1);
      expect(rejected.rows.single.errorCode, 'INVALID_REFERENCE');
      expect(
        await store.getRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: _newAssetId,
          scope: _scope,
        ),
        isNull,
      );

      await store.createRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        scope: _scope,
        recordId: _referenceTargetId,
        values: const {'name': 'Parent'},
      );
      final retryPreview = await LocalCsvImportService.preview(
        store: store,
        moduleId: _moduleId,
        definition: definition,
        scope: _scope,
        sourceBytes: utf8.encode(
          'id,Name,Parent\n$_newAssetId,Imported,$_referenceTargetId',
        ),
        delimiter: CsvImportDelimiter.comma,
        recordIdHeader: 'id',
        mapping: const {'Name': 'name', 'Parent': 'parent'},
        matchMode: CsvImportMatchMode.createOnly,
        writableFields: const {'name', 'parent'},
      );
      final retried = await store.applyLocalCsvImport(
        preview: retryPreview,
        scope: _scope,
      );
      expect(retried.committed, isTrue);
      expect(retried.succeeded, 1);
      expect(retried.failed, 0);
      final imported = await store.getRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        recordId: _newAssetId,
        scope: _scope,
      );
      expect(imported?.values['name'], 'Imported');
      expect(imported?.values['parent'], _referenceTargetId);
    },
  );
}
