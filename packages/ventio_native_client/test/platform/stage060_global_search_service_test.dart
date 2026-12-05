import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/platform/applications/local_application_service.dart';
import 'package:ventio_native_client/src/platform/applications/local_global_search_service.dart';

const _ownerPassword = 'S060-Global-Search-Owner-Password-2026!';
const _memberPassword = 'S060-Global-Search-Member-Password-2026!';
const _scope = RecordScope(
  organizationId: 's060-search-org',
  companyId: 's060-search-company',
  branchId: 's060-search-branch',
);

Map<String, dynamic> _docType(String moduleId) {
  final namespace = moduleId.replaceAll('.', '_');
  return {
    'name': 'Item',
    'moduleId': moduleId,
    'schemaVersion': 1,
    'kind': 'operational',
    'label': 'Item',
    'labelKey': 'extension.$namespace.item.label',
    'operations': ['read', 'create', 'update', 'delete'],
    'permissions': {
      'read': 'extension.$namespace.item.read',
      'create': 'extension.$namespace.item.create',
      'update': 'extension.$namespace.item.update',
      'delete': 'extension.$namespace.item.delete',
    },
    'fields': [
      {
        'name': 'title',
        'type': 'text',
        'required': true,
        'maxLength': 120,
        'label': 'Title',
        'labelKey': 'extension.$namespace.item.title',
      },
      {
        'name': 'secret',
        'type': 'text',
        'required': false,
        'maxLength': 120,
        'label': 'Secret',
        'labelKey': 'extension.$namespace.item.secret',
      },
    ],
    'ui': {
      'listColumns': ['title'],
      'formFields': ['title', 'secret'],
      'detailFields': ['title', 'secret'],
      'pageTitle': 'Items',
      'pageTitleKey': 'extension.$namespace.item.page_title',
      'pageIcon': 'list',
      'pageOrder': 0,
    },
  };
}

Map<String, dynamic> _seal(Map<String, dynamic> package) {
  final payload = Map<String, dynamic>.from(package)..remove('packageSha256');
  return {
    ...payload,
    'packageSha256': sha256
        .convert(utf8.encode(canonicalJson(payload)))
        .toString(),
  };
}

Future<void> _installApplication(
  LocalExtensionStore store, {
  required String moduleId,
  required String displayName,
}) async {
  await store.createExtension(
    moduleId: moduleId,
    displayName: displayName,
    description: 'Synthetic S060 global search test application.',
  );
  await store.saveDocType(_docType(moduleId));
  final exported = await store.exportLocalPackage(moduleId);
  final manifest = Map<String, dynamic>.from(exported['manifest'] as Map)
    ..['entryPoints'] = const ['Item'];
  await store.remove(moduleId);
  await store.installLocalPackage(_seal({...exported, 'manifest': manifest}));
  await store.activate(moduleId);
}

