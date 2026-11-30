import 'package:ventio_core/ventio_core.dart';

import '../application_manager/host_extension_packages.dart';
import '../application_manager/local_extension_store.dart';
import '../diagnostics/local_diagnostics.dart';
import '../host/host_transport.dart';
import '../synchronization/command_id.dart';
import '../synchronization/host_sync_service.dart';

Future<HostSyncFailureException> builderRecordHostSyncFailure(
  Object error, {
  DiagnosticEventSource? source,
}) async {
  final code = switch (error) {
    HostTransportException() => error.code,
    HostPackageTransportException() => error.code,
    HostSyncIdentityMismatchException() => 'HOST_QUEUE_IDENTITY_MISMATCH',
    _ => 'HOST_SYNC_FAILED',
  };
  final safeCode = RegExp(r'^[A-Z][A-Z0-9_]{0,79}$').hasMatch(code)
      ? code
      : 'HOST_SYNC_FAILED';
  final correlationId =
      error is HostTransportException && error.correlationId != null
      ? error.correlationId!
      : newLocalCorrelationId();
  final retryable = error is HostTransportException
      ? error.retryable
      : error is HostPackageTransportException && error.retryable;
  final category = switch (safeCode) {
    'HOST_UNREACHABLE' ||
    'HOST_REQUEST_TIMEOUT' ||
    'HOST_TLS_VALIDATION_FAILED' => ManagementDiagnosticCategory.networkTls,
    'UNAUTHENTICATED' ||
    'HOST_CREDENTIAL_MISSING' => ManagementDiagnosticCategory.authentication,
    'PERMISSION_DENIED' ||
    'SCOPE_DENIED' ||
    'HOST_QUEUE_IDENTITY_MISMATCH' ||
    'HOST_PROFILE_IDENTITY_CHANGED' =>
      ManagementDiagnosticCategory.authorization,
    _ => ManagementDiagnosticCategory.synchronization,
  };
  final input = LocalDiagnosticInput(
    code: safeCode,
    component: 'client.synchronization',
    category: category,
    severity: ManagementDiagnosticSeverity.error,
    retryable: retryable,
    messageKey: 'native.diagnostics.host_sync_failed',
    safeExplanation:
        'Host synchronization failed. Pending operations remain saved on this device.',
    recommendedAction:
        'Check Host connectivity and permissions, then retry. Share the correlation reference with an administrator if the issue continues.',
    correlationId: correlationId,
  );
  LocalDiagnosticsStore? ownedStore;
  try {
    if (source != null) {
      await source.record(input);
    } else {
      ownedStore = await openDefaultLocalDiagnosticsStore();
      await ownedStore.record(input);
    }
  } catch (_) {
    // A diagnostic write failure must never replace the original safe error.
  } finally {
    try {
      await ownedStore?.close();
    } catch (_) {
      // Queue state remains available if diagnostic persistence fails.
    }
  }
  return HostSyncFailureException(
    code: safeCode,
    correlationId: correlationId,
    retryable: retryable,
  );
}

Future<HostSyncIdentity> builderRequireHostSyncIdentity(
  HostExtensionPackageClient client,
  HostConnectionProfile profile,
) async {
  final identity = await client.session();
  final selectedScopeIsGranted = identity.scopes.any(
    (scope) =>
        scope.companyId == profile.companyId &&
        scope.branchId == profile.branchId,
  );
  if (!identity.persistent ||
      identity.tenantId != profile.tenantId ||
      identity.actorId != profile.actorId ||
      identity.deviceId != profile.deviceId ||
      !selectedScopeIsGranted) {
    throw const HostPackageTransportException('HOST_PROFILE_IDENTITY_CHANGED');
  }
  return HostSyncIdentity(
    tenantId: profile.tenantId,
    companyId: profile.companyId,
    branchId: profile.branchId,
    actorId: profile.actorId!,
    deviceId: profile.deviceId!,
  );
}
