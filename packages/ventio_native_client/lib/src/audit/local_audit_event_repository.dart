import 'package:sqflite_common/sqlite_api.dart';

import '../local_data/local_store_contracts.dart';

enum LocalAuditOutcome { success, denied }

/// Fixed, redacted view of one local S046 audit event.
class LocalAuditEvent {
  const LocalAuditEvent({
    required this.sequence,
    required this.eventId,
    required this.occurredAtUtc,
    required this.actorUserId,
    required this.action,
    required this.targetKind,
    required this.targetId,
    required this.outcome,
    required this.reasonCode,
    required this.correlationId,
  });

  final int sequence;
  final String eventId;
  final DateTime occurredAtUtc;
  final String? actorUserId;
  final String action;
  final String targetKind;
  final String? targetId;
  final LocalAuditOutcome outcome;
  final String? reasonCode;
  final String correlationId;
}

/// Internal append/read capability for the local audit table. Successful
/// appends receive the caller's existing transaction; denied events use a
/// separate transaction after the protected operation has been rejected.
abstract interface class LocalAuditEventPort {
  Future<void> appendSuccess(
    DatabaseExecutor transaction, {
    required String action,
    required String targetKind,
    String? targetId,
    required String correlationId,
  });

  Future<void> recordDenied({
    required String action,
    required String targetKind,
    String? targetId,
    required String reasonCode,
    required String correlationId,
  });

  Future<List<LocalAuditEvent>> readRecent({
    int limit = 100,
    int? beforeSequence,
  });
}

String? localAuditDenialReason(Object failure) {
  if (failure is! ExtensionStoreException) return null;
  return switch (failure.code) {
    'LOCAL_AUTH_REQUIRED' => 'local_identity_required',
    'LOCAL_OWNER_REQUIRED' => 'local_owner_required',
    'LOCAL_PERMISSION_DENIED' => 'local_permission_denied',
    'LOCAL_RECORD_PERMISSION_DENIED' ||
    'LOCAL_FIELD_PERMISSION_DENIED' => 'local_policy_unavailable',
    _ => null,
  };
}

Future<void> recordLocalAuditDenialBestEffort(
  LocalAuditEventPort? auditEvents, {
  required String targetKind,
  String? targetId,
  required String reasonCode,
  required String correlationId,
}) async {
  if (auditEvents == null) return;
  try {
    await auditEvents.recordDenied(
      action: 'authorization.denied',
      targetKind: targetKind,
      targetId: targetId,
      reasonCode: reasonCode,
      correlationId: correlationId,
    );
  } on Object {
    // Persistence failures must never replace the original denial.
  }
}

const localAuditEventsTableName = 'local_audit_events';

const _localAuditActions = <String>{
  'record.create',
  'record.update',
  'record.delete',
  'record.share.grant',
  'record.share.revoke',
  'record.share.expire',
  'user.create',
  'user.enable',
  'user.disable',
  'role.create',
  'role.update',
  'role.delete',
  'role.assign',
  'role.revoke',
  'permission.grant',
  'permission.deny',
  'permission.remove',
  'package.install',
  'package.update',
  'package.activate',
  'package.disable',
  'package.remove',
  'authorization.denied',
  'password_policy.update',
};

const _localAuditTargetKinds = <String>{
  'record',
  'user',
  'role',
  'role_assignment',
  'permission',
  'package',
  'workspace',
};

const _localAuditReasonCodes = <String>{
  'local_permission_denied',
  'local_identity_required',
  'local_owner_required',
  'local_policy_unavailable',
};

final _opaqueLocalIdPattern = RegExp(
  r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
);

/// Persists only the frozen S046 typed event columns in the workspace DB.
/// Successful events share the protected mutation transaction; denied events
/// are recorded separately and never replace the original denial.
class LocalAuditEventRepository implements LocalAuditEventPort {
  const LocalAuditEventRepository({
    required this.transactions,
    required this.identity,
    required this.clock,
    required this.newId,
  });

  final LocalStoreTransactionBoundary transactions;
  final LocalAuditIdentityPort identity;
  final DateTime Function() clock;
  final String Function() newId;

  static final Expando<LocalAuditEventRepository> _byStore =
      Expando<LocalAuditEventRepository>('local-audit-event-repository');

  static void registerForStore(Object store, LocalAuditEventRepository value) {
    _byStore[store] = value;
  }

