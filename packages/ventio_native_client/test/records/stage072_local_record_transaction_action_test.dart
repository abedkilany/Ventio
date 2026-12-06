// S072 workflow transaction bridge source cases. Authored, NOT_RUN by request.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common/sqlite_api.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/identity/local_identity_repository.dart';
import 'package:ventio_native_client/src/local_data/local_store_transaction.dart';
import 'package:ventio_native_client/src/records/local_condition_action_models.dart';
import 'package:ventio_native_client/src/records/local_condition_action_repository.dart';
import 'package:ventio_native_client/src/records/local_numbering_repository.dart';
import 'package:ventio_native_client/src/records/local_record_field_permissions_repository.dart';
import 'package:ventio_native_client/src/records/local_record_permissions_repository.dart';
import 'package:ventio_native_client/src/records/local_record_repository.dart';
import 'package:ventio_native_client/src/schema/local_schema_repository.dart';

const _module = 'com.example.s072_workflow_tx';
const _username = 's072_workflow_owner';
const _password = 'S072-workflow-owner-password';
const _scope = RecordScope(
  organizationId: 'workflow-org',
  companyId: 'workflow-company',
  branchId: 'workflow-branch',
);
const _clock = _fixedClock;

DateTime _fixedClock() => DateTime.utc(2026, 1, 2, 3, 4, 5);

Map<String, dynamic> _assetDefinition() => {
  'name': 'Asset',
  'moduleId': _module,
  'schemaVersion': 1,
  'kind': 'operational',
  'label': 'Asset',
  'labelKey': 'extension.com_example_s072_workflow_tx.asset.title',
  'operations': ['read', 'create', 'update', 'delete'],
  'permissions': {
    'read': 'extension.com_example_s072_workflow_tx.asset.read',
    'create': 'extension.com_example_s072_workflow_tx.asset.create',
    'update': 'extension.com_example_s072_workflow_tx.asset.update',
    'delete': 'extension.com_example_s072_workflow_tx.asset.delete',
  },
  'fields': [
    {
      'name': 'name',
      'type': 'text',
      'required': true,
      'maxLength': 120,
      'label': 'Name',
      'labelKey': 'extension.com_example_s072_workflow_tx.asset.name',
    },
    {
      'name': 'amount',
      'type': 'integer',
      'required': true,
      'label': 'Amount',
      'labelKey': 'extension.com_example_s072_workflow_tx.asset.amount',
    },
  ],
  'ui': {
    'listColumns': ['name', 'amount'],
    'formFields': ['name', 'amount'],
    'detailFields': ['name', 'amount'],
  },
};

ConditionActionGraph _setAmountGraph() => ConditionActionGraph.fromJson({
  'version': 1,
  'entry': 'update',
  'nodes': [
    {
      'id': 'update',
      'kind': 'action',
      'action': {
        'kind': 'setField',
        'target': BusinessRuleFieldReference(
          recordAlias: 'asset',
          moduleId: _module,
          docTypeName: 'Asset',
          fieldName: 'amount',
        ).toJson(),
        'value': const BusinessRuleLiteralExpression(
          BusinessRuleValueType.integer,
          9,
        ).toJson(),
        'permission': 'extension.com_example_s072_workflow_tx.asset.update',
      },
      'next': 'done',
    },
    {'id': 'done', 'kind': 'end'},
  ],
});

WorkflowTransitionDefinition _transition() => WorkflowTransitionDefinition(
  id: 'submit',
  fromStateId: 'draft',
  toStateId: 'submitted',
  requiredRoleIds: const ['owner'],
  actionGraphId: 'workflow_asset_update',
  actionGraphVersion: 1,
);

WorkflowInstanceReference _reference({
  required String state,
  required int revision,
  required String recordId,
}) => WorkflowInstanceReference(
  instanceId: 'workflow_instance_1',
  workflowId: 'asset_flow',
  workflowVersion: 1,
  stateId: state,
  revision: revision,
  moduleId: _module,
  docTypeName: 'Asset',
  recordId: recordId,
  organizationId: _scope.organizationId,
  companyId: _scope.companyId,
  branchId: _scope.branchId,
);

