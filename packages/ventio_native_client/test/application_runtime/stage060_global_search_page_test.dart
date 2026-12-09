import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_builder/extension_studio_page.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/application_runtime/dynamic_record_details_page.dart';
import 'package:ventio_native_client/src/application_runtime/local_global_search_page.dart';
import 'package:ventio_native_client/src/database/local_command_queue.dart';
import 'package:ventio_native_client/src/platform/applications/local_application_service.dart';

const _moduleId = 'com.example.s060_search_page';
const _ownerPassword = 'S060-Search-Page-Owner-Password-2026!';
const _memberPassword = 'S060-Search-Page-Member-Password-2026!';
const _scope = RecordScope(
  organizationId: 's060-page-org',
  companyId: 's060-page-company',
  branchId: 's060-page-branch',
);

Map<String, dynamic> _docType() => {
  'name': 'Item',
  'moduleId': _moduleId,
  'schemaVersion': 1,
  'kind': 'operational',
  'label': 'Item',
  'labelKey': 'extension.com_example_s060_search_page.item.label',
  'operations': ['read', 'create', 'update', 'delete'],
  'permissions': {
    'read': 'extension.com_example_s060_search_page.item.read',
    'create': 'extension.com_example_s060_search_page.item.create',
    'update': 'extension.com_example_s060_search_page.item.update',
    'delete': 'extension.com_example_s060_search_page.item.delete',
  },
  'fields': [
    {
      'name': 'title',
      'type': 'text',
      'required': true,
      'maxLength': 120,
      'label': 'Title',
      'labelKey': 'extension.com_example_s060_search_page.item.title',
    },
  ],
  'ui': {
    'listColumns': ['title'],
    'formFields': ['title'],
    'detailFields': ['title'],
    'pageTitle': 'Search Items',
    'pageTitleKey': 'extension.com_example_s060_search_page.item.page_title',
    'pageIcon': 'list',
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

  setUp(() async {
    temporary = await Directory.systemTemp.createTemp('ventio_s060_page_');
    databasePath =
        '${temporary.path}${Platform.pathSeparator}workspace.sqlite3';
    store = await LocalExtensionStore.open(
      factory: databaseFactoryFfiNoIsolate,
      path: databasePath,
      enforceLocalIdentity: true,
      singleInstance: false,
    );
    queue = await LocalCommandQueue.open(
      factory: databaseFactoryFfiNoIsolate,
      path: '${temporary.path}${Platform.pathSeparator}commands.sqlite3',
    );
    await store.createLocalWorkspace(
      workspaceName: 'S060 search page workspace',
      ownerDisplayName: 'Workspace Owner',
      username: 'workspace-owner',
      password: _ownerPassword,
    );
    await store.createExtension(
      moduleId: _moduleId,
      displayName: 'Search Page App',
      description: 'Synthetic S060 typed result route fixture.',
    );
    await store.saveDocType(_docType());
    final exported = await store.exportLocalPackage(_moduleId);
    final manifest = Map<String, dynamic>.from(exported['manifest'] as Map)
      ..['entryPoints'] = const ['Item'];
    await store.remove(_moduleId);
    await store.installLocalPackage(_seal({...exported, 'manifest': manifest}));
    await store.activate(_moduleId);
    await store.createRecord(
      moduleId: _moduleId,
      docTypeName: 'Item',
      recordId: 'needle-item',
      scope: _scope,
      values: {'title': 'Typed search result'},
    );
  });

  tearDown(() async {
    store.signOutLocalOwner();
    await queue.close();
    await store.close();
    await temporary.delete(recursive: true);
  });

  Future<void> openNavigation(WidgetTester tester) async {
    final header = find.byKey(const ValueKey('workspace-sidebar-header'));
    if (header.hitTestable().evaluate().isEmpty) {
      await tester.tap(find.byKey(const ValueKey('workspace-open-navigation')));
      await tester.pumpAndSettle();
    }
    expect(header.hitTestable(), findsOneWidget);
  }

  Future<void> pumpUntilFound(
    WidgetTester tester,
    Finder expected, {
    required String phase,
    Finder? terminalError,
  }) async {
    const attempts = 40;
    const interval = Duration(milliseconds: 25);
    for (var attempt = 0; attempt < attempts; attempt++) {
      await tester.runAsync(() => Future<void>.delayed(interval));
      await tester.pump();
      if (expected.evaluate().isNotEmpty) return;
      if (terminalError?.evaluate().isNotEmpty ?? false) {
        fail(
          '$phase stopped at its terminal error before the expected widget appeared.',
        );
      }
    }
    fail(
      '$phase did not show the expected widget within '
      '${attempts * interval.inMilliseconds} ms.',
    );
  }

  testWidgets(
    'S060-NAV01 standalone workspace exposes its guarded global search entry',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 1500);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          home: ExtensionStudioPage(
            store: store,
            queue: queue,
            standaloneMode: true,
            scope: _scope,
          ),
        ),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pumpAndSettle();

      await openNavigation(tester);
      final searchNavigation =
          find.byKey(const ValueKey('workspace-nav-global-search'));
      expect(searchNavigation, findsOneWidget);
      await tester.tap(searchNavigation);
      final query = find.byKey(const ValueKey('s060-global-search-query'));
      await pumpUntilFound(
        tester,
        query,
        phase: 'S060-REOPEN01 reopened search form',
      );
      expect(query, findsOneWidget);
      await tester.enterText(query, 'typed search');
      await tester.tap(
        find.byKey(const ValueKey('s060-global-search-submit')),
      );
      final result = find.byKey(
        const ValueKey(
          's060-search-result:$_moduleId::Item::needle-item',
        ),
      );
      await pumpUntilFound(
        tester,
        result,
        phase: 'S060-NAV01 search',
        terminalError: find.byKey(const ValueKey('s060-search-error')),
      );
      await tester.pumpAndSettle();
      expect(result, findsOneWidget);
      expect(find.text('Typed search result'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'S060-LINK01 search result opens a current authorized typed record route',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: LocalGlobalSearchPage(
            store: store,
            applicationService: LocalApplicationService(store),
            scope: _scope,
            attachmentServiceFactory: (_) async {
              throw StateError('Attachments are outside this route test.');
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      final query = find.byKey(const ValueKey('s060-global-search-query'));
      await tester.enterText(query, 'typed search');
      await tester.tap(
        find.byKey(const ValueKey('s060-global-search-submit')),
      );
      final result = find.byKey(
        const ValueKey(
          's060-search-result:$_moduleId::Item::needle-item',
        ),
      );
      await pumpUntilFound(
        tester,
        result,
        phase: 'S060-LINK01 search',
        terminalError: find.byKey(const ValueKey('s060-search-error')),
      );
      await tester.pumpAndSettle();
      expect(result, findsOneWidget);
      await tester.tap(result);
      await pumpUntilFound(
        tester,
        find.byType(DynamicRecordDetailsPage),
        phase: 'S060-LINK01 open result',
      );
      await tester.pumpAndSettle();
      expect(find.byType(DynamicRecordDetailsPage), findsOneWidget);
      expect(find.text('Typed search result'), findsWidgets);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'S060-REOPEN01 reopened search rebuilds results and rechecks current permissions',
    (tester) async {
      await tester.runAsync(() async {
        final member = await store.createLocalUser(
          username: 's060-page-member',
          displayName: 'S060 Search Page Member',
          password: _memberPassword,
        );
        final role = await store.createLocalRole(
          name: 'S060 Page Search Reader',
        );
        await store.assignLocalRole(userId: member.userId, roleId: role.roleId);
        await store.setLocalRolePermission(
          roleId: role.roleId,
          permission: 'platform.extensions.read',
          effect: LocalPermissionEffect.allow,
        );

        store.signOutLocalOwner();
        await store.close();
        store = await LocalExtensionStore.open(
          factory: databaseFactoryFfiNoIsolate,
          path: databasePath,
          enforceLocalIdentity: true,
          singleInstance: false,
        );
        await store.authenticateLocalOwner(
          username: 'workspace-owner',
          password: _ownerPassword,
        );
      });

      await tester.pumpWidget(
        MaterialApp(
          home: LocalGlobalSearchPage(
            store: store,
            applicationService: LocalApplicationService(store),
            scope: _scope,
            attachmentServiceFactory: (_) async {
              throw StateError('Attachments are outside this route test.');
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      final query = find.byKey(const ValueKey('s060-global-search-query'));
      await tester.enterText(query, 'typed search');
      await tester.tap(
        find.byKey(const ValueKey('s060-global-search-submit')),
      );
      final result = find.byKey(
        const ValueKey(
          's060-search-result:$_moduleId::Item::needle-item',
        ),
      );
      await pumpUntilFound(
        tester,
        result,
        phase: 'S060-REOPEN01 reopened search',
        terminalError: find.byKey(const ValueKey('s060-search-error')),
      );
      await tester.pump();
      expect(result, findsOneWidget);

      await tester.runAsync(() async {
        store.signOutLocalOwner();
        await store.internalAuthenticateLocalUser(
          username: 's060-page-member',
          password: _memberPassword,
        );
      });
      await tester.tap(result);
      const revokedMessage =
          'The result is no longer available under the current policy.';
      await pumpUntilFound(
        tester,
        find.text(revokedMessage),
        phase: 'S060-REOPEN01 revoked result open',
      );
      expect(find.byType(DynamicRecordDetailsPage), findsNothing);
      expect(find.text(revokedMessage), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
