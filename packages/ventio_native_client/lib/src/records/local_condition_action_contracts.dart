import 'local_condition_action_models.dart';

/// Manual-only S072 lifecycle and execution API for Native applications.
abstract interface class LocalConditionActionExecutionPort {
  /// Activates one S072 graph revision. Optional S073 bindings are accepted
  /// only as enabled after-commit definitions of this revision and require an
  /// explicit target scope; Native persists them with the graph atomically.
  Future<void> activateLocalConditionActionGraph({
    required LocalConditionActionActivationRequest request,
  });

  Future<LocalConditionActionRunReport> runLocalConditionActionGraph({
    required LocalConditionActionRunRequest request,
  });
}
