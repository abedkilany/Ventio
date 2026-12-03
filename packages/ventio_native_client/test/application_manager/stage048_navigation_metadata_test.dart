import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/applications/local_application_navigation_catalog.dart';

// S048-CAT01, CAT02, META01-03, ROUTE01-03, PERM01-03 and LIFE01-03.
// These are source assertions for the L-018 catalog contract; all remain
// NOT_RUN under D-005. The member is authenticated through the store-owned
// identity seam and no caller identity or policy substitute is supplied.
const _ownerPassword = 'S048-Navigation-Owner-Password-2026!';
const _memberPassword = 'S048-Navigation-Member-Password-2026!';
const _firstModule = 'com.example.s048_alpha';
const _secondModule = 'com.example.s048_zulu';

Map<String, dynamic> _docType(
  String moduleId,
  String name, {
  required int order,
  required String icon,
}) {
  final namespace = moduleId.replaceAll('.', '_');
  final typeKey = name.toLowerCase();
  return {
    'name': name,
    'moduleId': moduleId,
    'schemaVersion': 1,
    'kind': 'operational',
    'label': '$name label',
    'labelKey': 'extension.$namespace.$typeKey.label',
    'operations': ['read', 'create', 'update'],
    'permissions': {
      'read': 'extension.$namespace.$typeKey.read',
      'create': 'extension.$namespace.$typeKey.create',
      'update': 'extension.$namespace.$typeKey.update',
    },
    'fields': [
      {
        'name': 'title',
        'type': 'text',
        'required': true,
        'maxLength': 120,
        'label': 'Title',
        'labelKey': 'extension.$namespace.$typeKey.title',
      },
    ],
    'ui': {
      'listColumns': ['title'],
      'formFields': ['title'],
      'detailFields': ['title'],
      'pageTitle': '$name page',
      'pageTitleKey': 'extension.$namespace.$typeKey.page_title',
      'pageIcon': icon,
      'pageOrder': order,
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

void main() {
  setUpAll(sqfliteFfiInit);

  late Directory temporary;
  late LocalExtensionStore store;
  late LocalApplicationNavigationCatalog catalog;
  late String memberId;
  late String memberRoleId;

  Future<void> installFixture({
    required String moduleId,
    required String displayName,
    required String version,
    required List<Map<String, dynamic>> docTypes,
    required List<String> entryPoints,
  }) async {
    await store.createExtension(
      moduleId: moduleId,
      displayName: displayName,
      description: 'Synthetic S048 declarative navigation fixture.',
      version: version,
    );
    for (final type in docTypes) {
      await store.saveDocType(type);
    }
    final package = await store.exportLocalPackage(moduleId);
    final manifest = Map<String, dynamic>.from(package['manifest'] as Map)
      ..['entryPoints'] = entryPoints;
    final sealedPackage = _seal({...package, 'manifest': manifest});
    await store.remove(moduleId);
    await store.installLocalPackage(sealedPackage);
    await store.activate(moduleId);
  }

  Future<void> authenticateMember() => store.internalAuthenticateLocalUser(
    username: 'Local.S048.Navigation.Member',
    password: _memberPassword,
  );

  setUp(() async {
    temporary = await Directory.systemTemp.createTemp('ventio_s048_nav_');
    store = await LocalExtensionStore.open(
      factory: databaseFactoryFfiNoIsolate,
      path: '${temporary.path}${Platform.pathSeparator}workspace.sqlite3',
    );
    await store.createLocalWorkspace(
      workspaceName: 'S048 navigation workspace',
      ownerDisplayName: 'Workspace Owner',
      username: 'workspace-owner',
      password: _ownerPassword,
    );
    final member = await store.createLocalUser(
      username: 'Local.S048.Navigation.Member',
      displayName: 'Navigation Member',
      password: _memberPassword,
    );
    memberId = member.userId;
    final role = await store.createLocalRole(name: 'S048 Navigation Reader');
    memberRoleId = role.roleId;
    await store.assignLocalRole(userId: memberId, roleId: memberRoleId);
    await store.setLocalRolePermission(
      roleId: memberRoleId,
      permission: 'platform.extensions.read',
      effect: LocalPermissionEffect.allow,
    );
    await store.setLocalRolePermission(
      roleId: memberRoleId,
      permission: 'platform.records.read',
      effect: LocalPermissionEffect.allow,
    );
    await installFixture(
      moduleId: _secondModule,
      displayName: 'Beta Application',
      version: '1.0.0',
      docTypes: [_docType(_secondModule, 'MainPage', order: 0, icon: 'folder')],
      entryPoints: const ['MainPage'],
    );
    await installFixture(
      moduleId: _firstModule,
      displayName: 'Alpha Application',
      version: '1.0.0',
      docTypes: [
        _docType(_firstModule, 'ZuluPage', order: 10, icon: 'grid'),
        _docType(_firstModule, 'AlphaPage', order: 10, icon: 'business'),
        _docType(_firstModule, 'PrivatePage', order: 1, icon: 'article'),
      ],
      entryPoints: const ['ZuluPage', 'AlphaPage'],
    );
    catalog = LocalApplicationNavigationCatalog(store);
  });

  tearDown(() async {
    store.signOutLocalOwner();
    await store.close();
    await temporary.delete(recursive: true);
  });

  test(
    'catalog uses only manifest roots and deterministic metadata ordering',
    () async {
      final entries = await catalog.loadEntries();

      expect(
        entries.map((entry) => '${entry.moduleId}::${entry.docTypeName}'),
        [
          '$_firstModule::AlphaPage',
          '$_firstModule::ZuluPage',
          '$_secondModule::MainPage',
        ],
      );
      expect(entries.map((entry) => entry.routeId), [
        '$_firstModule::AlphaPage',
        '$_firstModule::ZuluPage',
        '$_secondModule::MainPage',
      ]);
      expect(entries.map((entry) => entry.pageTitle), [
        'AlphaPage page',
        'ZuluPage page',
        'MainPage page',
      ]);
      expect(entries.map((entry) => entry.pageOrder), [10, 10, 0]);
      expect(entries.map((entry) => entry.pageIcon), [
        'business',
        'grid',
        'folder',
      ]);
      expect(
        entries.any((entry) => entry.docTypeName == 'PrivatePage'),
        isFalse,
        reason: 'owned DocTypes outside entryPoints are not navigable roots',
      );
      expect(
        await catalog.resolveTarget('$_firstModule::PrivatePage'),
        isNull,
        reason: 'direct target lookup must revalidate manifest membership',
      );
      expect(
        entries.map((entry) => entry.routeId).toSet().length,
        entries.length,
      );
    },
  );

  test('route identity is stable across package versions', () async {
    final before = await catalog.resolveTarget('$_firstModule::AlphaPage');
    expect(before, isNotNull);
    expect(before!.moduleVersion, '1.0.2');

    final update = await store.exportLocalPackage(_firstModule);
    final manifest = Map<String, dynamic>.from(update['manifest'] as Map)
      ..['version'] = '2.0.0';
    await store.disable(_firstModule);
    await store.installLocalPackage(_seal({...update, 'manifest': manifest}));
    final after = await catalog.resolveTarget('$_firstModule::AlphaPage');

    expect(after, isNotNull);
    expect(after!.moduleVersion, '2.0.0');
    expect(after.routeId, before.routeId);
    expect(after.routeId, '$_firstModule::AlphaPage');
  });

  test(
    'serialized unknown icon metadata is rejected at package parsing',
    () async {
      final source = await store.exportLocalPackage(_firstModule);
      final malformed = jsonDecode(jsonEncode(source)) as Map<String, dynamic>;
      final types = (malformed['docTypes'] as List)
          .cast<Map<String, dynamic>>();
      final alpha = types.singleWhere((type) => type['name'] == 'AlphaPage');
      (alpha['ui'] as Map<String, dynamic>)['pageIcon'] = 'custom://arbitrary';

      expect(
        () => store.parseLocalPackage(_seal(malformed)),
        throwsA(
          isA<ContractError>().having(
            (error) => error.code,
            'code',
            'INVALID_DOCTYPE',
          ),
        ),
      );
    },
  );

  test(
    'member catalog and direct target require both existing read grants',
    () async {
      await authenticateMember();
      expect(await catalog.loadEntries(), hasLength(3));
      expect(
        await catalog.resolveTarget('$_firstModule::AlphaPage'),
        isNotNull,
      );

      store.signOutLocalOwner();
      final permissionAdmin = await LocalExtensionStore.open(
        factory: databaseFactoryFfiNoIsolate,
        path: '${temporary.path}${Platform.pathSeparator}workspace.sqlite3',
        singleInstance: false,
      );
      try {
        await permissionAdmin.internalAuthenticateLocalUser(
          username: 'workspace-owner',
          password: _ownerPassword,
        );
        await permissionAdmin.setLocalRolePermission(
          roleId: memberRoleId,
          permission: 'platform.records.read',
          effect: LocalPermissionEffect.deny,
        );
        await authenticateMember();
        await expectLater(catalog.loadEntries(), throwsA(anything));
        await expectLater(
          catalog.resolveTarget('$_firstModule::AlphaPage'),
          throwsA(anything),
        );
      } finally {
        permissionAdmin.signOutLocalOwner();
        await permissionAdmin.close();
      }

      final extensionAdmin = await LocalExtensionStore.open(
        factory: databaseFactoryFfiNoIsolate,
        path: '${temporary.path}${Platform.pathSeparator}workspace.sqlite3',
        singleInstance: false,
      );
      try {
        await extensionAdmin.internalAuthenticateLocalUser(
          username: 'workspace-owner',
          password: _ownerPassword,
        );
        await extensionAdmin.setLocalRolePermission(
          roleId: memberRoleId,
          permission: 'platform.records.read',
          effect: LocalPermissionEffect.allow,
        );
        await extensionAdmin.setLocalRolePermission(
          roleId: memberRoleId,
          permission: 'platform.extensions.read',
          effect: LocalPermissionEffect.deny,
        );
        await authenticateMember();
        await expectLater(catalog.loadEntries(), throwsA(anything));
        await expectLater(
          catalog.resolveTarget('$_firstModule::AlphaPage'),
          throwsA(anything),
        );
      } finally {
        extensionAdmin.signOutLocalOwner();
        await extensionAdmin.close();
      }
    },
  );

  test(
    'disabled and uninstalled applications invalidate old route IDs',
    () async {
      final routeId = '$_firstModule::AlphaPage';
      expect(await catalog.resolveTarget(routeId), isNotNull);

      await store.disable(_firstModule);
      expect(await catalog.resolveTarget(routeId), isNull);
      expect(
        (await catalog.loadEntries()).any(
          (entry) => entry.moduleId == _firstModule,
        ),
        isFalse,
      );

      await store.activate(_firstModule);
      expect(await catalog.resolveTarget(routeId), isNotNull);
      await store.uninstall(_firstModule);
      expect(await catalog.resolveTarget(routeId), isNull);
      expect(
        (await catalog.loadEntries()).any(
          (entry) => entry.moduleId == _firstModule,
        ),
        isFalse,
      );
    },
  );
}
