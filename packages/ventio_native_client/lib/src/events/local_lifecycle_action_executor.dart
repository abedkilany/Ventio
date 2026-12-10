import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:sqflite_common/sqlite_api.dart';
import 'package:ventio_core/ventio_core.dart';

import '../local_data/local_store_contracts.dart';
import '../records/local_record_models.dart';
import 'local_lifecycle_before_commit_handler.dart';
import 'local_lifecycle_event_dispatcher.dart';
import 'local_lifecycle_event_outbox_repository.dart';

/// Transaction-scoped S072 active-graph execution seam implemented by
/// [LocalRecordRepository]. It is separate from the public manual runner so an
/// event's effects and S073 outbox acknowledgement can share one transaction.
abstract interface class LocalLifecycleConditionActionRunnerPort {
  Future<void> executeLocalLifecycleConditionActionWithin(
    Transaction transaction, {
    required LocalLifecycleOutboxDelivery delivery,
    required LocalLifecycleActiveAutomation automation,
    required LocalLifecycleAuthorizedExecution authorization,
    required AutomaticActionIdempotencyKey idempotencyKey,
  });
}

abstract interface class LocalLifecycleBeforeCommitConditionActionRunnerPort {
  Future<void> executeLocalLifecycleBeforeCommitConditionActionWithin(
    Transaction transaction,
    LocalLifecycleBeforeCommitRequest request, {
    required LocalLifecycleActiveAutomation automation,
    required LocalLifecycleAuthorizedExecution authorization,
    required AutomaticActionIdempotencyKey idempotencyKey,
  });
}

/// Stable bounded S072 receipt key derived from the full S075 idempotency key.
/// The execution ID fits the manual S072 receipt API's identifier limit; the
/// receipt ID is deterministic, so a replay maps to the original result row.
class LocalLifecycleActionReceiptIdentity {
  factory LocalLifecycleActionReceiptIdentity.fromKey(
    AutomaticActionIdempotencyKey key,
  ) {
    final digest = sha256
        .convert(utf8.encode(canonicalJson(key.toJson())))
        .toString();
    return LocalLifecycleActionReceiptIdentity._(
      executionId: 'e${digest.substring(0, 63)}',
      receiptId: 'r$digest',
    );
  }

  const LocalLifecycleActionReceiptIdentity._({
    required this.executionId,
    required this.receiptId,
  });

  final String executionId;
  final String receiptId;
}

