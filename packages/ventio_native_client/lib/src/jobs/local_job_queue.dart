import 'dart:convert';

import 'package:sqflite_common/sqlite_api.dart';
import 'package:ventio_core/ventio_core.dart';

import '../local_data/local_store_contracts.dart';

const localDurableJobsTableName = 'local_durable_jobs';
const localJobMaximumPayloadBytes = 64 * 1024;
const localJobMaximumAttempts = 8;
const localJobMaximumPendingPerActor = 10000;
const localJobMaximumLease = Duration(minutes: 5);

enum LocalJobStatus { pending, leased, completed, failed, cancelled }

enum LocalJobRunResult { idle, completed, retryScheduled, failed, leaseLost }

final class LocalJobActor {
  const LocalJobActor({required this.workspaceId, required this.userId});

  final String workspaceId;
  final String userId;
}

abstract interface class LocalJobAuthorizationPort {
  /// Resolves the currently authenticated job actor and checks permission
  /// within the queue transaction. Caller supplied identities are never used.
  Future<LocalJobActor> requireQueuePermissionWithin(Transaction transaction);

  /// Rechecks current identity, role and job-type permission immediately
  /// before running the handler inside its effect transaction.
  Future<void> reauthorizeWithin(
    Transaction transaction,
    LocalDurableJob job,
  );
}

abstract interface class LocalJobHandler {
  /// Must apply only local transactional effects through [transaction]. The
  /// queue completion shares this transaction, so a crash cannot commit an
  /// effect without its durable acknowledgement.
  Future<void> executeWithin(
    Transaction transaction,
    LocalDurableJob job, {
    required String idempotencyKey,
  });
}

final class LocalDurableJob {
  const LocalDurableJob({
    required this.id,
    required this.workspaceId,
    required this.jobType,
    required this.payload,
    required this.idempotencyKey,
    required this.executionUserId,
    required this.status,
    required this.attempts,
    required this.maxAttempts,
    required this.createdAtUtc,
    required this.availableAtUtc,
    required this.leaseOwner,
    required this.leaseToken,
    required this.leaseExpiresAtUtc,
    required this.lastErrorCode,
  });

  final String id;
  final String workspaceId;
  final String jobType;
  final Map<String, Object?> payload;
  final String idempotencyKey;
  final String executionUserId;
  final LocalJobStatus status;
  final int attempts;
  final int maxAttempts;
  final DateTime createdAtUtc;
  final DateTime availableAtUtc;
  final String? leaseOwner;
  final String? leaseToken;
  final DateTime? leaseExpiresAtUtc;
  final String? lastErrorCode;

  factory LocalDurableJob.fromRow(Map<String, Object?> row) {
    try {
      final decodedPayload = jsonDecode(row['payload_json']! as String);
      final status = LocalJobStatus.values.firstWhere(
        (value) => value.name.toUpperCase() == row['status'],
      );
      if (decodedPayload is! Map ||
          decodedPayload.keys.any((key) => key is! String)) {
        throw const FormatException();
      }
      return LocalDurableJob(
        id: row['job_id']! as String,
        workspaceId: row['workspace_id']! as String,
        jobType: row['job_type']! as String,
        payload: Map<String, Object?>.unmodifiable(
          Map<String, Object?>.from(decodedPayload),
        ),
        idempotencyKey: row['idempotency_key']! as String,
        executionUserId: row['execution_user_id']! as String,
        status: status,
        attempts: row['attempts']! as int,
        maxAttempts: row['max_attempts']! as int,
        createdAtUtc: DateTime.parse(row['created_at_utc']! as String),
        availableAtUtc: DateTime.parse(row['available_at_utc']! as String),
        leaseOwner: row['lease_owner'] as String?,
        leaseToken: row['lease_token'] as String?,
        leaseExpiresAtUtc: row['lease_expires_at_utc'] is String
            ? DateTime.parse(row['lease_expires_at_utc']! as String)
            : null,
        lastErrorCode: row['last_error_code'] as String?,
      );
    } on Object {
      throw const LocalJobQueueException(
        'JOB_RECORD_INVALID',
        'The saved local job is unavailable.',
      );
    }
  }
}

final class LocalJobQueueException implements Exception {
  const LocalJobQueueException(this.code, this.message);

  final String code;
  final String message;

  @override
  String toString() => '$code: $message';
}

