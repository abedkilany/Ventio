import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/applications/local_extension.dart';
import 'package:ventio_native_client/src/identity/local_identity_repository.dart';
import 'package:ventio_native_client/src/local_data/local_store_transaction.dart';
import 'package:ventio_native_client/src/records/local_record_models.dart';
import 'package:ventio_native_client/src/records/local_record_permissions_repository.dart';
import 'package:ventio_native_client/src/schema/local_schema_repository.dart';
import 'package:ventio_native_client/src/tasks/local_task_models.dart';
import 'package:ventio_native_client/src/tasks/local_task_target_access_adapter.dart';

const _ownerUsername = 'task.adapter.owner';
const _ownerPassword = 'Sufficiently-long-adapter-owner-2026!';
const _memberUsername = 'task.adapter.member';
const _memberPassword = 'Sufficiently-long-adapter-member-2026!';
const _moduleId = 'sales';
const _docTypeName = 'Invoice';
const _recordId = 'invoice-adapter-record';
const _scope = RecordScope(
  organizationId: 'org-1',
  companyId: 'company-1',
  branchId: 'branch-1',
);

Map<String, dynamic> _invoiceDocType() => {
  'name': _docTypeName,
  'moduleId': _moduleId,
  'schemaVersion': 1,
  'kind': 'operational',
  'label': 'Invoice',
  'labelKey': 'extension.sales.invoice.name',
  'permissions': {
    'read': 'extension.sales.invoice.read',
    'create': 'extension.sales.invoice.create',
    'update': 'extension.sales.invoice.update',
  },
  'operations': ['read', 'create', 'update'],
  'fields': [
    {
      'name': 'amount',
      'type': 'integer',
      'required': true,
      'label': 'Amount',
      'labelKey': 'extension.sales.invoice.amount',
    },
  ],
  'ui': {
    'listColumns': ['amount'],
    'formFields': ['amount'],
  },
};