/// Concrete S075 adapter from the S073 dispatcher to transaction-bound S072
/// graph execution. It has no queue, scheduler, network or elevated identity.
class LocalLifecycleActionExecutor
    implements
        LocalLifecycleActionExecutorPort,
        LocalLifecycleBeforeCommitActionPort {
  LocalLifecycleActionExecutor({required this.runner});

  final LocalLifecycleConditionActionRunnerPort runner;

  @override
  Future<void> executeWithin(
    Transaction transaction, {
    required LocalLifecycleOutboxDelivery delivery,
    required LocalLifecycleActiveAutomation automation,
    required LocalLifecycleAuthorizedExecution authorization,
    required AutomaticActionIdempotencyKey idempotencyKey,
  }) async {
    final definition = automation.definition;
    final target = delivery.event.target;
    final validated = AutomaticActionValidator().validate(
      definition,
      approvedGraph: automation.approvedGraph,
    );
    final expectedKey = validated.keyFor(
      event: delivery.event,
      phase: LocalLifecycleEventPhase.afterCommit,
    );
    if (expectedKey == null ||
        expectedKey != idempotencyKey ||
        definition.triggerId != delivery.key.triggerId ||
        definition.eventKind != delivery.event.kind ||
        definition.phase != LocalLifecycleEventPhase.afterCommit ||
        !definition.enabled ||
        automation.moduleId != target.moduleId ||
        automation.docTypeName != target.docTypeName ||
        !_sameScope(automation.scope, target) ||
        authorization.actorUserId != delivery.event.actorUserId ||
        authorization.workspaceId != delivery.workspaceId ||
        !_sameScope(authorization.scope, target)) {
      throw const LocalLifecycleDispatchFailure(
        'AUTOMATION_BINDING_MISMATCH',
        retryable: false,
      );
    }
    try {
      await runner.executeLocalLifecycleConditionActionWithin(
        transaction,
        delivery: delivery,
        automation: automation,
        authorization: authorization,
        idempotencyKey: idempotencyKey,
      );
    } on ContractError {
      // Invalid persisted graph/data contracts are deterministic. Give the
      // dispatcher a bounded terminal failure instead of its generic retry.
      throw const LocalLifecycleDispatchFailure(
        'AUTOMATION_GRAPH_INVALID',
        retryable: false,
      );
    } on ExtensionStoreException catch (error) {
      if (_isTerminalExecutionRejection(error.code)) {
        throw const LocalLifecycleDispatchFailure(
          'AUTOMATION_EXECUTION_REJECTED',
          retryable: false,
        );
      }
      rethrow;
    }
  }

  @override
  Future<void> executeBeforeCommitWithin(
    Transaction transaction,
    LocalLifecycleBeforeCommitRequest request, {
    required LocalLifecycleActiveAutomation automation,
    required LocalLifecycleAuthorizedExecution authorization,
    required AutomaticActionIdempotencyKey idempotencyKey,
  }) async {
    final definition = automation.definition;
    final target = request.event.target;
    late final ValidatedAutomaticAction validated;
    try {
      validated = AutomaticActionValidator().validate(
        definition,
        approvedGraph: automation.approvedGraph,
      );
    } on ContractError {
      throw const LocalLifecycleDispatchFailure(
        'AUTOMATION_GRAPH_INVALID',
        retryable: false,
      );
    }
    if (validated.keyFor(
              event: request.event,
              phase: LocalLifecycleEventPhase.beforeCommit,
            ) !=
            idempotencyKey ||
        definition.phase != LocalLifecycleEventPhase.beforeCommit ||
        definition.triggerId != idempotencyKey.triggerId ||
        definition.eventKind != request.event.kind ||
        !definition.enabled ||
        automation.moduleId != target.moduleId ||
        automation.docTypeName != target.docTypeName ||
        authorization.actorUserId != request.event.actorUserId ||
        authorization.workspaceId != request.workspaceId ||
        !_sameScope(automation.scope, target) ||
        !_sameScope(authorization.scope, target)) {
      throw const LocalLifecycleDispatchFailure(
        'AUTOMATION_BINDING_MISMATCH',
        retryable: false,
      );
    }
    final beforeCommitRunner = runner;
    if (beforeCommitRunner
        is! LocalLifecycleBeforeCommitConditionActionRunnerPort) {
      throw const LocalLifecycleDispatchFailure(
        'BEFORE_COMMIT_RUNNER_UNAVAILABLE',
        retryable: false,
      );
    }
    await (beforeCommitRunner
            as LocalLifecycleBeforeCommitConditionActionRunnerPort)
        .executeLocalLifecycleBeforeCommitConditionActionWithin(
          transaction,
          request,
          automation: automation,
          authorization: authorization,
          idempotencyKey: idempotencyKey,
        );
  }
}

bool _isTerminalExecutionRejection(String code) => const {
  'ACTIVE_CONDITION_ACTION_GRAPH_UNAVAILABLE',
  'ACTIVE_CONDITION_ACTION_GRAPH_STALE',
  'AMBIGUOUS_CONDITION_ACTION_EVENT_BINDING',
  'AUTOMATION_EVENT_TARGET_UNAVAILABLE',
  'AUTOMATIC_ACTION_CAPABILITY_DENIED',
  'CONDITION_ACTION_DOCTYPE_NOT_INSTALLED',
  'CONDITION_ACTION_UPDATE_TARGET_MISMATCH',
  'INVALID_CONDITION_ACTION_REQUEST',
  'LOCAL_FIELD_PERMISSION_DENIED',
  'LOCAL_PERMISSION_DENIED',
  'LOCAL_RECORD_PERMISSION_DENIED',
}.contains(code);

bool _sameScope(RecordScope scope, LocalLifecycleEventTarget target) =>
    scope.organizationId == target.organizationId &&
    scope.companyId == target.companyId &&
    scope.branchId == target.branchId;
