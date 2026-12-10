// S079 scheduler source regressions. NOT_RUN under D-W02-010.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_native_client/src/jobs/local_job_queue.dart';
import 'package:ventio_native_client/src/jobs/stage079_local_schedule.dart';
import 'package:ventio_native_client/src/local_data/local_store_transaction.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;

class _Auth
    implements LocalJobAuthorizationPort, LocalScheduleAuthorizationPort {
  bool allowed = true;
  String workspaceId = 'w1';
  String userId = 'u1';

  @override
  Future<LocalJobActor> requireQueuePermissionWithin(Transaction tx) async {
    if (!allowed) throw const LocalJobAuthorizationDenied();
    return LocalJobActor(workspaceId: workspaceId, userId: userId);
  }

  @override
  Future<void> reauthorizeWithin(Transaction tx, LocalDurableJob job) async {
    if (!allowed) throw const LocalJobAuthorizationDenied();
  }

  @override
  Future<LocalJobActor> requireScheduleManagementWithin(Transaction tx) async {
    if (!allowed) throw const LocalJobAuthorizationDenied();
    return LocalJobActor(workspaceId: workspaceId, userId: userId);
  }

  @override
  Future<void> authorizeScheduledExecutionWithin(
    Transaction tx, {
    required String workspaceId,
    required String userId,
    required String jobType,
  }) async {
    if (!allowed || workspaceId != this.workspaceId || userId != this.userId) {
      throw const LocalJobAuthorizationDenied();
    }
    if (!const {
      'fake.run',
      'workflow.transition',
      'report.scheduled',
    }.contains(jobType)) {
      throw const LocalScheduleException('SCHEDULE_JOB_TYPE_DENIED');
    }
  }
}

class _ZoneRules implements LocalScheduleTimeZoneRules {
  @override
  DateTime resolveLocal({required String timeZoneId, required DateTime local}) {
    if (timeZoneId != 'Test/Zone') {
      throw const LocalScheduleException('UNKNOWN_ZONE');
    }
    // The fixture models a fixed-offset zone; production must bind the IANA
    // implementation which defines gap and fold behavior in the contract.
    return DateTime.utc(
      local.year,
      local.month,
      local.day,
      local.hour,
      local.minute,
    );
  }

  @override
  DateTime toLocal({required String timeZoneId, required DateTime utc}) =>
      DateTime(utc.year, utc.month, utc.day, utc.hour, utc.minute);
}

class _NewYorkFixtureRules implements LocalScheduleTimeZoneRules {
  static final _start = DateTime.utc(2026, 3, 8, 7);
  static final _end = DateTime.utc(2026, 11, 1, 6);

  @override
  DateTime resolveLocal({required String timeZoneId, required DateTime local}) {
    if (timeZoneId != 'America/New_York') {
      throw const LocalScheduleException('UNKNOWN_ZONE');
    }
    // 2026 US spring gap: advance 02:xx to 03:xx; fold chooses first (DST) 01:xx.
    final gap =
        local.year == 2026 &&
        local.month == 3 &&
        local.day == 8 &&
        local.hour == 2;
    final adjusted = gap ? local.add(const Duration(hours: 1)) : local;
    final afterSpring = adjusted.isAfter(DateTime(2026, 3, 8, 2));
    final beforeFall = adjusted.isBefore(DateTime(2026, 11, 1, 1));
    final earlyFold =
        local.year == 2026 &&
        local.month == 11 &&
        local.day == 1 &&
        local.hour == 1;
    final daylight = afterSpring && (beforeFall || earlyFold);
    return DateTime.utc(
      adjusted.year,
      adjusted.month,
      adjusted.day,
      adjusted.hour,
      adjusted.minute,
    ).add(Duration(hours: daylight ? 4 : 5));
  }

  @override
  DateTime toLocal({required String timeZoneId, required DateTime utc}) {
    if (timeZoneId != 'America/New_York') {
      throw const LocalScheduleException('UNKNOWN_ZONE');
    }
    final daylight = !utc.isBefore(_start) && utc.isBefore(_end);
    final wall = utc.subtract(Duration(hours: daylight ? 4 : 5));
    return DateTime(wall.year, wall.month, wall.day, wall.hour, wall.minute);
  }
}

class _Handler implements LocalJobHandler {
  const _Handler({this.failOnce = false});

  final bool failOnce;

  @override
  Future<void> executeWithin(
    Transaction tx,
    LocalDurableJob job, {
    required String idempotencyKey,
  }) async {
    if (failOnce) {
      throw const LocalJobHandlerFailure('TEMPORARY', retryable: true);
    }
  }
}

