import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_native_client/src/application_builder/extension_studio_page.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/database/local_command_queue.dart';
import 'package:ventio_native_client/src/platform/applications/local_application_service.dart';

// S044-MAT01, S044-NAV01 and S044-REPORT01. The production ExtensionStudioPage
// composition and store-owned identity are used throughout. Member sessions
// exist only through the internal test seam; no public member admission path is
// introduced by this test.
const _moduleId = 'com.example.s044_navigation_matrix';
const _ownerPassword = 'S044-Matrix-Owner-Password-2026!';
const _allowedMemberPassword = 'S044-Matrix-Allowed-Member-2026!';
const _deniedMemberPassword = 'S044-Matrix-Denied-Member-2026!';
const _extensionOnlyPassword = 'S044-Matrix-Extension-Only-2026!';
const _recordsOnlyPassword = 'S044-Matrix-Records-Only-2026!';
const _noGrantsPassword = 'S044-Matrix-No-Grants-2026!';
const _recordsDeniedPassword = 'S044-Matrix-Records-Denied-2026!';
const _scope = RecordScope(
  organizationId: 'org-one',
  companyId: 'company-one',
  branchId: 'branch-one',
);

Map<String, dynamic> _docType() => {
  'name': 'Asset',
  'moduleId': _moduleId,
  'schemaVersion': 1,
  'kind': 'operational',
  'label': 'Asset',
  'labelKey': 'extension.com_example_s044_navigation_matrix.asset.name',
  'operations': ['read', 'create', 'update'],
  'permissions': {
    'read': 'extension.com_example_s044_navigation_matrix.asset.read',
    'create': 'extension.com_example_s044_navigation_matrix.asset.create',
    'update': 'extension.com_example_s044_navigation_matrix.asset.update',
  },
  'fields': [
    {
      'name': 'name',
      'type': 'text',
      'required': true,
      'maxLength': 80,
      'label': 'Name',
      'labelKey':
          'extension.com_example_s044_navigation_matrix.asset.field.name',
    },
  ],
  'ui': {
    'listColumns': ['name'],
    'formFields': ['name'],
  },
};

Map<String, dynamic> _report() => {
  'id': 'asset_count',
  'docType': 'Asset',
  'label': 'Matrix saved report',
  'labelKey': 'extension.com_example_s044_navigation_matrix.report.asset_count',
  'filters': const <String>[],
  'descending': false,
  'aggregates': [
    {
      'id': 'count',
      'operation': 'count',
      'label': 'Count',
      'labelKey':
          'extension.com_example_s044_navigation_matrix.report.asset_count.count',
    },
  ],
};

Future<void> _waitFor(WidgetTester tester, Finder finder) async {
  for (var attempt = 0; attempt < 300; attempt++) {
    if (finder.evaluate().length == 1) return;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pump(const Duration(milliseconds: 50));
  }
  expect(finder, findsOneWidget);
}

Future<void> _openStudio(WidgetTester tester) async {
  final navigation = find.byKey(const ValueKey('workspace-open-navigation'));
  await _waitFor(tester, navigation);
  await _waitFor(tester, navigation.hitTestable());
  await tester.tap(navigation.hitTestable());
  await tester.pump();

  final studio = find.byKey(const ValueKey('workspace-nav-studio'));
  await _waitFor(tester, studio);
  await _waitFor(tester, studio.hitTestable());
  await tester.tap(studio.hitTestable());
  await tester.pump();
}

