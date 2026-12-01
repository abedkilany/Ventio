import '../diagnostics/local_diagnostics.dart';
import 'local_identity_repository.dart';

/// Application boundary for local workspace setup and owner identity.
/// Persistence details remain in LocalIdentityRepository.
class LocalWorkspaceService {
  const LocalWorkspaceService(this._repository, {this.diagnosticEventSource});

  final LocalIdentityStorePort _repository;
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
