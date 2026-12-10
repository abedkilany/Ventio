import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_native_client/src/records/stage097_user_mentions.dart';

void main() {
  sqfliteFfiInit();

  test(
    'legacy backfill checks bounded pages without guessing event generation',
    () async {
      final db = await databaseFactoryFfiNoIsolate.openDatabase(':memory:');
      addTearDown(db.close);

      // This is the pre-migration history schema: no source event or checked bit.
      await db.execute('''
      CREATE TABLE stage097_mention_recipient_history (
        workspace_id TEXT NOT NULL,
        content_kind TEXT NOT NULL,
        content_id TEXT NOT NULL,
        visibility_scope_id TEXT NOT NULL,
        recipient_user_id TEXT NOT NULL,
        PRIMARY KEY (workspace_id, content_kind, content_id,
          visibility_scope_id, recipient_user_id)
      )
    ''');
      await Stage097MentionRecipientHistory.createSchema(db);

      // Minimal schema-28 source and notification tables used by the real join.
      await db.execute('''
      CREATE TABLE local_record_comments (
        comment_id TEXT PRIMARY KEY, workspace_id TEXT NOT NULL,
        module_id TEXT NOT NULL, doctype_name TEXT NOT NULL,
        record_id TEXT NOT NULL, organization_id TEXT NOT NULL,
        company_id TEXT NOT NULL, branch_id TEXT NOT NULL,
        author_user_id TEXT NOT NULL, deleted_at_utc TEXT
      )
    ''');
      await db.execute('''
      CREATE TABLE local_record_comment_history (
        event_id TEXT PRIMARY KEY, comment_id TEXT NOT NULL,
        action TEXT NOT NULL, actor_user_id TEXT NOT NULL
      )
    ''');
      await db.execute('''
      CREATE TABLE stage081_local_notifications (
        deduplication_key TEXT NOT NULL, created_at_utc TEXT NOT NULL,
        workspace_id TEXT NOT NULL, recipient_user_id TEXT NOT NULL,
        producer_kind TEXT NOT NULL, kind TEXT NOT NULL,
        module_id TEXT NOT NULL, doctype_name TEXT NOT NULL,
        record_id TEXT NOT NULL, organization_id TEXT NOT NULL,
        company_id TEXT NOT NULL, branch_id TEXT NOT NULL
      )
    ''');

      for (var index = 0; index < 130; index++) {
        final contentId = 'comment-${index.toString().padLeft(3, '0')}';
        await db.insert(stage097MentionRecipientHistoryTable, {
          'workspace_id': 'workspace-one',
          'content_kind': 'COMMENT',
          'content_id': contentId,
          'visibility_scope_id': '',
          'recipient_user_id': 'recipient-one',
        });
      }

      Future<void> addCommentEvent(String eventId, String commentId) async {
        final existingComment = await db.query(
          'local_record_comments',
          columns: const ['comment_id'],
          where: 'comment_id = ?',
          whereArgs: [commentId],
        );
        if (existingComment.isEmpty) {
          await db.insert('local_record_comments', {
            'comment_id': commentId,
            'workspace_id': 'workspace-one',
            'module_id': 'example.assets',
            'doctype_name': 'Asset',
            'record_id': 'asset-one',
            'organization_id': 'org-one',
            'company_id': 'company-one',
            'branch_id': 'branch-one',
            'author_user_id': 'author-one',
          });
        }
        await db.insert('local_record_comment_history', {
          'event_id': eventId,
          'comment_id': commentId,
          'action': 'EDITED',
          'actor_user_id': 'author-one',
        });
      }

      Future<void> addAlert(
        String eventId, {
        String workspaceId = 'workspace-one',
        String recipientId = 'recipient-one',
        String createdAt = '2026-01-01T00:00:00.000Z',
      }) => db.insert('stage081_local_notifications', {
        'deduplication_key': eventId,
        'created_at_utc': createdAt,
        'workspace_id': workspaceId,
        'recipient_user_id': recipientId,
        'producer_kind': 'record.mention',
        'kind': 'record.mention',
        'module_id': 'example.assets',
        'doctype_name': 'Asset',
        'record_id': 'asset-one',
        'organization_id': 'org-one',
        'company_id': 'company-one',
        'branch_id': 'branch-one',
      });

      // Page 1 has two equal-time candidates, which cannot prove current
      // recipient-generation membership and must stay unassociated.
      const ambiguousPageOne = 'comment-000';
      await addCommentEvent('event-000-a', ambiguousPageOne);
      await addCommentEvent('event-000-b', ambiguousPageOne);
      await addAlert('event-000-a');
      await addAlert('event-000-b');

      // Page 2 has one apparently exact candidate. Legacy data still cannot
      // prove that a remove/re-add did not occur after this old notification.
      const uniquePageTwo = 'comment-128';
      await addCommentEvent('event-128-exact', uniquePageTwo);
      await addAlert('event-128-exact');
      await addCommentEvent('event-128-wrong-content', 'comment-127');
      await addAlert('event-128-wrong-content');
      await addCommentEvent('event-128-wrong-workspace', uniquePageTwo);
      await addAlert(
        'event-128-wrong-workspace',
        workspaceId: 'workspace-other',
      );
      await addCommentEvent('event-128-wrong-recipient', uniquePageTwo);
      await addAlert(
        'event-128-wrong-recipient',
        recipientId: 'recipient-other',
      );

      // Page 2 also carries an equal-time tie, likewise unassociated.
      const ambiguousPageTwo = 'comment-129';
      await addCommentEvent('event-129-a', ambiguousPageTwo);
      await addCommentEvent('event-129-b', ambiguousPageTwo);
      await addAlert('event-129-a');
      await addAlert('event-129-b');

      await Stage097MentionRecipientHistory.backfillAssociatedSourceEvents(db);

      var rows = await db.query(
        stage097MentionRecipientHistoryTable,
        columns: const [
          'content_id',
          'associated_source_event_id',
          'associated_source_event_checked',
        ],
        orderBy: 'content_id',
      );
      expect(rows, hasLength(130));
      expect(
        rows
            .take(128)
            .every((row) => row['associated_source_event_checked'] == 1),
        isTrue,
      );
      expect(rows[0]['associated_source_event_id'], isNull);
      expect(rows[128]['associated_source_event_checked'], 0);
      expect(rows[129]['associated_source_event_checked'], 0);

      await Stage097MentionRecipientHistory.backfillAssociatedSourceEvents(db);

      rows = await db.query(
        stage097MentionRecipientHistoryTable,
        columns: const [
          'content_id',
          'associated_source_event_id',
          'associated_source_event_checked',
        ],
        orderBy: 'content_id',
      );
      expect(rows[0]['associated_source_event_id'], isNull);
      expect(rows[0]['associated_source_event_checked'], 1);
      expect(rows[128]['associated_source_event_id'], isNull);
      expect(rows[128]['associated_source_event_checked'], 1);
      expect(rows[129]['associated_source_event_id'], isNull);
      expect(rows[129]['associated_source_event_checked'], 1);

      final historyColumns = await db.rawQuery(
        'PRAGMA table_info($stage097MentionRecipientHistoryTable)',
      );
      expect(
        historyColumns.map((column) => column['name']),
        isNot(contains('body_text')),
      );
      expect(
        historyColumns.map((column) => column['name']),
        isNot(contains('note_body')),
      );
    },
  );

  test('legacy backfill advances past malformed identity rows', () async {
    final db = await databaseFactoryFfiNoIsolate.openDatabase(':memory:');
    addTearDown(db.close);
    await db.execute('''
      CREATE TABLE stage097_mention_recipient_history (
        workspace_id TEXT NOT NULL,
        content_kind TEXT NOT NULL,
        content_id TEXT NOT NULL,
        visibility_scope_id TEXT NOT NULL,
        recipient_user_id TEXT NOT NULL,
        PRIMARY KEY (workspace_id, content_kind, content_id,
          visibility_scope_id, recipient_user_id)
      )
    ''');
    await Stage097MentionRecipientHistory.createSchema(db);

    for (var index = 0; index < 130; index++) {
      await db.insert(stage097MentionRecipientHistoryTable, {
        'workspace_id': 'workspace-one',
        'content_kind': 'COMMENT',
        'content_id': Uint8List.fromList([index + 1]),
        'visibility_scope_id': '',
        'recipient_user_id': 'recipient-one',
      });
    }

    await Stage097MentionRecipientHistory.backfillAssociatedSourceEvents(db);
    var rows = await db.query(
      stage097MentionRecipientHistoryTable,
      columns: const ['associated_source_event_checked'],
    );
    expect(
      rows.where((row) => row['associated_source_event_checked'] == 1),
      hasLength(128),
    );
    expect(
      rows.where((row) => row['associated_source_event_checked'] == 0),
      hasLength(2),
    );

    await Stage097MentionRecipientHistory.backfillAssociatedSourceEvents(db);
    rows = await db.query(
      stage097MentionRecipientHistoryTable,
      columns: const ['associated_source_event_checked'],
    );
    expect(
      rows.every((row) => row['associated_source_event_checked'] == 1),
      isTrue,
    );
  });
}
