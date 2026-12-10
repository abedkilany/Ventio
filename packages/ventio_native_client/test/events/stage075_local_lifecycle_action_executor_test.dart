// S075 Native executor contract cases. Authored source-only; NOT_RUN.
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common/sqlite_api.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/events/local_lifecycle_action_executor.dart';
import 'package:ventio_native_client/src/events/local_lifecycle_event_dispatcher.dart';
import 'package:ventio_native_client/src/events/local_lifecycle_event_outbox_repository.dart';
import 'package:ventio_native_client/src/local_data/local_store_contracts.dart';
import 'package:ventio_native_client/src/records/local_record_models.dart';

const _scope = RecordScope(
  organizationId: 's075-native-org',
  companyId: 's075-native-company',
  branchId: 's075-native-branch',
);

const _graphIdentity = AutomaticActionGraphIdentity(
  id: 'invoice_graph',
  version: 2,
);

final _graph = ConditionActionGraph.fromJson({
  'version': 1,
  'entry': 'end',
  'nodes': [
    {'id': 'end', 'kind': 'end'},
  ],
});

AutomaticActionDefinition _definition({
  bool enabled = true,
  String triggerId = 'invoice_after_update',
  AutomaticActionGraphIdentity graph = _graphIdentity,
  LocalLifecycleEventKind kind = LocalLifecycleEventKind.recordUpdated,
}) => AutomaticActionDefinition.fromJson({
  'id': 'invoice_automation',
  'version': 3,
  'triggerId': triggerId,
  'graph': graph.toJson(),
  'event': {'kind': kind.wireName, 'phase': 'afterCommit'},
  'executionIdentity': 'eventActor',
  'enabled': enabled,
  'retry': {'maxAttempts': 2, 'initialDelaySeconds': 2, 'maxDelaySeconds': 8},
});

LocalLifecycleOutboxDelivery _delivery({
  String actor = 's075-native-actor',
  String workspace = 's075-native-workspace',
  RecordScope scope = _scope,
  String moduleId = 'com.example.s075_native',
  String docTypeName = 'Invoice',
  String recordId = 'invoice-01',
  String logicalEventId = 's075-native-event-01',
  LocalLifecycleEventKind kind = LocalLifecycleEventKind.recordUpdated,
}) {
  final event = LocalLifecycleEventEnvelope(
    logicalEventId: logicalEventId,
    correlationId: 's075-native-correlation-01',
    kind: kind,
    actorUserId: actor,
    target: LocalLifecycleEventTarget(
      organizationId: scope.organizationId,
      companyId: scope.companyId,
      branchId: scope.branchId,
      moduleId: moduleId,
      docTypeName: docTypeName,
      recordId: recordId,
    ),
  );
  return LocalLifecycleOutboxDelivery(
    key: LocalLifecycleEventDeliveryKey.forTrigger(
      event: event,
      triggerId: 'invoice_after_update',
    ),
    workspaceId: workspace,
    event: event,
    chain: LocalLifecycleEventChain([]),
    state: LocalLifecycleOutboxState.leased,
    attempt: 1,
    availableAtUtc: DateTime.utc(2026, 12, 5),
    leaseToken: 's075-native-lease',
    leaseExpiresAtUtc: DateTime.utc(2026, 12, 5, 0, 1),
  );
}

LocalLifecycleActiveAutomation _automation({
  AutomaticActionDefinition? definition,
  RecordScope scope = _scope,
  String moduleId = 'com.example.s075_native',
  String docTypeName = 'Invoice',
}) => LocalLifecycleActiveAutomation(
  definition: definition ?? _definition(),
  approvedGraph: _graphIdentity,
  graph: _graph,
  scope: scope,
  moduleId: moduleId,
  docTypeName: docTypeName,
);

LocalLifecycleAuthorizedExecution _authorization({
  String actor = 's075-native-actor',
  String workspace = 's075-native-workspace',
  RecordScope scope = _scope,
}) => LocalLifecycleAuthorizedExecution(
  actorUserId: actor,
  workspaceId: workspace,
  scope: scope,
);

class _Runner implements LocalLifecycleConditionActionRunnerPort {
  int calls = 0;
  Transaction? transaction;
  LocalLifecycleOutboxDelivery? delivery;
  LocalLifecycleActiveAutomation? automation;
  LocalLifecycleAuthorizedExecution? authorization;
  AutomaticActionIdempotencyKey? idempotencyKey;

  @override
  Future<void> executeLocalLifecycleConditionActionWithin(
    Transaction transaction, {
    required LocalLifecycleOutboxDelivery delivery,
    required LocalLifecycleActiveAutomation automation,
    required LocalLifecycleAuthorizedExecution authorization,
    required AutomaticActionIdempotencyKey idempotencyKey,
  }) async {
    calls++;
    this.transaction = transaction;
    this.delivery = delivery;
    this.automation = automation;
    this.authorization = authorization;
    this.idempotencyKey = idempotencyKey;
  }
}

