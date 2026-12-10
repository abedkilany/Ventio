// S073 bounded manual recovery cases. Authored only; NOT_RUN.
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio_native_client/src/events/local_lifecycle_event_dispatcher.dart';
import 'package:ventio_native_client/src/events/local_lifecycle_event_recovery.dart';

void main() {
  test(
    'S073-NATIVE28 recovery dispatches sequentially and stops at no work with bounded summary',
    () async {
      final queue = [
        LocalLifecycleDispatchResult.completed,
        LocalLifecycleDispatchResult.retryScheduled,
        LocalLifecycleDispatchResult.noWork,
        LocalLifecycleDispatchResult.completed,
      ];
      var calls = 0;
      final recovery = LocalLifecycleEventRecovery.fromDispatchNext(() async {
        calls++;
        return queue.removeAt(0);
      });

      final result = await recovery.recoverPending(maxDeliveries: 8);

      expect(calls, 3);
      expect(result.dispatchCalls, 3);
      expect(result.outcomes, [
        LocalLifecycleDispatchResult.completed,
        LocalLifecycleDispatchResult.retryScheduled,
        LocalLifecycleDispatchResult.noWork,
      ]);
      expect(result.completedCount, 1);
      expect(result.retryScheduledCount, 1);
      expect(result.stopReason, LocalLifecycleRecoveryStopReason.noWork);
    },
  );

  test(
    'S073-NATIVE29 recovery stops immediately on reentry or lease loss',
    () async {
      for (final terminal in [
        LocalLifecycleDispatchResult.alreadyRunning,
        LocalLifecycleDispatchResult.leaseLost,
      ]) {
        var calls = 0;
        final recovery = LocalLifecycleEventRecovery.fromDispatchNext(() async {
          calls++;
          return terminal;
        });

        final result = await recovery.recoverPending(maxDeliveries: 5);

        expect(calls, 1);
        expect(result.outcomes, [terminal]);
        expect(
          result.stopReason,
          terminal == LocalLifecycleDispatchResult.alreadyRunning
              ? LocalLifecycleRecoveryStopReason.alreadyRunning
              : LocalLifecycleRecoveryStopReason.leaseLost,
        );
      }
    },
  );

  test(
    'S073-NATIVE30 recovery never exceeds requested delivery bound',
    () async {
      var calls = 0;
      final recovery = LocalLifecycleEventRecovery.fromDispatchNext(() async {
        calls++;
        return LocalLifecycleDispatchResult.deadLettered;
      });

      final result = await recovery.recoverPending(maxDeliveries: 3);

      expect(calls, 3);
      expect(result.dispatchCalls, 3);
      expect(result.outcomes, hasLength(3));
      expect(result.deadLetteredCount, 3);
      expect(
        result.stopReason,
        LocalLifecycleRecoveryStopReason.maxDeliveriesReached,
      );
    },
  );

  test(
    'S073-NATIVE31 recovery rejects bounds outside 1..100 before dispatch',
    () async {
      var calls = 0;
      final recovery = LocalLifecycleEventRecovery.fromDispatchNext(() async {
        calls++;
        return LocalLifecycleDispatchResult.noWork;
      });

      await expectLater(
        recovery.recoverPending(maxDeliveries: 0),
        throwsArgumentError,
      );
      await expectLater(
        recovery.recoverPending(maxDeliveries: 101),
        throwsArgumentError,
      );
      expect(calls, 0);
    },
  );
}
