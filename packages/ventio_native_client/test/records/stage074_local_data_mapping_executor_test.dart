// S074 Native executor source cases. Authored only; all identities are NOT_RUN.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common/sqlite_api.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/local_data/local_store_transaction.dart';
import 'package:ventio_native_client/src/records/local_data_mapping_executor.dart';
import 'package:ventio_native_client/src/records/local_record_models.dart';

const _moduleId = 'com.example.s074_mapping';
const _scope = RecordScope(
  organizationId: 's074-mapping-org',
  companyId: 's074-mapping-company',
  branchId: 's074-mapping-branch',
);

DataMappingDefinition _mapping({
  String semantics = 'snapshot',
  String refresh = 'onReferenceSelection',
  String targetAlias = 'invoice',
}) => DataMappingDefinition.fromJson({
  'id': 'customer_copy',
  'version': 1,
  'rules': [
    {
      'id': 'customer_name',
      'reference': {
        'record': 'invoice',
        'moduleId': _moduleId,
        'docType': 'Invoice',
        'field': 'customer',
      },
      'source': {
        'record': 'customer',
        'moduleId': _moduleId,
        'docType': 'Customer',
        'field': 'displayName',
      },
      'target': {
        'record': targetAlias,
        'moduleId': _moduleId,
        'docType': 'Invoice',
        'field': 'customerName',
      },
      'cardinality': 'one',
      'semantics': semantics,
      'refresh': refresh,
    },
  ],
});

LocalDataMappingExecutionRequest _request({
  DataMappingDefinition? mapping,
  String? selectedReferenceRecordId = 'customer-01',
  int expectedTargetRevision = 3,
  int expectedSourceRevision = 7,
  LocalDataMappingRefreshTrigger trigger =
      LocalDataMappingRefreshTrigger.referenceSelection,
}) => LocalDataMappingExecutionRequest(
  mapping: mapping ?? _mapping(),
  targetRecordId: 'invoice-01',
  scope: _scope,
  expectedTargetRevision: expectedTargetRevision,
  expectedSourceRevision: expectedSourceRevision,
  trigger: trigger,
  selectedReferenceRecordId: selectedReferenceRecordId,
);

class _FakeMappingAdapter implements LocalDataMappingTransactionPort {
  int targetRevision = 3;
  int sourceRevision = 7;
  String? currentReferenceId;
  Object? sourceValue = 'Northwind';
  bool sourceReadable = true;
  bool referenceWritable = true;
  bool targetWritable = true;
  bool sourceAvailable = true;
  bool targetAvailable = true;
  Map<String, Object?> targetValues = const {};
  Map<String, Object?>? lastCopiedValues;
  String? lastReferenceWrite;
  String? lastExpectedReference;
  int updateCalls = 0;
  final List<Transaction> transactionHandles = [];

  @override
  Future<LocalDataMappingAuthorizedCatalog> loadCurrentCatalog(
    Transaction transaction,
    DataMappingDefinition mapping,
  ) async {
    transactionHandles.add(transaction);
    await transaction.rawQuery('SELECT 1');
    return LocalDataMappingAuthorizedCatalog(
      resources: [
        DataMappingResourceDefinition(
          recordAlias: 'invoice',
          moduleId: _moduleId,
          docTypeName: 'Invoice',
          fields: [
            DataMappingFieldDefinition(
              name: 'customer',
              type: 'reference',
              readable: true,
              writable: referenceWritable,
              relatedModuleId: _moduleId,
              relatedDocTypeName: 'Customer',
            ),
            DataMappingFieldDefinition(
              name: 'customerName',
              type: 'text',
              readable: true,
              writable: targetWritable,
            ),
          ],
        ),
        DataMappingResourceDefinition(
          recordAlias: 'customer',
          moduleId: _moduleId,
          docTypeName: 'Customer',
          fields: [
            DataMappingFieldDefinition(
              name: 'displayName',
              type: 'text',
              readable: sourceReadable,
              writable: false,
            ),
          ],
        ),
      ],
      schemaVersionsByAlias: const {'invoice': 2, 'customer': 4},
    );
  }

