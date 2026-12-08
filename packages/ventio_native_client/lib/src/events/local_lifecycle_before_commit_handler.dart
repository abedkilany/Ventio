import 'package:sqflite_common/sqlite_api.dart';
import 'package:ventio_core/ventio_core.dart';

import '../local_data/local_store_contracts.dart';
import '../records/local_record_models.dart';
import 'local_lifecycle_event_dispatcher.dart';

/// An in-memory description of a mutation event. It is created from the
/// authenticated operation inside its write transaction and is never queued.
class LocalLifecycleBeforeCommitRequest {
  LocalLifecycleBeforeCommitRequest({
    required this.workspaceId,
    required this.event,
    required Iterable<String> ancestry,
  }) : ancestry = LocalLifecycleEventChain(ancestry);

  final String workspaceId;
  final LocalLifecycleEventEnvelope event;
  final LocalLifecycleEventChain ancestry;
}

abstract interface class LocalLifecycleBeforeCommitAutomationPort {
  Future<List<String>> listBeforeCommitTriggerIdsWithin(
    Transaction transaction,
    LocalLifecycleBeforeCommitRequest request,
  );

  Future<LocalLifecycleActiveAutomation?> resolveBeforeCommitWithin(
    Transaction transaction,
    LocalLifecycleBeforeCommitRequest request, {
    required String triggerId,
  });
}

abstract interface class LocalLifecycleBeforeCommitAuthorizationPort {
  Future<LocalLifecycleAuthorizedExecution> reauthorizeBeforeCommitWithin(
    Transaction transaction,
    LocalLifecycleBeforeCommitRequest request, {
    required LocalLifecycleActiveAutomation automation,
  });
}

abstract interface class LocalLifecycleBeforeCommitActionPort {
  Future<void> executeBeforeCommitWithin(
    Transaction transaction,
    LocalLifecycleBeforeCommitRequest request, {
    required LocalLifecycleActiveAutomation automation,
    required LocalLifecycleAuthorizedExecution authorization,
    required AutomaticActionIdempotencyKey idempotencyKey,
  });
}

/// Runs the finite set of active before-commit handlers synchronously in the
/// mutation transaction. Any resolution, authorization, validation, or action
/// failure propagates to the caller and rolls back the mutation.
class LocalLifecycleBeforeCommitHandler {
  const LocalLifecycleBeforeCommitHandler({
    required this.automations,
    required this.authorization,
    required this.actions,
  });

  final LocalLifecycleBeforeCommitAutomationPort automations;
  final LocalLifecycleBeforeCommitAuthorizationPort authorization;
  final LocalLifecycleBeforeCommitActionPort actions;

  Future<void> runWithin(
    Transaction transaction,
    LocalLifecycleBeforeCommitRequest request,
  ) async {
    final triggerIds = await automations.listBeforeCommitTriggerIdsWithin(
      transaction,
      request,
    );
    for (final triggerId in triggerIds) {
      final chain = request.ancestry.append(triggerId);
      final automation = await automations.resolveBeforeCommitWithin(
        transaction,
        request,
        triggerId: triggerId,
      );
      if (automation == null) {
        throw const LocalLifecycleDispatchFailure(
          'TRIGGER_NOT_ACTIVE',
          retryable: false,
        );
      }
      final definition = automation.definition;
      if (!definition.enabled ||
          definition.phase != LocalLifecycleEventPhase.beforeCommit ||
          definition.eventKind != request.event.kind ||
          definition.triggerId != triggerId ||
          automation.moduleId != request.event.target.moduleId ||
          automation.docTypeName != request.event.target.docTypeName ||
          !_sameScope(automation.scope, request.event.target)) {
        throw const LocalLifecycleDispatchFailure(
          'TRIGGER_SCOPE_MISMATCH',
          retryable: false,
        );
      }
      late final ValidatedAutomaticAction validated;
      try {
        validated = AutomaticActionValidator().validate(
          definition,
          approvedGraph: automation.approvedGraph,
        );
      } on ContractError {
        throw const LocalLifecycleDispatchFailure(
          'INVALID_AUTOMATION',
          retryable: false,
        );
      }
      final key = validated.keyFor(
        event: request.event,
        phase: LocalLifecycleEventPhase.beforeCommit,
      );
      if (key == null) {
        throw const LocalLifecycleDispatchFailure(
          'AUTOMATION_DISABLED',
          retryable: false,
        );
      }
      final grant = await authorization.reauthorizeBeforeCommitWithin(
        transaction,
        request,
        automation: automation,
      );
      if (grant.actorUserId != request.event.actorUserId ||
          grant.workspaceId != request.workspaceId ||
          !_sameScope(grant.scope, request.event.target)) {
        throw const LocalLifecycleDispatchFailure(
          'EVENT_ACTOR_SCOPE_DENIED',
          retryable: false,
        );
      }
      await actions.executeBeforeCommitWithin(
        transaction,
        LocalLifecycleBeforeCommitRequest(
          workspaceId: request.workspaceId,
          event: request.event,
          ancestry: chain.triggerIds,
        ),
        automation: automation,
        authorization: grant,
        idempotencyKey: key,
      );
    }
  }
}

bool _sameScope(RecordScope scope, LocalLifecycleEventTarget target) =>
    scope.organizationId == target.organizationId &&
    scope.companyId == target.companyId &&
    scope.branchId == target.branchId;
