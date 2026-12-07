import 'dart:convert';
import 'dart:math';

import 'package:sqflite_common/sqlite_api.dart';

import '../local_data/local_store_contracts.dart';
import 'local_record_comment_models.dart';
import 'local_record_models.dart';
import 'stage097_user_mentions.dart';

const localRecordCommentsTableName = 'local_record_comments';
const localRecordCommentHistoryTableName = 'local_record_comment_history';

abstract interface class LocalRecordCommentAuthorizationPort {
  /// Stable identity for the authenticated session. It changes on sign-out,
  /// reauthentication, and workspace switch, including same-user login.
  Object? get authenticatedSessionIdentity;

  /// Must resolve the record inside [executor], verify the live session and
  /// authorize the requested operation. Returns the authenticated actor id.
  Future<String> requireRecordAccess(
    DatabaseExecutor executor,
    LocalRecordCommentTarget target, {
    required String operation,
  });

  /// Enforces the current edit/delete policy (including authorship or a
  /// separately authorized moderator role). The caller has already proved
  /// access to the target record in the same transaction.
  Future<bool> mayManageComment(
    DatabaseExecutor executor, {
    required LocalRecordCommentTarget target,
    required String actorUserId,
    required String authorUserId,
    required String operation,
  });
}

/// Transactional local comment storage. Call [createSchema] from the owning
/// workspace store before exposing this repository to a record page.
class LocalRecordCommentRepository {
  LocalRecordCommentRepository({
    required LocalStoreTransactionBoundary transactions,
    required LocalRecordCommentAuthorizationPort authorization,
    Stage097LocalMentionDelivery? mentionDelivery,
    DateTime Function()? clock,
    String Function()? idGenerator,
  }) : _transactions = transactions,
       _authorization = authorization,
       _mentionDelivery = mentionDelivery,
       _clock = clock ?? DateTime.now,
       _idGenerator = idGenerator ?? _newId;

  static const int maxBodyUtf8Bytes = 12000;

  final LocalStoreTransactionBoundary _transactions;
  final LocalRecordCommentAuthorizationPort _authorization;
  final Stage097LocalMentionDelivery? _mentionDelivery;
  final DateTime Function() _clock;
  final String Function() _idGenerator;

  static String _newId() {
    final random = Random.secure();
    return List<int>.generate(16, (_) => random.nextInt(256))
        .map((value) => value.toRadixString(16).padLeft(2, '0'))
        .join();
  }

  static Future<void> createSchema(DatabaseExecutor executor) async {
    await executor.execute('''
      CREATE TABLE IF NOT EXISTS $localRecordCommentsTableName (
        comment_id TEXT PRIMARY KEY NOT NULL,
        workspace_id TEXT NOT NULL,
        module_id TEXT NOT NULL,
        doctype_name TEXT NOT NULL,
        record_id TEXT NOT NULL,
        organization_id TEXT NOT NULL,
        company_id TEXT NOT NULL,
        branch_id TEXT NOT NULL,
        parent_comment_id TEXT,
        author_user_id TEXT NOT NULL,
        body TEXT NOT NULL,
        created_at_utc TEXT NOT NULL,
        updated_at_utc TEXT NOT NULL,
        deleted_at_utc TEXT,
        FOREIGN KEY (parent_comment_id)
          REFERENCES $localRecordCommentsTableName(comment_id) ON DELETE RESTRICT
      )
    ''');
    await executor.execute('''
      CREATE INDEX IF NOT EXISTS local_record_comments_target_order
      ON $localRecordCommentsTableName (
        workspace_id, module_id, doctype_name, record_id,
        organization_id, company_id, branch_id, created_at_utc, comment_id
      )
    ''');
    await executor.execute('''
      CREATE TABLE IF NOT EXISTS $localRecordCommentHistoryTableName (
        event_id TEXT PRIMARY KEY NOT NULL,
        comment_id TEXT NOT NULL,
        actor_user_id TEXT NOT NULL,
        action TEXT NOT NULL CHECK (action IN ('CREATED', 'EDITED', 'DELETED')),
        occurred_at_utc TEXT NOT NULL,
        previous_body TEXT,
        next_body TEXT,
        FOREIGN KEY (comment_id)
          REFERENCES $localRecordCommentsTableName(comment_id) ON DELETE RESTRICT
      )
    ''');
    await executor.execute('''
      CREATE INDEX IF NOT EXISTS local_record_comment_history_order
      ON $localRecordCommentHistoryTableName (comment_id, occurred_at_utc, event_id)
    ''');
  }