void main() {
  setUpAll(sqfliteFfiInit);

  late Directory temporary;
  late LocalExtensionStore store;
  late LocalCommandQueue queue;
  late LocalApplicationService service;
  late String allowedMemberId;
  late String deniedMemberId;
  late String allowedRoleId;
  late String denyRoleId;

  Future<void> authenticateAllowedMember() async {
    await store.internalAuthenticateLocalUser(
      username: 'Local.Matrix.Allowed',
      password: _allowedMemberPassword,
    );
  }

  Future<void> authenticateDeniedMember() async {
    await store.internalAuthenticateLocalUser(
      username: 'Local.Matrix.Denied',
      password: _deniedMemberPassword,
    );
  }

  Widget app() => MaterialApp(
    home: ExtensionStudioPage(
      store: store,
      queue: queue,
      standaloneMode: true,
      scope: _scope,
    ),
  );

  Future<void> openExtensionDetails(WidgetTester tester) async {
    final fixture = find.text('Matrix Report Fixture');
    await _waitFor(tester, fixture);
    await tester.ensureVisible(fixture);
    await _waitFor(tester, fixture.hitTestable());
    await tester.tap(fixture.hitTestable());
    await tester.pump();
    final list = find.byKey(const ValueKey('extension-details-scroll'));
    await _waitFor(tester, list);
    final report = find.text('Matrix saved report');
    if (report.evaluate().isEmpty) {
      await tester.scrollUntilVisible(
        report,
        240,
        scrollable: find
            .descendant(of: list, matching: find.byType(Scrollable))
            .first,
        maxScrolls: 40,
      );
    }
    await _waitFor(tester, report);
  }

  Future<void> runSavedReport(WidgetTester tester) async {
    final runButton = find.byTooltip('Run local report');
    await _waitFor(tester, runButton);
    await tester.ensureVisible(runButton);
    await _waitFor(tester, runButton.hitTestable());
    await tester.runAsync(() => tester.tap(runButton.hitTestable()));
    await tester.pump();
    await _waitFor(tester, find.byType(Dialog));
    await _waitFor(tester, find.byType(DataTable));
    await tester.pumpAndSettle();
  }

  void expectAuthorizedCountResult() {
    final resultTable = find.descendant(
      of: find.byType(Dialog),
      matching: find.byType(DataTable),
    );
    expect(resultTable, findsOneWidget);
    expect(
      find.descendant(of: resultTable, matching: find.text('Count')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: resultTable, matching: find.text('1')),
      findsOneWidget,
    );
  }

  Future<void> openMatrixStudio(
    WidgetTester tester, {
    required bool allowed,
  }) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();

    final studioSection = find.byKey(
      const PageStorageKey('workspace-section-studio'),
    );
    final fixture = find.text('Matrix Report Fixture');

    if (allowed) {
      await _openStudio(tester);
      await _waitFor(tester, studioSection);
      await _waitFor(tester, fixture);
      return;
    }

    final navigation = find.byKey(const ValueKey('workspace-open-navigation'));
    await _waitFor(tester, navigation.hitTestable());
    await tester.tap(navigation.hitTestable());
    await tester.pump();

    final studio = find.byKey(const ValueKey('workspace-nav-studio'));
    await _waitFor(tester, studio.hitTestable());
    final tile = tester.widget<ListTile>(studio);
    expect(tile.onTap, isNotNull);

    // Await the production navigation callback itself. A later Home tap
    // would not establish completion of this particular denied request.
    var completed = false;
    await tester.runAsync(() async {
      final result = Function.apply(tile.onTap!, const []);
      expect(result, isA<Future<void>>());
      await (result as Future<void>).timeout(const Duration(seconds: 15));
      completed = true;
    });
    expect(completed, isTrue);
    await tester.pumpAndSettle();

    expect(studioSection, findsNothing);
    expect(fixture, findsNothing);
    expect(
      find.byType(ExtensionDetailsPage, skipOffstage: false),
      findsNothing,
    );
    expect(
      find.byKey(const PageStorageKey('workspace-section-home')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  }

  setUp(() async {
    temporary = await Directory.systemTemp.createTemp('ventio_s044_matrix_');
    store = await LocalExtensionStore.open(
      factory: databaseFactoryFfiNoIsolate,
      path: '${temporary.path}${Platform.pathSeparator}workspace.sqlite3',
    );
    queue = await LocalCommandQueue.open(
      factory: databaseFactoryFfiNoIsolate,
      path: '${temporary.path}${Platform.pathSeparator}commands.sqlite3',
    );
    service = LocalApplicationService(store);
    await store.createLocalWorkspace(
      workspaceName: 'S044 navigation matrix workspace',
      ownerDisplayName: 'Workspace Owner',
      username: 'workspace-owner',
      password: _ownerPassword,
    );
    final allowed = await store.createLocalUser(
      username: 'Local.Matrix.Allowed',
      displayName: 'Allowed Report Member',
      password: _allowedMemberPassword,
    );
    final denied = await store.createLocalUser(
      username: 'Local.Matrix.Denied',
      displayName: 'Denied Report Member',
      password: _deniedMemberPassword,
    );
    allowedMemberId = allowed.userId;
    deniedMemberId = denied.userId;
    final allowedRole = await store.createLocalRole(
      name: 'S044 Local Report Reader',
    );
    final denialRole = await store.createLocalRole(
      name: 'S044 Local Report Denial',
    );
    allowedRoleId = allowedRole.roleId;
    denyRoleId = denialRole.roleId;
    await store.assignLocalRole(userId: allowedMemberId, roleId: allowedRoleId);
    await store.assignLocalRole(userId: deniedMemberId, roleId: allowedRoleId);
    await store.assignLocalRole(userId: deniedMemberId, roleId: denyRoleId);
    for (final key in ['platform.extensions.read', 'platform.records.read']) {
      await store.setLocalRolePermission(
        roleId: allowedRoleId,
        permission: key,
        effect: LocalPermissionEffect.allow,
      );
    }
    await store.setLocalRolePermission(
      roleId: denyRoleId,
      permission: 'platform.extensions.read',
      effect: LocalPermissionEffect.deny,
    );

    await store.createExtension(
      moduleId: _moduleId,
      displayName: 'Matrix Report Fixture',
      description: 'Synthetic role-matrix fixture.',
    );
    await store.saveDocType(_docType());
    await store.saveReportDefinition(moduleId: _moduleId, metadata: _report());
    await store.activate(_moduleId);
    await store.setLocalRecordPolicy(
      roleId: allowedRoleId,
      moduleId: _moduleId,
      docTypeName: 'Asset',
      operation: 'read',
      effect: 'ALLOW',
      predicate: const {'op': 'true'},
    );
    await store.createRecord(
      moduleId: _moduleId,
      docTypeName: 'Asset',
      recordId: 'asset-one',
      scope: _scope,
      values: const {'name': 'S044-MATRIX-PRIVATE-SENTINEL'},
    );
  });

  tearDown(() async {
    store.signOutLocalOwner();
    await queue.close();
    await store.close();
    await temporary.delete(recursive: true);
  });

  testWidgets(
    'S044-MAT01 owner reaches Extension Studio and runs the saved report',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 1600);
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
      await tester.pumpAndSettle();

      await _openStudio(tester);
      await openExtensionDetails(tester);
      expect(find.text('Matrix saved report'), findsOneWidget);
      await runSavedReport(tester);

      expect(find.textContaining('1 records'), findsOneWidget);
      expectAuthorizedCountResult();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'S044-MAT01 explicitly granted member reaches Studio and saved report',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      // This test-only seam does not add a public member login or route.
      await tester.runAsync(authenticateAllowedMember);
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
      await tester.pumpAndSettle();

      await _openStudio(tester);
      await openExtensionDetails(tester);
      expect(find.text('Matrix saved report'), findsOneWidget);
      await runSavedReport(tester);

      expect(find.textContaining('1 records'), findsOneWidget);
      expectAuthorizedCountResult();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'S044-MAT01 anonymous and explicit DENY cannot reach Studio or saved report',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      store.signOutLocalOwner();
      await openMatrixStudio(tester, allowed: false);
      expect(find.text('Matrix Report Fixture'), findsNothing);
      await tester.runAsync(() async {
        await expectLater(
          service.runLocalReport(
            moduleId: _moduleId,
            reportId: 'asset_count',
            scope: _scope,
          ),
          throwsA(
            isA<ExtensionStoreException>().having(
              (failure) => failure.code,
              'code',
              'LOCAL_AUTH_REQUIRED',
            ),
          ),
        );
      });

      await tester.runAsync(authenticateDeniedMember);
      await openMatrixStudio(tester, allowed: false);
      expect(find.text('Matrix Report Fixture'), findsNothing);
      await tester.runAsync(() async {
        await expectLater(
          service.runLocalReport(
            moduleId: _moduleId,
            reportId: 'asset_count',
            scope: _scope,
          ),
          throwsA(
            isA<ExtensionStoreException>().having(
              (failure) => failure.code,
              'code',
              'LOCAL_PERMISSION_DENIED',
            ),
          ),
        );
      });
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'S044-MAT01 member operation-grant matrix denies each missing read key',
    (tester) async {
      // Authored as source only; D-005 keeps this definition NOT_RUN.
      tester.view.physicalSize = const Size(1280, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final (
        extensionOnly,
        recordsOnly,
        noGrants,
        recordsDenied,
      ) = (await tester.runAsync(() async {
        final extensionOnly = await store.createLocalUser(
          username: 'Local.Matrix.ExtensionOnly',
          displayName: 'Extension Read Only',
          password: _extensionOnlyPassword,
        );
        final extensionOnlyRole = await store.createLocalRole(
          name: 'S044 Extension Read Only',
        );
        await store.assignLocalRole(
          userId: extensionOnly.userId,
          roleId: extensionOnlyRole.roleId,
        );
        await store.setLocalRolePermission(
          roleId: extensionOnlyRole.roleId,
          permission: 'platform.extensions.read',
          effect: LocalPermissionEffect.allow,
        );

        final recordsOnly = await store.createLocalUser(
          username: 'Local.Matrix.RecordsOnly',
          displayName: 'Records Read Only',
          password: _recordsOnlyPassword,
        );
        final recordsOnlyRole = await store.createLocalRole(
          name: 'S044 Records Read Only',
        );
        await store.assignLocalRole(
          userId: recordsOnly.userId,
          roleId: recordsOnlyRole.roleId,
        );
        await store.setLocalRolePermission(
          roleId: recordsOnlyRole.roleId,
          permission: 'platform.records.read',
          effect: LocalPermissionEffect.allow,
        );

        final noGrants = await store.createLocalUser(
          username: 'Local.Matrix.NoGrants',
          displayName: 'No Operation Grants',
          password: _noGrantsPassword,
        );

        final recordsDenied = await store.createLocalUser(
          username: 'Local.Matrix.RecordsDenied',
          displayName: 'Records Read Explicitly Denied',
          password: _recordsDeniedPassword,
        );
        final recordsDenyRole = await store.createLocalRole(
          name: 'S044 Records Read Denial',
        );
        await store.assignLocalRole(
          userId: recordsDenied.userId,
          roleId: allowedRoleId,
        );
        await store.assignLocalRole(
          userId: recordsDenied.userId,
          roleId: recordsDenyRole.roleId,
        );
        await store.setLocalRolePermission(
          roleId: recordsDenyRole.roleId,
          permission: 'platform.records.read',
          effect: LocalPermissionEffect.deny,
        );
        return (extensionOnly, recordsOnly, noGrants, recordsDenied);
      }))!;

      // Extension read alone is sufficient to enter the page, but not to run
      // the report. The callable report boundary still requires records.read.
      await tester.runAsync(() async {
        await store.internalAuthenticateLocalUser(
          username: extensionOnly.username,
          password: _extensionOnlyPassword,
        );
      });
      await openMatrixStudio(tester, allowed: true);
      expect(find.text('Matrix Report Fixture'), findsOneWidget);
      await tester.runAsync(() async {
        await expectLater(
          service.runLocalReport(
            moduleId: _moduleId,
            reportId: 'asset_count',
            scope: _scope,
          ),
          throwsA(
            isA<ExtensionStoreException>().having(
              (failure) => failure.code,
              'code',
              'LOCAL_PERMISSION_DENIED',
            ),
          ),
        );
      });

      // records.read alone cannot reveal application/report availability.
      store.signOutLocalOwner();
      await tester.runAsync(() async {
        await store.internalAuthenticateLocalUser(
          username: recordsOnly.username,
          password: _recordsOnlyPassword,
        );
      });
      await openMatrixStudio(tester, allowed: false);
      expect(find.text('Matrix Report Fixture'), findsNothing);
      await tester.runAsync(() async {
        await expectLater(
          service.runLocalReport(
            moduleId: _moduleId,
            reportId: 'asset_count',
            scope: _scope,
          ),
          throwsA(
            isA<ExtensionStoreException>().having(
              (failure) => failure.code,
              'code',
              'LOCAL_PERMISSION_DENIED',
            ),
          ),
        );
      });

      // An explicit records.read DENY overrides the same key's ALLOW while
      // extensions.read still permits the page. The report API returns only
      // a generic denial and no report ID or row-value sentinel.
      store.signOutLocalOwner();
      await tester.runAsync(() async {
        await store.internalAuthenticateLocalUser(
          username: recordsDenied.username,
          password: _recordsDeniedPassword,
        );
      });
      await openMatrixStudio(tester, allowed: true);
      expect(find.text('Matrix Report Fixture'), findsOneWidget);
      await tester.runAsync(() async {
        await expectLater(
          service.runLocalReport(
            moduleId: _moduleId,
            reportId: 'asset_count',
            scope: _scope,
          ),
          throwsA(
            isA<ExtensionStoreException>()
                .having(
                  (failure) => failure.code,
                  'code',
                  'LOCAL_PERMISSION_DENIED',
                )
                .having(
                  (failure) => failure.toString(),
                  'sanitized failure',
                  allOf(
                    isNot(contains('asset_count')),
                    isNot(contains('S044-MATRIX-PRIVATE-SENTINEL')),
                  ),
                ),
          ),
        );
      });

      // The default member role has no operation grants. Missing policy stays
      // denied at both presentation and service boundaries.
      store.signOutLocalOwner();
      await tester.runAsync(() async {
        await store.internalAuthenticateLocalUser(
          username: noGrants.username,
          password: _noGrantsPassword,
        );
      });
      await openMatrixStudio(tester, allowed: false);
      expect(find.text('Matrix Report Fixture'), findsNothing);
      await tester.runAsync(() async {
        await expectLater(
          service.runLocalReport(
            moduleId: _moduleId,
            reportId: 'asset_count',
            scope: _scope,
          ),
          throwsA(
            isA<ExtensionStoreException>().having(
              (failure) => failure.code,
              'code',
              'LOCAL_PERMISSION_DENIED',
            ),
          ),
        );
      });
      expect(tester.takeException(), isNull);
    },
  );
}
