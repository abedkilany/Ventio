import 'dart:math';

import 'package:sqflite_common/sqlite_api.dart';

import '../local_data/local_store_contracts.dart';
import 'stage081_local_notification_models.dart';

const stage081NotificationsTable = 'stage081_local_notifications';

enum Stage081NotificationDenial { recipient, producer, target }

final class Stage081NotificationAccessDeniedException implements Exception {
  const Stage081NotificationAccessDeniedException(this.denial);

  final Stage081NotificationDenial denial;
}

/// Authorization is checked at creation, when listing, and again before
/// mutating a target notification. Implementations must resolve the current
/// session and record access inside the supplied executor.
abstract interface class Stage081NotificationAuthorizationPort {
  /// Returns an opaque token for the current verified session object. The
  /// caller must retain and recheck it across every async boundary.
  Object? captureSessionToken();

  bool isSessionCurrent(Object sessionToken, String workspaceId, String userId);

  /// Must resolve the authenticated local session inside [executor] and
  /// require both identifiers to match it. Caller supplied IDs are never
  /// identity evidence.
  Future<bool> mayReceive(
    DatabaseExecutor executor,
    String workspaceId,
    String recipientUserId, {
    required Object sessionToken,
  });

  /// Producer authorization is independent from recipient and target access.
  /// For task.history, resolve the actual history event and current assignee.
  /// For scheduled.job, resolve the actual leased S078 job and matching S079
  /// schedule occurrence from their existing stores in this transaction.
  /// Never authorize from a caller supplied event ID or broad permission alone.
  Future<bool> mayProduce(
    DatabaseExecutor executor, {
    required String workspaceId,
    required String producerEventId,
    required String producerKind,
    required String notificationKind,
    required String recipientUserId,
    required Stage081NotificationTarget? target,
  });

  Future<bool> mayAccessTarget(
    DatabaseExecutor executor,
    String recipientUserId,
    Stage081NotificationTarget target,
  );
}

/// Separate authority for record mention delivery. Implementations must prove
/// the event against the real comment history or note audit row, bind it to
/// the authenticated producer and exact content/visibility, and validate an
/// active recipient in the same workspace. This path deliberately has no
/// recipient-session impersonation API.
abstract interface class Stage081ExplicitMentionAuthorizationPort {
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
  });

  Future<bool> mayReceiveExplicitMention(
    DatabaseExecutor executor, {
    required String workspaceId,
    required String recipientUserId,
    required String? visibilityScopeId,
    required Stage081NotificationTarget target,
  });

  Future<bool> mayReadExplicitMentionEvent(
    DatabaseExecutor executor, {
    required String workspaceId,
    required String recipientUserId,
    required String sourceEventId,
    required Stage081NotificationTarget target,
  });
}

/// Durable local notification and alert storage. Schema creation and runtime
/// registration belong to the owning application store; this class does not
/// open a second database or retain an executor.
class Stage081LocalNotificationRepository {
  Stage081LocalNotificationRepository({
    required this._transactions,
    required this._authorization,
    DateTime Function()? clock,
    String Function()? idGenerator,
  }) : _clock = clock ?? DateTime.now,
       _idGenerator = idGenerator ?? _newId;

  final LocalStoreTransactionBoundary _transactions;
  final Stage081NotificationAuthorizationPort _authorization;
  final DateTime Function() _clock;
  final String Function() _idGenerator;

  static String _newId() {
    final random = Random.secure();
    return List<int>.generate(
      16,
      (_) => random.nextInt(256),
    ).map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();
  }