  Future<LocalRecordComment> addComment({
    required LocalRecordCommentTarget target,
    required String body,
    String? parentCommentId,
    Set<String> mentionRecipientUserIds = const {},
  }) {
    _transactions.ensureOpen();
    target.validate();
    final safeBody = _sanitizePlainText(body);
    final pinnedSession = _requireSession();
    return _transactions.runRetryingWrite((transaction) async {
      _checkSession(pinnedSession);
      final actorId = await _requireActor(
        transaction,
        target,
        operation: 'comment.create',
      );
      if (parentCommentId != null) {
        final parent = await _findRow(
          transaction,
          target,
          parentCommentId,
          includeDeleted: false,
        );
        if (parent == null) throw _unavailable();
      }
      final now = _now();
      final commentId = _idGenerator();
      await transaction.insert(localRecordCommentsTableName, {
        ..._targetValues(target),
        'comment_id': commentId,
        'parent_comment_id': parentCommentId,
        'author_user_id': actorId,
        'body': safeBody,
        'created_at_utc': now,
        'updated_at_utc': now,
        'deleted_at_utc': null,
      });
      final eventId = await _appendHistory(
        transaction,
        commentId: commentId,
        actorUserId: actorId,
        action: 'CREATED',
        occurredAtUtc: now,
        nextBody: safeBody,
      );
      await _mentionDelivery?.processEventWithin(
        transaction,
        workspaceId: target.workspaceId,
        target: target,
        contentKind: Stage097MentionContentKind.comment,
        sourceContentId: commentId,
        sourceEventId: eventId,
        producerUserId: actorId,
        nextRecipientUserIds: mentionRecipientUserIds,
      );
      _checkSession(pinnedSession);
      return LocalRecordComment(
        commentId: commentId,
        target: target,
        parentCommentId: parentCommentId,
        authorUserId: actorId,
        body: safeBody,
        createdAtUtc: DateTime.parse(now),
        updatedAtUtc: DateTime.parse(now),
      );
    });
  }

  Future<List<LocalRecordComment>> listComments(
    LocalRecordCommentTarget target, {
    bool includeDeleted = false,
  }) {
    _transactions.ensureOpen();
    target.validate();
    final pinnedSession = _requireSession();
    return _transactions.runReadTransaction((transaction) async {
      _checkSession(pinnedSession);
      await _requireActor(
        transaction,
        target,
        operation: 'comment.read',
      );
      final rows = await transaction.query(
        localRecordCommentsTableName,
        where: '''workspace_id = ? AND module_id = ? AND doctype_name = ?
          AND record_id = ? AND organization_id = ? AND company_id = ?
          AND branch_id = ?${includeDeleted ? '' : ' AND deleted_at_utc IS NULL'}''',
        whereArgs: target.databaseKey,
        orderBy: 'created_at_utc ASC, comment_id ASC',
      );
      final comments = rows.map(_commentFromRow).toList(growable: false);
      _checkSession(pinnedSession);
      return comments;
    });
  }

  Future<LocalRecordComment> editComment({
    required LocalRecordCommentTarget target,
    required String commentId,
    required String body,
    Set<String> mentionRecipientUserIds = const {},
  }) {
    _transactions.ensureOpen();
    target.validate();
    final safeBody = _sanitizePlainText(body);
    final pinnedSession = _requireSession();
    return _transactions.runRetryingWrite((transaction) async {
      _checkSession(pinnedSession);
      final actorId = await _requireActor(
        transaction,
        target,
        operation: 'comment.edit',
      );
      final row = await _findRow(
        transaction,
        target,
        commentId,
        includeDeleted: false,
      );
      if (row == null) throw _unavailable();
      final authorId = row['author_user_id']! as String;
      if (!await _authorization.mayManageComment(
        transaction,
        target: target,
        actorUserId: actorId,
        authorUserId: authorId,
        operation: 'edit',
      )) {
        throw _unavailable();
      }
      final previousBody = row['body']! as String;
      if (previousBody == safeBody && _mentionDelivery == null) {
        _checkSession(pinnedSession);
        return _commentFromRow(row);
      }
      final now = _now();
      final changedRows = await transaction.update(
        localRecordCommentsTableName,
        {'body': safeBody, 'updated_at_utc': now},
        where: '''comment_id = ? AND workspace_id = ? AND module_id = ?
          AND doctype_name = ? AND record_id = ? AND organization_id = ?
          AND company_id = ? AND branch_id = ? AND deleted_at_utc IS NULL''',
        whereArgs: [commentId, ...target.databaseKey],
      );
      if (changedRows != 1) throw _unavailable();
      final eventId = await _appendHistory(
        transaction,
        commentId: commentId,
        actorUserId: actorId,
        action: 'EDITED',
        occurredAtUtc: now,
        previousBody: previousBody == safeBody ? null : previousBody,
        nextBody: previousBody == safeBody ? null : safeBody,
      );
      await _mentionDelivery?.processEventWithin(
        transaction,
        workspaceId: target.workspaceId,
        target: target,
        contentKind: Stage097MentionContentKind.comment,
        sourceContentId: commentId,
        sourceEventId: eventId,
        producerUserId: actorId,
        nextRecipientUserIds: mentionRecipientUserIds,
      );
      _checkSession(pinnedSession);
      return _commentFromRow({...row, 'body': safeBody, 'updated_at_utc': now});
    });
  }

