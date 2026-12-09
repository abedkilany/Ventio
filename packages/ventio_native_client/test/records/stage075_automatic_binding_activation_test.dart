// S075 activation binding coverage. Authored only; all cases NOT_RUN.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common/sqlite_api.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/events/local_lifecycle_automation_binding_repository.dart';
import 'package:ventio_native_client/src/platform/applications/local_application_service.dart';
import 'package:ventio_native_client/src/records/local_condition_action_repository.dart';

const _module = 'com.example.s075_activation';
const _owner = 's075_activation_owner';
const _password = 'S075-activation-owner-password';
const _scope = RecordScope(
  organizationId: 's075-org',
  companyId: 's075-company',
  branchId: 's075-branch',
);

Map<String, dynamic> _assetDefinition() => {
  'name': 'Asset',
  'moduleId': _module,
  'schemaVersion': 1,
  'kind': 'operational',
  'label': 'Asset',
  'labelKey': 'extension.com_example_s075_activation.asset.title',
  'operations': ['read', 'create', 'update', 'delete'],
  'permissions': {
    'read': 'extension.com_example_s075_activation.asset.read',
    'create': 'extension.com_example_s075_activation.asset.create',
    'update': 'extension.com_example_s075_activation.asset.update',
    'delete': 'extension.com_example_s075_activation.asset.delete',
  },
  'fields': [
    {
      'name': 'amount',
      'type': 'integer',
      'required': true,
      'label': 'Amount',
      'labelKey': 'extension.com_example_s075_activation.asset.amount',
    },
  ],
  'ui': {
    'listColumns': ['amount'],
    'formFields': ['amount'],
    'detailFields': ['amount'],
  },
};

ConditionActionGraph _graph() => ConditionActionGraph.fromJson({
  'version': 1,
  'entry': 'update',
  'nodes': [
    {
      'id': 'update',
      'kind': 'action',
      'action': {
        'kind': 'setField',
        'target': {
          'record': 'asset',
          'moduleId': _module,
          'docType': 'Asset',
          'field': 'amount',
        },
        'value': {'literal': {'type': 'integer', 'value': 9}},
        'permission': 'extension.com_example_s075_activation.asset.update',
      },
      'next': 'done',
    },
    {'id': 'done', 'kind': 'end'},
  ],
});

AutomaticActionDefinition _binding({
  String id = 's075_automation',
  int version = 1,
  String triggerId = 's075_after_update',
  String graphId = 's075_graph',
  int graphVersion = 1,
  bool enabled = true,
  LocalLifecycleEventKind eventKind = LocalLifecycleEventKind.recordUpdated,
}) => AutomaticActionDefinition.fromJson({
  'id': id,
  'version': version,
  'triggerId': triggerId,
  'graph': {'id': graphId, 'version': graphVersion},
  'event': {'kind': eventKind.wireName, 'phase': 'afterCommit'},
  'executionIdentity': 'eventActor',
  'enabled': enabled,
  'retry': {'maxAttempts': 3, 'initialDelaySeconds': 1, 'maxDelaySeconds': 4},
});

AutomaticActionDefinition _malformedBinding(String graphId) => AutomaticActionDefinition(
  id: 'invalid id',
  version: 0,
  triggerId: 'bad trigger',
  graph: AutomaticActionGraphIdentity(id: graphId, version: 1),
  eventKind: LocalLifecycleEventKind.recordUpdated,
  phase: LocalLifecycleEventPhase.afterCommit,
  executionIdentity: AutomaticActionExecutionIdentity.eventActor,
  enabled: true,
  retryPolicy: const AutomaticActionRetryPolicy(
    maxAttempts: 3,
    initialDelaySeconds: 1,
    maxDelaySeconds: 4,
  ),
);

LocalConditionActionActivationRequest _activation(
  String graphId, {
  Iterable<AutomaticActionDefinition> automaticActions = const [],
  RecordScope? scope,
}) => LocalConditionActionActivationRequest(
  moduleId: _module,
  docTypeName: 'Asset',
  graphId: graphId,
  graphVersion: 1,
  graph: _graph(),
  automaticActions: automaticActions,
  automaticActionScope: scope,
);

class _Fixture {
  const _Fixture(this.directory, this.path, this.store);
  final Directory directory;
  final String path;
  final LocalExtensionStore store;
}

Future<_Fixture> _openFixture() async {
  final directory = await Directory.systemTemp.createTemp('s075_bindings_');
  final path = '${directory.path}${Platform.pathSeparator}workspace.sqlite3';
  final store = await LocalExtensionStore.open(
    factory: databaseFactoryFfiNoIsolate,
    path: path,
    enforceLocalIdentity: true,
    singleInstance: false,
  );
  await store.createLocalWorkspace(
    workspaceName: 'S075 activation workspace',
    ownerDisplayName: 'S075 Owner',
    username: _owner,
    password: _password,
  );
  await store.authenticateLocalOwner(username: _owner, password: _password);
  await store.createExtension(
    moduleId: _module,
    displayName: 'S075 activation fixture',
    description: 'Synthetic approved graph activation fixture.',
  );
  await store.saveDocType(_assetDefinition());
  await store.installBundle(await store.exportBundle(_module));
  await store.activate(_module);
  return _Fixture(directory, path, store);
}

Future<void> _closeFixture(_Fixture fixture) async {
  fixture.store.signOutLocalOwner();
  await fixture.store.close();
  await fixture.directory.delete(recursive: true);
}

