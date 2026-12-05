import 'package:sqflite_common/sqlite_api.dart';
import 'package:ventio_core/ventio_core.dart';

import '../local_data/local_store_contracts.dart';
import '../records/local_record_models.dart';
import 'local_lifecycle_event_outbox_repository.dart';

final _dispatchFailureCode = RegExp(r'^[A-Z][A-Z0-9_]{0,63}$');

/// Currently installed trigger/action definition plus its current scope.
/// Implementations must resolve from authoritative local state in the caller's
/// transaction and return null when the trigger no longer exists.
class LocalLifecycleActiveAutomation {
  const LocalLifecycleActiveAutomation({
    required this.definition,
    required this.approvedGraph,
    required this.graph,
    required this.scope,
    required this.moduleId,
    required this.docTypeName,
  });

  final AutomaticActionDefinition definition;
  final AutomaticActionGraphIdentity approvedGraph;
  final ConditionActionGraph graph;
  final RecordScope scope;
  final String moduleId;
  final String docTypeName;
}

/// Authenticated context re-established for the queued event actor immediately
/// before execution. It is not a UI session and cannot elevate the actor.
class LocalLifecycleAuthorizedExecution {
  const LocalLifecycleAuthorizedExecution({
    required this.actorUserId,
    required this.workspaceId,
    required this.scope,
  });

  final String actorUserId;
  final String workspaceId;
  final RecordScope scope;
}

abstract interface class LocalLifecycleAutomationResolverPort {
  Future<LocalLifecycleActiveAutomation?> resolveCurrentWithin(
    Transaction transaction,
    LocalLifecycleOutboxDelivery delivery,
  );
}

abstract interface class LocalLifecycleEventReauthorizationPort {
  /// Rechecks that the recorded actor remains authorized for the current
  /// trigger and target scope, using only [transaction]. Implementations must
  /// fail closed when the actor or active trigger is unavailable.
  Future<LocalLifecycleAuthorizedExecution> reauthorizeWithin(
    Transaction transaction, {
    required LocalLifecycleOutboxDelivery delivery,
    required LocalLifecycleActiveAutomation automation,
  });
}

abstract interface class LocalLifecycleActionExecutorPort {
  /// Executes only transaction-bound local effects. Implementations must use
  /// [transaction] for every write and use [idempotencyKey] for deduplication;
  /// no network, timer, or external side effect is allowed in this callback.
  Future<void> executeWithin(
    Transaction transaction, {
    required LocalLifecycleOutboxDelivery delivery,
    required LocalLifecycleActiveAutomation automation,
    required LocalLifecycleAuthorizedExecution authorization,
    required AutomaticActionIdempotencyKey idempotencyKey,
  });
}

/// Bounded, explicit one-item dispatcher for the S073 after-commit outbox.
/// It is intentionally not self-starting and creates no timer/background task.
/// Effect writes and acknowledgement share one SQLite transaction; if lease
/// validation fails, both are rolled back.
class LocalLifecycleEventDispatcher {
  LocalLifecycleEventDispatcher({
    required LocalStoreTransactionBoundary transactions,
    required LocalLifecycleEventOutboxRepository outbox,
    required LocalLifecycleAutomationResolverPort automationResolver,
    required LocalLifecycleEventReauthorizationPort authorization,
    required LocalLifecycleActionExecutorPort executor,
    DateTime Function()? clock,
    this.leaseDuration = const Duration(minutes: 2),
  }) : _transactions = transactions,
       _outbox = outbox,
       _automationResolver = automationResolver,
       _authorization = authorization,
       _executor = executor,
       _clock = clock ?? DateTime.now {
    if (leaseDuration <= Duration.zero || leaseDuration > maxLocalLifecycleOutboxLease) {
      throw ArgumentError.value(leaseDuration, 'leaseDuration');
    }
  }

  final LocalStoreTransactionBoundary _transactions;
  final LocalLifecycleEventOutboxRepository _outbox;
  final LocalLifecycleAutomationResolverPort _automationResolver;
  final LocalLifecycleEventReauthorizationPort _authorization;
  final LocalLifecycleActionExecutorPort _executor;
  final DateTime Function() _clock;
  final Duration leaseDuration;
  bool _dispatching = false;

