// S073 Native store-composition source cases. Authored only; all NOT_RUN.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/events/local_lifecycle_automation_binding_repository.dart';
import 'package:ventio_native_client/src/events/local_lifecycle_event_outbox_repository.dart';
import 'package:ventio_native_client/src/identity/local_identity_repository.dart';
import 'package:ventio_native_client/src/local_data/local_store_transaction.dart';
import 'package:ventio_native_client/src/records/local_condition_action_repository.dart';
import 'package:ventio_native_client/src/records/local_record_field_permissions_repository.dart';
import 'package:ventio_native_client/src/schema/local_schema_repository.dart';
import 'package:ventio_native_client/src/records/local_record_repository.dart'
    show LocalLifecycleMutationContext;

const _moduleId = 'com.example.s073_store_hooks';
const _username = 's073_store_owner';
const _password = 'S073-store-owner-password-2026!';
const _scope = RecordScope(
  organizationId: 's073-store-org',
  companyId: 's073-store-company',
  branchId: 's073-store-branch',
);

Map<String, dynamic> _docType() => {
  'name': 'Ticket',
  'moduleId': _moduleId,
  'schemaVersion': 1,
  'kind': 'operational',
  'label': 'Ticket',
  'labelKey': 'extension.com_example_s073_store_hooks.ticket.label',
  'operations': ['read', 'create', 'update', 'delete'],
  'permissions': {
    'read': 'extension.com_example_s073_store_hooks.ticket.read',
    'create': 'extension.com_example_s073_store_hooks.ticket.create',
    'update': 'extension.com_example_s073_store_hooks.ticket.update',
    'delete': 'extension.com_example_s073_store_hooks.ticket.delete',
  },
  'fields': [
    {
      'name': 'title',
      'type': 'text',
      'required': true,
      'maxLength': 120,
      'label': 'Title',
      'labelKey': 'extension.com_example_s073_store_hooks.ticket.title',
    },
    {
      'name': 'documentState',
      'type': 'enum',
      'required': true,
      'readOnly': true,
      'default': 'draft',
      'label': 'State',
      'labelKey': 'extension.com_example_s073_store_hooks.ticket.state',
      'enumValues': ['draft', 'submitted'],
      'enumLabels': {
        'draft': {
          'label': 'Draft',
          'labelKey':
              'extension.com_example_s073_store_hooks.ticket.state.draft',
        },
        'submitted': {
          'label': 'Submitted',
          'labelKey':
              'extension.com_example_s073_store_hooks.ticket.state.submitted',
        },
      },
    },
  ],
  'documentLifecycle': {
    'stateField': 'documentState',
    'initialState': 'draft',
    'states': [
      {'id': 'draft', 'mutable': true, 'deletable': true},
      {'id': 'submitted', 'mutable': false, 'deletable': false},
    ],
    'transitions': [
      {
        'id': 'submit',
        'from': 'draft',
        'to': 'submitted',
        'permission': 'extension.com_example_s073_store_hooks.ticket.submit',
      },
    ],
  },
  'ui': {
    'listColumns': ['title'],
    'formFields': ['title', 'documentState'],
  },
};

AutomaticActionDefinition _definition(
  LocalLifecycleEventKind kind,
  String triggerId,
) => AutomaticActionDefinition.fromJson({
  'id': '${triggerId}_automation',
  'version': 1,
  'triggerId': triggerId,
  'graph': {'id': '${triggerId}_graph', 'version': 1},
  'event': {'kind': kind.wireName, 'phase': 'afterCommit'},
  'executionIdentity': 'eventActor',
  'enabled': true,
  'retry': {'maxAttempts': 3, 'initialDelaySeconds': 1, 'maxDelaySeconds': 4},
});

ConditionActionGraph _approvedGraph() => ConditionActionGraph.fromJson({
  'version': 1,
  'entry': 'end',
  'nodes': [
    {'id': 'end', 'kind': 'end'},
  ],
});

