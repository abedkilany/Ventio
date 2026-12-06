import 'dart:convert';

import 'package:sqflite_common/sqlite_api.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;
import 'package:ventio_core/ventio_core.dart';

import '../local_data/local_store_contracts.dart';
import 'local_job_queue.dart';

const localSchedulesTableName = 'local_schedules';
const localScheduleMaxPayloadBytes = 32 * 1024;
const localScheduleMaxCatchUp = 32;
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
    if (intervalDays < 1 || intervalDays > 365 ||
        hour < 0 || hour > 23 || minute < 0 || minute > 59 ||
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
final class IanaLocalScheduleTimeZoneRules implements LocalScheduleTimeZoneRules {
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
    final wall = DateTime.utc(local.year, local.month, local.day, local.hour,
      local.minute, local.second, local.millisecond, local.microsecond);
    // IANA transitions can skip a full civil day (for example, dateline
    // changes). Bound the search to 48 hours, in wall-clock minute increments.
    for (var minute = 0; minute <= 48 * 60; minute++) {
      final candidateWall = wall.add(Duration(minutes: minute));
      final candidates = _utcCandidates(location, candidateWall);
      if (candidates.isNotEmpty) {
        candidates.sort();
        return DateTime.fromMicrosecondsSinceEpoch(candidates.first, isUtc: true);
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
    final wallMicros = DateTime.utc(wall.year, wall.month, wall.day, wall.hour,
      wall.minute, wall.second, wall.millisecond, wall.microsecond)
      .microsecondsSinceEpoch;
    final offsets = location.zones
        .map((zone) => zone.offset.inMicroseconds).toSet();
    final matches = <int>[];
    for (final offset in offsets) {
      final instant = wallMicros - offset;
      final utc = DateTime.fromMicrosecondsSinceEpoch(instant, isUtc: true);
      if (location.timeZone(utc.millisecondsSinceEpoch).offset.inMicroseconds != offset) {
        continue;
      }
      final resolved = tz.TZDateTime.from(utc, location);
      if (resolved.year == wall.year && resolved.month == wall.month &&
          resolved.day == wall.day && resolved.hour == wall.hour &&
          resolved.minute == wall.minute && resolved.second == wall.second &&
          resolved.millisecond == wall.millisecond &&
          resolved.microsecond == wall.microsecond) {
        matches.add(instant);
      }
    }
    return matches;
  }
}

abstract interface class LocalScheduleAuthorizationPort {
  Future<LocalJobActor> requireScheduleManagementWithin(Transaction transaction);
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

/// Persistent foreground scheduler. It creates ordinary durable jobs in S078;
/// callers must invoke [enqueueDue] while the app is open. It installs no
/// timer, OS service, startup hook, or background execution.
final class LocalScheduleService {
  LocalScheduleService({
    required LocalStoreTransactionBoundary transactions,
    required LocalScheduleAuthorizationPort authorization,
    required LocalScheduleTimeZoneRules timeZones,
    required LocalJobQueue jobQueue,
    required String Function() newId,
    DateTime Function()? clock,
  }) : _transactions = transactions,
       _authorization = authorization,
       _timeZones = timeZones,
       _jobQueue = jobQueue,
       _newId = newId,
       _clock = clock ?? DateTime.now;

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
        enqueued_occurrences INTEGER NOT NULL DEFAULT 0,
        missed_policy TEXT NOT NULL CHECK(missed_policy IN ('SKIP', 'RUN_ONCE', 'CATCH_UP')),
        max_catch_up INTEGER NOT NULL,
        state TEXT NOT NULL CHECK(state IN ('ACTIVE', 'PAUSED', 'CANCELLED', 'COMPLETED')),
        created_at_utc TEXT NOT NULL,
        updated_at_utc TEXT NOT NULL
      )
    ''');
    await db.execute('''CREATE INDEX IF NOT EXISTS local_schedules_due_idx
      ON $localSchedulesTableName(state, next_run_utc)''');
    await db.execute('''CREATE UNIQUE INDEX IF NOT EXISTS local_schedules_idempotency_idx
      ON $localSchedulesTableName(workspace_id, owner_user_id, idempotency_prefix)''');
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
    if (!_validToken(jobType, 80) || !_validToken(idempotencyPrefix, 120) ||
        !_validTimeZoneId(timeZoneId) ||
        maxCatchUp < 1 || maxCatchUp > localScheduleMaxCatchUp ||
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
    final resolvedFirst = _timeZones.resolveLocal(
      timeZoneId: timeZoneId,
      local: DateTime(firstOccurrenceLocal.year, firstOccurrenceLocal.month,
          firstOccurrenceLocal.day, firstOccurrenceLocal.hour,
          firstOccurrenceLocal.minute),
    );
    if (!resolvedFirst.isUtc) {
      throw const LocalScheduleException('SCHEDULE_TIME_ZONE_INVALID');
    }
    final firstUtc = resolvedFirst;
    return _transactions.runRetryingWrite((tx) async {
      final actor = await _authorization.requireScheduleManagementWithin(tx);
      final existing = await tx.query(localSchedulesTableName,
        where: 'workspace_id = ? AND owner_user_id = ? AND idempotency_prefix = ?',
        whereArgs: [actor.workspaceId, actor.userId, idempotencyPrefix], limit: 1);
      if (existing.isNotEmpty) {
        final row = existing.single;
        final sameDefinition = row['job_type'] == jobType &&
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

  Future<void> _setState(String id, String state) async {
    _transactions.ensureOpen();
    await _transactions.runRetryingWrite((tx) async {
      final actor = await _authorization.requireScheduleManagementWithin(tx);
      final rows = await tx.query(localSchedulesTableName,
          where: 'schedule_id = ? AND workspace_id = ? AND owner_user_id = ?',
          whereArgs: [id, actor.workspaceId, actor.userId], limit: 1);
      if (rows.isEmpty) throw const LocalScheduleException('SCHEDULE_NOT_FOUND');
      final current = rows.single['state'];
      if (current == 'COMPLETED' || current == 'CANCELLED') return;
      await tx.update(localSchedulesTableName, {
        'state': state,
        'updated_at_utc': _clock().toUtc().toIso8601String(),
      }, where: 'schedule_id = ? AND workspace_id = ? AND owner_user_id = ?',
          whereArgs: [id, actor.workspaceId, actor.userId]);
    });
  }

  /// Converts eligible occurrences to S078 durable jobs. Enqueue keys are
  /// stable per schedule and UTC occurrence, making crash/restart retries safe.
  Future<int> enqueueDue({int limit = 100}) async {
    _transactions.ensureOpen();
    if (limit < 1 || limit > 1000) throw ArgumentError.value(limit, 'limit');
    final now = _clock().toUtc();
    // Resolve the live owner before applying LIMIT so rows belonging to other
    // workspaces/users cannot hide eligible schedules or affect this actor's
    // foreground batch. Revalidate the actor inside each enqueue transaction.
    final dueRows = await _transactions.runReadTransaction((tx) async {
      final actor = await _authorization.requireScheduleManagementWithin(tx);
      return tx.query(
        localSchedulesTableName,
        where: "workspace_id = ? AND owner_user_id = ? AND state = 'ACTIVE' AND next_run_utc <= ?",
        whereArgs: [actor.workspaceId, actor.userId, now.toIso8601String()],
        orderBy: 'next_run_utc, schedule_id',
        limit: limit,
      );
    });
    var enqueued = 0;
    for (final row in dueRows) {
      final initial = _ScheduleRow.parse(row);
      final inserted = await _transactions.runRetryingWrite((tx) async {
        final actor = await _authorization.requireScheduleManagementWithin(tx);
        final fresh = await tx.query(localSchedulesTableName,
          where: "schedule_id = ? AND workspace_id = ? AND state = 'ACTIVE' AND next_run_utc <= ?",
          whereArgs: [initial.id, actor.workspaceId, now.toIso8601String()], limit: 1);
        if (fresh.isEmpty) return 0;
        final current = _ScheduleRow.parse(fresh.single);
        if (current.ownerUserId != actor.userId) return 0;
        await _authorization.authorizeScheduledExecutionWithin(tx,
          workspaceId: current.workspaceId, userId: current.ownerUserId,
          jobType: current.jobType);
        final occurrences = _dueOccurrences(current, now);
        for (final occurrence in occurrences) {
          final key = '${current.id}:${occurrence.toUtc().toIso8601String()}';
          await _jobQueue.enqueueWithin(tx,
            jobType: current.jobType,
            payload: current.payload,
            idempotencyKey: key,
          );
        }
        final advanced = occurrences.isEmpty
            ? _nextAfterMiss(current, now)
            : _afterOccurrences(current, occurrences.last, now, occurrences.length);
        final values = <String, Object?>{
          'enqueued_occurrences': current.enqueuedOccurrences + occurrences.length,
          'updated_at_utc': now.toIso8601String(),
        };
        if (advanced == null) {
          values['state'] = 'COMPLETED';
        } else {
          values['next_run_utc'] = advanced.toIso8601String();
        }
        final changed = await tx.update(localSchedulesTableName, values,
          where: "schedule_id = ? AND workspace_id = ? AND owner_user_id = ? AND state = 'ACTIVE' AND next_run_utc = ?",
          whereArgs: [current.id, actor.workspaceId, actor.userId,
            current.nextRunUtc.toIso8601String()]);
        if (changed != 1) {
          throw const LocalScheduleException('SCHEDULE_CHANGED');
        }
        return occurrences.length;
      });
      enqueued += inserted;
    }
    return enqueued;
  }

  List<DateTime> _dueOccurrences(_ScheduleRow s, DateTime now) {
    if (s.missedPolicy == LocalMissedRunPolicy.skip) {
      // No-grace rule: an occurrence executes only when the foreground pass
      // observes its exact scheduled instant. Any later instant is missed.
      return now.isAtSameMomentAs(s.nextRunUtc)
          ? [s.nextRunUtc]
          : const [];
    }
    final due = <DateTime>[];
    var cursor = s.nextRunUtc;
    final cap = s.missedPolicy == LocalMissedRunPolicy.runOnce ? 10000 : s.maxCatchUp;
    while (!cursor.isAfter(now) && due.length < cap &&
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
    _ScheduleRow s, DateTime last, DateTime now, int delivered,
  ) {
    if (s.enqueuedOccurrences + delivered >= s.maximumOccurrences) return null;
    var next = _next(s, last);
    if (s.missedPolicy == LocalMissedRunPolicy.skip) {
      next = s.nextRunUtc;
      while (next != null && !next.isAfter(now)) next = _next(s, next);
    } else if (s.missedPolicy == LocalMissedRunPolicy.runOnce) {
      while (next != null && !next.isAfter(now)) next = _next(s, next);
    }
    return next;
  }

  DateTime? _nextAfterMiss(_ScheduleRow s, DateTime now) {
    var next = s.nextRunUtc;
    var skipped = 0;
    final remaining = s.maximumOccurrences - s.enqueuedOccurrences;
    while (next != null && !next.isAfter(now) && skipped < remaining) {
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
      timeZoneId: s.timeZoneId, utc: previousUtc);
    if (previousLocal.isUtc) {
      throw const LocalScheduleException('SCHEDULE_TIME_ZONE_INVALID');
    }
    final date = DateTime(previousLocal.year, previousLocal.month,
        previousLocal.day + s.intervalDays!, s.hour!, s.minute!);
    final resolved = _timeZones.resolveLocal(timeZoneId: s.timeZoneId, local: date);
    if (!resolved.isUtc) {
      throw const LocalScheduleException('SCHEDULE_TIME_ZONE_INVALID');
    }
    return resolved;
  }

  static bool _validToken(String value, int max) => value.isNotEmpty &&
      value.length <= max && RegExp(r'^[A-Za-z0-9][A-Za-z0-9._:-]*$').hasMatch(value);

  static bool _validTimeZoneId(String value) => value.isNotEmpty &&
      value.length <= 100 &&
      RegExp(r'^[A-Za-z0-9_+-]+(?:/[A-Za-z0-9_+.-]+)*$').hasMatch(value);

  static String _policyToDb(LocalMissedRunPolicy policy) => switch (policy) {
    LocalMissedRunPolicy.skip => 'SKIP',
    LocalMissedRunPolicy.runOnce => 'RUN_ONCE',
    LocalMissedRunPolicy.catchUp => 'CATCH_UP',
  };
}

final class _ScheduleRow {
  const _ScheduleRow({required this.id, required this.workspaceId,
    required this.ownerUserId, required this.jobType, required this.payload,
    required this.timeZoneId, required this.nextRunUtc, required this.intervalDays,
    required this.hour, required this.minute, required this.maximumOccurrences,
    required this.enqueuedOccurrences, required this.missedPolicy,
    required this.maxCatchUp});

  final String id, workspaceId, ownerUserId, jobType, timeZoneId;
  final Map<String, Object?> payload;
  final DateTime nextRunUtc;
  final int? intervalDays, hour, minute;
  final int maximumOccurrences, enqueuedOccurrences, maxCatchUp;
  final LocalMissedRunPolicy missedPolicy;

  factory _ScheduleRow.parse(Map<String, Object?> row) {
    try {
      final value = jsonDecode(row['payload_json']! as String);
      if (value is! Map || value.keys.any((key) => key is! String)) throw const FormatException();
      final recurrence = row['interval_days'] != null;
      final policy = switch (row['missed_policy']) {
        'SKIP' => LocalMissedRunPolicy.skip,
        'RUN_ONCE' => LocalMissedRunPolicy.runOnce,
        'CATCH_UP' => LocalMissedRunPolicy.catchUp,
        _ => throw const FormatException(),
      };
      return _ScheduleRow(id: row['schedule_id']! as String,
        workspaceId: row['workspace_id']! as String,
        ownerUserId: row['owner_user_id']! as String,
        jobType: row['job_type']! as String,
        payload: Map<String, Object?>.unmodifiable(Map<String, Object?>.from(value)),
        timeZoneId: row['time_zone_id']! as String,
        nextRunUtc: DateTime.parse(row['next_run_utc']! as String).toUtc(),
        intervalDays: recurrence ? row['interval_days']! as int : null,
        hour: recurrence ? row['hour']! as int : null,
        minute: recurrence ? row['minute']! as int : null,
        maximumOccurrences: row['maximum_occurrences'] as int? ?? 1,
        enqueuedOccurrences: row['enqueued_occurrences']! as int,
        missedPolicy: policy, maxCatchUp: row['max_catch_up']! as int);
    } on Object {
      throw const LocalScheduleException('SCHEDULE_RECORD_INVALID');
    }
  }
}
