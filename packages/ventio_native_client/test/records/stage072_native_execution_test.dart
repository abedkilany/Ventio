// S072 Native manual execution source cases. Authored, NOT_RUN under D-W02-003.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/audit/local_audit_event_repository.dart';
import 'package:ventio_native_client/src/platform/applications/local_application_service.dart';
import 'package:ventio_native_client/src/platform/audit/local_audit_trail_service.dart';

import '../support/local_field_policy_fixture.dart';

const _module = 'com.example.s072_manual';
const _ownerName = 's072_manual_owner';
const _password = 'S072-manual-owner-password';
const _scope = RecordScope(
  organizationId: 's072-org',
  companyId: 's072-company',
  branchId: 's072-branch',
);

Map<String, dynamic> _assetDefinition({bool lifecycle = false}) => {
  'name': 'Asset',
  'moduleId': _module,
  'schemaVersion': 1,
  'kind': 'operational',
  'label': 'Asset',
  'labelKey': 'extension.com_example_s072_manual.asset.title',
  'operations': ['read', 'create', 'update', 'delete'],
  'permissions': {
    'read': 'extension.com_example_s072_manual.asset.read',
    'create': 'extension.com_example_s072_manual.asset.create',
    'update': 'extension.com_example_s072_manual.asset.update',
    'delete': 'extension.com_example_s072_manual.asset.delete',
  },
  if (lifecycle)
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
          'permission': 'extension.com_example_s072_manual.asset.submit',
        },
      ],
    },
  'fields': [
    {
      'name': 'name',
      'type': 'text',
      'required': true,
      'maxLength': 120,
      'label': 'Name',
      'labelKey': 'extension.com_example_s072_manual.asset.name',
    },
    {
      'name': 'amount',
      'type': 'integer',
      'required': true,
      'label': 'Amount',
      'labelKey': 'extension.com_example_s072_manual.asset.amount',
    },
    {
      'name': 'active',
      'type': 'boolean',
      'required': false,
      'label': 'Active',
      'labelKey': 'extension.com_example_s072_manual.asset.active',
    },
    if (lifecycle)
      {
        'name': 'documentState',
        'type': 'enum',
        'required': true,
        'readOnly': true,
        'default': 'draft',
        'label': 'State',
        'labelKey': 'extension.com_example_s072_manual.asset.state',
        'enumValues': ['draft', 'submitted'],
        'enumLabels': {
          'draft': {
            'label': 'Draft',
            'labelKey': 'extension.com_example_s072_manual.asset.draft',
          },
          'submitted': {
            'label': 'Submitted',
            'labelKey': 'extension.com_example_s072_manual.asset.submitted',
          },
        },
      },
  ],
  'ui': {
    'listColumns': ['name', 'amount'],
    'formFields': ['name', 'amount', if (lifecycle) 'documentState'],
    'detailFields': ['name', 'amount', if (lifecycle) 'documentState'],
  },
};

Map<String, dynamic> _noteDefinition() => {
  'name': 'Note',
  'moduleId': _module,
  'schemaVersion': 1,
  'kind': 'operational',
  'label': 'Note',
  'labelKey': 'extension.com_example_s072_manual.note.title',
  'operations': ['read', 'create', 'update', 'delete'],
  'permissions': {
    'read': 'extension.com_example_s072_manual.note.read',
    'create': 'extension.com_example_s072_manual.note.create',
    'update': 'extension.com_example_s072_manual.note.update',
    'delete': 'extension.com_example_s072_manual.note.delete',
  },
  'fields': [
    {
      'name': 'name',
      'type': 'text',
      'required': true,
      'maxLength': 120,
      'label': 'Name',
      'labelKey': 'extension.com_example_s072_manual.note.name',
    },
    {
      'name': 'amount',
      'type': 'integer',
      'required': true,
      'label': 'Amount',
      'labelKey': 'extension.com_example_s072_manual.note.amount',
    },
  ],
  'ui': {
    'listColumns': ['name', 'amount'],
    'formFields': ['name', 'amount'],
    'detailFields': ['name', 'amount'],
  },
};

BusinessRuleFieldReference _ref(String alias, String docType, String field) =>
    BusinessRuleFieldReference(
      recordAlias: alias,
      moduleId: _module,
      docTypeName: docType,
      fieldName: field,
    );