/// Local durable work queue. It has no timer or startup hook; callers must
/// explicitly ask the open store to run a bounded number of jobs.
final class LocalJobQueue {
  LocalJobQueue({
    required LocalStoreTransactionBoundary transactions,
    required LocalJobAuthorizationPort authorization,
    required Map<String, LocalJobHandler> handlers,
    required String Function() newId,
    DateTime Function()? clock,
    this.leaseDuration = const Duration(minutes: 2),
  }) : _transactions = transactions,
       _authorization = authorization,
       _handlers = Map.unmodifiable(handlers),
       _newId = newId,
       _clock = clock ?? DateTime.now {
    if (leaseDuration <= Duration.zero ||
        leaseDuration > localJobMaximumLease) {
      throw ArgumentError.value(leaseDuration, 'leaseDuration');
    }
    if (_handlers.keys.any((type) => !_validJobType(type))) {
      throw ArgumentError.value(handlers.keys, 'handlers');
    }
  }

  final LocalStoreTransactionBoundary _transactions;
  final LocalJobAuthorizationPort _authorization;
  final Map<String, LocalJobHandler> _handlers;
  final String Function() _newId;
  final DateTime Function() _clock;
  final Duration leaseDuration;
  bool _running = false;

  static Future<void> createTable(DatabaseExecutor database) async {
    await database.execute('''
      CREATE TABLE IF NOT EXISTS $localDurableJobsTableName (
        job_id TEXT PRIMARY KEY NOT NULL,
        workspace_id TEXT NOT NULL,
        job_type TEXT NOT NULL,
        payload_json TEXT NOT NULL CHECK (length(payload_json) <= $localJobMaximumPayloadBytes),
        idempotency_key TEXT NOT NULL,
        execution_user_id TEXT NOT NULL,
        status TEXT NOT NULL CHECK (status IN ('PENDING', 'LEASED', 'COMPLETED', 'FAILED', 'CANCELLED')),
        attempts INTEGER NOT NULL DEFAULT 0 CHECK (attempts >= 0 AND attempts <= $localJobMaximumAttempts),
        max_attempts INTEGER NOT NULL CHECK (max_attempts >= 1 AND max_attempts <= $localJobMaximumAttempts),
        created_at_utc TEXT NOT NULL,
        available_at_utc TEXT NOT NULL,
        lease_owner TEXT,
        lease_token TEXT,
        lease_expires_at_utc TEXT,
        completed_at_utc TEXT,
        last_error_code TEXT,
        UNIQUE (workspace_id, job_type, idempotency_key),
        CHECK ((status = 'LEASED' AND lease_owner IS NOT NULL AND lease_token IS NOT NULL AND lease_expires_at_utc IS NOT NULL)
          OR (status != 'LEASED' AND lease_owner IS NULL AND lease_token IS NULL AND lease_expires_at_utc IS NULL))
      )
    ''');
    await database.execute('''
      CREATE INDEX IF NOT EXISTS local_durable_jobs_claim_idx
      ON $localDurableJobsTableName(workspace_id, status, available_at_utc, created_at_utc)
    ''');
    await database.execute('''
      CREATE INDEX IF NOT EXISTS local_durable_jobs_actor_idx
      ON $localDurableJobsTableName(workspace_id, execution_user_id, status)
    ''');
  }

  Future<LocalDurableJob> enqueue({
    required String jobType,
    required Map<String, Object?> payload,
    required String idempotencyKey,
    int maxAttempts = 3,
  }) {
    _transactions.ensureOpen();
    final payloadJson = _validateEnqueueRequest(
      jobType: jobType,
      payload: payload,
      idempotencyKey: idempotencyKey,
      maxAttempts: maxAttempts,
    );
    return _transactions.runRetryingWrite((transaction) => _enqueueWithinPrepared(
      transaction,
      jobType: jobType,
      payload: payload,
      payloadJson: payloadJson,
      idempotencyKey: idempotencyKey,
      maxAttempts: maxAttempts,
    ));
  }

  /// Enqueues using a transaction already owned by the caller. This method
  /// never begins, commits, retries, or nests a transaction; callers that
  /// need atomic effects must invoke it from their own write transaction.
  Future<LocalDurableJob> enqueueWithin(
    Transaction transaction, {
    required String jobType,
    required Map<String, Object?> payload,
    required String idempotencyKey,
    int maxAttempts = 3,
  }) async {
    _transactions.ensureOpen();
    final payloadJson = _validateEnqueueRequest(
      jobType: jobType,
      payload: payload,
      idempotencyKey: idempotencyKey,
      maxAttempts: maxAttempts,
    );
    return _enqueueWithinPrepared(
      transaction,
      jobType: jobType,
      payload: payload,
      payloadJson: payloadJson,
      idempotencyKey: idempotencyKey,
      maxAttempts: maxAttempts,
    );
  }