  static Future<void> createSchema(DatabaseExecutor executor) async {
    await executor.execute('''
      CREATE TABLE IF NOT EXISTS $stage081NotificationsTable (
        notification_id TEXT PRIMARY KEY NOT NULL,
        workspace_id TEXT NOT NULL,
        recipient_user_id TEXT NOT NULL,
        deduplication_key TEXT NOT NULL,
        producer_kind TEXT NOT NULL,
        kind TEXT NOT NULL,
        title TEXT NOT NULL,
        message TEXT NOT NULL,
        created_at_utc TEXT NOT NULL,
        is_read INTEGER NOT NULL DEFAULT 0 CHECK (is_read IN (0, 1)),
        is_dismissed INTEGER NOT NULL DEFAULT 0 CHECK (is_dismissed IN (0, 1)),
        module_id TEXT,
        doctype_name TEXT,
        record_id TEXT,
        organization_id TEXT,
        company_id TEXT,
        branch_id TEXT,
        UNIQUE (workspace_id, recipient_user_id, deduplication_key),
        CHECK ((module_id IS NULL AND doctype_name IS NULL
          AND record_id IS NULL AND organization_id IS NULL AND company_id IS NULL
          AND branch_id IS NULL) OR (module_id IS NOT NULL
          AND doctype_name IS NOT NULL AND record_id IS NOT NULL
          AND organization_id IS NOT NULL AND company_id IS NOT NULL
          AND branch_id IS NOT NULL)),
        FOREIGN KEY (workspace_id, recipient_user_id)
          REFERENCES local_users(workspace_id, user_id) ON DELETE CASCADE
      )
    ''');
    await executor.execute('''
      CREATE INDEX IF NOT EXISTS stage081_notifications_inbox
      ON $stage081NotificationsTable
        (workspace_id, recipient_user_id, is_dismissed, created_at_utc DESC)
    ''');
  }

  Future<Stage081Notification> trigger({
    required String workspaceId,
    required String recipientUserId,
    required String deduplicationKey,
    required String producerEventId,
    required String producerKind,
    required String kind,
    Stage081NotificationTarget? target,
    Object? sessionToken,
  }) {
    final pinnedSession = sessionToken ?? _authorization.captureSessionToken();
    if (pinnedSession == null) {
      return Future.error(
        const Stage081NotificationAccessDeniedException(
          Stage081NotificationDenial.recipient,
        ),
      );
    }
    _transactions.ensureOpen();
    return _transactions.runRetryingWrite(
      (transaction) => triggerWithin(
        transaction,
        workspaceId: workspaceId,
        recipientUserId: recipientUserId,
        deduplicationKey: deduplicationKey,
        producerEventId: producerEventId,
        producerKind: producerKind,
        kind: kind,
        target: target,
        sessionToken: pinnedSession,
      ),
    );
  }

