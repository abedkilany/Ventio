import '../../application_manager/local_extension_store.dart';
import '../../diagnostics/local_diagnostics.dart';

/// Small application-service boundary for local workspace lifecycle and
/// identity. SQLite details stay in [LocalExtensionStore].
class LocalWorkspaceService {
  const LocalWorkspaceService(this._repository, {this.diagnosticEventSource});

  final LocalExtensionStore _repository;
  final DiagnosticEventSource? diagnosticEventSource;

  Future<T> _observe<T>(
    LocalDiagnosticOperation operation,
    Future<T> Function() action,
  ) async {
    try {
      return await action();
    } on Object catch (failure, stackTrace) {
      await recordLocalDiagnosticFailure(
        source: diagnosticEventSource,
        operation: operation,
        failure: failure,
        stackTrace: stackTrace,
      );
      Error.throwWithStackTrace(failure, stackTrace);
    }
  }

  Future<LocalWorkspaceInfo?> loadWorkspace() => _observe(
    LocalDiagnosticOperation.workspaceRead,
    _repository.getLocalWorkspaceInfo,
  );

  Future<LocalWorkspaceSession> createWorkspace({
    required String workspaceName,
    required String ownerDisplayName,
    required String username,
    required String password,
  }) => _observe(
    LocalDiagnosticOperation.workspaceWrite,
    () => _repository.createLocalWorkspace(
      workspaceName: workspaceName,
      ownerDisplayName: ownerDisplayName,
      username: username,
      password: password,
    ),
  );

  Future<bool> requiresOwnerReauthentication() => _observe(
    LocalDiagnosticOperation.workspaceRead,
    _repository.requiresLocalOwnerReauthentication,
  );

  Future<LocalWorkspaceSession> reconfigureRestoredOwner({
    required String ownerDisplayName,
    required String username,
    required String password,
  }) => _observe(
    LocalDiagnosticOperation.workspaceWrite,
    () => _repository.reconfigureRestoredLocalOwner(
      ownerDisplayName: ownerDisplayName,
      username: username,
      password: password,
    ),
  );

  Future<LocalWorkspaceSession?> signIn({
    required String username,
    required String password,
  }) => _observe(
    LocalDiagnosticOperation.workspaceRead,
    () => _repository.authenticateLocalOwner(
      username: username,
      password: password,
    ),
  );

  void signOut() => _repository.signOutLocalOwner();
}