  static LocalAuditEventRepository forStore(Object store) {
    final value = _byStore[store];
    if (value == null) {
      throw StateError('No local audit repository is composed for this store.');
    }
    return value;
  }

  static Future<void> createTable(DatabaseExecutor executor) async {
    // Called within the store's schema transaction. Preserve the complete
    // existing audit log and AUTOINCREMENT high water during CHECK migration.
    final existing = await executor.rawQuery(
      "SELECT sql FROM sqlite_master WHERE type = 'table' AND name = ?",
      [localAuditEventsTableName],
    );
    final sql = existing.isEmpty ? null : existing.single['sql'] as String?;
    const legacyTable = 'local_audit_events_pre_share_actions';
    final migrate =
        sql != null &&
        (!sql.contains("'record.share.expire'") ||
            !sql.contains("'password_policy.update'"));
    int? previousSequence;
    if (migrate) {
      final sequences = await executor.query(
        'sqlite_sequence',
        columns: const ['seq'],
        where: 'name = ?',
        whereArgs: [localAuditEventsTableName],
        limit: 1,
      );
      previousSequence = sequences.isEmpty
          ? null
          : sequences.single['seq'] as int?;
      await executor.execute(
        'ALTER TABLE $localAuditEventsTableName RENAME TO $legacyTable',
      );
    }
    await executor.execute('''
      CREATE TABLE IF NOT EXISTS $localAuditEventsTableName (
        sequence INTEGER PRIMARY KEY AUTOINCREMENT,
        event_id TEXT NOT NULL UNIQUE,
        occurred_at_utc TEXT NOT NULL,
        actor_user_id TEXT,
        action TEXT NOT NULL CHECK (action IN (
          'record.create', 'record.update', 'record.delete',
          'record.share.grant', 'record.share.revoke', 'record.share.expire',
          'user.create', 'user.enable', 'user.disable',
          'role.create', 'role.update', 'role.delete', 'role.assign',
          'role.revoke', 'permission.grant', 'permission.deny',
          'permission.remove', 'package.install', 'package.update',
          'package.activate', 'package.disable', 'package.remove',
          'authorization.denied', 'password_policy.update'
        )),
        target_kind TEXT NOT NULL CHECK (target_kind IN (
          'record', 'user', 'role', 'role_assignment', 'permission',
          'package', 'workspace'
        )),
        target_id TEXT,
        outcome TEXT NOT NULL CHECK (outcome IN ('success', 'denied')),
        reason_code TEXT CHECK (reason_code IS NULL OR reason_code IN (
          'local_permission_denied', 'local_identity_required',
          'local_owner_required', 'local_policy_unavailable'
        )),
        correlation_id TEXT NOT NULL,
        CHECK ((outcome = 'success' AND reason_code IS NULL) OR
          (outcome = 'denied' AND reason_code IS NOT NULL))
      )
    ''');
    if (migrate) {
      const columns =
          'sequence, event_id, occurred_at_utc, actor_user_id, '
          'action, target_kind, target_id, outcome, reason_code, correlation_id';
      await executor.execute(
        'INSERT INTO $localAuditEventsTableName ($columns) '
        'SELECT $columns FROM $legacyTable ORDER BY sequence',
      );
      await executor.execute('DROP TABLE $legacyTable');
      if (previousSequence != null) {
        final sequences = await executor.query(
          'sqlite_sequence',
          columns: const ['seq'],
          where: 'name = ?',
          whereArgs: [localAuditEventsTableName],
          limit: 1,
        );
        if (sequences.isEmpty) {
          await executor.insert('sqlite_sequence', {
            'name': localAuditEventsTableName,
            'seq': previousSequence,
          });
        } else if ((sequences.single['seq'] as int) < previousSequence) {
          await executor.update(
            'sqlite_sequence',
            {'seq': previousSequence},
            where: 'name = ?',
            whereArgs: [localAuditEventsTableName],
          );
        }
      }
    }
    await executor.execute('''
      CREATE INDEX IF NOT EXISTS local_audit_events_occurred_at
      ON $localAuditEventsTableName(occurred_at_utc)
    ''');
  }

  @override
  Future<void> appendSuccess(
    DatabaseExecutor transaction, {
    required String action,
    required String targetKind,
    String? targetId,
    required String correlationId,
  }) async {
    _validateValues(
      action: action,
      targetKind: targetKind,
      correlationId: correlationId,
    );
    if (action == 'authorization.denied') {
      throw ArgumentError('Denied events use recordDenied.');
    }
    await _insert(
      transaction,
      action: action,
      targetKind: targetKind,
      targetId: targetId,
      outcome: LocalAuditOutcome.success,
      reasonCode: null,
      correlationId: correlationId,
    );
    await _prune(transaction);
  }

