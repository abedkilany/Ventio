import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common/sqlite_api.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_native_client/src/local_data/local_store_contracts.dart';
import 'package:ventio_native_client/src/notifications/stage081_local_notification_models.dart';
import 'package:ventio_native_client/src/notifications/stage081_local_notification_repository.dart';

void main() {
  late Database database;
  late _TestAuthorization authorization;
  late _TestTransactions transactions;
  late Stage081LocalNotificationRepository repository;
  var now = DateTime.utc(2026, 1, 1, 12);
  var nextNotificationId = 0;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    database = await databaseFactoryFfiNoIsolate.openDatabase(
      inMemoryDatabasePath,
    );
    await Stage081LocalNotificationRepository.createSchema(database);
    authorization = _TestAuthorization();
    transactions = _TestTransactions(database);
    repository = Stage081LocalNotificationRepository(
      transactions: transactions,
      authorization: authorization,
      clock: () => now,
      idGenerator: () => 'notification-${nextNotificationId++}',
    );
  });

  tearDown(() => database.close());

  test('deduplicates events and rechecks target access before inbox display', () async {
    final target = _target();
    final first = await repository.trigger(
      workspaceId: 'workspace-1',
      recipientUserId: 'user-1',
      producerEventId: 'event-42',
      producerKind: 'record.lifecycle',
      deduplicationKey: 'event-42',
      kind: 'record.updated',
      target: target,
    );
    final retry = await repository.trigger(
      workspaceId: 'workspace-1',
      recipientUserId: 'user-1',
      producerEventId: 'event-42',
      producerKind: 'record.lifecycle',
      deduplicationKey: 'event-42',
      kind: 'record.updated',
      target: target,
    );

    expect(retry.notificationId, first.notificationId);
    await expectLater(
      repository.trigger(
        workspaceId: 'workspace-1',
        recipientUserId: 'user-1',
        producerEventId: 'event-42',
        producerKind: 'record.lifecycle',
        deduplicationKey: 'event-42',
        kind: 'record.deleted',
        target: target,
      ),
      throwsA(isA<Stage081NotificationConflictException>()),
    );
    expect((await repository.inbox('workspace-1', 'user-1')).single.title, 'Record activity');
    expect(await repository.inbox('workspace-1', 'user-2'), isEmpty);
    final resolvedTarget = await repository.authorizedNavigationTarget(
      workspaceId: 'workspace-1',
      recipientUserId: 'user-1',
      notificationId: first.notificationId,
    );
    expect(resolvedTarget?.databaseKey, target.databaseKey);

    authorization.allowedTarget = false;
    expect(await repository.inbox('workspace-1', 'user-1'), isEmpty);
    expect(await repository.markRead('workspace-1', 'user-1', first.notificationId), isFalse);
    expect(
      await repository.authorizedNavigationTarget(
        workspaceId: 'workspace-1',
        recipientUserId: 'user-1',
        notificationId: first.notificationId,
      ),
      isNull,
    );
  });

  test('deduplication is isolated by workspace and producer denial is separate', () async {
    final workspaceOne = await repository.trigger(
      workspaceId: 'workspace-1',
      recipientUserId: 'user-1',
      producerEventId: 'same-event',
      producerKind: 'record.lifecycle',
      deduplicationKey: 'same-event',
      kind: 'record.updated',
    );

    authorization.currentWorkspaceId = 'workspace-2';
    final workspaceTwo = await repository.trigger(
      workspaceId: 'workspace-2',
      recipientUserId: 'user-1',
      producerEventId: 'same-event',
      producerKind: 'record.lifecycle',
      deduplicationKey: 'same-event',
      kind: 'record.updated',
    );
    expect(workspaceTwo.notificationId, isNot(workspaceOne.notificationId));
    expect((await repository.inbox('workspace-2', 'user-1')).single.title, 'Record activity');

    authorization.allowedProducer = false;
    await expectLater(
      repository.trigger(
        workspaceId: 'workspace-2',
        recipientUserId: 'user-1',
        producerEventId: 'untrusted-event',
        producerKind: 'record.lifecycle',
        deduplicationKey: 'untrusted-event',
        kind: 'record.updated',
      ),
      throwsStateError,
    );
  });

  test('scheduled alerts deliver once when due and preserve read/dismiss state', () async {
    await repository.schedule(
      Stage081ScheduledAlert(
        alertId: 'alert-1',
        workspaceId: 'workspace-1',
        recipientUserId: 'user-1',
        deduplicationKey: 'due:one',
        kind: 'scheduled.alert',
        dueAtUtc: now.add(const Duration(minutes: 1)),
      ),
    );
    await expectLater(
      repository.schedule(
        Stage081ScheduledAlert(
          alertId: 'alert-2',
          workspaceId: 'workspace-1',
          recipientUserId: 'user-1',
          deduplicationKey: 'due:one',
          kind: 'scheduled.alert',
          dueAtUtc: now.add(const Duration(minutes: 2)),
        ),
      ),
      throwsA(isA<Stage081NotificationConflictException>()),
    );
    expect(await repository.deliverDue(), 0);
    now = now.add(const Duration(minutes: 1));
    expect(await repository.deliverDue(), 1);
    expect(await repository.deliverDue(), 0);

    // Repository recreation loses in-memory state while the store data remains.
    repository = Stage081LocalNotificationRepository(
      transactions: transactions,
      authorization: authorization,
      clock: () => now,
      idGenerator: () => 'notification-${nextNotificationId++}',
    );

    final notification = (await repository.inbox('workspace-1', 'user-1')).single;
    expect(await repository.markRead('workspace-1', 'user-1', notification.notificationId), isTrue);
    expect((await repository.inbox('workspace-1', 'user-1')).single.isRead, isTrue);
    expect(await repository.dismiss('workspace-1', 'user-1', notification.notificationId), isTrue);
    expect(await repository.inbox('workspace-1', 'user-1'), isEmpty);
  });

  test('rejects invalid presentation text and unauthorized recipients', () async {
    expect(
      () => repository.trigger(
        workspaceId: 'workspace-1',
        recipientUserId: 'user-1',
        producerEventId: 'bad',
        producerKind: 'record.lifecycle',
        deduplicationKey: 'bad',
        kind: 'unknown.kind',
      ),
      throwsArgumentError,
    );
    authorization.allowedRecipient = false;
    await expectLater(
      repository.trigger(
        workspaceId: 'workspace-1',
        recipientUserId: 'user-1',
        producerEventId: 'unauthorized',
        producerKind: 'record.lifecycle',
        deduplicationKey: 'unauthorized',
        kind: 'record.updated',
      ),
      throwsStateError,
    );
  });
}

