import 'package:sqflite_common/sqlite_api.dart';
import 'package:ventio_core/ventio_core.dart';

import '../identity/local_identity_repository.dart';
import '../local_data/local_store_contracts.dart';
import 'local_task_models.dart';

const localTasksTableName = 'local_tasks';
const localTaskHistoryTableName = 'local_task_history';

/// Must resolve record and workflow access from current local policy using the
/// supplied executor. Implementations must not use cached task/record content
/// or open another connection.
abstract interface class LocalTaskTargetAccessPort {
  Future<bool> mayReadTargetWithin(
    DatabaseExecutor executor, {
    required String userId,
    required LocalTaskTarget target,
  });
}

class LocalTaskRepository {
  LocalTaskRepository({
    required this.transactions,
    required this.identity,
    required this.targetAccess,
    DateTime Function()? clock,
    String Function()? newId,
  }) : clock = clock ?? DateTime.now,
       newId = newId ?? generateLocalIdentityId;

  final LocalStoreTransactionBoundary transactions;
  final LocalOperationAuthorizationPort identity;
  final LocalTaskTargetAccessPort targetAccess;
  final DateTime Function() clock;
  final String Function() newId;

  static Future<void> createTables(DatabaseExecutor executor) async {
    await executor.execute('''
      CREATE TABLE IF NOT EXISTS $localTasksTableName (
        workspace_id TEXT NOT NULL,
        task_id TEXT NOT NULL,
        owner_user_id TEXT NOT NULL,
        assignee_user_id TEXT NOT NULL,
        title TEXT NOT NULL CHECK (length(title) BETWEEN 1 AND 120),
        target_kind TEXT NOT NULL CHECK (target_kind IN ('RECORD', 'WORKFLOW')),
        target_json TEXT NOT NULL,
        due_at_utc TEXT,
        status TEXT NOT NULL CHECK (status IN (
          'OPEN', 'IN_PROGRESS', 'COMPLETED', 'CANCELLED'
        )),
        revision INTEGER NOT NULL CHECK (revision > 0),
        idempotency_key TEXT NOT NULL,
        created_at_utc TEXT NOT NULL,
        updated_at_utc TEXT NOT NULL,
        PRIMARY KEY (workspace_id, task_id),
        UNIQUE (workspace_id, owner_user_id, idempotency_key),
        FOREIGN KEY (workspace_id) REFERENCES local_workspace(workspace_id)
          ON DELETE CASCADE,
        FOREIGN KEY (workspace_id, owner_user_id)
          REFERENCES local_users(workspace_id, user_id),
        FOREIGN KEY (workspace_id, assignee_user_id)
          REFERENCES local_users(workspace_id, user_id)
      )
    ''');
    await executor.execute('''
      CREATE INDEX IF NOT EXISTS local_tasks_assignee_status_updated
      ON $localTasksTableName(workspace_id, assignee_user_id, status,
        updated_at_utc DESC, task_id)
    ''');
    await executor.execute('''
      CREATE TABLE IF NOT EXISTS $localTaskHistoryTableName (
        workspace_id TEXT NOT NULL,
        event_id TEXT NOT NULL,
        task_id TEXT NOT NULL,
        actor_user_id TEXT NOT NULL,
        action TEXT NOT NULL CHECK (action IN (
          'CREATED', 'ASSIGNED', 'REASSIGNED', 'COMPLETED', 'CANCELLED'
        )),
        previous_assignee_user_id TEXT,
        assignee_user_id TEXT NOT NULL,
        previous_status TEXT CHECK (previous_status IS NULL OR previous_status IN (
          'OPEN', 'IN_PROGRESS', 'COMPLETED', 'CANCELLED'
        )),
        status TEXT NOT NULL CHECK (status IN (
          'OPEN', 'IN_PROGRESS', 'COMPLETED', 'CANCELLED'
        )),
        previous_due_at_utc TEXT,
        due_at_utc TEXT,
        revision INTEGER NOT NULL CHECK (revision > 0),
        occurred_at_utc TEXT NOT NULL,
        PRIMARY KEY (workspace_id, event_id),
        FOREIGN KEY (workspace_id, task_id)
          REFERENCES $localTasksTableName(workspace_id, task_id)
          ON DELETE CASCADE
      )
    ''');
    await executor.execute('''
      CREATE INDEX IF NOT EXISTS local_task_history_task_order
      ON $localTaskHistoryTableName(workspace_id, task_id, revision, event_id)
    ''');
    await executor.execute('''
      CREATE TRIGGER IF NOT EXISTS local_task_history_no_update
      BEFORE UPDATE ON $localTaskHistoryTableName
      BEGIN
        SELECT RAISE(ABORT, 'Local task history is append-only.');
      END
    ''');
    await executor.execute('''
      CREATE TRIGGER IF NOT EXISTS local_task_history_no_delete
      BEFORE DELETE ON $localTaskHistoryTableName
      BEGIN
        SELECT RAISE(ABORT, 'Local task history is append-only.');
      END
    ''');
  }