  @override
  Future<void> recordDenied({
    required String action,
    required String targetKind,
    String? targetId,
    required String reasonCode,
    required String correlationId,
  }) async {
    _validateValues(
      action: action,
      targetKind: targetKind,
      correlationId: correlationId,
    );
    if (action != 'authorization.denied' ||
        !_localAuditReasonCodes.contains(reasonCode)) {
      throw ArgumentError('Invalid local audit denial event.');
    }
    try {
      await transactions.runRetryingWrite((transaction) async {
        await _insert(
          transaction,
          action: action,
          targetKind: targetKind,
          targetId: targetId,
          outcome: LocalAuditOutcome.denied,
          reasonCode: reasonCode,
          correlationId: correlationId,
        );
        await _prune(transaction);
      });
    } on Object {
      // A denial event is best effort; never replace or weaken the denial it
      // describes. The caller rethrows its original authorization failure.
    }
  }

  @override
  Future<List<LocalAuditEvent>> readRecent({
    int limit = 100,
    int? beforeSequence,
  }) async {
    transactions.ensureOpen();
    await identity.requireLocalOwnerAuthority();
    if (beforeSequence != null && beforeSequence < 1) {
      throw ArgumentError('Invalid local audit page.');
    }
    final boundedLimit = limit < 1 ? 1 : (limit > 10000 ? 10000 : limit);
    final rows = await transactions.withDatabaseExecutor((executor) async {
      final where = beforeSequence == null ? null : 'sequence < ?';
      return executor.query(
        localAuditEventsTableName,
        where: where,
        whereArgs: beforeSequence == null ? null : [beforeSequence],
        orderBy: 'sequence DESC',
        limit: boundedLimit,
      );
    });
    return List.unmodifiable(rows.map(_decode));
  }

  Future<void> _insert(
    DatabaseExecutor transaction, {
    required String action,
    required String targetKind,
    required String? targetId,
    required LocalAuditOutcome outcome,
    required String? reasonCode,
    required String correlationId,
  }) async {
    await transaction.insert(localAuditEventsTableName, {
      'event_id': newId(),
      'occurred_at_utc': clock().toUtc().toIso8601String(),
      'actor_user_id': _opaqueTargetId(identity.localAuditActorUserId),
      'action': action,
      'target_kind': targetKind,
      'target_id': _opaqueTargetId(targetId),
      'outcome': outcome.name,
      'reason_code': reasonCode,
      'correlation_id': correlationId,
    });
  }

  Future<void> _prune(DatabaseExecutor transaction) async {
    final cutoff = clock()
        .toUtc()
        .subtract(const Duration(days: 365))
        .toIso8601String();
    await transaction.delete(
      localAuditEventsTableName,
      where: 'occurred_at_utc < ?',
      whereArgs: [cutoff],
    );
    await transaction.execute('''
      DELETE FROM $localAuditEventsTableName
      WHERE sequence NOT IN (
        SELECT sequence FROM $localAuditEventsTableName
        ORDER BY sequence DESC LIMIT 10000
      )
    ''');
  }

  LocalAuditEvent _decode(Map<String, Object?> row) => LocalAuditEvent(
    sequence: row['sequence']! as int,
    eventId: row['event_id']! as String,
    occurredAtUtc: DateTime.parse(row['occurred_at_utc']! as String).toUtc(),
    actorUserId: row['actor_user_id'] as String?,
    action: row['action']! as String,
    targetKind: row['target_kind']! as String,
    targetId: row['target_id'] as String?,
    outcome: LocalAuditOutcome.values.byName(row['outcome']! as String),
    reasonCode: row['reason_code'] as String?,
    correlationId: row['correlation_id']! as String,
  );

  void _validateValues({
    required String action,
    required String targetKind,
    required String correlationId,
  }) {
    if (!_localAuditActions.contains(action) ||
        !_localAuditTargetKinds.contains(targetKind) ||
        !_opaqueLocalIdPattern.hasMatch(correlationId)) {
      throw ArgumentError('Invalid local audit event.');
    }
  }

  String? _opaqueTargetId(String? targetId) =>
      targetId != null && _opaqueLocalIdPattern.hasMatch(targetId)
      ? targetId
      : null;
}