  Future<LocalLifecycleDispatchResult> dispatchNext() async {
    _transactions.ensureOpen();
    if (_dispatching) return LocalLifecycleDispatchResult.alreadyRunning;
    _dispatching = true;
    try {
      final delivery = await _transactions.runRetryingWrite(
        (transaction) => _outbox.claimNext(
          transaction,
          leaseDuration: leaseDuration,
        ),
      );
      if (delivery == null) return LocalLifecycleDispatchResult.noWork;

      LocalLifecycleActiveAutomation? resolved;
      try {
        return await _transactions.runRetryingWrite((transaction) async {
          _requireCurrentLease(delivery);
          resolved = await _automationResolver.resolveCurrentWithin(
            transaction,
            delivery,
          );
          final automation = resolved;
          if (automation == null) {
            throw const LocalLifecycleDispatchFailure(
              'TRIGGER_NOT_ACTIVE',
              retryable: false,
            );
          }
          final definition = automation.definition;
          if (definition.triggerId != delivery.key.triggerId ||
              definition.eventKind != delivery.event.kind ||
              definition.phase != LocalLifecycleEventPhase.afterCommit ||
              automation.moduleId != delivery.event.target.moduleId ||
              automation.docTypeName != delivery.event.target.docTypeName ||
              !_scopeMatchesTarget(automation.scope, delivery.event.target)) {
            throw const LocalLifecycleDispatchFailure(
              'TRIGGER_SCOPE_MISMATCH',
              retryable: false,
            );
          }
          late final ValidatedAutomaticAction validated;
          try {
            validated = AutomaticActionValidator().validate(
              definition,
              approvedGraph: automation.approvedGraph,
            );
          } on ContractError {
            throw const LocalLifecycleDispatchFailure(
              'INVALID_AUTOMATION',
              retryable: false,
            );
          }
          if (!definition.enabled) {
            if (!await _outbox.complete(transaction, delivery)) {
              throw const _StaleLifecycleLease();
            }
            return LocalLifecycleDispatchResult.disabled;
          }
          if (delivery.attempt > definition.retryPolicy.maxAttempts) {
            throw const LocalLifecycleDispatchFailure(
              'AUTOMATION_ATTEMPTS_EXHAUSTED',
              retryable: false,
            );
          }
          final key = validated.keyFor(
            event: delivery.event,
            phase: LocalLifecycleEventPhase.afterCommit,
          );
          if (key == null) {
            throw const LocalLifecycleDispatchFailure(
              'AUTOMATION_DISABLED',
              retryable: false,
            );
          }
          final authorization = await _authorization.reauthorizeWithin(
            transaction,
            delivery: delivery,
            automation: automation,
          );
          if (authorization.actorUserId != delivery.event.actorUserId ||
              authorization.workspaceId != delivery.workspaceId ||
              !_sameScope(authorization.scope, automation.scope) ||
              !_scopeMatchesTarget(authorization.scope, delivery.event.target)) {
            throw const LocalLifecycleDispatchFailure(
              'EVENT_ACTOR_SCOPE_DENIED',
              retryable: false,
            );
          }
          _requireCurrentLease(delivery);
          await _executor.executeWithin(
            transaction,
            delivery: delivery,
            automation: automation,
            authorization: authorization,
            idempotencyKey: key,
          );
          if (!await _outbox.complete(transaction, delivery)) {
            throw const _StaleLifecycleLease();
          }
          return LocalLifecycleDispatchResult.completed;
        });
      } on _StaleLifecycleLease {
        return LocalLifecycleDispatchResult.leaseLost;
      } on LocalLifecycleDispatchFailure catch (failure) {
        return _recordFailure(delivery, resolved, failure);
      } catch (_) {
        return _recordFailure(
          delivery,
          resolved,
          const LocalLifecycleDispatchFailure(
            'DISPATCH_FAILED',
            retryable: true,
          ),
        );
      }
    } finally {
      _dispatching = false;
    }
  }

  Future<LocalLifecycleDispatchResult> _recordFailure(
    LocalLifecycleOutboxDelivery delivery,
    LocalLifecycleActiveAutomation? automation,
    LocalLifecycleDispatchFailure failure,
  ) async {
    final safeFailure = _safeFailure(failure);
    final policy = automation?.definition.retryPolicy;
    if (safeFailure.retryable && policy != null && delivery.attempt < policy.maxAttempts) {
      final delay = policy.delayBeforeAttempt(delivery.attempt + 1);
      final scheduled = await _transactions.runRetryingWrite(
        (transaction) => _outbox.retry(
          transaction,
          delivery,
          failureCode: safeFailure.code,
          delay: delay,
        ),
      );
      return scheduled
          ? LocalLifecycleDispatchResult.retryScheduled
          : LocalLifecycleDispatchResult.leaseLost;
    }
    final dead = await _transactions.runRetryingWrite((transaction) async {
      final now = _clock().toUtc().millisecondsSinceEpoch;
      final changed = await transaction.update(
        localLifecycleEventOutboxTableName,
        {
          'state': 'DEAD',
          'lease_token': null,
          'lease_expires_at_ms': null,
          'last_error_code': safeFailure.code,
        },
        where: "logical_event_id = ? AND trigger_id = ? AND state = 'LEASED' "
            'AND lease_token = ? AND lease_expires_at_ms > ?',
        whereArgs: [
          delivery.key.logicalEventId,
          delivery.key.triggerId,
          delivery.leaseToken,
          now,
        ],
      );
      return changed == 1;
    });
    return dead
        ? LocalLifecycleDispatchResult.deadLettered
        : LocalLifecycleDispatchResult.leaseLost;
  }

  void _requireCurrentLease(LocalLifecycleOutboxDelivery delivery) {
    if (delivery.state != LocalLifecycleOutboxState.leased ||
        delivery.leaseToken == null ||
        delivery.leaseExpiresAtUtc == null ||
        !delivery.leaseExpiresAtUtc!.isAfter(_clock().toUtc())) {
      throw const _StaleLifecycleLease();
    }
  }
}

enum LocalLifecycleDispatchResult {
  noWork,
  alreadyRunning,
  completed,
  disabled,
  retryScheduled,
  deadLettered,
  leaseLost,
}

class LocalLifecycleDispatchFailure implements Exception {
  const LocalLifecycleDispatchFailure(this.code, {required this.retryable});

  final String code;
  final bool retryable;

  void validate() {
    if (!_dispatchFailureCode.hasMatch(code)) {
      throw const FormatException('Unsafe local lifecycle dispatch failure code.');
    }
  }
}

LocalLifecycleDispatchFailure _safeFailure(LocalLifecycleDispatchFailure failure) {
  try {
    failure.validate();
    return failure;
  } on FormatException {
    return const LocalLifecycleDispatchFailure('DISPATCH_FAILED', retryable: false);
  }
}

class _StaleLifecycleLease implements Exception {
  const _StaleLifecycleLease();
}

bool _scopeMatchesTarget(RecordScope scope, LocalLifecycleEventTarget target) =>
    scope.organizationId == target.organizationId &&
    scope.companyId == target.companyId &&
    scope.branchId == target.branchId;

bool _sameScope(RecordScope left, RecordScope right) =>
    left.organizationId == right.organizationId &&
    left.companyId == right.companyId &&
    left.branchId == right.branchId;
