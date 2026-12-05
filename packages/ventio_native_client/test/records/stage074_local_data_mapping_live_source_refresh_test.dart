// S074 live source refresh router cases. Source only; NOT_RUN.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common/sqlite_api.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/local_data/local_store_transaction.dart';
import 'package:ventio_native_client/src/records/local_data_mapping_executor.dart';
import 'package:ventio_native_client/src/records/local_data_mapping_live_source_refresh.dart';
import 'package:ventio_native_client/src/records/local_record_models.dart';

const _moduleId = 'com.example.s074_live_refresh';
const _scope = RecordScope(
  organizationId: 's074-live-org',
  companyId: 's074-live-company',
  branchId: 's074-live-branch',
);

DataMappingDefinition _mapping({
  String semantics = 'live',
  String refresh = 'onSourceChange',
}) => DataMappingDefinition.fromJson({
  'id': 'copy_customer_live',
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
        'moduleId': _moduleId,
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
      'semantics': semantics,
      'refresh': refresh,
    },
  ],
});

LocalLifecycleEventEnvelope _eventEnvelope({
  LocalLifecycleEventKind kind = LocalLifecycleEventKind.recordUpdated,
  String recordId = 'customer-01',
  String actorUserId = 's074-live-user-01',
}) => LocalLifecycleEventEnvelope(
  logicalEventId: 's074-live-event-01',
  correlationId: 's074-live-correlation-01',
  kind: kind,
  actorUserId: actorUserId,
  target: LocalLifecycleEventTarget(
    organizationId: _scope.organizationId,
    companyId: _scope.companyId,
    branchId: _scope.branchId,
    moduleId: _moduleId,
    docTypeName: 'Customer',
    recordId: recordId,
  ),
);

LocalDataMappingSourceChangeEvent _sourceChange({
  LocalLifecycleEventEnvelope? event,
  int schemaVersion = 4,
  int revision = 8,
  List<String> changedFields = const ['displayName'],
}) => LocalDataMappingSourceChangeEvent(
  event: event ?? _eventEnvelope(),
  sourceSchemaVersion: schemaVersion,
  sourceRevision: revision,
  changedFieldNames: changedFields,
);

class _Adapter implements LocalDataMappingTransactionPort {
  int targetRevision = 3;
  int sourceRevision = 8;
  String currentReferenceId = 'customer-01';
  Object? sourceValue = 'Updated customer';
  Map<String, Object?> targetValues = const {};
  int updateCalls = 0;
  bool allowSecondTarget = false;
  final Map<String, int> _revisionsByTarget = {'invoice-01': 3};
  final Map<String, String> _referencesByTarget = {
    'invoice-01': 'customer-01',
  };
  final Set<Transaction> transactions = {};

  @override
  Future<LocalDataMappingAuthorizedCatalog> loadCurrentCatalog(
    Transaction transaction,
    DataMappingDefinition mapping,
  ) async {
    transactions.add(transaction);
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
              writable: true,
              relatedModuleId: _moduleId,
              relatedDocTypeName: 'Customer',
            ),
            DataMappingFieldDefinition(
              name: 'customerName',
              type: 'text',
              readable: true,
              writable: true,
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
              readable: true,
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
    transactions.add(transaction);
    await transaction.rawQuery('SELECT 1');
    if (!_sameScope(scope, _scope) || moduleId != _moduleId) return null;
    if (docTypeName == 'Invoice' &&
        (recordId == 'invoice-01' ||
            (allowSecondTarget && recordId == 'invoice-02'))) {
      _revisionsByTarget.putIfAbsent(recordId, () => 3);
      _referencesByTarget.putIfAbsent(recordId, () => 'customer-01');
      return LocalDataMappingProjection(
        moduleId: moduleId,
        docTypeName: docTypeName,
        recordId: recordId,
        scope: scope,
        schemaVersion: 2,
        revision: _revisionsByTarget[recordId]!,
        values: {
          for (final field in fieldNames)
            if (field == 'customer') field: _referencesByTarget[recordId],
        },
      );
    }
    if (docTypeName == 'Customer' && recordId == 'customer-01') {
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
    return null;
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
    transactions.add(transaction);
    await transaction.rawQuery('SELECT 1');
    updateCalls++;
    if (moduleId != _moduleId ||
        docTypeName != 'Invoice' ||
        (recordId != 'invoice-01' &&
            !(allowSecondTarget && recordId == 'invoice-02')) ||
        schemaVersion != 2 ||
        expectedRevision != _revisionsByTarget[recordId] ||
        !_sameScope(scope, _scope) ||
        expectedReferenceRecordId != _referencesByTarget[recordId] ||
        referenceRecordIdToWrite != null) {
      return null;
    }
    targetValues = {...targetValues, ...copiedValues};
    final revision = (_revisionsByTarget[recordId] ?? 0) + 1;
    _revisionsByTarget[recordId] = revision;
    if (recordId == 'invoice-01') targetRevision = revision;
    return revision;
  }

  bool _sameScope(RecordScope left, RecordScope right) =>
      left.organizationId == right.organizationId &&
      left.companyId == right.companyId &&
      left.branchId == right.branchId;
}

class _Resolver implements LocalDataMappingLiveSourceResolverPort {
  _Resolver(this.targets);

