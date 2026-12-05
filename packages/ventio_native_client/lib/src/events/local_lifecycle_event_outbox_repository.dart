import 'dart:convert';
import 'dart:typed_data';

import 'package:sqflite_common/sqlite_api.dart';
import 'package:ventio_core/ventio_core.dart';

import '../identity/local_identity_repository.dart';
import '../local_data/local_store_contracts.dart';

const localLifecycleEventOutboxTableName = 'local_lifecycle_event_outbox';
const maxLocalLifecycleOutboxAttempts = 8;
const maxLocalLifecycleOutboxPayloadBytes = 4096;
const maxLocalLifecycleOutboxLease = Duration(minutes: 15);
const maxLocalLifecycleOutboxRetryDelay = Duration(hours: 24);

final _outboxFailureCode = RegExp(r'^[A-Z][A-Z0-9_]{0,63}$');

/// One request to enqueue an after-commit trigger without an actor field.
/// IDs must be allocated by the source operation before its retryable write.
class LocalLifecycleEventOutboxRequest {
  const LocalLifecycleEventOutboxRequest({
    required this.logicalEventId,
    required this.correlationId,
    required this.kind,
    required this.target,
    required this.triggerId,
    this.ancestry = const [],
  });

  final String logicalEventId;
  final String correlationId;
  final LocalLifecycleEventKind kind;
  final LocalLifecycleEventTarget target;
  final String triggerId;
  final List<String> ancestry;
}

enum LocalLifecycleOutboxState { pending, leased, completed, dead }

/// Immutable metadata-only outbox item returned by a claim.
class LocalLifecycleOutboxDelivery {
  const LocalLifecycleOutboxDelivery({
    required this.key,
    required this.workspaceId,
    required this.event,
    required this.chain,
    required this.state,
    required this.attempt,
    required this.availableAtUtc,
    required this.leaseToken,
    required this.leaseExpiresAtUtc,
  });

  final LocalLifecycleEventDeliveryKey key;
  final String workspaceId;
  final LocalLifecycleEventEnvelope event;
  final LocalLifecycleEventChain chain;
  final LocalLifecycleOutboxState state;
  final int attempt;
  final DateTime availableAtUtc;
  final String? leaseToken;
  final DateTime? leaseExpiresAtUtc;
}

/// Durable after-commit delivery rows. Every method that accepts a transaction
/// uses only that executor; it never opens or retains a second connection.
/// This repository does not dispatch handlers or create lifecycle hooks.
class LocalLifecycleEventOutboxRepository {
  LocalLifecycleEventOutboxRepository({
    required LocalStoreTransactionBoundary transactions,
    required LocalOperationAuthorizationPort identity,
    required LocalIdentityGenerationPort identityIds,
    DateTime Function()? clock,
  }) : _transactions = transactions,
       _identity = identity,
       _identityIds = identityIds,
       _clock = clock ?? DateTime.now;

  final LocalStoreTransactionBoundary _transactions;
  final LocalOperationAuthorizationPort _identity;
  final LocalIdentityGenerationPort _identityIds;
  final DateTime Function() _clock;

  static Future<void> createTable(DatabaseExecutor executor) async {
    await executor.execute('''
      CREATE TABLE IF NOT EXISTS $localLifecycleEventOutboxTableName (
        logical_event_id TEXT NOT NULL,
        trigger_id TEXT NOT NULL,
        workspace_id TEXT NOT NULL CHECK (length(workspace_id) BETWEEN 1 AND 128),
        actor_user_id TEXT NOT NULL,
        payload_json TEXT NOT NULL,
        state TEXT NOT NULL CHECK (state IN (
          'PENDING', 'LEASED', 'COMPLETED', 'DEAD'
        )),
        attempts INTEGER NOT NULL DEFAULT 0 CHECK (
          attempts >= 0 AND attempts <= $maxLocalLifecycleOutboxAttempts
        ),
        available_at_ms INTEGER NOT NULL,
        created_at_ms INTEGER NOT NULL,
        lease_token TEXT,
        lease_expires_at_ms INTEGER,
        completed_at_ms INTEGER,
        last_error_code TEXT,
        PRIMARY KEY (logical_event_id, trigger_id),
        CHECK (
          (state = 'LEASED' AND lease_token IS NOT NULL AND
            lease_expires_at_ms IS NOT NULL) OR
          (state != 'LEASED' AND lease_token IS NULL AND
            lease_expires_at_ms IS NULL)
        ),
        CHECK (
          (state = 'COMPLETED' AND completed_at_ms IS NOT NULL) OR
          (state != 'COMPLETED' AND completed_at_ms IS NULL)
        )
      )
    ''');
    await executor.execute('''
      CREATE INDEX IF NOT EXISTS local_lifecycle_outbox_due
      ON $localLifecycleEventOutboxTableName(
        state, available_at_ms, lease_expires_at_ms, created_at_ms
      )
    ''');
  }

