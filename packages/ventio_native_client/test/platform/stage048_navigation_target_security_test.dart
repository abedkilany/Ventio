import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_builder/extension_studio_page.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/database/local_command_queue.dart';

// S048-ROUTE02/PERM02. These are future source assertions only and remain
// NOT_RUN under D-005. Direct initial targets are exercised through the real
// ExtensionStudioPage/ExtensionDetailsPage route composition and store-owned
// identities; no caller identity, public member admission, or test bypass is
// introduced. Non-owner exposure remains behind the S037-S045 gate.
const _moduleId = 'com.example.s048_target_security';
const _ownerPassword = 'S048-Target-Owner-Password-2026!';
const _memberPassword = 'S048-Target-Member-Password-2026!';
const _scope = RecordScope(
  organizationId: 's048-target-org',
  companyId: 's048-target-company',
  branchId: 's048-target-branch',
);
const _declaredRouteId = '$_moduleId::Dashboard';
const _undeclaredRouteId = '$_moduleId::HiddenPage';

Map<String, dynamic> _docType(String name) {
  final key = name.toLowerCase();
  const namespace = 'com_example_s048_target_security';
  return {
    'name': name,
    'moduleId': _moduleId,
    'schemaVersion': 1,
    'kind': 'operational',
    'label': '$name label',
    'labelKey': 'extension.$namespace.$key.label',
    'operations': ['read', 'create', 'update'],
    'permissions': {
      'read': 'extension.$namespace.$key.read',
      'create': 'extension.$namespace.$key.create',
      'update': 'extension.$namespace.$key.update',
    },
    'fields': [
      {
        'name': 'title',
        'type': 'text',
        'required': true,
        'maxLength': 100,
        'label': 'Title',
        'labelKey': 'extension.$namespace.$key.title',
      },
    ],
    'ui': {
      'listColumns': ['title'],
      'formFields': ['title'],
      'detailFields': ['title'],
      'pageTitle': '$name Route Page',
      'pageTitleKey': 'extension.$namespace.$key.page_title',
      'pageIcon': 'list',
      'pageOrder': name == 'Dashboard' ? 0 : 1,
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
  late LocalCommandQueue queue;
  late String memberId;

  Future<void> authenticateMember() => store.internalAuthenticateLocalUser(
    username: 'Local.S048.Target.Member',
    password: _memberPassword,
  );

  Widget studioApp() => MaterialApp(
    home: ExtensionStudioPage(
      store: store,
      queue: queue,
      standaloneMode: true,
      scope: _scope,
    ),
  );

  Future<void> waitFor(
    WidgetTester tester,
    bool Function() ready,
    String description,
  ) async {
    for (var attempt = 0; attempt < 200; attempt++) {
      if (ready()) return;
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(ready(), isTrue, reason: description);
  }

  Future<void> exposeCatalogEntry(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('workspace-open-navigation')));
    await tester.pumpAndSettle();
    final applicationEntry = find.byKey(
      const ValueKey('workspace-group-local-application:$_moduleId'),
    );
    await waitFor(
      tester,
      () => applicationEntry.evaluate().isNotEmpty,
      'The authorized application catalog must load.',
    );
    await tester.tap(applicationEntry);
    await tester.pumpAndSettle();
    final declaredRoute = find.byKey(
      const ValueKey('workspace-nav-local-application-page:$_declaredRouteId'),
    );
    await waitFor(
      tester,
      () => declaredRoute.evaluate().isNotEmpty,
      'The declared entry point must become visible.',
    );
  }

  Future<void> attemptDirectInitialTarget(
    WidgetTester tester, {
    required String docTypeName,
  }) async {
    final studioContext = tester.element(find.byType(ExtensionStudioPage));
    var routeRejected = false;
    final navigation = Navigator.of(studioContext).push<void>(
      MaterialPageRoute<void>(
        settings: RouteSettings(name: '/$_moduleId/$docTypeName'),
        builder: (_) => ExtensionDetailsPage(
          store: store,
          queue: queue,
          moduleId: _moduleId,
          initialDocTypeName: docTypeName,
          scope: _scope,
        ),
      ),
    );
    unawaited(navigation.then<void>((_) => routeRejected = true));
    await waitFor(
      tester,
      () => routeRejected,
      'The real navigation guard must reject and close the attempted route.',
    );
    await tester.pumpAndSettle();
  }

  setUp(() async {
    temporary = await Directory.systemTemp.createTemp(
      'ventio_s048_target_security_',
    );
    store = await LocalExtensionStore.open(
      factory: databaseFactoryFfiNoIsolate,
      path: '${temporary.path}${Platform.pathSeparator}workspace.sqlite3',
    );
    queue = await LocalCommandQueue.open(
      factory: databaseFactoryFfiNoIsolate,
      path: '${temporary.path}${Platform.pathSeparator}commands.sqlite3',
    );
    await store.createLocalWorkspace(
      workspaceName: 'S048 direct-target workspace',
      ownerDisplayName: 'Workspace Owner',
      username: 'workspace-owner',
      password: _ownerPassword,
    );
    final member = await store.createLocalUser(
      username: 'Local.S048.Target.Member',
      displayName: 'Target Reader Without Record Access',
      password: _memberPassword,
    );
    memberId = member.userId;
    final role = await store.createLocalRole(
      name: 'S048 Target Extension Reader',
    );
    await store.assignLocalRole(userId: memberId, roleId: role.roleId);
    await store.setLocalRolePermission(
      roleId: role.roleId,
      permission: 'platform.extensions.read',
      effect: LocalPermissionEffect.allow,
    );

    await store.createExtension(
      moduleId: _moduleId,
      displayName: 'S048 Direct Target Application',
      description: 'Synthetic entry-point boundary fixture.',
    );
    await store.saveDocType(_docType('Dashboard'));
    await store.saveDocType(_docType('HiddenPage'));
    final package = await store.exportLocalPackage(_moduleId);
    final manifest = Map<String, dynamic>.from(package['manifest'] as Map)
      ..['entryPoints'] = const ['Dashboard'];
    await store.remove(_moduleId);
    await store.installLocalPackage(_seal({...package, 'manifest': manifest}));
    await store.activate(_moduleId);
  });

  tearDown(() async {
    store.signOutLocalOwner();
    await queue.close();
    await store.close();
    await temporary.delete(recursive: true);
  });

  testWidgets('direct initial target to a non-entryPoint DocType is rejected', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 1500);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(studioApp());
    await tester.pumpAndSettle();
    await exposeCatalogEntry(tester);
    final declaredNavigationEntry = find.byKey(
      const ValueKey('workspace-nav-local-application-page:$_declaredRouteId'),
    );
    final dashboardTitle = find.text('Dashboard Route Page');
    final dashboardNavigationLabel = find.descendant(
      of: declaredNavigationEntry,
      matching: dashboardTitle,
    );
    expect(declaredNavigationEntry, findsOneWidget);
    expect(dashboardNavigationLabel, findsOneWidget);
    expect(dashboardTitle, findsOneWidget);
    expect(
      find.byKey(
        const ValueKey(
          'workspace-nav-local-application-page:$_undeclaredRouteId',
        ),
      ),
      findsNothing,
    );

    // Simulate a guessed/deep-linked initial target through the real details
    // route, bypassing menu visibility but not production validation.
    await attemptDirectInitialTarget(tester, docTypeName: 'HiddenPage');

    expect(find.byType(ExtensionDetailsPage), findsNothing);
    expect(find.byType(DynamicDocTypePage), findsNothing);
    expect(find.text('HiddenPage Route Page'), findsNothing);
    // The allowed catalog label remains; no fallback Dashboard page may open.
    expect(declaredNavigationEntry, findsOneWidget);
    expect(dashboardNavigationLabel, findsOneWidget);
    expect(dashboardTitle, findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'declared direct target still requires current records-read permission',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 1500);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(studioApp());
      await tester.pumpAndSettle();
      await tester.runAsync(authenticateMember);
      await attemptDirectInitialTarget(tester, docTypeName: 'Dashboard');

      expect(find.byType(ExtensionDetailsPage), findsNothing);
      expect(find.byType(DynamicDocTypePage), findsNothing);
      expect(find.text('Dashboard Route Page'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}
