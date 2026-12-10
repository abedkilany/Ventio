// S072 workflow transaction bridge source cases. Authored, NOT_RUN by request.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/identity/local_identity_repository.dart';
import 'package:ventio_native_client/src/local_data/local_store_transaction.dart';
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

ConditionActionGraph _secondActionFailureGraph() =>
    ConditionActionGraph.fromJson({
      'version': 1,
      'entry': 'first_update',
      'nodes': [
        ConditionActionPerformNode(
          id: 'first_update',
          action: ConditionActionSetField(
            target: BusinessRuleFieldReference(
              recordAlias: 'asset',
              moduleId: _module,
              docTypeName: 'Asset',
              fieldName: 'amount',
            ),
            value: const BusinessRuleLiteralExpression(
              BusinessRuleValueType.integer,
              9,
            ),
            permission: 'extension.com_example_s072_workflow_tx.asset.update',
          ),
          next: 'second_update',
        ).toJson(),
        ConditionActionPerformNode(
          id: 'second_update',
          action: ConditionActionSetField(
            target: BusinessRuleFieldReference(
              recordAlias: 'asset',
              moduleId: _module,
              docTypeName: 'Asset',
              fieldName: 'name',
            ),
            value: const BusinessRuleLiteralExpression(
              BusinessRuleValueType.text,
              'Second action must be denied',
            ),
            permission: 'extension.com_example_s072_workflow_tx.asset.update',
          ),
          next: 'done',
        ).toJson(),
        const ConditionActionEndNode(id: 'done').toJson(),
      ],
    });

ConditionActionGraph _conditionGraph(
  int amount, {
  String trueTerminal = 'true',
  String falseTerminal = 'false',
  bool omitFalseTerminal = false,
  bool includeAction = false,
}) {
  final trueEdge = includeAction ? 'condition_action' : trueTerminal;
  return ConditionActionGraph.fromJson({
    'version': 1,
    'entry': 'check_amount',
    'nodes': [
      ConditionActionBranchNode(
        id: 'check_amount',
        condition: BusinessRuleCallExpression(BusinessRuleOperator.equal, [
          BusinessRuleFieldExpression(
            BusinessRuleFieldReference(
              recordAlias: 'asset',
              moduleId: _module,
              docTypeName: 'Asset',
              fieldName: 'amount',
            ),
          ),
          BusinessRuleLiteralExpression(BusinessRuleValueType.integer, amount),
        ]),
        whenTrue: trueEdge,
        whenFalse: omitFalseTerminal ? trueTerminal : falseTerminal,
        whenNull: omitFalseTerminal ? trueTerminal : falseTerminal,
      ).toJson(),
      if (includeAction)
        ConditionActionPerformNode(
          id: 'condition_action',
          action: ConditionActionSetField(
            target: BusinessRuleFieldReference(
              recordAlias: 'asset',
              moduleId: _module,
              docTypeName: 'Asset',
              fieldName: 'amount',
            ),
            value: const BusinessRuleLiteralExpression(
              BusinessRuleValueType.integer,
              17,
            ),
            permission: 'extension.com_example_s072_workflow_tx.asset.update',
          ),
          next: trueTerminal,
        ).toJson(),
      ConditionActionEndNode(id: trueTerminal).toJson(),
      if (!omitFalseTerminal)
        ConditionActionEndNode(id: falseTerminal).toJson(),
    ],
  });
}

WorkflowTransitionDefinition _transition({
  String graphId = 'workflow_asset_update',
}) => WorkflowTransitionDefinition(
  id: 'submit',
  fromStateId: 'draft',
  toStateId: 'submitted',
  requiredRoleIds: const ['owner'],
  actionGraphId: graphId,
  actionGraphVersion: 1,
);

