import 'local_task_models.dart';
import 'local_task_repository.dart';

/// Narrow application-facing S080 use cases. The repository reauthorizes
/// every call against the current local identity and target policy.
class LocalTaskService {
  const LocalTaskService(this._repository);

  final LocalTaskRepository _repository;

  Future<LocalTask> createTask({
    required LocalTaskTarget target,
    required String assigneeUserId,
    required String title,
    required String idempotencyKey,
    DateTime? dueAt,
  }) => _repository.createTask(
    target: target,
    assigneeUserId: assigneeUserId,
    title: title,
    idempotencyKey: idempotencyKey,
    dueAt: dueAt,
  );

  Future<List<LocalTask>> listAssignedTasks({
    LocalTaskStatus? status,
    int limit = 100,
  }) => _repository.listAssignedTasks(status: status, limit: limit);

  Future<List<LocalTask>> listOwnedTasks({
    LocalTaskStatus? status,
    int limit = 100,
  }) => _repository.listOwnedTasks(status: status, limit: limit);

  Future<LocalTask> reassignTask({
    required String taskId,
    required String assigneeUserId,
    required int expectedRevision,
  }) => _repository.reassignTask(
    taskId: taskId,
    assigneeUserId: assigneeUserId,
    expectedRevision: expectedRevision,
  );

  Future<LocalTask> completeTask({
    required String taskId,
    required int expectedRevision,
  }) => _repository.completeTask(
    taskId: taskId,
    expectedRevision: expectedRevision,
  );

  Future<LocalTask> getTask(String taskId) => _repository.getTask(taskId);

  Future<List<LocalTaskHistoryEvent>> readTaskHistory(String taskId) =>
      _repository.readTaskHistory(taskId);
}
