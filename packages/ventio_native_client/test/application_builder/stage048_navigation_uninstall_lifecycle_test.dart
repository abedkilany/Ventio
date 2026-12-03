import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_builder/builder_studio_shell.dart'
    show ExtensionStudioPage;
import 'package:ventio_native_client/src/application_builder/doctype_builder_page.dart'
    show DynamicDocTypePage;
import 'package:ventio_native_client/src/application_builder/extension_details_page.dart'
    show ExtensionDetailsPage;
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/applications/local_application_navigation_catalog.dart';
import 'package:ventio_native_client/src/database/local_command_queue.dart';

// S048-LIFE01/ROUTE03: source-only under D-005. This fixture stays on the
// workspace owner's verified store identity; it does not admit a member route.
const _ownerPassword = 'S048-Uninstall-Lifecycle-Owner-2026!';
const _moduleId = 'com.example.s048_uninstall_lifecycle';
const _docTypeName = 'UninstallHome';
const _scope = RecordScope(
  organizationId: 's048-uninstall-org',
  companyId: 's048-uninstall-company',
  branchId: 's048-uninstall-branch',
);

Map<String, dynamic> _docType() => {
  'name': _docTypeName,
  'moduleId': _moduleId,
  'schemaVersion': 1,
  'kind': 'operational',
  'label': 'Uninstall Home',
  'labelKey': 'extension.com_example_s048_uninstall_lifecycle.home.label',
  'operations': ['read', 'create', 'update'],
  'permissions': {
    'read': 'extension.com_example_s048_uninstall_lifecycle.home.read',
    'create': 'extension.com_example_s048_uninstall_lifecycle.home.create',
    'update': 'extension.com_example_s048_uninstall_lifecycle.home.update',
  },
  'fields': [
    {
      'name': 'title',
      'type': 'text',
      'required': true,
      'maxLength': 120,
      'label': 'Title',
      'labelKey': 'extension.com_example_s048_uninstall_lifecycle.home.title',
    },
  ],
  'ui': {
    'listColumns': ['title'],
    'formFields': ['title'],
    'detailFields': ['title'],
    'pageTitle': 'Uninstall Home page',
    'pageTitleKey':
        'extension.com_example_s048_uninstall_lifecycle.home.page_title',
    'pageIcon': 'folder',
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
  late LocalExtensionStore store;
  late LocalCommandQueue queue;

  Future<void> installApplication() async {
    await store.createExtension(
      moduleId: _moduleId,
      displayName: 'Uninstall lifecycle application',
      description: 'Synthetic S048 uninstall and route-refresh fixture.',
    );
    await store.saveDocType(_docType());
    final exported = await store.exportLocalPackage(_moduleId);
    final manifest = Map<String, dynamic>.from(exported['manifest'] as Map)
      ..['entryPoints'] = const [_docTypeName];
    await store.remove(_moduleId);
    await store.installLocalPackage(_seal({...exported, 'manifest': manifest}));
    await store.activate(_moduleId);
  }

  String appSection() => 'workspace-nav-local-application:$_moduleId';
  String appGroupButton() => 'workspace-group-local-application:$_moduleId';
  String pageSection() =>
      'workspace-nav-local-application-page:$_moduleId::$_docTypeName';

  Widget productionStudioApp() => MaterialApp(
    home: ExtensionStudioPage(
      store: store,
      queue: queue,
      standaloneMode: true,
      scope: _scope,
    ),
  );

  Future<void> openNavigation(WidgetTester tester) async {
    final header = find.byKey(const ValueKey('workspace-sidebar-header'));
    if (header.hitTestable().evaluate().isEmpty) {
      await tester.tap(find.byKey(const ValueKey('workspace-open-navigation')));
      await tester.pumpAndSettle();
    }
    expect(header.hitTestable(), findsOneWidget);
  }

  Future<void> revealNavigationItem(WidgetTester tester, Finder item) async {
    final sidebar = find.byKey(const PageStorageKey('ventio-sidebar'));
    expect(sidebar, findsOneWidget);
    for (var attempt = 0; attempt < 10 && item.evaluate().isEmpty; attempt++) {
      await tester.drag(sidebar, const Offset(0, -300));
      await tester.pumpAndSettle();
    }
    expect(item, findsOneWidget);
    await tester.ensureVisible(item);
    await tester.pumpAndSettle();
    expect(item.hitTestable(), findsOneWidget);
  }

  Future<void> openPage(WidgetTester tester) async {
    await openNavigation(tester);
    final app = find.byKey(ValueKey(appSection()));
    await revealNavigationItem(tester, app);
    final appGroup = find.byKey(ValueKey(appGroupButton()));
    expect(appGroup, findsOneWidget);
    await tester.tap(appGroup);
    await tester.pumpAndSettle();
    final page = find.byKey(ValueKey(pageSection()));
    await revealNavigationItem(tester, page);
    await tester.runAsync(() => tester.tap(page.hitTestable()));
    await tester.pump();
    final details = find.byType(ExtensionDetailsPage, skipOffstage: false);
    final records = find.byType(DynamicDocTypePage);
    final deadline = Stopwatch()..start();
    while ((details.evaluate().length != 1 ||
            records.evaluate().length != 1 ||
            find.text('Uninstall Home page').evaluate().isEmpty) &&
        deadline.elapsed < const Duration(seconds: 8)) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(
      details,
      findsOneWidget,
      reason: tester
          .widgetList<Text>(find.byType(Text))
          .map((widget) => widget.data ?? widget.textSpan?.toPlainText())
          .join(' | '),
    );
    expect(records, findsOneWidget);
    await tester.pump(const Duration(milliseconds: 400));
  }

  setUp(() async {
    temporary = await Directory.systemTemp.createTemp(
      'ventio_s048_navigation_uninstall_',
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
      workspaceName: 'S048 uninstall lifecycle workspace',
      ownerDisplayName: 'Workspace Owner',
      username: 'workspace-owner',
      password: _ownerPassword,
    );
    await installApplication();
  });

  tearDown(() async {
    store.signOutLocalOwner();
    await queue.close();
    await store.close();
    await temporary.delete(recursive: true);
  });

  testWidgets(
    'owner uninstall removes current route after production shell resumes',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 1500);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      expect(
        await LocalApplicationNavigationCatalog(
          store,
        ).resolveTarget('$_moduleId::$_docTypeName'),
        isNotNull,
      );
      await tester.pumpWidget(productionStudioApp());
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pumpAndSettle();
      await openPage(tester);
      // The generated record route is on top of its extension-details
      // route. Assert the underlying route exists even while offstage.
      expect(
        find.byType(ExtensionDetailsPage, skipOffstage: false),
        findsOneWidget,
      );
      expect(find.byType(DynamicDocTypePage), findsOneWidget);
      expect(find.text('Uninstall Home page'), findsWidgets);
      expect(
        await LocalApplicationNavigationCatalog(
          store,
        ).resolveTarget('$_moduleId::$_docTypeName'),
        isNotNull,
      );

      // Use the real owner-authorized lifecycle operation on the shell's
      // store. The standalone composition refreshes catalog targets on resume.
      await tester.runAsync(() => store.uninstall(_moduleId));
      expect(
        await tester.runAsync(
          () => LocalApplicationNavigationCatalog(
            store,
          ).resolveTarget('$_moduleId::$_docTypeName'),
        ),
        isNull,
      );

      // Deliver an actual lifecycle transition, allowing the production
      // observers to perform their SQLite-backed authorization refresh.
      await tester.runAsync(() async {
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
      });
      final details = find.byType(ExtensionDetailsPage, skipOffstage: false);
      final records = find.byType(DynamicDocTypePage, skipOffstage: false);
      final resumeDeadline = Stopwatch()..start();
      while ((details.evaluate().isNotEmpty ||
              records.evaluate().isNotEmpty ||
              find.text('Your workspace').evaluate().isEmpty) &&
          resumeDeadline.elapsed < const Duration(seconds: 8)) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(details, findsNothing);
      expect(records, findsNothing);
      expect(find.text('Uninstall Home page'), findsNothing);
      expect(find.text('Your workspace'), findsOneWidget);
      await openNavigation(tester);
      expect(find.byKey(ValueKey(appSection())), findsNothing);
      expect(find.byKey(ValueKey(appGroupButton())), findsNothing);
      expect(find.byKey(ValueKey(pageSection())), findsNothing);
      expect(
        (await LocalApplicationNavigationCatalog(
          store,
        ).loadEntries()).any((entry) => entry.moduleId == _moduleId),
        isFalse,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
