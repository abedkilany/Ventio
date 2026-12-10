import 'package:sqflite_common/sqlite_api.dart';
import 'package:ventio_core/ventio_core.dart';

import '../identity/local_identity_repository.dart';
import '../records/local_record_models.dart';
import 'local_lifecycle_before_commit_handler.dart';
import 'local_lifecycle_event_dispatcher.dart';
import 'local_lifecycle_event_outbox_repository.dart';

/// Concrete adapter for the dispatcher's event-actor authorization port.
/// It uses only the caller-owned transaction and the current authenticated
/// local identity; it never substitutes an owner/system identity. Record row
/// and field-level write authorization remains the action executor's duty.
class LocalLifecycleEventReauthorizationAdapter
    implements
        LocalLifecycleEventReauthorizationPort,
        LocalLifecycleBeforeCommitAuthorizationPort {
  const LocalLifecycleEventReauthorizationAdapter(this._identity);

  final LocalOperationAuthorizationPort _identity;

  @override
  Future<LocalLifecycleAuthorizedExecution> reauthorizeWithin(
    Transaction transaction, {
    required LocalLifecycleOutboxDelivery delivery,
    required LocalLifecycleActiveAutomation automation,
  }) async {
    final definition = automation.definition;
    if (!definition.enabled ||
        definition.triggerId != delivery.key.triggerId ||
        definition.eventKind != delivery.event.kind ||
        definition.phase != LocalLifecycleEventPhase.afterCommit ||
        definition.executionIdentity !=
            AutomaticActionExecutionIdentity.eventActor ||
        definition.graph != automation.approvedGraph ||
        !_sameScope(automation.scope, delivery.event.target)) {
      throw const LocalLifecycleDispatchFailure(
        'TRIGGER_SCOPE_MISMATCH',
        retryable: false,
      );
    }

    final session = _identity.authenticatedLocalSession;
    if (session == null) {
      throw const LocalLifecycleDispatchFailure(
        'LOCAL_AUTH_REQUIRED',
        retryable: false,
      );
    }
    if (session.userId != delivery.event.actorUserId ||
        session.workspaceId != delivery.workspaceId) {
      throw const LocalLifecycleDispatchFailure(
        'EVENT_ACTOR_SCOPE_DENIED',
        retryable: false,
      );
    }

    await _identity.requireLocalPermissionWithin(
      transaction,
      _permissionFor(delivery.event.kind),
    );

    // Permission checks can await database reads. Do not return a grant if
    // sign-out, expiry, workspace switch, or actor switch occurred meanwhile.
    final currentSession = _identity.authenticatedLocalSession;
    if (!identical(currentSession, session) ||
        currentSession?.userId != delivery.event.actorUserId ||
        currentSession?.workspaceId != delivery.workspaceId) {
      throw const LocalLifecycleDispatchFailure(
        'EVENT_ACTOR_SESSION_CHANGED',
        retryable: false,
      );
    }

    return LocalLifecycleAuthorizedExecution(
      actorUserId: currentSession!.userId,
      workspaceId: currentSession.workspaceId,
      scope: automation.scope,
    );
  }

  @override
  Future<LocalLifecycleAuthorizedExecution> reauthorizeBeforeCommitWithin(
    Transaction transaction,
    LocalLifecycleBeforeCommitRequest request, {
    required LocalLifecycleActiveAutomation automation,
  }) async {
    final event = request.event;
    final definition = automation.definition;
    if (!definition.enabled ||
        definition.eventKind != event.kind ||
        definition.phase != LocalLifecycleEventPhase.beforeCommit ||
        definition.executionIdentity !=
            AutomaticActionExecutionIdentity.eventActor ||
        definition.graph != automation.approvedGraph ||
        automation.moduleId != event.target.moduleId ||
        automation.docTypeName != event.target.docTypeName ||
        !_sameScope(automation.scope, event.target)) {
      throw const LocalLifecycleDispatchFailure(
        'TRIGGER_SCOPE_MISMATCH',
        retryable: false,
      );
    }
    final session = _identity.authenticatedLocalSession;
    if (session == null) {
      throw const LocalLifecycleDispatchFailure(
        'LOCAL_AUTH_REQUIRED',
        retryable: false,
      );
    }
    if (session.userId != event.actorUserId ||
        session.workspaceId != request.workspaceId) {
      throw const LocalLifecycleDispatchFailure(
        'EVENT_ACTOR_SCOPE_DENIED',
        retryable: false,
      );
    }
    await _identity.requireLocalPermissionWithin(
      transaction,
      _permissionFor(event.kind),
    );
    final currentSession = _identity.authenticatedLocalSession;
    if (!identical(currentSession, session) ||
        currentSession?.userId != event.actorUserId ||
        currentSession?.workspaceId != request.workspaceId) {
      throw const LocalLifecycleDispatchFailure(
        'EVENT_ACTOR_SESSION_CHANGED',
        retryable: false,
      );
    }
    return LocalLifecycleAuthorizedExecution(
      actorUserId: currentSession!.userId,
      workspaceId: currentSession.workspaceId,
      scope: automation.scope,
    );
  }
}

String _permissionFor(LocalLifecycleEventKind kind) => switch (kind) {
  LocalLifecycleEventKind.recordCreated => 'platform.records.create',
  LocalLifecycleEventKind.recordUpdated ||
  LocalLifecycleEventKind.recordTransitioned => 'platform.records.update',
  LocalLifecycleEventKind.recordDeleted => 'platform.records.delete',
};

bool _sameScope(RecordScope scope, LocalLifecycleEventTarget target) =>
    scope.organizationId == target.organizationId &&
    scope.companyId == target.companyId &&
    scope.branchId == target.branchId;