Stage081NotificationTarget _target() => const Stage081NotificationTarget(
  workspaceId: 'workspace-1',
  moduleId: 'module-1',
  docTypeName: 'Invoice',
  recordId: 'record-42',
  organizationId: 'org-1',
  companyId: 'company-1',
  branchId: 'branch-1',
);

class _TestAuthorization implements Stage081NotificationAuthorizationPort {
  bool allowedRecipient = true;
  bool allowedTarget = true;
  bool allowedProducer = true;
  String currentWorkspaceId = 'workspace-1';

  @override
  Future<bool> mayAccessTarget(
    DatabaseExecutor executor,
    String recipientUserId,
    Stage081NotificationTarget target,
  ) async =>
      allowedTarget && target.workspaceId == currentWorkspaceId && recipientUserId == 'user-1';

  @override
  Future<bool> mayReceive(
    DatabaseExecutor executor,
    String workspaceId,
    String recipientUserId,
  ) async =>
      allowedRecipient && workspaceId == currentWorkspaceId && recipientUserId == 'user-1';

  @override
  Future<bool> mayProduce(
    DatabaseExecutor executor, {
    required String workspaceId,
    required String producerEventId,
    required String producerKind,
    required String recipientUserId,
    required Stage081NotificationTarget? target,
  }) async =>
      allowedProducer && workspaceId == currentWorkspaceId &&
      producerEventId.isNotEmpty && producerKind.isNotEmpty &&
      recipientUserId == 'user-1';
}

class _TestTransactions implements LocalStoreTransactionBoundary {
  _TestTransactions(this.database);

  final Database database;

  @override
  void ensureOpen() {}

  @override
  Future<T> withDatabaseExecutor<T>(
    Future<T> Function(DatabaseExecutor executor) action,
  ) =>
      action(database);

  @override
  Future<T> runRetryingWrite<T>(Future<T> Function(Transaction transaction) action) =>
      database.transaction(action);

  @override
  Future<T> runReadTransaction<T>(Future<T> Function(Transaction transaction) action) =>
      database.transaction(action);

  @override
  Future<T> withWriteQueue<T>(String databaseKey, Future<T> Function() action) =>
      action();

  @override
  String get databasePath => inMemoryDatabasePath;

  @override
  String get writeQueueKey => 'stage081-test';

  @override
  Future<void> close() => database.close();
}