class _FailingRunner implements LocalLifecycleConditionActionRunnerPort {
  _FailingRunner(this.failure);

  final Object failure;

  @override
  Future<void> executeLocalLifecycleConditionActionWithin(
    Transaction transaction, {
    required LocalLifecycleOutboxDelivery delivery,
    required LocalLifecycleActiveAutomation automation,
    required LocalLifecycleAuthorizedExecution authorization,
    required AutomaticActionIdempotencyKey idempotencyKey,
  }) async {
    throw failure;
  }
}

class _Transaction implements Transaction {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test(
    'S075-NATIVE01 validates event binding and delegates in the caller transaction',
    () async {
      final runner = _Runner();
      final executor = LocalLifecycleActionExecutor(runner: runner);
      final tx = _Transaction();
      final delivery = _delivery();
      final automation = _automation();
      final authorization = _authorization();
      final key = const AutomaticActionValidator()
          .validate(_definition(), approvedGraph: _graphIdentity)
          .keyFor(
            event: delivery.event,
            phase: LocalLifecycleEventPhase.afterCommit,
          )!;

      await executor.executeWithin(
        tx,
        delivery: delivery,
        automation: automation,
        authorization: authorization,
        idempotencyKey: key,
      );

      expect(runner.calls, 1);
      expect(identical(runner.transaction, tx), isTrue);
      expect(runner.delivery, same(delivery));
      expect(runner.automation, same(automation));
      expect(runner.authorization, same(authorization));
      expect(runner.idempotencyKey, key);
    },
  );

  test(
    'S075-NATIVE02 maps the full idempotency key to a stable bounded receipt identity',
    () {
      final delivery = _delivery();
      final key = const AutomaticActionValidator()
          .validate(_definition(), approvedGraph: _graphIdentity)
          .keyFor(
            event: delivery.event,
            phase: LocalLifecycleEventPhase.afterCommit,
          )!;
      final first = LocalLifecycleActionReceiptIdentity.fromKey(key);
      final replay = LocalLifecycleActionReceiptIdentity.fromKey(key);
      final changedEvent = _delivery(logicalEventId: 's075-native-event-02');
      final changedKey = const AutomaticActionValidator()
          .validate(_definition(), approvedGraph: _graphIdentity)
          .keyFor(
            event: changedEvent.event,
            phase: LocalLifecycleEventPhase.afterCommit,
          )!;
      final changed = LocalLifecycleActionReceiptIdentity.fromKey(changedKey);

      expect(first.executionId, replay.executionId);
      expect(first.receiptId, replay.receiptId);
      expect(first.executionId.length, lessThanOrEqualTo(64));
      expect(first.receiptId.length, lessThanOrEqualTo(65));
      expect(changed.receiptId, isNot(first.receiptId));
    },
  );

  test(
    'S075-NATIVE03 disabled bindings fail closed before runner effects',
    () async {
      final runner = _Runner();
      final delivery = _delivery();
      final disabled = _definition(enabled: false);
      final enabledKey = const AutomaticActionValidator()
          .validate(_definition(), approvedGraph: _graphIdentity)
          .keyFor(
            event: delivery.event,
            phase: LocalLifecycleEventPhase.afterCommit,
          )!;
      final key = const AutomaticActionValidator()
          .validate(disabled, approvedGraph: _graphIdentity)
          .keyFor(
            event: delivery.event,
            phase: LocalLifecycleEventPhase.afterCommit,
          );

      expect(key, isNull);
      await expectLater(
        LocalLifecycleActionExecutor(runner: runner).executeWithin(
          _Transaction(),
          delivery: delivery,
          automation: _automation(definition: disabled),
          authorization: _authorization(),
          idempotencyKey: enabledKey,
        ),
        throwsA(isA<LocalLifecycleDispatchFailure>()),
      );
      expect(runner.calls, 0);
    },
  );

  test(
    'S075-NATIVE04 event actor, workspace, and tenant scope mismatches never delegate',
    () async {
      final runner = _Runner();
      final delivery = _delivery();
      final key = const AutomaticActionValidator()
          .validate(_definition(), approvedGraph: _graphIdentity)
          .keyFor(
            event: delivery.event,
            phase: LocalLifecycleEventPhase.afterCommit,
          )!;
      final executor = LocalLifecycleActionExecutor(runner: runner);

      await expectLater(
        executor.executeWithin(
          _Transaction(),
          delivery: delivery,
          automation: _automation(),
          authorization: _authorization(actor: 'different_actor'),
          idempotencyKey: key,
        ),
        throwsA(isA<LocalLifecycleDispatchFailure>()),
      );
      await expectLater(
        executor.executeWithin(
          _Transaction(),
          delivery: delivery,
          automation: _automation(),
          authorization: _authorization(workspace: 'different_workspace'),
          idempotencyKey: key,
        ),
        throwsA(isA<LocalLifecycleDispatchFailure>()),
      );
      await expectLater(
        executor.executeWithin(
          _Transaction(),
          delivery: delivery,
          automation: _automation(),
          authorization: _authorization(
            scope: const RecordScope(
              organizationId: 'other-org',
              companyId: 'other-company',
              branchId: 'other-branch',
            ),
          ),
          idempotencyKey: key,
        ),
        throwsA(isA<LocalLifecycleDispatchFailure>()),
      );
      expect(runner.calls, 0);
    },
  );