  @override
  Future<LocalDataMappingProjection?> readAuthorizedProjection(
    Transaction transaction, {
    required String moduleId,
    required String docTypeName,
    required String recordId,
    required RecordScope scope,
    required Set<String> fieldNames,
  }) async {
    transactionHandles.add(transaction);
    await transaction.rawQuery('SELECT 1');
    if (!_sameScope(scope, _scope)) return null;
    if (docTypeName == 'Invoice') {
      if (!targetAvailable ||
          moduleId != _moduleId ||
          recordId != 'invoice-01') {
        return null;
      }
      return LocalDataMappingProjection(
        moduleId: moduleId,
        docTypeName: docTypeName,
        recordId: recordId,
        scope: scope,
        schemaVersion: 2,
        revision: targetRevision,
        values: {
          for (final field in fieldNames)
            if (field == 'customer') field: currentReferenceId,
        },
      );
    }
    if (!sourceAvailable ||
        !sourceReadable ||
        moduleId != _moduleId ||
        docTypeName != 'Customer' ||
        recordId != 'customer-01') {
      return null;
    }
    return LocalDataMappingProjection(
      moduleId: moduleId,
      docTypeName: docTypeName,
      recordId: recordId,
      scope: scope,
      schemaVersion: 4,
      revision: sourceRevision,
      values: {
        for (final field in fieldNames)
          if (field == 'displayName') field: sourceValue,
      },
    );
  }

  @override
  Future<int?> applyAuthorizedUpdate(
    Transaction transaction, {
    required String moduleId,
    required String docTypeName,
    required String recordId,
    required RecordScope scope,
    required int schemaVersion,
    required int expectedRevision,
    required String referenceFieldName,
    required String? referenceRecordIdToWrite,
    required String? expectedReferenceRecordId,
    required Map<String, Object?> copiedValues,
  }) async {
    transactionHandles.add(transaction);
    await transaction.rawQuery('SELECT 1');
    updateCalls++;
    if (!targetAvailable ||
        !targetWritable ||
        !referenceWritable && referenceRecordIdToWrite != null ||
        moduleId != _moduleId ||
        docTypeName != 'Invoice' ||
        recordId != 'invoice-01' ||
        schemaVersion != 2 ||
        expectedRevision != targetRevision ||
        !_sameScope(scope, _scope) ||
        expectedReferenceRecordId != null &&
            expectedReferenceRecordId != currentReferenceId) {
      return null;
    }
    lastReferenceWrite = referenceRecordIdToWrite;
    lastExpectedReference = expectedReferenceRecordId;
    lastCopiedValues = Map.unmodifiable(copiedValues);
    if (referenceRecordIdToWrite != null) {
      currentReferenceId = referenceRecordIdToWrite;
    }
    targetValues = {...targetValues, ...copiedValues};
    targetRevision++;
    return targetRevision;
  }

  bool _sameScope(RecordScope left, RecordScope right) =>
      left.organizationId == right.organizationId &&
      left.companyId == right.companyId &&
      left.branchId == right.branchId;
}

class _Fixture {
  const _Fixture({
    required this.directory,
    required this.transactions,
    required this.executor,
    required this.adapter,
  });

  final Directory directory;
  final LocalStoreTransactionCoordinator transactions;
  final LocalDataMappingExecutor executor;
  final _FakeMappingAdapter adapter;
}

Future<_Fixture> _openFixture() async {
  final directory = await Directory.systemTemp.createTemp('s074_mapping_');
  final path = '${directory.path}${Platform.pathSeparator}mapping.sqlite3';
  final database = await databaseFactoryFfiNoIsolate.openDatabase(
    path,
    options: OpenDatabaseOptions(version: 1, singleInstance: false),
  );
  final transactions = LocalStoreTransactionCoordinator(database, path);
  final adapter = _FakeMappingAdapter();
  final executor = LocalDataMappingExecutor(
    transactions: transactions,
    adapter: adapter,
  );
  return _Fixture(
    directory: directory,
    transactions: transactions,
    executor: executor,
    adapter: adapter,
  );
}