  /// Writes an authorized source event inside an existing transaction.
  /// S078/S079 handlers must use this method so the notification insert and
  /// durable job acknowledgement share the same effect transaction. A
  /// returned value means the event is present with an exact canonical
  /// payload; target/producer denials and payload conflicts have distinct
  /// typed failures, while storage failures escape for the durable job queue
  /// to retry.
  Future<Stage081Notification> triggerWithin(
    Transaction transaction, {
    required String workspaceId,
    required String recipientUserId,
    required String deduplicationKey,
    required String producerEventId,
    required String producerKind,
    required String kind,
    Stage081NotificationTarget? target,
    Object? sessionToken,
  }) async {
    final pinnedSession = sessionToken ?? _authorization.captureSessionToken();
    if (pinnedSession == null) {
      throw const Stage081NotificationAccessDeniedException(
        Stage081NotificationDenial.recipient,
      );
    }
    _validateIdentity(workspaceId, 'workspaceId');
    _validateIdentity(producerEventId, 'producerEventId');
    _validateProducerKind(producerKind);
    if (!_producerKindMatchesNotification(producerKind, kind)) {
      throw ArgumentError('The notification kind does not match its producer.');
    }
    if (deduplicationKey != producerEventId) {
      throw ArgumentError('The idempotency key must be the producer event ID.');
    }
    _validateInput(recipientUserId, deduplicationKey, kind);
    final presentation = _presentationFor(kind);
    target?.validate();
    await _requireDeliveryAccess(
      transaction,
      workspaceId,
      recipientUserId,
      target,
      pinnedSession,
    );
    final producerAuthorized = await _authorization.mayProduce(
      transaction,
      workspaceId: workspaceId,
      producerEventId: producerEventId,
      producerKind: producerKind,
      notificationKind: kind,
      recipientUserId: recipientUserId,
      target: target,
    );
    if (!_authorization.isSessionCurrent(
      pinnedSession,
      workspaceId,
      recipientUserId,
    )) {
      throw const Stage081NotificationAccessDeniedException(
        Stage081NotificationDenial.recipient,
      );
    }
    if (!producerAuthorized) {
      throw const Stage081NotificationAccessDeniedException(
        Stage081NotificationDenial.producer,
      );
    }
    await _insertNotification(
      transaction,
      workspaceId: workspaceId,
      recipientUserId: recipientUserId,
      deduplicationKey: deduplicationKey,
      producerKind: producerKind,
      kind: kind,
      title: presentation.title,
      message: presentation.message,
      target: target,
    );
    final rows = await transaction.query(
      stage081NotificationsTable,
      where:
          'workspace_id = ? AND recipient_user_id = ? AND deduplication_key = ?',
      whereArgs: [workspaceId, recipientUserId, deduplicationKey],
      limit: 1,
    );
    final row = rows.single;
    final sameRequest = _sameNotificationRequest(
      row,
      workspaceId: workspaceId,
      recipientUserId: recipientUserId,
      deduplicationKey: deduplicationKey,
      producerKind: producerKind,
      kind: kind,
      title: presentation.title,
      message: presentation.message,
      target: target,
    );
    if (!_authorization.isSessionCurrent(
      pinnedSession,
      workspaceId,
      recipientUserId,
    )) {
      throw const Stage081NotificationAccessDeniedException(
        Stage081NotificationDenial.recipient,
      );
    }
    if (!sameRequest) {
      throw Stage081NotificationConflictException(deduplicationKey);
    }
    return _notification(row);
  }