  final List<LocalDataMappingLiveSourceTarget> targets;
  Transaction? lastTransaction;

  @override
  Future<List<LocalDataMappingLiveSourceTarget>> resolveActiveTargetsWithin(
    Transaction transaction,
    LocalDataMappingSourceChangeEvent event,
  ) async {
    lastTransaction = transaction;
    await transaction.rawQuery('SELECT 1');
    return targets;
  }
}

class _Authorization implements LocalDataMappingSourceChangeAuthorizationPort {
  bool allow = true;
  Transaction? lastTransaction;

  @override
  Future<void> reauthorizeWithin(
    Transaction transaction,
    LocalDataMappingSourceChangeEvent event,
  ) async {
    lastTransaction = transaction;
    await transaction.rawQuery('SELECT 1');
    if (!allow || event.event.actorUserId != 's074-live-user-01') {
      throw const LocalDataMappingLiveSourceRefreshException(
        'DATA_MAPPING_EVENT_UNAUTHORIZED',
      );
    }
  }
}

class _BindingRevision implements LocalDataMappingLiveBindingRevisionPort {
  bool fail = false;
  final List<Transaction> transactions = [];
  final List<LocalDataMappingExecutionResult> results = [];

  @override
  Future<void> recordMappingRefreshWithin(
    Transaction transaction, {
    required RecordScope scope,
    required LocalDataMappingExecutionResult result,
    required int sourceSchemaVersion,
  }) async {
    transactions.add(transaction);
    results.add(result);
    await transaction.rawQuery('SELECT 1');
    if (sourceSchemaVersion < 1 ||
        scope.organizationId != _scope.organizationId ||
        scope.companyId != _scope.companyId ||
        scope.branchId != _scope.branchId) {
      throw const LocalDataMappingLiveSourceRefreshException(
        'DATA_MAPPING_BINDING_STALE',
      );
    }
    if (fail) {
      throw const LocalDataMappingLiveSourceRefreshException(
        'DATA_MAPPING_BINDING_STALE',
      );
    }
  }
}

class _Fixture {
  const _Fixture({
    required this.directory,
    required this.database,
    required this.transactions,
    required this.adapter,
    required this.resolver,
    required this.authorization,
    required this.bindingRevision,
    required this.refresh,
  });

