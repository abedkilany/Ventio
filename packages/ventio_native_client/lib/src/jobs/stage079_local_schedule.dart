import 'dart:convert';

import 'package:sqflite_common/sqlite_api.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;
import 'package:ventio_core/ventio_core.dart';

import '../local_data/local_store_contracts.dart';
import 'local_job_queue.dart';

const localSchedulesTableName = 'local_schedules';
const localScheduleOccurrencesTableName = 'local_schedule_occurrences';
const localScheduleMaxPayloadBytes = 32 * 1024;
const localScheduleMaxCatchUp = 32;
const localScheduleSkipGracePeriod = Duration(seconds: 60);
const localScheduleMaxOccurrences = 10000;

enum LocalScheduleState { active, paused, cancelled, completed }

enum LocalMissedRunPolicy { skip, runOnce, catchUp }

/// A bounded recurrence in local wall-clock time. [intervalDays] is 1..365;
/// every generated local time is resolved using the named IANA time zone.
final class LocalScheduleRecurrence {
  const LocalScheduleRecurrence({
    required this.intervalDays,
    required this.hour,
    required this.minute,
    required this.maximumOccurrences,
  });

  final int intervalDays;
  final int hour;
  final int minute;
  final int maximumOccurrences;

  void validate() {
    if (intervalDays < 1 ||
        intervalDays > 365 ||
        hour < 0 ||
        hour > 23 ||
        minute < 0 ||
        minute > 59 ||
        maximumOccurrences < 1 ||
        maximumOccurrences > localScheduleMaxOccurrences) {
      throw const LocalScheduleException('SCHEDULE_RECURRENCE_INVALID');
    }
  }
}

/// This boundary must use a real IANA time-zone database. Ambiguous times use
/// the earlier instant; nonexistent wall times advance to the first valid
/// instant after the DST gap. Implementations must reject unknown zones.
abstract interface class LocalScheduleTimeZoneRules {
  /// Returns the resolved instant in UTC (`isUtc == true`).
  DateTime resolveLocal({required String timeZoneId, required DateTime local});

  /// Returns local wall-clock fields (`isUtc == false`), not a UTC instant.
  DateTime toLocal({required String timeZoneId, required DateTime utc});
}

/// Offline IANA rules backed by timezone 0.11.2 (BSD-2-Clause license).
/// Its embedded database identifies itself as IANA tzdb 2026e.
///
/// Nonexistent local minutes advance to the first valid wall-clock minute
/// after the gap. Repeated local minutes select the earlier UTC instant.
final class IanaLocalScheduleTimeZoneRules
    implements LocalScheduleTimeZoneRules {
  const IanaLocalScheduleTimeZoneRules();

  static void _ensureDatabase() {
    if (!tz.timeZoneDatabase.isInitialized) {
      tzdata.initializeTimeZones();
    }
  }

  tz.Location _location(String id) {
    _ensureDatabase();
    try {
      return tz.getLocation(id);
    } on tz.LocationNotFoundException {
      throw const LocalScheduleException('SCHEDULE_TIME_ZONE_INVALID');
    }
  }

  @override
  DateTime resolveLocal({required String timeZoneId, required DateTime local}) {
    final location = _location(timeZoneId);
    final wall = DateTime.utc(
      local.year,
      local.month,
      local.day,
      local.hour,
      local.minute,
      local.second,
      local.millisecond,
      local.microsecond,
    );
    // IANA transitions can skip a full civil day (for example, dateline
    // changes). Bound the search to 48 hours, in wall-clock minute increments.
    for (var minute = 0; minute <= 48 * 60; minute++) {
      final candidateWall = wall.add(Duration(minutes: minute));
      final candidates = _utcCandidates(location, candidateWall);
      if (candidates.isNotEmpty) {
        candidates.sort();
        return DateTime.fromMicrosecondsSinceEpoch(
          candidates.first,
          isUtc: true,
        );
      }
    }
    throw const LocalScheduleException('SCHEDULE_TIME_ZONE_INVALID');
  }

  @override
  DateTime toLocal({required String timeZoneId, required DateTime utc}) {
    final location = _location(timeZoneId);
    return tz.TZDateTime.from(utc.toUtc(), location);
  }

  static List<int> _utcCandidates(tz.Location location, DateTime wall) {
    final wallMicros = DateTime.utc(
      wall.year,
      wall.month,
      wall.day,
      wall.hour,
      wall.minute,
      wall.second,
      wall.millisecond,
      wall.microsecond,
    ).microsecondsSinceEpoch;
    final offsets = location.zones
        .map((zone) => zone.offset.inMicroseconds)
        .toSet();
    final matches = <int>[];
    for (final offset in offsets) {
      final instant = wallMicros - offset;
      final utc = DateTime.fromMicrosecondsSinceEpoch(instant, isUtc: true);
      if (location.timeZone(utc.millisecondsSinceEpoch).offset.inMicroseconds !=
          offset) {
        continue;
      }
      final resolved = tz.TZDateTime.from(utc, location);
      if (resolved.year == wall.year &&
          resolved.month == wall.month &&
          resolved.day == wall.day &&
          resolved.hour == wall.hour &&
          resolved.minute == wall.minute &&
          resolved.second == wall.second &&
          resolved.millisecond == wall.millisecond &&
          resolved.microsecond == wall.microsecond) {
        matches.add(instant);
      }
    }
    return matches;
  }
}

