import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/notifications/stage081_local_notification_repository.dart';

const _moduleId = 'com.example.stage096_notes';
const _scope = RecordScope(
  organizationId: 'org-one',
  companyId: 'company-one',
  branchId: 'branch-one',
);

Future<void> _allowAssetNameReadForRole({
  required String databasePath,
  required String workspaceId,
  required String roleId,
}) async {
  // An eligible mention audience needs actual row and field read access.
  final database = await databaseFactoryFfi.openDatabase(
    databasePath,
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

Map<String, dynamic> _asset() => {
  'name': 'Asset',
  'moduleId': _moduleId,
  'schemaVersion': 1,
  'kind': 'operational',
  'label': 'Asset',
  'labelKey': 'extension.com_example_stage096_notes.asset.name',
  'operations': ['read', 'create', 'update', 'delete'],
  'permissions': {
    'read': 'extension.com_example_stage096_notes.asset.read',
    'create': 'extension.com_example_stage096_notes.asset.create',
    'update': 'extension.com_example_stage096_notes.asset.update',
    'delete': 'extension.com_example_stage096_notes.asset.delete',
  },
  'fields': [
    {
      'name': 'name',
      'type': 'text',
      'required': true,
      'maxLength': 80,
      'label': 'Name',
      'labelKey': 'extension.com_example_stage096_notes.asset.name_field',
    },
  ],
  'ui': {
    'listColumns': ['name'],
    'formFields': ['name'],
    'detailFields': ['name'],
  },
};

Future<void> _insertForgedMentionNotification({
  required String databasePath,
  required String notificationId,
  required String recipientUserId,
  required String sourceEventId,
  required LocalRecordCommentTarget target,
}) async {
  final database = await databaseFactoryFfi.openDatabase(
    databasePath,
    options: OpenDatabaseOptions(singleInstance: false),
  );
  try {
    await database.insert(stage081NotificationsTable, {
      'notification_id': notificationId,
      'workspace_id': target.workspaceId,
      'recipient_user_id': recipientUserId,
      'deduplication_key': sourceEventId,
      'producer_kind': 'record.mention',
      'kind': 'record.mention',
      'title': 'Someone mentioned you',
      'message': 'Sensitive forged payload',
      'created_at_utc': DateTime.utc(2026).toIso8601String(),
      'is_read': 0,
      'is_dismissed': 0,
      'module_id': target.moduleId,
      'doctype_name': target.docTypeName,
      'record_id': target.recordId,
      'organization_id': target.scope.organizationId,
      'company_id': target.scope.companyId,
      'branch_id': target.scope.branchId,
    });
  } finally {
    await database.close();
  }
}

Future<String> _readNoteCreatedEventId({
  required String databasePath,
  required String noteId,
}) async {
  final database = await databaseFactoryFfi.openDatabase(
    databasePath,
    options: OpenDatabaseOptions(singleInstance: false),
  );
  try {
    final rows = await database.query(
      'stage096_internal_note_audit',
      columns: const ['event_id'],
      where: "note_id = ? AND action = 'CREATED'",
      whereArgs: [noteId],
      limit: 1,
    );
    return rows.single['event_id']! as String;
  } finally {
    await database.close();
  }
}

Future<List<Map<String, Object?>>> _readMentionRecipientHistory({
  required String databasePath,
  required String noteId,
}) async {
  final database = await databaseFactoryFfi.openDatabase(
    databasePath,
    options: OpenDatabaseOptions(singleInstance: false),
  );
  try {
    return database.query(
      'stage097_mention_recipient_history',
      where: '''content_kind = 'INTERNAL_NOTE' AND content_id = ?
        AND visibility_scope_id = 'internal' ''',
      whereArgs: [noteId],
    );
  } finally {
    await database.close();
  }
}

Future<void> _rewriteNoteEventActor({
  required String databasePath,
  required String sourceEventId,
  required String actorUserId,
}) async {
  final database = await databaseFactoryFfi.openDatabase(
    databasePath,
    options: OpenDatabaseOptions(singleInstance: false),
  );
  try {
    await database.update(
      'stage096_internal_note_audit',
      {'actor_user_id': actorUserId},
      where: 'event_id = ?',
      whereArgs: [sourceEventId],
    );
  } finally {
    await database.close();
  }
}

Future<String> _readMentionNotificationId({
  required String databasePath,
  required String sourceEventId,
  required String recipientUserId,
}) async {
  final database = await databaseFactoryFfi.openDatabase(
    databasePath,
    options: OpenDatabaseOptions(singleInstance: false),
  );
  try {
    final rows = await database.query(
      stage081NotificationsTable,
      columns: const ['notification_id'],
      where: 'deduplication_key = ? AND recipient_user_id = ?',
      whereArgs: [sourceEventId, recipientUserId],
      limit: 1,
    );
    return rows.single['notification_id']! as String;
  } finally {
    await database.close();
  }
}

Future<void> _rewriteNotificationTarget({
  required String databasePath,
  required String notificationId,
  required LocalRecordCommentTarget target,
}) async {
  final database = await databaseFactoryFfi.openDatabase(
    databasePath,
    options: OpenDatabaseOptions(singleInstance: false),
  );
  try {
    await database.update(
      stage081NotificationsTable,
      {
        'module_id': target.moduleId,
        'doctype_name': target.docTypeName,
        'record_id': target.recordId,
        'organization_id': target.scope.organizationId,
        'company_id': target.scope.companyId,
        'branch_id': target.scope.branchId,
      },
      where: 'notification_id = ?',
      whereArgs: [notificationId],
    );
  } finally {
    await database.close();
  }
}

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
    directory = await Directory.systemTemp.createTemp('stage096-notes-');
    path = '${directory.path}${Platform.pathSeparator}workspace.sqlite3';
    await open();
    await store.createLocalWorkspace(
      workspaceName: 'Notes workspace',
      ownerDisplayName: 'Notes Owner',
      username: 'stage096-owner',
      password: 'S096-owner-password-2026!',
    );
    await store.createExtension(
      moduleId: _moduleId,
      displayName: 'Internal notes assets',
      description: 'Stage 096 store integration fixture.',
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
    'internal notes require live audience access beyond parent record access',
    () async {
      final session = store.authenticatedLocalSession!;
      final target = LocalRecordCommentTarget(
        workspaceId: session.workspaceId,
        moduleId: _moduleId,
        docTypeName: 'Asset',
        recordId: 'asset-one',
        scope: _scope,
      );
      final note = await store.internalNotes.addNote(
        target: target,
        visibilityScopeId: 'internal',
        body: '<script>kept as inert text</script>',
      );

      final reader = await store.createLocalUser(
        username: 'stage096-reader',
        displayName: 'Record Reader',
        password: 'S096-reader-password-2026!',
      );
      final readerRole = await store.createLocalRole(
        name: 'S096 Record Reader',
      );
      await store.assignLocalRole(
        userId: reader.userId,
        roleId: readerRole.roleId,
      );
      await store.setLocalRolePermission(
        roleId: readerRole.roleId,
        permission: 'platform.records.read',
        effect: LocalPermissionEffect.allow,
      );
      await store.setLocalRecordPolicy(
        roleId: readerRole.roleId,
        moduleId: _moduleId,
        docTypeName: 'Asset',
        operation: 'read',
        effect: 'ALLOW',
        predicate: {'op': 'true'},
      );
      await store.internalAuthenticateLocalUser(
        username: 'stage096-reader',
        password: 'S096-reader-password-2026!',
      );
      await expectLater(
        store.internalNotes.listNotes(
          target: target,
          visibilityScopeId: 'internal',
        ),
        throwsStateError,
      );
      final wrongRecord = LocalRecordCommentTarget(
        workspaceId: session.workspaceId,
        moduleId: _moduleId,
        docTypeName: 'Asset',
        recordId: 'asset-other',
        scope: _scope,
      );
      await expectLater(
        store.internalNotes.editNote(
          target: wrongRecord,
          noteId: note.noteId,
          body: 'Direct ID probe',
        ),
        throwsA(isA<ExtensionStoreException>()),
      );

      await store.authenticateLocalOwner(
        username: 'stage096-owner',
        password: 'S096-owner-password-2026!',
      );
      final scopedReader = await store.createLocalUser(
        username: 'stage096-scoped-reader',
        displayName: 'Scoped Notes Reader',
        password: 'S096-scoped-reader-password-2026!',
      );
      final scopedRole = await store.createLocalRole(
        name: 'S096 Scoped Notes Reader',
      );
      await store.assignLocalRole(
        userId: scopedReader.userId,
        roleId: scopedRole.roleId,
      );
      await store.setLocalRolePermission(
        roleId: scopedRole.roleId,
        permission: 'platform.records.read',
        effect: LocalPermissionEffect.allow,
      );
      await store.setLocalRolePermission(
        roleId: scopedRole.roleId,
        permission: 'platform.records.internal_notes.read',
        effect: LocalPermissionEffect.allow,
      );
      await store.setLocalRecordPolicy(
        roleId: scopedRole.roleId,
        moduleId: _moduleId,
        docTypeName: 'Asset',
        operation: 'read',
        effect: 'ALLOW',
        predicate: {'op': 'true'},
      );
      await store.internalAuthenticateLocalUser(
        username: 'stage096-scoped-reader',
        password: 'S096-scoped-reader-password-2026!',
      );
      expect(
        (await store.internalNotes.listNotes(
          target: target,
          visibilityScopeId: 'internal',
        )).single.body,
        '<script>kept as inert text</script>',
      );
      await expectLater(
        store.internalNotes.listNotesForExport(
          target: target,
          visibilityScopeId: 'internal',
        ),
        throwsStateError,
      );
      await expectLater(
        store.internalNotes.deleteNote(target: target, noteId: note.noteId),
        throwsA(isA<ExtensionStoreException>()),
      );
    },
  );

  // S097 production S081 notification integration source; NOT_RUN.
  test(
    'S097 internal-note mentions recheck the private audience on inbox and read',
    () async {
      final owner = store.authenticatedLocalSession!;
      final target = LocalRecordCommentTarget(
        workspaceId: owner.workspaceId,
        moduleId: _moduleId,
        docTypeName: 'Asset',
        recordId: 'asset-one',
        scope: _scope,
      );
      await store.createRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        scope: _scope,
        values: {'name': 'Second visible asset'},
        recordId: 'asset-two',
      );
      final otherTarget = LocalRecordCommentTarget(
        workspaceId: owner.workspaceId,
        moduleId: _moduleId,
        docTypeName: 'Asset',
        recordId: 'asset-two',
        scope: _scope,
      );
      final privateReader = await store.createLocalUser(
        username: 'stage097-private-reader',
        displayName: 'Private Note Reader',
        password: 'S097-private-reader-password-2026!',
      );
      final recordOnlyReader = await store.createLocalUser(
        username: 'stage097-record-only-reader',
        displayName: 'Record Only Reader',
        password: 'S097-record-only-password-2026!',
      );
      final privateRole = await store.createLocalRole(
        name: 'S097 Private Note Readers',
      );
      await store.assignLocalRole(
        userId: privateReader.userId,
        roleId: privateRole.roleId,
      );
      await store.setLocalRolePermission(
        roleId: privateRole.roleId,
        permission: 'platform.records.read',
        effect: LocalPermissionEffect.allow,
      );
      await store.setLocalRolePermission(
        roleId: privateRole.roleId,
        permission: 'platform.extensions.read',
        effect: LocalPermissionEffect.allow,
      );
      await store.setLocalRolePermission(
        roleId: privateRole.roleId,
        permission: 'platform.records.internal_notes.read',
        effect: LocalPermissionEffect.allow,
      );
      await store.setLocalRecordPolicy(
        roleId: privateRole.roleId,
        moduleId: _moduleId,
        docTypeName: 'Asset',
        operation: 'read',
        effect: 'ALLOW',
        predicate: const {'op': 'true'},
      );
      await _allowAssetNameReadForRole(
        databasePath: path,
        workspaceId: owner.workspaceId,
        roleId: privateRole.roleId,
      );
      final recordOnlyRole = await store.createLocalRole(
        name: 'S097 Record Only Readers',
      );
      await store.assignLocalRole(
        userId: recordOnlyReader.userId,
        roleId: recordOnlyRole.roleId,
      );
      await store.setLocalRolePermission(
        roleId: recordOnlyRole.roleId,
        permission: 'platform.records.read',
        effect: LocalPermissionEffect.allow,
      );
      await store.setLocalRolePermission(
        roleId: recordOnlyRole.roleId,
        permission: 'platform.extensions.read',
        effect: LocalPermissionEffect.allow,
      );
      await store.setLocalRecordPolicy(
        roleId: recordOnlyRole.roleId,
        moduleId: _moduleId,
        docTypeName: 'Asset',
        operation: 'read',
        effect: 'ALLOW',
        predicate: const {'op': 'true'},
      );
      final note = await store.internalNotes.addNote(
        target: target,
        visibilityScopeId: 'internal',
        body: 'Sensitive note @{stage097-private-reader}',
        mentionRecipientUserIds: {
          privateReader.userId,
          recordOnlyReader.userId,
        },
      );
      await expectLater(
        store.internalNotes.addNote(
          target: target,
          visibilityScopeId: 'team',
          body: 'Wrong scope must not create a private mention',
          mentionRecipientUserIds: {privateReader.userId},
        ),
        throwsStateError,
        reason: 'S096 exposes only the explicit internal audience to S097.',
      );

      final otherAuthor = await store.createLocalUser(
        username: 'stage097-other-author',
        displayName: 'Other Note Author',
        password: 'S097-other-author-password-2026!',
      );
      final authorRole = await store.createLocalRole(
        name: 'S097 Internal Note Authors',
      );
      await store.assignLocalRole(
        userId: otherAuthor.userId,
        roleId: authorRole.roleId,
      );
      for (final permission in [
        'platform.records.read',
        'platform.records.update',
        'platform.extensions.read',
        'platform.records.internal_notes.manage',
      ]) {
        await store.setLocalRolePermission(
          roleId: authorRole.roleId,
          permission: permission,
          effect: LocalPermissionEffect.allow,
        );
      }
      await store.setLocalRecordPolicy(
        roleId: authorRole.roleId,
        moduleId: _moduleId,
        docTypeName: 'Asset',
        operation: 'read',
        effect: 'ALLOW',
        predicate: const {'op': 'true'},
      );
      await store.setLocalRecordPolicy(
        roleId: authorRole.roleId,
        moduleId: _moduleId,
        docTypeName: 'Asset',
        operation: 'update',
        effect: 'ALLOW',
        predicate: const {'op': 'true'},
      );
      store.signOutLocalOwner();
      expect(
        await store.internalAuthenticateLocalUser(
          username: 'stage097-other-author',
          password: 'S097-other-author-password-2026!',
        ),
        isNotNull,
      );
      final anotherAuthorsNote = await store.internalNotes.addNote(
        target: target,
        visibilityScopeId: 'internal',
        body: 'Another authors note @{stage097-private-reader}',
        mentionRecipientUserIds: {privateReader.userId},
      );
      store.signOutLocalOwner();
      await store.authenticateLocalOwner(
        username: 'stage096-owner',
        password: 'S096-owner-password-2026!',
      );
      final unselectedNote = await store.internalNotes.addNote(
        target: target,
        visibilityScopeId: 'internal',
        body: 'This event never selected the reader',
      );

      await store.close();
      final anotherAuthorsEvent = await _readNoteCreatedEventId(
        databasePath: path,
        noteId: anotherAuthorsNote.noteId,
      );
      final unselectedEvent = await _readNoteCreatedEventId(
        databasePath: path,
        noteId: unselectedNote.noteId,
      );
      final selectedEvent = await _readNoteCreatedEventId(
        databasePath: path,
        noteId: note.noteId,
      );
      final anotherAuthorsNotificationId = await _readMentionNotificationId(
        databasePath: path,
        sourceEventId: anotherAuthorsEvent,
        recipientUserId: privateReader.userId,
      );
      final legitimateNotificationId = await _readMentionNotificationId(
        databasePath: path,
        sourceEventId: selectedEvent,
        recipientUserId: privateReader.userId,
      );
      await _insertForgedMentionNotification(
        databasePath: path,
        notificationId: 'forged-unknown-event',
        recipientUserId: privateReader.userId,
        sourceEventId: 'unknown-event-id',
        target: target,
      );
      await _insertForgedMentionNotification(
        databasePath: path,
        notificationId: 'forged-unselected-recipient',
        recipientUserId: privateReader.userId,
        sourceEventId: unselectedEvent,
        target: target,
      );
      // Keep the real selected-recipient alert, but forge only the audit actor.
      await _rewriteNoteEventActor(
        databasePath: path,
        sourceEventId: anotherAuthorsEvent,
        actorUserId: 'forged-producer-id',
      );
      await _rewriteNotificationTarget(
        databasePath: path,
        notificationId: legitimateNotificationId,
        target: otherTarget,
      );

      await open();
      expect(
        await store.internalAuthenticateLocalUser(
          username: 'stage097-private-reader',
          password: 'S097-private-reader-password-2026!',
        ),
        isNotNull,
      );
      expect(
        await store.notifications.inbox(
          owner.workspaceId,
          privateReader.userId,
        ),
        isEmpty,
        reason:
            'Unknown, actor-forged, unselected-recipient, and wrong-target events stay hidden.',
      );
      await store.close();
      await _rewriteNotificationTarget(
        databasePath: path,
        notificationId: legitimateNotificationId,
        target: target,
      );
      await open();
      expect(
        await store.internalAuthenticateLocalUser(
          username: 'stage097-private-reader',
          password: 'S097-private-reader-password-2026!',
        ),
        isNotNull,
      );
      final firstInbox = await store.notifications.inbox(
        owner.workspaceId,
        privateReader.userId,
      );
      expect(firstInbox, hasLength(1));
      expect(firstInbox.single.message, isNot(contains('Sensitive note')));
      expect(firstInbox.map((notification) => notification.notificationId), [
        legitimateNotificationId,
      ]);
      expect(
        firstInbox.map((notification) => notification.notificationId),
        isNot(contains(anotherAuthorsNotificationId)),
      );
      expect(firstInbox.single.target?.recordId, 'asset-one');
      final allowedNavigationTarget = await store.notifications
          .authorizedNavigationTarget(
            workspaceId: owner.workspaceId,
            recipientUserId: privateReader.userId,
            notificationId: legitimateNotificationId,
          );
      expect(allowedNavigationTarget?.workspaceId, target.workspaceId);
      expect(allowedNavigationTarget?.moduleId, target.moduleId);
      expect(allowedNavigationTarget?.docTypeName, target.docTypeName);
      expect(allowedNavigationTarget?.recordId, target.recordId);
      expect(
        allowedNavigationTarget?.organizationId,
        target.scope.organizationId,
      );
      expect(allowedNavigationTarget?.companyId, target.scope.companyId);
      expect(allowedNavigationTarget?.branchId, target.scope.branchId);
      expect(
        (await store.internalNotes.listNotes(
          target: target,
          visibilityScopeId: 'internal',
        )).map((entry) => entry.noteId),
        contains(note.noteId),
      );

      store.signOutLocalOwner();
      expect(
        await store.internalAuthenticateLocalUser(
          username: 'stage097-record-only-reader',
          password: 'S097-record-only-password-2026!',
        ),
        isNotNull,
      );
      expect(
        await store.notifications.inbox(
          owner.workspaceId,
          recordOnlyReader.userId,
        ),
        isEmpty,
      );
      await expectLater(
        store.internalNotes.listNotes(
          target: target,
          visibilityScopeId: 'internal',
        ),
        throwsStateError,
        reason:
            'Parent record access alone does not reveal a private note or its mention.',
      );

      await store.close();
      await open();
      expect(
        await store.internalAuthenticateLocalUser(
          username: 'stage097-private-reader',
          password: 'S097-private-reader-password-2026!',
        ),
        isNotNull,
      );
      expect(
        await store.notifications.inbox(
          owner.workspaceId,
          privateReader.userId,
        ),
        hasLength(1),
      );

      store.signOutLocalOwner();
      await store.authenticateLocalOwner(
        username: 'stage096-owner',
        password: 'S096-owner-password-2026!',
      );
      await store.internalNotes.editNote(
        target: target,
        noteId: note.noteId,
        body: 'Edited sensitive note @{stage097-private-reader}',
        mentionRecipientUserIds: {
          privateReader.userId,
          recordOnlyReader.userId,
        },
      );
      store.signOutLocalOwner();
      expect(
        await store.internalAuthenticateLocalUser(
          username: 'stage097-private-reader',
          password: 'S097-private-reader-password-2026!',
        ),
        isNotNull,
      );
      expect(
        await store.notifications.inbox(
          owner.workspaceId,
          privateReader.userId,
        ),
        hasLength(1),
      );
      store.signOutLocalOwner();
      await store.authenticateLocalOwner(
        username: 'stage096-owner',
        password: 'S096-owner-password-2026!',
      );
      // Revoke the note audience grant while preserving access to the parent record.
      await store.removeLocalRolePermission(
        roleId: privateRole.roleId,
        permission: 'platform.records.internal_notes.read',
      );
      store.signOutLocalOwner();
      expect(
        await store.internalAuthenticateLocalUser(
          username: 'stage097-private-reader',
          password: 'S097-private-reader-password-2026!',
        ),
        isNotNull,
      );
      expect(
        await store.notifications.inbox(
          owner.workspaceId,
          privateReader.userId,
        ),
        isEmpty,
      );
      expect(
        await store.notifications.authorizedNavigationTarget(
          workspaceId: owner.workspaceId,
          recipientUserId: privateReader.userId,
          notificationId: legitimateNotificationId,
        ),
        isNull,
        reason:
            'A revoked private-note audience cannot resolve a stale mention deep link.',
      );
      await expectLater(
        store.internalNotes.listNotes(
          target: target,
          visibilityScopeId: 'internal',
        ),
        throwsStateError,
      );
    },
  );

  // S097 edit-removal privacy regression source; NOT_RUN.
  test(
    'S097 removed internal-note mention loses stale notification access',
    () async {
      final owner = store.authenticatedLocalSession!;
      final reader = await store.createLocalUser(
        username: 'stage097-removal-reader',
        displayName: 'Mention Removal Reader',
        password: 'S097-removal-reader-password-2026!',
      );
      final role = await store.createLocalRole(
        name: 'S097 Mention Removal Readers',
      );
      await store.assignLocalRole(userId: reader.userId, roleId: role.roleId);
      for (final permission in [
        'platform.records.read',
        'platform.extensions.read',
        'platform.records.internal_notes.read',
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
      await _allowAssetNameReadForRole(
        databasePath: path,
        workspaceId: owner.workspaceId,
        roleId: role.roleId,
      );
      await store.createRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        scope: _scope,
        values: {'name': 'Mention removal target'},
        recordId: 'asset-two',
      );
      final secondTarget = LocalRecordCommentTarget(
        workspaceId: owner.workspaceId,
        moduleId: _moduleId,
        docTypeName: 'Asset',
        recordId: 'asset-two',
        scope: _scope,
      );
      const privateText =
          'private note text that must never become mention payload';
      final note = await store.internalNotes.addNote(
        target: secondTarget,
        visibilityScopeId: 'internal',
        body: '$privateText @{stage097-removal-reader}',
        mentionRecipientUserIds: {reader.userId},
      );
      await store.close();
      final initialHistory = await _readMentionRecipientHistory(
        databasePath: path,
        noteId: note.noteId,
      );
      expect(initialHistory, hasLength(1));
      expect(initialHistory.single.keys.toSet(), {
        'workspace_id',
        'content_kind',
        'content_id',
        'visibility_scope_id',
        'recipient_user_id',
        'associated_source_event_id',
        'associated_source_event_checked',
      });
      expect(initialHistory.single['content_id'], note.noteId);
      expect(initialHistory.single['recipient_user_id'], reader.userId);
      expect(initialHistory.single.values, isNot(contains(privateText)));
      await open();
      await store.internalAuthenticateLocalUser(
        username: 'stage097-removal-reader',
        password: 'S097-removal-reader-password-2026!',
      );
      final initialInbox = await store.notifications.inbox(
        owner.workspaceId,
        reader.userId,
      );
      expect(initialInbox, hasLength(1));
      expect(initialInbox.single.message, isNot(contains(privateText)));

      store.signOutLocalOwner();
      await store.authenticateLocalOwner(
        username: 'stage096-owner',
        password: 'S096-owner-password-2026!',
      );
      await store.internalNotes.editNote(
        target: secondTarget,
        noteId: note.noteId,
        body: 'The recipient was removed from this edit.',
        mentionRecipientUserIds: const {},
      );
      store.signOutLocalOwner();
      await store.internalAuthenticateLocalUser(
        username: 'stage097-removal-reader',
        password: 'S097-removal-reader-password-2026!',
      );
      expect(
        await store.notifications.inbox(owner.workspaceId, reader.userId),
        isEmpty,
        reason:
            'Editing away a recipient removes access to its older mention event.',
      );
      expect(
        await store.notifications.authorizedNavigationTarget(
          workspaceId: owner.workspaceId,
          recipientUserId: reader.userId,
          notificationId: initialInbox.single.notificationId,
        ),
        isNull,
        reason: 'A removed mention cannot resolve its stale record deep link.',
      );
      expect(
        await store.notifications.markRead(
          owner.workspaceId,
          reader.userId,
          initialInbox.single.notificationId,
        ),
        isFalse,
        reason:
            'A removed recipient cannot read or mutate the stale mention event.',
      );

      await store.close();
      final storedHistory = await _readMentionRecipientHistory(
        databasePath: path,
        noteId: note.noteId,
      );
      expect(storedHistory, isEmpty);
      await open();
      expect(
        await store.internalAuthenticateLocalUser(
          username: 'stage097-removal-reader',
          password: 'S097-removal-reader-password-2026!',
        ),
        isNotNull,
      );
      expect(
        await store.notifications.inbox(owner.workspaceId, reader.userId),
        isEmpty,
      );
    },
  );

  // S097 remove/re-add delivery deduplication source; NOT_RUN.
  test('S097 re-added note recipient sees only the new mention event', () async {
    final owner = store.authenticatedLocalSession!;
    final target = LocalRecordCommentTarget(
      workspaceId: owner.workspaceId,
      moduleId: _moduleId,
      docTypeName: 'Asset',
      recordId: 'asset-one',
      scope: _scope,
    );
    final reader = await store.createLocalUser(
      username: 'stage097-readd-reader',
      displayName: 'Mention Re-add Reader',
      password: 'S097-readd-reader-password-2026!',
    );
    final role = await store.createLocalRole(
      name: 'S097 Mention Re-add Readers',
    );
    await store.assignLocalRole(userId: reader.userId, roleId: role.roleId);
    for (final permission in [
      'platform.records.read',
      'platform.extensions.read',
      'platform.records.internal_notes.read',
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
    await _allowAssetNameReadForRole(
      databasePath: path,
      workspaceId: owner.workspaceId,
      roleId: role.roleId,
    );
    const privateText = 'non-public note text never belongs in a mention event';
    final note = await store.internalNotes.addNote(
      target: target,
      visibilityScopeId: 'internal',
      body: '$privateText @{stage097-readd-reader}',
      mentionRecipientUserIds: {reader.userId},
    );

    await store.close();
    final initialEventId = await _readNoteCreatedEventId(
      databasePath: path,
      noteId: note.noteId,
    );
    final initialNotificationId = await _readMentionNotificationId(
      databasePath: path,
      sourceEventId: initialEventId,
      recipientUserId: reader.userId,
    );
    final initialHistory = await _readMentionRecipientHistory(
      databasePath: path,
      noteId: note.noteId,
    );
    expect(initialHistory, hasLength(1));
    expect(initialHistory.single.keys.toSet(), {
      'workspace_id',
      'content_kind',
      'content_id',
      'visibility_scope_id',
      'recipient_user_id',
      'associated_source_event_id',
      'associated_source_event_checked',
    });
    expect(initialHistory.single.values, isNot(contains(privateText)));

    await open();
    await store.authenticateLocalOwner(
      username: 'stage096-owner',
      password: 'S096-owner-password-2026!',
    );
    await store.internalNotes.editNote(
      target: target,
      noteId: note.noteId,
      body: 'The recipient was removed.',
      mentionRecipientUserIds: const {},
    );
    await store.internalNotes.editNote(
      target: target,
      noteId: note.noteId,
      body: '$privateText @{stage097-readd-reader}',
      mentionRecipientUserIds: {reader.userId},
    );

    await store.close();
    final readdedHistory = await _readMentionRecipientHistory(
      databasePath: path,
      noteId: note.noteId,
    );
    expect(readdedHistory, hasLength(1));
    expect(readdedHistory.single['recipient_user_id'], reader.userId);
    expect(readdedHistory.single.values, isNot(contains(privateText)));
    await open();
    await store.internalAuthenticateLocalUser(
      username: 'stage097-readd-reader',
      password: 'S097-readd-reader-password-2026!',
    );
    final inbox = await store.notifications.inbox(
      owner.workspaceId,
      reader.userId,
    );
    expect(
      inbox,
      hasLength(1),
      reason:
          'Re-adding the recipient should create one current alert, not revive the old one.',
    );
    expect(inbox.single.notificationId, isNot(initialNotificationId));
    expect(inbox.single.message, isNot(contains(privateText)));
  });
}
