// S073 LocalApplicationService manual recovery wrapper cases. Authored source-only;
// S073-NATIVE36–38 are NOT_RUN.
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/diagnostics/local_diagnostics.dart';
import 'package:ventio_native_client/src/events/local_lifecycle_event_dispatcher.dart';
import 'package:ventio_native_client/src/events/local_lifecycle_event_recovery.dart';
import 'package:ventio_native_client/src/platform/applications/local_application_service.dart';

class _Store implements LocalExtensionStore {
  LocalLifecycleRecoverySummary? summary;
  Object? failure;
  final List<int> bounds = [];

  @override
  Future<LocalLifecycleRecoverySummary> recoverPendingLifecycleEvents({
    required int maxDeliveries,
  }) async {
    bounds.add(maxDeliveries);
    final issue = failure;
    if (issue != null) throw issue;
    final result = summary;
    if (result == null) throw StateError('test summary was not configured');
    return result;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _DiagnosticSource implements DiagnosticEventSource {
  LocalDiagnosticInput? input;

  @override
  Future<ManagementDiagnosticEvent> record(LocalDiagnosticInput input) async {
    this.input = input;
    throw StateError('diagnostic capture stops before persistence');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<LocalLifecycleRecoverySummary> _emptyRecoverySummary() =>
    LocalLifecycleEventRecovery.fromDispatchNext(
      () async => LocalLifecycleDispatchResult.noWork,
    ).recoverPending(maxDeliveries: 2);

void main() {
  test(
    'S073-NATIVE36 manual service wrapper forwards bound and returns summary',
    () async {
      final store = _Store()..summary = await _emptyRecoverySummary();
      final service = LocalApplicationService(store);

      final result = await service.recoverPendingLifecycleEvents(
        maxDeliveries: 7,
      );

      expect(store.bounds, [7]);
      expect(identical(result, store.summary), isTrue);
      expect(result.maxDeliveries, 2);
      expect(result.stopReason, LocalLifecycleRecoveryStopReason.noWork);
    },
  );

  test(
    'S073-NATIVE37 recovery failures use the existing safe diagnostic path',
    () async {
      const failure = ExtensionStoreException(
        'LOCAL_IDENTITY_REQUIRED',
        'private lifecycle identity detail',
      );
      final store = _Store()..failure = failure;
      final diagnostics = _DiagnosticSource();
      final service = LocalApplicationService(
        store,
        diagnosticEventSource: diagnostics,
      );

      await expectLater(
        service.recoverPendingLifecycleEvents(maxDeliveries: 4),
        throwsA(same(failure)),
      );

      expect(store.bounds, [4]);
      expect(diagnostics.input?.code, 'LOCAL_IDENTITY_REQUIRED');
      expect(diagnostics.input?.component, 'local.runtime.record');
      expect(
        diagnostics.input?.safeExplanation,
        isNot(contains('private lifecycle identity detail')),
      );
    },
  );

  test('S073-NATIVE38 invalid bounds are delegated to the Store', () async {
    final store = _Store()..failure = ArgumentError.value(0, 'maxDeliveries');
    final service = LocalApplicationService(store);

    await expectLater(
      service.recoverPendingLifecycleEvents(maxDeliveries: 0),
      throwsArgumentError,
    );

    expect(store.bounds, [0]);
  });
}
