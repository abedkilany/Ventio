// S078 durable queue source regressions. NOT_RUN under D-W02-010.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common/sqlite_api.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_native_client/src/jobs/local_job_queue.dart';
import 'package:ventio_native_client/src/local_data/local_store_transaction.dart';

class _JobAuthorization implements LocalJobAuthorizationPort {
  bool denyExecution = false;

  @override
  Future<LocalJobActor> requireQueuePermissionWithin(
    Transaction transaction,
  ) async => const LocalJobActor(workspaceId: 'workspace_1', userId: 'user_1');

  @override
  Future<void> reauthorizeWithin(
    Transaction transaction,
    LocalDurableJob job,
  ) async {
    if (denyExecution ||
        job.workspaceId != 'workspace_1' ||
        job.executionUserId != 'user_1') {
      throw const LocalJobAuthorizationDenied();
    }
  }
}

class _JobHandler implements LocalJobHandler {
  bool failRetryably = false;
  bool failAfterEffect = false;

  @override
  Future<void> executeWithin(
    Transaction transaction,
    LocalDurableJob job, {
    required String idempotencyKey,
  }) async {
    if (failRetryably) {
      throw const LocalJobHandlerFailure('TEMPORARY_FAILURE', retryable: true);
    }
    await transaction.insert('job_effects', {
      'idempotency_key': idempotencyKey,
      'job_id': job.id,
    });
    if (failAfterEffect) {
      throw const LocalJobHandlerFailure('TEMPORARY_FAILURE', retryable: true);
    }
  }
}