class _Fixture {
  const _Fixture(this.directory, this.path, this.recordId);
  final Directory directory;
  final String path;
  final String recordId;
}

class _ActionRepositoryFixture {
  const _ActionRepositoryFixture({
    required this.repository,
    required this.transactions,
    required this.database,
    required this.identity,
  });

  final LocalRecordRepository repository;
  final LocalStoreTransactionCoordinator transactions;
  final Database database;
  final LocalIdentityRepository identity;

  Future<void> close() async {
    identity.signOutLocalOwner();
    await transactions.close();
  }
}

Future<_Fixture> _prepareFixture() async {
  final directory = await Directory.systemTemp.createTemp('s072_workflow_tx_');
  final path = '${directory.path}${Platform.pathSeparator}workspace.sqlite3';
  final store = await LocalExtensionStore.open(
    factory: databaseFactoryFfiNoIsolate,
    path: path,
    enforceLocalIdentity: true,
    singleInstance: false,
    clock: _clock,
  );
  var prepared = false;
  try {
    await store.createLocalWorkspace(
      workspaceName: 'S072 workflow transaction workspace',
      ownerDisplayName: 'S072 Workflow Owner',
      username: _username,
      password: _password,
    );
    await store.authenticateLocalOwner(username: _username, password: _password);
    await store.createExtension(
      moduleId: _module,
      displayName: 'S072 workflow transaction fixture',
      description: 'Synthetic workflow action transaction fixture.',
    );
    await store.saveDocType(_assetDefinition());
    await store.activate(_module);
    final record = await store.createRecord(
      moduleId: _module,
      docTypeName: 'Asset',
      scope: _scope,
      recordId: 'asset-workflow-action',
      values: const {'name': 'Workflow asset', 'amount': 1},
    );
    await store.activateLocalConditionActionGraph(
      request: LocalConditionActionActivationRequest(
        moduleId: _module,
        docTypeName: 'Asset',
        graphId: 'workflow_asset_update',
        graphVersion: 1,
        graph: _setAmountGraph(),
      ),
    );
    prepared = true;
    return _Fixture(directory, path, record.recordId);
  } finally {
    store.signOutLocalOwner();
    await store.close();
    if (!prepared) await directory.delete(recursive: true);
  }
}

Future<_ActionRepositoryFixture> _openActionRepository(_Fixture fixture) async {
  final database = await databaseFactoryFfiNoIsolate.openDatabase(
    fixture.path,
    options: OpenDatabaseOptions(singleInstance: false),
  );
  final transactions = LocalStoreTransactionCoordinator(database, fixture.path);
  final identity = LocalIdentityRepository(
    transactions: transactions,
    enforceIdentity: true,
    clock: _clock,
  );
  await identity.authenticateLocalOwner(username: _username, password: _password);
  final schema = LocalSchemaRepository(
    transactions: transactions,
    identity: identity,
  );
  final rowPermissions = LocalRecordPermissionsRepository(
    transactions: transactions,
    identity: identity,
    schema: schema,
  );
  return _ActionRepositoryFixture(
    repository: LocalRecordRepository(
      transactions: transactions,
      identity: identity,
      identityIds: identity,
      schema: schema,
      permissions: rowPermissions,
      fieldPermissions: LocalRecordFieldPermissionsRepository(
        transactions: transactions,
        identity: identity,
        schema: schema,
      ),
      enforceLocalIdentity: true,
      numbering: LocalNumberingRepository(
        transactions: transactions,
        identity: identity,
        schema: schema,
        clock: _clock,
      ),
      clock: _clock,
      conditionActions: const LocalConditionActionRepository(),
    ),
    transactions: transactions,
    database: database,
    identity: identity,
  );
}

Future<int> _receiptCount(_ActionRepositoryFixture fixture) async {
  final rows = await fixture.database.rawQuery(
    'SELECT COUNT(*) AS count FROM $localConditionActionReceiptsTableName',
  );
  return rows.single['count']! as int;
}