  /// Narrow producer path for comment/internal-note mentions. Unlike
  /// [triggerWithin], this does not require the current session to be the
  /// recipient. The source authorization port proves the current producer and
  /// recipient eligibility without changing identity; payload is fixed and
  /// contains no comment or note text.
  Future<Stage081Notification> triggerExplicitMentionWithin(
    Transaction transaction, {
    required String workspaceId,
    required String producerUserId,
    required String recipientUserId,
    required String sourceEventId,
    required String sourceContentId,
    required String contentKind,
    required String? visibilityScopeId,
    required Stage081NotificationTarget target,
  }) async {
    _validateIdentity(workspaceId, 'workspaceId');
    _validateIdentity(producerUserId, 'producerUserId');
    _validateIdentity(recipientUserId, 'recipientUserId');
    _validateIdentity(sourceEventId, 'sourceEventId');
    _validateIdentity(sourceContentId, 'sourceContentId');
    if (contentKind != 'comment' && contentKind != 'internal_note') {
      throw ArgumentError.value(contentKind, 'contentKind');
    }
    if (contentKind == 'internal_note' &&
        (visibilityScopeId == null ||
            visibilityScopeId.trim().isEmpty ||
            visibilityScopeId.length > 256)) {
      throw ArgumentError('An internal-note visibility scope is required.');
    }
    if (contentKind == 'comment' && visibilityScopeId != null) {
      throw ArgumentError('Comments cannot carry an internal-note scope.');
    }
    target.validate();
    if (target.workspaceId != workspaceId) {
      throw const Stage081NotificationAccessDeniedException(
        Stage081NotificationDenial.target,
      );
    }
    final session = _authorization.captureSessionToken();
    final explicit = _authorization;
    if (session == null ||
        explicit is! Stage081ExplicitMentionAuthorizationPort ||
        !_authorization.isSessionCurrent(
          session,
          workspaceId,
          producerUserId,
        )) {
      throw const Stage081NotificationAccessDeniedException(
        Stage081NotificationDenial.producer,
      );
    }
    final recipientAllowed =
        await (explicit as Stage081ExplicitMentionAuthorizationPort)
            .mayReceiveExplicitMention(
              transaction,
              workspaceId: workspaceId,
              recipientUserId: recipientUserId,
              visibilityScopeId: visibilityScopeId,
              target: target,
            );
    final producerAllowed =
        recipientAllowed &&
        await (explicit as Stage081ExplicitMentionAuthorizationPort)
            .mayProduceExplicitMention(
              transaction,
              workspaceId: workspaceId,
              producerUserId: producerUserId,
              sourceEventId: sourceEventId,
              sourceContentId: sourceContentId,
              contentKind: contentKind,
              recipientUserId: recipientUserId,
              visibilityScopeId: visibilityScopeId,
              target: target,
            );
    if (!_authorization.isSessionCurrent(
      session,
      workspaceId,
      producerUserId,
    )) {
      throw const Stage081NotificationAccessDeniedException(
        Stage081NotificationDenial.producer,
      );
    }
    if (!recipientAllowed) {
      throw const Stage081NotificationAccessDeniedException(
        Stage081NotificationDenial.recipient,
      );
    }
    if (!producerAllowed) {
      throw const Stage081NotificationAccessDeniedException(
        Stage081NotificationDenial.producer,
      );
    }
    const kind = 'record.mention';
    const title = 'Record mention';
    const message = 'Someone mentioned you in a record you can access.';
    await _insertNotification(
      transaction,
      workspaceId: workspaceId,
      recipientUserId: recipientUserId,
      deduplicationKey: sourceEventId,
      producerKind: 'record.mention',
      kind: kind,
      title: title,
      message: message,
      target: target,
    );
    final rows = await transaction.query(
      stage081NotificationsTable,
      where:
          'workspace_id = ? AND recipient_user_id = ? AND deduplication_key = ?',
      whereArgs: [workspaceId, recipientUserId, sourceEventId],
      limit: 1,
    );
    if (rows.isEmpty ||
        !_sameNotificationRequest(
          rows.single,
          workspaceId: workspaceId,
          recipientUserId: recipientUserId,
          deduplicationKey: sourceEventId,
          producerKind: 'record.mention',
          kind: kind,
          title: title,
          message: message,
          target: target,
        )) {
      throw Stage081NotificationConflictException(sourceEventId);
    }
    if (!_authorization.isSessionCurrent(
      session,
      workspaceId,
      producerUserId,
    )) {
      throw const Stage081NotificationAccessDeniedException(
        Stage081NotificationDenial.producer,
      );
    }
    return _notification(rows.single);
  }

  Future<List<Stage081Notification>> inbox(
    String workspaceId,
    String recipientUserId, {
    int limit = 200,
  }) async {
    if (limit < 1 || limit > 500) throw ArgumentError.value(limit, 'limit');
    _validateIdentity(workspaceId, 'workspaceId');
    _validateIdentity(recipientUserId, 'recipientUserId');
    final sessionToken = _authorization.captureSessionToken();
    if (sessionToken == null) return const [];
    _transactions.ensureOpen();
    return _transactions.runReadTransaction((transaction) async {
      if (!await _mayReceive(
        transaction,
        workspaceId,
        recipientUserId,
        sessionToken,
      )) {
        return const [];
      }
      final rows = await transaction.query(
        stage081NotificationsTable,
        where:
            'workspace_id = ? AND recipient_user_id = ? AND is_dismissed = 0',
        whereArgs: [workspaceId, recipientUserId],
        orderBy: 'created_at_utc DESC, notification_id DESC',
        limit: limit,
      );
      final visible = <Stage081Notification>[];
      for (final row in rows) {
        final target = _target(row);
        if (target != null) {
          final allowed = await _authorization.mayAccessTarget(
            transaction,
            recipientUserId,
            target,
          );
          if (!_authorization.isSessionCurrent(
            sessionToken,
            workspaceId,
            recipientUserId,
          )) {
            return const [];
          }
          if (!allowed) continue;
        }
        if (!await _mayReadMentionEvent(
          transaction,
          row,
          recipientUserId,
          target,
        )) {
          continue;
        }
        visible.add(_notification(row));
      }
      if (!await _mayReceive(
        transaction,
        workspaceId,
        recipientUserId,
        sessionToken,
      )) {
        return const [];
      }
      if (!_authorization.isSessionCurrent(
        sessionToken,
        workspaceId,
        recipientUserId,
      )) {
        return const [];
      }
      return List.unmodifiable(visible);
    });
  }

