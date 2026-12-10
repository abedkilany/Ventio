import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/platform/applications/local_global_search_service.dart';
import 'package:ventio_native_client/src/platform/audit/local_audit_trail_service.dart';
import 'package:ventio_native_client/src/records/stage098_local_record_sharing.dart';
import 'package:ventio_native_client/src/identity/local_identity_repository.dart';
import 'package:ventio_native_client/src/local_data/local_store_transaction.dart';
import 'package:ventio_native_client/src/schema/local_schema_repository.dart';
import 'package:ventio_native_client/src/records/local_record_field_permissions_repository.dart';

import '../support/stage098_accepted_record_fixture.dart';

const _moduleId = 'com.example.s098_authorization';
const _scope = RecordScope(
  organizationId: 'org-one',
  companyId: 'company-one',
  branchId: 'branch-one',
);

Map<String, Object?> _field(String name, {String? readPermission}) => {
  'name': name,
  'type': 'text',
  'required': name == 'name',
  'maxLength': 100,
  'label': name,
  'labelKey':
      'extension.com_example_s098_authorization.asset.${name.toLowerCase()}',
  'readPermission': ?readPermission,
};

Map<String, Object?> _assetType() => {
  'name': 'Asset',
  'moduleId': _moduleId,
  'schemaVersion': 1,
  'kind': 'operational',
  'fields': [
    _field('name'),
    _field(
      'secret',
      readPermission: 'extension.com_example_s098_authorization.secret.read',
    ),
    {
      'name': 'contacts',
      'type': 'table',
      'required': false,
      'label': 'Contacts',
      'labelKey': 'extension.com_example_s098_authorization.asset.contacts',
      'childDocType': {
        'name': 'Contact',
        'label': 'Contact',
        'labelKey': 'extension.com_example_s098_authorization.asset.contact',
        'fields': [_field('publicLabel'), _field('privateLabel')],
      },
    },
  ],
  'operations': ['read', 'create', 'update'],
  'permissions': {
    'read': 'extension.com_example_s098_authorization.asset.read',
    'create': 'extension.com_example_s098_authorization.asset.create',
    'update': 'extension.com_example_s098_authorization.asset.update',
  },
  'ui': {
    'listColumns': ['name'],
    'formFields': ['name', 'secret'],
  },
  'label': 'Asset',
  'labelKey': 'extension.com_example_s098_authorization.asset.name',
};