  /// Soft deletion preserves the original comment and append-only edit history.
  Future<void> deleteComment({
    required LocalRecordCommentTarget target,
    required String commentId,
  }) {
    _transactions.ensureOpen();
    target.validate();
    final pinnedSession = _requireSession();
    return _transactions.runRetryingWrite((transaction) async {
      _checkSession(pinnedSession);
      final actorId = await _requireActor(
        transaction,
        target,
        operation: 'comment.delete',
      );
      final row = await _findRow(
        transaction,
        target,
        commentId,
        includeDeleted: false,
      );
      if (row == null) throw _unavailable();
      final authorId = row['author_user_id']! as String;
      if (!await _authorization.mayManageComment(
        transaction,
        target: target,
        actorUserId: actorId,
        authorUserId: authorId,
        operation: 'delete',
      )) {
        throw _unavailable();
      }
      final now = _now();
      final changedRows = await transaction.update(
        localRecordCommentsTableName,
        {'deleted_at_utc': now, 'updated_at_utc': now},
        where: '''comment_id = ? AND workspace_id = ? AND module_id = ?
          AND doctype_name = ? AND record_id = ? AND organization_id = ?
          AND company_id = ? AND branch_id = ? AND deleted_at_utc IS NULL''',
        whereArgs: [commentId, ...target.databaseKey],
      );
      if (changedRows != 1) throw _unavailable();
      await _appendHistory(
        transaction,
        commentId: commentId,
        actorUserId: actorId,
        action: 'DELETED',
        occurredAtUtc: now,
        previousBody: row['body']! as String,
      );
      _checkSession(pinnedSession);
    });
  }

  Future<List<LocalRecordCommentHistoryEntry>> history({
    required LocalRecordCommentTarget target,
    required String commentId,
  }) {
    _transactions.ensureOpen();
    target.validate();
    final pinnedSession = _requireSession();
    return _transactions.runReadTransaction((transaction) async {
      _checkSession(pinnedSession);
      await _requireActor(
        transaction,
        target,
        operation: 'comment.read',
      );
      final rows = await transaction.rawQuery('''
        SELECT h.* FROM $localRecordCommentHistoryTableName h
        JOIN $localRecordCommentsTableName c ON c.comment_id = h.comment_id
        WHERE h.comment_id = ? AND c.workspace_id = ? AND c.module_id = ?
          AND c.doctype_name = ? AND c.record_id = ? AND c.organization_id = ?
          AND c.company_id = ? AND c.branch_id = ?
        ORDER BY h.occurred_at_utc ASC, h.event_id ASC
      ''', [commentId, ...target.databaseKey]);
      final entries = rows.map(_historyFromRow).toList(growable: false);
      _checkSession(pinnedSession);
      return entries;
    });
  }

  Future<Map<String, Object?>?> _findRow(
    DatabaseExecutor executor,
    LocalRecordCommentTarget target,
    String commentId, {
    bool includeDeleted = true,
  }) async {
    final rows = await executor.query(
      localRecordCommentsTableName,
      where: '''comment_id = ? AND workspace_id = ? AND module_id = ?
        AND doctype_name = ? AND record_id = ? AND organization_id = ?
        AND company_id = ? AND branch_id = ?${includeDeleted ? '' : ' AND deleted_at_utc IS NULL'}''',
      whereArgs: [commentId, ...target.databaseKey],
      limit: 1,
    );
    return rows.isEmpty ? null : rows.single;
  }

