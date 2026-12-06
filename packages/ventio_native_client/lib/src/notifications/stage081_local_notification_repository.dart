import 'dart:math';

import 'package:sqflite_common/sqlite_api.dart';

import '../local_data/local_store_contracts.dart';
import 'stage081_local_notification_models.dart';

const stage081NotificationsTable = 'stage081_local_notifications';
const stage081ScheduledAlertsTable = 'stage081_scheduled_alerts';

/// Authorization is checked at creation, when listing, and again before
/// mutating a target notification. Implementations must resolve the current
/// session and record access inside the supplied executor.
abstract interface class Stage081NotificationAuthorizationPort {
  /// Must resolve the authenticated local session inside [executor] and
  /// require both identifiers to match it. Caller supplied IDs are never
  /// identity evidence.
  Future<bool> mayReceive(
    DatabaseExecutor executor,
    String workspaceId,
    String recipientUserId,
  );

  /// Producer authorization is independent from recipient and target access.
  /// Implementations must resolve the event from the existing S080/S079 source
  /// and bind it to the active workspace, actor and target in this transaction.
  Future<bool> mayProduce(
    DatabaseExecutor executor, {
    required String workspaceId,
    required String producerEventId,
    required String producerKind,
    required String recipientUserId,
    required Stage081NotificationTarget? target,
  });

  Future<bool> mayAccessTarget(
    DatabaseExecutor executor,
    String recipientUserId,
    Stage081NotificationTarget target,
  );
}

/// Durable local notification and alert storage. Schema creation and runtime
/// registration belong to the owning application store; this class does not
/// open a second database or retain an executor.
class Stage081LocalNotificationRepository {
  Stage081LocalNotificationRepository({
    required LocalStoreTransactionBoundary transactions,
    required Stage081NotificationAuthorizationPort authorization,
    DateTime Function()? clock,
    String Function()? idGenerator,
  }) : _transactions = transactions,
       _authorization = authorization,
       _clock = clock ?? DateTime.now,
       _idGenerator = idGenerator ?? _newId;

  final LocalStoreTransactionBoundary _transactions;
  final Stage081NotificationAuthorizationPort _authorization;
  final DateTime Function() _clock;
  final String Function() _idGenerator;