void main() {
  setUpAll(sqfliteFfiInit);
  late Directory directory;
  late LocalExtensionStore store;
  var now = DateTime.utc(2026, 12, 7, 12);
  const ownerPassword = 'Owner-Share-Password-2026!';
  const memberPassword = 'Member-Share-Password-2026!';

  // Configure the actual owner-managed S043 policy repository, not Host labels.
  Future<void> allowFields(
    String roleId,
    List<String> paths, {
    String operation = 'read',
  }) async {
    final path = '${directory.path}${Platform.pathSeparator}sharing.sqlite3';
    final db = await databaseFactoryFfi.openDatabase(
      path,
      options: OpenDatabaseOptions(singleInstance: false),
    );
    try {
      final transactions = LocalStoreTransactionCoordinator(db, path);
      final identity = LocalIdentityRepository(
        transactions: transactions,
        enforceIdentity: true,
        clock: () => now,
      );
      final schema = LocalSchemaRepository(
        transactions: transactions,
        identity: identity,
      );
      final policies = LocalRecordFieldPermissionsRepository(
        transactions: transactions,
        identity: identity,
        schema: schema,
      );
      await identity.authenticateLocalOwner(
        username: 'sharing-owner',
        password: ownerPassword,
      );
      for (final fieldPath in paths) {
        await policies.setPolicy(
          roleId: roleId,
          moduleId: _moduleId,
          docTypeName: 'Asset',
          fieldPath: fieldPath,
          operation: operation,
          effect: 'ALLOW',
        );
      }
    } finally {
      await db.close();
    }
  }

  setUp(() async {
    directory = await Directory.systemTemp.createTemp(
      'ventio-s098-integration-',
    );
    now = DateTime.utc(2026, 12, 7, 12);
    store = await LocalExtensionStore.open(
      factory: databaseFactoryFfi,
      path: '${directory.path}${Platform.pathSeparator}sharing.sqlite3',
      enforceLocalIdentity: true,
      clock: () => now,
    );
    await store.createLocalWorkspace(
      workspaceName: 'Sharing authorization workspace',
      ownerDisplayName: 'Workspace Owner',
      username: 'sharing-owner',
      password: ownerPassword,
    );
    await store.createExtension(
      moduleId: _moduleId,
      displayName: 'Sharing assets',
      description: 'S098 integrated authorization fixture.',
    );
    await store.saveDocType(_assetType());
    await store.activate(_moduleId);
  });

  tearDown(() async {
    await store.close();
    await directory.delete(recursive: true);
  });

  test(
    'read grants scope list, query and count without bypassing row policy',
    () async {
      final member = await store.createLocalUser(
        username: 'sharing-enumerator',
        displayName: 'Sharing Enumerator',
        password: memberPassword,
      );
      final role = await store.createLocalRole(name: 'Share Enumerator');
      await store.assignLocalRole(userId: member.userId, roleId: role.roleId);
      await allowFields(role.roleId, [
        'name',
        'contacts',
        'contacts.publicLabel',
      ]);
      await store.setLocalRolePermission(
        roleId: role.roleId,
        permission: 'platform.records.read',
        effect: LocalPermissionEffect.allow,
      );
      await store.setLocalRolePermission(
        roleId: role.roleId,
        permission: 'platform.extensions.read',
        effect: LocalPermissionEffect.allow,
      );
      await store.setLocalRecordPolicy(
        roleId: role.roleId,
        moduleId: _moduleId,
        docTypeName: 'Asset',
        operation: 'read',
        effect: 'DENY',
        predicate: const {
          'op': 'eq',
          'field': 'name',
          'value': 'Explicitly denied row',
        },
      );

      await store.createRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        scope: _scope,
        recordId: 'enumeration-shared',
        values: const {
          'name': 'Shared by exact grant',
          'secret': 'must stay hidden',
          'contacts': [
            {
              'publicLabel': 'Visible child',
              'privateLabel': 'must stay hidden',
            },
          ],
        },
      );
      await store.createRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        scope: _scope,
        recordId: 'enumeration-denied',
        values: const {
          'name': 'Explicitly denied row',
          'secret': 'denied value',
        },
      );
      await store.createRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        scope: _scope,
        recordId: 'enumeration-hidden',
        values: const {'name': 'No share or row allow'},
      );

      final workspaceId = store.authenticatedLocalSession!.workspaceId;
      LocalRecordSharingTarget target(String recordId) =>
          LocalRecordSharingTarget(
            workspaceId: workspaceId,
            moduleId: _moduleId,
            docTypeName: 'Asset',
            recordId: recordId,
            scope: _scope,
          );
      await store.recordSharing.createGrant(
        target: target('enumeration-shared'),
        recipientUserId: member.userId,
        access: LocalRecordShareAccess.read,
      );
      await store.recordSharing.createGrant(
        target: target('enumeration-denied'),
        recipientUserId: member.userId,
        access: LocalRecordShareAccess.read,
      );

      store.signOutLocalOwner();
      await store.internalAuthenticateLocalUser(
        username: 'sharing-enumerator',
        password: memberPassword,
      );

      final listed = await store.listRecords(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        scope: _scope,
      );
      expect(listed.map((record) => record.recordId), ['enumeration-shared']);
      expect(listed.single.values.containsKey('secret'), isFalse);
      final child = (listed.single.values['contacts']! as List).single as Map;
      expect(child['publicLabel'], 'Visible child');
      expect(child.containsKey('privateLabel'), isFalse);

      final queried = await store.queryLocalRecordPage(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        scope: _scope,
        offset: 0,
      );
      expect(queried.records.map((record) => record.recordId), [
        'enumeration-shared',
      ]);
      expect(queried.records.single.values.containsKey('secret'), isFalse);

      expect(await store.countRecords(_moduleId), 1);
      final unqueued = await store.listUnqueuedRecords(scope: _scope);
      expect(unqueued.map((record) => record.recordId), ['enumeration-shared']);
      expect(unqueued.single.values.containsKey('secret'), isFalse);
    },
  );

  test(
    'authenticated owner grants stay scoped, read-only and field projected',
    () async {
      final member = await store.createLocalUser(
        username: 'sharing-reader',
        displayName: 'Sharing Reader',
        password: memberPassword,
      );
      final role = await store.createLocalRole(name: 'Share Read Only');
      await store.assignLocalRole(userId: member.userId, roleId: role.roleId);
      await allowFields(role.roleId, [
        'name',
        'contacts',
        'contacts.publicLabel',
      ]);
      await store.setLocalRolePermission(
        roleId: role.roleId,
        permission: 'platform.records.read',
        effect: LocalPermissionEffect.allow,
      );
      await store.setLocalRolePermission(
        roleId: role.roleId,
        permission: 'platform.extensions.read',
        effect: LocalPermissionEffect.allow,
      );
      await store.setLocalRecordPolicy(
        roleId: role.roleId,
        moduleId: _moduleId,
        docTypeName: 'Asset',
        operation: 'read',
        effect: 'DENY',
        predicate: const {
          'op': 'eq',
          'field': 'name',
          'value': 'Needle explicitly denied',
        },
      );

      await store.createRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        scope: _scope,
        recordId: 'shared-read',
        values: const {
          'name': 'Needle permitted asset',
          'secret': 'owner-only value',
          'contacts': [
            {
              'publicLabel': 'Visible contact',
              'privateLabel': 'Hidden contact',
            },
          ],
        },
      );
      final writeRecord = await store.createRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        scope: _scope,
        recordId: 'shared-write',
        values: const {
          'name': 'Needle write candidate',
          'secret': 'owner-only value',
        },
      );
      await store.createRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        scope: _scope,
        recordId: 'unshared-search',
        values: const {'name': 'Needle unshared asset'},
      );
      await store.createRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        scope: _scope,
        recordId: 'denied-search',
        values: const {'name': 'Needle explicitly denied'},
      );

      final workspaceId = store.authenticatedLocalSession!.workspaceId;
      LocalRecordSharingTarget target(String recordId) =>
          LocalRecordSharingTarget(
            workspaceId: workspaceId,
            moduleId: _moduleId,
            docTypeName: 'Asset',
            recordId: recordId,
            scope: _scope,
          );
      final readGrant = await store.recordSharing.createGrant(
        target: target('shared-read'),
        recipientUserId: member.userId,
        access: LocalRecordShareAccess.read,
      );
      final writeGrant = await store.recordSharing.createGrant(
        target: target('shared-write'),
        recipientUserId: member.userId,
        access: LocalRecordShareAccess.write,
      );
      await store.recordSharing.createGrant(
        target: target('denied-search'),
        recipientUserId: member.userId,
        access: LocalRecordShareAccess.read,
      );
      final ownerId = store.authenticatedLocalSession!.userId;
      expect(readGrant.grantorUserId, ownerId);
      expect(writeGrant.grantorUserId, ownerId);

      store.signOutLocalOwner();
      expect(
        await store.internalAuthenticateLocalUser(
          username: 'sharing-reader',
          password: memberPassword,
        ),
        isNotNull,
      );

      final readTarget = target('shared-read');
      final projectedRead = await store.getRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        recordId: readTarget.recordId,
        scope: _scope,
      );
      expect(
        projectedRead,
        isNotNull,
        reason:
            'The current authenticated recipient receives the explicit read grant.',
      );
      final projectedContacts = projectedRead!.values['contacts']! as List;
      final projectedContact = projectedContacts.single as Map;
      expect(projectedContact['publicLabel'], 'Visible contact');
      expect(
        projectedContact.containsKey('privateLabel'),
        isFalse,
        reason: 'A record share cannot expose a protected child field.',
      );
      Future<Set<String>> searchIds() async => (await LocalGlobalSearchService(
        store: store,
        scope: _scope,
      ).search('Needle')).results.map((result) => result.recordId).toSet();
      expect(
        await searchIds(),
        {'shared-read', 'shared-write'},
        reason:
            'Search includes current shares and excludes unshared and explicitly denied rows.',
      );
      expect(
        await store.recordSharing.permitsSharedOperation(
          target: readTarget,
          operation: 'write',
        ),
        isFalse,
        reason: 'A READ grant cannot become WRITE through direct ID access.',
      );
      await expectLater(
        store.recordSharing.permitsSharedOperation(
          target: target('shared-write'),
          operation: 'write',
        ),
        throwsA(isA<ExtensionStoreException>()),
        reason:
            'A WRITE grant does not supply a missing canonical update permission.',
      );
      await expectLater(
        store.updateRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: 'shared-write',
          scope: _scope,
          expectedRevision: writeRecord.revision,
          values: const {'name': 'Denied update'},
        ),
        throwsA(isA<ExtensionStoreException>()),
      );
      expect(
        (await store.getRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: 'shared-write',
          scope: _scope,
        ))?.values['name'],
        'Needle write candidate',
        reason: 'A denied write grant use leaves persisted values unchanged.',
      );

      store.signOutLocalOwner();
      await store.authenticateLocalOwner(
        username: 'sharing-owner',
        password: ownerPassword,
      );
      await store.recordSharing.revokeGrant(
        target: target('shared-read'),
        grantId: readGrant.grantId,
      );
      await store.setLocalRolePermission(
        roleId: role.roleId,
        permission: 'platform.records.update',
        effect: LocalPermissionEffect.allow,
      );
      await allowFields(role.roleId, ['name'], operation: 'update');
      store.signOutLocalOwner();
      await store.internalAuthenticateLocalUser(
        username: 'sharing-reader',
        password: memberPassword,
      );
      expect(
        await searchIds(),
        {'shared-write'},
        reason:
            'Request-time global search drops a share after owner revocation.',
      );
      final updated = await store.updateRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        recordId: 'shared-write',
        scope: _scope,
        expectedRevision: writeRecord.revision,
        values: const {'name': 'Updated by write grant'},
      );
      expect(updated.values['name'], 'Updated by write grant');
      final projected = await store.getRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        recordId: 'shared-write',
        scope: _scope,
      );
      expect(projected?.values['name'], 'Updated by write grant');
      expect(
        projected?.values.containsKey('secret'),
        isFalse,
        reason: 'A record share cannot bypass field-level read permission.',
      );
    },
  );

  test(
    'non-owner with broad record permissions still cannot grant or revoke',
    () async {
      final member = await store.createLocalUser(
        username: 'sharing-manager-attempt',
        displayName: 'Sharing Manager Attempt',
        password: memberPassword,
      );
      final role = await store.createLocalRole(name: 'Not a Share Owner');
      await store.assignLocalRole(userId: member.userId, roleId: role.roleId);
      for (final permission in const [
        'platform.records.read',
        'platform.records.update',
      ]) {
        await store.setLocalRolePermission(
          roleId: role.roleId,
          permission: permission,
          effect: LocalPermissionEffect.allow,
        );
      }
      await store.createRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        scope: _scope,
        recordId: 'owner-managed',
        values: const {'name': 'Owner managed'},
      );
      final target = LocalRecordSharingTarget(
        workspaceId: store.authenticatedLocalSession!.workspaceId,
        moduleId: _moduleId,
        docTypeName: 'Asset',
        recordId: 'owner-managed',
        scope: _scope,
      );
      final ownerId = store.authenticatedLocalSession!.userId;
      final grant = await store.recordSharing.createGrant(
        target: target,
        recipientUserId: member.userId,
        access: LocalRecordShareAccess.read,
      );

      store.signOutLocalOwner();
      await store.internalAuthenticateLocalUser(
        username: 'sharing-manager-attempt',
        password: memberPassword,
      );
      await expectLater(
        store.recordSharing.createGrant(
          target: target,
          recipientUserId: ownerId,
          access: LocalRecordShareAccess.read,
        ),
        throwsA(isA<ExtensionStoreException>()),
      );
      await expectLater(
        store.recordSharing.revokeGrant(target: target, grantId: grant.grantId),
        throwsA(isA<ExtensionStoreException>()),
      );
      store.signOutLocalOwner();
      await store.authenticateLocalOwner(
        username: 'sharing-owner',
        password: ownerPassword,
      );
      expect(
        await store.recordSharing.listActiveGrants(target),
        hasLength(1),
        reason:
            'Denied management attempts leave the owner audit trail and grant unchanged.',
      );
      await store.recordSharing.revokeGrant(
        target: target,
        grantId: grant.grantId,
      );
      final audit = await LocalAuditTrailService(store).readRecent(limit: 100);
      final shareAudit =
          audit.where((event) => event.targetId == grant.grantId).toList()
            ..sort((left, right) => left.sequence.compareTo(right.sequence));
      expect(shareAudit.map((event) => event.action), [
        'record.share.grant',
        'record.share.revoke',
      ]);
      expect(shareAudit.every((event) => event.actorUserId == ownerId), isTrue);
      expect(
        shareAudit.every((event) => event.outcome.name == 'success'),
        isTrue,
      );
      expect(await store.recordSharing.listActiveGrants(target), isEmpty);
    },
  );

  test(
    'expired grant stops authorizing a direct record lookup at the boundary',
    () async {
      final member = await store.createLocalUser(
        username: 'sharing-expiry-reader',
        displayName: 'Expiry Reader',
        password: memberPassword,
      );
      final role = await store.createLocalRole(name: 'Expiry Readers');
      await store.assignLocalRole(userId: member.userId, roleId: role.roleId);
      await store.setLocalRolePermission(
        roleId: role.roleId,
        permission: 'platform.records.read',
        effect: LocalPermissionEffect.allow,
      );
      await store.createRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        scope: _scope,
        recordId: 'expires-at-boundary',
        values: const {'name': 'Short-lived access'},
      );
      final target = LocalRecordSharingTarget(
        workspaceId: store.authenticatedLocalSession!.workspaceId,
        moduleId: _moduleId,
        docTypeName: 'Asset',
        recordId: 'expires-at-boundary',
        scope: _scope,
      );
      final grant = await store.recordSharing.createGrant(
        target: target,
        recipientUserId: member.userId,
        access: LocalRecordShareAccess.read,
        expiresAtUtc: now.add(const Duration(minutes: 1)),
      );

      store.signOutLocalOwner();
      await store.internalAuthenticateLocalUser(
        username: 'sharing-expiry-reader',
        password: memberPassword,
      );
      expect(
        await store.getRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: target.recordId,
          scope: _scope,
        ),
        isNotNull,
      );
      now = now.add(const Duration(minutes: 1));
      expect(
        await store.getRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: target.recordId,
          scope: _scope,
        ),
        isNull,
        reason: 'Expiry is exclusive and takes effect without a new login.',
      );
      store.signOutLocalOwner();
      await store.authenticateLocalOwner(
        username: 'sharing-owner',
        password: ownerPassword,
      );
      expect(await store.recordSharing.listActiveGrants(target), isEmpty);
      expect(await store.recordSharing.listActiveGrants(target), isEmpty);
      final events = await LocalAuditTrailService(store).readRecent(limit: 100);
      expect(
        events.where(
          (event) =>
              event.targetId == grant.grantId &&
              event.action == 'record.share.expire',
        ),
        hasLength(1),
      );
      now = now.subtract(const Duration(seconds: 30));
      // Clock rollback invalidates the authenticated session; access must fail closed.
      await expectLater(
        store.recordSharing.listActiveGrants(target),
        throwsA(isA<StateError>()),
      );
      now = now.add(const Duration(seconds: 30));
      await store.authenticateLocalOwner(
        username: 'sharing-owner',
        password: ownerPassword,
      );
      expect(await store.recordSharing.listActiveGrants(target), isEmpty);
    },
  );

  test(
    'disabled and cross-workspace recipients cannot receive a local grant',
    () async {
      final disabled = await store.createLocalUser(
        username: 'sharing-disabled-recipient',
        displayName: 'Disabled Recipient',
        password: memberPassword,
      );
      await store.setLocalUserEnabled(userId: disabled.userId, enabled: false);
      await store.createRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        scope: _scope,
        recordId: 'recipient-eligibility-target',
        values: const {'name': 'Eligibility target'},
      );
      final target = LocalRecordSharingTarget(
        workspaceId: store.authenticatedLocalSession!.workspaceId,
        moduleId: _moduleId,
        docTypeName: 'Asset',
        recordId: 'recipient-eligibility-target',
        scope: _scope,
      );

      final otherWorkspaceStore = await LocalExtensionStore.open(
        factory: databaseFactoryFfiNoIsolate,
        path: '${directory.path}${Platform.pathSeparator}foreign.sqlite3',
        clock: () => now,
        singleInstance: false,
        enforceLocalIdentity: true,
      );
      late String foreignUserId;
      late String foreignWorkspaceId;
      try {
        final foreignWorkspace = await otherWorkspaceStore.createLocalWorkspace(
          workspaceName: 'Separate sharing workspace',
          ownerDisplayName: 'Separate Owner',
          username: 'separate-sharing-owner',
          password: ownerPassword,
        );
        foreignWorkspaceId = foreignWorkspace.workspaceId;
        final foreignUser = await otherWorkspaceStore.createLocalUser(
          username: 'separate-workspace-user',
          displayName: 'Separate Workspace User',
          password: memberPassword,
        );
        foreignUserId = foreignUser.userId;
      } finally {
        otherWorkspaceStore.signOutLocalOwner();
        await otherWorkspaceStore.close();
      }
      expect(foreignWorkspaceId, isNot(target.workspaceId));

      for (final recipientId in [disabled.userId, foreignUserId]) {
        await expectLater(
          store.recordSharing.createGrant(
            target: target,
            recipientUserId: recipientId,
            access: LocalRecordShareAccess.read,
          ),
          throwsA(isA<ExtensionStoreException>()),
        );
      }
      expect(
        await store.recordSharing.listActiveGrants(target),
        isEmpty,
        reason: 'Ineligible recipient attempts must not persist share rows.',
      );
    },
  );

  test(
    'an accepted record becomes unavailable to an existing WRITE grant',
    () async {
      final member = await store.createLocalUser(
        username: 'sharing-write-recipient',
        displayName: 'Sharing Write Recipient',
        password: memberPassword,
      );
      final role = await store.createLocalRole(name: 'Sharing Writers');
      await store.assignLocalRole(userId: member.userId, roleId: role.roleId);
      for (final permission in const [
        'platform.records.read',
        'platform.records.update',
      ]) {
        await store.setLocalRolePermission(
          roleId: role.roleId,
          permission: permission,
          effect: LocalPermissionEffect.allow,
        );
      }
      final created = await store.createRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        scope: _scope,
        recordId: 'shared-then-accepted',
        values: const {'name': 'Immutable after acceptance'},
      );
      final target = LocalRecordSharingTarget(
        workspaceId: store.authenticatedLocalSession!.workspaceId,
        moduleId: _moduleId,
        docTypeName: 'Asset',
        recordId: created.recordId,
        scope: _scope,
      );
      final grant = await store.recordSharing.createGrant(
        target: target,
        recipientUserId: member.userId,
        access: LocalRecordShareAccess.write,
      );

      await seedLegacyAcceptedRecord(
        factory: databaseFactoryFfi,
        path: '${directory.path}${Platform.pathSeparator}sharing.sqlite3',
        recordId: created.recordId,
        scope: _scope,
        commandId: 's098-accept-record',
      );

      store.signOutLocalOwner();
      await store.internalAuthenticateLocalUser(
        username: 'sharing-write-recipient',
        password: memberPassword,
      );
      await expectLater(
        store.updateRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: created.recordId,
          scope: _scope,
          expectedRevision: created.revision,
          values: const {'name': 'Must remain unchanged'},
        ),
        throwsA(
          isA<ExtensionStoreException>().having(
            (error) => error.code,
            'code',
            'LOCAL_RECORD_PERMISSION_DENIED',
          ),
        ),
      );
      expect(
        await store.getRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: created.recordId,
          scope: _scope,
        ),
        isNull,
        reason:
            'A share cannot expose a record after it leaves LOCAL_ONLY state.',
      );

      store.signOutLocalOwner();
      await store.authenticateLocalOwner(
        username: 'sharing-owner',
        password: ownerPassword,
      );
      final listedGrants = await store.recordSharing.listActiveGrants(target);
      expect(
        listedGrants.map((item) => item.grantId),
        [grant.grantId],
        reason:
            'The original owner can list only exact active grant metadata after acceptance.',
      );
      await store.recordSharing.revokeGrant(
        target: target,
        grantId: grant.grantId,
      );
      final audit = await LocalAuditTrailService(store).readRecent(limit: 100);
      expect(
        audit
            .where((event) => event.targetId == grant.grantId)
            .map((event) => event.action),
        unorderedEquals(['record.share.grant', 'record.share.revoke']),
        reason:
            'The original owner can clean up an exact grant after it becomes ineffective.',
      );
    },
  );

  test(
    'accepted role grant cleanup exposes metadata but never record access',
    () async {
      final member = await store.createLocalUser(
        username: 'sharing-role-cleanup-reader',
        displayName: 'Role Cleanup Reader',
        password: memberPassword,
      );
      final role = await store.createLocalRole(
        name: 'Accepted Record Reviewers',
      );
      await store.assignLocalRole(userId: member.userId, roleId: role.roleId);
      for (final permission in const [
        'platform.records.read',
        'platform.records.update',
      ]) {
        await store.setLocalRolePermission(
          roleId: role.roleId,
          permission: permission,
          effect: LocalPermissionEffect.allow,
        );
      }
      final created = await store.createRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        scope: _scope,
        recordId: 'accepted-role-cleanup',
        values: const {'name': 'Accepted role grant'},
      );
      final target = LocalRecordSharingTarget(
        workspaceId: store.authenticatedLocalSession!.workspaceId,
        moduleId: _moduleId,
        docTypeName: 'Asset',
        recordId: created.recordId,
        scope: _scope,
      );
      final grant = await store.recordSharing.createRoleGrant(
        target: target,
        recipientRoleId: role.roleId,
        access: LocalRecordShareAccess.write,
      );
      await seedLegacyAcceptedRecord(
        factory: databaseFactoryFfi,
        path: '${directory.path}${Platform.pathSeparator}sharing.sqlite3',
        recordId: created.recordId,
        scope: _scope,
        commandId: 's098-accept-role-record',
      );

      store.signOutLocalOwner();
      await store.internalAuthenticateLocalUser(
        username: 'sharing-role-cleanup-reader',
        password: memberPassword,
      );
      expect(
        await store.recordSharing.permitsSharedOperation(
          target: target,
          operation: 'read',
        ),
        isFalse,
        reason:
            'Role membership and platform read permission do not override host acceptance.',
      );
      expect(
        await store.recordSharing.permitsSharedOperation(
          target: target,
          operation: 'write',
        ),
        isFalse,
        reason:
            'A WRITE grant does not override immutable accepted-record policy.',
      );
      expect(
        await store.getRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: created.recordId,
          scope: _scope,
        ),
        isNull,
      );
      await expectLater(
        store.updateRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: created.recordId,
          scope: _scope,
          expectedRevision: created.revision,
          values: const {'name': 'Must remain immutable'},
        ),
        throwsA(isA<ExtensionStoreException>()),
      );

      store.signOutLocalOwner();
      await store.authenticateLocalOwner(
        username: 'sharing-owner',
        password: ownerPassword,
      );
      final listed = await store.recordSharing.listActiveGrants(target);
      expect(listed, hasLength(1));
      expect(listed.single.grantId, grant.grantId);
      expect(listed.single.recipientKind, LocalRecordShareRecipientKind.role);
      expect(listed.single.recipientId, role.roleId);
      await store.recordSharing.revokeGrant(
        target: target,
        grantId: grant.grantId,
      );
      expect(await store.recordSharing.listActiveGrants(target), isEmpty);

      store.signOutLocalOwner();
      await store.internalAuthenticateLocalUser(
        username: 'sharing-role-cleanup-reader',
        password: memberPassword,
      );
      expect(
        await store.recordSharing.permitsSharedOperation(
          target: target,
          operation: 'read',
        ),
        isFalse,
      );
      expect(
        await store.recordSharing.permitsSharedOperation(
          target: target,
          operation: 'write',
        ),
        isFalse,
      );
    },
  );

  test('post-acceptance grant cleanup remains workspace-owner only', () async {
    final member = await store.createLocalUser(
      username: 'sharing-cleanup-non-owner',
      displayName: 'Cleanup Non Owner',
      password: memberPassword,
    );
    final role = await store.createLocalRole(name: 'Broad Record Managers');
    await store.assignLocalRole(userId: member.userId, roleId: role.roleId);
    for (final permission in const [
      'platform.records.read',
      'platform.records.update',
    ]) {
      await store.setLocalRolePermission(
        roleId: role.roleId,
        permission: permission,
        effect: LocalPermissionEffect.allow,
      );
    }
    final created = await store.createRecord(
      moduleId: _moduleId,
      docTypeName: 'Asset',
      scope: _scope,
      recordId: 'owner-only-cleanup-target',
      values: const {'name': 'Owner-only cleanup target'},
    );
    final target = LocalRecordSharingTarget(
      workspaceId: store.authenticatedLocalSession!.workspaceId,
      moduleId: _moduleId,
      docTypeName: 'Asset',
      recordId: created.recordId,
      scope: _scope,
    );
    final grant = await store.recordSharing.createGrant(
      target: target,
      recipientUserId: member.userId,
      access: LocalRecordShareAccess.write,
    );
    await seedLegacyAcceptedRecord(
      factory: databaseFactoryFfi,
      path: '${directory.path}${Platform.pathSeparator}sharing.sqlite3',
      recordId: created.recordId,
      scope: _scope,
      commandId: 's098-owner-only-cleanup',
    );

    store.signOutLocalOwner();
    await store.internalAuthenticateLocalUser(
      username: 'sharing-cleanup-non-owner',
      password: memberPassword,
    );
    await expectLater(
      store.recordSharing.listActiveGrants(target),
      throwsA(isA<ExtensionStoreException>()),
      reason:
          'Broad record permissions do not authorize owner-only grant management.',
    );
    await expectLater(
      store.recordSharing.revokeGrant(target: target, grantId: grant.grantId),
      throwsA(
        isA<ExtensionStoreException>().having(
          (error) => error.code,
          'code',
          'LOCAL_RECORD_PERMISSION_DENIED',
        ),
      ),
      reason: 'A recipient cannot revoke the original owner\'s exact grant.',
    );

    store.signOutLocalOwner();
    await store.authenticateLocalOwner(
      username: 'sharing-owner',
      password: ownerPassword,
    );
    final stillActive = await store.recordSharing.listActiveGrants(target);
    expect(stillActive, hasLength(1));
    expect(stillActive.single.grantId, grant.grantId);
    expect(
      stillActive.single.grantorUserId,
      store.authenticatedLocalSession!.userId,
    );
    await store.recordSharing.revokeGrant(
      target: target,
      grantId: grant.grantId,
    );
    expect(await store.recordSharing.listActiveGrants(target), isEmpty);
  });
}