  Future<String> _requireActor(
    DatabaseExecutor executor,
    LocalRecordCommentTarget target, {
    required String operation,
  }) async {
    final actorId = await _authorization.requireRecordAccess(
      executor,
      target,
      operation: operation,
    );
    if (actorId.isEmpty || actorId != actorId.trim() || actorId.length > 256) {
      throw _unavailable();
    }
    return actorId;
  }

  Object _requireSession() {
    final session = _authorization.authenticatedSessionIdentity;
    if (session == null) throw _unavailable();
    return session;
  }

  void _checkSession(Object pinnedSession) {
    if (!identical(pinnedSession, _authorization.authenticatedSessionIdentity)) {
      throw _unavailable();
    }
  }

  Future<String> _appendHistory(
    DatabaseExecutor executor, {
    required String commentId,
    required String actorUserId,
    required String action,
    required String occurredAtUtc,
    String? previousBody,
    String? nextBody,
  }) async {
    final eventId = _idGenerator();
    await executor.insert(localRecordCommentHistoryTableName, {
      'event_id': eventId,
      'comment_id': commentId,
      'actor_user_id': actorUserId,
      'action': action,
      'occurred_at_utc': occurredAtUtc,
      'previous_body': previousBody,
      'next_body': nextBody,
    });
    return eventId;
  }

  String _now() => _clock().toUtc().toIso8601String();

  static Map<String, Object?> _targetValues(
    LocalRecordCommentTarget target,
  ) => {
    'workspace_id': target.workspaceId,
    'module_id': target.moduleId,
    'doctype_name': target.docTypeName,
    'record_id': target.recordId,
    'organization_id': target.scope.organizationId,
    'company_id': target.scope.companyId,
    'branch_id': target.scope.branchId,
  };

  static LocalRecordComment _commentFromRow(Map<String, Object?> row) {
    final rawDeletedAt = row['deleted_at_utc'];
    if (rawDeletedAt != null && rawDeletedAt is! String) {
      throw const FormatException('Stored comment deletion time is invalid.');
    }
    return LocalRecordComment(
        commentId: row['comment_id']! as String,
        target: LocalRecordCommentTarget(
          workspaceId: row['workspace_id']! as String,
          moduleId: row['module_id']! as String,
          docTypeName: row['doctype_name']! as String,
          recordId: row['record_id']! as String,
          scope: RecordScope(
            organizationId: row['organization_id']! as String,
            companyId: row['company_id']! as String,
            branchId: row['branch_id']! as String,
          ),
        ),
        parentCommentId: row['parent_comment_id'] as String?,
        authorUserId: row['author_user_id']! as String,
        body: row['body']! as String,
        createdAtUtc: DateTime.parse(row['created_at_utc']! as String),
        updatedAtUtc: DateTime.parse(row['updated_at_utc']! as String),
        deletedAtUtc: rawDeletedAt == null
            ? null
            : DateTime.parse(rawDeletedAt as String),
      );
  }

  static LocalRecordCommentHistoryEntry _historyFromRow(
    Map<String, Object?> row,
  ) => LocalRecordCommentHistoryEntry(
    eventId: row['event_id']! as String,
    commentId: row['comment_id']! as String,
    actorUserId: row['actor_user_id']! as String,
    action: row['action']! as String,
    occurredAtUtc: DateTime.parse(row['occurred_at_utc']! as String),
    previousBody: row['previous_body'] as String?,
    nextBody: row['next_body'] as String?,
  );

  static String _sanitizePlainText(String input) {
    final normalized = input.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final cleaned = String.fromCharCodes(
      normalized.runes.where(
        (rune) =>
            rune == 0x09 ||
            rune == 0x0a ||
            (rune >= 0x20 && !(rune >= 0x7f && rune <= 0x9f)),
      ),
    ).trim();
    if (cleaned.isEmpty || utf8.encode(cleaned).length > maxBodyUtf8Bytes) {
      throw ArgumentError('Comment text is empty or exceeds the size limit.');
    }
    // Comments are always rendered by Flutter's plain Text widget. Deliberately
    // keep markup as inert text; no HTML or Markdown interpreter is used.
    return cleaned;
  }

  static StateError _unavailable() =>
      StateError('The comment is unavailable or the operation is denied.');
}
