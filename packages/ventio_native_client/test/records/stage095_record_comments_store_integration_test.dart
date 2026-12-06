import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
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
  'ui': {'listColumns': ['name'], 'formFields': ['name'], 'detailFields': ['name']},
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

  test('store wires authorized comments and preserves history on reopen', () async {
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
    expect((await store.recordComments.history(
      target: target,
      commentId: comment.commentId,
    )).map((entry) => entry.action), ['CREATED', 'EDITED']);

    await store.close();
    await open();
    await store.authenticateLocalOwner(
      username: 'stage095-owner',
      password: 'S095-owner-password-2026!',
    );
    expect((await store.recordComments.listComments(target)).single.body,
        'Edited plain text');
    await store.recordComments.deleteComment(
      target: target,
      commentId: comment.commentId,
    );
    expect(await store.recordComments.listComments(target), isEmpty);
    expect((await store.recordComments.history(
      target: target,
      commentId: comment.commentId,
    )).map((entry) => entry.action), ['CREATED', 'EDITED', 'DELETED']);
    store.signOutLocalOwner();
    await expectLater(
      store.recordComments.listComments(target),
      throwsA(isA<ExtensionStoreException>()),
    );
  });

  test('direct comment ids fail closed for a different record context', () async {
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
  });

  test('read-only record access does not authorize comment mutations', () async {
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
    expect((await store.recordComments.listComments(target)).single.body,
        'Owner comment');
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
  });
}