Future<void> _installBindings(String path) async {
  final database = await databaseFactoryFfiNoIsolate.openDatabase(
    path,
    options: OpenDatabaseOptions(version: 28, singleInstance: false),
  );
  final transactions = LocalStoreTransactionCoordinator(database, path);
  final identity = LocalIdentityRepository(
    transactions: transactions,
    enforceIdentity: true,
    clock: DateTime.now,
  );
  await identity.authenticateLocalOwner(
    username: _username,
    password: _password,
  );
  final repository = LocalLifecycleAutomationBindingRepository(
    transactions: transactions,
  );
  await transactions.runRetryingWrite((transaction) async {
    for (final (kind, trigger) in const [
      (LocalLifecycleEventKind.recordCreated, 'ticket_created'),
      (LocalLifecycleEventKind.recordUpdated, 'ticket_updated'),
      (LocalLifecycleEventKind.recordTransitioned, 'ticket_transitioned'),
    ]) {
      final definition = _definition(kind, trigger);
      await repository.activateApprovedWithin(
        transaction,
        workspaceId: identity.authenticatedLocalSession!.workspaceId,
        moduleId: _moduleId,
        docTypeName: 'Ticket',
        scope: _scope,
        definition: definition,
        approvedGraph: definition.graph,
        graph: _approvedGraph(),
      );
    }
  });
  await transactions.close();
}

Future<void> _allowGraphMemberFields(String path, String roleId) async {
  final database = await databaseFactoryFfiNoIsolate.openDatabase(
    path,
    options: OpenDatabaseOptions(singleInstance: false),
  );
  try {
    final transactions = LocalStoreTransactionCoordinator(database, path);
    final identity = LocalIdentityRepository(
      transactions: transactions,
      enforceIdentity: true,
      clock: DateTime.now,
    );
    final schema = LocalSchemaRepository(
      transactions: transactions,
      identity: identity,
    );
    final policies = LocalRecordFieldPermissionsRepository(
      transactions: transactions,
      identity: identity,
      schema: schema,
    );
    await identity.authenticateLocalOwner(
      username: _username,
      password: _password,
    );
    for (final (fieldPath, operation) in const [
      ('title', 'read'),
      ('title', 'update'),
      ('documentState', 'read'),
    ]) {
      await policies.setPolicy(
        roleId: roleId,
        moduleId: _moduleId,
        docTypeName: 'Ticket',
        fieldPath: fieldPath,
        operation: operation,
        effect: 'ALLOW',
      );
    }
  } finally {
    await database.close();
  }
}

Future<List<Map<String, Object?>>> _outboxRows(String path) async {
  final database = await databaseFactoryFfiNoIsolate.openDatabase(
    path,
    options: OpenDatabaseOptions(version: 28, singleInstance: false),
  );
  try {
    return await database.query(localLifecycleEventOutboxTableName);
  } finally {
    await database.close();
  }
}

ConditionActionGraph _beforeCommitGraph() {
  final title = {
    'record': 'ticket',
    'moduleId': _moduleId,
    'docType': 'Ticket',
    'field': 'title',
  };
  return ConditionActionGraph.fromJson({
    'version': 1,
    'entry': 'is_draft',
    'nodes': [
      {
        'id': 'is_draft',
        'kind': 'branch',
        'condition': {
          'op': 'eq',
          'args': [
            {
              'field': {...title, 'field': 'documentState'},
            },
            const BusinessRuleLiteralExpression(
              BusinessRuleValueType.enumeration,
              'draft',
            ).toJson(),
          ],
        },
        'whenTrue': 'same_value',
        'whenFalse': 'done',
        'whenNull': 'done',
      },
      {
        'id': 'same_value',
        'kind': 'action',
        'action': {
          'kind': 'setField',
          'target': title,
          'value': {'field': Map<String, Object?>.of(title)},
          'permission': 'extension.com_example_s073_store_hooks.ticket.update',
        },
        'next': 'done',
      },
      {'id': 'done', 'kind': 'end'},
    ],
  });
}

