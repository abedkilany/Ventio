import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_builder/builder_support.dart';
import 'package:ventio_native_client/src/application_builder/extension_studio_page.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/applications/local_application_navigation_catalog.dart';
import 'package:ventio_native_client/src/database/local_command_queue.dart';
import 'package:ventio_native_client/src/platform/navigation/unified_workspace_shell.dart';

// S048-PERM01-03, LIFE01-03. Exercises the native shell with current catalog
// targets, trusted store-backed authorization, real owner/member identities,
// direct route selection, and app-resume revalidation. All source assertions
// remain NOT_RUN under D-005; ordinary non-owner entry stays behind existing
// extension and record grants.
const _moduleId = 'com.example.s048_shell_route';
const _ownerPassword = 'S048-Shell-Owner-Password-2026!';
const _memberPassword = 'S048-Shell-Member-Password-2026!';
const _deniedMemberPassword = 'S048-Shell-Denied-Member-Password-2026!';
const _routeId = 'com.example.s048_shell_route::Dashboard';
const _hiddenRouteId = 'com.example.s048_shell_route::HiddenPage';
const _scope = RecordScope(
  organizationId: 's048-org',
  companyId: 's048-company',
  branchId: 's048-branch',
);

Map<String, dynamic> _docType() => {
  'name': 'Dashboard',
  'moduleId': _moduleId,
  'schemaVersion': 1,
  'kind': 'operational',
  'label': 'Dashboard',
  'labelKey': 'extension.com_example_s048_shell_route.dashboard.label',
  'operations': ['read', 'create', 'update'],
  'permissions': {
    'read': 'extension.com_example_s048_shell_route.dashboard.read',
    'create': 'extension.com_example_s048_shell_route.dashboard.create',
    'update': 'extension.com_example_s048_shell_route.dashboard.update',
  },
  'fields': [
    {
      'name': 'title',
      'type': 'text',
      'required': true,
      'maxLength': 120,
      'label': 'Title',
      'labelKey': 'extension.com_example_s048_shell_route.dashboard.title',
    },
  ],
  'ui': {
    'listColumns': ['title'],
    'formFields': ['title'],
    'detailFields': ['title'],
    'pageTitle': 'Dashboard Route Page',
    'pageTitleKey':
        'extension.com_example_s048_shell_route.dashboard.page_title',
    'pageIcon': 'grid',
    'pageOrder': 0,
  },
};