  String _validateEnqueueRequest({
    required String jobType,
    required Map<String, Object?> payload,
    required String idempotencyKey,
    required int maxAttempts,
  }) {
    final handler = _handlers[jobType];
    if (handler == null ||
        !_validIdempotencyKey(idempotencyKey) ||
        maxAttempts < 1 ||
        maxAttempts > localJobMaximumAttempts) {
      throw const LocalJobQueueException(
        'JOB_REQUEST_INVALID',
        'The local job request is invalid.',
      );
    }
    final payloadJson = canonicalJson(payload);
    if (utf8.encode(payloadJson).length > localJobMaximumPayloadBytes) {
      throw const LocalJobQueueException(
        'JOB_PAYLOAD_TOO_LARGE',
        'The local job payload exceeds its storage bound.',
      );
    }
    return payloadJson;
  }

  Future<LocalDurableJob> _enqueueWithinPrepared(
    Transaction transaction, {
    required String jobType,
    required Map<String, Object?> payload,
    required String payloadJson,
    required String idempotencyKey,
    required int maxAttempts,
  }) async {
    final actor = await _authorization.requireQueuePermissionWithin(transaction);
    _requireActor(actor);
    final now = _clock().toUtc();
    final existingRows = await transaction.query(
        localDurableJobsTableName,
        where: 'workspace_id = ? AND job_type = ? AND idempotency_key = ?',
        whereArgs: [actor.workspaceId, jobType, idempotencyKey],
        limit: 1,
      );
    if (existingRows.isNotEmpty) {
      final existing = LocalDurableJob.fromRow(existingRows.single);
      if (existing.executionUserId != actor.userId ||
          existing.maxAttempts != maxAttempts ||
          canonicalJson(existing.payload) != payloadJson) {
        throw const LocalJobQueueException(
          'JOB_IDEMPOTENCY_CONFLICT',
          'This local job key is already bound to different work.',
        );
      }
      return existing;
    }
    final activeRows = await transaction.query(
        localDurableJobsTableName,
        columns: const ['job_id'],
        where: '''workspace_id = ? AND execution_user_id = ?
          AND status IN ('PENDING', 'LEASED')''',
        whereArgs: [actor.workspaceId, actor.userId],
        limit: localJobMaximumPendingPerActor,
      );
    if (activeRows.length >= localJobMaximumPendingPerActor) {
      throw const LocalJobQueueException(
        'JOB_QUEUE_FULL',
        'The local job queue has reached its storage bound.',
      );
    }
    final id = _newId();
    if (!_validOpaqueId(id)) {
      throw const LocalJobQueueException(
        'JOB_ID_GENERATION_FAILED',
        'A local job could not be created.',
      );
    }
    await transaction.insert(localDurableJobsTableName, {
        'job_id': id,
        'workspace_id': actor.workspaceId,
        'job_type': jobType,
        'payload_json': payloadJson,
        'idempotency_key': idempotencyKey,
        'execution_user_id': actor.userId,
        'status': 'PENDING',
        'attempts': 0,
        'max_attempts': maxAttempts,
        'created_at_utc': now.toIso8601String(),
        'available_at_utc': now.toIso8601String(),
      });
    final row = await transaction.query(
        localDurableJobsTableName,
        where: 'job_id = ?',
        whereArgs: [id],
        limit: 1,
      );
    if (row.length != 1) {
      throw const LocalJobQueueException(
        'JOB_CREATE_FAILED',
        'A local job could not be created.',
      );
    }
    return LocalDurableJob.fromRow(row.single);
  }

