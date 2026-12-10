// S075 Native safety/recovery cases. Authored source-only; all NOT_RUN.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common/sqflite_logger.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/events/local_lifecycle_event_outbox_repository.dart';
import 'package:ventio_native_client/src/records/local_condition_action_repository.dart';

import '../support/local_field_policy_fixture.dart';

const _module = 'com.example.s075_safety';
const _owner = 's075_safety_owner';
const _password = 'S075-safety-owner-password';
const _scope = RecordScope(
  organizationId: 's075-safety-org',
  companyId: 's075-safety-company',
  branchId: 's075-safety-branch',
);

Map<String, dynamic> _docType(String name) => {
  'name': name,
  'moduleId': _module,
  'schemaVersion': 1,
  'kind': 'operational',
  'label': name,
  'labelKey': 'extension.com_example_s075_safety.${name.toLowerCase()}.title',
  'operations': ['read', 'create', 'update', 'delete'],
  'permissions': {
    'read': 'extension.com_example_s075_safety.${name.toLowerCase()}.read',
    'create': 'extension.com_example_s075_safety.${name.toLowerCase()}.create',
    'update': 'extension.com_example_s075_safety.${name.toLowerCase()}.update',
    'delete': 'extension.com_example_s075_safety.${name.toLowerCase()}.delete',
  },
  'fields': [
    {
      'name': 'amount',
      'type': 'integer',
      'required': true,
      'label': 'Amount',
      'labelKey':
          'extension.com_example_s075_safety.${name.toLowerCase()}.amount',
      if (name == 'Asset')
        'writePermission':
            'extension.com_example_s075_safety.asset.amount.write',
    },
    if (name == 'Asset')
      {
        'name': 'locked',
        'type': 'integer',
        'required': false,
        'label': 'Locked amount',
        'labelKey': 'extension.com_example_s075_safety.asset.locked',
        'writePermission':
            'extension.com_example_s075_safety.asset.locked.write',
      },
    if (name == 'Asset')
      {
        'name': 'active',
        'type': 'boolean',
        'required': false,
        'label': 'Active',
        'labelKey': 'extension.com_example_s075_safety.asset.active',
      },
  ],
  'ui': {
    'listColumns': ['amount'],
    'formFields': ['amount'],
    'detailFields': ['amount'],
  },
};

Map<String, dynamic> _field(String alias, String docType, String name) => {
  'record': alias,
  'moduleId': _module,
  'docType': docType,
  'field': name,
};

Map<String, dynamic> _literal(int value) => {
  'literal': {'type': 'integer', 'value': value},
};

ConditionActionGraph _multiAliasGraph() => ConditionActionGraph.fromJson({
  'version': 1,
  'entry': 'update_asset',
  'nodes': [
    {
      'id': 'update_asset',
      'kind': 'action',
      'action': {
        'kind': 'setField',
        'target': _field('asset', 'Asset', 'amount'),
        'value': _literal(90),
        'permission': 'extension.com_example_s075_safety.asset.update',
      },
      'next': 'update_note',
    },
    {
      'id': 'update_note',
      'kind': 'action',
      'action': {
        'kind': 'setField',
        'target': _field('note', 'Note', 'amount'),
        'value': _literal(80),
        'permission': 'extension.com_example_s075_safety.note.update',
      },
      'next': 'done',
    },
    {'id': 'done', 'kind': 'end'},
  ],
});

ConditionActionGraph _messageGraph() => ConditionActionGraph.fromJson({
  'version': 1,
  'entry': 'update_asset',
  'nodes': [
    {
      'id': 'update_asset',
      'kind': 'action',
      'action': {
        'kind': 'setField',
        'target': _field('asset', 'Asset', 'amount'),
        'value': _literal(70),
        'permission': 'extension.com_example_s075_safety.asset.update',
      },
      'next': 'message',
    },
    {
      'id': 'message',
      'kind': 'action',
      'action': {
        'kind': 'showMessage',
        'messageKey': 'native.ui.form_save_failed',
      },
      'next': 'done',
    },
    {'id': 'done', 'kind': 'end'},
  ],
});

