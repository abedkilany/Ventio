import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_native_client/src/records/local_record_models.dart'
    show RecordScope;
import 'package:ventio_native_client/src/local_data/local_store_transaction.dart';
import 'package:ventio_native_client/src/records/local_record_comment_models.dart';
import 'package:ventio_native_client/src/records/local_record_comment_repository.dart';
import 'package:ventio_native_client/src/records/stage097_user_mentions.dart';

const _target = LocalRecordCommentTarget(
  workspaceId: 'workspace-one',
  moduleId: 'example.assets',
  docTypeName: 'Asset',
  recordId: 'asset-one',
  scope: RecordScope(
    organizationId: 'org-one',
    companyId: 'company-one',
    branchId: 'branch-one',
  ),
);

class _CommentAuthorization implements LocalRecordCommentAuthorizationPort {
  String actor = 'owner';
  Object session = Object();
  final Set<String> deniedRecords = {};
  final Set<String> archivedRecords = {};
  bool allowModeration = false;

  void replaceSession() => session = Object();

  @override
  Object? get authenticatedSessionIdentity => session;

  @override
  Future<String> requireRecordAccess(
    DatabaseExecutor executor,
    LocalRecordCommentTarget target, {
    required String operation,
  }) async {
    if (deniedRecords.contains(target.recordId) ||
        archivedRecords.contains(target.recordId)) {
      throw StateError('Record access denied.');
    }
    return actor;
  }

  @override
  Future<bool> mayManageComment(
    DatabaseExecutor executor, {
    required LocalRecordCommentTarget target,
    required String actorUserId,
    required String authorUserId,
    required String operation,
  }) async => actorUserId == authorUserId || allowModeration;
}

class _SessionChangingMentionRecipients
    implements Stage097MentionRecipientPort {
  const _SessionChangingMentionRecipients(this.onCheck);

  final void Function() onCheck;

  @override
  Future<bool> mayReceiveMention(
    DatabaseExecutor executor, {
    required String workspaceId,
    required String recipientUserId,
    required LocalRecordCommentTarget target,
    required Stage097MentionContentKind contentKind,
    required String contentId,
    required String? visibilityScopeId,
  }) async {
    onCheck();
    return true;
  }
}

class _NoopMentionNotifications implements Stage097MentionNotificationPort {
  @override
  Future<void> notifyMentionWithin(
    DatabaseExecutor executor, {
    required String workspaceId,
    required String recipientUserId,
    required String sourceEventId,
    required String sourceContentId,
    required Stage097MentionContentKind contentKind,
    required LocalRecordCommentTarget target,
    required String producerUserId,
    required String? visibilityScopeId,
  }) async {}
}