  Future<LocalTask> createTask({
    required LocalTaskTarget target,
    required String assigneeUserId,
    required String title,
    required String idempotencyKey,
    DateTime? dueAt,
  }) async {
    transactions.ensureOpen();
    await _ensureTables();
    target.validate();
    final normalizedTitle = _validateTitle(title);
    _validateIdempotencyKey(idempotencyKey);
    _validateUserId(assigneeUserId);
    final dueAtUtc = dueAt?.toUtc();
    return transactions.runRetryingWrite((transaction) async {
      await identity.requireLocalPermissionWithin(
        transaction,
        'platform.records.create',
      );
      final actor = _currentSession();
      await _requireActiveUser(transaction, actor.workspaceId, actor.userId);
      await _requireActiveUser(transaction, actor.workspaceId, assigneeUserId);
      await _requireTargetRead(transaction, actor.userId, target);

      final existing = await transaction.query(
        localTasksTableName,
        where: 'workspace_id = ? AND owner_user_id = ? AND idempotency_key = ?',
        whereArgs: [actor.workspaceId, actor.userId, idempotencyKey],
        limit: 1,
      );
      if (existing.isNotEmpty) {
        final row = existing.single;
        final originalAssignment = await transaction.query(
          localTaskHistoryTableName,
          columns: const ['assignee_user_id'],
          where: 'workspace_id = ? AND task_id = ? AND revision = 1',
          whereArgs: [actor.workspaceId, row['task_id']],
          limit: 1,
        );
        if (originalAssignment.length != 1 ||
            originalAssignment.single['assignee_user_id'] != assigneeUserId ||
            row['title'] != normalizedTitle ||
            row['target_json'] != localTaskTargetJson(target) ||
            row['due_at_utc'] != dueAtUtc?.toIso8601String()) {
          throw _invalid('LOCAL_TASK_IDEMPOTENCY_CONFLICT');
        }
        return _decodeTask(row, target: target);
      }

      final now = clock().toUtc();
      final nowText = now.toIso8601String();
      final taskId = newId();
      final status = LocalTaskStatus.open;
      await transaction.insert(localTasksTableName, {
        'workspace_id': actor.workspaceId,
        'task_id': taskId,
        'owner_user_id': actor.userId,
        'assignee_user_id': assigneeUserId,
        'title': normalizedTitle,
        'target_kind': _targetKind(target),
        'target_json': localTaskTargetJson(target),
        'due_at_utc': dueAtUtc?.toIso8601String(),
        'status': localTaskStatusToStorage(status),
        'revision': 1,
        'idempotency_key': idempotencyKey,
        'created_at_utc': nowText,
        'updated_at_utc': nowText,
      });
      await _appendHistory(
        transaction,
        workspaceId: actor.workspaceId,
        taskId: taskId,
        actorUserId: actor.userId,
        action: assigneeUserId == actor.userId
            ? LocalTaskHistoryAction.created
            : LocalTaskHistoryAction.assigned,
        previousAssigneeUserId: null,
        assigneeUserId: assigneeUserId,
        previousStatus: null,
        status: status,
        previousDueAtUtc: null,
        dueAtUtc: dueAtUtc,
        revision: 1,
        occurredAtUtc: now,
      );
      return LocalTask(
        taskId: taskId,
        workspaceId: actor.workspaceId,
        ownerUserId: actor.userId,
        assigneeUserId: assigneeUserId,
        title: normalizedTitle,
        dueAtUtc: dueAtUtc,
        status: status,
        revision: 1,
        createdAtUtc: now,
        updatedAtUtc: now,
        target: target,
        targetUnavailable: false,
      );
    });
  }