  static String _newId() {
    final random = Random.secure();
    return List<int>.generate(16, (_) => random.nextInt(256))
        .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
        .join();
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
          AND branch_id IS NOT NULL))
      )
    ''');
    await executor.execute('''
      CREATE INDEX IF NOT EXISTS stage081_notifications_inbox
      ON $stage081NotificationsTable
        (workspace_id, recipient_user_id, is_dismissed, created_at_utc DESC)
    ''');
    await executor.execute('''
      CREATE TABLE IF NOT EXISTS $stage081ScheduledAlertsTable (
        alert_id TEXT PRIMARY KEY NOT NULL,
        workspace_id TEXT NOT NULL,
        recipient_user_id TEXT NOT NULL,
        deduplication_key TEXT NOT NULL,
        producer_kind TEXT NOT NULL,
        kind TEXT NOT NULL,
        title TEXT NOT NULL,
        message TEXT NOT NULL,
        due_at_utc TEXT NOT NULL,
        module_id TEXT,
        doctype_name TEXT,
        record_id TEXT,
        organization_id TEXT,
        company_id TEXT,
        branch_id TEXT,
        delivered_at_utc TEXT,
        UNIQUE (workspace_id, recipient_user_id, deduplication_key),
        CHECK ((module_id IS NULL AND doctype_name IS NULL
          AND record_id IS NULL AND organization_id IS NULL AND company_id IS NULL
          AND branch_id IS NULL) OR (module_id IS NOT NULL
          AND doctype_name IS NOT NULL AND record_id IS NOT NULL
          AND organization_id IS NOT NULL AND company_id IS NOT NULL
          AND branch_id IS NOT NULL))
      )
    ''');
    await executor.execute('''
      CREATE INDEX IF NOT EXISTS stage081_alerts_due
      ON $stage081ScheduledAlertsTable (due_at_utc, delivered_at_utc)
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
  }) {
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
    _transactions.ensureOpen();
    return _transactions.runRetryingWrite((transaction) async {
      await _requireDeliveryAccess(
        transaction,
        workspaceId,
        recipientUserId,
        target,
      );
      if (!await _authorization.mayProduce(
        transaction,
        workspaceId: workspaceId,
        producerEventId: producerEventId,
        producerKind: producerKind,
        recipientUserId: recipientUserId,
        target: target,
      )) {
        throw StateError('Notification producer is not authorized.');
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
        where: 'workspace_id = ? AND recipient_user_id = ? AND deduplication_key = ?',
        whereArgs: [workspaceId, recipientUserId, deduplicationKey],
        limit: 1,
      );
      final row = rows.single;
      if (!_sameNotificationRequest(
        row,
        workspaceId: workspaceId,
        recipientUserId: recipientUserId,
        deduplicationKey: deduplicationKey,
        producerKind: producerKind,
        kind: kind,
        title: presentation.title,
        message: presentation.message,
        target: target,
      )) {
        throw Stage081NotificationConflictException(deduplicationKey);
      }
      return _notification(row);
    });
  }

  Future<Stage081ScheduledAlert> schedule(Stage081ScheduledAlert alert) async {
    _validateIdentity(alert.workspaceId, 'workspaceId');
    _validateInput(
      alert.recipientUserId,
      alert.deduplicationKey,
      alert.kind,
    );
    final presentation = _presentationFor(alert.kind);
    if (!_producerKindMatchesNotification('scheduled.alert', alert.kind)) {
      throw ArgumentError.value(alert.kind, 'kind');
    }
    if (alert.alertId.trim().isEmpty || alert.alertId.length > 256) {
      throw ArgumentError.value(alert.alertId, 'alertId');
    }
    alert.target?.validate();
    _transactions.ensureOpen();
    return _transactions.runRetryingWrite((transaction) async {
      await _requireDeliveryAccess(
        transaction,
        alert.workspaceId,
        alert.recipientUserId,
        alert.target,
      );
      if (!await _authorization.mayProduce(
        transaction,
        workspaceId: alert.workspaceId,
        producerEventId: alert.deduplicationKey,
        producerKind: 'scheduled.alert',
        recipientUserId: alert.recipientUserId,
        target: alert.target,
      )) {
        throw StateError('Scheduled alert producer is not authorized.');
      }
      final values = <String, Object?>{
        'alert_id': alert.alertId,
        'workspace_id': alert.workspaceId,
        'recipient_user_id': alert.recipientUserId,
        'deduplication_key': alert.deduplicationKey,
        'producer_kind': 'scheduled.alert',
        'kind': alert.kind,
        'title': presentation.title,
        'message': presentation.message,
        'due_at_utc': alert.dueAtUtc.toUtc().toIso8601String(),
        ..._targetValues(alert.target),
      };
      await transaction.insert(
        stage081ScheduledAlertsTable,
        values,
        conflictAlgorithm: ConflictAlgorithm.ignore,
      );
      final rows = await transaction.query(
        stage081ScheduledAlertsTable,
        where: 'workspace_id = ? AND recipient_user_id = ? AND deduplication_key = ?',
        whereArgs: [alert.workspaceId, alert.recipientUserId, alert.deduplicationKey],
        limit: 1,
      );
      final row = rows.single;
      if (row['alert_id'] != alert.alertId ||
          row['kind'] != alert.kind ||
          row['title'] != presentation.title ||
          row['message'] != presentation.message ||
          !DateTime.parse(row['due_at_utc']! as String)
              .isAtSameMomentAs(alert.dueAtUtc.toUtc()) ||
          !_sameTarget(row, alert.target)) {
        throw Stage081NotificationConflictException(alert.deduplicationKey);
      }
      return Stage081ScheduledAlert(
        alertId: row['alert_id']! as String,
        workspaceId: row['workspace_id']! as String,
        recipientUserId: row['recipient_user_id']! as String,
        deduplicationKey: row['deduplication_key']! as String,
        kind: row['kind']! as String,
        dueAtUtc: DateTime.parse(row['due_at_utc']! as String),
        target: _target(row),
      );
    });
  }

  /// Materializes due alerts once. The unique notification key and delivered
  /// timestamp make retries safe after interruption.
  Future<int> deliverDue({int limit = 100}) {
    if (limit < 1 || limit > 1000) throw ArgumentError.value(limit, 'limit');
    _transactions.ensureOpen();
    return _transactions.runRetryingWrite((transaction) async {
      final now = _clock().toUtc();
      final rows = await transaction.query(
        stage081ScheduledAlertsTable,
        where: 'delivered_at_utc IS NULL AND due_at_utc <= ?',
        whereArgs: [now.toIso8601String()],
        orderBy: 'due_at_utc, alert_id',
        limit: limit,
      );
      var delivered = 0;
      for (final row in rows) {
        final target = _target(row);
        final recipientId = row['recipient_user_id']! as String;
        final workspaceId = row['workspace_id']! as String;
        if (!await _mayReceive(transaction, workspaceId, recipientId) ||
            !await _authorization.mayProduce(
              transaction,
              workspaceId: workspaceId,
              producerEventId: row['deduplication_key']! as String,
              producerKind: 'scheduled.alert',
              recipientUserId: recipientId,
              target: target,
            ) ||
            (target != null &&
                !await _authorization.mayAccessTarget(
                  transaction,
                  recipientId,
                  target,
                ))) {
          await transaction.update(
            stage081ScheduledAlertsTable,
            {'delivered_at_utc': now.toIso8601String()},
            where: 'alert_id = ? AND delivered_at_utc IS NULL',
            whereArgs: [row['alert_id']],
          );
          continue;
        }
        await _insertNotification(
          transaction,
          recipientUserId: recipientId,
          workspaceId: workspaceId,
          deduplicationKey: row['deduplication_key']! as String,
          producerKind: row['producer_kind']! as String,
          kind: row['kind']! as String,
          title: row['title']! as String,
          message: row['message']! as String,
          target: target,
        );
        final notificationRows = await transaction.query(
          stage081NotificationsTable,
          where: 'workspace_id = ? AND recipient_user_id = ? AND deduplication_key = ?',
          whereArgs: [workspaceId, recipientId, row['deduplication_key']],
          limit: 1,
        );
        final notificationRow = notificationRows.single;
        final presentation = _presentationFor(row['kind']! as String);
        if (!_sameNotificationRequest(
          notificationRow,
          workspaceId: workspaceId,
          recipientUserId: recipientId,
          deduplicationKey: row['deduplication_key']! as String,
          producerKind: row['producer_kind']! as String,
          kind: row['kind']! as String,
          title: presentation.title,
          message: presentation.message,
          target: target,
        )) {
          throw Stage081NotificationConflictException(
            row['deduplication_key']! as String,
          );
        }
        await transaction.update(
          stage081ScheduledAlertsTable,
          {'delivered_at_utc': now.toIso8601String()},
          where: 'alert_id = ? AND delivered_at_utc IS NULL',
          whereArgs: [row['alert_id']],
        );
        delivered++;
      }
      return delivered;
    });
  }

  Future<List<Stage081Notification>> inbox(
    String workspaceId,
    String recipientUserId,
  ) async {
    _validateIdentity(workspaceId, 'workspaceId');
    _validateIdentity(recipientUserId, 'recipientUserId');
    _transactions.ensureOpen();
    return _transactions.runReadTransaction((transaction) async {
      if (!await _mayReceive(transaction, workspaceId, recipientUserId)) {
        return const [];
      }
      final rows = await transaction.query(
        stage081NotificationsTable,
        where: 'workspace_id = ? AND recipient_user_id = ? AND is_dismissed = 0',
        whereArgs: [workspaceId, recipientUserId],
        orderBy: 'created_at_utc DESC, notification_id DESC',
      );
      final visible = <Stage081Notification>[];
      for (final row in rows) {
        final target = _target(row);
        if (target != null &&
            !await _authorization.mayAccessTarget(
              transaction,
              recipientUserId,
              target,
            )) {
          continue;
        }
        visible.add(_notification(row));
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
    _transactions.ensureOpen();
    return _transactions.runReadTransaction((transaction) async {
      if (!await _mayReceive(transaction, workspaceId, recipientUserId)) {
        return null;
      }
      final rows = await transaction.query(
        stage081NotificationsTable,
        where: 'notification_id = ? AND workspace_id = ? AND recipient_user_id = ? AND is_dismissed = 0',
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
    _transactions.ensureOpen();
    return _transactions.runRetryingWrite((transaction) async {
      if (!await _mayReceive(transaction, workspaceId, recipientUserId)) {
        return false;
      }
      final rows = await transaction.query(
        stage081NotificationsTable,
        where: 'notification_id = ? AND workspace_id = ? AND recipient_user_id = ?',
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
      await transaction.update(
        stage081NotificationsTable,
        {column: 1},
        where: 'notification_id = ? AND workspace_id = ? AND recipient_user_id = ?',
        whereArgs: [notificationId, workspaceId, recipientUserId],
      );
      return true;
    });
  }

  Future<void> _requireDeliveryAccess(
    DatabaseExecutor executor,
    String workspaceId,
    String recipientId,
    Stage081NotificationTarget? target,
  ) async {
    if (!await _mayReceive(executor, workspaceId, recipientId) ||
        (target != null && target.workspaceId != workspaceId) ||
        (target != null &&
            !await _authorization.mayAccessTarget(
              executor,
              recipientId,
              target,
            ))) {
      throw StateError('Notification delivery is not authorized.');
    }
  }

  Future<bool> _mayReceive(
    DatabaseExecutor executor,
    String workspaceId,
    String userId,
  ) async {
    if (!await _authorization.mayReceive(executor, workspaceId, userId)) {
      return false;
    }
    return true;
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
    await executor.insert(
      stage081NotificationsTable,
      {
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
      },
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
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
        'record.created' || 'record.updated' || 'record.transitioned' =>
          (title: 'Record activity', message: 'A record you can access changed.'),
        'record.deleted' =>
          (title: 'Record activity', message: 'A record may no longer be available.'),
        'task.created' || 'task.assigned' || 'task.updated' =>
          (title: 'Task activity', message: 'A task you can access was updated.'),
        'scheduled.alert' =>
          (title: 'Scheduled reminder', message: 'A scheduled reminder is due.'),
        _ => throw ArgumentError.value(kind, 'kind', 'Unsupported notification kind.'),
      };

  static void _validateProducerKind(String value) {
    if (!const {
      'task.history',
      'scheduled.alert',
      'record.lifecycle',
    }.contains(value)) {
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
    'scheduled.alert' => kind == 'scheduled.alert',
    'record.lifecycle' => const {
      'record.created',
      'record.updated',
      'record.transitioned',
      'record.deleted',
    }.contains(kind),
    _ => false,
  };

  static void _validateIdentity(String value, String name) {
    if (value.trim().isEmpty || value.length > 256) {
      throw ArgumentError.value(value, name);
    }
  }

}