  Future<LocalJobRunResult> runNext({
    required String workerId,
    bool Function()? isSessionCurrent,
  }) async {
    void requireCurrentSession() {
      if (isSessionCurrent != null && !isSessionCurrent()) {
        throw const LocalJobAuthorizationDenied();
      }
    }
    requireCurrentSession();
    _transactions.ensureOpen();
    if (!_validOpaqueId(workerId)) {
      throw ArgumentError.value(workerId, 'workerId');
    }
    if (_running) return LocalJobRunResult.idle;
    _running = true;
    try {
      final job = await _transactions.runRetryingWrite((transaction) async {
        requireCurrentSession();
        final actor = await _authorization.requireQueuePermissionWithin(transaction);
        requireCurrentSession();
        _requireActor(actor);
        final now = _clock().toUtc();
        final nowIso = now.toIso8601String();
        await transaction.rawUpdate(
          '''UPDATE $localDurableJobsTableName
             SET status = CASE WHEN attempts >= max_attempts THEN 'FAILED' ELSE 'PENDING' END,
                 available_at_utc = ?, lease_owner = NULL, lease_token = NULL,
                 lease_expires_at_utc = NULL, last_error_code = 'LEASE_EXPIRED'
             WHERE workspace_id = ? AND status = 'LEASED'
               AND lease_expires_at_utc <= ?''',
          [nowIso, actor.workspaceId, nowIso],
        );
        final rows = await transaction.query(
          localDurableJobsTableName,
          where: 'workspace_id = ? AND execution_user_id = ? AND status = ? AND available_at_utc <= ?',
          whereArgs: [actor.workspaceId, actor.userId, 'PENDING', nowIso],
          orderBy: 'available_at_utc, created_at_utc, job_id',
          limit: 1,
        );
        if (rows.isEmpty) return null;
        final stored = LocalDurableJob.fromRow(rows.single);
        final token = _newId();
        if (!_validOpaqueId(token)) {
          throw const LocalJobQueueException(
            'JOB_LEASE_FAILED',
            'Local work could not be leased.',
          );
        }
        final leaseExpires = now.add(leaseDuration);
        final updated = await transaction.update(
          localDurableJobsTableName,
          {
            'status': 'LEASED',
            'attempts': stored.attempts + 1,
            'lease_owner': workerId,
            'lease_token': token,
            'lease_expires_at_utc': leaseExpires.toIso8601String(),
          },
          where: 'job_id = ? AND status = ? AND attempts = ?',
          whereArgs: [stored.id, 'PENDING', stored.attempts],
        );
        if (updated != 1) return null;
        requireCurrentSession();
        return LocalDurableJob(
          id: stored.id,
          workspaceId: stored.workspaceId,
          jobType: stored.jobType,
          payload: stored.payload,
          idempotencyKey: stored.idempotencyKey,
          executionUserId: stored.executionUserId,
          status: LocalJobStatus.leased,
          attempts: stored.attempts + 1,
          maxAttempts: stored.maxAttempts,
          createdAtUtc: stored.createdAtUtc,
          availableAtUtc: stored.availableAtUtc,
          leaseOwner: workerId,
          leaseToken: token,
          leaseExpiresAtUtc: leaseExpires,
          lastErrorCode: stored.lastErrorCode,
        );
      });
      if (job == null) return LocalJobRunResult.idle;
      final handler = _handlers[job.jobType];
      if (handler == null) {
        return _recordFailure(job, 'JOB_HANDLER_UNAVAILABLE', retryable: false);
      }
      try {
        await _transactions.runRetryingWrite((transaction) async {
          requireCurrentSession();
          await _requireLiveLease(transaction, job);
          await _authorization.reauthorizeWithin(transaction, job);
          requireCurrentSession();
          await handler.executeWithin(
            transaction,
            job,
            idempotencyKey: job.idempotencyKey,
          );
          requireCurrentSession();
          final completedAt = _clock().toUtc().toIso8601String();
          final updated = await transaction.update(
            localDurableJobsTableName,
            {
              'status': 'COMPLETED',
              'completed_at_utc': completedAt,
              'lease_owner': null,
              'lease_token': null,
              'lease_expires_at_utc': null,
              'last_error_code': null,
            },
            where: 'job_id = ? AND status = ? AND lease_token = ?',
            whereArgs: [job.id, 'LEASED', job.leaseToken],
          );
          if (updated != 1) throw const _LocalJobLeaseLost();
          requireCurrentSession();
        });
        return LocalJobRunResult.completed;
      } on _LocalJobLeaseLost {
        return LocalJobRunResult.leaseLost;
      } on LocalJobAuthorizationDenied {
        return _recordFailure(job, 'JOB_PERMISSION_REVOKED', retryable: false);
      } on LocalJobHandlerFailure catch (failure) {
        return _recordFailure(job, failure.code, retryable: failure.retryable);
      } on Object {
        return _recordFailure(job, 'JOB_EXECUTION_FAILED', retryable: true);
      }
    } finally {
      _running = false;
    }
  }

  Future<bool> cancel(String jobId) {
    _transactions.ensureOpen();
    if (!_validOpaqueId(jobId)) return Future.value(false);
    return _transactions.runRetryingWrite((transaction) async {
      final actor = await _authorization.requireQueuePermissionWithin(transaction);
      _requireActor(actor);
      final updated = await transaction.update(
        localDurableJobsTableName,
        {
          'status': 'CANCELLED',
          'lease_owner': null,
          'lease_token': null,
          'lease_expires_at_utc': null,
        },
        where: '''job_id = ? AND workspace_id = ? AND execution_user_id = ?
          AND status IN ('PENDING', 'LEASED')''',
        whereArgs: [jobId, actor.workspaceId, actor.userId],
      );
      return updated == 1;
    });
  }