  /// Returns only tasks assigned to the current local user. A task remains
  /// visible to its assignee when its target has become inaccessible, but the
  /// target reference is suppressed and no record content is returned.
  Future<List<LocalTask>> listAssignedTasks({
    LocalTaskStatus? status,
    int limit = 100,
  }) => _listTasks(
    assigneeUserId: true,
    status: status,
    limit: limit,
  );

  /// Returns tasks created by the current local user, including tasks assigned
  /// to another active account, subject to the same target reauthorization.
  Future<List<LocalTask>> listOwnedTasks({
    LocalTaskStatus? status,
    int limit = 100,
  }) => _listTasks(
    assigneeUserId: false,
    status: status,
    limit: limit,
  );

  Future<List<LocalTask>> _listTasks({
    required bool assigneeUserId,
    LocalTaskStatus? status,
    required int limit,
  }) async {
    transactions.ensureOpen();
    await _ensureTables();
    if (limit < 1 || limit > 200) throw ArgumentError.value(limit, 'limit');
    return transactions.runReadTransaction((transaction) async {
      await identity.requireLocalPermissionWithin(
        transaction,
        'platform.records.read',
      );
      final actor = _currentSession();
      await _requireActiveUser(transaction, actor.workspaceId, actor.userId);
      final principalColumn = assigneeUserId
          ? 'assignee_user_id'
          : 'owner_user_id';
      final rows = await transaction.query(
        localTasksTableName,
        where: 'workspace_id = ? AND $principalColumn = ?${status == null ? '' : ' AND status = ?'}',
        whereArgs: [
          actor.workspaceId,
          actor.userId,
          if (status != null) localTaskStatusToStorage(status),
        ],
        orderBy: 'updated_at_utc DESC, task_id ASC',
        limit: limit,
      );
      final result = <LocalTask>[];
      for (final row in rows) {
        LocalTaskTarget target;
        try {
          target = decodeLocalTaskTarget(row['target_json']! as String);
          if (!await _mayReadTarget(transaction, actor.userId, target)) {
            result.add(_decodeTask(row, targetUnavailable: true));
            continue;
          }
        } on FormatException {
          result.add(_decodeTask(row, targetUnavailable: true));
          continue;
        }
        result.add(_decodeTask(row, target: target));
      }
      return List.unmodifiable(result);
    });
  }

  Future<LocalTask> reassignTask({
    required String taskId,
    required String assigneeUserId,
    required int expectedRevision,
  }) async {
    transactions.ensureOpen();
    await _ensureTables();
    _validateTaskId(taskId);
    _validateUserId(assigneeUserId);
    if (expectedRevision < 1) throw ArgumentError.value(expectedRevision);
    return transactions.runRetryingWrite((transaction) async {
      await identity.requireLocalPermissionWithin(
        transaction,
        'platform.records.update',
      );
      final actor = _currentSession();
      await _requireActiveUser(transaction, actor.workspaceId, actor.userId);
      final row = await _requireTaskWithin(
        transaction,
        actor.workspaceId,
        taskId,
      );
      final current = _decodeTask(row);
      if (actor.userId != current.ownerUserId &&
          actor.userId != current.assigneeUserId) {
        throw _denied();
      }
      if (current.status == LocalTaskStatus.completed ||
          current.status == LocalTaskStatus.cancelled) {
        throw _invalid('LOCAL_TASK_NOT_ACTIVE');
      }
      if (current.revision != expectedRevision) {
        throw _invalid('LOCAL_TASK_STALE_REVISION');
      }
      final target = current.target;
      if (target == null) throw _denied();
      await _requireTargetRead(transaction, actor.userId, target);
      await _requireActiveUser(transaction, actor.workspaceId, assigneeUserId);
      final now = clock().toUtc();
      final nextRevision = current.revision + 1;
      final count = await transaction.update(
        localTasksTableName,
        {
          'assignee_user_id': assigneeUserId,
          'revision': nextRevision,
          'updated_at_utc': now.toIso8601String(),
        },
        where: 'workspace_id = ? AND task_id = ? AND revision = ?',
        whereArgs: [actor.workspaceId, taskId, expectedRevision],
      );
      if (count != 1) throw _invalid('LOCAL_TASK_STALE_REVISION');
      await _appendHistory(
        transaction,
        workspaceId: actor.workspaceId,
        taskId: taskId,
        actorUserId: actor.userId,
        action: current.assigneeUserId == assigneeUserId
            ? LocalTaskHistoryAction.assigned
            : LocalTaskHistoryAction.reassigned,
        previousAssigneeUserId: current.assigneeUserId,
        assigneeUserId: assigneeUserId,
        previousStatus: current.status,
        status: current.status,
        previousDueAtUtc: current.dueAtUtc,
        dueAtUtc: current.dueAtUtc,
        revision: nextRevision,
        occurredAtUtc: now,
      );
      return LocalTask(
        taskId: current.taskId,
        workspaceId: current.workspaceId,
        ownerUserId: current.ownerUserId,
        assigneeUserId: assigneeUserId,
        title: current.title,
        dueAtUtc: current.dueAtUtc,
        status: current.status,
        revision: nextRevision,
        createdAtUtc: current.createdAtUtc,
        updatedAtUtc: now,
        target: target,
        targetUnavailable: false,
      );
    });
  }

