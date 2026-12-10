import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/application_runtime/dynamic_record_details_page.dart';
import 'package:ventio_native_client/src/records/stage098_local_record_sharing.dart';

import '../support/stage098_accepted_record_fixture.dart';

const _moduleId = 'com.example.s098_non_owner_route';
const _scope = RecordScope(
  organizationId: 's098-non-owner-org',
  companyId: 's098-non-owner-company',
  branchId: 's098-non-owner-branch',
);
const _ownerUsername = 's098-non-owner-route-owner';
const _ownerPassword = 'S098-route-owner-password-2026!';
const _memberUsername = 's098-non-owner-route-member';
const _memberPassword = 'S098-route-member-password-2026!';
const _privateAcceptedValue = 'S098-private-accepted-value';

Map<String, dynamic> _assetType() => {
  'name': 'Asset',
  'moduleId': _moduleId,
  'schemaVersion': 1,
  'kind': 'operational',
  'label': 'Asset',
  'labelKey': 'extension.com_example_s098_non_owner_route.asset.name',
  'operations': ['read', 'create', 'update', 'delete'],
  'permissions': {
    'read': 'extension.com_example_s098_non_owner_route.asset.read',
    'create': 'extension.com_example_s098_non_owner_route.asset.create',
    'update': 'extension.com_example_s098_non_owner_route.asset.update',
    'delete': 'extension.com_example_s098_non_owner_route.asset.delete',
  },
  'fields': [
    {
      'name': 'name',
      'type': 'text',
      'required': true,
      'maxLength': 120,
      'label': 'Name',
      'labelKey': 'extension.com_example_s098_non_owner_route.asset.name_field',
    },
  ],
  'ui': {
    'listColumns': ['name'],
    'formFields': ['name'],
    'detailFields': ['name'],
  },
};

