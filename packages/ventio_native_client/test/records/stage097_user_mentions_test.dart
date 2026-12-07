import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common/sqlite_api.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/records/local_record_comment_models.dart';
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

class _Recipients implements Stage097MentionRecipientPort {
  final Set<String> activeUserIds = {'user-morgan'};
  final requests = <String>[];

  @override
  Future<bool> mayReceiveMention(DatabaseExecutor executor, {
    required String workspaceId,
    required String recipientUserId,
    required LocalRecordCommentTarget target,
    required Stage097MentionContentKind contentKind,
    required String contentId,
    required String? visibilityScopeId,
  }) async {
    requests.add('$contentKind:$recipientUserId:$visibilityScopeId');
    if (workspaceId != target.workspaceId ||
        contentId.isEmpty ||
        (contentKind == Stage097MentionContentKind.internalNote &&
            visibilityScopeId != 'internal')) {
      return false;
    }
    return activeUserIds.contains(recipientUserId);
  }
}

class _MentionNotifications implements Stage097MentionNotificationPort {
  final events = <String>[];

  @override
  Future<void> notifyMentionWithin(DatabaseExecutor executor, {
    required String workspaceId,
    required String recipientUserId,
    required String sourceEventId,
    required String sourceContentId,
    required Stage097MentionContentKind contentKind,
    required LocalRecordCommentTarget target,
    required String producerUserId,
    required String? visibilityScopeId,
  }) async {
    events.add('$workspaceId:$recipientUserId:$sourceEventId:$contentKind');
  }
}

void main() {
  sqfliteFfiInit();

  test('extracts explicit account mentions in source order', () {
    const text = 'Please ask @{Morgan-7}, then @{sam.reader}.';

    final mentions = parseLocalRecordMentionCandidates(text);

    expect(mentions.map((mention) => mention.username), [
      'Morgan-7',
      'sam.reader',
    ]);
    expect(
      text.substring(mentions.first.start, mentions.first.end),
      '@{Morgan-7}',
    );
  });

  test('deduplicates usernames without case sensitivity', () {
    final mentions = parseLocalRecordMentionCandidates(
      '@{Morgan} replied; @{morgan} added detail.',
    );

    expect(mentions, hasLength(1));
    expect(mentions.single.username, 'Morgan');
    expect(mentions.single.normalizedUsername, 'morgan');
  });

  test('ignores email addresses, malformed names and multiline tokens', () {
    final mentions = parseLocalRecordMentionCandidates(
      'mail morgan@example.test; @{ab}; @{bad name}; @{multi\nline}',
    );

    expect(mentions, isEmpty);
  });

  test('does not treat an embedded at sign as a mention boundary', () {
    final mentions = parseLocalRecordMentionCandidates('x@{Morgan} @{Sasha}');

    expect(mentions.map((mention) => mention.username), ['Sasha']);
  });

  test('notifies only explicitly selected new eligible IDs with event identity', () async {
    final db = await databaseFactoryFfiNoIsolate.openDatabase(':memory:');
    addTearDown(db.close);
    final recipients = _Recipients();
    final notifications = _MentionNotifications();
    final delivery = Stage097LocalMentionDelivery(
      recipients: recipients,
      notifications: notifications,
    );
    await Stage097MentionRecipientHistory.createSchema(db);

    await db.transaction((transaction) => delivery.processEventWithin(
      transaction,
      workspaceId: _target.workspaceId,
      target: _target,
      contentKind: Stage097MentionContentKind.comment,
      sourceContentId: 'comment-one',
      sourceEventId: 'history-create-one',
      producerUserId: 'author-user',
      nextRecipientUserIds: const {
        'user-existing',
        'user-existing',
        'user-morgan',
        'disabled-user',
      },
    ));

    expect(notifications.events, [
      'workspace-one:user-morgan:history-create-one:Stage097MentionContentKind.comment',
    ]);
    expect(
      recipients.requests,
      contains('Stage097MentionContentKind.comment:disabled-user:null'),
    );
  });

  test('internal note lookup remains bound to its explicit audience', () async {
    final db = await databaseFactoryFfiNoIsolate.openDatabase(':memory:');
    addTearDown(db.close);
    final recipients = _Recipients();
    final notifications = _MentionNotifications();
    final delivery = Stage097LocalMentionDelivery(
      recipients: recipients,
      notifications: notifications,
    );
    await Stage097MentionRecipientHistory.createSchema(db);
    await db.transaction((transaction) => delivery.processEventWithin(
      transaction,
      workspaceId: _target.workspaceId,
      target: _target,
      contentKind: Stage097MentionContentKind.internalNote,
      sourceContentId: 'note-one',
      sourceEventId: 'note-audit-one',
      producerUserId: 'author-user',
      nextRecipientUserIds: const {'user-morgan'},
      visibilityScopeId: 'internal',
    ));
    expect(recipients.requests, [
      'Stage097MentionContentKind.internalNote:user-morgan:internal',
    ]);
    expect(notifications.events, hasLength(1));
  });

  test('an edit does not redeliver to the same stable recipient ID', () async {
    final db = await databaseFactoryFfiNoIsolate.openDatabase(':memory:');
    addTearDown(db.close);
    final notifications = _MentionNotifications();
    final delivery = Stage097LocalMentionDelivery(
      recipients: _Recipients(),
      notifications: notifications,
    );
    await Stage097MentionRecipientHistory.createSchema(db);
    await db.transaction((transaction) => delivery.processEventWithin(
      transaction,
      workspaceId: _target.workspaceId,
      target: _target,
      contentKind: Stage097MentionContentKind.comment,
      sourceContentId: 'comment-one',
      sourceEventId: 'history-edit-two',
      producerUserId: 'author-user',
      nextRecipientUserIds: const {'user-morgan'},
    ));
    await db.transaction((transaction) => delivery.processEventWithin(
      transaction,
      workspaceId: _target.workspaceId,
      target: _target,
      contentKind: Stage097MentionContentKind.comment,
      sourceContentId: 'comment-one',
      sourceEventId: 'history-edit-three',
      producerUserId: 'author-user',
      nextRecipientUserIds: const {'user-morgan'},
    ));
    expect(notifications.events, isEmpty);
  });
}
