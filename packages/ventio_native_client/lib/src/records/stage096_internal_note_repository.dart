import 'dart:convert';
import 'dart:math';

import 'package:sqflite_common/sqlite_api.dart';

import '../local_data/local_store_contracts.dart';
import 'local_record_comment_models.dart';
import 'local_record_models.dart';
import 'stage096_internal_note_models.dart';
import 'stage097_user_mentions.dart';

const stage096InternalNotesTableName = 'stage096_internal_notes';
const stage096InternalNoteAuditTableName = 'stage096_internal_note_audit';

/// The adapter must enforce current session, record access and the explicit
/// note audience inside the same transaction as each operation. Implementors
/// must not infer note visibility from access to the parent record.
abstract interface class Stage096InternalNoteAuthorizationPort {
  /// Stable object identity for the authenticated session; changes on every
  /// sign-out, reauthentication or workspace switch, including same-user login.
  Object? get authenticatedSessionIdentity;
  Future<String> requireRecordAccess(
    DatabaseExecutor executor,
    LocalRecordCommentTarget target, {
    required String operation,
  });

  Future<bool> mayViewInternalNotes(
    DatabaseExecutor executor, {
    required LocalRecordCommentTarget target,
    required String actorUserId,
    required String visibilityScopeId,
    required String operation,
  });

  Future<bool> mayWriteInternalNotes(
    DatabaseExecutor executor, {
    required LocalRecordCommentTarget target,
    required String actorUserId,
    required String visibilityScopeId,
  });

  Future<bool> mayManageInternalNote(
    DatabaseExecutor executor, {
    required LocalRecordCommentTarget target,
    required String actorUserId,
    required String authorUserId,
    required String visibilityScopeId,
    required String operation,
  });
}

/// Separate transactional storage for explicitly scoped notes. The audience
/// key is never treated as a permission by itself; the live authorization
/// adapter must approve every read, export, edit, delete and audit lookup.
class Stage096InternalNoteRepository {
  Stage096InternalNoteRepository({
    required this._transactions,
    required this._authorization,
    this._mentionDelivery,
    DateTime Function()? clock,
    String Function()? idGenerator,
  }) : _clock = clock ?? DateTime.now,
       _idGenerator = idGenerator ?? _newId;

  static const int maxBodyUtf8Bytes = 12000;
  final LocalStoreTransactionBoundary _transactions;
  final Stage096InternalNoteAuthorizationPort _authorization;
  final Stage097LocalMentionDelivery? _mentionDelivery;
  final DateTime Function() _clock;
  final String Function() _idGenerator;

  static String _newId() {
    final random = Random.secure();
    return List<int>.generate(
      16,
      (_) => random.nextInt(256),
    ).map((value) => value.toRadixString(16).padLeft(2, '0')).join();
  }

  static Future<void> createSchema(DatabaseExecutor executor) async {
    await executor.execute('''
      CREATE TABLE IF NOT EXISTS $stage096InternalNotesTableName (
        note_id TEXT PRIMARY KEY NOT NULL,
        workspace_id TEXT NOT NULL,
        module_id TEXT NOT NULL,
        doctype_name TEXT NOT NULL,
        record_id TEXT NOT NULL,
        organization_id TEXT NOT NULL,
        company_id TEXT NOT NULL,
        branch_id TEXT NOT NULL,
        visibility_scope_id TEXT NOT NULL,
        author_user_id TEXT NOT NULL,
        body TEXT NOT NULL,
        created_at_utc TEXT NOT NULL,
        updated_at_utc TEXT NOT NULL,
        deleted_at_utc TEXT
      )
    ''');
    await executor.execute('''
      CREATE INDEX IF NOT EXISTS stage096_internal_notes_scope_order
      ON $stage096InternalNotesTableName (
        workspace_id, module_id, doctype_name, record_id, organization_id,
        company_id, branch_id, visibility_scope_id, created_at_utc, note_id
      )
    ''');
    await executor.execute('''
      CREATE TABLE IF NOT EXISTS $stage096InternalNoteAuditTableName (
        event_id TEXT PRIMARY KEY NOT NULL,
        note_id TEXT NOT NULL,
        actor_user_id TEXT NOT NULL,
        action TEXT NOT NULL CHECK (action IN ('CREATED', 'EDITED', 'DELETED')),
        occurred_at_utc TEXT NOT NULL,
        FOREIGN KEY (note_id) REFERENCES $stage096InternalNotesTableName(note_id)
          ON DELETE RESTRICT
      )
    ''');
    await executor.execute('''
      CREATE INDEX IF NOT EXISTS stage096_internal_note_audit_order
      ON $stage096InternalNoteAuditTableName (note_id, occurred_at_utc, event_id)
    ''');
  }