  test(
    'S075-NATIVE05 trigger and target type mismatches are rejected',
    () async {
      final runner = _Runner();
      final delivery = _delivery();
      final key = const AutomaticActionValidator()
          .validate(_definition(), approvedGraph: _graphIdentity)
          .keyFor(
            event: delivery.event,
            phase: LocalLifecycleEventPhase.afterCommit,
          )!;
      final executor = LocalLifecycleActionExecutor(runner: runner);

      await expectLater(
        executor.executeWithin(
          _Transaction(),
          delivery: delivery,
          automation: _automation(
            definition: _definition(triggerId: 'another_trigger'),
          ),
          authorization: _authorization(),
          idempotencyKey: key,
        ),
        throwsA(isA<LocalLifecycleDispatchFailure>()),
      );
      await expectLater(
        executor.executeWithin(
          _Transaction(),
          delivery: delivery,
          automation: _automation(docTypeName: 'OtherType'),
          authorization: _authorization(),
          idempotencyKey: key,
        ),
        throwsA(isA<LocalLifecycleDispatchFailure>()),
      );
      expect(runner.calls, 0);
    },
  );

  test(
    'S075-NATIVE06 graph and idempotency mismatch fail before transaction effects',
    () async {
      final runner = _Runner();
      final delivery = _delivery();
      final key = const AutomaticActionValidator()
          .validate(_definition(), approvedGraph: _graphIdentity)
          .keyFor(
            event: delivery.event,
            phase: LocalLifecycleEventPhase.afterCommit,
          )!;
      final wrongKey = const AutomaticActionValidator()
          .validate(
            _definition(
              graph: const AutomaticActionGraphIdentity(
                id: 'another_graph',
                version: 1,
              ),
            ),
            approvedGraph: const AutomaticActionGraphIdentity(
              id: 'another_graph',
              version: 1,
            ),
          )
          .keyFor(
            event: delivery.event,
            phase: LocalLifecycleEventPhase.afterCommit,
          )!;

      await expectLater(
        LocalLifecycleActionExecutor(runner: runner).executeWithin(
          _Transaction(),
          delivery: delivery,
          automation: _automation(),
          authorization: _authorization(),
          idempotencyKey: wrongKey,
        ),
        throwsA(isA<LocalLifecycleDispatchFailure>()),
      );
      expect(wrongKey, isNot(key));
      expect(runner.calls, 0);
    },
  );

  test(
    'S075-NATIVE12 deterministic graph and capability failures become terminal safe dispatch failures',
    () async {
      final delivery = _delivery();
      final automation = _automation();
      final key = const AutomaticActionValidator()
          .validate(_definition(), approvedGraph: _graphIdentity)
          .keyFor(
            event: delivery.event,
            phase: LocalLifecycleEventPhase.afterCommit,
          )!;
      final failures = <Object>[
        const ContractError('INVALID_CONDITION_ACTION', 'malformed graph data'),
        const ExtensionStoreException(
          'AMBIGUOUS_CONDITION_ACTION_EVENT_BINDING',
          'unsafe multi-alias graph',
        ),
        const ExtensionStoreException(
          'AUTOMATIC_ACTION_CAPABILITY_DENIED',
          'showMessage is not available to automatic actions',
        ),
        const ExtensionStoreException(
          'LOCAL_PERMISSION_DENIED',
          'the current actor no longer has the permission',
        ),
      ];

      for (final failure in failures) {
        final executor = LocalLifecycleActionExecutor(
          runner: _FailingRunner(failure),
        );
        await expectLater(
          executor.executeWithin(
            _Transaction(),
            delivery: delivery,
            automation: automation,
            authorization: _authorization(),
            idempotencyKey: key,
          ),
          throwsA(
            isA<LocalLifecycleDispatchFailure>()
                .having((error) => error.retryable, 'retryable', isFalse)
                .having(
                  (error) => error.code,
                  'safe code',
                  failure is ContractError
                      ? 'AUTOMATION_GRAPH_INVALID'
                      : 'AUTOMATION_EXECUTION_REJECTED',
                ),
          ),
        );
      }
    },
  );
}