void main() {
  setUpAll(sqfliteFfiInit);

  test(
    'S074-NATIVE01 reference selection copies source fields and writes reference atomically',
    () async {
      final fixture = await _openFixture();
      addTearDown(() async {
        await fixture.transactions.close();
        await fixture.directory.delete(recursive: true);
      });

      final result = await fixture.executor.selectReference(_request());
      expect(result.referenceRecordId, 'customer-01');
      expect(result.targetRevision, 4);
      expect(result.copiedFieldNames, ['customerName']);
      expect(fixture.adapter.updateCalls, 1);
      expect(fixture.adapter.lastReferenceWrite, 'customer-01');
      expect(fixture.adapter.lastCopiedValues, {'customerName': 'Northwind'});
      expect(
        fixture.adapter.transactionHandles.toSet().length,
        1,
        reason: 'catalog, projection, and update share one transaction handle',
      );
    },
  );

  test(
    'S074-NATIVE02 inaccessible or stale projections fail closed before update',
    () async {
      final fixture = await _openFixture();
      addTearDown(() async {
        await fixture.transactions.close();
        await fixture.directory.delete(recursive: true);
      });
      fixture.adapter.sourceAvailable = false;
      await expectLater(
        fixture.executor.selectReference(_request()),
        throwsA(isA<LocalDataMappingException>()),
      );
      expect(fixture.adapter.updateCalls, 0);

      fixture.adapter.sourceAvailable = true;
      await expectLater(
        fixture.executor.selectReference(
          _request(expectedSourceRevision: 6),
        ),
        throwsA(
          isA<LocalDataMappingException>().having(
            (error) => error.code,
            'code',
            'DATA_MAPPING_STALE_SOURCE',
          ),
        ),
      );
      expect(fixture.adapter.updateCalls, 0);

      await expectLater(
        fixture.executor.selectReference(
          _request(expectedTargetRevision: 2),
        ),
        throwsA(
          isA<LocalDataMappingException>().having(
            (error) => error.code,
            'code',
            'DATA_MAPPING_STALE_TARGET',
          ),
        ),
      );
      expect(fixture.adapter.updateCalls, 0);
    },
  );

  test(
    'S074-NATIVE03 reference field write and current field access are rechecked',
    () async {
      final fixture = await _openFixture();
      addTearDown(() async {
        await fixture.transactions.close();
        await fixture.directory.delete(recursive: true);
      });
      fixture.adapter.referenceWritable = false;
      await expectLater(
        fixture.executor.selectReference(_request()),
        throwsA(
          isA<LocalDataMappingException>().having(
            (error) => error.code,
            'code',
            'DATA_MAPPING_REFERENCE_NOT_WRITABLE',
          ),
        ),
      );
      expect(fixture.adapter.updateCalls, 0);

      fixture.adapter.referenceWritable = true;
      fixture.adapter.sourceReadable = false;
      await expectLater(
        fixture.executor.selectReference(_request()),
        throwsA(isA<ContractError>()),
      );
      expect(fixture.adapter.updateCalls, 0);

      fixture.adapter.sourceReadable = true;
      fixture.adapter.targetWritable = false;
      await expectLater(
        fixture.executor.selectReference(_request()),
        throwsA(isA<ContractError>()),
      );
      expect(fixture.adapter.updateCalls, 0);
    },
  );

  test(
    'S074-NATIVE04 snapshot remains fixed while live manual refresh reads current values',
    () async {
      final fixture = await _openFixture();
      addTearDown(() async {
        await fixture.transactions.close();
        await fixture.directory.delete(recursive: true);
      });
      final snapshot = await fixture.executor.selectReference(
        _request(mapping: _mapping()),
      );
      fixture.adapter.sourceValue = 'Renamed Customer';
      fixture.adapter.sourceRevision++;
      final beforeDeniedRefresh = Map<String, Object?>.from(
        fixture.adapter.targetValues,
      );
      await expectLater(
        fixture.executor.refresh(
          _request(
            mapping: _mapping(),
            selectedReferenceRecordId: null,
            expectedTargetRevision: snapshot.targetRevision,
            expectedSourceRevision: fixture.adapter.sourceRevision,
            trigger: LocalDataMappingRefreshTrigger.sourceChange,
          ),
        ),
        throwsA(isA<LocalDataMappingException>()),
      );
      expect(fixture.adapter.targetValues, beforeDeniedRefresh);

      final live = _mapping(semantics: 'live', refresh: 'manual');
      final selected = await fixture.executor.selectReference(
        _request(
          mapping: live,
          expectedTargetRevision: snapshot.targetRevision,
          expectedSourceRevision: fixture.adapter.sourceRevision,
        ),
      );
      fixture.adapter.sourceValue = 'Contoso';
      fixture.adapter.sourceRevision++;
      final refreshed = await fixture.executor.refresh(
        _request(
          mapping: live,
          selectedReferenceRecordId: null,
          expectedTargetRevision: selected.targetRevision,
          expectedSourceRevision: fixture.adapter.sourceRevision,
          trigger: LocalDataMappingRefreshTrigger.manualRefresh,
        ),
      );
      expect(fixture.adapter.lastReferenceWrite, isNull);
      expect(fixture.adapter.lastExpectedReference, 'customer-01');
      expect(fixture.adapter.targetValues, {'customerName': 'Contoso'});
      expect(refreshed.targetRevision, selected.targetRevision + 1);
    },
  );

  test(
    'S074-NATIVE05 null source values propagate and mismatched owner aliases are rejected',
    () async {
      final fixture = await _openFixture();
      addTearDown(() async {
        await fixture.transactions.close();
        await fixture.directory.delete(recursive: true);
      });
      fixture.adapter.sourceValue = null;
      await fixture.executor.selectReference(_request());
      expect(fixture.adapter.targetValues, {'customerName': null});

      await expectLater(
        fixture.executor.selectReference(
          _request(mapping: _mapping(targetAlias: 'other')),
        ),
        throwsA(isA<ContractError>()),
      );
      expect(fixture.adapter.updateCalls, 1);
    },
  );
}