WorkflowTransitionDefinition _conditionTransition({
  required String graphId,
  int graphVersion = 1,
}) => WorkflowTransitionDefinition(
  id: 'submit',
  fromStateId: 'draft',
  toStateId: 'submitted',
  requiredRoleIds: const ['owner'],
  conditionGraphId: graphId,
  conditionGraphVersion: graphVersion,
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
  const _Fixture(this.directory, this.path, this.recordId, this.writerRoleId);
  final Directory directory;
  final String path;
  final String recordId;
  final String writerRoleId;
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
    await store.authenticateLocalOwner(
      username: _username,
      password: _password,
    );
    await store.createExtension(
      moduleId: _module,
      displayName: 'S072 workflow transaction fixture',
      description: 'Synthetic workflow action transaction fixture.',
    );
    await store.saveDocType(_assetDefinition());
    await store.installBundle(await store.exportBundle(_module));
    await store.activate(_module);
    final deniedMember = await store.createLocalUser(
      username: 's072_condition_denied',
      displayName: 'Condition denied member',
      password: 'S072-condition-denied-password',
    );
    final deniedRole = await store.createLocalRole(
      name: 'S072 condition denied role',
    );
    await store.assignLocalRole(
      userId: deniedMember.userId,
      roleId: deniedRole.roleId,
    );
    await store.setLocalRolePermission(
      roleId: deniedRole.roleId,
      permission: 'platform.records.read',
      effect: LocalPermissionEffect.deny,
    );
    await store.setLocalRolePermission(
      roleId: deniedRole.roleId,
      permission: 'platform.extensions.manage',
      effect: LocalPermissionEffect.allow,
    );
    final writer = await store.createLocalUser(
      username: 's072_workflow_writer',
      displayName: 'Workflow action writer',
      password: 'S072-workflow-writer-password',
    );
    final writerRole = await store.createLocalRole(
      name: 'S072 workflow writer role',
    );
    await store.assignLocalRole(
      userId: writer.userId,
      roleId: writerRole.roleId,
    );
    for (final permission in [
      'platform.records.read',
      'platform.records.update',
    ]) {
      await store.setLocalRolePermission(
        roleId: writerRole.roleId,
        permission: permission,
        effect: LocalPermissionEffect.allow,
      );
    }
    for (final operation in ['read', 'update']) {
      await store.setLocalRecordPolicy(
        roleId: writerRole.roleId,
        moduleId: _module,
        docTypeName: 'Asset',
        operation: operation,
        effect: 'ALLOW',
        predicate: const {'op': 'true'},
      );
    }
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
    await store.activateLocalConditionActionGraph(
      request: LocalConditionActionActivationRequest(
        moduleId: _module,
        docTypeName: 'Asset',
        graphId: 'workflow_second_action_failure',
        graphVersion: 1,
        graph: _secondActionFailureGraph(),
      ),
    );
    await store.activateLocalConditionActionGraph(
      request: LocalConditionActionActivationRequest(
        moduleId: _module,
        docTypeName: 'Asset',
        graphId: 'workflow_condition_true',
        graphVersion: 1,
        graph: _conditionGraph(1),
      ),
    );
    await store.activateLocalConditionActionGraph(
      request: LocalConditionActionActivationRequest(
        moduleId: _module,
        docTypeName: 'Asset',
        graphId: 'workflow_condition_false',
        graphVersion: 1,
        graph: _conditionGraph(2),
      ),
    );
    await store.activateLocalConditionActionGraph(
      request: LocalConditionActionActivationRequest(
        moduleId: _module,
        docTypeName: 'Asset',
        graphId: 'workflow_condition_unknown',
        graphVersion: 1,
        graph: _conditionGraph(1, falseTerminal: 'other'),
      ),
    );
    await store.activateLocalConditionActionGraph(
      request: LocalConditionActionActivationRequest(
        moduleId: _module,
        docTypeName: 'Asset',
        graphId: 'workflow_condition_missing_result',
        graphVersion: 1,
        graph: _conditionGraph(1, omitFalseTerminal: true),
      ),
    );
    await store.activateLocalConditionActionGraph(
      request: LocalConditionActionActivationRequest(
        moduleId: _module,
        docTypeName: 'Asset',
        graphId: 'workflow_condition_action',
        graphVersion: 1,
        graph: _conditionGraph(1, includeAction: true),
      ),
    );
    prepared = true;
    return _Fixture(directory, path, record.recordId, writerRole.roleId);
  } finally {
    store.signOutLocalOwner();
    await store.close();
    if (!prepared) await directory.delete(recursive: true);
  }
}