  final Directory directory;
  final Database database;
  final LocalStoreTransactionCoordinator transactions;
  final _Adapter adapter;
  final _Resolver resolver;
  final _Authorization authorization;
  final _BindingRevision bindingRevision;
  final LocalDataMappingLiveSourceRefresh refresh;
}

Future<_Fixture> _openFixture({
  List<LocalDataMappingLiveSourceTarget>? targets,
}) async {
  final directory = await Directory.systemTemp.createTemp('s074_live_refresh_');
  final path = '${directory.path}${Platform.pathSeparator}mapping.sqlite3';
  final database = await databaseFactoryFfiNoIsolate.openDatabase(
    path,
    options: OpenDatabaseOptions(version: 1, singleInstance: false),
  );
  final transactions = LocalStoreTransactionCoordinator(database, path);
  final adapter = _Adapter();
  final resolver = _Resolver(
    targets ?? [
      LocalDataMappingLiveSourceTarget(
        mapping: _mapping(),
        targetRecordId: 'invoice-01',
        expectedTargetRevision: 3,
        scope: _scope,
        sourceSchemaVersion: 4,
      ),
    ],
  );
  final authorization = _Authorization();
  final bindingRevision = _BindingRevision();
  final executor = LocalDataMappingExecutor(
    transactions: transactions,
    adapter: adapter,
  );
  final refresh = LocalDataMappingLiveSourceRefresh(
    executor: executor,
    resolver: resolver,
    authorization: authorization,
    bindingRevision: bindingRevision,
  );
  return _Fixture(
    directory: directory,
    database: database,
    transactions: transactions,
    adapter: adapter,
    resolver: resolver,
    authorization: authorization,
    bindingRevision: bindingRevision,
    refresh: refresh,
  );
}

void main() {
  setUpAll(sqfliteFfiInit);

  test(
    'S074-NATIVE06 exact-scope live source changes refresh targets in caller transaction',
    () async {
      final fixture = await _openFixture();
      addTearDown(() async {
        await fixture.transactions.close();
        await fixture.directory.delete(recursive: true);
      });

      final result = await fixture.transactions.runRetryingWrite(
        (transaction) => fixture.refresh.refreshWithin(
          transaction,
          _sourceChange(),
        ),
      );

      expect(result.executions, hasLength(1));
      expect(result.executions.single.targetRevision, 4);
      expect(fixture.adapter.targetValues, {'customerName': 'Updated customer'});
      expect(fixture.adapter.updateCalls, 1);
      expect(fixture.bindingRevision.results, hasLength(1));
      expect(
        fixture.bindingRevision.transactions.single,
        same(fixture.resolver.lastTransaction),
      );
      expect(fixture.resolver.lastTransaction, same(fixture.authorization.lastTransaction));
      expect(fixture.adapter.transactions, isNotEmpty);
      expect(
        fixture.adapter.transactions.every(
          (transaction) => identical(transaction, fixture.resolver.lastTransaction),
        ),
        isTrue,
      );
    },
  );

  test(
    'S074-NATIVE29 multiple exact targets advance each binding after its update',
    () async {
      final fixture = await _openFixture(
        targets: [
          LocalDataMappingLiveSourceTarget(
            mapping: _mapping(),
            targetRecordId: 'invoice-01',
            expectedTargetRevision: 3,
            scope: _scope,
            sourceSchemaVersion: 4,
          ),
          LocalDataMappingLiveSourceTarget(
            mapping: _mapping(),
            targetRecordId: 'invoice-02',
            expectedTargetRevision: 3,
            scope: _scope,
            sourceSchemaVersion: 4,
          ),
        ],
      );
      addTearDown(() async {
        await fixture.transactions.close();
        await fixture.directory.delete(recursive: true);
      });
      // The adapter fixture models the second authorized target with the same
      // exact projection and revision contract as the first.
      fixture.adapter.allowSecondTarget = true;
      final result = await fixture.transactions.runRetryingWrite(
        (transaction) => fixture.refresh.refreshWithin(
          transaction,
          _sourceChange(),
        ),
      );
      expect(result.executions, hasLength(2));
      expect(fixture.bindingRevision.results, hasLength(2));
      expect(
        fixture.bindingRevision.transactions.every(
          (transaction) => identical(transaction, fixture.resolver.lastTransaction),
        ),
        isTrue,
      );
    },
  );

  test(
    'S074-NATIVE30 binding revision failure aborts the enclosing live refresh transaction',
    () async {
      final fixture = await _openFixture();
      addTearDown(() async {
        await fixture.transactions.close();
        await fixture.directory.delete(recursive: true);
      });
      await fixture.database.execute(
        'CREATE TABLE binding_revision_probe (value INTEGER NOT NULL)',
      );
      fixture.bindingRevision.fail = true;
      await expectLater(
        fixture.transactions.runRetryingWrite((transaction) async {
          await transaction.insert('binding_revision_probe', {'value': 1});
          return fixture.refresh.refreshWithin(transaction, _sourceChange());
        }),
        throwsA(isA<LocalDataMappingLiveSourceRefreshException>()),
      );
      final rows = await fixture.database.query('binding_revision_probe');
      expect(rows, isEmpty);
      expect(fixture.adapter.updateCalls, 1);
      expect(fixture.bindingRevision.results, hasLength(1));
    },
  );

  test(
    'S074-NATIVE07 stale scope schema revision and actor identity fail closed',
    () async {
      final wrongScope = await _openFixture(
        targets: [
          LocalDataMappingLiveSourceTarget(
            mapping: _mapping(),
            targetRecordId: 'invoice-01',
            expectedTargetRevision: 3,
            scope: const RecordScope(
              organizationId: 'other-org',
              companyId: 's074-live-company',
              branchId: 's074-live-branch',
            ),
            sourceSchemaVersion: 4,
          ),
        ],
      );
      addTearDown(() async {
        await wrongScope.transactions.close();
        await wrongScope.directory.delete(recursive: true);
      });
      await expectLater(
        wrongScope.transactions.runRetryingWrite(
          (transaction) => wrongScope.refresh.refreshWithin(
            transaction,
            _sourceChange(),
          ),
        ),
        throwsA(
          isA<LocalDataMappingLiveSourceRefreshException>().having(
            (error) => error.code,
            'code',
            'DATA_MAPPING_SCOPE_MISMATCH',
          ),
        ),
      );
      expect(wrongScope.adapter.updateCalls, 0);

      final wrongSchema = await _openFixture(
        targets: [
          LocalDataMappingLiveSourceTarget(
            mapping: _mapping(),
            targetRecordId: 'invoice-01',
            expectedTargetRevision: 3,
            scope: _scope,
            sourceSchemaVersion: 3,
          ),
        ],
      );
      addTearDown(() async {
        await wrongSchema.transactions.close();
        await wrongSchema.directory.delete(recursive: true);
      });
      await expectLater(
        wrongSchema.transactions.runRetryingWrite(
          (transaction) => wrongSchema.refresh.refreshWithin(
            transaction,
            _sourceChange(),
          ),
        ),
        throwsA(isA<LocalDataMappingLiveSourceRefreshException>()),
      );
      expect(wrongSchema.adapter.updateCalls, 0);

      final staleSource = await _openFixture();
      addTearDown(() async {
        await staleSource.transactions.close();
        await staleSource.directory.delete(recursive: true);
      });
      await expectLater(
        staleSource.transactions.runRetryingWrite(
          (transaction) => staleSource.refresh.refreshWithin(
            transaction,
            _sourceChange(revision: 7),
          ),
        ),
        throwsA(isA<LocalDataMappingException>()),
      );
      expect(staleSource.adapter.updateCalls, 0);

      final staleTarget = await _openFixture(
        targets: [
          LocalDataMappingLiveSourceTarget(
            mapping: _mapping(),
            targetRecordId: 'invoice-01',
            expectedTargetRevision: 2,
            scope: _scope,
            sourceSchemaVersion: 4,
          ),
        ],
      );
      addTearDown(() async {
        await staleTarget.transactions.close();
        await staleTarget.directory.delete(recursive: true);
      });
      await expectLater(
        staleTarget.transactions.runRetryingWrite(
          (transaction) => staleTarget.refresh.refreshWithin(
            transaction,
            _sourceChange(),
          ),
        ),
        throwsA(isA<LocalDataMappingException>()),
      );
      expect(staleTarget.adapter.updateCalls, 0);

      final missingTarget = await _openFixture(
        targets: [
          LocalDataMappingLiveSourceTarget(
            mapping: _mapping(),
            targetRecordId: 'invoice-missing',
            expectedTargetRevision: 3,
            scope: _scope,
            sourceSchemaVersion: 4,
          ),
        ],
      );
      addTearDown(() async {
        await missingTarget.transactions.close();
        await missingTarget.directory.delete(recursive: true);
      });
      await expectLater(
        missingTarget.transactions.runRetryingWrite(
          (transaction) => missingTarget.refresh.refreshWithin(
            transaction,
            _sourceChange(),
          ),
        ),
        throwsA(isA<LocalDataMappingException>()),
      );
      expect(missingTarget.adapter.updateCalls, 0);

      final denied = await _openFixture();
      addTearDown(() async {
        await denied.transactions.close();
        await denied.directory.delete(recursive: true);
      });
      denied.authorization.allow = false;
      await expectLater(
        denied.transactions.runRetryingWrite(
          (transaction) => denied.refresh.refreshWithin(
            transaction,
            _sourceChange(),
          ),
        ),
        throwsA(isA<LocalDataMappingLiveSourceRefreshException>()),
      );
      expect(denied.resolver.lastTransaction, isNull);
      expect(denied.adapter.updateCalls, 0);

      denied.authorization.allow = true;
      await expectLater(
        denied.transactions.runRetryingWrite(
          (transaction) => denied.refresh.refreshWithin(
            transaction,
            _sourceChange(
              event: _eventEnvelope(actorUserId: 's074-other-user-01'),
            ),
          ),
        ),
        throwsA(isA<LocalDataMappingLiveSourceRefreshException>()),
      );
      expect(denied.resolver.lastTransaction, isNull);
      expect(denied.adapter.updateCalls, 0);
    },
  );

  test(
    'S074-NATIVE08 snapshot mappings and unrelated source fields do not refresh',
    () async {
      final snapshot = await _openFixture(
        targets: [
          LocalDataMappingLiveSourceTarget(
            mapping: _mapping(
              semantics: 'snapshot',
              refresh: 'onReferenceSelection',
            ),
            targetRecordId: 'invoice-01',
            expectedTargetRevision: 3,
            scope: _scope,
            sourceSchemaVersion: 4,
          ),
        ],
      );
      addTearDown(() async {
        await snapshot.transactions.close();
        await snapshot.directory.delete(recursive: true);
      });
      await expectLater(
        snapshot.transactions.runRetryingWrite(
          (transaction) => snapshot.refresh.refreshWithin(
            transaction,
            _sourceChange(),
          ),
        ),
        throwsA(
          isA<LocalDataMappingLiveSourceRefreshException>().having(
            (error) => error.code,
            'code',
            'DATA_MAPPING_INVALID',
          ),
        ),
      );
      expect(snapshot.adapter.updateCalls, 0);

      final unrelated = await _openFixture();
      addTearDown(() async {
        await unrelated.transactions.close();
        await unrelated.directory.delete(recursive: true);
      });
      final result = await unrelated.transactions.runRetryingWrite(
        (transaction) => unrelated.refresh.refreshWithin(
          transaction,
          _sourceChange(changedFields: const ['address']),
        ),
      );
      expect(result.executions, isEmpty);
      expect(unrelated.adapter.updateCalls, 0);
    },
  );

  test(
    'S074-NATIVE09 malformed event and duplicate targets fail before writes',
    () async {
      expect(
        () => _sourceChange(
          event: _eventEnvelope(kind: LocalLifecycleEventKind.recordCreated),
        ),
        throwsA(isA<LocalDataMappingLiveSourceRefreshException>()),
      );

      final duplicate = await _openFixture(
        targets: [
          LocalDataMappingLiveSourceTarget(
            mapping: _mapping(),
            targetRecordId: 'invoice-01',
            expectedTargetRevision: 3,
            scope: _scope,
            sourceSchemaVersion: 4,
          ),
          LocalDataMappingLiveSourceTarget(
            mapping: _mapping(),
            targetRecordId: 'invoice-01',
            expectedTargetRevision: 3,
            scope: _scope,
            sourceSchemaVersion: 4,
          ),
        ],
      );
      addTearDown(() async {
        await duplicate.transactions.close();
        await duplicate.directory.delete(recursive: true);
      });
      await expectLater(
        duplicate.transactions.runRetryingWrite(
          (transaction) => duplicate.refresh.refreshWithin(
            transaction,
            _sourceChange(),
          ),
        ),
        throwsA(isA<LocalDataMappingLiveSourceRefreshException>()),
      );
      expect(duplicate.adapter.updateCalls, 0);
    },
  );
}
