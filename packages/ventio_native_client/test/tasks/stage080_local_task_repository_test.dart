import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/identity/local_identity_repository.dart';
import 'package:ventio_native_client/src/local_data/local_store_transaction.dart';
import 'package:ventio_native_client/src/local_data/local_store_contracts.dart'
    show ExtensionStoreException;
import 'package:ventio_native_client/src/tasks/local_task_models.dart';
import 'package:ventio_native_client/src/tasks/local_task_repository.dart';

void main() {
  late Directory temporary;
  late String databasePath;
  late Database database;
  late LocalStoreTransactionCoordinator transactions;
  late LocalIdentityRepository identity;
  late LocalTaskRepository repository;
  late _TargetAccess targetAccess;
  late DateTime now;
  var generatedId = 0;

  String newId() {
    generatedId++;
    final suffix = generatedId.toRadixString(16).padLeft(12, '0');
    return '00000000-0000-4000-8000-$suffix';
  }

  Future<void> addActiveUser(String userId) async {
    await database.insert('local_users', {
      'user_id': userId,
      'workspace_id': identity.authenticatedLocalSession!.workspaceId,
      'username': userId,
      'username_key': userId,
      'display_name': userId,
      'password_verifier': 'test-verifier',
      'state': 'ACTIVE',
      'created_at_utc': now.toIso8601String(),
      'updated_at_utc': now.toIso8601String(),
    });
  }

  LocalTaskTarget recordTarget() => const LocalTaskRecordTarget(
    moduleId: 'sales',
    docTypeName: 'Invoice',
    recordId: 'invoice-1',
    organizationId: 'org-1',
    companyId: 'company-1',
    branchId: 'branch-1',
  );

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    temporary = await Directory.systemTemp.createTemp('ventio_stage080_');
    final openedDirectory = temporary;
    addTearDown(() => openedDirectory.delete(recursive: true));
    databasePath =
        '${temporary.path}${Platform.pathSeparator}workspace.sqlite3';
    database = await databaseFactoryFfi.openDatabase(databasePath);
    transactions = LocalStoreTransactionCoordinator(database, databasePath);
    final openedTransactions = transactions;
    addTearDown(openedTransactions.close);
    await database.execute('PRAGMA foreign_keys = ON');
    await _createIdentitySchema(database);
    now = DateTime.utc(2026, 12, 6, 12);
    identity = LocalIdentityRepository(
      transactions: transactions,
      enforceIdentity: true,
      clock: () => now,
    );
    final openedIdentity = identity;
    addTearDown(openedIdentity.signOutLocalOwner);
    await identity.createLocalWorkspace(
      workspaceName: 'Task workspace',
      ownerDisplayName: 'Task Owner',
      username: 'task.owner',
      password: 'Sufficiently-long-owner-2026!',
    );
    generatedId = 0;
    targetAccess = _TargetAccess();
    repository = LocalTaskRepository(
      transactions: transactions,
      identity: identity,
      targetAccess: targetAccess,
      clock: () => now,
      newId: newId,
    );
  });

  test('record and workflow targets round-trip as immutable references', () {
    final record = recordTarget();
    expect(LocalTaskTarget.fromJson(record.toJson()).toJson(), record.toJson());
    final workflow = LocalTaskWorkflowTarget(
      WorkflowInstanceReference(
        instanceId: '00000000-0000-4000-8000-000000000001',
        workflowId: 'invoice-approval',
        workflowVersion: 2,
        stateId: 'manager_review',
        revision: 3,
        moduleId: 'sales',
        docTypeName: 'Invoice',
        recordId: 'invoice-1',
        organizationId: 'org-1',
        companyId: 'company-1',
        branchId: 'branch-1',
      ),
    );
    final decoded = LocalTaskTarget.fromJson(workflow.toJson());
    expect(decoded, isA<LocalTaskWorkflowTarget>());
    expect(
      (decoded as LocalTaskWorkflowTarget).reference.toJson(),
      workflow.reference.toJson(),
    );
  });

  test(
    'create, reassign and complete persist ordered lifecycle history',
    () async {
      await addActiveUser('user-assignee');
      final dueAt = DateTime.utc(2026, 12, 10, 9);
      final created = await repository.createTask(
        target: recordTarget(),
        assigneeUserId: 'user-assignee',
        title: 'Review invoice',
        dueAt: dueAt,
        idempotencyKey: 'request-0001',
      );
      expect(created.status, LocalTaskStatus.open);
      expect(created.dueAtUtc, dueAt);
      expect(created.ownerUserId, identity.authenticatedLocalSession!.userId);

      final ownerId = identity.authenticatedLocalSession!.userId;
      final reassigned = await repository.reassignTask(
        taskId: created.taskId,
        assigneeUserId: ownerId,
        expectedRevision: created.revision,
      );
      final completed = await repository.completeTask(
        taskId: created.taskId,
        expectedRevision: reassigned.revision,
      );
      expect(completed.status, LocalTaskStatus.completed);

      final history = await repository.readTaskHistory(created.taskId);
      expect(history.map((event) => event.action), [
        LocalTaskHistoryAction.assigned,
        LocalTaskHistoryAction.reassigned,
        LocalTaskHistoryAction.completed,
      ]);
      expect(history.map((event) => event.revision), [1, 2, 3]);
      expect(history.last.actorUserId, ownerId);
      expect(history.first.dueAtUtc, dueAt);
      expect(history.last.previousDueAtUtc, dueAt);
    },
  );

  test(
    'repeated create is idempotent and changed payload is rejected',
    () async {
      final request = {
        'target': recordTarget(),
        'assigneeUserId': identity.authenticatedLocalSession!.userId,
        'title': 'Review invoice',
        'idempotencyKey': 'request-0002',
      };
      final first = await repository.createTask(
        target: request['target']! as LocalTaskTarget,
        assigneeUserId: request['assigneeUserId']! as String,
        title: request['title']! as String,
        idempotencyKey: request['idempotencyKey']! as String,
      );
      final duplicate = await repository.createTask(
        target: request['target']! as LocalTaskTarget,
        assigneeUserId: request['assigneeUserId']! as String,
        title: request['title']! as String,
        idempotencyKey: request['idempotencyKey']! as String,
      );
      expect(duplicate.taskId, first.taskId);

      await expectLater(
        repository.createTask(
          target: recordTarget(),
          assigneeUserId: request['assigneeUserId']! as String,
          title: 'Different task',
          idempotencyKey: request['idempotencyKey']! as String,
        ),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'LOCAL_TASK_IDEMPOTENCY_CONFLICT',
          ),
        ),
      );
      expect(await repository.readTaskHistory(first.taskId), hasLength(1));
    },
  );

  test(
    'create replay keeps its original assignee after reassignment',
    () async {
      await addActiveUser('user-original-assignee');
      final originalAssignee = 'user-original-assignee';
      final request = {
        'target': recordTarget(),
        'assigneeUserId': originalAssignee,
        'title': 'Review invoice',
        'idempotencyKey': 'request-reassigned-01',
      };
      final created = await repository.createTask(
        target: request['target']! as LocalTaskTarget,
        assigneeUserId: request['assigneeUserId']! as String,
        title: request['title']! as String,
        idempotencyKey: request['idempotencyKey']! as String,
      );
      final currentAssignee = identity.authenticatedLocalSession!.userId;
      final reassigned = await repository.reassignTask(
        taskId: created.taskId,
        assigneeUserId: currentAssignee,
        expectedRevision: created.revision,
      );

      final replayed = await repository.createTask(
        target: request['target']! as LocalTaskTarget,
        assigneeUserId: request['assigneeUserId']! as String,
        title: request['title']! as String,
        idempotencyKey: request['idempotencyKey']! as String,
      );

      expect(replayed.taskId, created.taskId);
      expect(replayed.assigneeUserId, currentAssignee);
      expect(replayed.revision, reassigned.revision);
      expect(
        (await repository.readTaskHistory(
          created.taskId,
        )).map((event) => event.action),
        [LocalTaskHistoryAction.assigned, LocalTaskHistoryAction.reassigned],
      );
    },
  );

  test(
    'assigned user sees only their tasks and needs update permission to complete',
    () async {
      final member = await identity.createLocalUser(
        username: 'task.member',
        displayName: 'Task Member',
        password: 'Sufficiently-long-member-2026!',
      );
      final memberRole = (await identity.listLocalRoles()).singleWhere(
        (role) => role.isDefaultMemberRole,
      );
      await identity.setLocalRolePermission(
        roleId: memberRole.roleId,
        permission: 'platform.records.read',
        effect: LocalPermissionEffect.allow,
      );
      final memberTask = await repository.createTask(
        target: recordTarget(),
        assigneeUserId: member.userId,
        title: 'Member task',
        idempotencyKey: 'request-member-01',
      );
      expect((await repository.listOwnedTasks()).map((task) => task.taskId), [
        memberTask.taskId,
      ]);
      final ownerTask = await repository.createTask(
        target: recordTarget(),
        assigneeUserId: identity.authenticatedLocalSession!.userId,
        title: 'Owner task',
        idempotencyKey: 'request-owner-01',
      );

      expect(
        await identity.authenticateLocalUser(
          username: 'task.member',
          password: 'Sufficiently-long-member-2026!',
        ),
        isNotNull,
      );
      final assigned = await repository.listAssignedTasks();
      expect(assigned.map((task) => task.taskId), [memberTask.taskId]);
      expect(
        (await repository.getTask(memberTask.taskId)).taskId,
        memberTask.taskId,
      );
      await expectLater(
        repository.getTask(ownerTask.taskId),
        throwsA(isA<ExtensionStoreException>()),
      );
      await expectLater(
        repository.completeTask(taskId: memberTask.taskId, expectedRevision: 1),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'LOCAL_PERMISSION_DENIED',
          ),
        ),
      );
    },
  );

  test(
    'task owner can read a task assigned to another active local user',
    () async {
      final assignee = await identity.createLocalUser(
        username: 'owner-access.assignee',
        displayName: 'Owner Access Assignee',
        password: 'Sufficiently-long-assignee-2026!',
      );
      final task = await repository.createTask(
        target: recordTarget(),
        assigneeUserId: assignee.userId,
        title: 'Owner readable task',
        idempotencyKey: 'request-owner-read-01',
      );

      final read = await repository.getTask(task.taskId);
      expect(read.taskId, task.taskId);
      expect(read.ownerUserId, identity.authenticatedLocalSession!.userId);
      expect(read.assigneeUserId, assignee.userId);
    },
  );

  test('an unrelated authorized local user cannot read another task', () async {
    final assignee = await identity.createLocalUser(
      username: 'task.assigned-user',
      displayName: 'Assigned User',
      password: 'Sufficiently-long-assigned-2026!',
    );
    final unrelated = await identity.createLocalUser(
      username: 'task.unrelated-user',
      displayName: 'Unrelated User',
      password: 'Sufficiently-long-unrelated-2026!',
    );
    final memberRole = (await identity.listLocalRoles()).singleWhere(
      (role) => role.isDefaultMemberRole,
    );
    await identity.setLocalRolePermission(
      roleId: memberRole.roleId,
      permission: 'platform.records.read',
      effect: LocalPermissionEffect.allow,
    );
    final task = await repository.createTask(
      target: recordTarget(),
      assigneeUserId: assignee.userId,
      title: 'Assigned task',
      idempotencyKey: 'request-unrelated-read-01',
    );

    expect(
      await identity.authenticateLocalUser(
        username: unrelated.username,
        password: 'Sufficiently-long-unrelated-2026!',
      ),
      isNotNull,
    );
    await expectLater(
      repository.getTask(task.taskId),
      throwsA(
        isA<ExtensionStoreException>().having(
          (error) => error.code,
          'code',
          'LOCAL_TASK_UNAVAILABLE',
        ),
      ),
    );
  });

  test(
    'revoked target access redacts links and blocks task mutations',
    () async {
      final ownerId = identity.authenticatedLocalSession!.userId;
      final task = await repository.createTask(
        target: recordTarget(),
        assigneeUserId: ownerId,
        title: 'Review invoice',
        idempotencyKey: 'request-0003',
      );
      targetAccess.allowed = false;

      final listed = await repository.listAssignedTasks();
      expect(listed, hasLength(1));
      expect(listed.single.target, isNull);
      expect(listed.single.targetUnavailable, isTrue);
      await expectLater(
        repository.completeTask(taskId: task.taskId, expectedRevision: 1),
        throwsA(isA<ExtensionStoreException>()),
      );
      await expectLater(
        repository.getTask(task.taskId),
        throwsA(isA<ExtensionStoreException>()),
      );
      await expectLater(
        repository.readTaskHistory(task.taskId),
        throwsA(isA<ExtensionStoreException>()),
      );
    },
  );

  test('inaccessible target cannot be used to create a task', () async {
    targetAccess.allowed = false;
    await expectLater(
      repository.createTask(
        target: recordTarget(),
        assigneeUserId: identity.authenticatedLocalSession!.userId,
        title: 'Hidden invoice task',
        idempotencyKey: 'request-hidden-01',
      ),
      throwsA(isA<ExtensionStoreException>()),
    );
    targetAccess.allowed = true;
    expect(await repository.listAssignedTasks(), isEmpty);
  });

  test('stale task revision cannot overwrite a newer assignment', () async {
    await addActiveUser('user-assignee');
    final task = await repository.createTask(
      target: recordTarget(),
      assigneeUserId: 'user-assignee',
      title: 'Review invoice',
      idempotencyKey: 'request-0004',
    );
    await repository.reassignTask(
      taskId: task.taskId,
      assigneeUserId: identity.authenticatedLocalSession!.userId,
      expectedRevision: 1,
    );
    await expectLater(
      repository.completeTask(taskId: task.taskId, expectedRevision: 1),
      throwsA(
        isA<ExtensionStoreException>().having(
          (error) => error.code,
          'code',
          'LOCAL_TASK_STALE_REVISION',
        ),
      ),
    );
  });

  test('history write failure rolls back the task mutation', () async {
    final fixedId = '00000000-0000-4000-8000-000000000050';
    final collisionRepository = LocalTaskRepository(
      transactions: transactions,
      identity: identity,
      targetAccess: targetAccess,
      clock: () => now,
      newId: () => fixedId,
    );
    final task = await collisionRepository.createTask(
      target: recordTarget(),
      assigneeUserId: identity.authenticatedLocalSession!.userId,
      title: 'Atomic task',
      idempotencyKey: 'request-atomic-01',
    );
    await expectLater(
      collisionRepository.reassignTask(
        taskId: task.taskId,
        assigneeUserId: task.assigneeUserId,
        expectedRevision: 1,
      ),
      throwsA(isA<DatabaseException>()),
    );
    final current = await repository.listAssignedTasks();
    expect(current.single.revision, 1);
    expect(await repository.readTaskHistory(task.taskId), hasLength(1));
  });

  test(
    'tasks and lifecycle history survive reopening the local database',
    () async {
      final ownerId = identity.authenticatedLocalSession!.userId;
      final created = await repository.createTask(
        target: recordTarget(),
        assigneeUserId: ownerId,
        title: 'Persistent task',
        idempotencyKey: 'request-restart-01',
      );
      await repository.completeTask(
        taskId: created.taskId,
        expectedRevision: 1,
      );

      identity.signOutLocalOwner();
      await transactions.close();
      database = await databaseFactoryFfi.openDatabase(databasePath);
      transactions = LocalStoreTransactionCoordinator(database, databasePath);
      final reopenedTransactions = transactions;
      addTearDown(reopenedTransactions.close);
      await database.execute('PRAGMA foreign_keys = ON');
      identity = LocalIdentityRepository(
        transactions: transactions,
        enforceIdentity: true,
        clock: () => now,
      );
      final reopenedIdentity = identity;
      addTearDown(reopenedIdentity.signOutLocalOwner);
      expect(
        await identity.authenticateLocalOwner(
          username: 'task.owner',
          password: 'Sufficiently-long-owner-2026!',
        ),
        isNotNull,
      );
      repository = LocalTaskRepository(
        transactions: transactions,
        identity: identity,
        targetAccess: targetAccess,
        clock: () => now,
        newId: newId,
      );

      final listed = await repository.listAssignedTasks(
        status: LocalTaskStatus.completed,
      );
      expect(listed.single.taskId, created.taskId);
      expect(await repository.readTaskHistory(created.taskId), hasLength(2));
    },
  );
}

