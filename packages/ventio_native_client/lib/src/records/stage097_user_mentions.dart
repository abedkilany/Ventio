import 'package:ventio_core/ventio_core.dart';
import 'package:sqflite_common/sqlite_api.dart';

import 'local_record_comment_models.dart';

const stage097MentionRecipientHistoryTable = 'stage097_mention_recipient_history';
const stage097MaxMentionTextLength = 12000;
const stage097MaxMentionCandidates = 32;

/// A syntactic mention candidate found in plain comment text.
///
/// This value is not proof that the username resolves to an active account or
/// that its user may read the referenced record. Callers must resolve the
/// username against the current local identity store and re-check record
/// access before creating an alert.
class LocalRecordMentionCandidate {
  const LocalRecordMentionCandidate({
    required this.username,
    required this.normalizedUsername,
    required this.start,
    required this.end,
  });

  /// The spelling supplied in the comment, without the `@{...}` delimiters.
  final String username;

  /// Case-folded lookup key compatible with local identity username keys.
  final String normalizedUsername;

  /// UTF-16 offsets of the complete mention token in the source text.
  final int start;
  final int end;
}

/// Extracts explicit `@{username}` tokens from untrusted plain text.
///
/// Braces distinguish account mentions from ordinary email addresses and
/// prose containing an at sign. Candidate order follows the text; repeated
/// usernames are returned once, case-insensitively. This function performs no
/// identity lookup, authorization, persistence, or notification delivery.
List<LocalRecordMentionCandidate> parseLocalRecordMentionCandidates(
  String text,
) {
  if (text.length > stage097MaxMentionTextLength) {
    throw ArgumentError('Mention text exceeds the bounded input size.');
  }
  final pattern = RegExp(r'(?<![A-Za-z0-9_])@\{([^{}\r\n]{3,64})\}');
  final seen = <String>{};
  final candidates = <LocalRecordMentionCandidate>[];
  for (final match in pattern.allMatches(text)) {
    final username = match.group(1)!;
    if (!AccountPassword.validUsername(username)) continue;
    final normalized = username.toLowerCase();
    if (!seen.add(normalized)) continue;
    if (candidates.length >= stage097MaxMentionCandidates) {
      throw ArgumentError('Mention text exceeds the bounded recipient count.');
    }
    candidates.add(
      LocalRecordMentionCandidate(
        username: username,
        normalizedUsername: normalized,
        start: match.start,
        end: match.end,
      ),
    );
  }
  return List.unmodifiable(candidates);
}

enum Stage097MentionContentKind { comment, internalNote }

/// Resolves only currently active users in the target workspace who may read
/// the exact content audience. For internal notes this must also check the
/// note visibility scope. Caller-supplied usernames are never identities.
abstract interface class Stage097MentionRecipientPort {
  Future<bool> mayReceiveMention(DatabaseExecutor executor, {
    required String workspaceId,
    required String recipientUserId,
    required LocalRecordCommentTarget target,
    required Stage097MentionContentKind contentKind,
    required String contentId,
    required String? visibilityScopeId,
  });
}

/// The S081 adapter must prove [sourceEventId] against the actual comment
/// history or note audit row in this executor, require its authenticated
/// author/session, recheck recipient+target/content access, then call
/// Stage081LocalNotificationRepository's trusted mention producer API. The
/// notification is generic/redacted; this contract deliberately carries no
/// body or private-note text.
abstract interface class Stage097MentionNotificationPort {
  Future<void> notifyMentionWithin(DatabaseExecutor executor, {
    required String workspaceId,
    required String recipientUserId,
    required String sourceEventId,
    required String sourceContentId,
    required Stage097MentionContentKind contentKind,
    required LocalRecordCommentTarget target,
    required String producerUserId,
    required String? visibilityScopeId,
  });
}