  Future<LocalInternalNote> addNote({
    required LocalRecordCommentTarget target,
    required String visibilityScopeId,
    required String body,
    Set<String> mentionRecipientUserIds = const {},
  }) {
    _transactions.ensureOpen();
    target.validate();
    _validateScopeId(visibilityScopeId);
    final safeBody = _sanitizePlainText(body);
    final pinnedSession = _requireSession();
    return _transactions.runRetryingWrite((transaction) async {
      _checkSession(pinnedSession);
      final actorId = await _requireActor(transaction, target, 'note.create');
      if (!await _authorization.mayWriteInternalNotes(
        transaction,
        target: target,
        actorUserId: actorId,
        visibilityScopeId: visibilityScopeId,
      )) {
        throw _unavailable();
      }
      final now = _now();
      final noteId = _idGenerator();
      await transaction.insert(stage096InternalNotesTableName, {
        ..._targetValues(target),
        'note_id': noteId,
        'visibility_scope_id': visibilityScopeId,
        'author_user_id': actorId,
        'body': safeBody,
        'created_at_utc': now,
        'updated_at_utc': now,
        'deleted_at_utc': null,
      });
      final eventId = await _appendAudit(
        transaction,
        noteId,
        actorId,
        'CREATED',
        now,
      );
      await _mentionDelivery?.processEventWithin(
        transaction,
        workspaceId: target.workspaceId,
        target: target,
        contentKind: Stage097MentionContentKind.internalNote,
        sourceContentId: noteId,
        sourceEventId: eventId,
        producerUserId: actorId,
        nextRecipientUserIds: mentionRecipientUserIds,
        visibilityScopeId: visibilityScopeId,
      );
      _checkSession(pinnedSession);
      return LocalInternalNote(
        noteId: noteId,
        target: target,
        visibilityScopeId: visibilityScopeId,
        authorUserId: actorId,
        body: safeBody,
        createdAtUtc: DateTime.parse(now),
        updatedAtUtc: DateTime.parse(now),
      );
    });
  }

  Future<List<LocalInternalNote>> listNotes({
    required LocalRecordCommentTarget target,
    required String visibilityScopeId,
  }) => _listNotes(
    target: target,
    visibilityScopeId: visibilityScopeId,
    operation: 'note.read',
  );

  /// Export is an explicit, separately authorized operation; access to read a
  /// record or its comments does not implicitly grant export of its notes.
  Future<List<LocalInternalNote>> listNotesForExport({
    required LocalRecordCommentTarget target,
    required String visibilityScopeId,
  }) => _listNotes(
    target: target,
    visibilityScopeId: visibilityScopeId,
    operation: 'note.export',
  );

  Future<List<LocalInternalNote>> _listNotes({
    required LocalRecordCommentTarget target,
    required String visibilityScopeId,
    required String operation,
  }) {
    _transactions.ensureOpen();
    target.validate();
    _validateScopeId(visibilityScopeId);
    final pinnedSession = _requireSession();
    return _transactions.runReadTransaction((transaction) async {
      _checkSession(pinnedSession);
      final actorId = await _requireActor(transaction, target, operation);
      await _requireNoteVisibility(
        transaction,
        target: target,
        actorId: actorId,
        visibilityScopeId: visibilityScopeId,
        operation: operation,
      );
      final rows = await transaction.query(
        stage096InternalNotesTableName,
        where: '''workspace_id = ? AND module_id = ? AND doctype_name = ?
          AND record_id = ? AND organization_id = ? AND company_id = ?
          AND branch_id = ? AND visibility_scope_id = ?
          AND deleted_at_utc IS NULL''',
        whereArgs: [...target.databaseKey, visibilityScopeId],
        orderBy: 'created_at_utc ASC, note_id ASC',
        limit: 500,
      );
      final result = rows.map(_noteFromRow).toList(growable: false);
      _checkSession(pinnedSession);
      return result;
    });
  }