class _TargetAccess implements LocalTaskTargetAccessPort {
  bool allowed = true;

  @override
  Future<bool> mayReadTargetWithin(
    DatabaseExecutor executor, {
    required String userId,
    required LocalTaskTarget target,
  }) async => allowed;
}

Future<void> _createIdentitySchema(Database database) async {
  await database.execute('''
    CREATE TABLE local_workspace (
      singleton INTEGER PRIMARY KEY,
      workspace_id TEXT NOT NULL UNIQUE,
      display_name TEXT NOT NULL,
      owner_user_id TEXT NOT NULL,
      created_at_utc TEXT NOT NULL
    )
  ''');
  await database.execute('''
    CREATE TABLE local_users (
      user_id TEXT PRIMARY KEY,
      workspace_id TEXT NOT NULL,
      username TEXT NOT NULL,
      username_key TEXT NOT NULL UNIQUE,
      display_name TEXT NOT NULL,
      password_verifier TEXT NOT NULL,
      state TEXT NOT NULL,
      created_at_utc TEXT NOT NULL,
      updated_at_utc TEXT NOT NULL,
      UNIQUE (workspace_id, user_id)
    )
  ''');
  await database.execute('''
    CREATE TABLE local_auth_attempts (
      workspace_id TEXT PRIMARY KEY NOT NULL,
      failure_count INTEGER NOT NULL CHECK (failure_count >= 0),
      locked_until_utc TEXT,
      updated_at_utc TEXT NOT NULL,
      FOREIGN KEY (workspace_id) REFERENCES local_workspace(workspace_id)
        ON DELETE CASCADE
    )
  ''');
  await database.execute('''
    CREATE TABLE local_owner_recovery (
      workspace_id TEXT PRIMARY KEY NOT NULL,
      owner_user_id TEXT NOT NULL,
      recovery_verifier TEXT NOT NULL,
      updated_at_utc TEXT NOT NULL,
      FOREIGN KEY (workspace_id, owner_user_id)
        REFERENCES local_users(workspace_id, user_id) ON DELETE CASCADE
    )
  ''');
  await database.execute('''
    CREATE TABLE local_password_policy (
      workspace_id TEXT PRIMARY KEY NOT NULL,
      minimum_length INTEGER NOT NULL CHECK (minimum_length BETWEEN 1 AND 1024),
      require_uppercase INTEGER NOT NULL CHECK (require_uppercase IN (0, 1)),
      require_lowercase INTEGER NOT NULL CHECK (require_lowercase IN (0, 1)),
      require_number INTEGER NOT NULL CHECK (require_number IN (0, 1)),
      require_special_character INTEGER NOT NULL CHECK (require_special_character IN (0, 1)),
      revision INTEGER NOT NULL CHECK (revision >= 1),
      updated_at_utc TEXT NOT NULL
    )
  ''');
  await database.execute('''
    CREATE TABLE local_roles (
      role_id TEXT PRIMARY KEY,
      workspace_id TEXT NOT NULL,
      name TEXT NOT NULL,
      name_key TEXT NOT NULL,
      role_kind TEXT NOT NULL,
      is_reserved INTEGER NOT NULL,
      created_at_utc TEXT NOT NULL,
      updated_at_utc TEXT NOT NULL,
      UNIQUE (workspace_id, role_id)
    )
  ''');
  await database.execute('''
    CREATE TABLE local_role_assignments (
      workspace_id TEXT NOT NULL,
      user_id TEXT NOT NULL,
      role_id TEXT NOT NULL,
      assigned_at_utc TEXT NOT NULL,
      PRIMARY KEY (workspace_id, user_id, role_id)
    )
  ''');
  await database.execute('''
    CREATE TABLE local_role_permissions (
      workspace_id TEXT NOT NULL,
      role_id TEXT NOT NULL,
      permission_key TEXT NOT NULL,
      effect TEXT NOT NULL CHECK (effect IN ('ALLOW', 'DENY')),
      created_at_utc TEXT NOT NULL,
      updated_at_utc TEXT NOT NULL,
      PRIMARY KEY (workspace_id, role_id, permission_key),
      FOREIGN KEY (workspace_id, role_id)
        REFERENCES local_roles(workspace_id, role_id) ON DELETE CASCADE
    )
  ''');
}
