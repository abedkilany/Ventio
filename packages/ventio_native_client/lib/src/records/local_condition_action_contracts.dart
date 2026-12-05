import 'local_condition_action_models.dart';

/// Manual-only S072 lifecycle and execution API for Native applications.
abstract interface class LocalConditionActionExecutionPort {
  Future<void> activateLocalConditionActionGraph({
    required LocalConditionActionActivationRequest request,
  });

  Future<LocalConditionActionRunReport> runLocalConditionActionGraph({
    required LocalConditionActionRunRequest request,
  });
}
