import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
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
    await _createUserFixture(database);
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

  test(
    'deduplicates events and rechecks target access before inbox display',
    () async {
      final target = _target();
      final first = await repository.trigger(
        workspaceId: 'workspace-1',
        recipientUserId: 'user-1',
        producerEventId: 'event-42',
        producerKind: 'task.history',
        deduplicationKey: 'event-42',
        kind: 'task.updated',
        target: target,
      );
      final retry = await repository.trigger(
        workspaceId: 'workspace-1',
        recipientUserId: 'user-1',
        producerEventId: 'event-42',
        producerKind: 'task.history',
        deduplicationKey: 'event-42',
        kind: 'task.updated',
        target: target,
      );

      expect(retry.notificationId, first.notificationId);
      await expectLater(
        repository.trigger(
          workspaceId: 'workspace-1',
          recipientUserId: 'user-1',
          producerEventId: 'event-42',
          producerKind: 'task.history',
          deduplicationKey: 'event-42',
          kind: 'task.assigned',
          target: target,
        ),
        throwsA(isA<Stage081NotificationConflictException>()),
      );
      expect(
        (await repository.inbox('workspace-1', 'user-1')).single.title,
        'Task activity',
      );
      expect(await repository.inbox('workspace-1', 'user-2'), isEmpty);
      final navigationTarget = await repository.authorizedNavigationTarget(
        workspaceId: 'workspace-1',
        recipientUserId: 'user-1',
        notificationId: first.notificationId,
      );
      expect(navigationTarget?.databaseKey, target.databaseKey);

      authorization.allowedTarget = false;
      expect(await repository.inbox('workspace-1', 'user-1'), isEmpty);
      expect(
        await repository.markRead(
          'workspace-1',
          'user-1',
          first.notificationId,
        ),
        isFalse,
      );
      expect(
        await repository.authorizedNavigationTarget(
          workspaceId: 'workspace-1',
          recipientUserId: 'user-1',
          notificationId: first.notificationId,
        ),
        isNull,
      );
    },
  );

  test(
    'explicit mentions bind event identity and do not switch to recipient session',
    () async {
      final notification = await transactions.runRetryingWrite(
        (transaction) => repository.triggerExplicitMentionWithin(
          transaction,
          workspaceId: 'workspace-1',
          producerUserId: 'user-1',
          recipientUserId: 'user-2',
          sourceEventId: 'comment-history-9',
          sourceContentId: 'comment-3',
          contentKind: 'comment',
          visibilityScopeId: null,
          target: _target(),
        ),
      );
      expect(authorization.currentUserId, 'user-1');
      expect(notification.recipientUserId, 'user-2');
      expect(notification.title, 'Record mention');
      expect(
        notification.message,
        'Someone mentioned you in a record you can access.',
      );
      expect(notification.kind, 'record.mention');

      authorization.currentUserId = 'user-2';
      expect(await repository.inbox('workspace-1', 'user-2'), hasLength(1));
      authorization.liveMentionEvent = false;
      expect(await repository.inbox('workspace-1', 'user-2'), isEmpty);
      expect(
        await repository.authorizedNavigationTarget(
          workspaceId: 'workspace-1',
          recipientUserId: 'user-2',
          notificationId: notification.notificationId,
        ),
        isNull,
      );
      expect(
        await repository.markRead(
          'workspace-1',
          'user-2',
          notification.notificationId,
        ),
        isFalse,
      );
    },
  );

  test(
    'deleted internal-note mention is suppressed from inbox and actions',
    () async {
      final notification = await transactions.runRetryingWrite(
        (transaction) => repository.triggerExplicitMentionWithin(
          transaction,
          workspaceId: 'workspace-1',
          producerUserId: 'user-1',
          recipientUserId: 'user-2',
          sourceEventId: 'note-audit-7',
          sourceContentId: 'note-3',
          contentKind: 'internal_note',
          visibilityScopeId: 'internal',
          target: _target(),
        ),
      );
      authorization.currentUserId = 'user-2';
      expect(await repository.inbox('workspace-1', 'user-2'), hasLength(1));

      // Models a live source resolver rejecting the old event after the note
      // has been soft-deleted or its recipient audience has been revoked.
      authorization.liveMentionEvent = false;
      expect(await repository.inbox('workspace-1', 'user-2'), isEmpty);
      expect(
        await repository.authorizedNavigationTarget(
          workspaceId: 'workspace-1',
          recipientUserId: 'user-2',
          notificationId: notification.notificationId,
        ),
        isNull,
      );
      expect(
        await repository.markRead(
          'workspace-1',
          'user-2',
          notification.notificationId,
        ),
        isFalse,
      );
    },
  );

  test(
    'session replacement during target reauthorization discards navigation',
    () async {
      final notification = await repository.trigger(
        workspaceId: 'workspace-1',
        recipientUserId: 'user-1',
        producerEventId: 'switch-event',
        deduplicationKey: 'switch-event',
        producerKind: 'task.history',
        kind: 'task.updated',
        target: _target(),
      );
      authorization.replaceSessionDuringTargetCheck = true;
      expect(
        await repository.authorizedNavigationTarget(
          workspaceId: 'workspace-1',
          recipientUserId: 'user-1',
          notificationId: notification.notificationId,
        ),
        isNull,
      );
      authorization.replaceSessionDuringTargetCheck = true;
      expect(
        await repository.markRead(
          'workspace-1',
          'user-1',
          notification.notificationId,
        ),
        isFalse,
      );
      expect(
        (await repository.inbox('workspace-1', 'user-1')).single.isRead,
        isFalse,
      );
    },
  );

  test(
    'deduplication is isolated by workspace and producer denial is separate',
    () async {
      final workspaceOne = await repository.trigger(
        workspaceId: 'workspace-1',
        recipientUserId: 'user-1',
        producerEventId: 'same-event',
        producerKind: 'task.history',
        deduplicationKey: 'same-event',
        kind: 'task.updated',
      );

      authorization.currentWorkspaceId = 'workspace-2';
      authorization.currentUserId = 'user-2';
      final workspaceTwo = await repository.trigger(
        workspaceId: 'workspace-2',
        recipientUserId: 'user-2',
        producerEventId: 'same-event',
        producerKind: 'task.history',
        deduplicationKey: 'same-event',
        kind: 'task.updated',
      );
      expect(workspaceTwo.notificationId, isNot(workspaceOne.notificationId));
      expect(
        (await repository.inbox('workspace-2', 'user-2')).single.title,
        'Task activity',
      );

      authorization.allowedProducer = false;
      await expectLater(
        repository.trigger(
          workspaceId: 'workspace-2',
          recipientUserId: 'user-2',
          producerEventId: 'untrusted-event',
          producerKind: 'task.history',
          deduplicationKey: 'untrusted-event',
          kind: 'task.updated',
        ),
        throwsA(isA<Stage081NotificationAccessDeniedException>()),
      );
    },
  );

  test(
    'scheduled job notification rolls back with its effect transaction',
    () async {
      await expectLater(
        database.transaction((transaction) async {
          await repository.triggerWithin(
            transaction,
            workspaceId: 'workspace-1',
            recipientUserId: 'user-1',
            producerEventId: 'schedule-one:2026-01-01T12:01:00.000Z',
            deduplicationKey: 'schedule-one:2026-01-01T12:01:00.000Z',
            producerKind: 'scheduled.job',
            kind: 'scheduled.alert',
          );
          throw StateError('simulate the job acknowledgement failing');
        }),
        throwsStateError,
      );
      expect(await repository.inbox('workspace-1', 'user-1'), isEmpty);

      final notification = await database.transaction(
        (transaction) => repository.triggerWithin(
          transaction,
          workspaceId: 'workspace-1',
          recipientUserId: 'user-1',
          producerEventId: 'schedule-one:2026-01-01T12:01:00.000Z',
          deduplicationKey: 'schedule-one:2026-01-01T12:01:00.000Z',
          producerKind: 'scheduled.job',
          kind: 'scheduled.alert',
        ),
      );
      expect(notification.title, 'Scheduled reminder');
      expect(
        (await repository.inbox('workspace-1', 'user-1')).single.notificationId,
        notification.notificationId,
      );
      expect(
        await repository.authorizedNavigationTarget(
          workspaceId: 'workspace-1',
          recipientUserId: 'user-1',
          notificationId: notification.notificationId,
        ),
        isNull,
      );
    },
  );

  test(
    'rejects an occurrence that the trusted source resolver does not know',
    () async {
      authorization.trustedProducerEventId =
          'schedule-one:2026-01-01T12:01:00.000Z';
      await expectLater(
        repository.trigger(
          workspaceId: 'workspace-1',
          recipientUserId: 'user-1',
          producerEventId: 'forged-occurrence',
          deduplicationKey: 'forged-occurrence',
          producerKind: 'scheduled.job',
          kind: 'scheduled.alert',
        ),
        throwsA(isA<Stage081NotificationAccessDeniedException>()),
      );
      expect(await repository.inbox('workspace-1', 'user-1'), isEmpty);
    },
  );

  test(
    'inbox state survives closing and reopening the durable store',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'stage081-restart-',
      );
      final path =
          '${directory.path}${Platform.pathSeparator}workspace.sqlite3';
      var durableDatabase = await databaseFactoryFfiNoIsolate.openDatabase(
        path,
      );
      await _createUserFixture(durableDatabase);
      await Stage081LocalNotificationRepository.createSchema(durableDatabase);
      final durableAuthorization = _TestAuthorization();
      var durableTransactions = _TestTransactions(durableDatabase);
      var durableRepository = Stage081LocalNotificationRepository(
        transactions: durableTransactions,
        authorization: durableAuthorization,
      );
      try {
        await durableRepository.trigger(
          workspaceId: 'workspace-1',
          recipientUserId: 'user-1',
          producerEventId: 'restart-event',
          deduplicationKey: 'restart-event',
          producerKind: 'task.history',
          kind: 'task.updated',
        );
        await durableTransactions.close();

        durableDatabase = await databaseFactoryFfiNoIsolate.openDatabase(path);
        await Stage081LocalNotificationRepository.createSchema(durableDatabase);
        durableTransactions = _TestTransactions(durableDatabase);
        durableRepository = Stage081LocalNotificationRepository(
          transactions: durableTransactions,
          authorization: durableAuthorization,
        );
        expect(
          await durableRepository.inbox('workspace-1', 'user-1'),
          hasLength(1),
        );
      } finally {
        await durableTransactions.close();
        await directory.delete(recursive: true);
      }
    },
  );

  test(
    'rejects unsupported presentation and unauthorized recipients',
    () async {
      await expectLater(
        repository.trigger(
          workspaceId: 'workspace-1',
          recipientUserId: 'user-1',
          producerEventId: 'bad',
          producerKind: 'task.history',
          deduplicationKey: 'bad',
          kind: 'unknown.kind',
        ),
        throwsArgumentError,
      );
      await expectLater(
        repository.trigger(
          workspaceId: 'workspace-1',
          recipientUserId: 'user-1',
          producerEventId: 'wrong-source-kind',
          deduplicationKey: 'wrong-source-kind',
          producerKind: 'task.history',
          kind: 'scheduled.alert',
        ),
        throwsArgumentError,
      );
      authorization.allowedRecipient = false;
      await expectLater(
        repository.trigger(
          workspaceId: 'workspace-1',
          recipientUserId: 'user-1',
          producerEventId: 'unauthorized',
          producerKind: 'task.history',
          deduplicationKey: 'unauthorized',
          kind: 'task.updated',
        ),
        throwsA(isA<Stage081NotificationAccessDeniedException>()),
      );
    },
  );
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

