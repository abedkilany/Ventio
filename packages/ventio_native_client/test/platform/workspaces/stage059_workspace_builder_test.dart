// S059 workspace builder and persistence assertions. Source-only; NOT_RUN.
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/applications/local_application_navigation_catalog.dart';
import 'package:ventio_native_client/src/database/workspace_store.dart';
import 'package:ventio_native_client/src/platform/applications/local_application_service.dart';
import 'package:ventio_native_client/src/platform/workspaces/local_workspace_preferences.dart';

const _moduleId = 'com.example.s059_workspace';
const _owner = 's059-workspace-owner';
const _ownerPassword = 'S059-Workspace-Owner-Password-2026!';
const _member = 's059-workspace-member';
const _memberPassword = 'S059-Workspace-Member-Password-2026!';
const _scope = RecordScope(
  organizationId: 's059-org',
  companyId: 's059-company',
  branchId: 's059-branch',
);

Map<String, dynamic> _docType() => {
  'name': 'HomePage',
  'moduleId': _moduleId,
  'schemaVersion': 1,
  'kind': 'operational',
  'label': 'Home page',
  'labelKey': 'extension.com_example_s059_workspace.home_page.label',
  'operations': ['read', 'create'],
  'permissions': {
    'read': 'extension.com_example_s059_workspace.home_page.read',
    'create': 'extension.com_example_s059_workspace.home_page.create',
  },
  'fields': [
    {
      'name': 'title',
      'type': 'text',
      'required': true,
      'maxLength': 80,
      'label': 'Title',
      'labelKey': 'extension.com_example_s059_workspace.home_page.title',
    },
  ],
  'ui': {
    'listColumns': ['title'],
    'formFields': ['title'],
    'detailFields': ['title'],
    'pageTitle': 'Home page',
    'pageTitleKey': 'extension.com_example_s059_workspace.home_page.title',
    'pageOrder': 0,
    'pageIcon': 'list',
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

  testWidgets(
    'S059-WORKSPACE01 creates and edits a workspace and reorders shortcuts',
    (tester) async {
      const first = LocalApplicationNavigationTarget(
        moduleId: 'com.example.s059_alpha',
        moduleVersion: '1.0.0',
        moduleName: 'Alpha',
        docTypeName: 'FirstPage',
        pageTitle: 'First page',
        pageTitleKey: 'alpha.first',
        pageOrder: 0,
        pageIcon: 'home',
      );
      const second = LocalApplicationNavigationTarget(
        moduleId: 'com.example.s059_beta',
        moduleVersion: '1.0.0',
        moduleName: 'Beta',
        docTypeName: 'SecondPage',
        pageTitle: 'Second page',
        pageTitleKey: 'beta.second',
        pageOrder: 0,
        pageIcon: 'apps',
      );
      LocalWorkspacePreferences? saved;
      tester.view.physicalSize = const Size(1280, 1700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: LocalWorkspaceBuilderPage(
              initial: LocalWorkspacePreferences(
                title: 'My workspace',
                shortcutRouteIds: [first.routeId, second.routeId],
                savedViews: const [],
                dashboardRouteIds: const [],
              ),
              targets: const [first, second],
              onSave: (preferences) async {
                saved = preferences;
                return preferences;
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('s059-shortcut-down-0')));
      await tester.enterText(
        find.byKey(const ValueKey('s059-workspace-title')),
        'Operations desk',
      );
      await tester.tap(find.byKey(const ValueKey('s059-saved-view-add')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('s059-saved-view-title')),
        'Needs review',
      );
      await tester.enterText(
        find.byKey(const ValueKey('s059-saved-view-search')),
        'review',
      );
      await tester.tap(find.byKey(const ValueKey('s059-saved-view-route')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Second page').last);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('s059-saved-view-create')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('s059-workspace-save')));
      await tester.pumpAndSettle();
      expect(saved?.title, 'Operations desk');
      expect(saved?.shortcutRouteIds, [second.routeId, first.routeId]);
      expect(saved?.savedViews.single.title, 'Needs review');
      expect(saved?.savedViews.single.search, 'review');
      expect(saved?.savedViews.single.routeId, second.routeId);
    },
  );

  testWidgets(
    'S059-WORKSPACE02 preferences stay separate for two users and survive reopen',
    (tester) async {
      final directory = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('s059-workspace-'),
      ))!;
      final extensionPath = '${directory.path}/extensions.sqlite3';
      final workspacePath = '${directory.path}/workspace.sqlite3';
      LocalExtensionStore? localStore;
      WorkspaceStore? workspaceStore;
      addTearDown(() async {
        await tester.runAsync(() async {
          await workspaceStore?.close();
          await localStore?.close();
          await directory.delete(recursive: true);
        });
      });
      await tester.runAsync(() async {
        localStore = await LocalExtensionStore.open(
          factory: databaseFactoryFfiNoIsolate,
          path: extensionPath,
        );
        final session = await localStore!.createLocalWorkspace(
          workspaceName: 'S059 workspace',
          ownerDisplayName: 'Workspace owner',
          username: _owner,
          password: _ownerPassword,
        );
        await localStore!.createExtension(
          moduleId: _moduleId,
          displayName: 'Workspace app',
          description: 'Synthetic S059 app entry point.',
        );
        await localStore!.saveDocType(_docType());
        final package = await localStore!.exportLocalPackage(_moduleId);
        final manifest = Map<String, dynamic>.from(package['manifest'] as Map)
          ..['entryPoints'] = const ['HomePage'];
        await localStore!.remove(_moduleId);
        await localStore!.installLocalPackage(
          _seal({...package, 'manifest': manifest}),
        );
        await localStore!.activate(_moduleId);
        final targets = await LocalApplicationNavigationCatalog(
          localStore!,
        ).loadEntries();
        expect(targets.map((target) => target.routeId), [
          '$_moduleId::HomePage',
        ]);
        final role = await localStore!.createLocalRole(
          name: 'S059 workspace reader',
        );
        final member = await localStore!.createLocalUser(
          username: _member,
          displayName: 'Workspace member',
          password: _memberPassword,
        );
        await localStore!.assignLocalRole(
          userId: member.userId,
          roleId: role.roleId,
        );
        for (final permission in const [
          'platform.extensions.read',
          'platform.records.read',
        ]) {
          await localStore!.setLocalRolePermission(
            roleId: role.roleId,
            permission: permission,
            effect: LocalPermissionEffect.allow,
          );
        }
        workspaceStore = await WorkspaceStore.openLocal(
          factory: databaseFactoryFfiNoIsolate,
          path: workspacePath,
          workspaceId: session.workspaceId,
          userId: session.userId,
        );
        final ownerPreferences = LocalWorkspacePreferencesService(
          localStore: localStore!,
          workspaceStore: workspaceStore!,
        );
        await ownerPreferences.save(
          preferences: LocalWorkspacePreferences(
            title: 'Owner desk',
            shortcutRouteIds: [targets.single.routeId],
            savedViews: const [],
            dashboardRouteIds: [targets.single.routeId],
          ),
          targets: targets,
        );
        await workspaceStore!.close();
        workspaceStore = null;
        localStore!.signOutLocalOwner();
        await localStore!.internalAuthenticateLocalUser(
          username: _member,
          password: _memberPassword,
        );
        final memberSession = localStore!.authenticatedLocalSession!;
        workspaceStore = await WorkspaceStore.openLocal(
          factory: databaseFactoryFfiNoIsolate,
          path: workspacePath,
          workspaceId: memberSession.workspaceId,
          userId: memberSession.userId,
        );
        final memberPreferences = LocalWorkspacePreferencesService(
          localStore: localStore!,
          workspaceStore: workspaceStore!,
        );
        final memberDefault = await memberPreferences.read(targets: targets);
        expect(memberDefault.title, 'My workspace');
        await memberPreferences.save(
          preferences: LocalWorkspacePreferences(
            title: 'Member desk',
            shortcutRouteIds: const [],
            savedViews: const [],
            dashboardRouteIds: const [],
          ),
          targets: targets,
        );
        await workspaceStore!.close();
        workspaceStore = null;
        workspaceStore = await WorkspaceStore.openLocal(
          factory: databaseFactoryFfiNoIsolate,
          path: workspacePath,
          workspaceId: memberSession.workspaceId,
          userId: memberSession.userId,
        );
        final memberAfterReopen = await LocalWorkspacePreferencesService(
          localStore: localStore!,
          workspaceStore: workspaceStore!,
        ).read(targets: targets);
        expect(memberAfterReopen.title, 'Member desk');
        await workspaceStore!.close();
        workspaceStore = null;
        localStore!.signOutLocalOwner();
        await localStore!.authenticateLocalOwner(
          username: _owner,
          password: _ownerPassword,
        );
        workspaceStore = await WorkspaceStore.openLocal(
          factory: databaseFactoryFfiNoIsolate,
          path: workspacePath,
          workspaceId: session.workspaceId,
          userId: session.userId,
        );
        final ownerAfterReopen = await LocalWorkspacePreferencesService(
          localStore: localStore!,
          workspaceStore: workspaceStore!,
        ).read(targets: targets);
        expect(ownerAfterReopen.title, 'Owner desk');
        expect(ownerAfterReopen.dashboardRouteIds, [targets.single.routeId]);
      });
    },
  );

  testWidgets(
    'S059-VIEW01 applies saved search state to the current authorized page',
    (tester) async {
      final directory = (await tester.runAsync(
        () => Directory.systemTemp.createTemp('s059-view-'),
      ))!;
      LocalExtensionStore? store;
      LocalApplicationService? applications;
      addTearDown(() async {
        await tester.runAsync(() async {
          await store?.close();
          await directory.delete(recursive: true);
        });
      });
      await tester.runAsync(() async {
        store = await LocalExtensionStore.open(
          factory: databaseFactoryFfiNoIsolate,
          path: '${directory.path}/extensions.sqlite3',
        );
        await store!.createLocalWorkspace(
          workspaceName: 'S059 saved view workspace',
          ownerDisplayName: 'Saved view owner',
          username: _owner,
          password: _ownerPassword,
        );
        await store!.createExtension(
          moduleId: _moduleId,
          displayName: 'Workspace app',
          description: 'Synthetic S059 saved-view fixture.',
        );
        await store!.saveDocType(_docType());
        final package = await store!.exportLocalPackage(_moduleId);
        final manifest = Map<String, dynamic>.from(package['manifest'] as Map)
          ..['entryPoints'] = const ['HomePage'];
        await store!.remove(_moduleId);
        await store!.installLocalPackage(
          _seal({...package, 'manifest': manifest}),
        );
        await store!.activate(_moduleId);
        applications = LocalApplicationService(store!);
        for (final (recordId, title) in const [
          ('s059-match', 'Needle target'),
          ('s059-other', 'Unrelated target'),
        ]) {
          await applications!.createRecord(
            moduleId: _moduleId,
            docTypeName: 'HomePage',
            scope: _scope,
            recordId: recordId,
            values: {'title': title},
          );
        }
      });
      await tester.pumpWidget(
        MaterialApp(
          home: LocalWorkspaceSavedViewPage(
            store: store!,
            applicationService: applications!,
            scope: _scope,
            view: const LocalWorkspaceSavedView(
              id: 'needs-review',
              title: 'Needs review',
              routeId: '$_moduleId::HomePage',
              search: 'Needle',
            ),
          ),
        ),
      );
      for (var attempt = 0; attempt < 80; attempt++) {
        if (find.text('Needle target').evaluate().isNotEmpty) break;
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(find.text('Needle target'), findsOneWidget);
      expect(find.text('Unrelated target'), findsNothing);
    },
  );

  test(
    'S059-WORKSPACE03 rejects forbidden routes and hides a missing app',
    () async {
      final directory = await Directory.systemTemp.createTemp('s059-route-');
      final extensionStore = await LocalExtensionStore.open(
        factory: databaseFactoryFfiNoIsolate,
        path: '${directory.path}/extensions.sqlite3',
      );
      final setup = await extensionStore.createLocalWorkspace(
        workspaceName: 'S059 route workspace',
        ownerDisplayName: 'Route owner',
        username: _owner,
        password: _ownerPassword,
      );
      final workspaceStore = await WorkspaceStore.openLocal(
        factory: databaseFactoryFfiNoIsolate,
        path: '${directory.path}/workspace.sqlite3',
        workspaceId: setup.workspaceId,
        userId: setup.userId,
      );
      try {
        await extensionStore.createExtension(
          moduleId: _moduleId,
          displayName: 'Workspace app',
          description: 'Synthetic S059 app entry point.',
        );
        await extensionStore.saveDocType(_docType());
        final package = await extensionStore.exportLocalPackage(_moduleId);
        final manifest = Map<String, dynamic>.from(package['manifest'] as Map)
          ..['entryPoints'] = const ['HomePage'];
        await extensionStore.remove(_moduleId);
        await extensionStore.installLocalPackage(
          _seal({...package, 'manifest': manifest}),
        );
        await extensionStore.activate(_moduleId);
        final catalog = LocalApplicationNavigationCatalog(extensionStore);
        final targets = await catalog.loadEntries();
        final service = LocalWorkspacePreferencesService(
          localStore: extensionStore,
          workspaceStore: workspaceStore,
        );
        await expectLater(
          service.save(
            preferences: LocalWorkspacePreferences(
              title: 'Bad route',
              shortcutRouteIds: ['com.example.hidden::SecretPage'],
              savedViews: [],
              dashboardRouteIds: [],
            ),
            targets: targets,
          ),
          throwsA(isA<ExtensionStoreException>()),
        );
        await service.save(
          preferences: LocalWorkspacePreferences(
            title: 'Saved route',
            shortcutRouteIds: [targets.single.routeId],
            savedViews: const [],
            dashboardRouteIds: [targets.single.routeId],
          ),
          targets: targets,
        );
        await extensionStore.disable(_moduleId);
        final refreshedTargets = await catalog.loadEntries();
        expect(refreshedTargets, isEmpty);
        final refreshed = await service.read(targets: refreshedTargets);
        expect(refreshed.shortcutRouteIds, isEmpty);
        expect(refreshed.dashboardRouteIds, isEmpty);
        await expectLater(
          service.authorizeRoute(targets.single.routeId),
          throwsA(isA<ExtensionStoreException>()),
        );
      } finally {
        await workspaceStore.close();
        await extensionStore.close();
        await directory.delete(recursive: true);
      }
    },
  );

  test(
    'S059-WORKSPACE04 denies a role without current records permission',
    () async {
      final directory = await Directory.systemTemp.createTemp('s059-deny-');
      final extensionStore = await LocalExtensionStore.open(
        factory: databaseFactoryFfiNoIsolate,
        path: '${directory.path}/extensions.sqlite3',
      );
      try {
        await extensionStore.createLocalWorkspace(
          workspaceName: 'S059 denied workspace',
          ownerDisplayName: 'Denied owner',
          username: _owner,
          password: _ownerPassword,
        );
        final member = await extensionStore.createLocalUser(
          username: _member,
          displayName: 'Denied member',
          password: _memberPassword,
        );
        final role = await extensionStore.createLocalRole(
          name: 'No page access',
        );
        await extensionStore.assignLocalRole(
          userId: member.userId,
          roleId: role.roleId,
        );
        await extensionStore.setLocalRolePermission(
          roleId: role.roleId,
          permission: 'platform.extensions.read',
          effect: LocalPermissionEffect.allow,
        );
        extensionStore.signOutLocalOwner();
        await extensionStore.internalAuthenticateLocalUser(
          username: _member,
          password: _memberPassword,
        );
        final session = extensionStore.authenticatedLocalSession!;
        final workspaceStore = await WorkspaceStore.openLocal(
          factory: databaseFactoryFfiNoIsolate,
          path: '${directory.path}/workspace.sqlite3',
          workspaceId: session.workspaceId,
          userId: session.userId,
        );
        try {
          final service = LocalWorkspacePreferencesService(
            localStore: extensionStore,
            workspaceStore: workspaceStore,
          );
          await expectLater(
            service.read(targets: const []),
            throwsA(isA<ExtensionStoreException>()),
          );
        } finally {
          await workspaceStore.close();
        }
      } finally {
        await extensionStore.close();
        await directory.delete(recursive: true);
      }
    },
  );

  testWidgets('S059-DASHBOARD01 keeps analytics cards deferred to Stage 088', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1000, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: LocalWorkspaceBuilderPage(
            initial: LocalWorkspacePreferences.empty(const []),
            targets: const [],
            onSave: (preferences) async => preferences,
          ),
        ),
      ),
    );
    expect(
      find.text('Analytics cards are planned for Stage 088.'),
      findsOneWidget,
    );
  });
}