void main() {
  setUpAll(sqfliteFfiInit);

  late Database database;
  late LocalStoreTransactionCoordinator transactions;
  late LocalIdentityRepository identity;
  late LocalRecordPermissionsRepository rowPermissions;
  late LocalTaskTargetAccessAdapter adapter;
  late String memberId;
  late String memberRoleId;

  Future<void> signInMember() async {
    identity.signOutLocalOwner();
    expect(
      await identity.authenticateLocalUser(
        username: _memberUsername,
        password: _memberPassword,
      ),
      isNotNull,
    );
  }

  Future<void> signInOwner() async {
    identity.signOutLocalOwner();
    expect(
      await identity.authenticateLocalOwner(
        username: _ownerUsername,
        password: _ownerPassword,
      ),
      isNotNull,
    );
  }

  LocalTaskRecordTarget target({
    String moduleId = _moduleId,
    String docTypeName = _docTypeName,
    String recordId = _recordId,
    String organizationId = 'org-1',
    String companyId = 'company-1',
    String branchId = 'branch-1',
  }) => LocalTaskRecordTarget(
    moduleId: moduleId,
    docTypeName: docTypeName,
    recordId: recordId,
    organizationId: organizationId,
    companyId: companyId,
    branchId: branchId,
  );

  setUp(() async {
    final temporary = await Directory.systemTemp.createTemp(
      'ventio_stage080_target_access_adapter_',
    );
    addTearDown(() => temporary.delete(recursive: true));
    final databasePath =
        '${temporary.path}${Platform.pathSeparator}workspace.sqlite3';
    final setupStore = await LocalExtensionStore.open(
      factory: databaseFactoryFfi,
      path: databasePath,
      enforceLocalIdentity: true,
      singleInstance: false,
      clock: () => DateTime.utc(2026, 12, 6, 12),
    );
    var setupStoreClosed = false;
    addTearDown(() async {
      if (!setupStoreClosed) await setupStore.close();
    });
    await setupStore.createLocalWorkspace(
      workspaceName: 'Task target workspace',
      ownerDisplayName: 'Task Owner',
      username: _ownerUsername,
      password: _ownerPassword,
    );
    await setupStore.createExtension(
      moduleId: _moduleId,
      displayName: 'Sales',
      description: 'Sales records for task target adapter tests.',
    );
    await setupStore.saveDocType(_invoiceDocType());
    await setupStore.activate(_moduleId);
    final member = await setupStore.createLocalUser(
      username: _memberUsername,
      displayName: 'Task Adapter Member',
      password: _memberPassword,
    );
    memberId = member.userId;
    final role = (await setupStore.listLocalRoles()).singleWhere(
      (candidate) => candidate.isDefaultMemberRole,
    );
    memberRoleId = role.roleId;
    await setupStore.setLocalRolePermission(
      roleId: memberRoleId,
      permission: 'platform.records.read',
      effect: LocalPermissionEffect.allow,
    );
    await setupStore.setLocalRecordPolicy(
      roleId: memberRoleId,
      moduleId: _moduleId,
      docTypeName: _docTypeName,
      operation: 'read',
      effect: 'ALLOW',
      predicate: {'op': 'eq', 'field': 'amount', 'value': 100},
    );
    await setupStore.createRecord(
      moduleId: _moduleId,
      docTypeName: _docTypeName,
      scope: _scope,
      values: {'amount': 100},
      recordId: _recordId,
    );
    final workflow = WorkflowDefinition.fromJson({
      'id': 'invoice-approval',
      'version': 1,
      'initialState': 'manager_review',
      'states': [
        {'id': 'manager_review', 'label': 'Manager review', 'terminal': false},
        {'id': 'approved', 'label': 'Approved', 'terminal': true},
      ],
      'transitions': [
        {
          'id': 'approve',
          'from': 'manager_review',
          'to': 'approved',
          'roles': ['approver'],
        },
      ],
    });
    await setupStore.publishLocalWorkflow(definition: workflow);
    await setupStore.startLocalWorkflow(
      instanceId: '00000000-0000-4000-8000-000000000001',
      workflowId: workflow.id,
      workflowVersion: workflow.version,
      moduleId: _moduleId,
      docTypeName: _docTypeName,
      recordId: _recordId,
      scope: _scope,
    );
    await setupStore.close();
    setupStoreClosed = true;

    database = await databaseFactoryFfi.openDatabase(
      databasePath,
      options: OpenDatabaseOptions(singleInstance: false),
    );
    transactions = LocalStoreTransactionCoordinator(database, databasePath);
    final openedTransactions = transactions;
    addTearDown(openedTransactions.close);
    identity = LocalIdentityRepository(
      transactions: transactions,
      enforceIdentity: true,
      clock: () => DateTime.utc(2026, 12, 6, 12),
    );
    final openedIdentity = identity;
    addTearDown(openedIdentity.signOutLocalOwner);
    final schema = LocalSchemaRepository(
      transactions: transactions,
      identity: identity,
    );
    rowPermissions = LocalRecordPermissionsRepository(
      transactions: transactions,
      identity: identity,
      schema: schema,
    );
    adapter = LocalTaskTargetAccessAdapter(
      identity: identity,
      schema: schema,
      rowPermissions: rowPermissions,
    );
    await signInOwner();
  });

  test('owner and row-authorized member can read a record target', () async {
    expect(
      await adapter.mayReadTargetWithin(
        database,
        userId: identity.authenticatedLocalSession!.userId,
        target: target(),
      ),
      isTrue,
    );

    await signInMember();
    expect(
      await adapter.mayReadTargetWithin(
        database,
        userId: memberId,
        target: target(),
      ),
      isTrue,
    );
    expect(
      await adapter.mayReadTargetWithin(
        database,
        userId: 'another-session-user',
        target: target(),
      ),
      isFalse,
    );
  });

  test('a denied row predicate returns false', () async {
    await rowPermissions.setPolicy(
      roleId: memberRoleId,
      moduleId: _moduleId,
      docTypeName: _docTypeName,
      operation: 'read',
      effect: 'DENY',
      predicate: {'op': 'eq', 'field': 'amount', 'value': 100},
    );
    await signInMember();

    expect(
      await adapter.mayReadTargetWithin(
        database,
        userId: memberId,
        target: target(),
      ),
      isFalse,
    );
  });

  test('revoked record read permission returns false', () async {
    await identity.removeLocalRolePermission(
      roleId: memberRoleId,
      permission: 'platform.records.read',
    );
    await signInMember();

    expect(
      await adapter.mayReadTargetWithin(
        database,
        userId: memberId,
        target: target(),
      ),
      isFalse,
    );
  });

  test('deleted, host-owned, or pending records return false', () async {
    await signInMember();
    for (final state in [
      {'is_deleted': 1},
      {'authority_state': 'HOST_ACCEPTED'},
      {'pending_command_id': 'pending-command-1'},
    ]) {
      await database.update(
        localRecordsTableName,
        state,
        where: 'record_id = ?',
        whereArgs: [_recordId],
      );
      expect(
        await adapter.mayReadTargetWithin(
          database,
          userId: memberId,
          target: target(),
        ),
        isFalse,
      );
      await database.update(
        localRecordsTableName,
        {
          'is_deleted': 0,
          'authority_state': 'LOCAL_ONLY',
          'pending_command_id': null,
        },
        where: 'record_id = ?',
        whereArgs: [_recordId],
      );
    }
  });

  test('record ID, module, DocType, and scope must all match', () async {
    await signInMember();
    for (final mismatchedTarget in [
      target(recordId: 'missing-record'),
      target(moduleId: 'finance'),
      target(docTypeName: 'Receipt'),
      target(organizationId: 'org-other'),
      target(companyId: 'company-other'),
      target(branchId: 'branch-other'),
    ]) {
      expect(
        await adapter.mayReadTargetWithin(
          database,
          userId: memberId,
          target: mismatchedTarget,
        ),
        isFalse,
      );
    }
  });

  test('missing or inactive schema returns false', () async {
    await signInMember();
    expect(
      await adapter.mayReadTargetWithin(
        database,
        userId: memberId,
        target: target(docTypeName: 'MissingDocType'),
      ),
      isFalse,
    );

    await database.update(
      localExtensionsTableName,
      {'state': ExtensionState.disabled.databaseValue},
      where: 'module_id = ?',
      whereArgs: [_moduleId],
    );
    expect(
      await adapter.mayReadTargetWithin(
        database,
        userId: memberId,
        target: target(),
      ),
      isFalse,
    );
  });

  test('malformed record JSON returns false', () async {
    await signInMember();
    await database.update(
      localRecordsTableName,
      {'data_json': '{malformed'},
      where: 'record_id = ?',
      whereArgs: [_recordId],
    );

    expect(
      await adapter.mayReadTargetWithin(
        database,
        userId: memberId,
        target: target(),
      ),
      isFalse,
    );
  });

  test('a session switch during schema resolution fails closed', () async {
    await signInMember();
    final switchingSchema = _SessionSwitchingSchema(
      transactions: transactions,
      identity: identity,
      afterLoad: () async {
        identity.signOutLocalOwner();
        expect(
          await identity.authenticateLocalOwner(
            username: _ownerUsername,
            password: _ownerPassword,
          ),
          isNotNull,
        );
      },
    );
    final switchingAdapter = LocalTaskTargetAccessAdapter(
      identity: identity,
      schema: switchingSchema,
      rowPermissions: rowPermissions,
    );

    expect(
      await switchingAdapter.mayReadTargetWithin(
        database,
        userId: memberId,
        target: target(),
      ),
      isFalse,
    );
    expect(identity.authenticatedLocalSession!.userId, isNot(memberId));
  });

  test(
    'policy check observes changes through the supplied transaction',
    () async {
      await signInMember();
      await database.transaction((transaction) async {
        await transaction.update(
          localRecordsTableName,
          {
            'data_json': jsonEncode({'amount': 200}),
          },
          where: 'record_id = ?',
          whereArgs: [_recordId],
        );

        expect(
          await adapter.mayReadTargetWithin(
            transaction,
            userId: memberId,
            target: target(),
          ),
          isFalse,
        );
      });
    },
  );

  test(
    'workflow targets require a live pinned workflow and readable record',
    () async {
      final workflowTarget = LocalTaskWorkflowTarget(
        WorkflowInstanceReference(
          instanceId: '00000000-0000-4000-8000-000000000001',
          workflowId: 'invoice-approval',
          workflowVersion: 1,
          stateId: 'manager_review',
          revision: 2,
          moduleId: _moduleId,
          docTypeName: _docTypeName,
          recordId: _recordId,
          organizationId: _scope.organizationId,
          companyId: _scope.companyId,
          branchId: _scope.branchId,
        ),
      );

      expect(
        await adapter.mayReadTargetWithin(
          database,
          userId: identity.authenticatedLocalSession!.userId,
          target: workflowTarget,
        ),
        isTrue,
      );
    },
  );
}

class _SessionSwitchingSchema extends LocalSchemaRepository {
  _SessionSwitchingSchema({
    required super.transactions,
    required super.identity,
    required this.afterLoad,
  });

  final Future<void> Function() afterLoad;

  @override
  Future<Map<String, dynamic>> loadActiveDocType(
    DatabaseExecutor transaction,
    String moduleId,
    String docTypeName,
  ) async {
    final definition = await super.loadActiveDocType(
      transaction,
      moduleId,
      docTypeName,
    );
    await afterLoad();
    return definition;
  }
}