abstract interface class LocalScheduleAuthorizationPort {
  Future<LocalJobActor> requireScheduleManagementWithin(
    Transaction transaction,
  );
  Future<void> authorizeScheduledExecutionWithin(
    Transaction transaction, {
    required String workspaceId,
    required String userId,
    required String jobType,
  });
}

final class LocalScheduleException implements Exception {
  const LocalScheduleException(this.code);
  final String code;
  @override
  String toString() => code;
}

/// Payload-free, owner-scoped view of one saved schedule.
final class LocalScheduleSnapshot {
  const LocalScheduleSnapshot({
    required this.scheduleId,
    required this.jobType,
    required this.timeZoneId,
    required this.firstOccurrenceLocal,
    required this.nextRunUtc,
    required this.intervalDays,
    required this.hour,
    required this.minute,
    required this.maximumOccurrences,
    required this.enqueuedOccurrences,
    required this.missedPolicy,
    required this.maxCatchUp,
    required this.state,
    this.lastErrorCode,
  });

  final String scheduleId;
  final String jobType;
  final String timeZoneId;
  final DateTime firstOccurrenceLocal;
  final DateTime nextRunUtc;
  final int? intervalDays;
  final int? hour;
  final int? minute;
  final int maximumOccurrences;
  final int enqueuedOccurrences;
  final LocalMissedRunPolicy missedPolicy;
  final int maxCatchUp;
  final LocalScheduleState state;
  final String? lastErrorCode;

  factory LocalScheduleSnapshot.fromRow(Map<String, Object?> row) {
    try {
      final local = DateTime.parse(row['start_local']! as String);
      final state = switch (row['state']) {
        'ACTIVE' => LocalScheduleState.active,
        'PAUSED' => LocalScheduleState.paused,
        'CANCELLED' => LocalScheduleState.cancelled,
        'COMPLETED' => LocalScheduleState.completed,
        _ => throw const FormatException(),
      };
      final missedPolicy = switch (row['missed_policy']) {
        'SKIP' => LocalMissedRunPolicy.skip,
        'RUN_ONCE' => LocalMissedRunPolicy.runOnce,
        'CATCH_UP' => LocalMissedRunPolicy.catchUp,
        _ => throw const FormatException(),
      };
      return LocalScheduleSnapshot(
        scheduleId: row['schedule_id']! as String,
        jobType: row['job_type']! as String,
        timeZoneId: row['time_zone_id']! as String,
        firstOccurrenceLocal: DateTime(
          local.year,
          local.month,
          local.day,
          local.hour,
          local.minute,
        ),
        nextRunUtc: DateTime.parse(row['next_run_utc']! as String).toUtc(),
        intervalDays: row['interval_days'] as int?,
        hour: row['hour'] as int?,
        minute: row['minute'] as int?,
        maximumOccurrences: row['maximum_occurrences'] as int? ?? 1,
        enqueuedOccurrences: row['enqueued_occurrences']! as int,
        missedPolicy: missedPolicy,
        maxCatchUp: row['max_catch_up']! as int,
        state: state,
        lastErrorCode: row['last_error_code'] as String?,
      );
    } on Object {
      // Keep malformed owner-scoped rows visible as a quarantined, redacted
      // card so the owner can cancel or explicitly retry them.
      return LocalScheduleSnapshot(
        scheduleId: row['schedule_id'] is String
            ? row['schedule_id']! as String
            : 'unavailable_schedule',
        jobType: row['job_type'] is String
            ? row['job_type']! as String
            : 'unavailable',
        timeZoneId: row['time_zone_id'] is String
            ? row['time_zone_id']! as String
            : 'unavailable',
        firstOccurrenceLocal: DateTime(1970),
        nextRunUtc: DateTime.utc(1970),
        intervalDays: null,
        hour: null,
        minute: null,
        maximumOccurrences: 1,
        enqueuedOccurrences: 0,
        missedPolicy: LocalMissedRunPolicy.runOnce,
        maxCatchUp: 1,
        state: LocalScheduleState.paused,
        lastErrorCode: row['last_error_code'] is String
            ? row['last_error_code']! as String
            : 'SCHEDULE_RECORD_INVALID',
      );
    }
  }
}

