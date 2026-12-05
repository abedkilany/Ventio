// S073 automation binding repository source cases. Authored only; NOT_RUN.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/events/local_lifecycle_automation_binding_repository.dart';
import 'package:ventio_native_client/src/events/local_lifecycle_before_commit_handler.dart';
import 'package:ventio_native_client/src/events/local_lifecycle_event_dispatcher.dart';
import 'package:ventio_native_client/src/events/local_lifecycle_event_outbox_repository.dart';
import 'package:ventio_native_client/src/local_data/local_store_transaction.dart';
import 'package:ventio_native_client/src/records/local_condition_action_models.dart';
import 'package:ventio_native_client/src/records/local_record_models.dart';

const _moduleId = 'com.example.s073_automation';
const _workspaceId = 's073-workspace-automation';
const _scope = RecordScope(
  organizationId: 's073-automation-org',
  companyId: 's073-automation-company',
  branchId: 's073-automation-branch',
);

AutomaticActionDefinition _definition({
  bool enabled = true,
  String eventKind = 'record.updated',
  String phase = 'afterCommit',
  int graphVersion = 1,
  String triggerId = 'invoice_approval',
  String automationId = 'invoice_approval_auto',
  String graphId = 'approve_invoice',
}) => AutomaticActionDefinition.fromJson({
  'id': automationId,
  'version': 1,
  'triggerId': triggerId,
  'graph': {'id': graphId, 'version': graphVersion},
  'event': {'kind': eventKind, 'phase': phase},
  'executionIdentity': 'eventActor',
  'enabled': enabled,
  'retry': {
    'maxAttempts': phase == 'beforeCommit' ? 1 : 3,
    'initialDelaySeconds': 1,
    'maxDelaySeconds': 4,
  },
});

ConditionActionGraph _graph() => ConditionActionGraph.fromJson({
  'version': 1,
  'entry': 'end',
  'nodes': [{'id': 'end', 'kind': 'end'}],
});

LocalLifecycleEventEnvelope _event({
  LocalLifecycleEventKind kind = LocalLifecycleEventKind.recordUpdated,
  RecordScope scope = _scope,
}) => LocalLifecycleEventEnvelope(
  logicalEventId: 's073-auto-event-01',
  correlationId: 's073-auto-operation-01',
  kind: kind,
  actorUserId: 's073-auto-actor',
  target: LocalLifecycleEventTarget(
    organizationId: scope.organizationId,
    companyId: scope.companyId,
    branchId: scope.branchId,
    moduleId: _moduleId,
    docTypeName: 'Invoice',
    recordId: 'invoice-01',
  ),
);

LocalLifecycleOutboxDelivery _delivery({
  LocalLifecycleEventEnvelope? event,
  String workspaceId = _workspaceId,
  String triggerId = 'invoice_approval',
}) {
  final envelope = event ?? _event();
  return LocalLifecycleOutboxDelivery(
    key: LocalLifecycleEventDeliveryKey.forTrigger(
      event: envelope,
      triggerId: triggerId,
    ),
    workspaceId: workspaceId,
    event: envelope,
    chain: LocalLifecycleEventChain([]),
    state: LocalLifecycleOutboxState.leased,
    attempt: 1,
    availableAtUtc: DateTime.utc(2026, 12, 5),
    leaseToken: 's073-auto-lease',
    leaseExpiresAtUtc: DateTime.utc(2026, 12, 5, 0, 2),
  );
}

class _Fixture {
  const _Fixture({
    required this.directory,
    required this.transactions,
    required this.repository,
  });

  final Directory directory;
  final LocalStoreTransactionCoordinator transactions;
  final LocalLifecycleAutomationBindingRepository repository;
}

Future<_Fixture> _openFixture() async {
  final directory = await Directory.systemTemp.createTemp('s073_auto_binding_');
  final path = '${directory.path}${Platform.pathSeparator}workspace.sqlite3';
  final database = await databaseFactoryFfiNoIsolate.openDatabase(
    path,
    options: OpenDatabaseOptions(version: 1, singleInstance: false),
  );
  final transactions = LocalStoreTransactionCoordinator(database, path);
  final repository = LocalLifecycleAutomationBindingRepository(
    transactions: transactions,
  );
  await transactions.runRetryingWrite(
    LocalLifecycleAutomationBindingRepository.createTables,
  );
  return _Fixture(
    directory: directory,
    transactions: transactions,
    repository: repository,
  );
}

