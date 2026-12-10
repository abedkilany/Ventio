import 'package:flutter/foundation.dart' show visibleForTesting;

import 'local_lifecycle_event_dispatcher.dart';

typedef LocalLifecycleDispatchNext =
    Future<LocalLifecycleDispatchResult> Function();

enum LocalLifecycleRecoveryStopReason {
  maxDeliveriesReached,
  noWork,
  alreadyRunning,
  leaseLost,
}

/// Bounded result of one explicit recovery request. It contains only the
/// dispatch result enums, never event payloads, record values, or errors.
class LocalLifecycleRecoverySummary {
  LocalLifecycleRecoverySummary._({
    required this.maxDeliveries,
    required Iterable<LocalLifecycleDispatchResult> outcomes,
    required this.stopReason,
  }) : outcomes = List.unmodifiable(outcomes);

  final int maxDeliveries;
  final List<LocalLifecycleDispatchResult> outcomes;
  final LocalLifecycleRecoveryStopReason stopReason;

  int get dispatchCalls => outcomes.length;

  int get completedCount => outcomes
      .where((item) => item == LocalLifecycleDispatchResult.completed)
      .length;

  int get disabledCount => outcomes
      .where((item) => item == LocalLifecycleDispatchResult.disabled)
      .length;

  int get retryScheduledCount => outcomes
      .where((item) => item == LocalLifecycleDispatchResult.retryScheduled)
      .length;

  int get deadLetteredCount => outcomes
      .where((item) => item == LocalLifecycleDispatchResult.deadLettered)
      .length;
}

/// Explicit manual facade over the one-item local lifecycle dispatcher.
/// It processes sequentially and never schedules, starts, or dispatches work
/// outside a caller's [recoverPending] request.
class LocalLifecycleEventRecovery {
  LocalLifecycleEventRecovery(LocalLifecycleEventDispatcher dispatcher)
    : _dispatchNext = dispatcher.dispatchNext;

  @visibleForTesting
  LocalLifecycleEventRecovery.fromDispatchNext(
    LocalLifecycleDispatchNext dispatchNext,
  ) : _dispatchNext = dispatchNext;

  final LocalLifecycleDispatchNext _dispatchNext;

  /// Dispatches at most [maxDeliveries] consecutive one-item attempts.
  /// Stops at no work, a concurrent/reentrant run, or lease loss. A successful,
  /// disabled, retry-scheduled, or dead-lettered outcome counts against the
  /// requested bound and allows the next manual iteration.
  Future<LocalLifecycleRecoverySummary> recoverPending({
    required int maxDeliveries,
  }) async {
    if (maxDeliveries < 1 || maxDeliveries > 100) {
      throw ArgumentError.value(maxDeliveries, 'maxDeliveries');
    }
    final outcomes = <LocalLifecycleDispatchResult>[];
    for (var index = 0; index < maxDeliveries; index++) {
      final outcome = await _dispatchNext();
      outcomes.add(outcome);
      final stopReason = switch (outcome) {
        LocalLifecycleDispatchResult.noWork =>
          LocalLifecycleRecoveryStopReason.noWork,
        LocalLifecycleDispatchResult.alreadyRunning =>
          LocalLifecycleRecoveryStopReason.alreadyRunning,
        LocalLifecycleDispatchResult.leaseLost =>
          LocalLifecycleRecoveryStopReason.leaseLost,
        LocalLifecycleDispatchResult.completed ||
        LocalLifecycleDispatchResult.disabled ||
        LocalLifecycleDispatchResult.retryScheduled ||
        LocalLifecycleDispatchResult.deadLettered => null,
      };
      if (stopReason != null) {
        return LocalLifecycleRecoverySummary._(
          maxDeliveries: maxDeliveries,
          outcomes: outcomes,
          stopReason: stopReason,
        );
      }
    }
    return LocalLifecycleRecoverySummary._(
      maxDeliveries: maxDeliveries,
      outcomes: outcomes,
      stopReason: LocalLifecycleRecoveryStopReason.maxDeliveriesReached,
    );
  }
}