/// Transactional, content-free mention state. The table stores stable user
/// IDs only; it never stores comment or private-note text.
abstract final class Stage097MentionRecipientHistory {
  static Future<void> createSchema(DatabaseExecutor executor) async {
    await executor.execute('''
      CREATE TABLE IF NOT EXISTS $stage097MentionRecipientHistoryTable (
        workspace_id TEXT NOT NULL,
        content_kind TEXT NOT NULL CHECK (content_kind IN ('COMMENT', 'INTERNAL_NOTE')),
        content_id TEXT NOT NULL,
        visibility_scope_id TEXT NOT NULL,
        recipient_user_id TEXT NOT NULL,
        associated_source_event_id TEXT,
        associated_source_event_checked INTEGER NOT NULL DEFAULT 0
          CHECK (associated_source_event_checked IN (0, 1)),
        PRIMARY KEY (workspace_id, content_kind, content_id,
          visibility_scope_id, recipient_user_id)
      )
    ''');
    final columns = await executor.rawQuery(
      'PRAGMA table_info($stage097MentionRecipientHistoryTable)',
    );
    if (!columns.any((row) => row['name'] == 'associated_source_event_id')) {
      await executor.execute('''
        ALTER TABLE $stage097MentionRecipientHistoryTable
        ADD COLUMN associated_source_event_id TEXT
      ''');
    }
    if (!columns.any((row) => row['name'] == 'associated_source_event_checked')) {
      await executor.execute('''
        ALTER TABLE $stage097MentionRecipientHistoryTable
        ADD COLUMN associated_source_event_checked INTEGER NOT NULL DEFAULT 0
          CHECK (associated_source_event_checked IN (0, 1))
      ''');
    }
  }

  /// Backfills the current source event for legacy mentions only when one
  /// retained alert can be proven unambiguously. Ambiguous history stays
  /// unassociated and therefore fails closed at inbox/read time. A checked
  /// bit advances past ambiguous rows over bounded store-open batches.
  static Future<void> backfillAssociatedSourceEvents(
    DatabaseExecutor executor,
  ) async {
    final pending = await executor.query(
      stage097MentionRecipientHistoryTable,
      columns: const [
        'workspace_id',
        'content_kind',
        'content_id',
        'visibility_scope_id',
        'recipient_user_id',
      ],
      where: 'associated_source_event_checked = 0',
      orderBy:
          'workspace_id, content_kind, content_id, visibility_scope_id, recipient_user_id',
      limit: 128,
    );
    for (final row in pending) {
      final workspaceId = row['workspace_id'];
      final contentKind = row['content_kind'];
      final contentId = row['content_id'];
      final scopeId = row['visibility_scope_id'];
      final recipientId = row['recipient_user_id'];
      if (workspaceId is! String || contentId is! String ||
          recipientId is! String || scopeId is! String) {
        // Legacy tables are not STRICT, so SQLite can retain a BLOB in a
        // TEXT-affinity identity column. Mark that exact malformed key as
        // checked; otherwise it would pin every bounded backfill page.
        await executor.rawUpdate('''
          UPDATE $stage097MentionRecipientHistoryTable
          SET associated_source_event_checked = 1
          WHERE workspace_id IS ? AND content_kind IS ? AND content_id IS ?
            AND visibility_scope_id IS ? AND recipient_user_id IS ?
            AND associated_source_event_checked = 0
        ''', [workspaceId, contentKind, contentId, scopeId, recipientId]);
        continue;
      }
      final notifications = contentKind == 'COMMENT'
          ? await executor.rawQuery('''
              SELECT n.deduplication_key, n.created_at_utc
              FROM stage081_local_notifications n
              JOIN local_record_comment_history h
                ON h.event_id = n.deduplication_key AND h.comment_id = ?
              JOIN local_record_comments c ON c.comment_id = h.comment_id
              WHERE n.workspace_id = ? AND n.recipient_user_id = ?
                AND c.workspace_id = n.workspace_id
                AND n.producer_kind = 'record.mention'
                AND n.kind = 'record.mention'
                AND h.action IN ('CREATED', 'EDITED')
                AND h.actor_user_id = c.author_user_id
                AND c.deleted_at_utc IS NULL
                AND n.module_id = c.module_id
                AND n.doctype_name = c.doctype_name
                AND n.record_id = c.record_id
                AND n.organization_id = c.organization_id
                AND n.company_id = c.company_id
                AND n.branch_id = c.branch_id
              ORDER BY n.created_at_utc DESC LIMIT 257
            ''', [contentId, workspaceId, recipientId])
          : contentKind == 'INTERNAL_NOTE' && scopeId == 'internal'
              ? await executor.rawQuery('''
                  SELECT n.deduplication_key, n.created_at_utc
                  FROM stage081_local_notifications n
                  JOIN stage096_internal_note_audit a
                    ON a.event_id = n.deduplication_key AND a.note_id = ?
                  JOIN stage096_internal_notes r ON r.note_id = a.note_id
                  WHERE n.workspace_id = ? AND n.recipient_user_id = ?
                    AND r.workspace_id = n.workspace_id
                    AND n.producer_kind = 'record.mention'
                    AND n.kind = 'record.mention'
                    AND a.action IN ('CREATED', 'EDITED')
                    AND a.actor_user_id = r.author_user_id
                    AND r.visibility_scope_id = 'internal'
                    AND r.deleted_at_utc IS NULL
                    AND n.module_id = r.module_id
                    AND n.doctype_name = r.doctype_name
                    AND n.record_id = r.record_id
                    AND n.organization_id = r.organization_id
                    AND n.company_id = r.company_id
                    AND n.branch_id = r.branch_id
                  ORDER BY n.created_at_utc DESC LIMIT 257
                ''', [contentId, workspaceId, recipientId])
              : const <Map<String, Object?>>[];
      String? associatedEventId;
      if (notifications.isNotEmpty && notifications.length <= 256) {
        final latestAt = notifications.first['created_at_utc'];
        if (latestAt is String) {
          final latest = notifications
              .where((candidate) => candidate['created_at_utc'] == latestAt)
              .toList(growable: false);
          if (latest.length == 1 && latest.single['deduplication_key'] is String) {
            associatedEventId = latest.single['deduplication_key']! as String;
          }
        }
      }
      await executor.update(
        stage097MentionRecipientHistoryTable,
        {
          'associated_source_event_id': associatedEventId,
          'associated_source_event_checked': 1,
        },
        where: '''workspace_id = ? AND content_kind = ? AND content_id = ?
          AND visibility_scope_id = ? AND recipient_user_id = ?
          AND associated_source_event_checked = 0''',
        whereArgs: [workspaceId, contentKind, contentId, scopeId, recipientId],
      );
    }
  }
}

