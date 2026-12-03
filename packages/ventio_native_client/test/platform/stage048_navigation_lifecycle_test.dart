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
import 'package:ventio_native_client/src/applications/local_application_navigation_catalog.dart';
import 'package:ventio_native_client/src/database/local_command_queue.dart';

// S048-META01-03, ROUTE01-03, LIFE01-03. These production-composition source
// assertions remain NOT_RUN under D-005 and use the owner-only public path.
const _ownerPassword = 'S048-Navigation-Lifecycle-Owner-2026!';
const _alphaModule = 'com.example.s048_alpha_lifecycle';
const _betaModule = 'com.example.s048_beta_lifecycle';
const _scope = RecordScope(
  organizationId: 's048-lifecycle-org',
  companyId: 's048-lifecycle-company',
  branchId: 's048-lifecycle-branch',
);

Map<String, dynamic> _docType(
  String moduleId,
  String name, {
  required int pageOrder,
  required String pageIcon,
}) {
  final namespace = moduleId.replaceAll('.', '_');
  final key = name.toLowerCase();
  return {
    'name': name,
    'moduleId': moduleId,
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
        'maxLength': 120,
        'label': 'Title',
        'labelKey': 'extension.$namespace.$key.title',
      },
    ],
    'ui': {
      'listColumns': ['title'],
      'formFields': ['title'],
      'detailFields': ['title'],
      'pageTitle': '$name page',
      'pageTitleKey': 'extension.$namespace.$key.page_title',
      'pageIcon': pageIcon,
      'pageOrder': pageOrder,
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
  late String databasePath;
  late LocalExtensionStore store;
  late LocalCommandQueue queue;

  Future<void> installApplication({
    required String moduleId,
    required String displayName,
    required List<Map<String, dynamic>> docTypes,
    required List<String> entryPoints,
  }) async {
    await store.createExtension(
      moduleId: moduleId,
      displayName: displayName,
      description: 'Synthetic S048 lifecycle navigation fixture.',
    );
    for (final docType in docTypes) {
      await store.saveDocType(docType);
    }
    final exported = await store.exportLocalPackage(moduleId);
    final manifest = Map<String, dynamic>.from(exported['manifest'] as Map)
      ..['entryPoints'] = entryPoints;
    await store.remove(moduleId);
    await store.installLocalPackage(_seal({...exported, 'manifest': manifest}));
    await store.activate(moduleId);
  }

  String appSection(String moduleId) =>
      'workspace-nav-local-application:$moduleId';

  String appGroupButton(String moduleId) =>
      'workspace-group-local-application:$moduleId';

  String pageSection(String moduleId, String docTypeName) =>
      'workspace-nav-local-application-page:$moduleId::$docTypeName';

  Widget productionStudioApp() => MaterialApp(
    home: ExtensionStudioPage(
      store: store,
      queue: queue,
      standaloneMode: true,
      scope: _scope,
    ),
  );

  Future<void> openNavigation(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('workspace-open-navigation')));
    await tester.pumpAndSettle();
  }

  Future<void> settleNavigationRefresh(WidgetTester tester) async {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pumpAndSettle();
  }

  Future<T?> phase<T>(
    WidgetTester tester,
    String name,
    Future<T> Function() action,
  ) => tester.runAsync(
    () => action().timeout(
      const Duration(seconds: 12),
      onTimeout: () => throw TimeoutException(
        'ID1094 phase timed out: $name',
        const Duration(seconds: 12),
      ),
    ),
  );

  Future<void> openPage(
    WidgetTester tester,
    String moduleId,
    String docTypeName,
  ) async {
    await openNavigation(tester);
    final appGroup = find.byKey(ValueKey(appGroupButton(moduleId)));
    final groupDeadline = Stopwatch()..start();
    while (appGroup.evaluate().isEmpty &&
        groupDeadline.elapsed < const Duration(seconds: 8)) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(appGroup, findsOneWidget);
    await tester.tap(appGroup);
    await tester.pumpAndSettle();
    await tester.runAsync(
      () => tester.tap(find.byKey(ValueKey(pageSection(moduleId, docTypeName)))),
    );
    await tester.pump();
    final details = find.byType(ExtensionDetailsPage, skipOffstage: false);
    final records = find.byType(DynamicDocTypePage);
    final deadline = Stopwatch()..start();
    while ((details.evaluate().length != 1 ||
            records.evaluate().length != 1 ||
            find.text('$docTypeName page').evaluate().isEmpty) &&
        deadline.elapsed < const Duration(seconds: 8)) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 20));
    }
    await tester.pump(const Duration(milliseconds: 400));
  }

  setUp(() async {
    temporary = await Directory.systemTemp.createTemp(
      'ventio_s048_navigation_lifecycle_',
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
      workspaceName: 'S048 navigation lifecycle workspace',
      ownerDisplayName: 'Workspace Owner',
      username: 'workspace-owner',
      password: _ownerPassword,
    );
    await installApplication(
      moduleId: _betaModule,
      displayName: 'Beta Application',
      docTypes: [
        _docType(_betaModule, 'BetaHome', pageOrder: 0, pageIcon: 'folder'),
      ],
      entryPoints: const ['BetaHome'],
    );
    await installApplication(
      moduleId: _alphaModule,
      displayName: 'Alpha Application',
      docTypes: [
        _docType(_alphaModule, 'ZuluPage', pageOrder: 20, pageIcon: 'grid'),
        _docType(_alphaModule, 'AlphaPage', pageOrder: 5, pageIcon: 'business'),
        _docType(_alphaModule, 'HiddenPage', pageOrder: 1, pageIcon: 'article'),
      ],
      entryPoints: const ['ZuluPage', 'AlphaPage'],
    );
  });

  tearDown(() async {
    store.signOutLocalOwner();
    await queue.close();
    await store.close();
    await temporary.delete(recursive: true);
  });

  testWidgets(
    'production navigation groups two apps and orders declared pages from metadata',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 1500);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(productionStudioApp());
      await settleNavigationRefresh(tester);
      await openNavigation(tester);

      final alphaApp = find.byKey(ValueKey(appSection(_alphaModule)));
      final betaApp = find.byKey(ValueKey(appSection(_betaModule)));
      expect(alphaApp, findsOneWidget);
      expect(betaApp, findsOneWidget);
      expect(
        tester.getTopLeft(alphaApp).dy,
        lessThan(tester.getTopLeft(betaApp).dy),
      );

      await tester.tap(find.byKey(ValueKey(appGroupButton(_alphaModule))));
      await tester.pumpAndSettle();
      final alphaPage = find.byKey(
        ValueKey(pageSection(_alphaModule, 'AlphaPage')),
      );
      final zuluPage = find.byKey(
        ValueKey(pageSection(_alphaModule, 'ZuluPage')),
      );
      expect(alphaPage, findsOneWidget);
      expect(zuluPage, findsOneWidget);
      expect(
        tester.getTopLeft(alphaPage).dy,
        lessThan(tester.getTopLeft(zuluPage).dy),
      );
      expect(
        find.byKey(ValueKey(pageSection(_alphaModule, 'HiddenPage'))),
        findsNothing,
      );
      await tester.tap(find.byKey(ValueKey(appGroupButton(_betaModule))));
      await tester.pumpAndSettle();
      expect(
        find.byKey(ValueKey(pageSection(_betaModule, 'BetaHome'))),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'disabled selected application clears nested page and survives store reopen',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 1500);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(productionStudioApp());
      await settleNavigationRefresh(tester);
      await openPage(tester, _alphaModule, 'AlphaPage');
      expect(find.byType(ExtensionDetailsPage), findsOneWidget);
      expect(find.byType(DynamicDocTypePage), findsOneWidget);
      expect(find.text('AlphaPage page'), findsWidgets);

      final lifecycleStore =
          (await phase(
            tester,
            'secondary store open',
            () => LocalExtensionStore.open(
              factory: databaseFactoryFfiNoIsolate,
              path: databasePath,
              singleInstance: false,
            ),
          ))!;
      try {
        await phase(
          tester,
          'secondary owner authentication',
          () => lifecycleStore.internalAuthenticateLocalUser(
            username: 'workspace-owner',
            password: _ownerPassword,
          ),
        );
        await phase(
          tester,
          'application disable',
          () => lifecycleStore.disable(_alphaModule),
        );
      } finally {
        lifecycleStore.signOutLocalOwner();
        await phase(tester, 'secondary store close', lifecycleStore.close);
      }

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await settleNavigationRefresh(tester).timeout(
        const Duration(seconds: 12),
        onTimeout: () => throw TimeoutException(
          'ID1094 phase timed out: resume refresh',
          const Duration(seconds: 12),
        ),
      );
      expect(find.byType(ExtensionDetailsPage), findsNothing);
      expect(find.byType(DynamicDocTypePage), findsNothing);
      expect(find.text('Your workspace'), findsOneWidget);
      await openNavigation(tester);
      expect(find.byKey(ValueKey(appSection(_alphaModule))), findsNothing);
      expect(
        find.byKey(ValueKey(pageSection(_alphaModule, 'AlphaPage'))),
        findsNothing,
      );
      expect(find.byKey(ValueKey(appSection(_betaModule))), findsOneWidget);
      expect(
        await LocalApplicationNavigationCatalog(
          store,
        ).resolveTarget('$_alphaModule::AlphaPage'),
        isNull,
      );
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      await phase(tester, 'primary store close', store.close);
      store =
          (await phase(
            tester,
            'reopened primary store open',
            () => LocalExtensionStore.open(
              factory: databaseFactoryFfiNoIsolate,
              path: databasePath,
            ),
          ))!;
      await phase(
        tester,
        'reopened owner authentication',
        () => store.internalAuthenticateLocalUser(
          username: 'workspace-owner',
          password: _ownerPassword,
        ),
      );
      await tester.pumpWidget(productionStudioApp());
      await settleNavigationRefresh(tester).timeout(
        const Duration(seconds: 12),
        onTimeout: () => throw TimeoutException(
          'ID1094 phase timed out: reopened navigation refresh',
          const Duration(seconds: 12),
        ),
      );
      await openNavigation(tester);
      expect(find.byKey(ValueKey(appSection(_alphaModule))), findsNothing);
      expect(
        find.byKey(ValueKey(pageSection(_alphaModule, 'AlphaPage'))),
        findsNothing,
      );
      expect(find.byKey(ValueKey(appSection(_betaModule))), findsOneWidget);
      expect(
        await LocalApplicationNavigationCatalog(
          store,
        ).resolveTarget('$_alphaModule::AlphaPage'),
        isNull,
      );
      expect(find.text('Your workspace'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