void main() {
  setUpAll(sqfliteFfiInit);

  late Directory temporary;
  late String databasePath;
  late LocalExtensionStore store;

  Future<void> openStore() async {
    store = await LocalExtensionStore.open(
      factory: databaseFactoryFfiNoIsolate,
      path: databasePath,
      enforceLocalIdentity: true,
      singleInstance: false,
    );
  }

  setUp(() async {
    temporary = await Directory.systemTemp.createTemp('ventio_s060_search_');
    databasePath = '${temporary.path}${Platform.pathSeparator}workspace.sqlite3';
    await openStore();
    await store.createLocalWorkspace(
      workspaceName: 'S060 global search workspace',
      ownerDisplayName: 'Workspace Owner',
      username: 'workspace-owner',
      password: _ownerPassword,
    );
  });

  tearDown(() async {
    store.signOutLocalOwner();
    await store.close();
    await temporary.delete(recursive: true);
  });

  test(
    'S060-CROSS01 searches multiple installed apps and returns stable typed identities',
    () async {
      const alpha = 'com.example.s060_alpha_search';
      const beta = 'com.example.s060_beta_search';
      await _installApplication(
        store,
        moduleId: beta,
        displayName: 'Beta Search App',
      );
      await _installApplication(
        store,
        moduleId: alpha,
        displayName: 'Alpha Search App',
      );
      await store.createRecord(
        moduleId: beta,
        docTypeName: 'Item',
        recordId: 'beta-needle',
        scope: _scope,
        values: {'title': 'Needle in beta', 'secret': 'private beta'},
      );
      await store.createRecord(
        moduleId: alpha,
        docTypeName: 'Item',
        recordId: 'alpha-needle',
        scope: _scope,
        values: {'title': 'Needle in alpha', 'secret': 'private alpha'},
      );

      final response = await LocalGlobalSearchService(
        store: store,
        applications: LocalApplicationService(store),
        scope: _scope,
      ).search('needle');

      expect(response.isTruncated, isFalse);
      expect(
        response.results.map(
          (result) => (result.moduleId, result.docTypeName, result.recordId),
        ),
        [
          (alpha, 'Item', 'alpha-needle'),
          (beta, 'Item', 'beta-needle'),
        ],
      );
      expect(response.results.first.routeId, '$alpha::Item');
      expect(response.results.first.recordLabel, 'Needle in alpha');
      expect(response.results.toString(), isNot(contains('private')));
    },
  );

  test(
    'S060-UPDATE01 current requests reflect edit and delete without a stored index',
    () async {
      const moduleId = 'com.example.s060_updates_search';
      await _installApplication(
        store,
        moduleId: moduleId,
        displayName: 'Update Search App',
      );
      final record = await store.createRecord(
        moduleId: moduleId,
        docTypeName: 'Item',
        recordId: 'update-needle',
        scope: _scope,
        values: {'title': 'Needle before edit', 'secret': 'not indexed'},
      );
      final search = () => LocalGlobalSearchService(
        store: store,
        applications: LocalApplicationService(store),
        scope: _scope,
      ).search('needle');
      expect((await search()).results, hasLength(1));

      final changed = await store.updateRecord(
        moduleId: moduleId,
        docTypeName: 'Item',
        recordId: record.recordId,
        scope: _scope,
        expectedRevision: record.revision,
        values: {'title': 'Changed after edit'},
      );
      expect((await search()).results, isEmpty);

      await store.updateRecord(
        moduleId: moduleId,
        docTypeName: 'Item',
        recordId: changed.recordId,
        scope: _scope,
        expectedRevision: changed.revision,
        values: {'title': 'Needle before delete'},
      );
      final beforeDelete = await store.getRecord(
        moduleId: moduleId,
        docTypeName: 'Item',
        recordId: record.recordId,
        scope: _scope,
      );
      await store.deleteLocalRecord(
        moduleId: moduleId,
        docTypeName: 'Item',
        recordId: record.recordId,
        scope: _scope,
        expectedRevision: beforeDelete!.revision,
      );
      expect((await search()).results, isEmpty);

      store.signOutLocalOwner();
      await store.close();
      await openStore();
      await store.authenticateLocalOwner(
        username: 'workspace-owner',
        password: _ownerPassword,
      );
      expect(
        (await LocalGlobalSearchService(
          store: store,
          applications: LocalApplicationService(store),
          scope: _scope,
        ).search('needle')).results,
        isEmpty,
      );
    },
  );

  test(
    'S060-SEC01 field-denied values cannot produce a global search match',
    () async {
      const moduleId = 'com.example.s060_hidden_search';
      await _installApplication(
        store,
        moduleId: moduleId,
        displayName: 'Hidden Search App',
      );
      await store.createRecord(
        moduleId: moduleId,
        docTypeName: 'Item',
        recordId: 'hidden-field-record',
        scope: _scope,
        values: {
          'title': 'Ordinary readable label',
          'secret': 'S060-PRIVATE-NEVER-INDEX',
        },
      );

      final member = await store.createLocalUser(
        username: 's060-search-member',
        displayName: 'S060 Search Member',
        password: _memberPassword,
      );
      final role = await store.createLocalRole(name: 'S060 Search Reader');
      await store.assignLocalRole(userId: member.userId, roleId: role.roleId);
      for (final permission in [
        'platform.extensions.read',
        'platform.records.read',
      ]) {
        await store.setLocalRolePermission(
          roleId: role.roleId,
          permission: permission,
          effect: LocalPermissionEffect.allow,
        );
      }
      store.signOutLocalOwner();
      await store.internalAuthenticateLocalUser(
        username: 's060-search-member',
        password: _memberPassword,
      );

      final service = LocalGlobalSearchService(
        store: store,
        applications: LocalApplicationService(store),
        scope: _scope,
      );
      expect(
        (await service.search('S060-PRIVATE-NEVER-INDEX')).results,
        isEmpty,
      );
      expect((await service.search('Ordinary readable label')).results,
          isEmpty);
    },
  );

  test(
    'S060-ROLE01 current role without records-read permission cannot search pages',
    () async {
      const moduleId = 'com.example.s060_role_search';
      await _installApplication(
        store,
        moduleId: moduleId,
        displayName: 'Role Search App',
      );
      final member = await store.createLocalUser(
        username: 's060-no-record-read',
        displayName: 'S060 No Record Read',
        password: _memberPassword,
      );
      final role = await store.createLocalRole(name: 'S060 Extension Reader');
      await store.assignLocalRole(userId: member.userId, roleId: role.roleId);
      await store.setLocalRolePermission(
        roleId: role.roleId,
        permission: 'platform.extensions.read',
        effect: LocalPermissionEffect.allow,
      );
      final service = LocalGlobalSearchService(
        store: store,
        scope: _scope,
      );
      store.signOutLocalOwner();
      await store.internalAuthenticateLocalUser(
        username: 's060-no-record-read',
        password: _memberPassword,
      );

      await expectLater(
        service.search('needle'),
        throwsA(isA<ExtensionStoreException>()),
      );

      store.signOutLocalOwner();
      await store.authenticateLocalOwner(
        username: 'workspace-owner',
        password: _ownerPassword,
      );
      await store.setLocalRolePermission(
        roleId: role.roleId,
        permission: 'platform.records.read',
        effect: LocalPermissionEffect.allow,
      );
      store.signOutLocalOwner();
      await store.internalAuthenticateLocalUser(
        username: 's060-no-record-read',
        password: _memberPassword,
      );
      expect((await service.search('needle')).results, isEmpty);

      store.signOutLocalOwner();
      await store.authenticateLocalOwner(
        username: 'workspace-owner',
        password: _ownerPassword,
      );
      await store.removeLocalRolePermission(
        roleId: role.roleId,
        permission: 'platform.records.read',
      );
      store.signOutLocalOwner();
      await store.internalAuthenticateLocalUser(
        username: 's060-no-record-read',
        password: _memberPassword,
      );
      await expectLater(
        service.search('needle'),
        throwsA(isA<ExtensionStoreException>()),
      );
    },
  );

  test(
    'S060-BOUND01 query length and aggregate result count are bounded',
    () async {
      const moduleId = 'com.example.s060_bounds_search';
      await _installApplication(
        store,
        moduleId: moduleId,
        displayName: 'Bounded Search App',
      );
      for (var index = 0; index < 55; index++) {
        await store.createRecord(
          moduleId: moduleId,
          docTypeName: 'Item',
          recordId: 'bound-${index.toString().padLeft(3, '0')}',
          scope: _scope,
          values: {'title': 'Common result $index', 'secret': 'hidden'},
        );
      }
      final service = LocalGlobalSearchService(
        store: store,
        applications: LocalApplicationService(store),
        scope: _scope,
      );

      final response = await service.search('common');
      expect(response.results, hasLength(LocalGlobalSearchService.maxResults));
      expect(response.isTruncated, isTrue);
      await expectLater(
        service.search(
          List<String>.filled(
            LocalGlobalSearchService.maxQueryCharacters + 1,
            'x',
          ).join(),
        ),
        throwsArgumentError,
      );
      await expectLater(service.search('bad\u0000query'), throwsArgumentError);
    },
  );
}