  Future<LocalTask> completeTask({
    required String taskId,
    required int expectedRevision,
  }) async {
    transactions.ensureOpen();
    await _ensureTables();
    _validateTaskId(taskId);
    if (expectedRevision < 1) throw ArgumentError.value(expectedRevision);
    return transactions.runRetryingWrite((transaction) async {
      await identity.requireLocalPermissionWithin(
        transaction,
        'platform.records.update',
      );
      final actor = _currentSession();
      await _requireActiveUser(transaction, actor.workspaceId, actor.userId);
      final row = await _requireTaskWithin(
        transaction,
        actor.workspaceId,
        taskId,
      );
      final current = _decodeTask(row);
      if (actor.userId != current.ownerUserId &&
          actor.userId != current.assigneeUserId) {
        throw _denied();
      }
      if (current.status == LocalTaskStatus.completed ||
          current.status == LocalTaskStatus.cancelled) {
        throw _invalid('LOCAL_TASK_NOT_ACTIVE');
      }
      if (current.revision != expectedRevision) {
        throw _invalid('LOCAL_TASK_STALE_REVISION');
      }
      final target = current.target;
      if (target == null) throw _denied();
      await _requireTargetRead(transaction, actor.userId, target);
      final now = clock().toUtc();
      final nextRevision = current.revision + 1;
      final status = LocalTaskStatus.completed;
      final count = await transaction.update(
        localTasksTableName,
        {
          'status': localTaskStatusToStorage(status),
          'revision': nextRevision,
          'updated_at_utc': now.toIso8601String(),
        },
        where: 'workspace_id = ? AND task_id = ? AND revision = ?',
        whereArgs: [actor.workspaceId, taskId, expectedRevision],
      );
      if (count != 1) throw _invalid('LOCAL_TASK_STALE_REVISION');
      await _appendHistory(
        transaction,
        workspaceId: actor.workspaceId,
        taskId: taskId,
        actorUserId: actor.userId,
        action: LocalTaskHistoryAction.completed,
        previousAssigneeUserId: current.assigneeUserId,
        assigneeUserId: current.assigneeUserId,
        previousStatus: current.status,
        status: status,
        previousDueAtUtc: current.dueAtUtc,
        dueAtUtc: current.dueAtUtc,
        revision: nextRevision,
        occurredAtUtc: now,
      );
      return LocalTask(
        taskId: current.taskId,
        workspaceId: current.workspaceId,
        ownerUserId: current.ownerUserId,
        assigneeUserId: current.assigneeUserId,
        title: current.title,
        dueAtUtc: current.dueAtUtc,
        status: status,
        revision: nextRevision,
        createdAtUtc: current.createdAtUtc,
        updatedAtUtc: now,
        target: target,
        targetUnavailable: false,
      );
    });
  }

  Future<List<LocalTaskHistoryEvent>> readTaskHistory(String taskId) async {
    transactions.ensureOpen();
    await _ensureTables();
    _validateTaskId(taskId);
    return transactions.runReadTransaction((transaction) async {
      await identity.requireLocalPermissionWithin(
        transaction,
        'platform.records.read',
      );
      final actor = _currentSession();
      final task = _decodeTask(
        await _requireTaskWithin(transaction, actor.workspaceId, taskId),
      );
      if (actor.userId != task.ownerUserId &&
          actor.userId != task.assigneeUserId) {
        throw _denied();
      }
      final target = task.target;
      if (target == null) throw _denied();
      await _requireTargetRead(transaction, actor.userId, target);
      final rows = await transaction.query(
        localTaskHistoryTableName,
        where: 'workspace_id = ? AND task_id = ?',
        whereArgs: [actor.workspaceId, taskId],
        orderBy: 'revision ASC, event_id ASC',
      );
      return List.unmodifiable(rows.map(_decodeHistory));
    });
  }

