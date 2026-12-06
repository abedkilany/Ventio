import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';

const _moduleId = 'com.example.stage096_notes';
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

  test('internal notes require live audience access beyond parent record access', () async {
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
    final readerRole = await store.createLocalRole(name: 'S096 Record Reader');
    await store.assignLocalRole(userId: reader.userId, roleId: readerRole.roleId);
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
    final scopedRole = await store.createLocalRole(name: 'S096 Scoped Notes Reader');
    await store.assignLocalRole(userId: scopedReader.userId, roleId: scopedRole.roleId);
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
  });
}
