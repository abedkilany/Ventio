// Explicit S074 mapping activation and source bindings. Authored source only;
// every identity below is NOT_RUN under the active verification hold.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common/sqlite_api.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/identity/local_identity_repository.dart';
import 'package:ventio_native_client/src/local_data/local_store_transaction.dart';
import 'package:ventio_native_client/src/records/local_data_mapping_executor.dart';
import 'package:ventio_native_client/src/records/local_data_mapping_live_source_refresh.dart';
import 'package:ventio_native_client/src/records/local_data_mapping_reference_binding_repository.dart';
import 'package:ventio_native_client/src/records/local_record_models.dart';

const _moduleId = 'com.example.s074_bindings';
const _scope = RecordScope(
  organizationId: 's074-bind-org',
  companyId: 's074-bind-company',
  branchId: 's074-bind-branch',
);
const _otherScope = RecordScope(
  organizationId: 's074-other-org',
  companyId: 's074-other-company',
  branchId: 's074-other-branch',
);
const _ownerName = 's074_binding_owner';
const _ownerPassword = 'S074-binding-owner-password';

DataMappingDefinition _mapping({
  String id = 'live_copy',
  String semantics = 'live',
  String refresh = 'onSourceChange',
}) =>
    DataMappingDefinition.fromJson({
      'id': id,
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

LocalDataMappingExecutionResult _selection({
  String mappingId = 'live_copy',
  String targetId = 'invoice-01',
  String sourceId = 'customer-01',
  int revision = 4,
}) => LocalDataMappingExecutionResult(
  mappingId: mappingId,
  targetModuleId: _moduleId,
  targetDocTypeName: 'Invoice',
  targetRecordId: targetId,
  targetRevision: revision,
  referenceRecordId: sourceId,
  copiedFieldNames: const ['customerName'],
  trigger: LocalDataMappingRefreshTrigger.referenceSelection,
);

LocalDataMappingSourceChangeEvent _sourceChange({
  RecordScope scope = _scope,
  String sourceId = 'customer-01',
  int sourceSchemaVersion = 4,
  String actorUserId = 's074-bind-actor',
}) => LocalDataMappingSourceChangeEvent(
  event: LocalLifecycleEventEnvelope(
    logicalEventId: 's074-bind-event-01',
    correlationId: 's074-bind-correlation-01',
    kind: LocalLifecycleEventKind.recordUpdated,
    actorUserId: actorUserId,
    target: LocalLifecycleEventTarget(
      organizationId: scope.organizationId,
      companyId: scope.companyId,
      branchId: scope.branchId,
      moduleId: _moduleId,
      docTypeName: 'Customer',
      recordId: sourceId,
    ),
  ),
  sourceSchemaVersion: sourceSchemaVersion,
  sourceRevision: 8,
  changedFieldNames: const ['displayName'],
);

class _Identity implements LocalOperationAuthorizationPort {
  _Identity(this.session);
  LocalWorkspaceSession session;
  void Function()? afterPermission;
  final Set<String> revokedPermissions = {};

  @override
  LocalWorkspaceSession? get authenticatedLocalSession => session;

  @override
  Future<void> requireLocalPermissionWithin(
    DatabaseExecutor executor,
    String permission,
  ) async {
    await executor.rawQuery('SELECT 1');
    afterPermission?.call();
    if (revokedPermissions.contains(permission) ||
        (!session.permissions.contains('*') &&
            !session.permissions.contains(permission))) {
      throw StateError('permission denied');
    }
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Adapter implements LocalDataMappingTransactionPort {
  final Map<String, int> targetRevisions = {};
  final Map<String, Object?> referenceByTarget = {};
  final List<Transaction> transactions = [];
  int currentSourceSchemaVersion = 4;
  int currentTargetSchemaVersion = 2;

  void putTarget(String targetId, {required int revision, Object? sourceId}) {
    targetRevisions[targetId] = revision;
    referenceByTarget[targetId] = sourceId;
  }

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
      schemaVersionsByAlias: {
        'invoice': currentTargetSchemaVersion,
        'customer': currentSourceSchemaVersion,
      },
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
    if (moduleId != _moduleId ||
        !_sameScope(scope, _scope) ||
        docTypeName != 'Invoice' ||
        !targetRevisions.containsKey(recordId)) {
      return null;
    }
    return LocalDataMappingProjection(
      moduleId: moduleId,
      docTypeName: docTypeName,
      recordId: recordId,
      scope: scope,
      schemaVersion: 2,
      revision: targetRevisions[recordId]!,
      values: {
        for (final field in fieldNames)
          if (field == 'customer') field: referenceByTarget[recordId],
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
  }) async => null;

  bool _sameScope(RecordScope left, RecordScope right) =>
      left.organizationId == right.organizationId &&
      left.companyId == right.companyId &&
      left.branchId == right.branchId;
}

class _Fixture {
  const _Fixture({
    required this.directory,
    required this.identityStore,
    required this.database,
    required this.transactions,
    required this.identity,
    required this.adapter,
    required this.repository,
  });

  final Directory directory;
  final LocalExtensionStore identityStore;
  final Database database;
  final LocalStoreTransactionCoordinator transactions;
  final _Identity identity;
  final _Adapter adapter;
  final LocalDataMappingReferenceBindingRepository repository;

  Future<T> write<T>(Future<T> Function(Transaction transaction) action) =>
      transactions.runRetryingWrite(action);

  Future<void> close() async {
    await transactions.close();
    await identityStore.close();
    await directory.delete(recursive: true);
  }
}

Future<_Fixture> _openFixture() async {
  final directory = await Directory.systemTemp.createTemp('s074_bindings_');
  final identityStore = await LocalExtensionStore.open(
    factory: databaseFactoryFfiNoIsolate,
    path: '${directory.path}${Platform.pathSeparator}identity.sqlite3',
    enforceLocalIdentity: true,
    singleInstance: false,
  );
  await identityStore.createLocalWorkspace(
    workspaceName: 'S074 binding fixture',
    ownerDisplayName: 'S074 Owner',
    username: _ownerName,
    password: _ownerPassword,
  );
  final session = await identityStore.authenticateLocalOwner(
    username: _ownerName,
    password: _ownerPassword,
  );
  final path = '${directory.path}${Platform.pathSeparator}bindings.sqlite3';
  final database = await databaseFactoryFfiNoIsolate.openDatabase(
    path,
    options: OpenDatabaseOptions(version: 1, singleInstance: false),
  );
  final transactions = LocalStoreTransactionCoordinator(database, path);
  final identity = _Identity(session!);
  final adapter = _Adapter();
  final repository = LocalDataMappingReferenceBindingRepository(
    transactions: transactions,
    identity: identity,
    adapter: adapter,
  );
  await transactions.runRetryingWrite(
    (transaction) => LocalDataMappingReferenceBindingRepository.createTables(transaction),
  );
  return _Fixture(
    directory: directory,
    identityStore: identityStore,
    database: database,
    transactions: transactions,
    identity: identity,
    adapter: adapter,
    repository: repository,
  );
}

void main() {
  setUpAll(sqfliteFfiInit);

  test(
    'S074-NATIVE16 draft definitions remain inactive until explicit validated activation',
    () async {
      final fixture = await _openFixture();
      addTearDown(fixture.close);
      await expectLater(
        fixture.write(
          (transaction) => fixture.repository.activeMappingWithin(
            transaction,
            moduleId: _moduleId,
            docTypeName: 'Invoice',
            mappingId: 'live_copy',
            scope: _scope,
          ),
        ),
        throwsA(
          isA<LocalDataMappingBindingException>().having(
            (error) => error.code,
            'code',
            'DATA_MAPPING_INACTIVE',
          ),
        ),
      );
      await fixture.write(
        (transaction) => fixture.repository.activateWithin(
          transaction,
          mapping: _mapping(
            semantics: 'snapshot',
            refresh: 'onReferenceSelection',
          ),
          scope: _scope,
        ),
      );
      final active = await fixture.write(
        (transaction) => fixture.repository.activeMappingWithin(
          transaction,
          moduleId: _moduleId,
          docTypeName: 'Invoice',
          mappingId: 'live_copy',
          scope: _scope,
        ),
      );
      expect(
        active.toJson(),
        _mapping(
          semantics: 'snapshot',
          refresh: 'onReferenceSelection',
        ).toJson(),
      );
      expect(
        await fixture.write(
          (transaction) => fixture.repository.listActiveWithin(
            transaction,
            moduleId: _moduleId,
            docTypeName: 'Invoice',
            scope: _scope,
          ),
        ),
        hasLength(1),
      );
      fixture.adapter.putTarget(
        'invoice-01',
        revision: 4,
        sourceId: 'customer-01',
      );
      await fixture.write(
        (transaction) => fixture.repository.recordReferenceSelectionWithin(
          transaction,
          scope: _scope,
          selection: _selection(),
          sourceSchemaVersion: 4,
        ),
      );
      expect(
        await fixture.write(
          (transaction) => fixture.repository.resolveActiveTargetsWithin(
            transaction,
            _sourceChange(),
          ),
        ),
        isEmpty,
      );
    },
  );

  test(
    'S074-NATIVE17 only successful selection binds and a new selection replaces the exact target binding',
    () async {
      final fixture = await _openFixture();
      addTearDown(fixture.close);
      fixture.adapter.putTarget(
        'invoice-01',
        revision: 4,
        sourceId: 'customer-01',
      );
      await fixture.write(
        (transaction) => fixture.repository.activateWithin(
          transaction,
          mapping: _mapping(),
          scope: _scope,
        ),
      );
      await fixture.write(
        (transaction) => fixture.repository.recordReferenceSelectionWithin(
          transaction,
          scope: _scope,
          selection: _selection(),
          sourceSchemaVersion: 4,
        ),
      );
      fixture.adapter.putTarget(
        'invoice-01',
        revision: 5,
        sourceId: 'customer-02',
      );
      await fixture.write(
        (transaction) => fixture.repository.recordReferenceSelectionWithin(
          transaction,
          scope: _scope,
          selection: _selection(sourceId: 'customer-02', revision: 5),
          sourceSchemaVersion: 4,
        ),
      );
      final oldSource = await fixture.write(
        (transaction) => fixture.repository.resolveActiveTargetsWithin(
          transaction,
          _sourceChange(sourceId: 'customer-01'),
        ),
      );
      final currentSource = await fixture.write(
        (transaction) => fixture.repository.resolveActiveTargetsWithin(
          transaction,
          _sourceChange(sourceId: 'customer-02'),
        ),
      );
      expect(oldSource, isEmpty);
      expect(currentSource, hasLength(1));
      expect(currentSource.single.targetRecordId, 'invoice-01');
      expect(currentSource.single.expectedTargetRevision, 5);
      fixture.adapter.putTarget(
        'invoice-01',
        revision: 6,
      );
      expect(
        await fixture.write(
          (transaction) => fixture.repository.removeReferenceBindingWithin(
            transaction,
            moduleId: _moduleId,
            docTypeName: 'Invoice',
            mappingId: 'live_copy',
            targetRecordId: 'invoice-01',
            scope: _scope,
            expectedTargetRevision: 6,
          ),
        ),
        isTrue,
      );
      expect(
        await fixture.write(
          (transaction) => fixture.repository.resolveActiveTargetsWithin(
            transaction,
            _sourceChange(sourceId: 'customer-02'),
          ),
        ),
        isEmpty,
      );
      expect(
        fixture.adapter.transactions.every(
          (transaction) => transaction is Transaction,
        ),
        isTrue,
      );
    },
  );

  test(
    'S074-NATIVE18 live resolution is scoped to the current workspace, tenant, and exact source identity',
    () async {
      final fixture = await _openFixture();
      addTearDown(fixture.close);
      fixture.adapter.putTarget(
        'invoice-01',
        revision: 4,
        sourceId: 'customer-01',
      );
      await fixture.write(
        (transaction) => fixture.repository.activateWithin(
          transaction,
          mapping: _mapping(),
          scope: _scope,
        ),
      );
      await fixture.write(
        (transaction) => fixture.repository.recordReferenceSelectionWithin(
          transaction,
          scope: _scope,
          selection: _selection(),
          sourceSchemaVersion: 4,
        ),
      );
      expect(
        await fixture.write(
          (transaction) => fixture.repository.resolveActiveTargetsWithin(
            transaction,
            _sourceChange(scope: _otherScope),
          ),
        ),
        isEmpty,
      );
      final otherWorkspace = await LocalExtensionStore.open(
        factory: databaseFactoryFfiNoIsolate,
        path: '${fixture.directory.path}${Platform.pathSeparator}other.sqlite3',
        enforceLocalIdentity: true,
        singleInstance: false,
      );
      addTearDown(otherWorkspace.close);
      await otherWorkspace.createLocalWorkspace(
        workspaceName: 'Separate S074 workspace',
        ownerDisplayName: 'Separate Owner',
        username: 's074_binding_other',
        password: 'S074-other-owner-password',
      );
      fixture.identity.session = (await otherWorkspace.authenticateLocalOwner(
        username: 's074_binding_other',
        password: 'S074-other-owner-password',
      ))!;
      expect(
        await fixture.write(
          (transaction) => fixture.repository.resolveActiveTargetsWithin(
            transaction,
            _sourceChange(),
          ),
        ),
        isEmpty,
      );
      expect(fixture.adapter.transactions, isNotEmpty);
    },
  );

  test(
    'S074-NATIVE19 malformed activation, duplicate targets, and more than 100 bindings fail closed',
    () async {
      final fixture = await _openFixture();
      addTearDown(fixture.close);
      fixture.adapter.putTarget(
        'invoice-01',
        revision: 4,
        sourceId: 'customer-01',
      );
      await fixture.write(
        (transaction) => fixture.repository.activateWithin(
          transaction,
          mapping: _mapping(),
          scope: _scope,
        ),
      );
      await fixture.write(
        (transaction) => fixture.repository.recordReferenceSelectionWithin(
          transaction,
          scope: _scope,
          selection: _selection(),
          sourceSchemaVersion: 4,
        ),
      );
      await fixture.write(
        (transaction) => transaction.update(
          localDataMappingActivationsTableName,
          {'mapping_json': '{malformed'},
          where: 'mapping_id = ?',
          whereArgs: const ['live_copy'],
        ),
      );
      await expectLater(
        fixture.write(
          (transaction) => fixture.repository.resolveActiveTargetsWithin(
            transaction,
            _sourceChange(),
          ),
        ),
        throwsA(isA<LocalDataMappingBindingException>()),
      );

      final duplicate = await _openFixture();
      addTearDown(duplicate.close);
      duplicate.adapter.putTarget(
        'invoice-01',
        revision: 4,
        sourceId: 'customer-01',
      );
      await duplicate.write(
        (transaction) => duplicate.repository.activateWithin(
          transaction,
          mapping: _mapping(id: 'live_copy'),
          scope: _scope,
        ),
      );
      await duplicate.write(
        (transaction) => duplicate.repository.recordReferenceSelectionWithin(
          transaction,
          scope: _scope,
          selection: _selection(),
          sourceSchemaVersion: 4,
        ),
      );
      await duplicate.write(
        (transaction) => duplicate.repository.activateWithin(
          transaction,
          mapping: _mapping(id: 'second_live_copy'),
          scope: _scope,
        ),
      );
      await duplicate.write(
        (transaction) => duplicate.repository.recordReferenceSelectionWithin(
          transaction,
          scope: _scope,
          selection: _selection(mappingId: 'second_live_copy'),
          sourceSchemaVersion: 4,
        ),
      );
      await expectLater(
        duplicate.write(
          (transaction) => duplicate.repository.resolveActiveTargetsWithin(
            transaction,
            _sourceChange(),
          ),
        ),
        throwsA(isA<LocalDataMappingBindingException>()),
      );

      final bounded = await _openFixture();
      addTearDown(bounded.close);
      await bounded.write(
        (transaction) => bounded.repository.activateWithin(
          transaction,
          mapping: _mapping(),
          scope: _scope,
        ),
      );
      await bounded.write((transaction) async {
        for (var index = 0;
            index <= maxLocalDataMappingReferenceBindings;
            index++) {
          final targetId = 'invoice-$index';
          bounded.adapter.putTarget(
            targetId,
            revision: 1,
            sourceId: 'customer-01',
          );
          await bounded.repository.recordReferenceSelectionWithin(
            transaction,
            scope: _scope,
            selection: _selection(targetId: targetId, revision: 1),
            sourceSchemaVersion: 4,
          );
        }
      });
      await expectLater(
        bounded.write(
          (transaction) => bounded.repository.resolveActiveTargetsWithin(
            transaction,
            _sourceChange(),
          ),
        ),
        throwsA(
          isA<LocalDataMappingBindingException>().having(
            (error) => error.code,
            'code',
            'DATA_MAPPING_TARGET_LIMIT',
          ),
        ),
      );
    },
  );

  test(
    'S074-NATIVE20 deactivation removes live access and stale source schema or target revision is rejected',
    () async {
      final fixture = await _openFixture();
      addTearDown(fixture.close);
      fixture.adapter.putTarget(
        'invoice-01',
        revision: 4,
        sourceId: 'customer-01',
      );
      await fixture.write(
        (transaction) => fixture.repository.activateWithin(
          transaction,
          mapping: _mapping(),
          scope: _scope,
        ),
      );
      await fixture.write(
        (transaction) => fixture.repository.recordReferenceSelectionWithin(
          transaction,
          scope: _scope,
          selection: _selection(),
          sourceSchemaVersion: 4,
        ),
      );
      await expectLater(
        fixture.write(
          (transaction) => fixture.repository.resolveActiveTargetsWithin(
            transaction,
            _sourceChange(sourceSchemaVersion: 5),
          ),
        ),
        throwsA(isA<LocalDataMappingBindingException>()),
      );
      fixture.adapter.putTarget(
        'invoice-01',
        revision: 5,
        sourceId: 'customer-01',
      );
      await expectLater(
        fixture.write(
          (transaction) => fixture.repository.resolveActiveTargetsWithin(
            transaction,
            _sourceChange(),
          ),
        ),
        throwsA(isA<LocalDataMappingBindingException>()),
      );
      expect(
        await fixture.write(
          (transaction) => fixture.repository.deactivateWithin(
            transaction,
            moduleId: _moduleId,
            docTypeName: 'Invoice',
            mappingId: 'live_copy',
            scope: _scope,
          ),
        ),
        isTrue,
      );
      expect(
        await fixture.write(
          (transaction) => fixture.repository.resolveActiveTargetsWithin(
            transaction,
            _sourceChange(),
          ),
        ),
        isEmpty,
      );
    },
  );

  test(
    'S074-NATIVE37 live resolution rejects source schema changed after selection',
    () async {
      final fixture = await _openFixture();
      addTearDown(fixture.close);
      fixture.adapter.putTarget(
        'invoice-01',
        revision: 4,
        sourceId: 'customer-01',
      );
      await fixture.write(
        (transaction) => fixture.repository.activateWithin(
          transaction,
          mapping: _mapping(),
          scope: _scope,
        ),
      );
      await fixture.write(
        (transaction) => fixture.repository.recordReferenceSelectionWithin(
          transaction,
          scope: _scope,
          selection: _selection(),
          sourceSchemaVersion: 4,
        ),
      );

      fixture.adapter.currentSourceSchemaVersion = 5;
      await expectLater(
        fixture.write(
          (transaction) => fixture.repository.resolveActiveTargetsWithin(
            transaction,
            _sourceChange(sourceSchemaVersion: 4),
          ),
        ),
        throwsA(
          isA<LocalDataMappingBindingException>().having(
            (error) => error.code,
            'code',
            'DATA_MAPPING_STALE_SOURCE',
          ),
        ),
      );
    },
  );

  test(
    'S074-NATIVE38 revoked read or update permission blocks live refresh reauthorization',
    () async {
      final fixture = await _openFixture();
      addTearDown(fixture.close);
      final event = _sourceChange(
        actorUserId: fixture.identity.session.userId,
      );

      for (final permission in [
        'platform.records.read',
        'platform.records.update',
      ]) {
        fixture.identity.revokedPermissions
          ..clear()
          ..add(permission);
        await expectLater(
          fixture.write(
            (transaction) => fixture.repository.reauthorizeWithin(
              transaction,
              event,
            ),
          ),
          throwsA(
            isA<LocalDataMappingBindingException>().having(
              (error) => error.code,
              'code',
              'DATA_MAPPING_EVENT_UNAUTHORIZED',
            ),
          ),
        );
      }
    },
  );

  test(
    'S074-NATIVE28 a semantic no-op may keep the same target revision when advancing a live binding',
    () async {
      final fixture = await _openFixture();
      addTearDown(fixture.close);
      fixture.adapter.putTarget(
        'invoice-01',
        revision: 4,
        sourceId: 'customer-01',
      );
      await fixture.write(
        (transaction) => fixture.repository.activateWithin(
          transaction,
          mapping: _mapping(),
          scope: _scope,
        ),
      );
      await fixture.write(
        (transaction) => fixture.repository.recordReferenceSelectionWithin(
          transaction,
          scope: _scope,
          selection: _selection(),
          sourceSchemaVersion: 4,
        ),
      );
      await fixture.write(
        (transaction) => fixture.repository.recordMappingRefreshWithin(
          transaction,
          scope: _scope,
          result: LocalDataMappingExecutionResult(
            mappingId: 'live_copy',
            targetModuleId: _moduleId,
            targetDocTypeName: 'Invoice',
            targetRecordId: 'invoice-01',
            targetRevision: 4,
            referenceRecordId: 'customer-01',
            copiedFieldNames: const ['customerName'],
            trigger: LocalDataMappingRefreshTrigger.sourceChange,
          ),
          sourceSchemaVersion: 4,
        ),
      );
      final resolved = await fixture.write(
        (transaction) => fixture.repository.resolveActiveTargetsWithin(
          transaction,
          _sourceChange(),
        ),
      );
      expect(resolved.single.expectedTargetRevision, 4);
    },
  );

  test(
    'S074-NATIVE35 source-change reauthorization rejects an actor that differs from current identity',
    () async {
      final fixture = await _openFixture();
      addTearDown(fixture.close);
      await expectLater(
        fixture.write(
          (transaction) => fixture.repository.reauthorizeWithin(
            transaction,
            _sourceChange(actorUserId: 's074-other-actor'),
          ),
        ),
        throwsA(
          isA<LocalDataMappingBindingException>().having(
            (error) => error.code,
            'code',
            'DATA_MAPPING_EVENT_UNAUTHORIZED',
          ),
        ),
      );
      await fixture.write(
        (transaction) => fixture.repository.reauthorizeWithin(
          transaction,
          _sourceChange(actorUserId: fixture.identity.session.userId),
        ),
      );
    },
  );

  test(
    'S074-NATIVE36 a local identity switch during transaction permission revalidation fails closed',
    () async {
      final fixture = await _openFixture();
      addTearDown(fixture.close);
      final otherWorkspace = await LocalExtensionStore.open(
        factory: databaseFactoryFfiNoIsolate,
        path: '${fixture.directory.path}${Platform.pathSeparator}switch.sqlite3',
        enforceLocalIdentity: true,
        singleInstance: false,
      );
      addTearDown(otherWorkspace.close);
      await otherWorkspace.createLocalWorkspace(
        workspaceName: 'Switch S074 workspace',
        ownerDisplayName: 'Switch Owner',
        username: 's074_binding_switch',
        password: 'S074-switch-owner-password',
      );
      final switched = (await otherWorkspace.authenticateLocalOwner(
        username: 's074_binding_switch',
        password: 'S074-switch-owner-password',
      ))!;
      final event = _sourceChange(
        actorUserId: fixture.identity.session.userId,
      );
      fixture.identity.afterPermission = () {
        fixture.identity.session = switched;
      };
      await expectLater(
        fixture.write(
          (transaction) => fixture.repository.reauthorizeWithin(
            transaction,
            event,
          ),
        ),
        throwsA(
          isA<LocalDataMappingBindingException>().having(
            (error) => error.code,
            'code',
            'DATA_MAPPING_EVENT_UNAUTHORIZED',
          ),
        ),
      );
    },
  );
}