Future<void> _activate(
  _Fixture fixture, {
  AutomaticActionDefinition? definition,
  AutomaticActionGraphIdentity? approvedGraph,
  RecordScope scope = _scope,
}) => fixture.transactions.runRetryingWrite((transaction) async {
  final binding = definition ?? _definition();
  await fixture.repository.activateApprovedWithin(
    transaction,
    workspaceId: _workspaceId,
    moduleId: _moduleId,
    docTypeName: 'Invoice',
    scope: scope,
    definition: binding,
    approvedGraph:
        approvedGraph ??
        AutomaticActionGraphIdentity(
          id: binding.graph.id,
          version: binding.graph.version,
        ),
    graph: _graph(),
  );
});

void main() {
  setUpAll(sqfliteFfiInit);

  test(
    'S073-NATIVE18 resolves the enabled approved binding for the exact event and target scope',
    () async {
      final fixture = await _openFixture();
      addTearDown(() async {
        await fixture.transactions.close();
        await fixture.directory.delete(recursive: true);
      });
      await _activate(fixture);
      final resolved = await fixture.transactions.runReadTransaction(
        (transaction) => fixture.repository.resolveCurrentWithin(
          transaction,
          _delivery(),
        ),
      );
      expect(resolved, isNotNull);
      expect(resolved!.definition.triggerId, 'invoice_approval');
      expect(resolved.definition.graph.version, 1);
      expect(resolved.graph.nodes, hasLength(1));
      expect(resolved.scope.organizationId, _scope.organizationId);
    },
  );

  test(
    'S073-NATIVE19 disabled, missing, wrong-event, wrong-workspace, and wrong-scope bindings fail closed',
    () async {
      final fixture = await _openFixture();
      addTearDown(() async {
        await fixture.transactions.close();
        await fixture.directory.delete(recursive: true);
      });
      await expectLater(
        _activate(fixture, definition: _definition(enabled: false)),
        throwsA(isA<ContractError>()),
      );
      await _activate(fixture);
      final wrongEvent = await fixture.transactions.runReadTransaction(
        (transaction) => fixture.repository.resolveCurrentWithin(
          transaction,
          _delivery(event: _event(kind: LocalLifecycleEventKind.recordCreated)),
        ),
      );
      final wrongWorkspace = await fixture.transactions.runReadTransaction(
        (transaction) => fixture.repository.resolveCurrentWithin(
          transaction,
          _delivery(workspaceId: 'different-workspace'),
        ),
      );
      final otherScope = RecordScope(
        organizationId: 's073-other-org',
        companyId: 's073-other-company',
        branchId: 's073-other-branch',
      );
      final wrongScope = await fixture.transactions.runReadTransaction(
        (transaction) => fixture.repository.resolveCurrentWithin(
          transaction,
          _delivery(event: _event(scope: otherScope)),
        ),
      );
      final missing = await fixture.transactions.runReadTransaction(
        (transaction) => fixture.repository.resolveCurrentWithin(
          transaction,
          _delivery(triggerId: 'another_trigger'),
        ),
      );
      expect(wrongEvent, isNull);
      expect(wrongWorkspace, isNull);
      expect(wrongScope, isNull);
      expect(missing, isNull);
    },
  );

  test(
    'S073-NATIVE20 graph approval mismatch and malformed persisted rows do not resolve',
    () async {
      final fixture = await _openFixture();
      addTearDown(() async {
        await fixture.transactions.close();
        await fixture.directory.delete(recursive: true);
      });
      await expectLater(
        _activate(
          fixture,
          approvedGraph: const AutomaticActionGraphIdentity(
            id: 'approve_invoice',
            version: 2,
          ),
        ),
        throwsA(isA<ContractError>()),
      );
      await _activate(fixture);
      await fixture.transactions.runRetryingWrite((transaction) async {
        await transaction.update(
          localLifecycleAutomationBindingsTableName,
          {'graph_version': 2},
          where: 'workspace_id = ? AND trigger_id = ?',
          whereArgs: [_workspaceId, 'invoice_approval'],
        );
      });
      final resolved = await fixture.transactions.runReadTransaction(
        (transaction) => fixture.repository.resolveCurrentWithin(
          transaction,
          _delivery(),
        ),
      );
      expect(resolved, isNull);
    },
  );

  test(
    'S073-NATIVE21 activation is transaction scoped and rolls back atomically',
    () async {
      final fixture = await _openFixture();
      addTearDown(() async {
        await fixture.transactions.close();
        await fixture.directory.delete(recursive: true);
      });
      await expectLater(
        fixture.transactions.runRetryingWrite((transaction) async {
          await fixture.repository.activateApprovedWithin(
            transaction,
            workspaceId: _workspaceId,
            moduleId: _moduleId,
            docTypeName: 'Invoice',
            scope: _scope,
            definition: _definition(),
            approvedGraph: const AutomaticActionGraphIdentity(
              id: 'approve_invoice',
              version: 1,
            ),
            graph: _graph(),
          );
          throw StateError('rollback activation fixture');
        }),
        throwsA(isA<StateError>()),
      );
      final resolved = await fixture.transactions.runReadTransaction(
        (transaction) => fixture.repository.resolveCurrentWithin(
          transaction,
          _delivery(),
        ),
      );
      expect(resolved, isNull);
    },
  );

  test(
    'S073-NATIVE22 lists only immutable active triggers for the current scope and event kind',
    () async {
      final fixture = await _openFixture();
      addTearDown(() async {
        await fixture.transactions.close();
        await fixture.directory.delete(recursive: true);
      });
      await _activate(fixture);
      final otherScope = RecordScope(
        organizationId: 's073-other-org',
        companyId: 's073-other-company',
        branchId: 's073-other-branch',
      );
      await _activate(
        fixture,
        scope: otherScope,
        definition: _definition(
          triggerId: 'other_invoice_trigger',
          automationId: 'other_invoice_auto',
          graphId: 'other_approve_invoice',
        ),
      );
      final inCurrentScope = await fixture.transactions.runReadTransaction(
        (transaction) => fixture.repository.listAfterCommitTriggerIdsWithin(
          transaction,
          workspaceId: _workspaceId,
          moduleId: _moduleId,
          docTypeName: 'Invoice',
          scope: _scope,
          eventKind: LocalLifecycleEventKind.recordUpdated,
        ),
      );
      final inOtherScope = await fixture.transactions.runReadTransaction(
        (transaction) => fixture.repository.listAfterCommitTriggerIdsWithin(
          transaction,
          workspaceId: _workspaceId,
          moduleId: _moduleId,
          docTypeName: 'Invoice',
          scope: otherScope,
          eventKind: LocalLifecycleEventKind.recordUpdated,
        ),
      );
      final otherEvent = await fixture.transactions.runReadTransaction(
        (transaction) => fixture.repository.listAfterCommitTriggerIdsWithin(
          transaction,
          workspaceId: _workspaceId,
          moduleId: _moduleId,
          docTypeName: 'Invoice',
          scope: _scope,
          eventKind: LocalLifecycleEventKind.recordCreated,
        ),
      );
      expect(inCurrentScope, ['invoice_approval']);
      expect(inOtherScope, ['other_invoice_trigger']);
      expect(otherEvent, isEmpty);
      expect(() => inCurrentScope.add('mutate'), throwsUnsupportedError);
    },
  );

  test(
    'S073-NATIVE23 trigger lookup rejects an active binding count above its fixed bound',
    () async {
      final fixture = await _openFixture();
      addTearDown(() async {
        await fixture.transactions.close();
        await fixture.directory.delete(recursive: true);
      });
      await fixture.transactions.runRetryingWrite((transaction) async {
        for (var index = 0;
            index <= maxLocalLifecycleAutomationTriggersPerEvent;
            index++) {
          final suffix = index.toString().padLeft(2, '0');
          final definition = _definition(
            triggerId: 'trigger_$suffix',
            automationId: 'automation_$suffix',
          );
          await fixture.repository.activateApprovedWithin(
            transaction,
            workspaceId: _workspaceId,
            moduleId: _moduleId,
            docTypeName: 'Invoice',
            scope: _scope,
            definition: definition,
            approvedGraph: definition.graph,
            graph: _graph(),
          );
        }
      });
      await expectLater(
        fixture.transactions.runReadTransaction(
          (transaction) => fixture.repository.listAfterCommitTriggerIdsWithin(
            transaction,
            workspaceId: _workspaceId,
            moduleId: _moduleId,
            docTypeName: 'Invoice',
            scope: _scope,
            eventKind: LocalLifecycleEventKind.recordUpdated,
          ),
        ),
        throwsA(isA<ContractError>()),
      );
    },
  );

  test(
    'S073-NATIVE42 before-commit activation and lookup stay exact to event scope',
    () async {
      final fixture = await _openFixture();
      addTearDown(() async {
        await fixture.transactions.close();
        await fixture.directory.delete(recursive: true);
      });
      final definition = _definition(phase: 'beforeCommit');
      final activation = LocalConditionActionActivationRequest(
        moduleId: _moduleId,
        docTypeName: 'Invoice',
        graphId: 'approve_invoice',
        graphVersion: 1,
        graph: _graph(),
        automaticActions: [definition],
        automaticActionScope: _scope,
      );
      activation.validate();
      await _activate(fixture, definition: definition);
      final request = LocalLifecycleBeforeCommitRequest(
        workspaceId: _workspaceId,
        event: _event(),
        ancestry: const [],
      );
      final triggerIds = await fixture.transactions.runReadTransaction(
        (transaction) => fixture.repository.listBeforeCommitTriggerIdsWithin(
          transaction,
          request,
        ),
      );
      final resolved = await fixture.transactions.runReadTransaction(
        (transaction) => fixture.repository.resolveBeforeCommitWithin(
          transaction,
          request,
          triggerId: 'invoice_approval',
        ),
      );
      expect(triggerIds, ['invoice_approval']);
      expect(resolved?.definition.phase, LocalLifecycleEventPhase.beforeCommit);
      expect(resolved?.scope.organizationId, _scope.organizationId);
    },
  );

  test(
    'S073-NATIVE43 after-commit delete bindings are rejected and corrupted rows fail closed',
    () async {
      final fixture = await _openFixture();
      addTearDown(() async {
        await fixture.transactions.close();
        await fixture.directory.delete(recursive: true);
      });
      final definition = _definition(eventKind: 'record.deleted');
      final activation = LocalConditionActionActivationRequest(
        moduleId: _moduleId,
        docTypeName: 'Invoice',
        graphId: 'approve_invoice',
        graphVersion: 1,
        graph: _graph(),
        automaticActions: [definition],
        automaticActionScope: _scope,
      );
      expect(activation.validate, throwsA(isA<ContractError>()));
      await expectLater(
        _activate(fixture, definition: definition),
        throwsA(isA<ContractError>()),
      );

      await fixture.transactions.runRetryingWrite((transaction) async {
        await transaction.insert(localLifecycleAutomationBindingsTableName, {
          'workspace_id': _workspaceId,
          'module_id': _moduleId,
          'doc_type_name': 'Invoice',
          'organization_id': _scope.organizationId,
          'company_id': _scope.companyId,
          'branch_id': _scope.branchId,
          'trigger_id': definition.triggerId,
          'automation_id': definition.id,
          'automation_version': definition.version,
          'graph_id': definition.graph.id,
          'graph_version': definition.graph.version,
          'event_kind': definition.eventKind.wireName,
          'phase': definition.phase.wireName,
          'enabled': 1,
          'approval_state': 'APPROVED',
          'definition_json': canonicalJson(definition.toJson()),
          'graph_json': canonicalJson(_graph().toJson()),
        });
      });
      await expectLater(
        fixture.transactions.runReadTransaction(
          (transaction) => fixture.repository.listAfterCommitTriggerIdsWithin(
            transaction,
            workspaceId: _workspaceId,
            moduleId: _moduleId,
            docTypeName: 'Invoice',
            scope: _scope,
            eventKind: LocalLifecycleEventKind.recordDeleted,
          ),
        ),
        throwsA(isA<ContractError>()),
      );
      final resolved = await fixture.transactions.runReadTransaction(
        (transaction) => fixture.repository.resolveCurrentWithin(
          transaction,
          _delivery(event: _event(kind: LocalLifecycleEventKind.recordDeleted)),
        ),
      );
      expect(resolved, isNull);
    },
  );
}
