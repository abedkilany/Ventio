import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';

const _moduleId = 'com.example.stage095_comments';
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
  'labelKey': 'extension.com_example_stage095_comments.asset.name',
  'operations': ['read', 'create', 'update', 'delete'],
  'permissions': {
    'read': 'extension.com_example_stage095_comments.asset.read',
    'create': 'extension.com_example_stage095_comments.asset.create',
    'update': 'extension.com_example_stage095_comments.asset.update',
    'delete': 'extension.com_example_stage095_comments.asset.delete',
  },
  'fields': [
    {
      'name': 'name',
      'type': 'text',
      'required': true,
      'maxLength': 80,
      'label': 'Name',
      'labelKey': 'extension.com_example_stage095_comments.asset.name_field',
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

  Future<void> allowNameReadForRole(String workspaceId, String roleId) async {
    // Mention recipients need both row and field read access to the target.
    // Seed the same real owner-managed policy table used by record reads.
    final database = await databaseFactoryFfi.openDatabase(
      path,
      options: OpenDatabaseOptions(singleInstance: false),
    );
    try {
      await database.insert('local_record_field_policies', {
        'workspace_id': workspaceId,
        'role_id': roleId,
        'module_id': _moduleId,
        'doctype_name': 'Asset',
        'field_path': 'name',
        'operation': 'read',
        'effect': 'ALLOW',
      });
    } finally {
      await database.close();
    }
  }

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('stage095-store-');
    path = '${directory.path}${Platform.pathSeparator}workspace.sqlite3';
    await open();
    await store.createLocalWorkspace(
      workspaceName: 'Comment workspace',
      ownerDisplayName: 'Comment Owner',
      username: 'stage095-owner',
      password: 'S095-owner-password-2026!',
    );
    await store.createExtension(
      moduleId: _moduleId,
      displayName: 'Comment assets',
      description: 'Stage 095 store integration fixture.',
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
    'store wires authorized comments and preserves history on reopen',
    () async {
      final session = store.authenticatedLocalSession!;
      final target = LocalRecordCommentTarget(
        workspaceId: session.workspaceId,
        moduleId: _moduleId,
        docTypeName: 'Asset',
        recordId: 'asset-one',
        scope: _scope,
      );
      final comment = await store.recordComments.addComment(
        target: target,
        body: '<b>plain text</b>',
      );
      await store.recordComments.editComment(
        target: target,
        commentId: comment.commentId,
        body: 'Edited plain text',
      );
      expect(
        (await store.recordComments.history(
          target: target,
          commentId: comment.commentId,
        )).map((entry) => entry.action),
        ['CREATED', 'EDITED'],
      );

      await store.close();
      await open();
      await store.authenticateLocalOwner(
        username: 'stage095-owner',
        password: 'S095-owner-password-2026!',
      );
      expect(
        (await store.recordComments.listComments(target)).single.body,
        'Edited plain text',
      );
      await store.recordComments.deleteComment(
        target: target,
        commentId: comment.commentId,
      );
      expect(await store.recordComments.listComments(target), isEmpty);
      expect(
        (await store.recordComments.history(
          target: target,
          commentId: comment.commentId,
        )).map((entry) => entry.action),
        ['CREATED', 'EDITED', 'DELETED'],
      );
      store.signOutLocalOwner();
      expect(() => store.recordComments.listComments(target), throwsStateError);
    },
  );

  // S097 end-to-end store regression source; NOT_RUN.
  test(
    'S097 store-backed comment mentions deduplicate and disappear after deletion',
    () async {
      final owner = store.authenticatedLocalSession!;
      final target = LocalRecordCommentTarget(
        workspaceId: owner.workspaceId,
        moduleId: _moduleId,
        docTypeName: 'Asset',
        recordId: 'asset-one',
        scope: _scope,
      );
      final member = await store.createLocalUser(
        username: 'stage097-member',
        displayName: 'Mention Member',
        password: 'S097-member-password-2026!',
      );
      final disabled = await store.createLocalUser(
        username: 'stage097-disabled',
        displayName: 'Disabled Mention Member',
        password: 'S097-disabled-password-2026!',
      );
      await store.setLocalUserEnabled(userId: disabled.userId, enabled: false);
      final noRecordAccess = await store.createLocalUser(
        username: 'stage097-no-record-access',
        displayName: 'Unauthorized Mention Member',
        password: 'S097-no-access-password-2026!',
      );
      final role = await store.createLocalRole(name: 'S097 Mention Readers');
      await store.assignLocalRole(userId: member.userId, roleId: role.roleId);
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
        effect: 'ALLOW',
        predicate: const {'op': 'true'},
      );
      await allowNameReadForRole(owner.workspaceId, role.roleId);

      final comment = await store.recordComments.addComment(
        target: target,
        body:
            'Hello @{stage097-member} @{stage097-disabled} @{stage097-no-record-access}; private comment body',
        mentionRecipientUserIds: {
          member.userId,
          disabled.userId,
          noRecordAccess.userId,
        },
      );
      store.signOutLocalOwner();
      expect(
        await store.internalAuthenticateLocalUser(
          username: 'stage097-member',
          password: 'S097-member-password-2026!',
        ),
        isNotNull,
      );
      final firstInbox = await store.notifications.inbox(
        owner.workspaceId,
        member.userId,
      );
      expect(firstInbox, hasLength(1));
      expect(
        firstInbox.single.message,
        isNot(contains('private comment body')),
      );

      store.signOutLocalOwner();
      expect(
        await store.internalAuthenticateLocalUser(
          username: 'stage097-no-record-access',
          password: 'S097-no-access-password-2026!',
        ),
        isNotNull,
      );
      expect(
        await store.notifications.inbox(
          owner.workspaceId,
          noRecordAccess.userId,
        ),
        isEmpty,
      );
      await expectLater(
        store.recordComments.listComments(target),
        throwsA(isA<ExtensionStoreException>()),
        reason:
            'A forged or stale recipient ID cannot read a comment without live record access.',
      );

      await store.close();
      await open();
      expect(
        await store.internalAuthenticateLocalUser(
          username: 'stage097-member',
          password: 'S097-member-password-2026!',
        ),
        isNotNull,
      );
      expect(
        await store.notifications.inbox(owner.workspaceId, member.userId),
        hasLength(1),
        reason: 'The content-free notification survives store restart.',
      );

      store.signOutLocalOwner();
      await store.authenticateLocalOwner(
        username: 'stage095-owner',
        password: 'S095-owner-password-2026!',
      );
      await store.recordComments.editComment(
        target: target,
        commentId: comment.commentId,
        body: 'Edited @{stage097-member}; still private comment body',
        mentionRecipientUserIds: {member.userId},
      );
      store.signOutLocalOwner();
      await store.internalAuthenticateLocalUser(
        username: 'stage097-member',
        password: 'S097-member-password-2026!',
      );
      expect(
        await store.notifications.inbox(owner.workspaceId, member.userId),
        hasLength(1),
        reason: 'An unchanged recipient is not notified again on edit.',
      );

      store.signOutLocalOwner();
      await store.authenticateLocalOwner(
        username: 'stage095-owner',
        password: 'S095-owner-password-2026!',
      );
      await store.recordComments.deleteComment(
        target: target,
        commentId: comment.commentId,
      );
      store.signOutLocalOwner();
      await store.internalAuthenticateLocalUser(
        username: 'stage097-member',
        password: 'S097-member-password-2026!',
      );
      expect(
        await store.notifications.inbox(owner.workspaceId, member.userId),
        isEmpty,
        reason:
            'A deleted comment source no longer authorizes its mention event.',
      );

      store.signOutLocalOwner();
      await store.authenticateLocalOwner(
        username: 'stage095-owner',
        password: 'S095-owner-password-2026!',
      );
      await store.recordComments.addComment(
        target: target,
        body: 'A reader access change hides this mention.',
        mentionRecipientUserIds: {member.userId},
      );
      store.signOutLocalOwner();
      await store.internalAuthenticateLocalUser(
        username: 'stage097-member',
        password: 'S097-member-password-2026!',
      );
      final accessRevokedInbox = await store.notifications.inbox(
        owner.workspaceId,
        member.userId,
      );
      expect(accessRevokedInbox, hasLength(1));

      store.signOutLocalOwner();
      await store.authenticateLocalOwner(
        username: 'stage095-owner',
        password: 'S095-owner-password-2026!',
      );
      await store.removeLocalRolePermission(
        roleId: role.roleId,
        permission: 'platform.records.read',
      );
      store.signOutLocalOwner();
      await store.internalAuthenticateLocalUser(
        username: 'stage097-member',
        password: 'S097-member-password-2026!',
      );
      expect(
        await store.notifications.inbox(owner.workspaceId, member.userId),
        isEmpty,
        reason:
            'A mention is hidden after the recipient loses record-read permission.',
      );
      expect(
        await store.notifications.authorizedNavigationTarget(
          workspaceId: owner.workspaceId,
          recipientUserId: member.userId,
          notificationId: accessRevokedInbox.single.notificationId,
        ),
        isNull,
        reason:
            'A stale mention link cannot navigate after record-read revocation.',
      );
      await expectLater(
        store.recordComments.listComments(target),
        throwsA(isA<ExtensionStoreException>()),
      );

      store.signOutLocalOwner();
      await store.authenticateLocalOwner(
        username: 'stage095-owner',
        password: 'S095-owner-password-2026!',
      );
      final wrongWorkspace = LocalRecordCommentTarget(
        workspaceId: 'forged-workspace',
        moduleId: _moduleId,
        docTypeName: 'Asset',
        recordId: 'asset-one',
        scope: _scope,
      );
      await expectLater(
        store.recordComments.addComment(
          target: wrongWorkspace,
          body: 'Forged cross-workspace @{stage097-member}',
          mentionRecipientUserIds: {member.userId},
        ),
        throwsA(isA<ExtensionStoreException>()),
        reason:
            'Workspace identity is bound to the authenticated source event.',
      );
    },
  );

  test(
    'direct comment ids fail closed for a different record context',
    () async {
      final session = store.authenticatedLocalSession!;
      final target = LocalRecordCommentTarget(
        workspaceId: session.workspaceId,
        moduleId: _moduleId,
        docTypeName: 'Asset',
        recordId: 'asset-one',
        scope: _scope,
      );
      final comment = await store.recordComments.addComment(
        target: target,
        body: 'Private to this record',
      );
      final wrongContext = LocalRecordCommentTarget(
        workspaceId: session.workspaceId,
        moduleId: _moduleId,
        docTypeName: 'Asset',
        recordId: 'asset-missing',
        scope: _scope,
      );
      await expectLater(
        store.recordComments.history(
          target: wrongContext,
          commentId: comment.commentId,
        ),
        throwsA(isA<ExtensionStoreException>()),
      );
    },
  );

  test(
    'read-only record access does not authorize comment mutations',
    () async {
      final ownerSession = store.authenticatedLocalSession!;
      final target = LocalRecordCommentTarget(
        workspaceId: ownerSession.workspaceId,
        moduleId: _moduleId,
        docTypeName: 'Asset',
        recordId: 'asset-one',
        scope: _scope,
      );
      final existingComment = await store.recordComments.addComment(
        target: target,
        body: 'Owner comment',
      );
      final member = await store.createLocalUser(
        username: 'stage095-reader',
        displayName: 'Read Only Member',
        password: 'S095-reader-password-2026!',
      );
      final role = await store.createLocalRole(name: 'S095 Comment Reader');
      await store.assignLocalRole(userId: member.userId, roleId: role.roleId);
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
      await store.internalAuthenticateLocalUser(
        username: 'stage095-reader',
        password: 'S095-reader-password-2026!',
      );
      expect(
        (await store.recordComments.listComments(target)).single.body,
        'Owner comment',
      );
      await expectLater(
        store.recordComments.addComment(target: target, body: 'Must be denied'),
        throwsA(isA<ExtensionStoreException>()),
      );
      await expectLater(
        store.recordComments.editComment(
          target: target,
          commentId: existingComment.commentId,
          body: 'Must be denied',
        ),
        throwsA(isA<ExtensionStoreException>()),
      );
      await expectLater(
        store.recordComments.deleteComment(
          target: target,
          commentId: existingComment.commentId,
        ),
        throwsA(isA<ExtensionStoreException>()),
      );
    },
  );

  // S097 comment recipient removal/re-add lifecycle source regression; NOT_RUN.
  test(
    'S097 comment mention re-add publishes only the new event alert',
    () async {
      final owner = store.authenticatedLocalSession!;
      final target = LocalRecordCommentTarget(
        workspaceId: owner.workspaceId,
        moduleId: _moduleId,
        docTypeName: 'Asset',
        recordId: 'asset-one',
        scope: _scope,
      );
      final member = await store.createLocalUser(
        username: 'stage097-readd-member',
        displayName: 'Re-added Mention Member',
        password: 'S097-readd-member-password-2026!',
      );
      final role = await store.createLocalRole(
        name: 'S097 Re-added Mention Readers',
      );
      await store.assignLocalRole(userId: member.userId, roleId: role.roleId);
      for (final permission in [
        'platform.records.read',
        'platform.extensions.read',
      ]) {
        await store.setLocalRolePermission(
          roleId: role.roleId,
          permission: permission,
          effect: LocalPermissionEffect.allow,
        );
      }
      await store.setLocalRecordPolicy(
        roleId: role.roleId,
        moduleId: _moduleId,
        docTypeName: 'Asset',
        operation: 'read',
        effect: 'ALLOW',
        predicate: const {'op': 'true'},
      );
      await allowNameReadForRole(owner.workspaceId, role.roleId);
      final comment = await store.recordComments.addComment(
        target: target,
        body: 'Hello @{stage097-readd-member}; initial private body',
        mentionRecipientUserIds: {member.userId},
      );

      store.signOutLocalOwner();
      expect(
        await store.internalAuthenticateLocalUser(
          username: 'stage097-readd-member',
          password: 'S097-readd-member-password-2026!',
        ),
        isNotNull,
      );
      final firstInbox = await store.notifications.inbox(
        owner.workspaceId,
        member.userId,
      );
      expect(firstInbox, hasLength(1));
      final oldAlert = firstInbox.single;
      expect(oldAlert.message, isNot(contains('initial private body')));
      expect(
        await store.notifications.authorizedNavigationTarget(
          workspaceId: owner.workspaceId,
          recipientUserId: member.userId,
          notificationId: oldAlert.notificationId,
        ),
        isNotNull,
      );

      store.signOutLocalOwner();
      await store.authenticateLocalOwner(
        username: 'stage095-owner',
        password: 'S095-owner-password-2026!',
      );
      await store.recordComments.editComment(
        target: target,
        commentId: comment.commentId,
        body: 'Mention removed from this edit.',
        mentionRecipientUserIds: const {},
      );
      store.signOutLocalOwner();
      expect(
        await store.internalAuthenticateLocalUser(
          username: 'stage097-readd-member',
          password: 'S097-readd-member-password-2026!',
        ),
        isNotNull,
      );
      expect(
        await store.notifications.inbox(owner.workspaceId, member.userId),
        isEmpty,
        reason: 'A removed mention no longer appears in the live inbox.',
      );
      expect(
        await store.notifications.authorizedNavigationTarget(
          workspaceId: owner.workspaceId,
          recipientUserId: member.userId,
          notificationId: oldAlert.notificationId,
        ),
        isNull,
        reason: 'A removed mention cannot navigate through its stale alert.',
      );
      expect(
        await store.notifications.markRead(
          owner.workspaceId,
          member.userId,
          oldAlert.notificationId,
        ),
        isFalse,
        reason: 'A removed mention cannot mutate the stale alert.',
      );

      store.signOutLocalOwner();
      await store.authenticateLocalOwner(
        username: 'stage095-owner',
        password: 'S095-owner-password-2026!',
      );
      await store.recordComments.editComment(
        target: target,
        commentId: comment.commentId,
        body: 'Mention re-added @{stage097-readd-member}; new private body',
        mentionRecipientUserIds: {member.userId},
      );
      store.signOutLocalOwner();
      expect(
        await store.internalAuthenticateLocalUser(
          username: 'stage097-readd-member',
          password: 'S097-readd-member-password-2026!',
        ),
        isNotNull,
      );
      final readdedInbox = await store.notifications.inbox(
        owner.workspaceId,
        member.userId,
      );
      expect(
        readdedInbox,
        hasLength(1),
        reason: 'Re-adding a user emits only its new edit-event alert.',
      );
      expect(
        readdedInbox.single.notificationId,
        isNot(oldAlert.notificationId),
      );
      expect(
        readdedInbox.single.deduplicationKey,
        isNot(oldAlert.deduplicationKey),
      );
      expect(readdedInbox.single.message, isNot(contains('new private body')));
      expect(
        await store.notifications.authorizedNavigationTarget(
          workspaceId: owner.workspaceId,
          recipientUserId: member.userId,
          notificationId: oldAlert.notificationId,
        ),
        isNull,
        reason: 'A later re-add does not revive the earlier notification row.',
      );
    },
  );
}