Map<String, dynamic> _copyGraph() => ConditionActionGraph.fromJson({
  'version': 1,
  'entry': 'copy',
  'nodes': [
    {
      'id': 'copy',
      'kind': 'action',
      'action': {
        'kind': 'createRecord',
        'target': {'record': 'note', 'moduleId': _module, 'docType': 'Note'},
        'assignments': [
          {
            'field': _ref('note', 'Note', 'name').toJson(),
            'value': BusinessRuleFieldExpression(
              _ref('asset', 'Asset', 'name'),
            ).toJson(),
          },
          {
            'field': _ref('note', 'Note', 'amount').toJson(),
            'value': BusinessRuleFieldExpression(
              _ref('asset', 'Asset', 'amount'),
            ).toJson(),
          },
        ],
        'permission': 'extension.com_example_s072_manual.note.create',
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
}).toJson();

Map<String, dynamic> _createdReferenceGraph() => ConditionActionGraph.fromJson({
  'version': 1,
  'entry': 'create',
  'nodes': [
    {
      'id': 'create',
      'kind': 'action',
      'action': {
        'kind': 'createRecord',
        'target': {'record': 'note', 'moduleId': _module, 'docType': 'Note'},
        'assignments': [
          {
            'field': _ref('note', 'Note', 'name').toJson(),
            'value': const BusinessRuleLiteralExpression(
              BusinessRuleValueType.text,
              'Created note',
            ).toJson(),
          },
          {
            'field': _ref('note', 'Note', 'amount').toJson(),
            'value': const BusinessRuleLiteralExpression(
              BusinessRuleValueType.integer,
              4,
            ).toJson(),
          },
        ],
        'permission': 'extension.com_example_s072_manual.note.create',
      },
      'next': 'consume',
    },
    {
      'id': 'consume',
      'kind': 'action',
      'action': {
        'kind': 'setField',
        'target': _ref('asset', 'Asset', 'amount').toJson(),
        'value': BusinessRuleFieldExpression(
          _ref('note', 'Note', 'amount'),
        ).toJson(),
        'permission': 'extension.com_example_s072_manual.asset.update',
      },
      'next': 'done',
    },
    {'id': 'done', 'kind': 'end'},
  ],
}).toJson();

Map<String, dynamic> _updateGraph() => ConditionActionGraph.fromJson({
  'version': 1,
  'entry': 'update',
  'nodes': [
    {
      'id': 'update',
      'kind': 'action',
      'action': {
        'kind': 'setField',
        'target': _ref('asset', 'Asset', 'amount').toJson(),
        'value': const BusinessRuleLiteralExpression(
          BusinessRuleValueType.integer,
          9,
        ).toJson(),
        'permission': 'extension.com_example_s072_manual.asset.update',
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
}).toJson();

Map<String, dynamic> _branchGraph() => ConditionActionGraph.fromJson({
  'version': 1,
  'entry': 'branch',
  'nodes': [
    {
      'id': 'branch',
      'kind': 'branch',
      'condition': BusinessRuleFieldExpression(
        _ref('asset', 'Asset', 'active'),
      ).toJson(),
      'whenTrue': 'update',
      'whenFalse': 'false_end',
      'whenNull': 'null_message',
    },
    {
      'id': 'update',
      'kind': 'action',
      'action': {
        'kind': 'setField',
        'target': _ref('asset', 'Asset', 'amount').toJson(),
        'value': const BusinessRuleLiteralExpression(
          BusinessRuleValueType.integer,
          5,
        ).toJson(),
        'permission': 'extension.com_example_s072_manual.asset.update',
      },
      'next': 'true_end',
    },
    {
      'id': 'null_message',
      'kind': 'action',
      'action': {
        'kind': 'showMessage',
        'messageKey': 'native.ui.form_save_failed',
      },
      'next': 'null_end',
    },
    {'id': 'true_end', 'kind': 'end'},
    {'id': 'false_end', 'kind': 'end'},
    {'id': 'null_end', 'kind': 'end'},
  ],
}).toJson();

Map<String, dynamic> _rollbackGraph() => ConditionActionGraph.fromJson({
  'version': 1,
  'entry': 'first',
  'nodes': [
    {
      'id': 'first',
      'kind': 'action',
      'action': {
        'kind': 'setField',
        'target': _ref('asset', 'Asset', 'amount').toJson(),
        'value': const BusinessRuleLiteralExpression(
          BusinessRuleValueType.integer,
          7,
        ).toJson(),
        'permission': 'extension.com_example_s072_manual.asset.update',
      },
      'next': 'locked',
    },
    {
      'id': 'locked',
      'kind': 'action',
      'action': {
        'kind': 'setField',
        'target': _ref('locked', 'Asset', 'amount').toJson(),
        'value': const BusinessRuleLiteralExpression(
          BusinessRuleValueType.integer,
          8,
        ).toJson(),
        'permission': 'extension.com_example_s072_manual.asset.update',
      },
      'next': 'done',
    },
    {'id': 'done', 'kind': 'end'},
  ],
}).toJson();

class _Fixture {
  const _Fixture(this.directory, this.store, this.path);
  final Directory directory;
  final LocalExtensionStore store;
  final String path;
}

Future<_Fixture> _openFixture({bool lifecycle = false}) async {
  final directory = await Directory.systemTemp.createTemp('s072_native_');
  final path = '${directory.path}${Platform.pathSeparator}workspace.sqlite3';
  final store = await LocalExtensionStore.open(
    factory: databaseFactoryFfiNoIsolate,
    path: path,
    enforceLocalIdentity: true,
    singleInstance: false,
  );
  await store.createLocalWorkspace(
    workspaceName: 'S072 manual execution workspace',
    ownerDisplayName: 'S072 Owner',
    username: _ownerName,
    password: _password,
  );
  await store.authenticateLocalOwner(username: _ownerName, password: _password);
  await store.createExtension(
    moduleId: _module,
    displayName: 'S072 manual execution fixture',
    description: 'Synthetic Stage 072 Native test package.',
  );
  await store.saveDocType(_assetDefinition(lifecycle: lifecycle));
  await store.saveDocType(_noteDefinition());
  await store.installBundle(await store.exportBundle(_module));
  await store.activate(_module);
  return _Fixture(directory, store, path);
}

Future<void> _close(_Fixture fixture, {bool deleteDirectory = true}) async {
  fixture.store.signOutLocalOwner();
  await fixture.store.close();
  if (deleteDirectory) await fixture.directory.delete(recursive: true);
}

Future<LocalExtensionStore> _reopen(_Fixture fixture) =>
    LocalExtensionStore.open(
      factory: databaseFactoryFfiNoIsolate,
      path: fixture.path,
      enforceLocalIdentity: true,
      singleInstance: false,
    );

Future<Map<String, Object?>?> _readRecordRow(
  String path,
  String recordId,
) async {
  final database = await databaseFactoryFfiNoIsolate.openDatabase(
    path,
    options: OpenDatabaseOptions(version: 28, singleInstance: false),
  );
  try {
    final rows = await database.query(
      'local_extension_records',
      columns: ['revision', 'data_json'],
      where: 'record_id = ? AND module_id = ? AND doctype_name = ?',
      whereArgs: [recordId, _module, 'Asset'],
      limit: 1,
    );
    return rows.isEmpty ? null : rows.single;
  } finally {
    await database.close();
  }
}

LocalConditionActionActivationRequest _activation(
  String graphId,
  Map<String, dynamic> graph, {
  String docType = 'Asset',
}) => LocalConditionActionActivationRequest(
  moduleId: _module,
  docTypeName: docType,
  graphId: graphId,
  graphVersion: 1,
  graph: ConditionActionGraph.fromJson(graph),
);

LocalBusinessRuleRecordBinding _binding(
  String docType,
  String recordId,
  int rev,
) => LocalBusinessRuleRecordBinding(
  moduleId: _module,
  docTypeName: docType,
  recordId: recordId,
  expectedRevision: rev,
);

LocalConditionActionRunRequest _run(
  String graphId,
  String executionId,
  Map<String, LocalBusinessRuleRecordBinding> records,
) => LocalConditionActionRunRequest(
  moduleId: _module,
  docTypeName: 'Asset',
  graphId: graphId,
  graphVersion: 1,
  executionId: executionId,
  scope: _scope,
  invocations: [LocalBusinessRuleInvocation(recordsByAlias: records)],
);

Future<String> _createMemberRunner(
  LocalExtensionStore store, {
  required String username,
  required bool allowUpdate,
}) async {
  final member = await store.createLocalUser(
    username: username,
    displayName: 'S072 runner',
    password: 'S072-runner-password',
  );
  final role = await store.createLocalRole(name: 'S072 runner role');
  await store.assignLocalRole(userId: member.userId, roleId: role.roleId);
  await store.setLocalRolePermission(
    roleId: role.roleId,
    permission: 'platform.records.read',
    effect: LocalPermissionEffect.allow,
  );
  await store.setLocalRolePermission(
    roleId: role.roleId,
    permission: 'platform.records.update',
    effect: allowUpdate
        ? LocalPermissionEffect.allow
        : LocalPermissionEffect.deny,
  );
  for (final operation in ['read', 'update']) {
    await store.setLocalRecordPolicy(
      roleId: role.roleId,
      moduleId: _module,
      docTypeName: 'Asset',
      operation: operation,
      effect: 'ALLOW',
      predicate: const {'op': 'true'},
    );
  }
  return member.userId;
}

void main() {
  setUpAll(sqfliteFfiInit);

  test(
    'S072-NATIVE-EXEC01 activation survives store reopen and commits create plus ordered message result',
    () async {
      final fixture = await _openFixture();
      var initialStoreClosed = false;
      try {
        final asset = await fixture.store.createRecord(
          moduleId: _module,
          docTypeName: 'Asset',
          scope: _scope,
          recordId: 'asset-copy-source',
          values: {'name': 'Source asset', 'amount': 12},
        );
        final note = await fixture.store.createRecord(
          moduleId: _module,
          docTypeName: 'Note',
          scope: _scope,
          recordId: 'note-copy-binding',
          values: {'name': 'Binding note', 'amount': 1},
        );
        final service = LocalApplicationService(fixture.store);
        await service.activateLocalConditionActionGraph(
          request: _activation('copy_asset', _copyGraph()),
        );
        await _close(fixture, deleteDirectory: false);
        initialStoreClosed = true;
        final reopened = await _reopen(fixture);
        try {
          await reopened.authenticateLocalOwner(
            username: _ownerName,
            password: _password,
          );
          final result = await LocalApplicationService(reopened)
              .runLocalConditionActionGraph(
                request: _run('copy_asset', 'exec_copy_01', {
                  'asset': _binding('Asset', asset.recordId, asset.revision),
                  'note': _binding('Note', note.recordId, note.revision),
                }),
              );
          expect(
            result.committed,
            isTrue,
            reason:
                'Graph execution: ${result.rows.map((row) => row.errorCode).join(", ")}',
          );
          expect(result.rows.single.status, 'SUCCEEDED');
          expect(result.rows.single.effects.map((effect) => effect.kind), [
            'createRecord',
            'showMessage',
          ]);
          expect(
            result.rows.single.effects.last.messageKey,
            'native.ui.form_save_failed',
          );
          expect(result.rows.single.effects.last.messageOrdinal, 0);
          expect(result.rows.single.effects.first.recordId, isNotEmpty);
          final created = await reopened.getRecord(
            moduleId: _module,
            docTypeName: 'Note',
            recordId: result.rows.single.effects.first.recordId!,
            scope: _scope,
          );
          expect(created?.values, {'name': 'Source asset', 'amount': 12});
        } finally {
          reopened.signOutLocalOwner();
          await reopened.close();
        }
      } finally {
        if (!initialStoreClosed) await _close(fixture, deleteDirectory: false);
        await fixture.directory.delete(recursive: true);
      }
    },
  );

  test(
    'S072-NATIVE-EXEC02 same receipt replays ordered keys without another write and rejects hash conflict',
    () async {
      final fixture = await _openFixture();
      try {
        final record = await fixture.store.createRecord(
          moduleId: _module,
          docTypeName: 'Asset',
          scope: _scope,
          recordId: 'asset-replay',
          values: {'name': 'Replay asset', 'amount': 1},
        );
        final service = LocalApplicationService(fixture.store);
        await service.activateLocalConditionActionGraph(
          request: _activation('update_asset', _updateGraph()),
        );
        final request = _run('update_asset', 'exec_update_01', {
          'asset': _binding('Asset', record.recordId, record.revision),
        });
        final first = await service.runLocalConditionActionGraph(
          request: request,
        );
        final replay = await service.runLocalConditionActionGraph(
          request: request,
        );
        expect(first.committed, isTrue);
        expect(replay.replayed, isTrue);
        expect(replay.receiptId, first.receiptId);
        expect(replay.rows.single.effects.last.messageOrdinal, 0);
        final saved = await fixture.store.getRecord(
          moduleId: _module,
          docTypeName: 'Asset',
          recordId: record.recordId,
          scope: _scope,
        );
        expect(saved?.revision, record.revision + 1);
        expect(saved?.values['amount'], 9);
        final conflicting = await service.runLocalConditionActionGraph(
          request: _run('update_asset', 'exec_update_01', {
            'asset': _binding('Asset', record.recordId, record.revision + 1),
          }),
        );
        expect(conflicting.committed, isFalse);
        expect(conflicting.rows.single.errorCode, 'IDEMPOTENCY_KEY_CONFLICT');
        expect(conflicting.rows.single.effects, isEmpty);
      } finally {
        await _close(fixture);
      }
    },
  );

  test(
    'S072-NATIVE-EXEC03 later lifecycle denial rolls back earlier action and exposes no message result',
    () async {
      final fixture = await _openFixture(lifecycle: true);
      try {
        final writable = await fixture.store.createRecord(
          moduleId: _module,
          docTypeName: 'Asset',
          scope: _scope,
          recordId: 'asset-first',
          values: {'name': 'First', 'amount': 1},
        );
        final locked = await fixture.store.createRecord(
          moduleId: _module,
          docTypeName: 'Asset',
          scope: _scope,
          recordId: 'asset-locked',
          values: {'name': 'Locked', 'amount': 2},
        );
        await fixture.store.transitionDocument(
          moduleId: _module,
          docTypeName: 'Asset',
          recordId: locked.recordId,
          scope: _scope,
          transitionId: 'submit',
          expectedRevision: locked.revision,
        );
        final service = LocalApplicationService(fixture.store);
        await service.activateLocalConditionActionGraph(
          request: _activation('rollback_asset', _rollbackGraph()),
        );
        final report = await service.runLocalConditionActionGraph(
          request: _run('rollback_asset', 'exec_rollback_01', {
            'asset': _binding('Asset', writable.recordId, writable.revision),
            'locked': _binding('Asset', locked.recordId, locked.revision + 1),
          }),
        );
        expect(report.committed, isFalse);
        expect(report.rows.first.status, 'FAILED');
        expect(report.rows.first.effects, isEmpty);
        final firstAfter = await fixture.store.getRecord(
          moduleId: _module,
          docTypeName: 'Asset',
          recordId: writable.recordId,
          scope: _scope,
        );
        final lockedAfter = await fixture.store.getRecord(
          moduleId: _module,
          docTypeName: 'Asset',
          recordId: locked.recordId,
          scope: _scope,
        );
        expect(firstAfter?.revision, writable.revision);
        expect(firstAfter?.values['amount'], 1);
        expect(lockedAfter?.values['amount'], 2);
      } finally {
        await _close(fixture);
      }
    },
  );

  test(
    'S072-NATIVE-EXEC04 one physical update target cannot repeat across batch invocations',
    () async {
      final fixture = await _openFixture();
      try {
        final record = await fixture.store.createRecord(
          moduleId: _module,
          docTypeName: 'Asset',
          scope: _scope,
          recordId: 'asset-duplicate-target',
          values: {'name': 'Duplicate target', 'amount': 1},
        );
        final service = LocalApplicationService(fixture.store);
        await service.activateLocalConditionActionGraph(
          request: _activation('duplicate_target', _updateGraph()),
        );
        final binding = _binding('Asset', record.recordId, record.revision);
        final report = await service.runLocalConditionActionGraph(
          request: LocalConditionActionRunRequest(
            moduleId: _module,
            docTypeName: 'Asset',
            graphId: 'duplicate_target',
            graphVersion: 1,
            executionId: 'exec_duplicate_01',
            scope: _scope,
            invocations: [
              LocalBusinessRuleInvocation(recordsByAlias: {'asset': binding}),
              LocalBusinessRuleInvocation(recordsByAlias: {'asset': binding}),
            ],
          ),
        );
        expect(report.committed, isFalse);
        expect(
          report.rows.first.errorCode,
          'DUPLICATE_CONDITION_ACTION_TARGET',
        );
        final saved = await fixture.store.getRecord(
          moduleId: _module,
          docTypeName: 'Asset',
          recordId: record.recordId,
          scope: _scope,
        );
        expect(saved?.revision, record.revision);
        expect(saved?.values['amount'], 1);
      } finally {
        await _close(fixture);
      }
    },
  );

  test(
    'S072-NATIVE-EXEC05 true false and null branches use their explicit bounded paths',
    () async {
      final fixture = await _openFixture();
      try {
        final trueRecord = await fixture.store.createRecord(
          moduleId: _module,
          docTypeName: 'Asset',
          scope: _scope,
          recordId: 'asset-branch-true',
          values: {'name': 'True', 'amount': 1, 'active': true},
        );
        final falseRecord = await fixture.store.createRecord(
          moduleId: _module,
          docTypeName: 'Asset',
          scope: _scope,
          recordId: 'asset-branch-false',
          values: {'name': 'False', 'amount': 2, 'active': false},
        );
        final nullRecord = await fixture.store.createRecord(
          moduleId: _module,
          docTypeName: 'Asset',
          scope: _scope,
          recordId: 'asset-branch-null',
          values: {'name': 'Null', 'amount': 3, 'active': null},
        );
        final service = LocalApplicationService(fixture.store);
        await service.activateLocalConditionActionGraph(
          request: _activation('branch_asset', _branchGraph()),
        );
        final result = await service.runLocalConditionActionGraph(
          request: LocalConditionActionRunRequest(
            moduleId: _module,
            docTypeName: 'Asset',
            graphId: 'branch_asset',
            graphVersion: 1,
            executionId: 'exec_branch_01',
            scope: _scope,
            invocations: [
              LocalBusinessRuleInvocation(
                recordsByAlias: {
                  'asset': _binding(
                    'Asset',
                    trueRecord.recordId,
                    trueRecord.revision,
                  ),
                },
              ),
              LocalBusinessRuleInvocation(
                recordsByAlias: {
                  'asset': _binding(
                    'Asset',
                    falseRecord.recordId,
                    falseRecord.revision,
                  ),
                },
              ),
              LocalBusinessRuleInvocation(
                recordsByAlias: {
                  'asset': _binding(
                    'Asset',
                    nullRecord.recordId,
                    nullRecord.revision,
                  ),
                },
              ),
            ],
          ),
        );
        expect(result.committed, isTrue);
        expect(result.rows.map((row) => row.status), [
          'SUCCEEDED',
          'NO_ACTIONS',
          'SUCCEEDED',
        ]);
        expect(result.rows.last.effects.single.messageOrdinal, 0);
        final afterTrue = await fixture.store.getRecord(
          moduleId: _module,
          docTypeName: 'Asset',
          recordId: trueRecord.recordId,
          scope: _scope,
        );
        final afterFalse = await fixture.store.getRecord(
          moduleId: _module,
          docTypeName: 'Asset',
          recordId: falseRecord.recordId,
          scope: _scope,
        );
        expect(afterTrue?.values['amount'], 5);
        expect(afterFalse?.values['amount'], 2);
      } finally {
        await _close(fixture);
      }
    },
  );

  test(
    'S072-NATIVE-EXEC06 created record aliases cannot be read or targeted later in graph v1',
    () async {
      final fixture = await _openFixture();
      try {
        await expectLater(
          LocalApplicationService(
            fixture.store,
          ).activateLocalConditionActionGraph(
            request: _activation('created_ref', _createdReferenceGraph()),
          ),
          throwsA(
            isA<ContractError>().having(
              (error) => error.code,
              'code',
              'CREATED_RECORD_REFERENCE_UNSUPPORTED',
            ),
          ),
        );
      } finally {
        await _close(fixture);
      }
    },
  );

  test(
    'S072-NATIVE-EXEC07 receipt identity is isolated per authenticated user',
    () async {
      final fixture = await _openFixture();
      final adminStore = await _reopen(fixture);
      try {
        expect(
          await adminStore.authenticateLocalOwner(
            username: _ownerName,
            password: _password,
          ),
          isNotNull,
        );
        final asset = await fixture.store.createRecord(
          moduleId: _module,
          docTypeName: 'Asset',
          scope: _scope,
          recordId: 'asset-cross-user-receipt',
          values: {'name': 'Cross user', 'amount': 1},
        );
        final service = LocalApplicationService(fixture.store);
        await service.activateLocalConditionActionGraph(
          request: _activation('cross_user_update', _updateGraph()),
        );
        final ownerResult = await service.runLocalConditionActionGraph(
          request: _run('cross_user_update', 'same_execution_id', {
            'asset': _binding('Asset', asset.recordId, asset.revision),
          }),
        );
        final afterOwner = await fixture.store.getRecord(
          moduleId: _module,
          docTypeName: 'Asset',
          recordId: asset.recordId,
          scope: _scope,
        );
        expect(ownerResult.committed, isTrue);

        final memberId = await _createMemberRunner(
          fixture.store,
          username: 's072_cross_user_runner',
          allowUpdate: true,
        );
        final memberRole = (await fixture.store.listLocalRoles()).singleWhere(
          (role) => role.name == 'S072 runner role',
        );
        final denialRole = await adminStore.createLocalRole(
          name: 'S072 extension action denial',
        );
        await adminStore.assignLocalRole(
          userId: memberId,
          roleId: denialRole.roleId,
        );
        await setFixtureFieldPolicies(
          path: fixture.path,
          owner: _ownerName,
          password: _password,
          roleId: memberRole.roleId,
          moduleId: _module,
          docTypeName: 'Asset',
          policies: const [
            ('name', 'read', 'ALLOW'),
            ('amount', 'read', 'ALLOW'),
            ('amount', 'update', 'ALLOW'),
          ],
        );
        const updatePermission =
            'extension.com_example_s072_manual.asset.update';
        final permissionDenied = isA<ExtensionStoreException>().having(
          (error) => error.code,
          'code',
          'LOCAL_PERMISSION_DENIED',
        );
        for (final (docType, permission) in const [
          ('Asset', 'extension.com_example_s072_manual.*'),
          ('Asset', 'extension.com_example_s072_manual.asset.undeclared'),
          ('Note', updatePermission),
        ]) {
          await expectLater(
            adminStore.setLocalExtensionRolePermission(
              roleId: memberRole.roleId,
              moduleId: _module,
              docTypeName: docType,
              operation: 'update',
              permission: permission,
              effect: LocalPermissionEffect.allow,
            ),
            throwsA(permissionDenied),
          );
        }
        await expectLater(
          adminStore.setLocalRolePermission(
            roleId: memberRole.roleId,
            permission: updatePermission,
            effect: LocalPermissionEffect.allow,
          ),
          throwsArgumentError,
        );
        fixture.store.signOutLocalOwner();
        final memberSession = await fixture.store.internalAuthenticateLocalUser(
          username: 's072_cross_user_runner',
          password: 'S072-runner-password',
        );
        expect(memberSession?.userId, memberId);
        final memberRequest = _run('cross_user_update', 'same_execution_id', {
          'asset': _binding('Asset', asset.recordId, afterOwner!.revision),
        });

        Future<void> setEffect(
          LocalExtensionStore store,
          String roleId,
          LocalPermissionEffect effect,
        ) => store.setLocalExtensionRolePermission(
          roleId: roleId,
          moduleId: _module,
          docTypeName: 'Asset',
          operation: 'update',
          permission: updatePermission,
          effect: effect,
        );
        Future<void> removeEffect(String roleId) =>
            adminStore.removeLocalExtensionRolePermission(
              roleId: roleId,
              moduleId: _module,
              docTypeName: 'Asset',
              operation: 'update',
              permission: updatePermission,
            );
        Future<void> expectDeniedRun() async {
          final denied = await service.runLocalConditionActionGraph(
            request: memberRequest,
          );
          expect(denied.committed, isFalse);
          expect(denied.replayed, isFalse);
          expect(denied.rows.single.errorCode, 'LOCAL_PERMISSION_DENIED');
        }

        await expectLater(
          setEffect(
            fixture.store,
            memberRole.roleId,
            LocalPermissionEffect.allow,
          ),
          throwsA(
            isA<ExtensionStoreException>().having(
              (error) => error.code,
              'code',
              'LOCAL_OWNER_REQUIRED',
            ),
          ),
        );
        await expectDeniedRun();
        await setEffect(
          adminStore,
          memberRole.roleId,
          LocalPermissionEffect.allow,
        );
        final memberResult = await service.runLocalConditionActionGraph(
          request: memberRequest,
        );
        final memberReplay = await service.runLocalConditionActionGraph(
          request: memberRequest,
        );

        expect(memberId, isNotEmpty);
        expect(memberResult.committed, isTrue);
        expect(memberResult.replayed, isFalse);
        expect(memberResult.receiptId, isNot(ownerResult.receiptId));
        expect(memberReplay.replayed, isTrue);
        expect(memberReplay.receiptId, memberResult.receiptId);

        await setEffect(
          adminStore,
          denialRole.roleId,
          LocalPermissionEffect.deny,
        );
        await expectDeniedRun();
        await removeEffect(denialRole.roleId);
        expect(
          (await service.runLocalConditionActionGraph(
            request: memberRequest,
          )).receiptId,
          memberResult.receiptId,
        );
        await removeEffect(memberRole.roleId);
        await expectDeniedRun();
        expect(fixture.store.authenticatedLocalSession, same(memberSession));
      } finally {
        await adminStore.close();
        await _close(fixture);
      }
    },
  );

  test(
    'S072-AUTH-LIFECYCLE01 uninstall revokes only exact module action grants',
    () async {
      final fixture = await _openFixture();
      const otherModule = 'com.example.s072_manual_other';
      const actionPermission = 'extension.com_example_s072_manual.asset.update';
      try {
        final store = fixture.store;
        final bundle = await store.exportBundle(_module);
        final role = await store.createLocalRole(
          name: 'Lifecycle action grant fixture',
        );
        await store.setLocalRolePermission(
          roleId: role.roleId,
          permission: 'platform.records.update',
          effect: LocalPermissionEffect.allow,
        );
        await store.setLocalExtensionRolePermission(
          roleId: role.roleId,
          moduleId: _module,
          docTypeName: 'Asset',
          operation: 'update',
          permission: actionPermission,
          effect: LocalPermissionEffect.allow,
        );
        // Use a separately installed, similarly named module to prove that
        // cleanup cannot match another module by a partial identifier.
        await store.createExtension(
          moduleId: otherModule,
          displayName: 'Other fixture',
          description: 'Independent permission lifecycle fixture.',
        );
        final otherDefinition =
            jsonDecode(
                  jsonEncode(_assetDefinition())
                      .replaceAll(_module, otherModule)
                      .replaceAll(
                        'com_example_s072_manual',
                        'com_example_s072_manual_other',
                      ),
                )
                as Map<String, dynamic>;
        await store.saveDocType(otherDefinition);
        await store.installBundle(await store.exportBundle(otherModule));
        await store.activate(otherModule);
        const otherPermission =
            'extension.com_example_s072_manual_other.asset.update';
        await store.setLocalExtensionRolePermission(
          roleId: role.roleId,
          moduleId: otherModule,
          docTypeName: 'Asset',
          operation: 'update',
          permission: otherPermission,
          effect: LocalPermissionEffect.deny,
        );

        Future<Set<String>> storedKeys() async {
          final database = await databaseFactoryFfiNoIsolate.openDatabase(
            fixture.path,
            options: OpenDatabaseOptions(singleInstance: false),
          );
          try {
            final rows = await database.query(
              'local_role_permissions',
              columns: ['permission_key'],
              where: 'role_id = ?',
              whereArgs: [role.roleId],
            );
            return rows.map((row) => row['permission_key']! as String).toSet();
          } finally {
            await database.close();
          }
        }

        final actionKey =
            'local-extension:${jsonEncode([_module, 'Asset', 'update', actionPermission])}';
        final otherKey =
            'local-extension:${jsonEncode([otherModule, 'Asset', 'update', otherPermission])}';
        expect(await storedKeys(), {
          'platform.records.update',
          actionKey,
          otherKey,
        });
        await store.uninstall(_module);
        expect(await storedKeys(), {'platform.records.update', otherKey});
        await store.installBundle(bundle);
        await store.activate(_module);
        expect(await storedKeys(), {'platform.records.update', otherKey});
      } finally {
        await _close(fixture);
      }
    },
  );

  test(
    'S072-NATIVE-EXEC08 create receipt replay returns one created record without duplicating it',
    () async {
      final fixture = await _openFixture();
      try {
        final asset = await fixture.store.createRecord(
          moduleId: _module,
          docTypeName: 'Asset',
          scope: _scope,
          recordId: 'asset-create-replay-source',
          values: {'name': 'Create replay source', 'amount': 13},
        );
        final note = await fixture.store.createRecord(
          moduleId: _module,
          docTypeName: 'Note',
          scope: _scope,
          recordId: 'note-create-replay-binding',
          values: {'name': 'Existing note', 'amount': 2},
        );
        final before = await fixture.store.countRecords(_module);
        final service = LocalApplicationService(fixture.store);
        await service.activateLocalConditionActionGraph(
          request: _activation('create_replay', _copyGraph()),
        );
        final request = _run('create_replay', 'create_once', {
          'asset': _binding('Asset', asset.recordId, asset.revision),
          'note': _binding('Note', note.recordId, note.revision),
        });
        final first = await service.runLocalConditionActionGraph(
          request: request,
        );
        final replay = await service.runLocalConditionActionGraph(
          request: request,
        );
        final createdId = first.rows.single.effects.first.recordId;
        final created = await fixture.store.getRecord(
          moduleId: _module,
          docTypeName: 'Note',
          recordId: createdId!,
          scope: _scope,
        );

        expect(first.committed, isTrue);
        expect(first.replayed, isFalse);
        expect(replay.replayed, isTrue);
        expect(replay.receiptId, first.receiptId);
        expect(replay.rows.single.effects.first.recordId, createdId);
        expect(await fixture.store.countRecords(_module), before + 1);
        expect(created?.values, {'name': 'Create replay source', 'amount': 13});
      } finally {
        await _close(fixture);
      }
    },
  );

  test(
    'S072-NATIVE-EXEC09 role update denial is audited after the rejected transaction',
    () async {
      final fixture = await _openFixture();
      try {
        final asset = await fixture.store.createRecord(
          moduleId: _module,
          docTypeName: 'Asset',
          scope: _scope,
          recordId: 'asset-role-denial',
          values: {'name': 'Denied update', 'amount': 6},
        );
        final service = LocalApplicationService(fixture.store);
        await service.activateLocalConditionActionGraph(
          request: _activation('role_denied_update', _updateGraph()),
        );
        final memberId = await _createMemberRunner(
          fixture.store,
          username: 's072_denied_runner',
          allowUpdate: false,
        );
        fixture.store.signOutLocalOwner();
        await fixture.store.internalAuthenticateLocalUser(
          username: 's072_denied_runner',
          password: 'S072-runner-password',
        );
        final report = await service.runLocalConditionActionGraph(
          request: _run('role_denied_update', 'denied_execution', {
            'asset': _binding('Asset', asset.recordId, asset.revision),
          }),
        );

        expect(report.committed, isFalse);
        expect(report.rows.single.status, 'FAILED');
        expect(report.rows.single.errorCode, 'LOCAL_PERMISSION_DENIED');
        fixture.store.signOutLocalOwner();
        await fixture.store.authenticateLocalOwner(
          username: _ownerName,
          password: _password,
        );
        final deniedEvents =
            (await LocalAuditTrailService(
              fixture.store,
            ).readRecent(limit: 100)).where(
              (event) =>
                  event.actorUserId == memberId &&
                  event.action == 'authorization.denied' &&
                  event.targetKind == 'record' &&
                  event.outcome == LocalAuditOutcome.denied &&
                  event.reasonCode == 'local_permission_denied',
            );
        final unchanged = await fixture.store.getRecord(
          moduleId: _module,
          docTypeName: 'Asset',
          recordId: asset.recordId,
          scope: _scope,
        );

        expect(deniedEvents, hasLength(1));
        expect(unchanged?.revision, asset.revision);
        expect(unchanged?.values['amount'], 6);
      } finally {
        await _close(fixture);
      }
    },
  );

  test(
    'S072-NATIVE-EXEC10 malformed installed bundle fails closed without effects',
    () async {
      final fixture = await _openFixture();
      try {
        final asset = await fixture.store.createRecord(
          moduleId: _module,
          docTypeName: 'Asset',
          scope: _scope,
          recordId: 'asset-malformed-bundle',
          values: {'name': 'Malformed package', 'amount': 3},
        );
        final service = LocalApplicationService(fixture.store);
        await service.activateLocalConditionActionGraph(
          request: _activation('malformed_bundle', _updateGraph()),
        );
        final database = await databaseFactoryFfiNoIsolate.openDatabase(
          fixture.path,
        );
        try {
          await database.update(
            'local_extensions',
            {'installed_bundle_json': '{'},
            where: 'module_id = ?',
            whereArgs: [_module],
          );
        } finally {
          await database.close();
        }
        final report = await service.runLocalConditionActionGraph(
          request: _run('malformed_bundle', 'malformed_execution', {
            'asset': _binding('Asset', asset.recordId, asset.revision),
          }),
        );

        expect(report.committed, isFalse);
        expect(report.rows.single.status, 'FAILED');
        expect(
          report.rows.single.errorCode,
          'INVALID_CONDITION_ACTION_REQUEST',
        );
        expect(report.rows.single.effects, isEmpty);
        final unchanged = await _readRecordRow(fixture.path, asset.recordId);
        expect(unchanged?['revision'], asset.revision);
        expect(
          (jsonDecode(unchanged?['data_json']! as String) as Map)['amount'],
          3,
        );
      } finally {
        await _close(fixture);
      }
    },
  );

  test(
    'S072-NATIVE-EXEC11 revoked installed package blocks execution without effects',
    () async {
      final fixture = await _openFixture();
      try {
        final asset = await fixture.store.createRecord(
          moduleId: _module,
          docTypeName: 'Asset',
          scope: _scope,
          recordId: 'asset-revoked-package',
          values: {'name': 'Revoked package', 'amount': 3},
        );
        final service = LocalApplicationService(fixture.store);
        await service.activateLocalConditionActionGraph(
          request: _activation('revoked_package', _updateGraph()),
        );
        await fixture.store.disable(_module);
        final report = await service.runLocalConditionActionGraph(
          request: _run('revoked_package', 'revoked_execution', {
            'asset': _binding('Asset', asset.recordId, asset.revision),
          }),
        );

        expect(report.committed, isFalse);
        expect(report.rows.single.status, 'FAILED');
        expect(
          report.rows.single.errorCode,
          'CONDITION_ACTION_PACKAGE_UNAVAILABLE',
        );
        expect(report.rows.single.effects, isEmpty);
        final unchanged = await _readRecordRow(fixture.path, asset.recordId);
        expect(unchanged?['revision'], asset.revision);
        expect(
          (jsonDecode(unchanged?['data_json']! as String) as Map)['amount'],
          3,
        );
      } finally {
        await _close(fixture);
      }
    },
  );

  test(
    'S072-NATIVE-EXEC12 installed schema mismatch blocks execution without effects',
    () async {
      final fixture = await _openFixture();
      try {
        final asset = await fixture.store.createRecord(
          moduleId: _module,
          docTypeName: 'Asset',
          scope: _scope,
          recordId: 'asset-schema-mismatch',
          values: {'name': 'Schema mismatch', 'amount': 3},
        );
        final service = LocalApplicationService(fixture.store);
        await service.activateLocalConditionActionGraph(
          request: _activation('schema_mismatch', _updateGraph()),
        );
        final metadata = _assetDefinition()..['schemaVersion'] = 2;
        final database = await databaseFactoryFfiNoIsolate.openDatabase(
          fixture.path,
        );
        try {
          await database.update(
            'local_extension_doctypes',
            {'schema_version': 2, 'metadata_json': jsonEncode(metadata)},
            where: 'module_id = ? AND doctype_name = ?',
            whereArgs: [_module, 'Asset'],
          );
        } finally {
          await database.close();
        }
        final report = await service.runLocalConditionActionGraph(
          request: _run('schema_mismatch', 'schema_execution', {
            'asset': _binding('Asset', asset.recordId, asset.revision),
          }),
        );

        expect(report.committed, isFalse);
        expect(report.rows.single.status, 'FAILED');
        expect(
          report.rows.single.errorCode,
          'INVALID_INSTALLED_CONDITION_ACTION_PACKAGE',
        );
        expect(report.rows.single.effects, isEmpty);
        final unchanged = await fixture.store.getRecord(
          moduleId: _module,
          docTypeName: 'Asset',
          recordId: asset.recordId,
          scope: _scope,
        );
        expect(unchanged?.revision, asset.revision);
        expect(unchanged?.values['amount'], 3);
      } finally {
        await _close(fixture);
      }
    },
  );
}