  Future<List<LocalDurableJob>> list({int limit = 100}) {
    _transactions.ensureOpen();
    if (limit < 1 || limit > 500) {
      throw ArgumentError.value(limit, 'limit');
    }
    return _transactions.runReadTransaction((transaction) async {
      final actor = await _authorization.requireQueuePermissionWithin(transaction);
      _requireActor(actor);
      final rows = await transaction.query(
        localDurableJobsTableName,
        where: 'workspace_id = ? AND execution_user_id = ?',
        whereArgs: [actor.workspaceId, actor.userId],
        orderBy: 'created_at_utc DESC, job_id',
        limit: limit,
      );
      return List.unmodifiable(rows.map(LocalDurableJob.fromRow));
    });
  }

  Future<LocalJobRunResult> _recordFailure(
    LocalDurableJob job,
    String errorCode, {
    required bool retryable,
  }) async {
    var result = LocalJobRunResult.leaseLost;
    await _transactions.runRetryingWrite((transaction) async {
      final now = _clock().toUtc();
      final exhausted = !retryable || job.attempts >= job.maxAttempts;
      final delaySeconds = _retryDelaySeconds(job.attempts);
      final status = exhausted ? 'FAILED' : 'PENDING';
      final updated = await transaction.update(
        localDurableJobsTableName,
        {
          'status': status,
          'available_at_utc': now.add(Duration(seconds: delaySeconds)).toIso8601String(),
          'lease_owner': null,
          'lease_token': null,
          'lease_expires_at_utc': null,
          'last_error_code': _safeErrorCode(errorCode),
        },
        where: 'job_id = ? AND status = ? AND lease_token = ?',
        whereArgs: [job.id, 'LEASED', job.leaseToken],
      );
      if (updated == 1) {
        result = exhausted
            ? LocalJobRunResult.failed
            : LocalJobRunResult.retryScheduled;
      }
    });
    return result;
  }

  Future<void> _requireLiveLease(
    Transaction transaction,
    LocalDurableJob job,
  ) async {
    final rows = await transaction.query(
      localDurableJobsTableName,
      columns: const ['lease_expires_at_utc'],
      where: 'job_id = ? AND status = ? AND lease_token = ?',
      whereArgs: [job.id, 'LEASED', job.leaseToken],
      limit: 1,
    );
    final value = rows.isEmpty ? null : rows.single['lease_expires_at_utc'];
    final expiry = value is String ? DateTime.tryParse(value) : null;
    if (expiry == null || !expiry.isAfter(_clock().toUtc())) {
      throw const _LocalJobLeaseLost();
    }
  }

  static int _retryDelaySeconds(int attempt) {
    var delay = 5;
    for (var index = 1; index < attempt && delay < 300; index++) {
      delay *= 2;
    }
    return delay > 300 ? 300 : delay;
  }

  static bool _validJobType(String value) =>
      RegExp(r'^[a-z][a-z0-9_.]{0,63}$').hasMatch(value);

  static bool _validOpaqueId(String value) =>
      value.isNotEmpty && utf8.encode(value).length <= 128 && !value.contains('\u0000');

  static bool _validIdempotencyKey(String value) =>
      value.isNotEmpty && utf8.encode(value).length <= 256 && !value.contains('\u0000');

  static String _safeErrorCode(String value) =>
      RegExp(r'^[A-Z][A-Z0-9_]{0,63}$').hasMatch(value)
      ? value
      : 'JOB_EXECUTION_FAILED';

  static void _requireActor(LocalJobActor actor) {
    if (actor.workspaceId.trim().isEmpty || actor.userId.trim().isEmpty) {
      throw const LocalJobQueueException(
        'JOB_IDENTITY_UNAVAILABLE',
        'Local job access is unavailable for this session.',
      );
    }
  }
}

final class LocalJobHandlerFailure implements Exception {
  const LocalJobHandlerFailure(this.code, {this.retryable = false});

  final String code;
  final bool retryable;
}

final class LocalJobAuthorizationDenied implements Exception {
  const LocalJobAuthorizationDenied();
}

final class _LocalJobLeaseLost implements Exception {
  const _LocalJobLeaseLost();
}