void main() {
  sqfliteFfiInit();
  late Directory directory;
  late Database database;
  late LocalStoreTransactionCoordinator transactions;
  late _CommentAuthorization authorization;
  late LocalRecordCommentRepository repository;
  var tick = DateTime.utc(2026, 12, 6, 12);
  var nextId = 0;

  Future<void> openStore() async {
    final path = '${directory.path}/comments.sqlite';
    database = await databaseFactoryFfiNoIsolate.openDatabase(path);
    transactions = LocalStoreTransactionCoordinator(database, path);
    await LocalRecordCommentRepository.createSchema(database);
    await Stage097MentionRecipientHistory.createSchema(database);
    repository = LocalRecordCommentRepository(
      transactions: transactions,
      authorization: authorization,
      clock: () => tick,
      idGenerator: () => 'comment-${nextId++}',
    );
  }

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('ventio-s095-');
    authorization = _CommentAuthorization();
    tick = DateTime.utc(2026, 12, 6, 12);
    nextId = 0;
    await openStore();
  });

  tearDown(() async {
    await transactions.close();
    await directory.delete(recursive: true);
  });

  test(
    'stores ordered threaded comments with inert plain text and actors',
    () async {
      final first = await repository.addComment(
        target: _target,
        body: '<img src=x onerror=alert(1)>\r\nKeep this as plain text',
      );
      tick = tick.add(const Duration(seconds: 1));
      final reply = await repository.addComment(
        target: _target,
        parentCommentId: first.commentId,
        body: 'Reply',
      );

      final comments = await repository.listComments(_target);
      expect(comments.map((comment) => comment.commentId), [
        first.commentId,
        reply.commentId,
      ]);
      expect(comments.first.authorUserId, 'owner');
      expect(
        comments.first.body,
        '<img src=x onerror=alert(1)>\nKeep this as plain text',
      );
      expect(comments.first.createdAtUtc.isUtc, isTrue);
      expect(comments.last.parentCommentId, first.commentId);
    },
  );

  test(
    'rolls back create when the pinned session changes during mention delivery',
    () async {
      final delivery = Stage097LocalMentionDelivery(
        recipients: _SessionChangingMentionRecipients(
          authorization.replaceSession,
        ),
        notifications: _NoopMentionNotifications(),
      );
      repository = LocalRecordCommentRepository(
        transactions: transactions,
        authorization: authorization,
        mentionDelivery: delivery,
        clock: () => tick,
        idGenerator: () => 'comment-${nextId++}',
      );

      await expectLater(
        repository.addComment(
          target: _target,
          body: 'Mentioned @{reader}',
          mentionRecipientUserIds: {'reader-user-id'},
        ),
        throwsStateError,
      );
      expect(await repository.listComments(_target), isEmpty);
    },
  );

  test(
    'rolls back edit when the pinned session changes during mention delivery',
    () async {
      final original = await repository.addComment(
        target: _target,
        body: 'Original body',
      );
      repository = LocalRecordCommentRepository(
        transactions: transactions,
        authorization: authorization,
        mentionDelivery: Stage097LocalMentionDelivery(
          recipients: _SessionChangingMentionRecipients(
            authorization.replaceSession,
          ),
          notifications: _NoopMentionNotifications(),
        ),
        clock: () => tick,
        idGenerator: () => 'comment-${nextId++}',
      );

      await expectLater(
        repository.editComment(
          target: _target,
          commentId: original.commentId,
          body: 'Edited body @{reader}',
          mentionRecipientUserIds: {'reader-user-id'},
        ),
        throwsStateError,
      );
      expect(
        (await repository.listComments(_target)).single.body,
        'Original body',
      );
      expect(
        (await repository.history(
          target: _target,
          commentId: original.commentId,
        )).map((event) => event.action),
        ['CREATED'],
      );
    },
  );

  test(
    'rejects comments on a record denied by current authorization',
    () async {
      final comment = await repository.addComment(
        target: _target,
        body: 'Secret',
      );
      authorization.deniedRecords.add(_target.recordId);
      await expectLater(repository.listComments(_target), throwsStateError);
      await expectLater(
        repository.history(target: _target, commentId: comment.commentId),
        throwsStateError,
      );
      await expectLater(
        repository.addComment(target: _target, body: 'Hidden record'),
        throwsStateError,
      );
      await expectLater(
        repository.editComment(
          target: _target,
          commentId: comment.commentId,
          body: 'Probe by ID',
        ),
        throwsStateError,
      );
      await expectLater(
        repository.deleteComment(target: _target, commentId: comment.commentId),
        throwsStateError,
      );
    },
  );

  test(
    'rejects a missing actor identity from the authorization adapter',
    () async {
      authorization.actor = '  ';
      await expectLater(
        repository.addComment(target: _target, body: 'No actor'),
        throwsStateError,
      );
      await expectLater(repository.listComments(_target), throwsStateError);
    },
  );

  test(
    'comment ids cannot cross record context and authorship protects edits',
    () async {
      final comment = await repository.addComment(
        target: _target,
        body: 'Owner text',
      );
      final otherTarget = LocalRecordCommentTarget(
        workspaceId: _target.workspaceId,
        moduleId: _target.moduleId,
        docTypeName: _target.docTypeName,
        recordId: 'asset-two',
        scope: _target.scope,
      );
      authorization.actor = 'member';
      await expectLater(
        repository.editComment(
          target: _target,
          commentId: comment.commentId,
          body: 'Unauthorized edit',
        ),
        throwsStateError,
      );
      await expectLater(
        repository.deleteComment(target: _target, commentId: comment.commentId),
        throwsStateError,
      );
      await expectLater(
        repository.deleteComment(
          target: otherTarget,
          commentId: comment.commentId,
        ),
        throwsStateError,
      );
    },
  );

  test(
    'authorized edits and soft deletes preserve append-only history',
    () async {
      final comment = await repository.addComment(
        target: _target,
        body: 'Initial',
      );
      tick = tick.add(const Duration(minutes: 1));
      await repository.editComment(
        target: _target,
        commentId: comment.commentId,
        body: 'Revised',
      );
      tick = tick.add(const Duration(minutes: 1));
      await repository.deleteComment(
        target: _target,
        commentId: comment.commentId,
      );

      expect(await repository.listComments(_target), isEmpty);
      final history = await repository.history(
        target: _target,
        commentId: comment.commentId,
      );
      expect(history.map((event) => event.action), [
        'CREATED',
        'EDITED',
        'DELETED',
      ]);
      expect(history[1].previousBody, 'Initial');
      expect(history[1].nextBody, 'Revised');
      expect(history[2].previousBody, 'Revised');
      expect(history.first.actorUserId, 'owner');
      expect(history.first.occurredAtUtc.isUtc, isTrue);
      final deleted = await repository.listComments(
        _target,
        includeDeleted: true,
      );
      expect(deleted.single.deletedAtUtc, tick);
    },
  );

  test(
    'archived records hide existing comments and reject direct-ID access',
    () async {
      final comment = await repository.addComment(
        target: _target,
        body: 'Saved',
      );
      authorization.archivedRecords.add(_target.recordId);
      await expectLater(repository.listComments(_target), throwsStateError);
      await expectLater(
        repository.history(target: _target, commentId: comment.commentId),
        throwsStateError,
      );
      await expectLater(
        repository.addComment(target: _target, body: 'After archive'),
        throwsStateError,
      );
      await expectLater(
        repository.editComment(
          target: _target,
          commentId: comment.commentId,
          body: 'Edit after archive',
        ),
        throwsStateError,
      );
      await expectLater(
        repository.deleteComment(target: _target, commentId: comment.commentId),
        throwsStateError,
      );
      await transactions.close();
      await openStore();
      await expectLater(repository.listComments(_target), throwsStateError);
      await expectLater(
        repository.history(target: _target, commentId: comment.commentId),
        throwsStateError,
      );
    },
  );

  test('comments survive a local database reopen', () async {
    final comment = await repository.addComment(
      target: _target,
      body: 'Persisted',
    );
    await transactions.close();
    await openStore();

    final comments = await repository.listComments(_target);
    expect(comments.single.commentId, comment.commentId);
    expect(comments.single.body, 'Persisted');
    expect(comments.single.createdAtUtc, tick);
    final history = await repository.history(
      target: _target,
      commentId: comment.commentId,
    );
    expect(history.single.action, 'CREATED');
  });

  test('validates UTF-8 byte limits for adds and edits', () async {
    final withinLimit = List.filled(6000, 'é').join();
    final overLimit = List.filled(6001, 'é').join();
    final comment = await repository.addComment(
      target: _target,
      body: withinLimit,
    );

    expect(comment.body, withinLimit);
    expect(
      () => repository.addComment(target: _target, body: overLimit),
      throwsArgumentError,
    );
    expect(
      () => repository.editComment(
        target: _target,
        commentId: comment.commentId,
        body: overLimit,
      ),
      throwsArgumentError,
    );
    expect((await repository.listComments(_target)).single.body, withinLimit);
    expect(
      (await repository.history(
        target: _target,
        commentId: comment.commentId,
      )).map((entry) => entry.action),
      ['CREATED'],
    );
  });
}