/// Runs from the comment/note repository's existing write transaction after
/// the corresponding history/audit event is stored. Only newly added mention
/// candidates are resolved. Notification failures escape so event creation
/// and delivery intent cannot split across commits.
class Stage097LocalMentionDelivery {
  const Stage097LocalMentionDelivery({
    required Stage097MentionRecipientPort recipients,
    required Stage097MentionNotificationPort notifications,
  }) : _recipients = recipients,
       _notifications = notifications;

  final Stage097MentionRecipientPort _recipients;
  final Stage097MentionNotificationPort _notifications;

  Future<void> processEventWithin(DatabaseExecutor executor, {
    required String workspaceId,
    required LocalRecordCommentTarget target,
    required Stage097MentionContentKind contentKind,
    required String sourceContentId,
    required String sourceEventId,
    required String producerUserId,
    required Set<String> nextRecipientUserIds,
    String? visibilityScopeId,
  }) async {
    target.validate();
    for (final value in [
      workspaceId,
      sourceContentId,
      sourceEventId,
      producerUserId,
    ]) {
      if (value.trim().isEmpty || value.length > 256) {
        throw ArgumentError('A complete mention event context is required.');
      }
    }
    if (workspaceId != target.workspaceId ||
        (contentKind == Stage097MentionContentKind.internalNote &&
            (visibilityScopeId == null || visibilityScopeId.trim().isEmpty)) ||
        (contentKind == Stage097MentionContentKind.comment &&
            visibilityScopeId != null)) {
      throw ArgumentError('The mention audience does not match its content.');
    }
    final scopeKey = visibilityScopeId ?? '';
    final stored = await executor.query(
      stage097MentionRecipientHistoryTable,
      columns: const ['recipient_user_id', 'associated_source_event_id'],
      where: '''workspace_id = ? AND content_kind = ? AND content_id = ?
        AND visibility_scope_id = ?''',
      whereArgs: [
        workspaceId,
        contentKind == Stage097MentionContentKind.comment
            ? 'COMMENT'
            : 'INTERNAL_NOTE',
        sourceContentId,
        scopeKey,
      ],
      limit: 33,
    );
    if (stored.length > 32) {
      throw StateError('The stored mention recipient set exceeds its bound.');
    }
    final oldRecipients = stored
        .map((row) => row['recipient_user_id'])
        .whereType<String>()
        .toSet();
    final oldEventByRecipient = {
      for (final row in stored)
        if (row['recipient_user_id'] is String &&
            row['associated_source_event_id'] is String)
          row['recipient_user_id']! as String:
              row['associated_source_event_id']! as String,
    };
    final selectedRecipients = nextRecipientUserIds
        .where((id) => id.trim().isNotEmpty && id.length <= 256)
        .toSet()
        .take(32)
        .toSet();
    if (nextRecipientUserIds.length > 32 || selectedRecipients.length > 32) {
      throw ArgumentError('A mention event exceeds its recipient bound.');
    }
    final newRecipients = selectedRecipients.difference(oldRecipients);
    // Stage the stable selected IDs before notification authorization so the
    // trusted Stage081 adapter can prove each recipient is actually selected.
    // The enclosing comment/note transaction rolls this back if delivery fails.
    await executor.delete(
      stage097MentionRecipientHistoryTable,
      where: '''workspace_id = ? AND content_kind = ? AND content_id = ?
        AND visibility_scope_id = ?''',
      whereArgs: [
        workspaceId,
        contentKind == Stage097MentionContentKind.comment
            ? 'COMMENT'
            : 'INTERNAL_NOTE',
        sourceContentId,
        scopeKey,
      ],
    );
    for (final recipient in selectedRecipients) {
      await executor.insert(stage097MentionRecipientHistoryTable, {
        'workspace_id': workspaceId,
        'content_kind': contentKind == Stage097MentionContentKind.comment
            ? 'COMMENT'
            : 'INTERNAL_NOTE',
        'content_id': sourceContentId,
        'visibility_scope_id': scopeKey,
        'recipient_user_id': recipient,
        'associated_source_event_id': newRecipients.contains(recipient)
            ? sourceEventId
            : oldEventByRecipient[recipient],
        'associated_source_event_checked': 1,
      });
    }
    final eligibleRecipients = <String>{};
    for (final recipient in selectedRecipients) {
      final mayReceive = await _recipients.mayReceiveMention(
        executor,
        workspaceId: workspaceId,
        recipientUserId: recipient,
        target: target,
        contentKind: contentKind,
        contentId: sourceContentId,
        visibilityScopeId: visibilityScopeId,
      );
      if (!mayReceive) continue;
      eligibleRecipients.add(recipient);
      if (!newRecipients.contains(recipient) || recipient == producerUserId) {
        continue;
      }
      await _notifications.notifyMentionWithin(
        executor,
        workspaceId: workspaceId,
        recipientUserId: recipient,
        sourceEventId: sourceEventId,
        sourceContentId: sourceContentId,
        contentKind: contentKind,
        target: target,
        producerUserId: producerUserId,
        visibilityScopeId: visibilityScopeId,
      );
    }
    // Store only currently eligible recipients. Staged forged/stale IDs are
    // removed after the explicit producer has verified any new delivery.
    await executor.delete(
      stage097MentionRecipientHistoryTable,
      where: '''workspace_id = ? AND content_kind = ? AND content_id = ?
        AND visibility_scope_id = ?''',
      whereArgs: [
        workspaceId,
        contentKind == Stage097MentionContentKind.comment
            ? 'COMMENT'
            : 'INTERNAL_NOTE',
        sourceContentId,
        scopeKey,
      ],
    );
    for (final recipient in eligibleRecipients) {
      await executor.insert(stage097MentionRecipientHistoryTable, {
        'workspace_id': workspaceId,
        'content_kind': contentKind == Stage097MentionContentKind.comment
            ? 'COMMENT'
            : 'INTERNAL_NOTE',
        'content_id': sourceContentId,
        'visibility_scope_id': scopeKey,
        'recipient_user_id': recipient,
        'associated_source_event_id': newRecipients.contains(recipient)
            ? sourceEventId
            : oldEventByRecipient[recipient],
        'associated_source_event_checked': 1,
      });
    }
  }
}