  /// Resolves a deep-link target only after current session and row access are
  /// checked again inside one store snapshot. A caller must still navigate via
  /// the normal authorized record route, which reloads the record.
  Future<Stage081NotificationTarget?> authorizedNavigationTarget({
    required String workspaceId,
    required String recipientUserId,
    required String notificationId,
  }) {
    _validateIdentity(workspaceId, 'workspaceId');
    _validateIdentity(recipientUserId, 'recipientUserId');
    _validateIdentity(notificationId, 'notificationId');
    final sessionToken = _authorization.captureSessionToken();
    if (sessionToken == null) return Future.value(null);
    _transactions.ensureOpen();
    return _transactions.runReadTransaction((transaction) async {
      if (!await _mayReceive(
        transaction,
        workspaceId,
        recipientUserId,
        sessionToken,
      )) {
        return null;
      }
      final rows = await transaction.query(
        stage081NotificationsTable,
        where:
            'notification_id = ? AND workspace_id = ? AND recipient_user_id = ? AND is_dismissed = 0',
        whereArgs: [notificationId, workspaceId, recipientUserId],
        limit: 1,
      );
      if (rows.isEmpty) return null;
      final target = _target(rows.single);
      if (target == null || target.workspaceId != workspaceId) return null;
      if (!await _authorization.mayAccessTarget(
        transaction,
        recipientUserId,
        target,
      )) {
        return null;
      }
      if (!await _mayReadMentionEvent(
        transaction,
        rows.single,
        recipientUserId,
        target,
      )) {
        return null;
      }
      if (!await _mayReceive(
        transaction,
        workspaceId,
        recipientUserId,
        sessionToken,
      )) {
        return null;
      }
      if (!_authorization.isSessionCurrent(
        sessionToken,
        workspaceId,
        recipientUserId,
      )) {
        return null;
      }
      return target;
    });
  }

  Future<bool> markRead(
    String workspaceId,
    String recipientUserId,
    String notificationId,
  ) => _setState(workspaceId, recipientUserId, notificationId, 'is_read');

  Future<bool> dismiss(
    String workspaceId,
    String recipientUserId,
    String notificationId,
  ) => _setState(workspaceId, recipientUserId, notificationId, 'is_dismissed');