List<AutomaticActionDefinition> _beforeCommitBindings() => [
  for (final (kind, suffix) in const [
    (LocalLifecycleEventKind.recordCreated, 'created'),
    (LocalLifecycleEventKind.recordUpdated, 'updated'),
    (LocalLifecycleEventKind.recordTransitioned, 'transitioned'),
    (LocalLifecycleEventKind.recordDeleted, 'deleted'),
  ])
    AutomaticActionDefinition.fromJson({
      'id': 's073_before_${suffix}_automation',
      'version': 1,
      'triggerId': 's073_before_${suffix}_trigger',
      'graph': {'id': 's073_before_commit_graph', 'version': 1},
      'event': {'kind': kind.wireName, 'phase': 'beforeCommit'},
      'executionIdentity': 'eventActor',
      'enabled': true,
      'retry': {
        'maxAttempts': 1,
        'initialDelaySeconds': 1,
        'maxDelaySeconds': 4,
      },
    }),
];

Future<List<Map<String, Object?>>> _beforeCommitReceipts(String path) async {
  final database = await databaseFactoryFfiNoIsolate.openDatabase(
    path,
    options: OpenDatabaseOptions(version: 28, singleInstance: false),
  );
  try {
    return database.query(
      localConditionActionReceiptsTableName,
      where: 'graph_id = ?',
      whereArgs: ['s073_before_commit_graph'],
    );
  } finally {
    await database.close();
  }
}