Future<_ActionRepositoryFixture> _openActionRepository(
  _Fixture fixture, {
  bool member = false,
  bool writer = false,
}) async {
  final database = await databaseFactoryFfiNoIsolate.openDatabase(
    fixture.path,
    options: OpenDatabaseOptions(singleInstance: false),
  );
  final transactions = LocalStoreTransactionCoordinator(database, fixture.path);
  late final LocalSchemaRepository schema;
  final identity = LocalIdentityRepository(
    transactions: transactions,
    enforceIdentity: true,
    clock: _clock,
    extensionSchema: () => schema,
  );
  if (writer) {
    await identity.authenticateLocalOwner(
      username: _username,
      password: _password,
    );
  } else if (member) {
    await identity.authenticateLocalUser(
      username: 's072_condition_denied',
      password: 'S072-condition-denied-password',
    );
  } else {
    await identity.authenticateLocalOwner(
      username: _username,
      password: _password,
    );
  }
  schema = LocalSchemaRepository(
    transactions: transactions,
    identity: identity,
  );
  final rowPermissions = LocalRecordPermissionsRepository(
    transactions: transactions,
    identity: identity,
    schema: schema,
  );
  final fieldPermissions = LocalRecordFieldPermissionsRepository(
    transactions: transactions,
    identity: identity,
    schema: schema,
  );
  if (writer) {
    for (final fieldPath in ['amount', 'name']) {
      await fieldPermissions.setPolicy(
        roleId: fixture.writerRoleId,
        moduleId: _module,
        docTypeName: 'Asset',
        fieldPath: fieldPath,
        operation: 'read',
        effect: 'ALLOW',
      );
    }
    await fieldPermissions.setPolicy(
      roleId: fixture.writerRoleId,
      moduleId: _module,
      docTypeName: 'Asset',
      fieldPath: 'amount',
      operation: 'update',
      effect: 'ALLOW',
    );
    await fieldPermissions.setPolicy(
      roleId: fixture.writerRoleId,
      moduleId: _module,
      docTypeName: 'Asset',
      fieldPath: 'name',
      operation: 'update',
      effect: 'DENY',
    );
    identity.signOutLocalOwner();
    await identity.authenticateLocalUser(
      username: 's072_workflow_writer',
      password: 'S072-workflow-writer-password',
    );
  }
  return _ActionRepositoryFixture(
    repository: LocalRecordRepository(
      transactions: transactions,
      identity: identity,
      identityIds: identity,
      schema: schema,
      permissions: rowPermissions,
      fieldPermissions: fieldPermissions,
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

Future<void> _replaceGraphJson(
  _ActionRepositoryFixture fixture,
  String graphId,
  Map<String, dynamic> graph,
) async {
  await fixture.database.update(
    localConditionActionGraphsTableName,
    {'graph_json': jsonEncode(graph)},
    where: 'module_id = ? AND doctype_name = ? AND graph_id = ?',
    whereArgs: [_module, 'Asset', graphId],
  );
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

  test(
    'S072-WORKFLOW-TX-04 a repeated workflow event replays one action receipt',
    () async {
      final fixture = await _prepareFixture();
      final actionFixture = await _openActionRepository(fixture);
      final repository = actionFixture.repository;
      try {
        Future<LocalConditionActionRunReport> invoke() =>
            actionFixture.transactions.runRetryingWrite(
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
                eventId: 'workflow-event-replay',
              ),
            );

        final first = await invoke();
        final replay = await invoke();
        expect(first.replayed, isFalse);
        expect(replay.replayed, isTrue);
        final record = await repository.getRecord(
          moduleId: _module,
          docTypeName: 'Asset',
          recordId: fixture.recordId,
          scope: _scope,
        );
        expect(record?.revision, 2);
        expect(record?.values['amount'], 9);
        expect(await _receiptCount(actionFixture), 1);
      } finally {
        await actionFixture.close();
        await fixture.directory.delete(recursive: true);
      }
    },
  );

  test(
    'S072-WORKFLOW-TX-05 a second action failure rolls back the first effect and receipt',
    () async {
      final fixture = await _prepareFixture();
      final actionFixture = await _openActionRepository(fixture, writer: true);
      final repository = actionFixture.repository;
      try {
        await expectLater(
          actionFixture.transactions.runRetryingWrite(
            (transaction) => repository.executeWorkflowTransitionActionWithin(
              transaction,
              before: _reference(
                state: 'draft',
                revision: 6,
                recordId: fixture.recordId,
              ),
              after: _reference(
                state: 'submitted',
                revision: 7,
                recordId: fixture.recordId,
              ),
              transition: _transition(
                graphId: 'workflow_second_action_failure',
              ),
              expectedRecordRevision: 1,
              eventId: 'workflow-event-second-failure',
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
    'S072-WORKFLOW-COND-PROFILE-01 accepts the active condition-only profile without mutation',
    () async {
      final fixture = await _prepareFixture();
      final actionFixture = await _openActionRepository(fixture);
      final repository = actionFixture.repository;
      try {
        await actionFixture.transactions.runRetryingWrite((transaction) async {
          await actionFixture.identity.requireLocalPermissionWithin(
            transaction,
            'platform.extensions.manage',
          );
          await repository.requireConditionOnlyGraphProfileWithin(
            transaction,
            graphId: 'workflow_condition_true',
            graphVersion: 1,
          );
        });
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
    'S072-WORKFLOW-COND-01 maps only the pinned true and false result terminals',
    () async {
      final fixture = await _prepareFixture();
      final actionFixture = await _openActionRepository(fixture);
      final repository = actionFixture.repository;
      try {
        const expectedResults = {
          'workflow_condition_true': true,
          'workflow_condition_false': false,
        };
        for (final entry in expectedResults.entries) {
          final result = await actionFixture.transactions.runRetryingWrite(
            (transaction) =>
                repository.evaluateLocalWorkflowConditionGraphWithin(
                  transaction,
                  _reference(
                    state: 'draft',
                    revision: 12,
                    recordId: fixture.recordId,
                  ),
                  _conditionTransition(graphId: entry.key),
                ),
          );
          expect(result, entry.value);
        }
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
    'S072-WORKFLOW-COND-02 missing and stale condition graph identities fail closed',
    () async {
      final fixture = await _prepareFixture();
      final actionFixture = await _openActionRepository(fixture);
      final repository = actionFixture.repository;
      try {
        for (final transition in [
          _conditionTransition(graphId: 'workflow_condition_missing'),
          _conditionTransition(
            graphId: 'workflow_condition_true',
            graphVersion: 2,
          ),
        ]) {
          await expectLater(
            actionFixture.transactions.runRetryingWrite(
              (transaction) =>
                  repository.evaluateLocalWorkflowConditionGraphWithin(
                    transaction,
                    _reference(
                      state: 'draft',
                      revision: 2,
                      recordId: fixture.recordId,
                    ),
                    transition,
                  ),
            ),
            throwsA(
              isA<ExtensionStoreException>().having(
                (error) => error.code,
                'code',
                'ACTIVE_CONDITION_ACTION_GRAPH_UNAVAILABLE',
              ),
            ),
          );
        }
        for (final graph in [
          ('workflow_condition_missing', 1),
          ('workflow_condition_true', 2),
        ]) {
          await expectLater(
            actionFixture.transactions.runRetryingWrite(
              (transaction) =>
                  repository.requireConditionOnlyGraphProfileWithin(
                    transaction,
                    graphId: graph.$1,
                    graphVersion: graph.$2,
                  ),
            ),
            throwsA(
              isA<ExtensionStoreException>().having(
                (error) => error.code,
                'code',
                'ACTIVE_CONDITION_ACTION_GRAPH_UNAVAILABLE',
              ),
            ),
          );
        }
        expect(await _receiptCount(actionFixture), 0);
      } finally {
        await actionFixture.close();
        await fixture.directory.delete(recursive: true);
      }
    },
  );

  test(
    'S072-WORKFLOW-COND-03 unknown or missing result terminals and actions fail closed',
    () async {
      final fixture = await _prepareFixture();
      final actionFixture = await _openActionRepository(fixture);
      final repository = actionFixture.repository;
      try {
        const expectedFailures = {
          'workflow_condition_unknown': 'INVALID_WORKFLOW_CONDITION_RESULTS',
          'workflow_condition_missing_result':
              'INVALID_WORKFLOW_CONDITION_RESULTS',
          'workflow_condition_action': 'WORKFLOW_CONDITION_GRAPH_HAS_ACTIONS',
        };
        for (final entry in expectedFailures.entries) {
          await expectLater(
            actionFixture.transactions.runRetryingWrite(
              (transaction) =>
                  repository.evaluateLocalWorkflowConditionGraphWithin(
                    transaction,
                    _reference(
                      state: 'draft',
                      revision: 5,
                      recordId: fixture.recordId,
                    ),
                    _conditionTransition(graphId: entry.key),
                  ),
            ),
            throwsA(
              isA<ExtensionStoreException>().having(
                (error) => error.code,
                'code',
                entry.value,
              ),
            ),
          );
          await expectLater(
            actionFixture.transactions.runRetryingWrite(
              (transaction) =>
                  repository.requireConditionOnlyGraphProfileWithin(
                    transaction,
                    graphId: entry.key,
                    graphVersion: 1,
                  ),
            ),
            throwsA(isA<ExtensionStoreException>()),
          );
        }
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
    'S072-WORKFLOW-COND-04 duplicate terminals, invalid topology, and unreachable actions reject',
    () async {
      final fixture = await _prepareFixture();
      final actionFixture = await _openActionRepository(fixture);
      final repository = actionFixture.repository;
      try {
        final duplicateTerminals = _conditionGraph(1).toJson();
        duplicateTerminals['nodes'] = [
          ...duplicateTerminals['nodes'] as List,
          const ConditionActionEndNode(id: 'true').toJson(),
        ];
        final invalidTopology = _conditionGraph(1).toJson();
        (invalidTopology['nodes'] as List).first['whenTrue'] = 'missing_node';
        final unreachableAction = _conditionGraph(
          1,
          includeAction: true,
        ).toJson();
        (unreachableAction['nodes'] as List).first['whenTrue'] = 'true';

        for (final invalid in [
          duplicateTerminals,
          invalidTopology,
          unreachableAction,
        ]) {
          await _replaceGraphJson(
            actionFixture,
            'workflow_condition_true',
            invalid,
          );
          await expectLater(
            actionFixture.transactions.runRetryingWrite(
              (transaction) =>
                  repository.evaluateLocalWorkflowConditionGraphWithin(
                    transaction,
                    _reference(
                      state: 'draft',
                      revision: 1,
                      recordId: fixture.recordId,
                    ),
                    _conditionTransition(graphId: 'workflow_condition_true'),
                  ),
            ),
            throwsA(isA<ContractError>()),
          );
          await expectLater(
            actionFixture.transactions.runRetryingWrite(
              (transaction) =>
                  repository.requireConditionOnlyGraphProfileWithin(
                    transaction,
                    graphId: 'workflow_condition_true',
                    graphVersion: 1,
                  ),
            ),
            throwsA(anything),
          );
        }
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
    'S072-WORKFLOW-COND-05 publisher profile ignores record access while runtime denies it',
    () async {
      final fixture = await _prepareFixture();
      final actionFixture = await _openActionRepository(fixture, member: true);
      final repository = actionFixture.repository;
      try {
        await actionFixture.transactions.runRetryingWrite((transaction) async {
          await actionFixture.identity.requireLocalPermissionWithin(
            transaction,
            'platform.extensions.manage',
          );
          await repository.requireConditionOnlyGraphProfileWithin(
            transaction,
            graphId: 'workflow_condition_true',
            graphVersion: 1,
          );
        });
        await expectLater(
          actionFixture.transactions.runRetryingWrite(
            (transaction) =>
                repository.evaluateLocalWorkflowConditionGraphWithin(
                  transaction,
                  _reference(
                    state: 'draft',
                    revision: 1,
                    recordId: fixture.recordId,
                  ),
                  _conditionTransition(graphId: 'workflow_condition_true'),
                ),
          ),
          throwsA(isA<ExtensionStoreException>()),
        );
        final stored = await actionFixture.database.query(
          'local_extension_records',
          columns: const ['revision', 'data_json'],
          where: 'record_id = ? AND module_id = ? AND doctype_name = ?',
          whereArgs: [fixture.recordId, _module, 'Asset'],
        );
        expect(stored.single['revision'], 1);
        expect(jsonDecode(stored.single['data_json']! as String)['amount'], 1);
        expect(await _receiptCount(actionFixture), 0);
      } finally {
        await actionFixture.close();
        await fixture.directory.delete(recursive: true);
      }
    },
  );
}