  Future<bool> _setState(
    String workspaceId,
    String recipientUserId,
    String notificationId,
    String column,
  ) {
    _validateIdentity(workspaceId, 'workspaceId');
    _validateIdentity(recipientUserId, 'recipientUserId');
    _validateIdentity(notificationId, 'notificationId');
    if (column != 'is_read' && column != 'is_dismissed') {
      throw ArgumentError.value(column, 'column');
    }
    final sessionToken = _authorization.captureSessionToken();
    if (sessionToken == null) return Future.value(false);
    _transactions.ensureOpen();
    return _transactions.runRetryingWrite((transaction) async {
      if (!await _mayReceive(
        transaction,
        workspaceId,
        recipientUserId,
        sessionToken,
      )) {
        return false;
      }
      final rows = await transaction.query(
        stage081NotificationsTable,
        where:
            'notification_id = ? AND workspace_id = ? AND recipient_user_id = ?',
        whereArgs: [notificationId, workspaceId, recipientUserId],
        limit: 1,
      );
      if (rows.isEmpty) return false;
      final target = _target(rows.single);
      if (target != null &&
          !await _authorization.mayAccessTarget(
            transaction,
            recipientUserId,
            target,
          )) {
        return false;
      }
      if (!await _mayReadMentionEvent(
        transaction,
        rows.single,
        recipientUserId,
        target,
      )) {
        return false;
      }
      if (!await _mayReceive(
        transaction,
        workspaceId,
        recipientUserId,
        sessionToken,
      )) {
        return false;
      }
      await transaction.update(
        stage081NotificationsTable,
        {column: 1},
        where:
            'notification_id = ? AND workspace_id = ? AND recipient_user_id = ?',
        whereArgs: [notificationId, workspaceId, recipientUserId],
      );
      if (!_authorization.isSessionCurrent(
        sessionToken,
        workspaceId,
        recipientUserId,
      )) {
        throw const Stage081NotificationAccessDeniedException(
          Stage081NotificationDenial.recipient,
        );
      }
      return true;
    });
  }

  Future<void> _requireDeliveryAccess(
    DatabaseExecutor executor,
    String workspaceId,
    String recipientId,
    Stage081NotificationTarget? target,
    Object sessionToken,
  ) async {
    if (!await _mayReceive(executor, workspaceId, recipientId, sessionToken)) {
      throw const Stage081NotificationAccessDeniedException(
        Stage081NotificationDenial.recipient,
      );
    }
    if (target != null && target.workspaceId != workspaceId) {
      throw const Stage081NotificationAccessDeniedException(
        Stage081NotificationDenial.target,
      );
    }
    if (target != null) {
      final allowed = await _authorization.mayAccessTarget(
        executor,
        recipientId,
        target,
      );
      if (!_authorization.isSessionCurrent(
        sessionToken,
        workspaceId,
        recipientId,
      )) {
        throw const Stage081NotificationAccessDeniedException(
          Stage081NotificationDenial.recipient,
        );
      }
      if (!allowed) {
        throw const Stage081NotificationAccessDeniedException(
          Stage081NotificationDenial.target,
        );
      }
    }
  }

  Future<bool> _mayReceive(
    DatabaseExecutor executor,
    String workspaceId,
    String userId,
    Object sessionToken,
  ) async {
    if (!_authorization.isSessionCurrent(sessionToken, workspaceId, userId) ||
        !await _authorization.mayReceive(
          executor,
          workspaceId,
          userId,
          sessionToken: sessionToken,
        ) ||
        !_authorization.isSessionCurrent(sessionToken, workspaceId, userId)) {
      return false;
    }
    return true;
  }

  Future<bool> _mayReadMentionEvent(
    DatabaseExecutor executor,
    Map<String, Object?> row,
    String recipientUserId,
    Stage081NotificationTarget? target,
  ) async {
    final isMention =
        row['producer_kind'] == 'record.mention' ||
        row['kind'] == 'record.mention';
    if (!isMention) return true;
    if (row['producer_kind'] != 'record.mention' ||
        row['kind'] != 'record.mention' ||
        target == null ||
        target.workspaceId != row['workspace_id'] ||
        row['deduplication_key'] is! String) {
      return false;
    }
    final authorization = _authorization;
    if (authorization is! Stage081ExplicitMentionAuthorizationPort) {
      return false;
    }
    return (authorization as Stage081ExplicitMentionAuthorizationPort)
        .mayReadExplicitMentionEvent(
          executor,
          workspaceId: target.workspaceId,
          recipientUserId: recipientUserId,
          sourceEventId: row['deduplication_key']! as String,
          target: target,
        );
  }