  /// Resolves a task for a safe task deep link. The caller must be its current
  /// owner or assignee and retain read access to the linked target.
  Future<LocalTask> getTask(String taskId) async {
    transactions.ensureOpen();
    await _ensureTables();
    _validateTaskId(taskId);
    return transactions.runReadTransaction((transaction) async {
      await identity.requireLocalPermissionWithin(
        transaction,
        'platform.records.read',
      );
      final actor = _currentSession();
      await _requireActiveUser(transaction, actor.workspaceId, actor.userId);
      final task = _decodeTask(
        await _requireTaskWithin(transaction, actor.workspaceId, taskId),
      );
      if (actor.userId != task.ownerUserId &&
          actor.userId != task.assigneeUserId) {
        throw _denied();
      }
      final target = task.target;
      if (target == null) throw _denied();
      await _requireTargetRead(transaction, actor.userId, target);
      return task;
    });
  }

  LocalWorkspaceSession _currentSession() {
    final session = identity.authenticatedLocalSession;
    if (session == null) {
      throw const ExtensionStoreException(
        'LOCAL_AUTH_REQUIRED',
        'Sign in to the local workspace before using local tasks.',
      );
    }
    return session;
  }

  Future<void> _requireActiveUser(
    DatabaseExecutor executor,
    String workspaceId,
    String userId,
  ) async {
    final rows = await executor.query(
      'local_users',
      columns: const ['state'],
      where: 'workspace_id = ? AND user_id = ?',
      whereArgs: [workspaceId, userId],
      limit: 1,
    );
    if (rows.isEmpty || rows.single['state'] != 'ACTIVE') throw _denied();
  }

  Future<void> _requireTargetRead(
    DatabaseExecutor executor,
    String userId,
    LocalTaskTarget target,
  ) async {
    if (!await _mayReadTarget(executor, userId, target)) {
      throw _denied();
    }
  }

  Future<bool> _mayReadTarget(
    DatabaseExecutor executor,
    String userId,
    LocalTaskTarget target,
  ) async {
    try {
      return await targetAccess.mayReadTargetWithin(
        executor,
        userId: userId,
        target: target,
      );
    } on ExtensionStoreException catch (error) {
      if (error.code == 'LOCAL_RECORD_PERMISSION_DENIED' ||
          error.code == 'LOCAL_TASK_TARGET_UNAVAILABLE') {
        return false;
      }
      rethrow;
    }
  }

  Future<void> _ensureTables() async {
    await transactions.runRetryingWrite(createTables);
  }

  Future<Map<String, Object?>> _requireTaskWithin(
    DatabaseExecutor executor,
    String workspaceId,
    String taskId,
  ) async {
    final rows = await executor.query(
      localTasksTableName,
      where: 'workspace_id = ? AND task_id = ?',
      whereArgs: [workspaceId, taskId],
      limit: 1,
    );
    if (rows.isEmpty) throw _denied();
    return rows.single;
  }

  Future<void> _appendHistory(
    DatabaseExecutor transaction, {
    required String workspaceId,
    required String taskId,
    required String actorUserId,
    required LocalTaskHistoryAction action,
    required String? previousAssigneeUserId,
    required String assigneeUserId,
    required LocalTaskStatus? previousStatus,
    required LocalTaskStatus status,
    required DateTime? previousDueAtUtc,
    required DateTime? dueAtUtc,
    required int revision,
    required DateTime occurredAtUtc,
  }) async {
    await transaction.insert(localTaskHistoryTableName, {
      'workspace_id': workspaceId,
      'event_id': newId(),
      'task_id': taskId,
      'actor_user_id': actorUserId,
      'action': localTaskHistoryActionToStorage(action),
      'previous_assignee_user_id': previousAssigneeUserId,
      'assignee_user_id': assigneeUserId,
      'previous_status': previousStatus == null
          ? null
          : localTaskStatusToStorage(previousStatus),
      'status': localTaskStatusToStorage(status),
      'previous_due_at_utc': previousDueAtUtc?.toUtc().toIso8601String(),
      'due_at_utc': dueAtUtc?.toUtc().toIso8601String(),
      'revision': revision,
      'occurred_at_utc': occurredAtUtc.toUtc().toIso8601String(),
    });
  }