class _ActivationRows {
  const _ActivationRows(this.graphs, this.bindings);
  final List<Map<String, Object?>> graphs;
  final List<Map<String, Object?>> bindings;
}

Future<_ActivationRows> _readActivationRows(
  String path,
  String graphId,
) async {
  final database = await databaseFactoryFfiNoIsolate.openDatabase(
    path,
    options: OpenDatabaseOptions(version: 28, singleInstance: false),
  );
  try {
    final graphs = await database.query(
      localConditionActionGraphsTableName,
      where: 'graph_id = ?',
      whereArgs: [graphId],
    );
    final bindings = await database.query(
      localLifecycleAutomationBindingsTableName,
      where: 'graph_id = ?',
      whereArgs: [graphId],
    );
    return _ActivationRows(graphs, bindings);
  } finally {
    await database.close();
  }
}

Future<void> _expectNoActivation(_Fixture fixture, String graphId) async {
  final rows = await _readActivationRows(fixture.path, graphId);
  expect(rows.graphs, isEmpty);
  expect(rows.bindings, isEmpty);
}

void main() {
  setUpAll(sqfliteFfiInit);

  test(
    'S075-NATIVE07 approved automatic binding and S072 graph commit atomically at exact scope',
    () async {
      final fixture = await _openFixture();
      try {
        await LocalApplicationService(
          fixture.store,
        ).activateLocalConditionActionGraph(
          request: _activation(
            's075_graph',
            automaticActions: [_binding()],
            scope: _scope,
          ),
        );
        final rows = await _readActivationRows(fixture.path, 's075_graph');

        expect(rows.graphs, hasLength(1));
        expect(rows.bindings, hasLength(1));
        expect(rows.graphs.single['graph_version'], 1);
        expect(rows.bindings.single['graph_version'], 1);
        expect(rows.bindings.single['graph_id'], 's075_graph');
        expect(rows.bindings.single['trigger_id'], 's075_after_update');
        expect(rows.bindings.single['automation_id'], 's075_automation');
        expect(rows.bindings.single['automation_version'], 1);
        expect(rows.bindings.single['organization_id'], _scope.organizationId);
        expect(rows.bindings.single['company_id'], _scope.companyId);
        expect(rows.bindings.single['branch_id'], _scope.branchId);
        expect(rows.bindings.single['event_kind'], 'record.updated');
        expect(rows.bindings.single['phase'], 'afterCommit');
        expect(rows.bindings.single['enabled'], 1);
        expect(rows.bindings.single['approval_state'], 'APPROVED');
      } finally {
        await _closeFixture(fixture);
      }
    },
  );

  test(
    'S075-NATIVE08 mismatch malformed and duplicate bindings roll back graph and binding writes',
    () async {
      final fixture = await _openFixture();
      try {
        final service = LocalApplicationService(fixture.store);
        final requests = <(String, List<AutomaticActionDefinition>)>[
          (
            's075_mismatch',
            [_binding(graphId: 'different_graph')],
          ),
          (
            's075_version_mismatch',
            [_binding(graphId: 's075_version_mismatch', graphVersion: 2)],
          ),
          (
            's075_malformed',
            [_malformedBinding('s075_malformed')],
          ),
          (
            's075_duplicate',
            [
              _binding(
                id: 's075_auto_one',
                triggerId: 'same_trigger',
                graphId: 's075_duplicate',
              ),
              _binding(
                id: 's075_auto_two',
                triggerId: 'same_trigger',
                graphId: 's075_duplicate',
              ),
            ],
          ),
        ];

        for (final (graphId, actions) in requests) {
          await expectLater(
            service.activateLocalConditionActionGraph(
              request: _activation(
                graphId,
                automaticActions: actions,
                scope: _scope,
              ),
            ),
            throwsA(isA<ContractError>()),
          );
          await _expectNoActivation(fixture, graphId);
        }
      } finally {
        await _closeFixture(fixture);
      }
    },
  );

  test(
    'S075-NATIVE09 disabled automatic definitions cannot create an active binding or graph activation',
    () async {
      final fixture = await _openFixture();
      try {
        await expectLater(
          LocalApplicationService(fixture.store)
              .activateLocalConditionActionGraph(
                request: _activation(
                  's075_disabled',
                  automaticActions: [
                    _binding(enabled: false, graphId: 's075_disabled'),
                  ],
                  scope: _scope,
                ),
              ),
          throwsA(isA<ContractError>()),
        );
        await _expectNoActivation(fixture, 's075_disabled');
      } finally {
        await _closeFixture(fixture);
      }
    },
  );

  test(
    'S075-NATIVE10 nonempty automatic bindings require an explicit valid scope',
    () async {
      final fixture = await _openFixture();
      try {
        final service = LocalApplicationService(fixture.store);
        await expectLater(
          service.activateLocalConditionActionGraph(
            request: _activation(
              's075_missing_scope',
              automaticActions: [_binding(graphId: 's075_missing_scope')],
            ),
          ),
          throwsA(isA<ContractError>()),
        );
        await _expectNoActivation(fixture, 's075_missing_scope');

        await expectLater(
          service.activateLocalConditionActionGraph(
            request: _activation(
              's075_invalid_scope',
              automaticActions: [_binding(graphId: 's075_invalid_scope')],
              scope: const RecordScope(
                organizationId: '',
                companyId: 's075-company',
                branchId: 's075-branch',
              ),
            ),
          ),
          throwsA(isA<ContractError>()),
        );
        await _expectNoActivation(fixture, 's075_invalid_scope');

      } finally {
        await _closeFixture(fixture);
      }
    },
  );
}