void main() {
  setUpAll(sqfliteFfiInit);

  test(
    'S079-SCHEDULE-01 persists one-time schedules and deduplicates restart enqueue',
    () async {
      final dir = await Directory.systemTemp.createTemp('s079-schedule-');
      final path = '${dir.path}${Platform.pathSeparator}db.sqlite';
      final db = await databaseFactoryFfi.openDatabase(path);
      final transactions = LocalStoreTransactionCoordinator(db, path);
      await LocalJobQueue.createTable(db);
      await LocalScheduleService.createTable(db);
      final auth = _Auth();
      var now = DateTime.utc(2026, 12, 6, 12);
      var id = 0;
      final queue = LocalJobQueue(
        transactions: transactions,
        authorization: auth,
        handlers: const {'fake.run': _Handler()},
        newId: () => 'job_${++id}',
        clock: () => now,
      );
      final service = LocalScheduleService(
        transactions: transactions,
        authorization: auth,
        timeZones: _ZoneRules(),
        jobQueue: queue,
        newId: () => 'schedule_${++id}',
        clock: () => now,
      );
      await expectLater(
        service.create(
          jobType: 'unsupported.run',
          payload: const {},
          idempotencyPrefix: 'unsupported',
          timeZoneId: 'Test/Zone',
          firstOccurrenceLocal: DateTime(2026, 12, 6, 12),
          missedRunPolicy: LocalMissedRunPolicy.runOnce,
        ),
        throwsA(
          isA<LocalScheduleException>().having(
            (error) => error.code,
            'code',
            'SCHEDULE_JOB_TYPE_DENIED',
          ),
        ),
      );
      addTearDown(() async {
        await transactions.close();
        await dir.delete(recursive: true);
      });

      final scheduleId = await service.create(
        jobType: 'fake.run',
        payload: const {'x': 1},
        idempotencyPrefix: 'fixture',
        timeZoneId: 'Test/Zone',
        firstOccurrenceLocal: DateTime(2026, 12, 6, 11),
        missedRunPolicy: LocalMissedRunPolicy.runOnce,
      );
      expect(await service.enqueueDue(), 1);
      expect(await service.enqueueDue(), 0);
      expect(
        (await queue.list())
            .where((job) => job.idempotencyKey.startsWith(scheduleId))
            .length,
        1,
      );
      final occurrenceProofs = await db.query(
        localScheduleOccurrencesTableName,
        where: 'schedule_id = ?',
        whereArgs: [scheduleId],
      );
      expect(occurrenceProofs, hasLength(1));
      expect(occurrenceProofs.single['execution_user_id'], 'u1');
      expect(occurrenceProofs.single['event_id'], startsWith('$scheduleId:'));
    },
  );

  test(
    'S079-SCHEDULE-02 bounded recurrence honors pause, resume, and missed-run policy',
    () async {
      final dir = await Directory.systemTemp.createTemp('s079-pause-');
      final path = '${dir.path}${Platform.pathSeparator}db.sqlite';
      final db = await databaseFactoryFfi.openDatabase(path);
      final transactions = LocalStoreTransactionCoordinator(db, path);
      await LocalJobQueue.createTable(db);
      await LocalScheduleService.createTable(db);
      final auth = _Auth();
      var now = DateTime.utc(2026, 12, 6, 12);
      var id = 0;
      final queue = LocalJobQueue(
        transactions: transactions,
        authorization: auth,
        handlers: const {'fake.run': _Handler()},
        newId: () => 'job_${++id}',
        clock: () => now,
      );
      final service = LocalScheduleService(
        transactions: transactions,
        authorization: auth,
        timeZones: _ZoneRules(),
        jobQueue: queue,
        newId: () => 'schedule_${++id}',
        clock: () => now,
      );
      addTearDown(() async {
        await transactions.close();
        await dir.delete(recursive: true);
      });

      final scheduleId = await service.create(
        jobType: 'fake.run',
        payload: const {},
        idempotencyPrefix: 'daily',
        timeZoneId: 'Test/Zone',
        firstOccurrenceLocal: DateTime(2026, 12, 6, 8),
        missedRunPolicy: LocalMissedRunPolicy.catchUp,
        maxCatchUp: 2,
        recurrence: const LocalScheduleRecurrence(
          intervalDays: 1,
          hour: 8,
          minute: 0,
          maximumOccurrences: 4,
        ),
      );
      await service.pause(scheduleId);
      expect(await service.enqueueDue(), 0);
      await service.resume(scheduleId);
      expect(await service.enqueueDue(), 1);
      expect((await queue.list()).single.idempotencyKey, contains(scheduleId));
    },
  );

  test(
    'S079-SCHEDULE-03 queue insert rolls back with schedule advancement',
    () async {
      final dir = await Directory.systemTemp.createTemp('s079-atomic-');
      final path = '${dir.path}${Platform.pathSeparator}db.sqlite';
      final db = await databaseFactoryFfi.openDatabase(path);
      final transactions = LocalStoreTransactionCoordinator(db, path);
      await LocalJobQueue.createTable(db);
      await LocalScheduleService.createTable(db);
      final auth = _Auth();
      var now = DateTime.utc(2026, 12, 6, 12);
      var id = 0;
      final queue = LocalJobQueue(
        transactions: transactions,
        authorization: auth,
        handlers: const {'fake.run': _Handler()},
        newId: () => 'job_${++id}',
        clock: () => now,
      );
      final service = LocalScheduleService(
        transactions: transactions,
        authorization: auth,
        timeZones: _ZoneRules(),
        jobQueue: queue,
        newId: () => 'schedule_${++id}',
        clock: () => now,
      );
      addTearDown(() async {
        await transactions.close();
        await dir.delete(recursive: true);
      });
      final scheduleId = await service.create(
        jobType: 'fake.run',
        payload: const {},
        idempotencyPrefix: 'atomic',
        timeZoneId: 'Test/Zone',
        firstOccurrenceLocal: DateTime(2026, 12, 6, 11),
        missedRunPolicy: LocalMissedRunPolicy.runOnce,
      );
      await db.execute('''CREATE TRIGGER reject_schedule_advance
      BEFORE UPDATE ON $localSchedulesTableName
      BEGIN SELECT RAISE(ABORT, 'fixture rollback'); END''');

      await expectLater(service.enqueueDue(), throwsA(isA<Object>()));
      expect(
        await queue.list(),
        isEmpty,
        reason: 'S078 enqueueWithin must share the schedule transaction',
      );
      expect(
        (await db.query(
          localSchedulesTableName,
          where: 'schedule_id = ?',
          whereArgs: [scheduleId],
        )).single['state'],
        'ACTIVE',
      );

      await db.execute('DROP TRIGGER reject_schedule_advance');
      expect(await service.enqueueDue(), 1);
      expect(await queue.list(), hasLength(1));
    },
  );

  test(
    'S079-SCHEDULE-04 daily wall-clock recurrence crosses DST without shifting local hour',
    () async {
      final dir = await Directory.systemTemp.createTemp('s079-dst-');
      final path = '${dir.path}${Platform.pathSeparator}db.sqlite';
      final db = await databaseFactoryFfi.openDatabase(path);
      final transactions = LocalStoreTransactionCoordinator(db, path);
      await LocalJobQueue.createTable(db);
      await LocalScheduleService.createTable(db);
      final auth = _Auth();
      var now = DateTime.utc(2026, 3, 8, 13);
      var id = 0;
      final queue = LocalJobQueue(
        transactions: transactions,
        authorization: auth,
        handlers: const {'fake.run': _Handler()},
        newId: () => 'job_${++id}',
        clock: () => now,
      );
      final service = LocalScheduleService(
        transactions: transactions,
        authorization: auth,
        timeZones: _NewYorkFixtureRules(),
        jobQueue: queue,
        newId: () => 'schedule_${++id}',
        clock: () => now,
      );
      addTearDown(() async {
        await transactions.close();
        await dir.delete(recursive: true);
      });
      await service.create(
        jobType: 'fake.run',
        payload: const {},
        idempotencyPrefix: 'dst',
        timeZoneId: 'America/New_York',
        firstOccurrenceLocal: DateTime(2026, 3, 7, 8),
        missedRunPolicy: LocalMissedRunPolicy.catchUp,
        maxCatchUp: 2,
        recurrence: const LocalScheduleRecurrence(
          intervalDays: 1,
          hour: 8,
          minute: 0,
          maximumOccurrences: 4,
        ),
      );
      expect(await service.enqueueDue(), 2);
      final keys = (await queue.list())
          .map((job) => job.idempotencyKey)
          .toList();
      expect(keys.any((key) => key.contains('2026-03-07T13:00:00')), isTrue);
      expect(keys.any((key) => key.contains('2026-03-08T12:00:00')), isTrue);
      expect(
        _NewYorkFixtureRules().resolveLocal(
          timeZoneId: 'America/New_York',
          local: DateTime(2026, 3, 8, 2, 30),
        ),
        DateTime.utc(2026, 3, 8, 7, 30),
      );
      expect(
        _NewYorkFixtureRules().resolveLocal(
          timeZoneId: 'America/New_York',
          local: DateTime(2026, 11, 1, 1, 30),
        ),
        DateTime.utc(2026, 11, 1, 5, 30),
      );
      expect(
        _NewYorkFixtureRules()
            .toLocal(
              timeZoneId: 'America/New_York',
              utc: DateTime.utc(2026, 3, 8, 12),
            )
            .isUtc,
        isFalse,
      );
    },
  );

  test(
    'S079-SCHEDULE-05 bounds catch-up and stays stable through clock rollback and job retry',
    () async {
      final dir = await Directory.systemTemp.createTemp('s079-rollback-');
      final path = '${dir.path}${Platform.pathSeparator}db.sqlite';
      final db = await databaseFactoryFfi.openDatabase(path);
      final transactions = LocalStoreTransactionCoordinator(db, path);
      await LocalJobQueue.createTable(db);
      await LocalScheduleService.createTable(db);
      final auth = _Auth();
      var now = DateTime.utc(2026, 12, 6, 12);
      var id = 0;
      final queue = LocalJobQueue(
        transactions: transactions,
        authorization: auth,
        handlers: const {'fake.run': _Handler(failOnce: true)},
        newId: () => 'job_${++id}',
        clock: () => now,
      );
      final service = LocalScheduleService(
        transactions: transactions,
        authorization: auth,
        timeZones: _ZoneRules(),
        jobQueue: queue,
        newId: () => 'schedule_${++id}',
        clock: () => now,
      );
      addTearDown(() async {
        await transactions.close();
        await dir.delete(recursive: true);
      });
      await service.create(
        jobType: 'fake.run',
        payload: const {},
        idempotencyPrefix: 'bounded',
        timeZoneId: 'Test/Zone',
        firstOccurrenceLocal: DateTime(2026, 12, 1, 8),
        missedRunPolicy: LocalMissedRunPolicy.catchUp,
        maxCatchUp: 2,
        recurrence: const LocalScheduleRecurrence(
          intervalDays: 1,
          hour: 8,
          minute: 0,
          maximumOccurrences: 10,
        ),
      );
      expect(
        await service.enqueueDue(),
        2,
        reason: 'a single foreground pass may enqueue at most maxCatchUp',
      );
      expect(
        await queue.runNext(workerId: 'foreground'),
        LocalJobRunResult.retryScheduled,
      );
      final beforeRollback = (await queue.list())
          .map((job) => job.idempotencyKey)
          .toList();
      now = DateTime.utc(2026, 12, 2, 7);
      expect(
        await service.enqueueDue(),
        0,
        reason:
            'moving the clock backwards must not rewind the persisted cursor',
      );
      expect(
        (await queue.list()).map((job) => job.idempotencyKey).toList(),
        beforeRollback,
      );
    },
  );

  test(
    'S079-SCHEDULE-06 reuses identical idempotency keys and rejects changed definitions',
    () async {
      final dir = await Directory.systemTemp.createTemp('s079-idempotency-');
      final path = '${dir.path}${Platform.pathSeparator}db.sqlite';
      final db = await databaseFactoryFfi.openDatabase(path);
      final transactions = LocalStoreTransactionCoordinator(db, path);
      await LocalJobQueue.createTable(db);
      await LocalScheduleService.createTable(db);
      final auth = _Auth();
      final now = DateTime.utc(2026, 12, 6, 12);
      var id = 0;
      final queue = LocalJobQueue(
        transactions: transactions,
        authorization: auth,
        handlers: const {'fake.run': _Handler()},
        newId: () => 'job_${++id}',
        clock: () => now,
      );
      final service = LocalScheduleService(
        transactions: transactions,
        authorization: auth,
        timeZones: _ZoneRules(),
        jobQueue: queue,
        newId: () => 'schedule_${++id}',
        clock: () => now,
      );
      addTearDown(() async {
        await transactions.close();
        await dir.delete(recursive: true);
      });
      Future<String> create(Object? value) => service.create(
        jobType: 'fake.run',
        payload: {'value': value},
        idempotencyPrefix: 'same-key',
        timeZoneId: 'Test/Zone',
        firstOccurrenceLocal: DateTime(2026, 12, 5, 9),
        missedRunPolicy: LocalMissedRunPolicy.runOnce,
      );
      final first = await create(1);
      expect(await create(1), first);
      expect(await service.enqueueDue(), 1);
      expect(
        await create(1),
        first,
        reason:
            'an advanced cursor is mutable delivery state, not an idempotency conflict',
      );
      await expectLater(
        create(2),
        throwsA(
          isA<LocalScheduleException>().having(
            (error) => error.code,
            'code',
            'SCHEDULE_IDEMPOTENCY_CONFLICT',
          ),
        ),
      );
    },
  );
  test(
    'S079-SCHEDULE-07 scopes due rows to the live actor before applying limit',
    () async {
      final dir = await Directory.systemTemp.createTemp(
        's079-scope-before-limit-',
      );
      final path = '${dir.path}${Platform.pathSeparator}db.sqlite';
      final db = await databaseFactoryFfi.openDatabase(path);
      final transactions = LocalStoreTransactionCoordinator(db, path);
      await LocalJobQueue.createTable(db);
      await LocalScheduleService.createTable(db);
      final auth = _Auth();
      final now = DateTime.utc(2026, 12, 6, 12);
      var id = 0;
      final queue = LocalJobQueue(
        transactions: transactions,
        authorization: auth,
        handlers: const {'fake.run': _Handler()},
        newId: () => 'job_${++id}',
        clock: () => now,
      );
      final service = LocalScheduleService(
        transactions: transactions,
        authorization: auth,
        timeZones: _ZoneRules(),
        jobQueue: queue,
        newId: () => 'schedule_${++id}',
        clock: () => now,
      );
      addTearDown(() async {
        await transactions.close();
        await dir.delete(recursive: true);
      });

      auth.workspaceId = 'w2';
      auth.userId = 'u2';
      await service.create(
        jobType: 'fake.run',
        payload: const {},
        idempotencyPrefix: 'foreign',
        timeZoneId: 'Test/Zone',
        firstOccurrenceLocal: DateTime(2026, 12, 6, 8),
        missedRunPolicy: LocalMissedRunPolicy.runOnce,
      );
      auth.workspaceId = 'w1';
      auth.userId = 'u1';
      await service.create(
        jobType: 'fake.run',
        payload: const {},
        idempotencyPrefix: 'owned',
        timeZoneId: 'Test/Zone',
        firstOccurrenceLocal: DateTime(2026, 12, 6, 9),
        missedRunPolicy: LocalMissedRunPolicy.runOnce,
      );

      expect(
        await service.enqueueDue(limit: 1),
        1,
        reason:
            'an older foreign row must not consume the actor-scoped batch limit',
      );
      final jobs = await queue.list();
      expect(jobs, hasLength(1));
      expect(jobs.single.idempotencyKey, startsWith('schedule_'));
    },
  );

  test(
    'S079-SCHEDULE-08 SKIP executes through the inclusive 60-second grace',
    () async {
      final dir = await Directory.systemTemp.createTemp('s079-skip-exact-');
      final path = '${dir.path}${Platform.pathSeparator}db.sqlite';
      final db = await databaseFactoryFfi.openDatabase(path);
      final transactions = LocalStoreTransactionCoordinator(db, path);
      await LocalJobQueue.createTable(db);
      await LocalScheduleService.createTable(db);
      final auth = _Auth();
      var now = DateTime.utc(2026, 12, 6, 12);
      var id = 0;
      final queue = LocalJobQueue(
        transactions: transactions,
        authorization: auth,
        handlers: const {'fake.run': _Handler()},
        newId: () => 'job_${++id}',
        clock: () => now,
      );
      final service = LocalScheduleService(
        transactions: transactions,
        authorization: auth,
        timeZones: _ZoneRules(),
        jobQueue: queue,
        newId: () => 'schedule_${++id}',
        clock: () => now,
      );
      addTearDown(() async {
        await transactions.close();
        await dir.delete(recursive: true);
      });

      Future<void> createAt(String key) async {
        await service.create(
          jobType: 'fake.run',
          payload: const {},
          idempotencyPrefix: key,
          timeZoneId: 'Test/Zone',
          firstOccurrenceLocal: DateTime(2026, 12, 6, 12),
          missedRunPolicy: LocalMissedRunPolicy.skip,
        );
      }

      await createAt('skip-exact');
      expect(await service.enqueueDue(), 1, reason: 'exactly due is eligible');

      now = DateTime.utc(2026, 12, 6, 12, 0, 30);
      await createAt('skip-within');
      expect(await service.enqueueDue(), 1, reason: 'inside grace is eligible');

      now = DateTime.utc(2026, 12, 6, 12, 1);
      await createAt('skip-boundary');
      expect(
        await service.enqueueDue(),
        1,
        reason: 'the 60-second boundary is inclusive',
      );

      now = DateTime.utc(2026, 12, 6, 12, 1, 1);
      await createAt('skip-outside');
      expect(
        await service.enqueueDue(),
        0,
        reason: 'one second outside grace is missed',
      );
      expect((await queue.list()), hasLength(3));
    },
  );

  test(
    'S079-SCHEDULE-09 SKIP advances past missed occurrences without enqueue',
    () async {
      final dir = await Directory.systemTemp.createTemp('s079-skip-missed-');
      final path = '${dir.path}${Platform.pathSeparator}db.sqlite';
      final db = await databaseFactoryFfi.openDatabase(path);
      final transactions = LocalStoreTransactionCoordinator(db, path);
      await LocalJobQueue.createTable(db);
      await LocalScheduleService.createTable(db);
      final auth = _Auth();
      var now = DateTime.utc(2026, 12, 6, 12);
      var id = 0;
      final queue = LocalJobQueue(
        transactions: transactions,
        authorization: auth,
        handlers: const {'fake.run': _Handler()},
        newId: () => 'job_${++id}',
        clock: () => now,
      );
      final service = LocalScheduleService(
        transactions: transactions,
        authorization: auth,
        timeZones: _ZoneRules(),
        jobQueue: queue,
        newId: () => 'schedule_${++id}',
        clock: () => now,
      );
      addTearDown(() async {
        await transactions.close();
        await dir.delete(recursive: true);
      });

      await service.create(
        jobType: 'fake.run',
        payload: const {},
        idempotencyPrefix: 'skip-missed',
        timeZoneId: 'Test/Zone',
        firstOccurrenceLocal: DateTime(2026, 12, 4, 8),
        missedRunPolicy: LocalMissedRunPolicy.skip,
        recurrence: const LocalScheduleRecurrence(
          intervalDays: 1,
          hour: 8,
          minute: 0,
          maximumOccurrences: 5,
        ),
      );
      expect(await service.enqueueDue(), 0);
      expect(await queue.list(), isEmpty);
      final rows = await db.query(localSchedulesTableName);
      expect(
        rows.single['next_run_utc'],
        DateTime.utc(2026, 12, 7, 8).toIso8601String(),
      );
      expect(rows.single['state'], 'ACTIVE');
      now = DateTime.utc(2026, 12, 4, 7);
      expect(
        await service.enqueueDue(),
        0,
        reason: 'clock rollback cannot rewind the persisted schedule cursor',
      );
      final afterRollback = await db.query(localSchedulesTableName);
      expect(
        afterRollback.single['next_run_utc'],
        DateTime.utc(2026, 12, 7, 8).toIso8601String(),
      );
    },
  );

  test(
    'S079-SCHEDULE-10 IANA rules resolve DST gaps and overlaps deterministically',
    () {
      tzdata.initializeTimeZones();
      const rules = IanaLocalScheduleTimeZoneRules();
      expect(
        rules.resolveLocal(
          timeZoneId: 'America/New_York',
          local: DateTime(2026, 3, 8, 2, 30),
        ),
        DateTime.utc(2026, 3, 8, 7),
        reason:
            'gap times advance to the first valid wall-clock minute (03:00)',
      );
      expect(
        rules.resolveLocal(
          timeZoneId: 'America/New_York',
          local: DateTime(2026, 11, 1, 1, 30),
        ),
        DateTime.utc(2026, 11, 1, 5, 30),
        reason: 'overlap times select the earlier UTC instant',
      );
      final localAfterGap = rules.toLocal(
        timeZoneId: 'America/New_York',
        utc: DateTime.utc(2026, 3, 8, 7),
      );
      expect(
        [
          localAfterGap.year,
          localAfterGap.month,
          localAfterGap.day,
          localAfterGap.hour,
          localAfterGap.minute,
        ],
        [2026, 3, 8, 3, 0],
      );
      expect(localAfterGap.isUtc, isFalse);
      expect(
        () => rules.resolveLocal(
          timeZoneId: 'Not/A_Real_Zone',
          local: DateTime(2026, 1, 1),
        ),
        throwsA(isA<LocalScheduleException>()),
      );
    },
  );

  test(
    'S079-SCHEDULE-11 listOwned scopes before limit and omits payload data',
    () async {
      final dir = await Directory.systemTemp.createTemp('s079-list-owned-');
      final path = '${dir.path}${Platform.pathSeparator}db.sqlite';
      final db = await databaseFactoryFfi.openDatabase(path);
      final transactions = LocalStoreTransactionCoordinator(db, path);
      await LocalJobQueue.createTable(db);
      await LocalScheduleService.createTable(db);
      final auth = _Auth();
      final now = DateTime.utc(2026, 12, 6, 12);
      var id = 0;
      final queue = LocalJobQueue(
        transactions: transactions,
        authorization: auth,
        handlers: const {'fake.run': _Handler()},
        newId: () => 'job_${++id}',
        clock: () => now,
      );
      final service = LocalScheduleService(
        transactions: transactions,
        authorization: auth,
        timeZones: _ZoneRules(),
        jobQueue: queue,
        newId: () => 'schedule_${++id}',
        clock: () => now,
      );
      addTearDown(() async {
        await transactions.close();
        await dir.delete(recursive: true);
      });

      auth.workspaceId = 'w2';
      auth.userId = 'u2';
      await service.create(
        jobType: 'fake.run',
        payload: const {'secret': 'foreign'},
        idempotencyPrefix: 'foreign-list',
        timeZoneId: 'Test/Zone',
        firstOccurrenceLocal: DateTime(2026, 12, 6, 8),
        missedRunPolicy: LocalMissedRunPolicy.runOnce,
      );
      auth.workspaceId = 'w1';
      auth.userId = 'u1';
      final ownedId = await service.create(
        jobType: 'fake.run',
        payload: const {'secret': 'owned'},
        idempotencyPrefix: 'owned-list',
        timeZoneId: 'Test/Zone',
        firstOccurrenceLocal: DateTime(2026, 12, 6, 9),
        missedRunPolicy: LocalMissedRunPolicy.runOnce,
      );

      final visible = await service.listOwned(limit: 1);
      expect(visible, hasLength(1));
      expect(visible.single.scheduleId, ownedId);
      expect(visible.single.jobType, 'fake.run');
      expect(visible.single.state, LocalScheduleState.active);
      await expectLater(service.listOwned(limit: 1001), throwsArgumentError);
    },
  );

  test(
    'S079-SCHEDULE-12 workflow transition payload binds the durable occurrence id',
    () async {
      final dir = await Directory.systemTemp.createTemp(
        's079-workflow-payload-',
      );
      final path = '${dir.path}${Platform.pathSeparator}db.sqlite';
      final db = await databaseFactoryFfi.openDatabase(path);
      final transactions = LocalStoreTransactionCoordinator(db, path);
      await LocalJobQueue.createTable(db);
      await LocalScheduleService.createTable(db);
      final auth = _Auth();
      final now = DateTime.utc(2026, 12, 6, 12);
      var id = 0;
      final queue = LocalJobQueue(
        transactions: transactions,
        authorization: auth,
        handlers: const {
          'workflow.transition': _Handler(),
          'report.scheduled': _Handler(),
        },
        newId: () => 'job_${++id}',
        clock: () => now,
      );
      final service = LocalScheduleService(
        transactions: transactions,
        authorization: auth,
        timeZones: _ZoneRules(),
        jobQueue: queue,
        newId: () => 'schedule_${++id}',
        clock: () => now,
      );
      addTearDown(() async {
        await transactions.close();
        await dir.delete(recursive: true);
      });

      final scheduleId = await service.create(
        jobType: 'workflow.transition',
        payload: const {
          'instanceId': 'instance_1',
          'transitionId': 'approve',
          'expectedRevision': 2,
        },
        idempotencyPrefix: 'workflow-once',
        timeZoneId: 'Test/Zone',
        firstOccurrenceLocal: DateTime(2026, 12, 6, 12),
        missedRunPolicy: LocalMissedRunPolicy.runOnce,
      );
      expect(await service.enqueueDue(), 1);
      final job = (await queue.list()).single;
      expect(job.idempotencyKey, startsWith('$scheduleId:'));
      expect(job.payload['eventId'], job.idempotencyKey);
      expect(job.payload['occurredAtUtc'], now.toIso8601String());

      final reportScheduleId = await service.create(
        jobType: 'report.scheduled',
        payload: const {'reportId': 'monthly_summary'},
        idempotencyPrefix: 'report-once',
        timeZoneId: 'Test/Zone',
        firstOccurrenceLocal: DateTime(2026, 12, 6, 12),
        missedRunPolicy: LocalMissedRunPolicy.runOnce,
      );
      expect(await service.enqueueDue(), 1);
      final reportJob = (await queue.list()).singleWhere(
        (item) => item.jobType == 'report.scheduled',
      );
      expect(reportJob.payload['scheduleId'], reportScheduleId);
      expect(reportJob.payload['eventId'], reportJob.idempotencyKey);
      expect(reportJob.payload['occurredAtUtc'], now.toIso8601String());

      await expectLater(
        service.create(
          jobType: 'workflow.transition',
          payload: const {
            'instanceId': 'instance_1',
            'transitionId': 'approve',
            'expectedRevision': 2,
            'eventId': 'caller-forged-id',
          },
          idempotencyPrefix: 'workflow-invalid',
          timeZoneId: 'Test/Zone',
          firstOccurrenceLocal: DateTime(2026, 12, 6, 12),
          missedRunPolicy: LocalMissedRunPolicy.runOnce,
        ),
        throwsA(isA<LocalScheduleException>()),
      );
    },
  );

  test(
    'S079-R02-ISOLATION01 quarantines one poisoned due entry and continues bounded progress',
    () async {
      final dir = await Directory.systemTemp.createTemp('s079-r02-poison-');
      final path = '${dir.path}${Platform.pathSeparator}db.sqlite';
      final db = await databaseFactoryFfi.openDatabase(path);
      final transactions = LocalStoreTransactionCoordinator(db, path);
      await LocalJobQueue.createTable(db);
      await LocalScheduleService.createTable(db);
      final auth = _Auth();
      final now = DateTime.utc(2026, 12, 6, 12);
      var id = 0;
      final queue = LocalJobQueue(
        transactions: transactions,
        authorization: auth,
        handlers: const {'fake.run': _Handler()},
        newId: () => 'job_${++id}',
        clock: () => now,
      );
      final service = LocalScheduleService(
        transactions: transactions,
        authorization: auth,
        timeZones: _ZoneRules(),
        jobQueue: queue,
        newId: () => 'schedule_${++id}',
        clock: () => now,
      );
      addTearDown(() async {
        await transactions.close();
        await dir.delete(recursive: true);
      });
      final validId = await service.create(
        jobType: 'fake.run',
        payload: const {'value': 'valid'},
        idempotencyPrefix: 'valid-after-poison',
        timeZoneId: 'Test/Zone',
        firstOccurrenceLocal: DateTime(2026, 12, 6, 12),
        missedRunPolicy: LocalMissedRunPolicy.runOnce,
      );
      const poisonedNextRun = '2026-12-06T11:00:00.000Z';
      await db.insert(localSchedulesTableName, {
        'schedule_id': 'schedule_poison',
        'workspace_id': 'w1',
        'owner_user_id': 'u1',
        'job_type': 'unknown.handler',
        'payload_json': '{}',
        'idempotency_prefix': 'poisoned',
        'time_zone_id': 'Test/Zone',
        'start_local': '2026-12-06T11:00:00.000',
        'next_run_utc': poisonedNextRun,
        'interval_days': null,
        'hour': null,
        'minute': null,
        'maximum_occurrences': null,
        'enqueued_occurrences': 0,
        'missed_policy': 'RUN_ONCE',
        'max_catch_up': 1,
        'state': 'ACTIVE',
        'created_at_utc': now.toIso8601String(),
        'updated_at_utc': now.toIso8601String(),
      });

      expect(await service.enqueueDue(limit: 10), 1);
      final poisoned = (await db.query(
        localSchedulesTableName,
        where: 'schedule_id = ?',
        whereArgs: const ['schedule_poison'],
      )).single;
      expect(poisoned['state'], 'PAUSED');
      expect(poisoned['last_error_code'], 'SCHEDULE_JOB_TYPE_DENIED');
      expect(poisoned['next_run_utc'], poisonedNextRun);
      expect((await queue.list()).single.idempotencyKey, startsWith(validId));
      final visible = await service.listOwned(limit: 10);
      expect(
        visible
            .singleWhere((entry) => entry.scheduleId == 'schedule_poison')
            .lastErrorCode,
        'SCHEDULE_JOB_TYPE_DENIED',
      );
    },
  );

  test(
    'S079-R02-SESSION01 stops a pass on revoked identity without advancing or pausing work',
    () async {
      final dir = await Directory.systemTemp.createTemp('s079-r02-session-');
      final path = '${dir.path}${Platform.pathSeparator}db.sqlite';
      final db = await databaseFactoryFfi.openDatabase(path);
      final transactions = LocalStoreTransactionCoordinator(db, path);
      await LocalJobQueue.createTable(db);
      await LocalScheduleService.createTable(db);
      final auth = _Auth();
      final now = DateTime.utc(2026, 12, 6, 12);
      var id = 0;
      final queue = LocalJobQueue(
        transactions: transactions,
        authorization: auth,
        handlers: const {'fake.run': _Handler()},
        newId: () => 'job_${++id}',
        clock: () => now,
      );
      final service = LocalScheduleService(
        transactions: transactions,
        authorization: auth,
        timeZones: _ZoneRules(),
        jobQueue: queue,
        newId: () => 'schedule_${++id}',
        clock: () => now,
      );
      addTearDown(() async {
        await transactions.close();
        await dir.delete(recursive: true);
      });
      final scheduleId = await service.create(
        jobType: 'fake.run',
        payload: const {},
        idempotencyPrefix: 'revoked-session',
        timeZoneId: 'Test/Zone',
        firstOccurrenceLocal: DateTime(2026, 12, 6, 12),
        missedRunPolicy: LocalMissedRunPolicy.runOnce,
      );
      auth.allowed = false;
      await expectLater(
        service.enqueueDue(),
        throwsA(
          isA<LocalScheduleException>().having(
            (error) => error.code,
            'code',
            'SCHEDULE_SESSION_REVOKED',
          ),
        ),
      );
      final row = (await db.query(
        localSchedulesTableName,
        where: 'schedule_id = ?',
        whereArgs: [scheduleId],
      )).single;
      expect(row['state'], 'ACTIVE');
      expect(row['enqueued_occurrences'], 0);
      // Queue API reads are correctly denied after revocation; inspect the
      // synthetic backing database to prove the failed pass enqueued nothing.
      expect(await db.query(localDurableJobsTableName), isEmpty);
    },
  );

  test(
    'S079-R02-QUEUEFULL01 pauses the schedule with its occurrence unchanged at queue capacity',
    () async {
      final dir = await Directory.systemTemp.createTemp('s079-r02-full-');
      final path = '${dir.path}${Platform.pathSeparator}db.sqlite';
      final db = await databaseFactoryFfi.openDatabase(path);
      final transactions = LocalStoreTransactionCoordinator(db, path);
      await LocalJobQueue.createTable(db);
      await LocalScheduleService.createTable(db);
      final auth = _Auth();
      final now = DateTime.utc(2026, 12, 6, 12);
      var id = 0;
      final queue = LocalJobQueue(
        transactions: transactions,
        authorization: auth,
        handlers: const {'fake.run': _Handler()},
        newId: () => 'job_${++id}',
        clock: () => now,
      );
      final service = LocalScheduleService(
        transactions: transactions,
        authorization: auth,
        timeZones: _ZoneRules(),
        jobQueue: queue,
        newId: () => 'schedule_${++id}',
        clock: () => now,
      );
      addTearDown(() async {
        await transactions.close();
        await dir.delete(recursive: true);
      });
      final scheduleId = await service.create(
        jobType: 'fake.run',
        payload: const {},
        idempotencyPrefix: 'queue-full',
        timeZoneId: 'Test/Zone',
        firstOccurrenceLocal: DateTime(2026, 12, 6, 12),
        missedRunPolicy: LocalMissedRunPolicy.runOnce,
      );
      final batch = db.batch();
      for (var index = 0; index < localJobMaximumPendingPerActor; index++) {
        batch.insert(localDurableJobsTableName, {
          'job_id': 'prefill_$index',
          'workspace_id': 'w1',
          'job_type': 'fake.run',
          'payload_json': '{}',
          'idempotency_key': 'prefill:$index',
          'execution_user_id': 'u1',
          'status': 'PENDING',
          'attempts': 0,
          'max_attempts': 3,
          'created_at_utc': now.toIso8601String(),
          'available_at_utc': now.toIso8601String(),
        });
      }
      await batch.commit(noResult: true);
      expect(await service.enqueueDue(), 0);
      final row = (await db.query(
        localSchedulesTableName,
        where: 'schedule_id = ?',
        whereArgs: [scheduleId],
      )).single;
      expect(row['state'], 'PAUSED');
      expect(row['last_error_code'], 'SCHEDULE_QUEUE_FULL');
      expect(row['enqueued_occurrences'], 0);
      expect(row['next_run_utc'], '2026-12-06T12:00:00.000Z');
    },
  );
}