void main() {
  setUpAll(sqfliteFfiInit);

  late Directory temporary;
  late LocalExtensionStore store;
  late DocTypeDefinition definition;
  late LocalExtensionRecord staleAcceptedInput;
  late LocalRecordSharingTarget target;
  late String memberId;
  late String otherRecipientId;
  late String grantId;

  setUp(() async {
    temporary = await Directory.systemTemp.createTemp(
      'ventio_s098_non_owner_route_',
    );
    store = await LocalExtensionStore.open(
      factory: databaseFactoryFfiNoIsolate,
      path: '${temporary.path}${Platform.pathSeparator}workspace.sqlite3',
      enforceLocalIdentity: true,
      clock: () => DateTime.utc(2026, 12, 7, 15),
    );
    await store.createLocalWorkspace(
      workspaceName: 'S098 non-owner route workspace',
      ownerDisplayName: 'S098 Route Owner',
      username: _ownerUsername,
      password: _ownerPassword,
    );
    await store.createExtension(
      moduleId: _moduleId,
      displayName: 'S098 non-owner route asset',
      description: 'Non-owner accepted-record privacy route fixture.',
    );
    await store.saveDocType(_assetType());
    await store.activate(_moduleId);
    definition = DocTypeDefinition.fromJson(_assetType());

    final member = await store.createLocalUser(
      username: _memberUsername,
      displayName: 'S098 Broad Record Member',
      password: _memberPassword,
    );
    memberId = member.userId;
    final otherRecipient = await store.createLocalUser(
      username: 's098-non-owner-route-recipient',
      displayName: 'S098 Other Recipient',
      password: _memberPassword,
    );
    otherRecipientId = otherRecipient.userId;
    final role = await store.createLocalRole(name: 'S098 Broad Record Role');
    await store.assignLocalRole(userId: memberId, roleId: role.roleId);
    for (final permission in const [
      'platform.records.read',
      'platform.records.update',
      'platform.extensions.read',
    ]) {
      await store.setLocalRolePermission(
        roleId: role.roleId,
        permission: permission,
        effect: LocalPermissionEffect.allow,
      );
    }
    for (final operation in const ['read', 'update']) {
      await store.setLocalRecordPolicy(
        roleId: role.roleId,
        moduleId: _moduleId,
        docTypeName: 'Asset',
        operation: operation,
        effect: 'ALLOW',
        predicate: const {'op': 'true'},
      );
    }

    final created = await store.createRecord(
      moduleId: _moduleId,
      docTypeName: 'Asset',
      scope: _scope,
      recordId: 's098-non-owner-accepted-record',
      values: const {'name': _privateAcceptedValue},
    );
    target = LocalRecordSharingTarget(
      workspaceId: store.authenticatedLocalSession!.workspaceId,
      moduleId: _moduleId,
      docTypeName: 'Asset',
      recordId: created.recordId,
      scope: _scope,
    );
    final grant = await store.recordSharing.createGrant(
      target: target,
      recipientUserId: memberId,
      access: LocalRecordShareAccess.read,
    );
    grantId = grant.grantId;
    await seedLegacyAcceptedRecord(
      factory: databaseFactoryFfiNoIsolate,
      path: '${temporary.path}${Platform.pathSeparator}workspace.sqlite3',
      recordId: created.recordId,
      scope: _scope,
      commandId: 's098-non-owner-accepted-receipt',
    );
    // Model a previously owner-authorized route argument. DynamicRecordDetailsPage
    // must discard it and obtain a fresh projection from the member session.
    staleAcceptedInput = LocalExtensionRecord(
      recordId: created.recordId,
      moduleId: created.moduleId,
      docTypeName: created.docTypeName,
      scope: _scope,
      schemaVersion: created.schemaVersion,
      revision: created.revision,
      values: const {'name': _privateAcceptedValue},
      updatedAtUtc: created.updatedAtUtc,
      hostRevision: 1,
      authorityState: 'HOST_ACCEPTED',
      documentStatus: 1,
    );
  });

  tearDown(() async {
    store.signOutLocalOwner();
    await store.close();
    await temporary.delete(recursive: true);
  });

  testWidgets('broad non-owner cannot inspect or manage accepted-record shares', (
    tester,
  ) async {
    try {
      final ownerWorkspaceId = store.authenticatedLocalSession!.workspaceId;
      store.signOutLocalOwner();
      await tester.runAsync(() async {
        expect(
          await store.internalAuthenticateLocalUser(
            username: _memberUsername,
            password: _memberPassword,
          ),
          isNotNull,
        );

        await expectLater(
          store.recordSharing.listActiveGrants(target),
          throwsA(isA<ExtensionStoreException>()),
          reason:
              'Record read/update grants do not authorize share metadata listing.',
        );
        await expectLater(
          store.listLocalUsers(),
          throwsA(isA<ExtensionStoreException>()),
          reason:
              'The unavailable share panel must not enumerate workspace users.',
        );
        await expectLater(
          store.listLocalRoles(),
          throwsA(isA<ExtensionStoreException>()),
          reason:
              'The unavailable share panel must not enumerate workspace roles.',
        );
        await expectLater(
          store.recordSharing.createGrant(
            target: target,
            recipientUserId: otherRecipientId,
            access: LocalRecordShareAccess.read,
          ),
          throwsA(
            isA<ExtensionStoreException>().having(
              (error) => error.code,
              'code',
              'LOCAL_RECORD_PERMISSION_DENIED',
            ),
          ),
          reason: 'Broad record permissions do not authorize share creation.',
        );
        await expectLater(
          store.recordSharing.revokeGrant(target: target, grantId: grantId),
          throwsA(
            isA<ExtensionStoreException>().having(
              (error) => error.code,
              'code',
              'LOCAL_RECORD_PERMISSION_DENIED',
            ),
          ),
          reason: 'A non-owner cannot revoke the owner\'s grant.',
        );
      });
      tester.view.physicalSize = const Size(1200, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.runAsync(() async {
        await tester.pumpWidget(
          MaterialApp(
            home: DynamicRecordDetailsPage(
              store: store,
              moduleId: _moduleId,
              definition: definition,
              scope: _scope,
              record: staleAcceptedInput,
            ),
          ),
        );
      });
      final deadline = Stopwatch()..start();
      while (find.byType(CircularProgressIndicator).evaluate().isNotEmpty &&
          deadline.elapsed < const Duration(seconds: 8)) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 20));
      }

      expect(find.text(_privateAcceptedValue), findsNothing);
      expect(
        find.text('The record could not be saved. Try again.'),
        findsWidgets,
        reason: 'The non-owner route remains on the generic failure surface.',
      );
      expect(find.text('Local sharing'), findsNothing);
      expect(find.text('S098 Broad Record Member'), findsNothing);
      expect(find.text('Share record'), findsNothing);
      expect(find.byTooltip('Revoke local share'), findsNothing);
      expect(find.byKey(const ValueKey('stage098-create-share')), findsNothing);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      await tester.runAsync(() async {
        store.signOutLocalOwner();
        await store.authenticateLocalOwner(
          username: _ownerUsername,
          password: _ownerPassword,
        );
        expect(
          (await store.recordSharing.listActiveGrants(
            target,
          )).map((grant) => grant.grantId),
          [grantId],
          reason: 'Denied member attempts leave the owner grant unchanged.',
        );
        expect(ownerWorkspaceId, target.workspaceId);
      });
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    }
  });
}
