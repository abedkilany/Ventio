import 'package:sqflite_common/sqlite_api.dart';
import 'package:ventio_core/ventio_core.dart';

import '../workflows/local_workflow_repository.dart';
import 'local_job_queue.dart';

/// Allowlisted durable adapter for a pinned workflow transition.
/// The transition event, its local effects, and queue acknowledgement share
/// the queue's SQLite transaction.
final class LocalWorkflowTransitionJobHandler implements LocalJobHandler {
  const LocalWorkflowTransitionJobHandler(this.repository);

  final LocalWorkflowRepository repository;

  @override
  Future<void> executeWithin(
    Transaction transaction,
    LocalDurableJob job, {
    required String idempotencyKey,
  }) async {
    final payload = job.payload;
    if (payload.keys.toSet().difference(const {
          'instanceId',
          'transitionId',
          'expectedRevision',
          'eventId',
          'occurredAtUtc',
        }).isNotEmpty ||
        payload.length != 5 ||
        payload['instanceId'] is! String ||
        payload['transitionId'] is! String ||
        payload['expectedRevision'] is! int ||
        payload['eventId'] is! String ||
        payload['occurredAtUtc'] is! String) {
      throw const LocalJobHandlerFailure(
        'WORKFLOW_JOB_INVALID',
        retryable: false,
      );
    }
    final occurredAt = DateTime.tryParse(payload['occurredAtUtc']! as String);
    if (occurredAt == null || !occurredAt.isUtc) {
      throw const LocalJobHandlerFailure(
        'WORKFLOW_JOB_INVALID',
        retryable: false,
      );
    }
    final eventId = payload['eventId']! as String;
    if (eventId != idempotencyKey) {
      throw const LocalJobHandlerFailure(
        'WORKFLOW_JOB_INVALID',
        retryable: false,
      );
    }
    try {
      await repository.transitionWithin(
        transaction,
        instanceId: payload['instanceId']! as String,
        transitionId: payload['transitionId']! as String,
        expectedRevision: payload['expectedRevision']! as int,
        actorUserId: job.executionUserId,
        eventId: eventId,
        occurredAtUtc: occurredAt,
      );
    } on ContractError catch (error) {
      throw LocalJobHandlerFailure(error.code, retryable: false);
    }
  }
}
