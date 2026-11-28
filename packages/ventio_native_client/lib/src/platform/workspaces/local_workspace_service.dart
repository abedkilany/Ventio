import '../../application_manager/local_extension_store.dart';

/// Small application-service boundary for local workspace lifecycle and
/// identity. SQLite details stay in [LocalExtensionStore].
class LocalWorkspaceService {
  const LocalWorkspaceService(this._repository);

  final LocalExtensionStore _repository;

  Future<LocalWorkspaceInfo?> loadWorkspace() =>
      _repository.getLocalWorkspaceInfo();

  Future<LocalWorkspaceSession> createWorkspace({
    required String workspaceName,
    required String ownerDisplayName,
    required String username,
    required String password,
  }) => _repository.createLocalWorkspace(
    workspaceName: workspaceName,
    ownerDisplayName: ownerDisplayName,
    username: username,
    password: password,
  );

  Future<LocalWorkspaceSession?> signIn({
    required String username,
    required String password,
  }) => _repository.authenticateLocalOwner(
    username: username,
    password: password,
  );

  void signOut() => _repository.signOutLocalOwner();
}
