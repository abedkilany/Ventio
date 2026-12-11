import '../diagnostics/local_diagnostics.dart';
import 'local_identity_repository.dart';
import 'local_password_policy.dart';

/// Application boundary for local workspace setup and owner identity.
/// Persistence details remain in LocalIdentityRepository.
class LocalWorkspaceService {
  const LocalWorkspaceService(this._repository, {this.diagnosticEventSource});

  final LocalIdentityStorePort _repository;
  final DiagnosticEventSource? diagnosticEventSource;

  LocalOwnerSecurityPort get _ownerSecurity =>
      _repository as LocalOwnerSecurityPort;
  LocalPasswordPolicyPort get _passwordPolicy =>
      _repository as LocalPasswordPolicyPort;

  Future<LocalPasswordPolicy> readPasswordPolicy() => _observe(
    LocalDiagnosticOperation.workspaceRead,
    _passwordPolicy.readLocalPasswordPolicy,
  );

  Future<LocalPasswordPolicy> readPasswordPolicyForCredentialSetup() =>
      _observe(
        LocalDiagnosticOperation.workspaceRead,
        _passwordPolicy.readPasswordPolicyForCredentialSetup,
      );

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

  Future<LocalWorkspaceSetupResult> createWorkspaceWithRecovery({
    required String workspaceName,
    required String ownerDisplayName,
    required String username,
    required String password,
  }) => _observe(
    LocalDiagnosticOperation.workspaceWrite,
    () => _ownerSecurity.createLocalWorkspaceWithRecovery(
      workspaceName: workspaceName,
      ownerDisplayName: ownerDisplayName,
      username: username,
      password: password,
    ),
  );

  Future<void> changeOwnerPassword({
    required String currentPassword,
    required String newPassword,
  }) => _observe(
    LocalDiagnosticOperation.workspaceWrite,
    () => _ownerSecurity.changeAuthenticatedOwnerPassword(
      currentPassword: currentPassword,
      newPassword: newPassword,
    ),
  );

  Future<String?> provisionOwnerRecoveryCodeIfMissing() => _observe(
    LocalDiagnosticOperation.workspaceWrite,
    _ownerSecurity.provisionOwnerRecoveryCodeIfMissing,
  );

  Future<LocalOwnerRecoveryResult?> recoverOwner({
    required String username,
    required String recoveryCode,
    required String newPassword,
  }) => _observe(
    LocalDiagnosticOperation.workspaceWrite,
    () => _ownerSecurity.recoverLocalOwner(
      username: username,
      recoveryCode: recoveryCode,
      newPassword: newPassword,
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