  Future<void> _insertNotification(
    DatabaseExecutor executor, {
    required String workspaceId,
    required String recipientUserId,
    required String deduplicationKey,
    required String producerKind,
    required String kind,
    required String title,
    required String message,
    required Stage081NotificationTarget? target,
  }) async {
    await executor.insert(stage081NotificationsTable, {
      'notification_id': _idGenerator(),
      'workspace_id': workspaceId,
      'recipient_user_id': recipientUserId,
      'deduplication_key': deduplicationKey,
      'producer_kind': producerKind,
      'kind': kind,
      'title': title,
      'message': message,
      'created_at_utc': _clock().toUtc().toIso8601String(),
      'is_read': 0,
      'is_dismissed': 0,
      ..._targetValues(target),
    }, conflictAlgorithm: ConflictAlgorithm.ignore);
  }

  static Map<String, Object?> _targetValues(
    Stage081NotificationTarget? target,
  ) => {
    'module_id': target?.moduleId,
    'doctype_name': target?.docTypeName,
    'record_id': target?.recordId,
    'organization_id': target?.organizationId,
    'company_id': target?.companyId,
    'branch_id': target?.branchId,
  };

  static bool _sameNotificationRequest(
    Map<String, Object?> row, {
    required String workspaceId,
    required String recipientUserId,
    required String deduplicationKey,
    required String producerKind,
    required String kind,
    required String title,
    required String message,
    required Stage081NotificationTarget? target,
  }) =>
      row['workspace_id'] == workspaceId &&
      row['recipient_user_id'] == recipientUserId &&
      row['deduplication_key'] == deduplicationKey &&
      row['producer_kind'] == producerKind &&
      row['kind'] == kind &&
      row['title'] == title &&
      row['message'] == message &&
      _sameTarget(row, target);

  static bool _sameTarget(
    Map<String, Object?> row,
    Stage081NotificationTarget? target,
  ) {
    final expected = _targetValues(target);
    return expected.entries.every((entry) => row[entry.key] == entry.value);
  }

  static Stage081NotificationTarget? _target(Map<String, Object?> row) {
    if (row['module_id'] == null) return null;
    return Stage081NotificationTarget.fromRow(row);
  }

  static Stage081Notification _notification(Map<String, Object?> row) =>
      Stage081Notification(
        notificationId: row['notification_id']! as String,
        workspaceId: row['workspace_id']! as String,
        recipientUserId: row['recipient_user_id']! as String,
        deduplicationKey: row['deduplication_key']! as String,
        kind: row['kind']! as String,
        title: row['title']! as String,
        message: row['message']! as String,
        createdAtUtc: DateTime.parse(row['created_at_utc']! as String),
        isRead: row['is_read'] == 1,
        isDismissed: row['is_dismissed'] == 1,
        target: _target(row),
      );

  static void _validateInput(
    String recipientId,
    String deduplicationKey,
    String kind,
  ) {
    _validateIdentity(recipientId, 'recipientUserId');
    _validateIdentity(deduplicationKey, 'deduplicationKey');
    _validateIdentity(kind, 'kind');
  }

  static ({String title, String message}) _presentationFor(String kind) =>
      switch (kind) {
        'task.created' || 'task.assigned' || 'task.updated' => (
          title: 'Task activity',
          message: 'A task you can access was updated.',
        ),
        'scheduled.alert' => (
          title: 'Scheduled reminder',
          message: 'A scheduled reminder is due.',
        ),
        _ => throw ArgumentError.value(
          kind,
          'kind',
          'Unsupported notification kind.',
        ),
      };

  static void _validateProducerKind(String value) {
    if (!const {'task.history', 'scheduled.job'}.contains(value)) {
      throw ArgumentError.value(value, 'producerKind');
    }
  }

  static bool _producerKindMatchesNotification(
    String producerKind,
    String kind,
  ) => switch (producerKind) {
    'task.history' => const {
      'task.created',
      'task.assigned',
      'task.updated',
    }.contains(kind),
    'scheduled.job' => kind == 'scheduled.alert',
    _ => false,
  };

  static void _validateIdentity(String value, String name) {
    if (value.trim().isEmpty || value.length > 256) {
      throw ArgumentError.value(value, name);
    }
  }
}