ConditionActionGraph _setAssetAmountGraph() => ConditionActionGraph.fromJson({
  'version': 1,
  'entry': 'set_amount',
  'nodes': [
    {
      'id': 'set_amount',
      'kind': 'action',
      'action': {
        'kind': 'setField',
        'target': _field('asset', 'Asset', 'amount'),
        'value': _literal(9),
        'permission': 'extension.com_example_s075_safety.asset.update',
      },
      'next': 'done',
    },
    {'id': 'done', 'kind': 'end'},
  ],
});

ConditionActionGraph _partialFailureGraph() => ConditionActionGraph.fromJson({
  'version': 1,
  'entry': 'first',
  'nodes': [
    {
      'id': 'first',
      'kind': 'action',
      'action': {
        'kind': 'setField',
        'target': _field('asset', 'Asset', 'amount'),
        'value': _literal(9),
        'permission': 'extension.com_example_s075_safety.asset.update',
      },
      'next': 'denied',
    },
    {
      'id': 'denied',
      'kind': 'action',
      'action': {
        'kind': 'setField',
        'target': _field('asset', 'Asset', 'locked'),
        'value': _literal(8),
        'permission': 'extension.com_example_s075_safety.asset.update',
      },
      'next': 'done',
    },
    {'id': 'done', 'kind': 'end'},
  ],
});

ConditionActionGraph _noOpAssetGraph() => ConditionActionGraph.fromJson({
  'version': 1,
  'entry': 'check',
  'nodes': [
    {
      'id': 'check',
      'kind': 'branch',
      'condition': {'field': _field('asset', 'Asset', 'active')},
      'whenTrue': 'true_end',
      'whenFalse': 'false_end',
      'whenNull': 'null_end',
    },
    {'id': 'true_end', 'kind': 'end'},
    {'id': 'false_end', 'kind': 'end'},
    {'id': 'null_end', 'kind': 'end'},
  ],
});

AutomaticActionDefinition _automaticAction({
  required String id,
  required String trigger,
  required String graphId,
  LocalLifecycleEventKind event = LocalLifecycleEventKind.recordUpdated,
}) => AutomaticActionDefinition.fromJson({
  'id': id,
  'version': 1,
  'triggerId': trigger,
  'graph': {'id': graphId, 'version': 1},
  'event': {'kind': event.wireName, 'phase': 'afterCommit'},
  'executionIdentity': 'eventActor',
  'enabled': true,
  'retry': {'maxAttempts': 3, 'initialDelaySeconds': 1, 'maxDelaySeconds': 4},
});

class _Fixture {
  const _Fixture(this.directory, this.path, this.store);
  final Directory directory;
  final String path;
  final LocalExtensionStore store;
}

Future<_Fixture> _openFixture({DatabaseFactory? factory}) async {
  final directory = await Directory.systemTemp.createTemp('s075_execution_');
  final path = '${directory.path}${Platform.pathSeparator}workspace.sqlite3';
  final store = await LocalExtensionStore.open(
    factory: factory ?? databaseFactoryFfiNoIsolate,
    path: path,
    enforceLocalIdentity: true,
    singleInstance: false,
  );
  await store.createLocalWorkspace(
    workspaceName: 'S075 execution safety workspace',
    ownerDisplayName: 'S075 Owner',
    username: _owner,
    password: _password,
  );
  await store.authenticateLocalOwner(username: _owner, password: _password);
  await store.createExtension(
    moduleId: _module,
    displayName: 'S075 execution safety',
    description: 'Synthetic after-commit safety fixture.',
  );
  await store.saveDocType(_docType('Asset'));
  await store.saveDocType(_docType('Note'));
  await store.installBundle(await store.exportBundle(_module));
  await store.activate(_module);
  return _Fixture(directory, path, store);
}

Future<void> _closeFixture(_Fixture fixture) async {
  fixture.store.signOutLocalOwner();
  await fixture.store.close();
  await fixture.directory.delete(recursive: true);
}

Future<List<Map<String, Object?>>> _queryRows(
  String path,
  String table, {
  String? where,
  List<Object?>? whereArgs,
}) async {
  final database = await databaseFactoryFfiNoIsolate.openDatabase(
    path,
    options: OpenDatabaseOptions(version: 28, singleInstance: false),
  );
  try {
    return await database.query(table, where: where, whereArgs: whereArgs);
  } finally {
    await database.close();
  }
}