Map<String, dynamic> _hiddenDocType() => {
  'name': 'HiddenPage',
  'moduleId': _moduleId,
  'schemaVersion': 1,
  'kind': 'operational',
  'label': 'Hidden Page',
  'labelKey': 'extension.com_example_s048_shell_route.hidden_page.label',
  'operations': ['read', 'create', 'update'],
  'permissions': {
    'read': 'extension.com_example_s048_shell_route.hidden_page.read',
    'create': 'extension.com_example_s048_shell_route.hidden_page.create',
    'update': 'extension.com_example_s048_shell_route.hidden_page.update',
  },
  'fields': [
    {
      'name': 'title',
      'type': 'text',
      'required': true,
      'maxLength': 120,
      'label': 'Title',
      'labelKey': 'extension.com_example_s048_shell_route.hidden_page.title',
    },
  ],
  'ui': {
    'listColumns': ['title'],
    'formFields': ['title'],
    'detailFields': ['title'],
    'pageTitle': 'Hidden Type Route Page',
    'pageTitleKey':
        'extension.com_example_s048_shell_route.hidden_page.page_title',
    'pageIcon': 'article',
    'pageOrder': 1,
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
  late LocalExtensionStore store;
  late LocalApplicationNavigationCatalog catalog;
  late LocalCommandQueue queue;
  late String memberId;
  late String memberRoleId;
  late String deniedMemberId;
  late String deniedMemberRoleId;
  late GlobalKey<NavigatorState> nestedNavigator;

  Future<void> authenticateMember() => store.internalAuthenticateLocalUser(
    username: 'Local.S048.Shell.Member',
    password: _memberPassword,
  );

  Future<void> authenticateDeniedMember() =>
      store.internalAuthenticateLocalUser(
        username: 'Local.S048.Shell.DeniedMember',
        password: _deniedMemberPassword,
      );

  Future<void> authorizeRoute(String sectionId) async {
    if (sectionId == 'home') return;
    final target = await catalog.resolveTarget(sectionId);
    if (target == null) throw StateError('Navigation target is unavailable');
  }

  var currentEntries = <LocalApplicationNavigationTarget>[];

  List<VentioWorkspaceSection> sections() => [
    VentioWorkspaceSection(
      id: 'home',
      label: 'Home',
      icon: Icons.home_outlined,
      builder: (context) => Column(
        children: [
          const Text('S048 safe Home route'),
          TextButton(
            key: const ValueKey('s048-direct-hidden-route'),
            onPressed: () =>
                VentioWorkspaceShell.selectSection(context, 'hidden-route'),
            child: const Text('Attempt undeclared route'),
          ),
        ],
      ),
    ),
    ...currentEntries.map(
      (entry) => VentioWorkspaceSection(
        id: entry.routeId,
        label: entry.pageTitle,
        icon: builderGeneratedPageIcon(entry.pageIcon),
        builder: (_) => Text('S048 page ${entry.routeId}'),
      ),
    ),
  ];

  Widget app() => MaterialApp(
    home: VentioWorkspaceShell(
      key: const ValueKey('s048-workspace-shell'),
      sections: sections(),
      authorizeSection: authorizeRoute,
      navigatorKey: nestedNavigator,
      connectionLabel: 'Local workspace',
      connectionIcon: Icons.home_outlined,
      onRefresh: () {},
    ),
  );

  Future<void> openRoute(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('workspace-open-navigation')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('workspace-nav-$_routeId')));
    await tester.pumpAndSettle();
  }

  Future<void> openHome(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('workspace-open-navigation')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('workspace-nav-home')));
    await tester.pumpAndSettle();
  }

  Future<void> pumpUntilFound(WidgetTester tester, Finder finder) async {
    for (var attempt = 0; attempt < 100; attempt++) {
      if (finder.evaluate().isNotEmpty) return;
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
    }
  }

  Widget productionStudioApp() => MaterialApp(
    home: ExtensionStudioPage(
      store: store,
      queue: queue,
      standaloneMode: true,
      scope: _scope,
    ),
  );

  setUp(() async {
    temporary = await Directory.systemTemp.createTemp('ventio_s048_shell_');
    store = await LocalExtensionStore.open(
      factory: databaseFactoryFfiNoIsolate,
      path: '${temporary.path}${Platform.pathSeparator}workspace.sqlite3',
    );
    queue = await LocalCommandQueue.open(
      factory: databaseFactoryFfiNoIsolate,
      path: '${temporary.path}${Platform.pathSeparator}commands.sqlite3',
    );
    await store.createLocalWorkspace(
      workspaceName: 'S048 navigation shell workspace',
      ownerDisplayName: 'Workspace Owner',
      username: 'workspace-owner',
      password: _ownerPassword,
    );
    final member = await store.createLocalUser(
      username: 'Local.S048.Shell.Member',
      displayName: 'Shell Member',
      password: _memberPassword,
    );
    memberId = member.userId;
    final role = await store.createLocalRole(name: 'S048 Shell Reader');
    memberRoleId = role.roleId;
    await store.assignLocalRole(userId: memberId, roleId: memberRoleId);
    for (final permission in [
      'platform.extensions.read',
      'platform.records.read',
    ]) {
      await store.setLocalRolePermission(
        roleId: memberRoleId,
        permission: permission,
        effect: LocalPermissionEffect.allow,
      );
    }
    final deniedMember = await store.createLocalUser(
      username: 'Local.S048.Shell.DeniedMember',
      displayName: 'Shell Member Without Record Read',
      password: _deniedMemberPassword,
    );
    deniedMemberId = deniedMember.userId;
    final deniedRole = await store.createLocalRole(
      name: 'S048 Shell Extension Reader',
    );
    deniedMemberRoleId = deniedRole.roleId;
    await store.assignLocalRole(
      userId: deniedMemberId,
      roleId: deniedMemberRoleId,
    );
    await store.setLocalRolePermission(
      roleId: deniedMemberRoleId,
      permission: 'platform.extensions.read',
      effect: LocalPermissionEffect.allow,
    );
    await store.createExtension(
      moduleId: _moduleId,
      displayName: 'S048 Shell Application',
      description: 'Synthetic route-state fixture.',
    );
    await store.saveDocType(_docType());
    await store.saveDocType(_hiddenDocType());
    final source = await store.exportLocalPackage(_moduleId);
    final manifest = Map<String, dynamic>.from(source['manifest'] as Map)
      ..['entryPoints'] = const ['Dashboard'];
    await store.remove(_moduleId);
    await store.installLocalPackage(_seal({...source, 'manifest': manifest}));
    await store.activate(_moduleId);
    catalog = LocalApplicationNavigationCatalog(store);
    currentEntries = await catalog.loadEntries();
    nestedNavigator = GlobalKey<NavigatorState>();
  });

  tearDown(() async {
    store.signOutLocalOwner();
    await queue.close();
    await store.close();
    await temporary.delete(recursive: true);
    currentEntries = <LocalApplicationNavigationTarget>[];
  });

  test('constructed unknown route icon uses the safe allowlisted fallback', () {
    final target = LocalApplicationNavigationTarget(
      moduleId: _moduleId,
      moduleVersion: '1.0.0',
      moduleName: 'S048 Shell Application',
      docTypeName: 'Dashboard',
      pageTitle: 'Dashboard',
      pageTitleKey: 'extension.com_example_s048_shell_route.dashboard.title',
      pageOrder: 0,
      pageIcon: 'custom://arbitrary',
    );

    expect(
      builderGeneratedPageIcon(target.pageIcon),
      builderGeneratedPageIcon('list'),
    );
  });

  testWidgets(
    'owner and verified member can enter only current catalog routes',
    (tester) async {
      await tester.pumpWidget(app());
      await openRoute(tester);
      expect(find.text('S048 page $_routeId'), findsOneWidget);

      await openHome(tester);
      await tester.runAsync(authenticateMember);
      await tester.pumpWidget(app());
      await openRoute(tester);
      expect(find.text('S048 page $_routeId'), findsOneWidget);

      await openHome(tester);
      await tester.tap(find.byKey(const ValueKey('s048-direct-hidden-route')));
      await tester.pumpAndSettle();
      expect(find.text('S048 safe Home route'), findsOneWidget);
      expect(find.text('S048 page hidden-route'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('resume after access revocation clears a selected nested route', (
    tester,
  ) async {
    await tester.runAsync(authenticateMember);
    await tester.pumpWidget(app());
    await openRoute(tester);
    expect(find.text('S048 page $_routeId'), findsOneWidget);

    final ownerStore = await LocalExtensionStore.open(
      factory: databaseFactoryFfiNoIsolate,
      path: '${temporary.path}${Platform.pathSeparator}workspace.sqlite3',
    );
    try {
      await tester.runAsync(
        () => ownerStore.internalAuthenticateLocalUser(
          username: 'workspace-owner',
          password: _ownerPassword,
        ),
      );
      await ownerStore.setLocalRolePermission(
        roleId: memberRoleId,
        permission: 'platform.records.read',
        effect: LocalPermissionEffect.deny,
      );
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('S048 safe Home route'), findsOneWidget);
      expect(find.text('S048 page $_routeId'), findsNothing);
      expect(tester.takeException(), isNull);
      await openRoute(tester);
      expect(find.text('S048 safe Home route'), findsOneWidget);
      expect(find.text('S048 page $_routeId'), findsNothing);
      expect(tester.takeException(), isNull);
    } finally {
      ownerStore.signOutLocalOwner();
      await ownerStore.close();
    }
  });

  testWidgets('disabled catalog target invalidates route on resume', (
    tester,
  ) async {
    await tester.pumpWidget(app());
    await openRoute(tester);
    expect(find.text('S048 page $_routeId'), findsOneWidget);

    await store.disable(_moduleId);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('S048 safe Home route'), findsOneWidget);
    expect(find.text('S048 page $_routeId'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'production Extension Studio opens only a manifest entry point DocType',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 1500);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(productionStudioApp());
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('workspace-open-navigation')));
      await tester.pumpAndSettle();
      final applicationEntry = find.byKey(
        const ValueKey('workspace-nav-local-application:$_moduleId'),
      );
      await pumpUntilFound(tester, applicationEntry);
      expect(applicationEntry, findsOneWidget);
      await tester.tap(
        find.byKey(
          const ValueKey('workspace-group-local-application:$_moduleId'),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(
          const ValueKey('workspace-nav-local-application-page:$_routeId'),
        ),
        findsOneWidget,
      );
      expect(
        find.byKey(
          const ValueKey(
            'workspace-nav-local-application-page:$_hiddenRouteId',
          ),
        ),
        findsNothing,
      );

      await tester.tap(
        find.byKey(
          const ValueKey('workspace-nav-local-application-page:$_routeId'),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(DynamicDocTypePage), findsOneWidget);
      expect(find.text('Dashboard Route Page'), findsWidgets);
      expect(find.text('Hidden Type Route Page'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'production direct route rechecks current member records permission',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 1500);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(productionStudioApp());
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('workspace-open-navigation')));
      await tester.pumpAndSettle();
      final applicationEntry = find.byKey(
        const ValueKey('workspace-group-local-application:$_moduleId'),
      );
      await pumpUntilFound(tester, applicationEntry);
      await tester.tap(applicationEntry);
      await tester.pumpAndSettle();
      final declaredPage = find.byKey(
        const ValueKey('workspace-nav-local-application-page:$_routeId'),
      );
      expect(declaredPage, findsOneWidget);

      // Keep the owner-rendered entry visible for a direct-entry attempt, but
      // change the real same-store identity to a member without records.read.
      await tester.runAsync(authenticateDeniedMember);
      await tester.tap(declaredPage);
      await tester.pumpAndSettle();

      expect(find.byType(ExtensionDetailsPage), findsNothing);
      expect(find.byType(DynamicDocTypePage), findsNothing);
      expect(find.text('Dashboard Route Page'), findsNothing);
      expect(
        find.byKey(
          const ValueKey('workspace-nav-local-application-page:$_routeId'),
        ),
        findsNothing,
      );
      expect(find.byKey(const ValueKey('workspace-nav-home')), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