Future<void> _createUserFixture(Database database) async {
  await database.execute('''
    CREATE TABLE local_users (
      user_id TEXT PRIMARY KEY NOT NULL,
      workspace_id TEXT NOT NULL,
      UNIQUE (workspace_id, user_id)
    )
  ''');
  await database.insert('local_users', {
    'workspace_id': 'workspace-1',
    'user_id': 'user-1',
  });
  await database.insert('local_users', {
    'workspace_id': 'workspace-2',
    'user_id': 'user-2',
  });
}

class _TestAuthorization
    implements
        Stage081NotificationAuthorizationPort,
        Stage081ExplicitMentionAuthorizationPort {
  bool allowedRecipient = true;
  bool allowedTarget = true;
  bool allowedProducer = true;
  bool liveMentionEvent = true;
  bool replaceSessionDuringTargetCheck = false;
  String? trustedProducerEventId;
  String currentWorkspaceId = 'workspace-1';
  String currentUserId = 'user-1';
  Object currentSession = Object();

  @override
  Object? captureSessionToken() => currentSession;

  @override
  bool isSessionCurrent(
    Object sessionToken,
    String workspaceId,
    String userId,
  ) =>
      identical(sessionToken, currentSession) &&
      workspaceId == currentWorkspaceId &&
      userId == currentUserId;

  @override
  Future<bool> mayAccessTarget(
    DatabaseExecutor executor,
    String recipientUserId,
    Stage081NotificationTarget target,
  ) async {
    final allowed =
        allowedTarget &&
        target.workspaceId == currentWorkspaceId &&
        recipientUserId == currentUserId;
    if (replaceSessionDuringTargetCheck) {
      currentSession = Object();
      replaceSessionDuringTargetCheck = false;
    }
    return allowed;
  }

  @override
  Future<bool> mayReceive(
    DatabaseExecutor executor,
    String workspaceId,
    String recipientUserId, {
    required Object sessionToken,
  }) async =>
      allowedRecipient &&
      isSessionCurrent(sessionToken, workspaceId, recipientUserId);

  @override
  Future<bool> mayProduce(
    DatabaseExecutor executor, {
    required String workspaceId,
    required String producerEventId,
    required String producerKind,
    required String notificationKind,
    required String recipientUserId,
    required Stage081NotificationTarget? target,
  }) async =>
      allowedProducer &&
      workspaceId == currentWorkspaceId &&
      producerEventId.isNotEmpty &&
      (trustedProducerEventId == null ||
          trustedProducerEventId == producerEventId) &&
      const {'task.history', 'scheduled.job'}.contains(producerKind) &&
      (producerKind == 'task.history'
          ? const {
              'task.created',
              'task.assigned',
              'task.updated',
            }.contains(notificationKind)
          : notificationKind == 'scheduled.alert') &&
      recipientUserId == currentUserId;

  @override
  Future<bool> mayReceiveExplicitMention(
    DatabaseExecutor executor, {
    required String workspaceId,
    required String recipientUserId,
    required String? visibilityScopeId,
    required Stage081NotificationTarget target,
  }) async =>
      allowedRecipient &&
      workspaceId == target.workspaceId &&
      (recipientUserId == 'user-1' || recipientUserId == 'user-2') &&
      target.databaseKey.isNotEmpty &&
      (visibilityScopeId == null || visibilityScopeId == 'internal');

  @override
  Future<bool> mayReadExplicitMentionEvent(
    DatabaseExecutor executor, {
    required String workspaceId,
    required String recipientUserId,
    required String sourceEventId,
    required Stage081NotificationTarget target,
  }) async =>
      liveMentionEvent &&
      workspaceId == target.workspaceId &&
      const {'comment-history-9', 'note-audit-7'}.contains(sourceEventId) &&
      recipientUserId == currentUserId;

  @override
  Future<bool> mayProduceExplicitMention(
    DatabaseExecutor executor, {
    required String workspaceId,
    required String producerUserId,
    required String sourceEventId,
    required String sourceContentId,
    required String contentKind,
    required String recipientUserId,
    required String? visibilityScopeId,
    required Stage081NotificationTarget target,
  }) async =>
      allowedProducer &&
      workspaceId == currentWorkspaceId &&
      producerUserId == currentUserId &&
      sourceEventId.isNotEmpty &&
      sourceContentId.isNotEmpty &&
      const {'comment', 'internal_note'}.contains(contentKind) &&
      target.workspaceId == workspaceId &&
      (contentKind == 'comment'
          ? visibilityScopeId == null
          : visibilityScopeId == 'internal');
}

class _TestTransactions implements LocalStoreTransactionBoundary {
  _TestTransactions(this.database);

  final Database database;

  @override
  void ensureOpen() {}

  @override
  Future<T> withDatabaseExecutor<T>(
    Future<T> Function(DatabaseExecutor executor) action,
  ) => action(database);

  @override
  Future<T> runRetryingWrite<T>(
    Future<T> Function(Transaction transaction) action,
  ) => database.transaction(action);

  @override
  Future<T> runReadTransaction<T>(
    Future<T> Function(Transaction transaction) action,
  ) => database.transaction(action);

  @override
  Future<T> withWriteQueue<T>(
    String databaseKey,
    Future<T> Function() action,
  ) => action();

  @override
  String get databasePath => inMemoryDatabasePath;

  @override
  String get writeQueueKey => 'stage081-test';

  @override
  Future<void> close() => database.close();
}
