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
  final Map<String, String> activeUserIds = {
    'morgan': 'user-morgan',
    'morgan.alias': 'user-morgan',
  };
  final requests = <String>[];

  @override
  Future<String?> resolveEligibleRecipient(DatabaseExecutor executor, {
    required String workspaceId,
    required String normalizedUsername,
    required LocalRecordCommentTarget target,
    required Stage097MentionContentKind contentKind,
    required String contentId,
    required String? visibilityScopeId,
  }) async {
    requests.add('$contentKind:$normalizedUsername:$visibilityScopeId');
    if (workspaceId != target.workspaceId ||
        contentId.isEmpty ||
        (contentKind == Stage097MentionContentKind.internalNote &&
            visibilityScopeId != 'internal')) {
      return null;
    }
    return activeUserIds[normalizedUsername];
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

  test('notifies only newly added eligible recipients with source event identity', () async {
    final db = await databaseFactoryFfiNoIsolate.openDatabase(':memory:');
    addTearDown(db.close);
    final recipients = _Recipients();
    final notifications = _MentionNotifications();
    final delivery = Stage097LocalMentionDelivery(
      recipients: recipients,
      notifications: notifications,
    );

    await db.transaction((transaction) => delivery.processEventWithin(
      transaction,
      workspaceId: _target.workspaceId,
      target: _target,
      contentKind: Stage097MentionContentKind.comment,
      sourceContentId: 'comment-one',
      sourceEventId: 'history-create-one',
      producerUserId: 'author-user',
      previousBody: 'Hello',
      nextBody: 'Hello @{Morgan} @{morgan}; mail unknown@example.test and @{disabled}',
    ));

    expect(notifications.events, [
      'workspace-one:user-morgan:history-create-one:Stage097MentionContentKind.comment',
    ]);
    expect(recipients.requests, contains('Stage097MentionContentKind.comment:disabled:null'));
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
    await db.transaction((transaction) => delivery.processEventWithin(
      transaction,
      workspaceId: _target.workspaceId,
      target: _target,
      contentKind: Stage097MentionContentKind.internalNote,
      sourceContentId: 'note-one',
      sourceEventId: 'note-audit-one',
      producerUserId: 'author-user',
      previousBody: '',
      nextBody: 'For @{Morgan}',
      visibilityScopeId: 'internal',
    ));
    expect(recipients.requests, ['Stage097MentionContentKind.internalNote:morgan:internal']);
    expect(notifications.events, hasLength(1));
  });

  test('an alias edit does not redeliver to the same stable recipient', () async {
    final db = await databaseFactoryFfiNoIsolate.openDatabase(':memory:');
    addTearDown(db.close);
    final notifications = _MentionNotifications();
    final delivery = Stage097LocalMentionDelivery(
      recipients: _Recipients(),
      notifications: notifications,
    );
    await db.transaction((transaction) => delivery.processEventWithin(
      transaction,
      workspaceId: _target.workspaceId,
      target: _target,
      contentKind: Stage097MentionContentKind.comment,
      sourceContentId: 'comment-one',
      sourceEventId: 'history-edit-two',
      producerUserId: 'author-user',
      previousBody: 'Hello @{morgan}',
      nextBody: 'Hello @{morgan.alias}',
    ));
    expect(notifications.events, isEmpty);
  });
}