void main() {
  setUpAll(sqfliteFfiInit);

  test(
    'S073-NATIVE24 LocalExtensionStore emits metadata-only after-commit events for configured mutation kinds',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        's073_store_hooks_',
      );
      final path =
          '${directory.path}${Platform.pathSeparator}workspace.sqlite3';
      var store = await LocalExtensionStore.open(
        factory: databaseFactoryFfiNoIsolate,
        path: path,
        singleInstance: false,
      );
      addTearDown(() async {
        await store.close();
        await directory.delete(recursive: true);
      });
      await store.createLocalWorkspace(
        workspaceName: 'S073 store integration',
        ownerDisplayName: 'S073 Store Owner',
        username: _username,
        password: _password,
      );
      await store.createExtension(
        moduleId: _moduleId,
        displayName: 'S073 Store Hooks',
        description: 'Source integration fixture.',
      );
      await store.saveDocType(_docType());
      await store.activate(_moduleId);
      final storeDb = await databaseFactoryFfiNoIsolate.openDatabase(
        path,
        options: OpenDatabaseOptions(version: 28, singleInstance: false),
      );
      final version = (await storeDb.rawQuery(
        'PRAGMA user_version',
      )).single['user_version'];
      final tableRows = await storeDb.rawQuery(
        "SELECT name FROM sqlite_master WHERE type = 'table' AND name IN (?, ?)",
        [
          localLifecycleEventOutboxTableName,
          localLifecycleAutomationBindingsTableName,
        ],
      );
      await storeDb.close();
      await store.close();
      expect(version, 28);
      expect(tableRows.map((row) => row['name']).toSet(), {
        localLifecycleEventOutboxTableName,
        localLifecycleAutomationBindingsTableName,
      });

      await _installBindings(path);
      store = await LocalExtensionStore.open(
        factory: databaseFactoryFfiNoIsolate,
        path: path,
        singleInstance: false,
      );
      await store.authenticateLocalOwner(
        username: _username,
        password: _password,
      );
      final created = await store.createRecord(
        moduleId: _moduleId,
        docTypeName: 'Ticket',
        scope: _scope,
        recordId: 'ticket-001',
        values: const {'title': 'Title must not enter event payload'},
      );
      await store.updateRecord(
        moduleId: _moduleId,
        docTypeName: 'Ticket',
        recordId: created.recordId,
        scope: _scope,
        expectedRevision: created.revision,
        values: const {'title': 'Updated title'},
      );
      final transitionRecord = await store.createRecord(
        moduleId: _moduleId,
        docTypeName: 'Ticket',
        scope: _scope,
        recordId: 'ticket-transition',
        values: const {'title': 'Transition'},
      );
      await store.transitionDocument(
        moduleId: _moduleId,
        docTypeName: 'Ticket',
        recordId: transitionRecord.recordId,
        scope: _scope,
        transitionId: 'submit',
        expectedRevision: transitionRecord.revision,
      );
      await store.deleteLocalRecord(
        moduleId: _moduleId,
        docTypeName: 'Ticket',
        recordId: 'ticket-001',
        scope: _scope,
      );

      final rows = await _outboxRows(path);
      expect(rows, hasLength(4));
      final payloads = rows
          .map((row) => jsonDecode(row['payload_json']! as String) as Map)
          .toList();
      final events = payloads
          .map((payload) => payload['event'] as Map)
          .toList();
      final kinds = events.map((event) => event['kind']).toList()..sort();
      expect(kinds, [
        'record.created',
        'record.created',
        'record.transitioned',
        'record.updated',
      ]);
      expect(kinds, isNot(contains('record.deleted')));
      expect(
        events.any(
          (event) =>
              event['kind'] == 'record.updated' &&
              ((event['target'] as Map)['recordId'] == 'ticket-transition'),
        ),
        isFalse,
      );
      expect(
        payloads.every(
          (payload) =>
              payload.keys.toSet().containsAll({'event', 'chain'}) &&
              (payload['event'] as Map).keys.toSet().containsAll({
                'logicalEventId',
                'correlationId',
                'kind',
                'actorUserId',
                'target',
              }) &&
              !(payload['event'] as Map).containsKey('recordValues'),
        ),
        isTrue,
      );
    },
  );

  test(
    'S073-NATIVE44 composed before-commit hooks cover create update transition delete and rollback',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        's073_before_commit_composed_',
      );
      final path =
          '${directory.path}${Platform.pathSeparator}workspace.sqlite3';
      var store = await LocalExtensionStore.open(
        factory: databaseFactoryFfiNoIsolate,
        path: path,
        singleInstance: false,
      );
      addTearDown(() async {
        await store.close();
        await directory.delete(recursive: true);
      });
      await store.createLocalWorkspace(
        workspaceName: 'S073 before-commit composition',
        ownerDisplayName: 'S073 Store Owner',
        username: _username,
        password: _password,
      );
      await store.createExtension(
        moduleId: _moduleId,
        displayName: 'S073 Store Hooks',
        description: 'Synthetic before-commit composition fixture.',
      );
      await store.saveDocType(_docType());
      // Graph activation requires a genuine installed package snapshot.
      final bundle = await store.exportBundle(_moduleId);
      expect(
        bundle.docTypes.single.documentLifecycle!.toJson(),
        _docType()['documentLifecycle'],
      );
      // S070 is local-only; the default Host package parser must still reject it.
      expect(
        () => ExtensionBundle.fromJson(bundle.toJson()),
        throwsA(
          isA<ContractError>().having(
            (error) => error.code,
            'code',
            'UNSUPPORTED_METADATA',
          ),
        ),
      );
      // Local packages still reject undeclared transition effects and foreign
      // permissions rather than treating lifecycle metadata as opaque JSON.
      for (final invalidEdge in [
        {'permission': 'platform.records.update'},
        {'effect': 'arbitrary-script'},
      ]) {
        final invalid =
            jsonDecode(jsonEncode(bundle.toJson())) as Map<String, dynamic>;
        final type = (invalid['docTypes'] as List).single as Map;
        final lifecycle = type['documentLifecycle'] as Map;
        final edge = (lifecycle['transitions'] as List).single as Map;
        edge.addAll(invalidEdge);
        expect(
          () => ExtensionBundle.fromJson(invalid, allowSensitiveDocTypes: true),
          throwsA(
            isA<ContractError>().having(
              (error) => error.code,
              'code',
              'INVALID_DOCUMENT_LIFECYCLE',
            ),
          ),
        );
      }
      await store.installBundle(bundle);
      await store.activate(_moduleId);
      await store.close();
      await _installBindings(path);
      store = await LocalExtensionStore.open(
        factory: databaseFactoryFfiNoIsolate,
        path: path,
        singleInstance: false,
      );
      await store.authenticateLocalOwner(
        username: _username,
        password: _password,
      );
      await store.activateLocalConditionActionGraph(
        request: LocalConditionActionActivationRequest(
          moduleId: _moduleId,
          docTypeName: 'Ticket',
          graphId: 's073_before_commit_graph',
          graphVersion: 1,
          graph: _beforeCommitGraph(),
          automaticActions: _beforeCommitBindings(),
          automaticActionScope: _scope,
        ),
      );

      final created = await store.createRecord(
        moduleId: _moduleId,
        docTypeName: 'Ticket',
        scope: _scope,
        recordId: 'ticket-created',
        values: const {'title': 'Created'},
      );
      final updated = await store.updateRecord(
        moduleId: _moduleId,
        docTypeName: 'Ticket',
        recordId: created.recordId,
        scope: _scope,
        expectedRevision: created.revision,
        values: const {'title': 'Updated'},
      );
      // A member with platform and row update rights is not implicitly
      // granted a graph's extension-specific permission.
      final member = await store.createLocalUser(
        username: 's073_graph_member',
        displayName: 'Graph member',
        password: 'S073-graph-member-password-2026!',
      );
      final role = await store.createLocalRole(name: 'S073 graph member');
      await store.assignLocalRole(userId: member.userId, roleId: role.roleId);
      for (final permission in [
        'platform.records.read',
        'platform.records.update',
        'platform.extensions.read',
      ]) {
        await store.setLocalRolePermission(
          roleId: role.roleId,
          permission: permission,
          effect: LocalPermissionEffect.allow,
        );
      }
      for (final operation in ['read', 'update']) {
        await store.setLocalRecordPolicy(
          roleId: role.roleId,
          moduleId: _moduleId,
          docTypeName: 'Ticket',
          operation: operation,
          effect: 'ALLOW',
          predicate: const {'op': 'true'},
        );
      }
      await _allowGraphMemberFields(path, role.roleId);
      store.signOutLocalOwner();
      await store.internalAuthenticateLocalUser(
        username: 's073_graph_member',
        password: 'S073-graph-member-password-2026!',
      );
      await expectLater(
        store.updateRecord(
          moduleId: _moduleId,
          docTypeName: 'Ticket',
          recordId: created.recordId,
          scope: _scope,
          expectedRevision: updated.revision,
          values: const {'title': 'Denied member mutation'},
        ),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'LOCAL_PERMISSION_DENIED',
          ),
        ),
      );
      store.signOutLocalOwner();
      await store.authenticateLocalOwner(
        username: _username,
        password: _password,
      );
      final afterDenied = await store.getRecord(
        moduleId: _moduleId,
        docTypeName: 'Ticket',
        recordId: created.recordId,
        scope: _scope,
      );
      expect(afterDenied?.values['title'], 'Updated');
      expect(afterDenied?.revision, updated.revision);
      expect(await _beforeCommitReceipts(path), hasLength(2));

      final transitionTarget = await store.createRecord(
        moduleId: _moduleId,
        docTypeName: 'Ticket',
        scope: _scope,
        recordId: 'ticket-transition',
        values: const {'title': 'Transition'},
      );
      final transitioned = await store.transitionDocument(
        moduleId: _moduleId,
        docTypeName: 'Ticket',
        recordId: transitionTarget.recordId,
        scope: _scope,
        transitionId: 'submit',
        expectedRevision: transitionTarget.revision,
      );
      expect(transitioned.values['documentState'], 'submitted');
      expect(transitioned.values['title'], 'Transition');
      expect(transitioned.revision, transitionTarget.revision + 1);
      await expectLater(
        store.updateRecord(
          moduleId: _moduleId,
          docTypeName: 'Ticket',
          recordId: transitionTarget.recordId,
          scope: _scope,
          expectedRevision: transitioned.revision,
          values: const {'title': 'Locked edit'},
        ),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'DOCUMENT_NOT_MUTABLE',
          ),
        ),
      );
      await store.createRecord(
        moduleId: _moduleId,
        docTypeName: 'Ticket',
        scope: _scope,
        recordId: 'ticket-rollback',
        values: const {'title': 'Rollback source'},
      );
      await store.deleteLocalRecord(
        moduleId: _moduleId,
        docTypeName: 'Ticket',
        recordId: created.recordId,
        scope: _scope,
      );
      expect(await _beforeCommitReceipts(path), hasLength(6));

      await store.close();
      final database = await databaseFactoryFfiNoIsolate.openDatabase(
        path,
        options: OpenDatabaseOptions(version: 28, singleInstance: false),
      );
      await database.update(
        localConditionActionGraphsTableName,
        {'graph_json': canonicalJson(_approvedGraph().toJson())},
        where: 'graph_id = ?',
        whereArgs: ['s073_before_commit_graph'],
      );
      await database.close();
      store = await LocalExtensionStore.open(
        factory: databaseFactoryFfiNoIsolate,
        path: path,
        singleInstance: false,
      );
      await store.authenticateLocalOwner(
        username: _username,
        password: _password,
      );
      await expectLater(
        store.updateRecord(
          moduleId: _moduleId,
          docTypeName: 'Ticket',
          recordId: 'ticket-rollback',
          scope: _scope,
          expectedRevision: 1,
          values: const {'title': 'Must roll back'},
        ),
        throwsA(isA<ExtensionStoreException>()),
      );
      final unchanged = await store.getRecord(
        moduleId: _moduleId,
        docTypeName: 'Ticket',
        recordId: 'ticket-rollback',
        scope: _scope,
      );
      expect(unchanged?.values['title'], 'Rollback source');
      expect(await _beforeCommitReceipts(path), hasLength(6));
      expect(updated.values['title'], 'Updated');
    },
  );

  test(
    'S073-NATIVE25 invalid, denied, and rolled-back record mutations enqueue no lifecycle event',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        's073_store_hooks_denied_',
      );
      final path =
          '${directory.path}${Platform.pathSeparator}workspace.sqlite3';
      var store = await LocalExtensionStore.open(
        factory: databaseFactoryFfiNoIsolate,
        path: path,
        singleInstance: false,
      );
      addTearDown(() async {
        await store.close();
        await directory.delete(recursive: true);
      });
      await store.createLocalWorkspace(
        workspaceName: 'S073 denied mutation',
        ownerDisplayName: 'S073 Store Owner',
        username: _username,
        password: _password,
      );
      await store.createExtension(
        moduleId: _moduleId,
        displayName: 'S073 Store Hooks',
        description: 'Source integration fixture.',
      );
      await store.saveDocType(_docType());
      await store.activate(_moduleId);
      await store.close();
      await _installBindings(path);
      store = await LocalExtensionStore.open(
        factory: databaseFactoryFfiNoIsolate,
        path: path,
        singleInstance: false,
      );
      await store.authenticateLocalOwner(
        username: _username,
        password: _password,
      );
      await expectLater(
        store.createRecord(
          moduleId: _moduleId,
          docTypeName: 'Ticket',
          scope: _scope,
          recordId: 'ticket-invalid',
          values: const {},
        ),
        throwsA(isA<ExtensionStoreException>()),
      );
      expect(await _outboxRows(path), isEmpty);
      store.signOutLocalOwner();
      await expectLater(
        store.createRecord(
          moduleId: _moduleId,
          docTypeName: 'Ticket',
          scope: _scope,
          recordId: 'ticket-denied',
          values: const {'title': 'Denied'},
        ),
        throwsA(isA<ExtensionStoreException>()),
      );
      expect(await _outboxRows(path), isEmpty);
    },
  );

  test(
    'S073-NATIVE26 binding overflow fails the mutation transaction with no record or outbox row',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        's073_store_hooks_overflow_',
      );
      final path =
          '${directory.path}${Platform.pathSeparator}workspace.sqlite3';
      var store = await LocalExtensionStore.open(
        factory: databaseFactoryFfiNoIsolate,
        path: path,
        singleInstance: false,
      );
      addTearDown(() async {
        await store.close();
        await directory.delete(recursive: true);
      });
      await store.createLocalWorkspace(
        workspaceName: 'S073 binding overflow',
        ownerDisplayName: 'S073 Store Owner',
        username: _username,
        password: _password,
      );
      await store.createExtension(
        moduleId: _moduleId,
        displayName: 'S073 Store Hooks',
        description: 'Source integration fixture.',
      );
      await store.saveDocType(_docType());
      await store.activate(_moduleId);
      await store.close();
      await _installBindings(path);

      final database = await databaseFactoryFfiNoIsolate.openDatabase(
        path,
        options: OpenDatabaseOptions(version: 28, singleInstance: false),
      );
      final transactions = LocalStoreTransactionCoordinator(database, path);
      final identity = LocalIdentityRepository(
        transactions: transactions,
        enforceIdentity: true,
        clock: DateTime.now,
      );
      await identity.authenticateLocalOwner(
        username: _username,
        password: _password,
      );
      final bindings = LocalLifecycleAutomationBindingRepository(
        transactions: transactions,
      );
      await transactions.runRetryingWrite((transaction) async {
        for (
          var index = 0;
          index < maxLocalLifecycleAutomationTriggersPerEvent;
          index++
        ) {
          final definition = _definition(
            LocalLifecycleEventKind.recordCreated,
            'overflow_trigger_$index',
          );
          await bindings.activateApprovedWithin(
            transaction,
            workspaceId: identity.authenticatedLocalSession!.workspaceId,
            moduleId: _moduleId,
            docTypeName: 'Ticket',
            scope: _scope,
            definition: definition,
            approvedGraph: definition.graph,
            graph: _approvedGraph(),
          );
        }
      });
      await transactions.close();

      store = await LocalExtensionStore.open(
        factory: databaseFactoryFfiNoIsolate,
        path: path,
        singleInstance: false,
      );
      await store.authenticateLocalOwner(
        username: _username,
        password: _password,
      );
      await expectLater(
        store.createRecord(
          moduleId: _moduleId,
          docTypeName: 'Ticket',
          scope: _scope,
          recordId: 'ticket-overflow',
          values: const {'title': 'Must roll back'},
        ),
        throwsA(isA<ContractError>()),
      );
      expect(
        await store.getRecord(
          moduleId: _moduleId,
          docTypeName: 'Ticket',
          recordId: 'ticket-overflow',
          scope: _scope,
        ),
        isNull,
      );
      expect(await _outboxRows(path), isEmpty);
    },
  );

  test(
    'S073-NATIVE27 nested mutation context preserves the trusted delivery chain and rejects mismatched current trigger',
    () {
      final event = LocalLifecycleEventEnvelope(
        logicalEventId: 's073-nested-event',
        correlationId: 's073-nested-correlation',
        kind: LocalLifecycleEventKind.recordUpdated,
        actorUserId: 's073-nested-actor',
        target: LocalLifecycleEventTarget(
          organizationId: _scope.organizationId,
          companyId: _scope.companyId,
          branchId: _scope.branchId,
          moduleId: _moduleId,
          docTypeName: 'Ticket',
          recordId: 'ticket-nested',
        ),
      );
      LocalLifecycleOutboxDelivery delivery(List<String> ancestry) {
        return LocalLifecycleOutboxDelivery(
          key: LocalLifecycleEventDeliveryKey.forTrigger(
            event: event,
            triggerId: 'current_trigger',
          ),
          workspaceId: 's073-nested-workspace',
          event: event,
          chain: LocalLifecycleEventChain(ancestry),
          state: LocalLifecycleOutboxState.leased,
          attempt: 1,
          availableAtUtc: DateTime.utc(2026, 12, 5),
          leaseToken: 's073-nested-lease',
          leaseExpiresAtUtc: DateTime.utc(2026, 12, 5, 0, 2),
        );
      }

      final context = LocalLifecycleMutationContext.fromDelivery(
        delivery(['parent_trigger', 'current_trigger']),
      );
      expect(context.ancestry, ['parent_trigger', 'current_trigger']);
      expect(
        () => LocalLifecycleMutationContext.fromDelivery(
          delivery(['parent_trigger']),
        ),
        throwsA(isA<ContractError>()),
      );
    },
  );
}
