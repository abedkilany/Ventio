import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_builder/doctype_builder_page.dart'
    show DynamicDocTypePage;
import 'package:ventio_native_client/src/application_builder/extension_details_page.dart';
import 'package:ventio_native_client/src/application_builder/extension_studio_page.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/database/local_command_queue.dart';

// S048-LIFE04-06 source assertions remain NOT_RUN under D-005. The fixture
// uses the real owner/member identity path and never exposes a public member
// route or injects an authorization principal.
const _moduleId = 'com.example.s048_revocation_application';
const _docTypeName = 'ProtectedDashboard';
const _ownerPassword = 'S048-Revocation-Owner-2026!';
const _memberPassword = 'S048-Revocation-Member-2026!';
const _sentinel = 'S048-REVOCATION-PROTECTED-SENTINEL';
const _scope = RecordScope(
  organizationId: 's048-revocation-org',
  companyId: 's048-revocation-company',
  branchId: 's048-revocation-branch',
);

Map<String, dynamic> _docType() => {
  'name': _docTypeName,
  'moduleId': _moduleId,
  'schemaVersion': 1,
  'kind': 'operational',
  'label': 'Protected Dashboard',
  'labelKey': 'extension.com_example_s048_revocation_application.protected_dashboard.label',
  'operations': ['read', 'create', 'update'],
  'permissions': {
    'read': 'extension.com_example_s048_revocation_application.protected_dashboard.read',
    'create': 'extension.com_example_s048_revocation_application.protected_dashboard.create',
    'update': 'extension.com_example_s048_revocation_application.protected_dashboard.update',
  },
  'fields': [
    {
      'name': 'title',
      'type': 'text',
      'required': true,
      'maxLength': 120,
      'label': 'Title',
      'labelKey': 'extension.com_example_s048_revocation_application.protected_dashboard.title',
    },
  ],
  'ui': {
    'listColumns': ['title'],
    'formFields': ['title'],
    'detailFields': ['title'],
    'pageTitle': 'Member Protected Dashboard',
    'pageTitleKey': 'extension.com_example_s048_revocation_application.protected_dashboard.page_title',
    'pageIcon': 'grid',
    'pageOrder': 0,
  },
};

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
  late String databasePath;
  late LocalExtensionStore store;
  late LocalCommandQueue queue;
  late String memberRoleId;

  Widget productionStudioApp() => MaterialApp(
    home: ExtensionStudioPage(
      store: store,
      queue: queue,
      standaloneMode: true,
      scope: _scope,
    ),
  );

  Future<void> authenticateMember(LocalExtensionStore target) async {
    await target.internalAuthenticateLocalUser(
      username: 'Local.S048.Revocation.Member',
      password: _memberPassword,
    );
  }

  Future<void> openProtectedPage(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('workspace-open-navigation')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(
        const ValueKey(
          'workspace-group-local-application:$_moduleId',
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(
        const ValueKey(
          'workspace-nav-local-application-page:$_moduleId::$_docTypeName',
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  setUp(() async {
    temporary = await Directory.systemTemp.createTemp(
      'ventio_s048_navigation_revocation_',
    );
    databasePath =
        '${temporary.path}${Platform.pathSeparator}workspace.sqlite3';
    store = await LocalExtensionStore.open(
      factory: databaseFactoryFfiNoIsolate,
      path: databasePath,
    );
    queue = await LocalCommandQueue.open(
      factory: databaseFactoryFfiNoIsolate,
      path: '${temporary.path}${Platform.pathSeparator}commands.sqlite3',
    );
    await store.createLocalWorkspace(
      workspaceName: 'S048 navigation revocation workspace',
      ownerDisplayName: 'Workspace Owner',
      username: 'workspace-owner',
      password: _ownerPassword,
    );

    final member = await store.createLocalUser(
      username: 'Local.S048.Revocation.Member',
      displayName: 'Revocation Test Member',
      password: _memberPassword,
    );
    final role = await store.createLocalRole(name: 'S048 Revocation Reader');
    memberRoleId = role.roleId;
    await store.assignLocalRole(userId: member.userId, roleId: memberRoleId);
    for (final permission in [
      'platform.extensions.read',
      'platform.records.read',
      'extension.com_example_s048_revocation_application.protected_dashboard.read',
    ]) {
      await store.setLocalRolePermission(
        roleId: memberRoleId,
        permission: permission,
        effect: LocalPermissionEffect.allow,
      );
    }

    await store.createExtension(
      moduleId: _moduleId,
      displayName: 'S048 Revocation Application',
      description: 'Synthetic app for nested route revocation lifecycle.',
    );
    await store.saveDocType(_docType());
    final exported = await store.exportLocalPackage(_moduleId);
    final manifest = Map<String, dynamic>.from(
      exported['manifest'] as Map,
    )..['entryPoints'] = const [_docTypeName];
    await store.remove(_moduleId);
    await store.installLocalPackage(_seal({...exported, 'manifest': manifest}));
    await store.activate(_moduleId);
    await store.createRecord(
      moduleId: _moduleId,
      docTypeName: _docTypeName,
      scope: _scope,
      values: const {'title': _sentinel},
      recordId: 's048-revocation-sentinel-record',
    );
    await authenticateMember(store);
  });

  tearDown(() async {
    store.signOutLocalOwner();
    await queue.close();
    await store.close();
    await temporary.delete(recursive: true);
  });

  testWidgets(
    'production member route clears nested protected state after grant revocation and resume',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 1500);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(productionStudioApp());
      await tester.pumpAndSettle();
      await openProtectedPage(tester);

      expect(find.byType(ExtensionDetailsPage), findsOneWidget);
      expect(find.byType(DynamicDocTypePage), findsOneWidget);
      expect(find.text('Member Protected Dashboard'), findsWidgets);
      expect(find.text(_sentinel), findsWidgets);

      final ownerStore = await LocalExtensionStore.open(
        factory: databaseFactoryFfiNoIsolate,
        path: databasePath,
      );
      try {
        await ownerStore.internalAuthenticateLocalUser(
          username: 'workspace-owner',
          password: _ownerPassword,
        );
        await ownerStore.setLocalRolePermission(
          roleId: memberRoleId,
          permission: 'platform.records.read',
          effect: LocalPermissionEffect.deny,
        );
        await authenticateMember(store);
      } finally {
        ownerStore.signOutLocalOwner();
        await ownerStore.close();
      }

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();

      expect(find.byType(ExtensionDetailsPage), findsNothing);
      expect(find.byType(DynamicDocTypePage), findsNothing);
      expect(find.text('Member Protected Dashboard'), findsNothing);
      expect(find.text(_sentinel), findsNothing);
      expect(find.text('Your workspace'), findsOneWidget);
      expect(
        find.byKey(
          const ValueKey(
            'workspace-nav-local-application-page:$_moduleId::$_docTypeName',
          ),
        ),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    },
  );
}