  LocalTask _decodeTask(
    Map<String, Object?> row, {
    LocalTaskTarget? target,
    bool targetUnavailable = false,
  }) {
    LocalTaskTarget? decodedTarget = target;
    var unavailable = targetUnavailable;
    if (!unavailable && decodedTarget == null) {
      try {
        decodedTarget = decodeLocalTaskTarget(row['target_json']! as String);
      } on FormatException {
        unavailable = true;
      }
    }
    if (!unavailable &&
        row['target_kind'] != _targetKind(decodedTarget!)) {
      decodedTarget = null;
      unavailable = true;
    }
    return LocalTask(
      taskId: row['task_id']! as String,
      workspaceId: row['workspace_id']! as String,
      ownerUserId: row['owner_user_id']! as String,
      assigneeUserId: row['assignee_user_id']! as String,
      title: row['title']! as String,
      dueAtUtc: _parseUtc(row['due_at_utc']),
      status: localTaskStatusFromStorage(row['status']),
      revision: row['revision']! as int,
      createdAtUtc: _parseUtc(row['created_at_utc'])!,
      updatedAtUtc: _parseUtc(row['updated_at_utc'])!,
      target: unavailable ? null : decodedTarget,
      targetUnavailable: unavailable,
    );
  }

  LocalTaskHistoryEvent _decodeHistory(Map<String, Object?> row) =>
      LocalTaskHistoryEvent(
        eventId: row['event_id']! as String,
        taskId: row['task_id']! as String,
        workspaceId: row['workspace_id']! as String,
        actorUserId: row['actor_user_id']! as String,
        action: _historyActionFromStorage(row['action']),
        previousAssigneeUserId: row['previous_assignee_user_id'] as String?,
        assigneeUserId: row['assignee_user_id']! as String,
        previousStatus: row['previous_status'] == null
            ? null
            : localTaskStatusFromStorage(row['previous_status']),
        status: localTaskStatusFromStorage(row['status']),
        previousDueAtUtc: _parseUtc(row['previous_due_at_utc']),
        dueAtUtc: _parseUtc(row['due_at_utc']),
        occurredAtUtc: _parseUtc(row['occurred_at_utc'])!,
        revision: row['revision']! as int,
      );
}

LocalTaskHistoryAction _historyActionFromStorage(Object? value) => switch (value) {
  'CREATED' => LocalTaskHistoryAction.created,
  'ASSIGNED' => LocalTaskHistoryAction.assigned,
  'REASSIGNED' => LocalTaskHistoryAction.reassigned,
  'COMPLETED' => LocalTaskHistoryAction.completed,
  'CANCELLED' => LocalTaskHistoryAction.cancelled,
  _ => throw const FormatException('A stored task history action is invalid.'),
};

DateTime? _parseUtc(Object? value) => value == null
    ? null
    : DateTime.parse(value as String).toUtc();

String _targetKind(LocalTaskTarget target) => switch (target) {
  LocalTaskRecordTarget() => 'RECORD',
  LocalTaskWorkflowTarget() => 'WORKFLOW',
};

String _validateTitle(String value) {
  final title = value.trim();
  if (title.isEmpty || title.length > 120 || title.contains('\n')) {
    throw _invalid('LOCAL_TASK_TITLE_INVALID');
  }
  return title;
}

void _validateIdempotencyKey(String value) {
  if (!RegExp(r'^[A-Za-z0-9][A-Za-z0-9._:-]{7,119}$').hasMatch(value)) {
    throw _invalid('LOCAL_TASK_IDEMPOTENCY_KEY_INVALID');
  }
}

void _validateTaskId(String value) {
  if (value.trim().isEmpty || value.length > 200) {
    throw _invalid('LOCAL_TASK_ID_INVALID');
  }
}

void _validateUserId(String value) {
  if (value.trim().isEmpty || value.length > 200) {
    throw _invalid('LOCAL_TASK_ASSIGNEE_INVALID');
  }
}

ExtensionStoreException _denied() => const ExtensionStoreException(
  'LOCAL_TASK_UNAVAILABLE',
  'The local task or linked record is unavailable under current policy.',
);

ExtensionStoreException _invalid(String code) => ExtensionStoreException(
  code,
  'The local task request is invalid under current policy.',
);