  Future<LocalInternalNote> editNote({
    required LocalRecordCommentTarget target,
    required String noteId,
    required String body,
    Set<String> mentionRecipientUserIds = const {},
  }) {
    _transactions.ensureOpen();
    target.validate();
    final safeBody = _sanitizePlainText(body);
    final pinnedSession = _requireSession();
    return _transactions.runRetryingWrite((transaction) async {
      _checkSession(pinnedSession);
      final actorId = await _requireActor(transaction, target, 'note.edit');
      final row = await _findRow(transaction, target, noteId);
      if (row == null) throw _unavailable();
      final scopeId = row['visibility_scope_id']! as String;
      await _requireNoteVisibility(
        transaction,
        target: target,
        actorId: actorId,
        visibilityScopeId: scopeId,
        operation: 'note.edit',
      );
      if (!await _authorization.mayManageInternalNote(
        transaction,
        target: target,
        actorUserId: actorId,
        authorUserId: row['author_user_id']! as String,
        visibilityScopeId: scopeId,
        operation: 'edit',
      )) {
        throw _unavailable();
      }
      final now = _now();
      final changed = await transaction.update(
        stage096InternalNotesTableName,
        {'body': safeBody, 'updated_at_utc': now},
        where: '''note_id = ? AND workspace_id = ? AND module_id = ?
          AND doctype_name = ? AND record_id = ? AND organization_id = ?
          AND company_id = ? AND branch_id = ? AND deleted_at_utc IS NULL''',
        whereArgs: [noteId, ...target.databaseKey],
      );
      if (changed != 1) throw _unavailable();
      if (row['body'] != safeBody || _mentionDelivery != null) {
        final eventId = await _appendAudit(
          transaction,
          noteId,
          actorId,
          'EDITED',
          now,
        );
        await _mentionDelivery?.processEventWithin(
          transaction,
          workspaceId: target.workspaceId,
          target: target,
          contentKind: Stage097MentionContentKind.internalNote,
          sourceContentId: noteId,
          sourceEventId: eventId,
          producerUserId: actorId,
          nextRecipientUserIds: mentionRecipientUserIds,
          visibilityScopeId: scopeId,
        );
      }
      _checkSession(pinnedSession);
      return _noteFromRow({...row, 'body': safeBody, 'updated_at_utc': now});
    });
  }

  Future<void> deleteNote({
    required LocalRecordCommentTarget target,
    required String noteId,
  }) {
    _transactions.ensureOpen();
    target.validate();
    final pinnedSession = _requireSession();
    return _transactions.runRetryingWrite((transaction) async {
      _checkSession(pinnedSession);
      final actorId = await _requireActor(transaction, target, 'note.delete');
      final row = await _findRow(transaction, target, noteId);
      if (row == null) throw _unavailable();
      final scopeId = row['visibility_scope_id']! as String;
      await _requireNoteVisibility(
        transaction,
        target: target,
        actorId: actorId,
        visibilityScopeId: scopeId,
        operation: 'note.delete',
      );
      if (!await _authorization.mayManageInternalNote(
        transaction,
        target: target,
        actorUserId: actorId,
        authorUserId: row['author_user_id']! as String,
        visibilityScopeId: scopeId,
        operation: 'delete',
      )) {
        throw _unavailable();
      }
      final now = _now();
      final changed = await transaction.update(
        stage096InternalNotesTableName,
        {'deleted_at_utc': now, 'updated_at_utc': now},
        where: '''note_id = ? AND workspace_id = ? AND module_id = ?
          AND doctype_name = ? AND record_id = ? AND organization_id = ?
          AND company_id = ? AND branch_id = ? AND deleted_at_utc IS NULL''',
        whereArgs: [noteId, ...target.databaseKey],
      );
      if (changed != 1) throw _unavailable();
      await _appendAudit(transaction, noteId, actorId, 'DELETED', now);
      _checkSession(pinnedSession);
    });
  }

  Future<List<LocalInternalNoteAuditEntry>> audit({
    required LocalRecordCommentTarget target,
    required String noteId,
  }) {
    _transactions.ensureOpen();
    target.validate();
    final pinnedSession = _requireSession();
    return _transactions.runReadTransaction((transaction) async {
      _checkSession(pinnedSession);
      final actorId = await _requireActor(transaction, target, 'note.audit');
      final row = await _findRow(
        transaction,
        target,
        noteId,
        includeDeleted: true,
      );
      if (row == null) throw _unavailable();
      await _requireNoteVisibility(
        transaction,
        target: target,
        actorId: actorId,
        visibilityScopeId: row['visibility_scope_id']! as String,
        operation: 'note.audit',
      );
      final rows = await transaction.query(
        stage096InternalNoteAuditTableName,
        where: 'note_id = ?',
        whereArgs: [noteId],
        orderBy: 'occurred_at_utc ASC, event_id ASC',
        limit: 1000,
      );
      final result = rows
          .map(
            (row) => LocalInternalNoteAuditEntry(
              eventId: row['event_id']! as String,
              noteId: row['note_id']! as String,
              actorUserId: row['actor_user_id']! as String,
              action: row['action']! as String,
              occurredAtUtc: DateTime.parse(row['occurred_at_utc']! as String),
            ),
          )
          .toList(growable: false);
      _checkSession(pinnedSession);
      return result;
    });
  }

