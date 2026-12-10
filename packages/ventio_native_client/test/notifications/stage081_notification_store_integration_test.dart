import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/tasks/local_task_models.dart';

const _moduleId = 'stage081_notifications';
const _scope = RecordScope(
  organizationId: 'org-one',
  companyId: 'company-one',
  branchId: 'branch-one',
);

Map<String, dynamic> _asset() => {
  'name': 'Asset',
  'moduleId': _moduleId,
  'schemaVersion': 1,
  'kind': 'operational',
  'label': 'Asset',
  'labelKey': 'extension.stage081_notifications.asset.name',
  'operations': ['read', 'create', 'update', 'delete'],
  'permissions': {
    'read': 'extension.stage081_notifications.asset.read',
    'create': 'extension.stage081_notifications.asset.create',
    'update': 'extension.stage081_notifications.asset.update',
    'delete': 'extension.stage081_notifications.asset.delete',
  },
  'fields': [
    {
      'name': 'name',
      'type': 'text',
      'required': true,
      'maxLength': 80,
      'label': 'Name',
      'labelKey': 'extension.stage081_notifications.asset.name_field',
    },
  ],
  'ui': {
    'listColumns': ['name'],
    'formFields': ['name'],
    'detailFields': ['name'],
  },
};

void main() {
  sqfliteFfiInit();
  late Directory directory;
  late String path;
  late LocalExtensionStore store;

  Future<void> open() async {
    store = await LocalExtensionStore.open(
      factory: databaseFactoryFfi,
      path: path,
      singleInstance: false,
      enforceLocalIdentity: true,
    );
  }

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('stage081-store-');
    path = '${directory.path}${Platform.pathSeparator}workspace.sqlite3';
    await open();
    await store.createLocalWorkspace(
      workspaceName: 'Notification workspace',
      ownerDisplayName: 'Notification Owner',
      username: 'stage081-owner',
      password: 'S081-owner-password-2026!',
    );
    await store.createExtension(
      moduleId: _moduleId,
      displayName: 'Notification assets',
      description: 'Stage 081 store integration fixture.',
    );
    await store.saveDocType(_asset());
    await store.activate(_moduleId);
    await store.createRecord(
      moduleId: _moduleId,
      docTypeName: 'Asset',
      scope: _scope,
      values: {'name': 'Visible asset'},
      recordId: 'asset-one',
    );
  });

  tearDown(() async {
    await store.close();
    await directory.delete(recursive: true);
  });

  test(
    'assigned task events materialize a recipient-bound durable inbox',
    () async {
      final owner = store.authenticatedLocalSession!;
      final recipient = await store.createLocalUser(
        username: 'stage081-recipient',
        displayName: 'Task Recipient',
        password: 'S081-recipient-password-2026!',
      );
      final role = await store.createLocalRole(
        name: 'S081 Notification Reader',
      );
      await store.assignLocalRole(
        userId: recipient.userId,
        roleId: role.roleId,
      );
      await store.setLocalRolePermission(
        roleId: role.roleId,
        permission: 'platform.records.read',
        effect: LocalPermissionEffect.allow,
      );
      await store.setLocalRecordPolicy(
        roleId: role.roleId,
        moduleId: _moduleId,
        docTypeName: 'Asset',
        operation: 'read',
        effect: 'ALLOW',
        predicate: {'op': 'true'},
      );
      await store.createLocalTask(
        target: const LocalTaskRecordTarget(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: 'asset-one',
          organizationId: 'org-one',
          companyId: 'company-one',
          branchId: 'branch-one',
        ),
        assigneeUserId: recipient.userId,
        title: 'Review asset',
        idempotencyKey: 's081-assigned-task',
      );

      await store.internalAuthenticateLocalUser(
        username: 'stage081-recipient',
        password: 'S081-recipient-password-2026!',
      );
      final first = await store.refreshNotificationInbox();
      expect(first, hasLength(1));
      expect(first.single.workspaceId, owner.workspaceId);
      expect(first.single.recipientUserId, recipient.userId);
      expect(first.single.title, 'Task activity');
      expect(first.single.message, 'A task you can access was updated.');
      expect(first.single.target?.recordId, 'asset-one');
      expect(await store.refreshNotificationInbox(), hasLength(1));

      await store.close();
      await open();
      await store.internalAuthenticateLocalUser(
        username: 'stage081-recipient',
        password: 'S081-recipient-password-2026!',
      );
      expect(
        (await store.refreshNotificationInbox()).single.notificationId,
        first.single.notificationId,
      );
    },
  );
}