  /// Enqueues in the source mutation's transaction. The actor is rebuilt from
  /// the current authenticated local session after checking the corresponding
  /// operation permission in that same transaction.
  Future<bool> enqueueAfterCommit(
    Transaction transaction,
    LocalLifecycleEventOutboxRequest request,
  ) async {
    _transactions.ensureOpen();
    final permission = switch (request.kind) {
      LocalLifecycleEventKind.recordCreated => 'platform.records.create',
      LocalLifecycleEventKind.recordUpdated ||
      LocalLifecycleEventKind.recordTransitioned => 'platform.records.update',
      LocalLifecycleEventKind.recordDeleted => 'platform.records.delete',
    };
    await _identity.requireLocalPermissionWithin(transaction, permission);
    final session = _identity.authenticatedLocalSession;
    if (session == null) {
      throw const ContractError(
        'LOCAL_LIFECYCLE_ACTOR_REQUIRED',
        'An authenticated local actor is required for lifecycle events.',
      );
    }

    final event = LocalLifecycleEventEnvelope(
      logicalEventId: request.logicalEventId,
      correlationId: request.correlationId,
      kind: request.kind,
      actorUserId: session.userId,
      target: request.target,
    );
    final key = LocalLifecycleEventDeliveryKey.forTrigger(
      event: event,
      triggerId: request.triggerId,
    );
    final chain = LocalLifecycleEventChain(request.ancestry).append(
      request.triggerId,
    );
    final payload = canonicalJson({
      'event': event.toJson(),
      'chain': chain.toJson(),
    });
    if (Uint8List.fromList(utf8.encode(payload)).length >
        maxLocalLifecycleOutboxPayloadBytes) {
      throw const ContractError(
        'LOCAL_LIFECYCLE_OUTBOX_PAYLOAD_LIMIT',
        'Lifecycle event metadata exceeds its storage bound.',
      );
    }

    final now = _clock().toUtc().millisecondsSinceEpoch;
    final inserted = await transaction.insert(
      localLifecycleEventOutboxTableName,
      {
        'logical_event_id': key.logicalEventId,
        'trigger_id': key.triggerId,
        'workspace_id': session.workspaceId,
        'actor_user_id': session.userId,
        'payload_json': payload,
        'state': 'PENDING',
        'attempts': 0,
        'available_at_ms': now,
        'created_at_ms': now,
      },
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
    if (inserted != 0) return true;

    final existing = await transaction.query(
      localLifecycleEventOutboxTableName,
      where: 'logical_event_id = ? AND trigger_id = ?',
      whereArgs: [key.logicalEventId, key.triggerId],
      limit: 1,
    );
    if (existing.length != 1 ||
        existing.single['workspace_id'] != session.workspaceId ||
        existing.single['actor_user_id'] != session.userId ||
        existing.single['payload_json'] != payload) {
      throw const ContractError(
        'LOCAL_LIFECYCLE_DELIVERY_KEY_REUSE',
        'A lifecycle delivery key cannot identify different event metadata.',
      );
    }
    return false;
  }

  /// Claims the oldest due item inside the caller-owned transaction. Expired
  /// final-attempt leases become DEAD; other expired leases may be reclaimed.
  Future<LocalLifecycleOutboxDelivery?> claimNext(
    Transaction transaction, {
    Duration leaseDuration = const Duration(minutes: 2),
  }) async {
    _transactions.ensureOpen();
    if (leaseDuration <= Duration.zero ||
        leaseDuration > maxLocalLifecycleOutboxLease) {
      throw ArgumentError.value(leaseDuration, 'leaseDuration');
    }
    final now = _clock().toUtc();
    final nowMs = now.millisecondsSinceEpoch;
    await transaction.update(
      localLifecycleEventOutboxTableName,
      {
        'state': 'DEAD',
        'lease_token': null,
        'lease_expires_at_ms': null,
        'last_error_code': 'ATTEMPTS_EXHAUSTED',
      },
      where: "state = 'LEASED' AND lease_expires_at_ms <= ? AND attempts >= ?",
      whereArgs: [nowMs, maxLocalLifecycleOutboxAttempts],
    );
    final rows = await transaction.query(
      localLifecycleEventOutboxTableName,
      where: "((state = 'PENDING' AND available_at_ms <= ?) OR "
          "(state = 'LEASED' AND lease_expires_at_ms <= ?)) AND attempts < ?",
      whereArgs: [nowMs, nowMs, maxLocalLifecycleOutboxAttempts],
      orderBy:
          'available_at_ms ASC, created_at_ms ASC, logical_event_id ASC, trigger_id ASC',
      limit: 1,
    );
    if (rows.isEmpty) return null;

    final row = rows.single;
    final token = _identityIds.newLocalIdentityId();
    final expiresAtMs = now.add(leaseDuration).millisecondsSinceEpoch;
    final nextAttempt = (row['attempts']! as int) + 1;
    final updated = await transaction.update(
      localLifecycleEventOutboxTableName,
      {
        'state': 'LEASED',
        'attempts': nextAttempt,
        'lease_token': token,
        'lease_expires_at_ms': expiresAtMs,
      },
      where: 'logical_event_id = ? AND trigger_id = ? AND attempts = ?',
      whereArgs: [row['logical_event_id'], row['trigger_id'], row['attempts']],
    );
    if (updated != 1) return null;
    return _deliveryFromRow({
      ...row,
      'state': 'LEASED',
      'attempts': nextAttempt,
      'lease_token': token,
      'lease_expires_at_ms': expiresAtMs,
    });
  }

  /// Completes only the currently leased attempt. A stale worker cannot ack a
  /// row after its lease has been reclaimed.
  Future<bool> complete(
    Transaction transaction,
    LocalLifecycleOutboxDelivery delivery,
  ) async {
    _transactions.ensureOpen();
    final token = delivery.leaseToken;
    if (delivery.state != LocalLifecycleOutboxState.leased || token == null) {
      return false;
    }
    final completedAtMs = _clock().toUtc().millisecondsSinceEpoch;
    final changed = await transaction.update(
      localLifecycleEventOutboxTableName,
      {
        'state': 'COMPLETED',
        'completed_at_ms': completedAtMs,
        'lease_token': null,
        'lease_expires_at_ms': null,
        'last_error_code': null,
      },
      where: "logical_event_id = ? AND trigger_id = ? AND state = 'LEASED' "
          'AND lease_token = ? AND lease_expires_at_ms > ?',
      whereArgs: [
        delivery.key.logicalEventId,
        delivery.key.triggerId,
        token,
        completedAtMs,
      ],
    );
    return changed == 1;
  }

  /// Schedules a bounded retry or marks the exhausted item DEAD. Only a worker
  /// holding the current lease token may change delivery state.
  Future<bool> retry(
    Transaction transaction,
    LocalLifecycleOutboxDelivery delivery, {
    required String failureCode,
    Duration delay = const Duration(seconds: 1),
  }) async {
    _transactions.ensureOpen();
    if (!_outboxFailureCode.hasMatch(failureCode) ||
        delay < Duration.zero ||
        delay > maxLocalLifecycleOutboxRetryDelay) {
      throw ArgumentError('Outbox retry metadata is invalid.');
    }
    final token = delivery.leaseToken;
    if (delivery.state != LocalLifecycleOutboxState.leased || token == null) {
      return false;
    }
    final exhausted = delivery.attempt >= maxLocalLifecycleOutboxAttempts;
    final nowMs = _clock().toUtc().millisecondsSinceEpoch;
    final changed = await transaction.update(
      localLifecycleEventOutboxTableName,
      {
        'state': exhausted ? 'DEAD' : 'PENDING',
        'available_at_ms': nowMs + delay.inMilliseconds,
        'lease_token': null,
        'lease_expires_at_ms': null,
        'last_error_code': failureCode,
      },
      where: "logical_event_id = ? AND trigger_id = ? AND state = 'LEASED' "
          'AND lease_token = ? AND lease_expires_at_ms > ?',
      whereArgs: [
        delivery.key.logicalEventId,
        delivery.key.triggerId,
        token,
        nowMs,
      ],
    );
    return changed == 1;
  }

  /// Marks only the exact current lease DEAD. The token, attempt, and lease
  /// expiry must still match; stale or expired workers receive `false` and
  /// cannot terminally acknowledge work reclaimed by another dispatcher.
  Future<bool> markDead(
    Transaction transaction,
    LocalLifecycleOutboxDelivery delivery, {
    required String failureCode,
  }) async {
    _transactions.ensureOpen();
    if (!_outboxFailureCode.hasMatch(failureCode)) {
      throw const ContractError(
        'INVALID_LOCAL_LIFECYCLE_OUTBOX_FAILURE',
        'Outbox failure code must be a bounded uppercase identifier.',
      );
    }
    final token = delivery.leaseToken;
    final expiresAt = delivery.leaseExpiresAtUtc;
    if (delivery.state != LocalLifecycleOutboxState.leased ||
        token == null ||
        expiresAt == null) {
      return false;
    }
    final nowMs = _clock().toUtc().millisecondsSinceEpoch;
    final changed = await transaction.update(
      localLifecycleEventOutboxTableName,
      {
        'state': 'DEAD',
        'lease_token': null,
        'lease_expires_at_ms': null,
        'last_error_code': failureCode,
      },
      where: "logical_event_id = ? AND trigger_id = ? AND state = 'LEASED' "
          'AND lease_token = ? AND attempts = ? AND lease_expires_at_ms = ? '
          'AND lease_expires_at_ms > ?',
      whereArgs: [
        delivery.key.logicalEventId,
        delivery.key.triggerId,
        token,
        delivery.attempt,
        expiresAt.toUtc().millisecondsSinceEpoch,
        nowMs,
      ],
    );
    return changed == 1;
  }

  LocalLifecycleOutboxDelivery _deliveryFromRow(Map<String, Object?> row) {
    final payloadJson = row['payload_json']! as String;
    if (utf8.encode(payloadJson).length > maxLocalLifecycleOutboxPayloadBytes) {
      throw const ContractError(
        'INVALID_LOCAL_LIFECYCLE_OUTBOX_ROW',
        'Stored lifecycle outbox metadata exceeds its storage bound.',
      );
    }
    final payloadSource = jsonDecode(payloadJson);
    final payload = requireMap(payloadSource, 'outboxPayload');
    if (payload.length != 2 ||
        !payload.containsKey('event') ||
        !payload.containsKey('chain')) {
      throw const ContractError(
        'INVALID_LOCAL_LIFECYCLE_OUTBOX_ROW',
        'Stored lifecycle outbox metadata is invalid.',
      );
    }
    final eventJson = requireMap(payload['event'], 'event');
    final event = LocalLifecycleEventEnvelope.fromJson(eventJson);
    final chain = LocalLifecycleEventChain.fromJson(payload['chain']);
    final key = LocalLifecycleEventDeliveryKey.forTrigger(
      event: event,
      triggerId: row['trigger_id']! as String,
    );
    final workspaceId = row['workspace_id']! as String;
    if (workspaceId.isEmpty ||
        workspaceId.length > 128 ||
        key.logicalEventId != row['logical_event_id'] ||
        event.actorUserId != row['actor_user_id']) {
      throw const ContractError(
        'INVALID_LOCAL_LIFECYCLE_OUTBOX_ROW',
        'Stored lifecycle outbox identity is inconsistent.',
      );
    }
    final state = switch (row['state']) {
      'PENDING' => LocalLifecycleOutboxState.pending,
      'LEASED' => LocalLifecycleOutboxState.leased,
      'COMPLETED' => LocalLifecycleOutboxState.completed,
      'DEAD' => LocalLifecycleOutboxState.dead,
      _ => throw const ContractError(
        'INVALID_LOCAL_LIFECYCLE_OUTBOX_ROW',
        'Stored lifecycle outbox state is invalid.',
      ),
    };
    final leaseExpiry = row['lease_expires_at_ms'] as int?;
    return LocalLifecycleOutboxDelivery(
      key: key,
      workspaceId: workspaceId,
      event: event,
      chain: chain,
      state: state,
      attempt: row['attempts']! as int,
      availableAtUtc: DateTime.fromMillisecondsSinceEpoch(
        row['available_at_ms']! as int,
        isUtc: true,
      ),
      leaseToken: row['lease_token'] as String?,
      leaseExpiresAtUtc: leaseExpiry == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(leaseExpiry, isUtc: true),
    );
  }
}