void main() {
  setUpAll(sqfliteFfiInit);

  test(
    'S075-NATIVE13 multi-alias and message graphs produce safe terminal failures without partial effects',
    () async {
      final fixture = await _openFixture();
      try {
        final asset = await fixture.store.createRecord(
          moduleId: _module,
          docTypeName: 'Asset',
          scope: _scope,
          recordId: 's075-unsafe-asset',
          values: {'amount': 1, 'active': false},
        );
        final note = await fixture.store.createRecord(
          moduleId: _module,
          docTypeName: 'Note',
          scope: _scope,
          recordId: 's075-unsafe-note',
          values: {'amount': 2},
        );
        await fixture.store.activateLocalConditionActionGraph(
          request: LocalConditionActionActivationRequest(
            moduleId: _module,
            docTypeName: 'Asset',
            graphId: 's075_multi_alias_graph',
            graphVersion: 1,
            graph: _multiAliasGraph(),
            automaticActions: [
              _automaticAction(
                id: 's075_multi_alias_action',
                trigger: 's075_multi_alias_trigger',
                graphId: 's075_multi_alias_graph',
              ),
            ],
            automaticActionScope: _scope,
          ),
        );
        await fixture.store.activateLocalConditionActionGraph(
          request: LocalConditionActionActivationRequest(
            moduleId: _module,
            docTypeName: 'Asset',
            graphId: 's075_message_graph',
            graphVersion: 1,
            graph: _messageGraph(),
            automaticActions: [
              _automaticAction(
                id: 's075_message_action',
                trigger: 's075_message_trigger',
                graphId: 's075_message_graph',
              ),
            ],
            automaticActionScope: _scope,
          ),
        );
        final currentAsset = await fixture.store.getRecord(
          moduleId: _module,
          docTypeName: 'Asset',
          recordId: asset.recordId,
          scope: _scope,
        );
        await fixture.store.updateRecord(
          moduleId: _module,
          docTypeName: 'Asset',
          recordId: asset.recordId,
          scope: _scope,
          expectedRevision: currentAsset!.revision,
          values: {'amount': 3},
        );

        final recovery = await fixture.store.recoverPendingLifecycleEvents(
          maxDeliveries: 4,
        );
        final failures = await _queryRows(
          fixture.path,
          localLifecycleEventOutboxTableName,
          where: 'logical_event_id IS NOT NULL',
        );
        final receipts = await _queryRows(
          fixture.path,
          localConditionActionReceiptsTableName,
        );
        final afterAsset = await fixture.store.getRecord(
          moduleId: _module,
          docTypeName: 'Asset',
          recordId: asset.recordId,
          scope: _scope,
        );
        final afterNote = await fixture.store.getRecord(
          moduleId: _module,
          docTypeName: 'Note',
          recordId: note.recordId,
          scope: _scope,
        );

        expect(recovery.deadLetteredCount, 2);
        expect(failures, hasLength(2));
        expect(failures.map((row) => row['state']), everyElement('DEAD'));
        expect(
          failures.map((row) => row['last_error_code']),
          everyElement('AUTOMATION_EXECUTION_REJECTED'),
        );
        expect(failures.map((row) => row['attempts']), everyElement(1));
        expect(receipts, isEmpty);
        expect(afterAsset?.values['amount'], 3);
        expect(afterNote?.values['amount'], 2);
      } finally {
        await _closeFixture(fixture);
      }
    },
  );

  test(
    'S075-NATIVE14 nested after-commit execution preserves ancestry and commits one receipt per delivery',
    () async {
      final fixture = await _openFixture();
      try {
        await fixture.store.activateLocalConditionActionGraph(
          request: LocalConditionActionActivationRequest(
            moduleId: _module,
            docTypeName: 'Asset',
            graphId: 's075_created_graph',
            graphVersion: 1,
            graph: _setAssetAmountGraph(),
            automaticActions: [
              _automaticAction(
                id: 's075_created_action',
                trigger: 's075_created_trigger',
                graphId: 's075_created_graph',
                event: LocalLifecycleEventKind.recordCreated,
              ),
            ],
            automaticActionScope: _scope,
          ),
        );
        await fixture.store.activateLocalConditionActionGraph(
          request: LocalConditionActionActivationRequest(
            moduleId: _module,
            docTypeName: 'Asset',
            graphId: 's075_updated_graph',
            graphVersion: 1,
            graph: _noOpAssetGraph(),
            automaticActions: [
              _automaticAction(
                id: 's075_updated_action',
                trigger: 's075_updated_trigger',
                graphId: 's075_updated_graph',
              ),
            ],
            automaticActionScope: _scope,
          ),
        );
        final created = await fixture.store.createRecord(
          moduleId: _module,
          docTypeName: 'Asset',
          scope: _scope,
          recordId: 's075-ancestry-asset',
          values: {'amount': 1, 'active': false},
        );

        final recovery = await fixture.store.recoverPendingLifecycleEvents(
          maxDeliveries: 4,
        );
        final repeatedRecovery = await fixture.store
            .recoverPendingLifecycleEvents(maxDeliveries: 4);
        final outbox = await _queryRows(
          fixture.path,
          localLifecycleEventOutboxTableName,
          where: 'trigger_id IN (?, ?)',
          whereArgs: ['s075_created_trigger', 's075_updated_trigger'],
        );
        final receipts = await _queryRows(
          fixture.path,
          localConditionActionReceiptsTableName,
        );
        final after = await fixture.store.getRecord(
          moduleId: _module,
          docTypeName: 'Asset',
          recordId: created.recordId,
          scope: _scope,
        );
        final nested = outbox.singleWhere(
          (row) => row['trigger_id'] == 's075_updated_trigger',
        );
        final payload = jsonDecode(nested['payload_json']! as String) as Map;
        final chain = (payload['chain'] as List).cast<String>();

        expect(recovery.completedCount, 2);
        expect(recovery.deadLetteredCount, 0);
        expect(repeatedRecovery.dispatchCalls, 1);
        expect(
          repeatedRecovery.stopReason,
          LocalLifecycleRecoveryStopReason.noWork,
        );
        expect(outbox, hasLength(2));
        expect(outbox.map((row) => row['state']), everyElement('COMPLETED'));
        expect(chain, ['s075_created_trigger', 's075_updated_trigger']);
        expect(receipts, hasLength(2));
        expect(after?.revision, 2);
        expect(after?.values['amount'], 9);
      } finally {
        await _closeFixture(fixture);
      }
    },
  );

  test(
    'S075-NATIVE15 later field denial rolls back earlier automatic effects and records a terminal delivery failure',
    () async {
      final recordUpdates = <SqfliteLoggerSqlEvent<int>>[];
      // The experimental logger is confined to this test to observe the
      // intermediate SQL write before the transaction rolls it back.
      // ignore: experimental_member_use
      final factory = SqfliteDatabaseFactoryLogger(
        databaseFactoryFfiNoIsolate,
        options: SqfliteLoggerOptions(
          log: (event) {
            if (event is SqfliteLoggerSqlEvent<int> &&
                event.type == SqliteSqlCommandType.update &&
                event.sql.startsWith('UPDATE local_extension_records SET ') &&
                event.result == 1) {
              recordUpdates.add(event);
            }
          },
        ),
      );
      final fixture = await _openFixture(factory: factory);
      try {
        await fixture.store.activateLocalConditionActionGraph(
          request: LocalConditionActionActivationRequest(
            moduleId: _module,
            docTypeName: 'Asset',
            graphId: 's075_partial_failure_graph',
            graphVersion: 1,
            graph: _partialFailureGraph(),
            automaticActions: [
              _automaticAction(
                id: 's075_partial_failure_action',
                trigger: 's075_partial_failure_trigger',
                graphId: 's075_partial_failure_graph',
                event: LocalLifecycleEventKind.recordCreated,
              ),
            ],
            automaticActionScope: _scope,
          ),
        );
        final member = await fixture.store.createLocalUser(
          username: 's075_partial_denied_member',
          displayName: 'S075 field-limited member',
          password: 'S075-member-password',
        );
        final role = await fixture.store.createLocalRole(
          name: 'S075 amount-only updater',
        );
        await fixture.store.assignLocalRole(
          userId: member.userId,
          roleId: role.roleId,
        );
        for (final permission in [
          'platform.records.create',
          'platform.records.read',
          'platform.records.update',
        ]) {
          await fixture.store.setLocalRolePermission(
            roleId: role.roleId,
            permission: permission,
            effect: LocalPermissionEffect.allow,
          );
        }
        await expectLater(
          fixture.store.setLocalExtensionRolePermission(
            roleId: role.roleId,
            moduleId: _module,
            docTypeName: 'Asset',
            operation: 'update',
            permission: 'extension.com_example_s075_safety.asset.amount.write',
            effect: LocalPermissionEffect.allow,
          ),
          throwsA(
            isA<ExtensionStoreException>().having(
              (error) => error.code,
              'code',
              'LOCAL_PERMISSION_DENIED',
            ),
          ),
        );
        await fixture.store.setLocalExtensionRolePermission(
          roleId: role.roleId,
          moduleId: _module,
          docTypeName: 'Asset',
          operation: 'update',
          permission: 'extension.com_example_s075_safety.asset.update',
          effect: LocalPermissionEffect.allow,
        );
        for (final operation in ['create', 'read', 'update']) {
          await fixture.store.setLocalRecordPolicy(
            roleId: role.roleId,
            moduleId: _module,
            docTypeName: 'Asset',
            operation: operation,
            effect: 'ALLOW',
            predicate: const {'op': 'true'},
          );
        }
        await setFixtureFieldPolicies(
          path: fixture.path,
          owner: _owner,
          password: _password,
          roleId: role.roleId,
          moduleId: _module,
          docTypeName: 'Asset',
          policies: const [
            ('amount', 'create', 'ALLOW'),
            ('locked', 'create', 'ALLOW'),
            ('active', 'create', 'ALLOW'),
            ('amount', 'read', 'ALLOW'),
            ('locked', 'read', 'ALLOW'),
            ('amount', 'update', 'ALLOW'),
            ('locked', 'update', 'DENY'),
          ],
        );
        fixture.store.signOutLocalOwner();
        final session = await fixture.store.internalAuthenticateLocalUser(
          username: 's075_partial_denied_member',
          password: 'S075-member-password',
        );
        expect(session?.userId, member.userId);
        final asset = await fixture.store.createRecord(
          moduleId: _module,
          docTypeName: 'Asset',
          scope: _scope,
          recordId: 's075-partial-rollback',
          values: {'amount': 2, 'locked': 1, 'active': false},
        );

        recordUpdates.clear();
        final recovery = await fixture.store.recoverPendingLifecycleEvents(
          maxDeliveries: 2,
        );
        final outbox = await _queryRows(
          fixture.path,
          localLifecycleEventOutboxTableName,
          where: 'trigger_id = ?',
          whereArgs: ['s075_partial_failure_trigger'],
        );
        final receipts = await _queryRows(
          fixture.path,
          localConditionActionReceiptsTableName,
        );
        final after = await fixture.store.getRecord(
          moduleId: _module,
          docTypeName: 'Asset',
          recordId: asset.recordId,
          scope: _scope,
        );

        expect(recovery.deadLetteredCount, 1);
        expect(outbox, hasLength(1));
        expect(outbox.single['state'], 'DEAD');
        expect(outbox.single['attempts'], 1);
        expect(
          outbox.single['last_error_code'],
          'AUTOMATION_EXECUTION_REJECTED',
        );
        // Observe the successful SQLite statement even though the delivery
        // transaction ultimately rolls it back.
        expect(recordUpdates, hasLength(1));
        expect(
          recordUpdates.single.arguments,
          contains(canonicalJson({'amount': 9, 'locked': 1, 'active': false})),
        );
        expect(receipts, isEmpty);
        expect(after?.revision, asset.revision);
        expect(after?.values['amount'], 2);
        expect(after?.values['locked'], 1);
      } finally {
        await _closeFixture(fixture);
      }
    },
  );
}