void main() {
  setUpAll(sqfliteFfiInit);

  test(
    'S072-WORKFLOW-TX-01 uses one caller transaction and a separate record revision',
    () async {
      final fixture = await _prepareFixture();
      final actionFixture = await _openActionRepository(fixture);
      final repository = actionFixture.repository;
      try {
        final report = await actionFixture.transactions.runRetryingWrite(
          (transaction) => repository.executeWorkflowTransitionActionWithin(
            transaction,
            before: _reference(
              state: 'draft',
              revision: 40,
              recordId: fixture.recordId,
            ),
            after: _reference(
              state: 'submitted',
              revision: 41,
              recordId: fixture.recordId,
            ),
            transition: _transition(),
            expectedRecordRevision: 1,
            eventId: 'workflow-event-1',
          ),
        );
        expect(report.committed, isTrue);
        expect(report.rows.single.status, 'SUCCEEDED');
        final updated = await repository.getRecord(
          moduleId: _module,
          docTypeName: 'Asset',
          recordId: fixture.recordId,
          scope: _scope,
        );
        expect(updated?.revision, 2);
        expect(updated?.values['amount'], 9);
        expect(await _receiptCount(actionFixture), 1);
      } finally {
        await actionFixture.close();
        await fixture.directory.delete(recursive: true);
      }
    },
  );

  test(
    'S072-WORKFLOW-TX-02 stale record revision rolls back action and receipt',
    () async {
      final fixture = await _prepareFixture();
      final actionFixture = await _openActionRepository(fixture);
      final repository = actionFixture.repository;
      try {
        await expectLater(
          actionFixture.transactions.runRetryingWrite(
            (transaction) => repository.executeWorkflowTransitionActionWithin(
              transaction,
              before: _reference(
                state: 'draft',
                revision: 3,
                recordId: fixture.recordId,
              ),
              after: _reference(
                state: 'submitted',
                revision: 4,
                recordId: fixture.recordId,
              ),
              transition: _transition(),
              expectedRecordRevision: 8,
              eventId: 'workflow-event-stale',
            ),
          ),
          throwsA(isA<ExtensionStoreException>()),
        );
        final unchanged = await repository.getRecord(
          moduleId: _module,
          docTypeName: 'Asset',
          recordId: fixture.recordId,
          scope: _scope,
        );
        expect(unchanged?.revision, 1);
        expect(unchanged?.values['amount'], 1);
        expect(await _receiptCount(actionFixture), 0);
      } finally {
        await actionFixture.close();
        await fixture.directory.delete(recursive: true);
      }
    },
  );

  test(
    'S072-WORKFLOW-TX-03 later workflow failure rolls back action and receipt',
    () async {
      final fixture = await _prepareFixture();
      final actionFixture = await _openActionRepository(fixture);
      final repository = actionFixture.repository;
      try {
        await expectLater(
          actionFixture.transactions.runRetryingWrite((transaction) async {
            await repository.executeWorkflowTransitionActionWithin(
              transaction,
              before: _reference(
                state: 'draft',
                revision: 9,
                recordId: fixture.recordId,
              ),
              after: _reference(
                state: 'submitted',
                revision: 10,
                recordId: fixture.recordId,
              ),
              transition: _transition(),
              expectedRecordRevision: 1,
              eventId: 'workflow-event-rollback',
            );
            throw const ExtensionStoreException(
              'WORKFLOW_TRANSITION_FAILED',
              'Force the workflow boundary to roll back.',
            );
          }),
          throwsA(isA<ExtensionStoreException>()),
        );
        final unchanged = await repository.getRecord(
          moduleId: _module,
          docTypeName: 'Asset',
          recordId: fixture.recordId,
          scope: _scope,
        );
        expect(unchanged?.revision, 1);
        expect(unchanged?.values['amount'], 1);
        expect(await _receiptCount(actionFixture), 0);
      } finally {
        await actionFixture.close();
        await fixture.directory.delete(recursive: true);
      }
    },
  );
}