/// Persistent foreground scheduler. It creates ordinary durable jobs in S078;
/// callers must invoke [enqueueDue] while the app is open. It installs no
/// timer, OS service, startup hook, or background execution.
final class LocalScheduleService {
  LocalScheduleService({
    required this._transactions,
    required this._authorization,
    required this._timeZones,
    required this._jobQueue,
    required this._newId,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final LocalStoreTransactionBoundary _transactions;
  final LocalScheduleAuthorizationPort _authorization;
  final LocalScheduleTimeZoneRules _timeZones;
  final LocalJobQueue _jobQueue;
  final String Function() _newId;
  final DateTime Function() _clock;

  static Future<void> createTable(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS $localSchedulesTableName (
        schedule_id TEXT PRIMARY KEY NOT NULL,
        workspace_id TEXT NOT NULL,
        owner_user_id TEXT NOT NULL,
        job_type TEXT NOT NULL,
        payload_json TEXT NOT NULL CHECK(length(payload_json) <= $localScheduleMaxPayloadBytes),
        idempotency_prefix TEXT NOT NULL,
        time_zone_id TEXT NOT NULL,
        start_local TEXT NOT NULL,
        next_run_utc TEXT NOT NULL,
        interval_days INTEGER,
        hour INTEGER,
        minute INTEGER,
        maximum_occurrences INTEGER,
        enqueued_occurrences INTEGER NOT NULL DEFAULT 0
          CHECK(enqueued_occurrences >= 0 AND enqueued_occurrences <= $localScheduleMaxOccurrences),
        missed_policy TEXT NOT NULL CHECK(missed_policy IN ('SKIP', 'RUN_ONCE', 'CATCH_UP')),
        max_catch_up INTEGER NOT NULL CHECK(max_catch_up BETWEEN 1 AND $localScheduleMaxCatchUp),
        state TEXT NOT NULL CHECK(state IN ('ACTIVE', 'PAUSED', 'CANCELLED', 'COMPLETED')),
        created_at_utc TEXT NOT NULL,
        updated_at_utc TEXT NOT NULL,
        last_error_code TEXT CHECK(last_error_code IS NULL OR
          last_error_code GLOB '[A-Z]*'),
        CHECK(
          (interval_days IS NULL AND hour IS NULL AND minute IS NULL AND maximum_occurrences IS NULL)
          OR
          (interval_days IS NOT NULL AND hour IS NOT NULL AND minute IS NOT NULL AND
            maximum_occurrences IS NOT NULL AND interval_days BETWEEN 1 AND 365 AND
            hour BETWEEN 0 AND 23 AND minute BETWEEN 0 AND 59 AND
            maximum_occurrences BETWEEN 1 AND $localScheduleMaxOccurrences)
        ),
        CHECK(maximum_occurrences IS NULL OR enqueued_occurrences <= maximum_occurrences)
      )
    ''');
    final columns = await db.rawQuery(
      'PRAGMA table_info($localSchedulesTableName)',
    );
    if (!columns.any((row) => row['name'] == 'last_error_code')) {
      await db.execute(
        'ALTER TABLE $localSchedulesTableName ADD COLUMN last_error_code TEXT',
      );
    }
    await db.execute(
      '''CREATE INDEX IF NOT EXISTS local_schedules_owner_due_idx
      ON $localSchedulesTableName(workspace_id, owner_user_id, state, next_run_utc, schedule_id)''',
    );
    await db.execute(
      '''CREATE UNIQUE INDEX IF NOT EXISTS local_schedules_idempotency_idx
      ON $localSchedulesTableName(workspace_id, owner_user_id, idempotency_prefix)''',
    );
    await db.execute('''
      CREATE TABLE IF NOT EXISTS $localScheduleOccurrencesTableName (
        workspace_id TEXT NOT NULL,
        schedule_id TEXT NOT NULL,
        job_type TEXT NOT NULL,
        execution_user_id TEXT NOT NULL,
        event_id TEXT NOT NULL,
        payload_json TEXT NOT NULL,
        created_at_utc TEXT NOT NULL,
        PRIMARY KEY (workspace_id, event_id),
        FOREIGN KEY (schedule_id) REFERENCES $localSchedulesTableName(schedule_id)
          ON DELETE RESTRICT
      )
    ''');
  }

  Future<String> create({
    required String jobType,
    required Map<String, Object?> payload,
    required String idempotencyPrefix,
    required String timeZoneId,
    required DateTime firstOccurrenceLocal,
    required LocalMissedRunPolicy missedRunPolicy,
    int maxCatchUp = 1,
    LocalScheduleRecurrence? recurrence,
  }) async {
    _transactions.ensureOpen();
    recurrence?.validate();
    if (!_validToken(jobType, 80) ||
        !_validToken(idempotencyPrefix, 120) ||
        !_validTimeZoneId(timeZoneId) ||
        maxCatchUp < 1 ||
        maxCatchUp > localScheduleMaxCatchUp ||
        firstOccurrenceLocal.isUtc) {
      throw const LocalScheduleException('SCHEDULE_REQUEST_INVALID');
    }
    if (missedRunPolicy != LocalMissedRunPolicy.catchUp && maxCatchUp != 1) {
      throw const LocalScheduleException('SCHEDULE_REQUEST_INVALID');
    }
    final payloadJson = canonicalJson(payload);
    if (utf8.encode(payloadJson).length > localScheduleMaxPayloadBytes) {
      throw const LocalScheduleException('SCHEDULE_PAYLOAD_TOO_LARGE');
    }
    _validateScheduledJobPayload(jobType, payload);
    final resolvedFirst = _timeZones.resolveLocal(
      timeZoneId: timeZoneId,
      local: DateTime(
        firstOccurrenceLocal.year,
        firstOccurrenceLocal.month,
        firstOccurrenceLocal.day,
        firstOccurrenceLocal.hour,
        firstOccurrenceLocal.minute,
      ),
    );
    if (!resolvedFirst.isUtc) {
      throw const LocalScheduleException('SCHEDULE_TIME_ZONE_INVALID');
    }
    final firstUtc = resolvedFirst;
    return _transactions.runRetryingWrite((tx) async {
      final actor = await _authorization.requireScheduleManagementWithin(tx);
      await _authorization.authorizeScheduledExecutionWithin(
        tx,
        workspaceId: actor.workspaceId,
        userId: actor.userId,
        jobType: jobType,
      );
      final existing = await tx.query(
        localSchedulesTableName,
        where:
            'workspace_id = ? AND owner_user_id = ? AND idempotency_prefix = ?',
        whereArgs: [actor.workspaceId, actor.userId, idempotencyPrefix],
        limit: 1,
      );
      if (existing.isNotEmpty) {
        final row = existing.single;
        final sameDefinition =
            row['job_type'] == jobType &&
            row['payload_json'] == payloadJson &&
            row['time_zone_id'] == timeZoneId &&
            row['start_local'] == firstOccurrenceLocal.toIso8601String() &&
            row['interval_days'] == recurrence?.intervalDays &&
            row['hour'] == recurrence?.hour &&
            row['minute'] == recurrence?.minute &&
            row['maximum_occurrences'] == recurrence?.maximumOccurrences &&
            row['missed_policy'] == _policyToDb(missedRunPolicy) &&
            row['max_catch_up'] == maxCatchUp;
        if (sameDefinition) return row['schedule_id']! as String;
        throw const LocalScheduleException('SCHEDULE_IDEMPOTENCY_CONFLICT');
      }
      final id = _newId();
      if (!_validToken(id, 120)) {
        throw const LocalScheduleException('SCHEDULE_ID_GENERATION_FAILED');
      }
      final now = _clock().toUtc();
      await tx.insert(localSchedulesTableName, {
        'schedule_id': id,
        'workspace_id': actor.workspaceId,
        'owner_user_id': actor.userId,
        'job_type': jobType,
        'payload_json': payloadJson,
        'idempotency_prefix': idempotencyPrefix,
        'time_zone_id': timeZoneId,
        'start_local': firstOccurrenceLocal.toIso8601String(),
        'next_run_utc': firstUtc.toIso8601String(),
        'interval_days': recurrence?.intervalDays,
        'hour': recurrence?.hour,
        'minute': recurrence?.minute,
        'maximum_occurrences': recurrence?.maximumOccurrences,
        'enqueued_occurrences': 0,
        'missed_policy': _policyToDb(missedRunPolicy),
        'max_catch_up': maxCatchUp,
        'state': 'ACTIVE',
        'created_at_utc': now.toIso8601String(),
        'updated_at_utc': now.toIso8601String(),
      });
      return id;
    });
  }

  Future<void> pause(String scheduleId) => _setState(scheduleId, 'PAUSED');
  Future<void> resume(String scheduleId) => _setState(scheduleId, 'ACTIVE');
  Future<void> cancel(String scheduleId) => _setState(scheduleId, 'CANCELLED');

  /// Returns one bounded page of schedules owned by the authenticated actor.
  /// The SQL scope is applied before LIMIT/OFFSET; payload and idempotency data
  /// are deliberately excluded from the projection returned to UI callers.
  Future<List<LocalScheduleSnapshot>> listOwned({
    int limit = 100,
    int offset = 0,
    String? afterScheduleId,
    bool orderByScheduleId = false,
  }) async {
    _transactions.ensureOpen();
    if (limit < 1 || limit > 1000) throw ArgumentError.value(limit, 'limit');
    if (offset < 0 || offset > 10000) {
      throw ArgumentError.value(offset, 'offset');
    }
    if (afterScheduleId != null && offset != 0) {
      throw ArgumentError('afterScheduleId cannot be combined with offset.');
    }
    if (afterScheduleId != null && !orderByScheduleId) {
      throw ArgumentError('afterScheduleId requires schedule ID ordering.');
    }
    return _transactions.runReadTransaction((tx) async {
      final actor = await _authorization.requireScheduleManagementWithin(tx);
      final where = afterScheduleId == null
          ? 'workspace_id = ? AND owner_user_id = ?'
          : 'workspace_id = ? AND owner_user_id = ? AND schedule_id > ?';
      final whereArgs = [
        actor.workspaceId,
        actor.userId,
        ?afterScheduleId,
      ];
      final rows = await tx.query(
        localSchedulesTableName,
        columns: const [
          'schedule_id',
          'job_type',
          'time_zone_id',
          'start_local',
          'next_run_utc',
          'interval_days',
          'hour',
          'minute',
          'maximum_occurrences',
          'enqueued_occurrences',
          'missed_policy',
          'max_catch_up',
          'state',
          'last_error_code',
        ],
        where: where,
        whereArgs: whereArgs,
        orderBy: orderByScheduleId
            ? 'schedule_id'
            : 'next_run_utc, schedule_id',
        limit: limit,
        offset: offset,
      );
      final currentActor = await _authorization.requireScheduleManagementWithin(
        tx,
      );
      if (currentActor.workspaceId != actor.workspaceId ||
          currentActor.userId != actor.userId) {
        throw const LocalJobAuthorizationDenied();
      }
      return List<LocalScheduleSnapshot>.unmodifiable(
        rows.map(LocalScheduleSnapshot.fromRow),
      );
    });
  }

  Future<void> _setState(String id, String state) async {
    _transactions.ensureOpen();
    await _transactions.runRetryingWrite((tx) async {
      final actor = await _authorization.requireScheduleManagementWithin(tx);
      final rows = await tx.query(
        localSchedulesTableName,
        where: 'schedule_id = ? AND workspace_id = ? AND owner_user_id = ?',
        whereArgs: [id, actor.workspaceId, actor.userId],
        limit: 1,
      );
      if (rows.isEmpty) {
        throw const LocalScheduleException('SCHEDULE_NOT_FOUND');
      }
      final current = rows.single['state'];
      if (current == 'COMPLETED' || current == 'CANCELLED') return;
      await tx.update(
        localSchedulesTableName,
        {
          'state': state,
          if (state == 'ACTIVE') 'last_error_code': null,
          'updated_at_utc': _clock().toUtc().toIso8601String(),
        },
        where: 'schedule_id = ? AND workspace_id = ? AND owner_user_id = ?',
        whereArgs: [id, actor.workspaceId, actor.userId],
      );
    });
  }

  /// Converts eligible occurrences to S078 durable jobs. Enqueue keys are
  /// stable per schedule and UTC occurrence, making crash/restart retries safe.
  Future<int> enqueueDue({
    int limit = 100,
    bool Function()? isSessionCurrent,
    bool Function()? canContinue,
  }) async {
    void requireCurrentSession() {
      if (isSessionCurrent != null && !isSessionCurrent()) {
        throw const LocalJobAuthorizationDenied();
      }
    }

    _transactions.ensureOpen();
    if (limit < 1 || limit > 1000) throw ArgumentError.value(limit, 'limit');
    final now = _clock().toUtc();
    // Resolve the live owner before applying LIMIT so rows belonging to other
    // workspaces/users cannot hide eligible schedules or affect this actor's
    // foreground batch. Revalidate the actor inside each enqueue transaction.
    late final ({LocalJobActor actor, List<Map<String, Object?>> rows})
    selected;
    try {
      selected = await _transactions.runReadTransaction((tx) async {
        requireCurrentSession();
        final actor = await _authorization.requireScheduleManagementWithin(tx);
        requireCurrentSession();
        final rows = await tx.query(
          localSchedulesTableName,
          where:
              "workspace_id = ? AND owner_user_id = ? AND state = 'ACTIVE' AND next_run_utc <= ?",
          whereArgs: [actor.workspaceId, actor.userId, now.toIso8601String()],
          orderBy: 'next_run_utc, schedule_id',
          limit: limit,
        );
        return (actor: actor, rows: rows);
      });
    } on LocalJobAuthorizationDenied {
      throw const LocalScheduleException('SCHEDULE_SESSION_REVOKED');
    }
    final selectedActor = selected.actor;
    var enqueued = 0;
    for (final row in selected.rows) {
      if (canContinue != null && !canContinue()) break;
      try {
        requireCurrentSession();
        final initial = _ScheduleRow.parse(row);
        final inserted = await _transactions.runRetryingWrite((tx) async {
          requireCurrentSession();
          if (canContinue != null && !canContinue()) return 0;
          final actor = await _authorization.requireScheduleManagementWithin(
            tx,
          );
          requireCurrentSession();
          _requireSameActor(selectedActor, actor);
          final fresh = await tx.query(
            localSchedulesTableName,
            where:
                "schedule_id = ? AND workspace_id = ? AND owner_user_id = ? AND state = 'ACTIVE' AND next_run_utc <= ?",
            whereArgs: [
              initial.id,
              actor.workspaceId,
              actor.userId,
              now.toIso8601String(),
            ],
            limit: 1,
          );
          if (fresh.isEmpty) return 0;
          final current = _ScheduleRow.parse(fresh.single);
          await _authorization.authorizeScheduledExecutionWithin(
            tx,
            workspaceId: current.workspaceId,
            userId: current.ownerUserId,
            jobType: current.jobType,
          );
          final occurrences = _dueOccurrences(current, now);
          for (final occurrence in occurrences) {
            requireCurrentSession();
            final key = '${current.id}:${occurrence.toUtc().toIso8601String()}';
            final payload = _payloadForOccurrence(current, key, occurrence);
            await _jobQueue.enqueueWithin(
              tx,
              jobType: current.jobType,
              payload: payload,
              idempotencyKey: key,
            );
            final occurrencePayloadJson = canonicalJson(payload);
            final proof = await tx.query(
              localScheduleOccurrencesTableName,
              where: 'workspace_id = ? AND event_id = ?',
              whereArgs: [current.workspaceId, key],
              limit: 1,
            );
            if (proof.isEmpty) {
              await tx.insert(localScheduleOccurrencesTableName, {
                'workspace_id': current.workspaceId,
                'schedule_id': current.id,
                'job_type': current.jobType,
                'execution_user_id': current.ownerUserId,
                'event_id': key,
                'payload_json': occurrencePayloadJson,
                'created_at_utc': now.toIso8601String(),
              });
            } else if (proof.single['schedule_id'] != current.id ||
                proof.single['job_type'] != current.jobType ||
                proof.single['execution_user_id'] != current.ownerUserId ||
                proof.single['payload_json'] != occurrencePayloadJson) {
              throw const LocalScheduleException(
                'SCHEDULE_OCCURRENCE_IDEMPOTENCY_CONFLICT',
              );
            }
          }
          requireCurrentSession();
          final advanced = occurrences.isEmpty
              ? _nextAfterMiss(current, now)
              : _afterOccurrences(
                  current,
                  occurrences.last,
                  now,
                  occurrences.length,
                );
          final values = <String, Object?>{
            'enqueued_occurrences':
                current.enqueuedOccurrences + occurrences.length,
            'updated_at_utc': now.toIso8601String(),
          };
          if (advanced == null) {
            values['state'] = 'COMPLETED';
          } else {
            values['next_run_utc'] = advanced.toIso8601String();
          }
          final changed = await tx.update(
            localSchedulesTableName,
            values,
            where:
                "schedule_id = ? AND workspace_id = ? AND owner_user_id = ? AND state = 'ACTIVE' AND next_run_utc = ?",
            whereArgs: [
              current.id,
              actor.workspaceId,
              actor.userId,
              current.nextRunUtc.toIso8601String(),
            ],
          );
          if (changed != 1) {
            throw const LocalScheduleException('SCHEDULE_CHANGED');
          }
          requireCurrentSession();
          return occurrences.length;
        });
        enqueued += inserted;
      } on LocalJobAuthorizationDenied {
        throw const LocalScheduleException('SCHEDULE_SESSION_REVOKED');
      } on LocalScheduleException catch (error) {
        if (error.code == 'SCHEDULE_SESSION_REVOKED' ||
            error.code == 'SCHEDULE_DISPATCH_UNAVAILABLE') {
          rethrow;
        }
        if (error.code == 'SCHEDULE_CHANGED') continue;
        if (isSessionCurrent != null && !isSessionCurrent()) {
          throw const LocalScheduleException('SCHEDULE_SESSION_REVOKED');
        }
        await _pauseDueSchedule(
          row['schedule_id'],
          selectedActor,
          _scheduleSafeErrorCode(error.code),
          now,
        );
        continue;
      } on LocalJobQueueException catch (error) {
        if (error.code == 'JOB_IDENTITY_UNAVAILABLE') {
          throw const LocalScheduleException('SCHEDULE_SESSION_REVOKED');
        }
        final scheduleCode = _scheduleFailureForQueue(error.code);
        if (scheduleCode == null) {
          // Unknown queue/storage failures stop this pass. They must not be
          // converted into successful schedule advancement or hidden retries.
          throw const LocalScheduleException('SCHEDULE_DISPATCH_UNAVAILABLE');
        }
        if (isSessionCurrent != null && !isSessionCurrent()) {
          throw const LocalScheduleException('SCHEDULE_SESSION_REVOKED');
        }
        await _pauseDueSchedule(
          row['schedule_id'],
          selectedActor,
          scheduleCode,
          now,
        );
        continue;
      }
    }
    return enqueued;
  }

  static void _requireSameActor(LocalJobActor expected, LocalJobActor current) {
    if (expected.workspaceId != current.workspaceId ||
        expected.userId != current.userId) {
      throw const LocalJobAuthorizationDenied();
    }
  }

  Future<void> _pauseDueSchedule(
    Object? rawId,
    LocalJobActor expectedActor,
    String errorCode,
    DateTime now,
  ) async {
    if (rawId is! String || rawId.isEmpty) return;
    try {
      await _transactions.runRetryingWrite((tx) async {
        final actor = await _authorization.requireScheduleManagementWithin(tx);
        _requireSameActor(expectedActor, actor);
        await tx.update(
          localSchedulesTableName,
          {
            'state': 'PAUSED',
            'last_error_code': errorCode,
            'updated_at_utc': now.toIso8601String(),
          },
          where:
              "schedule_id = ? AND workspace_id = ? AND owner_user_id = ? AND state = 'ACTIVE'",
          whereArgs: [rawId, actor.workspaceId, actor.userId],
        );
      });
    } on LocalJobAuthorizationDenied {
      throw const LocalScheduleException('SCHEDULE_SESSION_REVOKED');
    }
  }

  static String _scheduleSafeErrorCode(String code) => switch (code) {
    'SCHEDULE_RECORD_INVALID' => 'SCHEDULE_RECORD_INVALID',
    'SCHEDULE_JOB_TYPE_DENIED' => 'SCHEDULE_JOB_TYPE_DENIED',
    'SCHEDULE_PAYLOAD_INVALID' => 'SCHEDULE_PAYLOAD_INVALID',
    'SCHEDULE_TIME_ZONE_INVALID' => 'SCHEDULE_TIME_ZONE_INVALID',
    _ => 'SCHEDULE_DISPATCH_FAILED',
  };

  static String? _scheduleFailureForQueue(String code) => switch (code) {
    'JOB_QUEUE_FULL' => 'SCHEDULE_QUEUE_FULL',
    'JOB_REQUEST_INVALID' => 'SCHEDULE_JOB_REQUEST_INVALID',
    'JOB_PAYLOAD_TOO_LARGE' => 'SCHEDULE_PAYLOAD_TOO_LARGE',
    'JOB_IDEMPOTENCY_CONFLICT' => 'SCHEDULE_IDEMPOTENCY_CONFLICT',
    'JOB_HANDLER_UNAVAILABLE' => 'SCHEDULE_HANDLER_UNAVAILABLE',
    _ => null,
  };

  List<DateTime> _dueOccurrences(_ScheduleRow s, DateTime now) {
    if (s.missedPolicy == LocalMissedRunPolicy.skip) {
      // Foreground polling needs a bounded wake-up window. Occurrences due
      // within the inclusive 60-second grace period remain eligible; older
      // ones are deterministically missed.
      final lateness = now.difference(s.nextRunUtc);
      return !lateness.isNegative && lateness <= localScheduleSkipGracePeriod
          ? [s.nextRunUtc]
          : const [];
    }
    final due = <DateTime>[];
    var cursor = s.nextRunUtc;
    final cap = s.missedPolicy == LocalMissedRunPolicy.runOnce
        ? 10000
        : s.maxCatchUp;
    while (!cursor.isAfter(now) &&
        due.length < cap &&
        s.enqueuedOccurrences + due.length < s.maximumOccurrences) {
      due.add(cursor);
      final next = _next(s, cursor);
      if (next == null) break;
      cursor = next;
    }
    if (s.missedPolicy == LocalMissedRunPolicy.runOnce && due.length > 1) {
      return [due.last];
    }
    return due;
  }

  DateTime? _afterOccurrences(
    _ScheduleRow s,
    DateTime last,
    DateTime now,
    int delivered,
  ) {
    if (s.enqueuedOccurrences + delivered >= s.maximumOccurrences) return null;
    var next = _next(s, last);
    if (s.missedPolicy == LocalMissedRunPolicy.skip) {
      while (next != null &&
          !next.isAfter(now) &&
          now.difference(next) > localScheduleSkipGracePeriod) {
        next = _next(s, next);
      }
    } else if (s.missedPolicy == LocalMissedRunPolicy.runOnce) {
      while (next != null && !next.isAfter(now)) {
        next = _next(s, next);
      }
    }
    return next;
  }

  DateTime? _nextAfterMiss(_ScheduleRow s, DateTime now) {
    DateTime? next = s.nextRunUtc;
    var skipped = 0;
    final remaining = s.maximumOccurrences - s.enqueuedOccurrences;
    while (next != null &&
        !next.isAfter(now) &&
        skipped < remaining &&
        (s.missedPolicy != LocalMissedRunPolicy.skip ||
            now.difference(next) > localScheduleSkipGracePeriod)) {
      next = _next(s, next);
      skipped++;
    }
    // A one-time or exhausted recurrence has no future occurrence. Keep
    // catch-up and RUN_ONCE traversal bounded by maximumOccurrences as well.
    if (skipped >= remaining) return null;
    return next;
  }

  DateTime? _next(_ScheduleRow s, DateTime previousUtc) {
    if (s.intervalDays == null) return null;
    final previousLocal = _timeZones.toLocal(
      timeZoneId: s.timeZoneId,
      utc: previousUtc,
    );
    if (previousLocal.isUtc) {
      throw const LocalScheduleException('SCHEDULE_TIME_ZONE_INVALID');
    }
    final date = DateTime(
      previousLocal.year,
      previousLocal.month,
      previousLocal.day + s.intervalDays!,
      s.hour!,
      s.minute!,
    );
    final resolved = _timeZones.resolveLocal(
      timeZoneId: s.timeZoneId,
      local: date,
    );
    if (!resolved.isUtc) {
      throw const LocalScheduleException('SCHEDULE_TIME_ZONE_INVALID');
    }
    return resolved;
  }

  static void _validateScheduledJobPayload(
    String jobType,
    Map<String, Object?> payload,
  ) {
    if (jobType != 'workflow.transition') return;
    if (payload.length != 3 ||
        payload.keys.toSet().difference(const {
          'instanceId',
          'transitionId',
          'expectedRevision',
        }).isNotEmpty ||
        payload['instanceId'] is! String ||
        (payload['instanceId']! as String).trim().isEmpty ||
        (payload['instanceId']! as String).length > 256 ||
        payload['transitionId'] is! String ||
        (payload['transitionId']! as String).trim().isEmpty ||
        (payload['transitionId']! as String).length > 256 ||
        payload['expectedRevision'] is! int ||
        (payload['expectedRevision']! as int) < 1) {
      throw const LocalScheduleException('SCHEDULE_JOB_PAYLOAD_INVALID');
    }
  }

  static Map<String, Object?> _payloadForOccurrence(
    _ScheduleRow schedule,
    String idempotencyKey,
    DateTime occurrence,
  ) {
    if (schedule.jobType == 'report.scheduled') {
      // S093 uses this trusted occurrence identity for deterministic output,
      // crash retry reconciliation, and schedule-owned retention. These values
      // come from the persisted schedule row, never from UI payload fields.
      return Map<String, Object?>.unmodifiable({
        ...schedule.payload,
        'scheduleId': schedule.id,
        'eventId': idempotencyKey,
        'occurredAtUtc': occurrence.toUtc().toIso8601String(),
      });
    }
    if (schedule.jobType != 'workflow.transition') return schedule.payload;
    return Map<String, Object?>.unmodifiable({
      ...schedule.payload,
      'eventId': idempotencyKey,
      'occurredAtUtc': occurrence.toUtc().toIso8601String(),
    });
  }

  static bool _validToken(String value, int max) =>
      value.isNotEmpty &&
      value.length <= max &&
      RegExp(r'^[A-Za-z0-9][A-Za-z0-9._:-]*$').hasMatch(value);

  static bool _validTimeZoneId(String value) =>
      value.isNotEmpty &&
      value.length <= 100 &&
      RegExp(r'^[A-Za-z0-9_+-]+(?:/[A-Za-z0-9_+.-]+)*$').hasMatch(value);

  static String _policyToDb(LocalMissedRunPolicy policy) => switch (policy) {
    LocalMissedRunPolicy.skip => 'SKIP',
    LocalMissedRunPolicy.runOnce => 'RUN_ONCE',
    LocalMissedRunPolicy.catchUp => 'CATCH_UP',
  };
}

final class _ScheduleRow {
  const _ScheduleRow({
    required this.id,
    required this.workspaceId,
    required this.ownerUserId,
    required this.jobType,
    required this.payload,
    required this.timeZoneId,
    required this.nextRunUtc,
    required this.intervalDays,
    required this.hour,
    required this.minute,
    required this.maximumOccurrences,
    required this.enqueuedOccurrences,
    required this.missedPolicy,
    required this.maxCatchUp,
  });

  final String id, workspaceId, ownerUserId, jobType, timeZoneId;
  final Map<String, Object?> payload;
  final DateTime nextRunUtc;
  final int? intervalDays, hour, minute;
  final int maximumOccurrences, enqueuedOccurrences, maxCatchUp;
  final LocalMissedRunPolicy missedPolicy;

  factory _ScheduleRow.parse(Map<String, Object?> row) {
    try {
      final value = jsonDecode(row['payload_json']! as String);
      if (value is! Map || value.keys.any((key) => key is! String)) {
        throw const FormatException();
      }
      final recurrence = row['interval_days'] != null;
      if (recurrence != (row['hour'] != null) ||
          recurrence != (row['minute'] != null) ||
          recurrence != (row['maximum_occurrences'] != null)) {
        throw const FormatException();
      }
      final policy = switch (row['missed_policy']) {
        'SKIP' => LocalMissedRunPolicy.skip,
        'RUN_ONCE' => LocalMissedRunPolicy.runOnce,
        'CATCH_UP' => LocalMissedRunPolicy.catchUp,
        _ => throw const FormatException(),
      };
      final interval = recurrence ? row['interval_days']! as int : null;
      final hourValue = recurrence ? row['hour']! as int : null;
      final minuteValue = recurrence ? row['minute']! as int : null;
      final maxOccurrences = row['maximum_occurrences'] as int? ?? 1;
      final enqueued = row['enqueued_occurrences']! as int;
      final maxCatchUp = row['max_catch_up']! as int;
      if ((interval != null && (interval < 1 || interval > 365)) ||
          (hourValue != null && (hourValue < 0 || hourValue > 23)) ||
          (minuteValue != null && (minuteValue < 0 || minuteValue > 59)) ||
          maxOccurrences < 1 ||
          maxOccurrences > localScheduleMaxOccurrences ||
          enqueued < 0 ||
          enqueued > localScheduleMaxOccurrences ||
          (recurrence && enqueued > maxOccurrences) ||
          maxCatchUp < 1 ||
          maxCatchUp > localScheduleMaxCatchUp) {
        throw const FormatException();
      }
      return _ScheduleRow(
        id: row['schedule_id']! as String,
        workspaceId: row['workspace_id']! as String,
        ownerUserId: row['owner_user_id']! as String,
        jobType: row['job_type']! as String,
        payload: Map<String, Object?>.unmodifiable(
          Map<String, Object?>.from(value),
        ),
        timeZoneId: row['time_zone_id']! as String,
        nextRunUtc: DateTime.parse(row['next_run_utc']! as String).toUtc(),
        intervalDays: interval,
        hour: hourValue,
        minute: minuteValue,
        maximumOccurrences: maxOccurrences,
        enqueuedOccurrences: enqueued,
        missedPolicy: policy,
        maxCatchUp: maxCatchUp,
      );
    } on Object {
      throw const LocalScheduleException('SCHEDULE_RECORD_INVALID');
    }
  }
}