void main() {
  setUpAll(sqfliteFfiInit);

  test('S078-QUEUE-01 deduplicates enqueue and commits effects with completion', () async {
    final directory = await Directory.systemTemp.createTemp('s078-jobs-');
    final path = '${directory.path}${Platform.pathSeparator}workspace.sqlite';
    final database = await databaseFactoryFfi.openDatabase(path);
    final transactions = LocalStoreTransactionCoordinator(database, path);
    await LocalJobQueue.createTable(database);
    await database.execute('''
      CREATE TABLE job_effects (
        idempotency_key TEXT PRIMARY KEY,
        job_id TEXT NOT NULL
      )
    ''');
    final authorization = _JobAuthorization();
    final handler = _JobHandler();
    var nextId = 0;
    final queue = LocalJobQueue(
      transactions: transactions,
      authorization: authorization,
      handlers: {'fake.apply': handler},
      newId: () => 'id_${++nextId}',
      clock: () => DateTime.utc(2026, 12, 6),
    );
    addTearDown(() async {
      await transactions.close();
      await directory.delete(recursive: true);
    });

    final first = await queue.enqueue(
      jobType: 'fake.apply',
      payload: const {'value': 'approved'},
      idempotencyKey: 'record:1:revision:2',
    );
    final duplicate = await queue.enqueue(
      jobType: 'fake.apply',
      payload: const {'value': 'approved'},
      idempotencyKey: 'record:1:revision:2',
    );
    expect(duplicate.id, first.id);
    expect(await queue.runNext(workerId: 'foreground_1'), LocalJobRunResult.completed);
    expect(await queue.runNext(workerId: 'foreground_1'), LocalJobRunResult.idle);
    expect(await database.query('job_effects'), hasLength(1));
    final jobs = await queue.list();
    expect(jobs.single.status, LocalJobStatus.completed);
    expect(jobs.single.attempts, 1);
  });

  test('S078-QUEUE-02 reclaims expired leases and bounds retries', () async {
    final directory = await Directory.systemTemp.createTemp('s078-reclaim-');
    final path = '${directory.path}${Platform.pathSeparator}workspace.sqlite';
    final database = await databaseFactoryFfi.openDatabase(path);
    final transactions = LocalStoreTransactionCoordinator(database, path);
    await LocalJobQueue.createTable(database);
    await database.execute('''
      CREATE TABLE job_effects (
        idempotency_key TEXT PRIMARY KEY,
        job_id TEXT NOT NULL
      )
    ''');
    final authorization = _JobAuthorization();
    final handler = _JobHandler();
    var now = DateTime.utc(2026, 12, 6, 12);
    var nextId = 0;
    final queue = LocalJobQueue(
      transactions: transactions,
      authorization: authorization,
      handlers: {'fake.apply': handler},
      newId: () => 'id_${++nextId}',
      clock: () => now,
    );
    addTearDown(() async {
      await transactions.close();
      await directory.delete(recursive: true);
    });
    await database.insert(localDurableJobsTableName, {
      'job_id': 'crashed_job',
      'workspace_id': 'workspace_1',
      'job_type': 'fake.apply',
      'payload_json': '{"value":"recover"}',
      'idempotency_key': 'recover:1',
      'execution_user_id': 'user_1',
      'status': 'LEASED',
      'attempts': 1,
      'max_attempts': 3,
      'created_at_utc': now.subtract(const Duration(minutes: 3)).toIso8601String(),
      'available_at_utc': now.subtract(const Duration(minutes: 3)).toIso8601String(),
      'lease_owner': 'old_worker',
      'lease_token': 'old_lease',
      'lease_expires_at_utc': now.subtract(const Duration(minutes: 1)).toIso8601String(),
    });
    expect(await queue.runNext(workerId: 'new_worker'), LocalJobRunResult.completed);

    handler.failRetryably = true;
    await queue.enqueue(
      jobType: 'fake.apply',
      payload: const {'value': 'retry'},
      idempotencyKey: 'retry:1',
      maxAttempts: 2,
    );
    expect(await queue.runNext(workerId: 'new_worker'), LocalJobRunResult.retryScheduled);
    now = now.add(const Duration(seconds: 6));
    expect(await queue.runNext(workerId: 'new_worker'), LocalJobRunResult.failed);
    final retry = (await queue.list()).singleWhere(
      (job) => job.idempotencyKey == 'retry:1',
    );
    expect(retry.status, LocalJobStatus.failed);
    expect(retry.attempts, 2);
  });

  test('S078-QUEUE-03 cancellation and live authorization prevent execution', () async {
    final directory = await Directory.systemTemp.createTemp('s078-auth-');
    final path = '${directory.path}${Platform.pathSeparator}workspace.sqlite';
    final database = await databaseFactoryFfi.openDatabase(path);
    final transactions = LocalStoreTransactionCoordinator(database, path);
    await LocalJobQueue.createTable(database);
    await database.execute('''
      CREATE TABLE job_effects (
        idempotency_key TEXT PRIMARY KEY,
        job_id TEXT NOT NULL
      )
    ''');
    final authorization = _JobAuthorization();
    final handler = _JobHandler();
    var nextId = 0;
    final queue = LocalJobQueue(
      transactions: transactions,
      authorization: authorization,
      handlers: {'fake.apply': handler},
      newId: () => 'id_${++nextId}',
      clock: () => DateTime.utc(2026, 12, 6),
    );
    addTearDown(() async {
      await transactions.close();
      await directory.delete(recursive: true);
    });

    final cancelled = await queue.enqueue(
      jobType: 'fake.apply',
      payload: const {'value': 'cancel'},
      idempotencyKey: 'cancel:1',
    );
    expect(await queue.cancel(cancelled.id), isTrue);
    expect(await queue.runNext(workerId: 'foreground_1'), LocalJobRunResult.idle);

    await queue.enqueue(
      jobType: 'fake.apply',
      payload: const {'value': 'revoked'},
      idempotencyKey: 'revoked:1',
    );
    authorization.denyExecution = true;
    expect(await queue.runNext(workerId: 'foreground_1'), LocalJobRunResult.failed);
    expect(await database.query('job_effects'), isEmpty);
  });

  test('S078-QUEUE-04 rejects unknown types, retry bounds, and oversized payloads', () async {
    final directory = await Directory.systemTemp.createTemp('s078-bounds-');
    final path = '${directory.path}${Platform.pathSeparator}workspace.sqlite';
    final database = await databaseFactoryFfi.openDatabase(path);
    final transactions = LocalStoreTransactionCoordinator(database, path);
    await LocalJobQueue.createTable(database);
    final queue = LocalJobQueue(
      transactions: transactions,
      authorization: _JobAuthorization(),
      handlers: {'fake.apply': _JobHandler()},
      newId: () => 'id_1',
      clock: () => DateTime.utc(2026, 12, 6),
    );
    addTearDown(() async {
      await transactions.close();
      await directory.delete(recursive: true);
    });

    expect(
      () => queue.enqueue(
        jobType: 'unknown.run',
        payload: const {},
        idempotencyKey: 'unknown:1',
      ),
      throwsA(isA<LocalJobQueueException>()),
    );
    expect(
      () => queue.enqueue(
        jobType: 'fake.apply',
        payload: const {},
        idempotencyKey: 'too_many:1',
        maxAttempts: localJobMaximumAttempts + 1,
      ),
      throwsA(isA<LocalJobQueueException>()),
    );
    expect(
      () => queue.enqueue(
        jobType: 'fake.apply',
        payload: {
          'large': List<String>.filled(localJobMaximumPayloadBytes, 'x').join(),
        },
        idempotencyKey: 'large:1',
      ),
      throwsA(isA<LocalJobQueueException>()),
    );
  });

  test('S078-QUEUE-05 rolls back handler effects when acknowledgement cannot commit', () async {
    final directory = await Directory.systemTemp.createTemp('s078-atomic-');
    final path = '${directory.path}${Platform.pathSeparator}workspace.sqlite';
    final database = await databaseFactoryFfi.openDatabase(path);
    final transactions = LocalStoreTransactionCoordinator(database, path);
    await LocalJobQueue.createTable(database);
    await database.execute('''
      CREATE TABLE job_effects (
        idempotency_key TEXT PRIMARY KEY,
        job_id TEXT NOT NULL
      )
    ''');
    final handler = _JobHandler()..failAfterEffect = true;
    final queue = LocalJobQueue(
      transactions: transactions,
      authorization: _JobAuthorization(),
      handlers: {'fake.apply': handler},
      newId: () => 'id_1',
      clock: () => DateTime.utc(2026, 12, 6),
    );
    addTearDown(() async {
      await transactions.close();
      await directory.delete(recursive: true);
    });

    await queue.enqueue(
      jobType: 'fake.apply',
      payload: const {'value': 'atomic'},
      idempotencyKey: 'atomic:1',
      maxAttempts: 1,
    );
    expect(await queue.runNext(workerId: 'foreground_1'), LocalJobRunResult.failed);
    expect(await database.query('job_effects'), isEmpty);
    expect((await queue.list()).single.status, LocalJobStatus.failed);
  });
}