  Future<Map<String, Object?>?> _findRow(
    DatabaseExecutor executor,
    LocalRecordCommentTarget target,
    String noteId, {
    bool includeDeleted = false,
  }) async {
    if (noteId.trim().isEmpty || noteId.length > 256) throw _unavailable();
    final rows = await executor.query(
      stage096InternalNotesTableName,
      where: '''note_id = ? AND workspace_id = ? AND module_id = ?
        AND doctype_name = ? AND record_id = ? AND organization_id = ?
        AND company_id = ? AND branch_id = ?${includeDeleted ? '' : ' AND deleted_at_utc IS NULL'}''',
      whereArgs: [noteId, ...target.databaseKey],
      limit: 1,
    );
    return rows.isEmpty ? null : rows.single;
  }

  Future<String> _requireActor(
    DatabaseExecutor executor,
    LocalRecordCommentTarget target,
    String operation,
  ) async {
    final session = _authorization.authenticatedSessionIdentity;
    if (session == null) throw _unavailable();
    final actorId = await _authorization.requireRecordAccess(
      executor,
      target,
      operation: operation,
    );
    _checkSession(session);
    if (actorId.isEmpty || actorId != actorId.trim() || actorId.length > 256) {
      throw _unavailable();
    }
    return actorId;
  }

  Object _requireSession() =>
      _authorization.authenticatedSessionIdentity ?? (throw _unavailable());

  void _checkSession(Object expected) {
    if (!identical(expected, _authorization.authenticatedSessionIdentity)) {
      throw _unavailable();
    }
  }

  Future<void> _requireNoteVisibility(
    DatabaseExecutor executor, {
    required LocalRecordCommentTarget target,
    required String actorId,
    required String visibilityScopeId,
    required String operation,
  }) async {
    if (!await _authorization.mayViewInternalNotes(
      executor,
      target: target,
      actorUserId: actorId,
      visibilityScopeId: visibilityScopeId,
      operation: operation,
    )) {
      throw _unavailable();
    }
  }

  Future<String> _appendAudit(
    DatabaseExecutor executor,
    String noteId,
    String actorId,
    String action,
    String occurredAt,
  ) async {
    final eventId = _idGenerator();
    await executor.insert(stage096InternalNoteAuditTableName, {
      'event_id': eventId,
      'note_id': noteId,
      'actor_user_id': actorId,
      'action': action,
      'occurred_at_utc': occurredAt,
    });
    return eventId;
  }

  String _now() => _clock().toUtc().toIso8601String();

  static Map<String, Object?> _targetValues(LocalRecordCommentTarget target) =>
      {
        'workspace_id': target.workspaceId,
        'module_id': target.moduleId,
        'doctype_name': target.docTypeName,
        'record_id': target.recordId,
        'organization_id': target.scope.organizationId,
        'company_id': target.scope.companyId,
        'branch_id': target.scope.branchId,
      };

  static LocalInternalNote _noteFromRow(Map<String, Object?> row) {
    final scopeId = row['visibility_scope_id']! as String;
    final rawDeleted = row['deleted_at_utc'];
    if (rawDeleted != null && rawDeleted is! String) {
      throw const FormatException('Stored note deletion time is invalid.');
    }
    return LocalInternalNote(
      noteId: row['note_id']! as String,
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
      visibilityScopeId: scopeId,
      authorUserId: row['author_user_id']! as String,
      body: row['body']! as String,
      createdAtUtc: DateTime.parse(row['created_at_utc']! as String),
      updatedAtUtc: DateTime.parse(row['updated_at_utc']! as String),
      deletedAtUtc: rawDeleted == null
          ? null
          : DateTime.parse(rawDeleted as String),
    );
  }

  static void _validateScopeId(String value) {
    if (value.trim().isEmpty || value != value.trim() || value.length > 256) {
      throw ArgumentError('An explicit internal-note audience is required.');
    }
  }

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
      throw ArgumentError('Internal note is empty or exceeds the size limit.');
    }
    return cleaned;
  }

  static StateError _unavailable() => StateError(
    'The internal note is unavailable or the operation is denied.',
  );
}
