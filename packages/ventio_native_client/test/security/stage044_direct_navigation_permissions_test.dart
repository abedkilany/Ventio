import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_native_client/src/application_builder/extension_details_page.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/identity/local_identity_repository.dart';
import 'package:ventio_native_client/src/local_data/local_store_transaction.dart';
import 'package:ventio_native_client/src/platform/navigation/unified_workspace_shell.dart';
import 'package:ventio_native_client/src/records/local_record_field_permissions_repository.dart';
import 'package:ventio_native_client/src/schema/local_schema_repository.dart';

// S044-NAV01, S044-DEEP01, S044-CACHE01 and S044-REVOKE01. Security checks
// use the store-owned authenticated identity and the existing L-011 key. Direct
// routes intentionally bypass the menu and exercise the page/service boundary.
const _moduleId = 'com.example.s044_navigation';
const _ownerPassword = 'S044-Navigation-Owner-Password-2026!';
const _memberPassword = 'S044-Navigation-Member-Password-2026!';
const _scope = RecordScope(
  organizationId: 'org-one',
  companyId: 'company-one',
  branchId: 'branch-one',
);

Map<String, dynamic> _assetDocType() => {
  'name': 'Asset',
  'moduleId': _moduleId,
  'schemaVersion': 1,
  'kind': 'operational',
  'label': 'Asset',
  'labelKey': 'extension.com_example_s044_navigation.asset.name',
  'operations': ['read', 'create', 'update'],
  'permissions': {
    'read': 'extension.com_example_s044_navigation.asset.read',
    'create': 'extension.com_example_s044_navigation.asset.create',
    'update': 'extension.com_example_s044_navigation.asset.update',
  },
  'fields': [
    {
      'name': 'name',
      'type': 'text',
      'required': true,
      'maxLength': 120,
      'label': 'Name',
      'labelKey': 'extension.com_example_s044_navigation.asset.field.name',
    },
    {
      'name': 'amount',
      'type': 'integer',
      'required': true,
      'label': 'Amount',
      'labelKey': 'extension.com_example_s044_navigation.asset.field.amount',
    },
  ],
  'ui': {
    'listColumns': ['name'],
    'formFields': ['name', 'amount'],
  },
};

Map<String, dynamic> _report() => {
  'id': 'asset_summary',
  'docType': 'Asset',
  'label': 'S044 report result',
  'labelKey': 'extension.com_example_s044_navigation.report.asset_summary',
  'filters': const <String>[],
  'groupBy': 'name',
  'sortBy': 'name',
  'descending': false,
  'aggregates': [
    {
      'id': 'total',
      'operation': 'sum',
      'field': 'amount',
      'label': 'Total',
      'labelKey':
          'extension.com_example_s044_navigation.report.asset_summary.total',
    },
  ],
};

class _StoreShellHarness extends StatelessWidget {
  const _StoreShellHarness({
    required this.store,
    required this.navigatorKey,
    this.includeStudio = true,
    this.onStudioAuthorizationRejected,
  });

  final LocalExtensionStore store;
  final GlobalKey<NavigatorState> navigatorKey;
  final bool includeStudio;
  final void Function(Object error)? onStudioAuthorizationRejected;

  @override
  Widget build(BuildContext context) {
    final session = store.authenticatedLocalSession;
    final authorizationRevision = session == null
        ? 'anonymous'
        : '${session.workspaceId}:${session.userId}';
    return MaterialApp(
      home: VentioWorkspaceShell(
        navigatorKey: navigatorKey,
        authorizationRevision: authorizationRevision,
        authorizeSection: (sectionId) async {
          if (sectionId == 'studio' || sectionId == 'applications') {
            try {
              await store.requireLocalPermission('platform.extensions.read');
            } catch (error) {
              if (sectionId == 'studio') {
                onStudioAuthorizationRejected?.call(error);
              }
              rethrow;
            }
          }
        },
        connectionLabel: 'Local workspace',
        connectionIcon: Icons.home_outlined,
        onRefresh: () {},
        sections: [
          VentioWorkspaceSection(
            id: 'home',
            label: 'Home',
            icon: Icons.home_outlined,
            builder: (context) => Column(
              children: [
                const Text('Safe workspace home'),
                TextButton(
                  onPressed: () =>
                      VentioWorkspaceShell.selectSection(context, 'studio'),
                  child: const Text('Open protected section directly'),
                ),
                TextButton(
                  onPressed: () => VentioWorkspaceShell.selectSection(
                    context,
                    'removed-studio',
                  ),
                  child: const Text('Open removed section directly'),
                ),
              ],
            ),
          ),
          if (includeStudio)
            VentioWorkspaceSection(
              id: 'studio',
              label: 'Extension Studio',
              icon: Icons.extension_outlined,
              builder: (_) => const Text('Protected studio section'),
            ),
        ],
      ),
    );
  }
}

void main() {
  setUpAll(sqfliteFfiInit);

  late Directory temporary;
  late String databasePath;
  late LocalExtensionStore store;
  late DateTime now;
  late List<LocalExtensionStore> additionalStores;
  late String memberUsername;
  late String memberUserId;
  late GlobalKey<NavigatorState> navigatorKey;

  Future<void> authenticateMember() async {
    await store.internalAuthenticateLocalUser(
      username: memberUsername,
      password: _memberPassword,
    );
  }

  Widget app({LocalExtensionStore? activeStore, bool includeStudio = true}) =>
      _StoreShellHarness(
        store: activeStore ?? store,
        navigatorKey: navigatorKey,
        includeStudio: includeStudio,
      );

  Future<void> waitForGap044(
    WidgetTester tester,
    bool Function() ready,
    String reason,
  ) async {
    for (var attempt = 0; attempt < 200; attempt++) {
      if (ready()) return;
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(ready(), isTrue, reason: reason);
  }

  Future<void> revealReportAction(WidgetTester tester) async {
    final list = find.byKey(const ValueKey('extension-details-scroll'));
    await waitForGap044(
      tester,
      () => list.evaluate().length == 1,
      'Extension details must load before scrolling',
    );
    final runButton = find.byTooltip('Run local report');
    if (runButton.evaluate().isEmpty) {
      await tester.scrollUntilVisible(
        runButton,
        240,
        scrollable: find
            .descendant(of: list, matching: find.byType(Scrollable))
            .first,
        maxScrolls: 40,
      );
    }
    await tester.ensureVisible(runButton);
    await tester.pump();
  }

  Future<void> openProtectedReport(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pump();
    navigatorKey.currentState!.push<void>(
      MaterialPageRoute<void>(
        builder: (_) => ExtensionDetailsPage(
          store: store,
          moduleId: _moduleId,
          scope: _scope,
        ),
      ),
    );
    await tester.pump();
    await revealReportAction(tester);
    final runButton = find.byTooltip('Run local report');
    await waitForGap044(
      tester,
      () => runButton.evaluate().length == 1,
      'Report action readiness',
    );
    await tester.ensureVisible(runButton);
    await waitForGap044(
      tester,
      () => runButton.hitTestable().evaluate().length == 1,
      'Report action visibility',
    );
    await tester.runAsync(() => tester.tap(runButton.hitTestable()));
    await tester.pump();
    await waitForGap044(
      tester,
      () =>
          find.byType(Dialog).evaluate().length == 1 &&
          find.textContaining('S044-PRIVATE-REPORT-RESULT').evaluate().length ==
              1,
      'Authorized report result readiness',
    );
  }

  Future<void> waitForProtectedRouteClear(WidgetTester tester) async {
    await waitForGap044(
      tester,
      () =>
          find.text('Safe workspace home').evaluate().length == 1 &&
          !navigatorKey.currentState!.canPop() &&
          find.byType(AlertDialog, skipOffstage: false).evaluate().isEmpty &&
          find.byType(Dialog, skipOffstage: false).evaluate().isEmpty &&
          find
              .byType(ExtensionDetailsPage, skipOffstage: false)
              .evaluate()
              .isEmpty,
      'Protected report and page must clear',
    );
  }

  setUp(() async {
    temporary = await Directory.systemTemp.createTemp('ventio_s044_nav_');
    databasePath =
        '${temporary.path}${Platform.pathSeparator}workspace.sqlite3';
    now = DateTime.utc(2026, 12, 2, 10);
    additionalStores = [];
    navigatorKey = GlobalKey<NavigatorState>();
    store = await LocalExtensionStore.open(
      factory: databaseFactoryFfiNoIsolate,
      path: databasePath,
      clock: () => now,
    );
    await store.createLocalWorkspace(
      workspaceName: 'S044 navigation workspace',
      ownerDisplayName: 'Workspace Owner',
      username: 'workspace-owner',
      password: _ownerPassword,
    );
    final member = await store.createLocalUser(
      username: 'Local.Navigation.Member',
      displayName: 'Navigation Member',
      password: _memberPassword,
    );
    memberUsername = member.username;
    memberUserId = member.userId;
    await store.createExtension(
      moduleId: _moduleId,
      displayName: 'S044 Protected Application',
      description: 'S044-PROTECTED-DESCRIPTION',
    );
    await store.saveDocType(_assetDocType());
    await store.saveReportDefinition(moduleId: _moduleId, metadata: _report());
    await store.activate(_moduleId);
    await store.createRecord(
      moduleId: _moduleId,
      docTypeName: 'Asset',
      recordId: 'asset-one',
      scope: _scope,
      values: const {'name': 'S044-PRIVATE-REPORT-RESULT', 'amount': 37},
    );
  });

  tearDown(() async {
    store.signOutLocalOwner();
    for (final additionalStore in additionalStores) {
      additionalStore.signOutLocalOwner();
      await additionalStore.close();
    }
    await store.close();
    await temporary.delete(recursive: true);
  });

  testWidgets(
    'S044-NAV01 and S044-DEEP01 denied member cannot bypass section or page gates',
    (tester) async {
      await tester.runAsync(authenticateMember);
      Object? sectionDenial;

      Future<void> waitFor(bool Function() ready) async {
        for (var attempt = 0; attempt < 300; attempt++) {
          if (ready()) return;
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 50)),
          );
          await tester.pump(const Duration(milliseconds: 50));
        }
        expect(ready(), isTrue, reason: 'Authorization did not complete');
      }

      await tester.pumpWidget(
        _StoreShellHarness(
          store: store,
          navigatorKey: navigatorKey,
          onStudioAuthorizationRejected: (error) {
            sectionDenial = error;
          },
        ),
      );
      expect(find.text('Safe workspace home'), findsOneWidget);

      // A direct section request bypasses menu visibility but still reaches the
      // real store-owned platform.extensions.read check before selection.
      await tester.tap(find.text('Open protected section directly'));
      await tester.pump();
      await waitFor(() => sectionDenial != null);
      expect(
        sectionDenial,
        isA<ExtensionStoreException>().having(
          (error) => error.code,
          'code',
          'LOCAL_PERMISSION_DENIED',
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Safe workspace home'), findsOneWidget);
      expect(find.text('Protected studio section'), findsNothing);

      // A direct MaterialPageRoute bypasses the section callback as well. The
      // concrete page must recheck through LocalApplicationService on entry.
      navigatorKey.currentState!.push<void>(
        MaterialPageRoute<void>(
          builder: (_) => ExtensionDetailsPage(
            store: store,
            moduleId: _moduleId,
            scope: _scope,
          ),
        ),
      );

      expect(navigatorKey.currentState!.canPop(), isTrue);
      await tester.pump();

      await waitFor(
        () =>
            !navigatorKey.currentState!.canPop() &&
            find
                .byType(ExtensionDetailsPage, skipOffstage: false)
                .evaluate()
                .isEmpty,
      );

      await tester.pumpAndSettle();
      expect(find.text('Safe workspace home'), findsOneWidget);
      expect(find.text('S044 Protected Application'), findsNothing);
      expect(find.text('S044-PROTECTED-DESCRIPTION'), findsNothing);
      expect(find.textContaining('S044-PRIVATE-REPORT-RESULT'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'S044-CACHE01 and S044-REVOKE01 session change clears report and page state',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      Future<void> waitFor(bool Function() ready) async {
        for (var attempt = 0; attempt < 300; attempt++) {
          if (ready()) return;
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 50)),
          );
          await tester.pump(const Duration(milliseconds: 50));
        }
        expect(ready(), isTrue, reason: 'Protected UI readiness timed out');
      }

      await tester.pumpWidget(app());

      navigatorKey.currentState!.push<void>(
        MaterialPageRoute<void>(
          builder: (_) => ExtensionDetailsPage(
            store: store,
            moduleId: _moduleId,
            scope: _scope,
          ),
        ),
      );
      await tester.pump();

      await revealReportAction(tester);
      final runButton = find.byTooltip('Run local report');
      await waitFor(() => runButton.evaluate().length == 1);
      expect(find.text('S044 Protected Application'), findsWidgets);

      await tester.ensureVisible(runButton);
      await waitFor(() => runButton.hitTestable().evaluate().length == 1);
      await tester.runAsync(() => tester.tap(runButton.hitTestable()));
      await tester.pump();

      final result = find.textContaining('S044-PRIVATE-REPORT-RESULT');
      await waitFor(() => result.evaluate().length == 1);
      await tester.pumpAndSettle();

      expect(find.byType(Dialog), findsOneWidget);
      expect(result, findsOneWidget);

      // The same store-owned identity authenticates a real member session with
      // no report/page grant. A changed revision must clear the nested dialog
      // and protected page, not retain data behind a now-denied route.
      await tester.runAsync(authenticateMember);
      expect(store.authenticatedLocalSession?.userId, memberUserId);

      await tester.pumpWidget(app());

      await waitFor(
        () =>
            !navigatorKey.currentState!.canPop() &&
            find
                .byType(ExtensionDetailsPage, skipOffstage: false)
                .evaluate()
                .isEmpty &&
            find.byType(AlertDialog, skipOffstage: false).evaluate().isEmpty &&
            find.byType(Dialog, skipOffstage: false).evaluate().isEmpty,
      );

      await tester.pumpAndSettle();

      expect(find.text('Safe workspace home'), findsOneWidget);
      expect(find.text('S044 Protected Application'), findsNothing);
      expect(find.text('S044-PROTECTED-DESCRIPTION'), findsNothing);
      expect(find.textContaining('S044-PRIVATE-REPORT-RESULT'), findsNothing);
      expect(navigatorKey.currentState!.canPop(), isFalse);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'S044-REVOKE01 clears an open saved report after same-member records.read revocation on resume',
    (tester) async {
      // Execute real SQLite work outside the widget fake clock.
      final roleId = (await tester.runAsync(() async {
        final role = await store.createLocalRole(
          name: 'S044 Live Report Reader',
        );
        await store.assignLocalRole(userId: memberUserId, roleId: role.roleId);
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
        await store.setLocalRecordPolicy(
          roleId: role.roleId,
          moduleId: _moduleId,
          docTypeName: 'Asset',
          operation: 'read',
          effect: 'ALLOW',
          predicate: const {'op': 'true'},
        );

        // Grant only the report's projected fields through a separate verified
        // owner identity over the same workspace database. Report execution
        // below still uses the original store-owned member identity.
        final policyDatabase = await databaseFactoryFfiNoIsolate.openDatabase(
          databasePath,
          options: OpenDatabaseOptions(singleInstance: false),
        );
        final policyTransactions = LocalStoreTransactionCoordinator(
          policyDatabase,
          databasePath,
        );
        final policyOwnerIdentity = LocalIdentityRepository(
          transactions: policyTransactions,
          enforceIdentity: true,
          clock: () => DateTime.utc(2026, 12, 2),
        );
        try {
          await policyOwnerIdentity.authenticateLocalOwner(
            username: 'workspace-owner',
            password: _ownerPassword,
          );
          final fieldPolicies = LocalRecordFieldPermissionsRepository(
            transactions: policyTransactions,
            identity: policyOwnerIdentity,
            schema: LocalSchemaRepository(
              transactions: policyTransactions,
              identity: policyOwnerIdentity,
            ),
          );
          for (final field in ['name', 'amount']) {
            await fieldPolicies.setPolicy(
              roleId: role.roleId,
              moduleId: _moduleId,
              docTypeName: 'Asset',
              fieldPath: field,
              operation: 'read',
              effect: 'ALLOW',
            );
          }
        } finally {
          policyOwnerIdentity.signOutLocalOwner();
          await policyTransactions.close();
        }

        await authenticateMember();
        return role.roleId;
      }))!;
      expect(store.authenticatedLocalSession?.userId, memberUserId);
      tester.view.physicalSize = const Size(1280, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      Future<void> waitFor(bool Function() ready, String reason) async {
        for (var attempt = 0; attempt < 200; attempt++) {
          if (ready()) return;
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 50)),
          );
          await tester.pump(const Duration(milliseconds: 50));
        }
        expect(ready(), isTrue, reason: reason);
      }

      await tester.pumpWidget(app());
      navigatorKey.currentState!.push<void>(
        MaterialPageRoute<void>(
          builder: (_) => ExtensionDetailsPage(
            store: store,
            moduleId: _moduleId,
            scope: _scope,
          ),
        ),
      );
      await tester.pump();
      await revealReportAction(tester);
      final runButton = find.byTooltip('Run local report');
      await waitFor(
        () => runButton.evaluate().length == 1,
        'Report action readiness',
      );
      await tester.ensureVisible(runButton);
      await waitFor(
        () => runButton.hitTestable().evaluate().length == 1,
        'Report action visibility',
      );
      await tester.runAsync(() => tester.tap(runButton.hitTestable()));
      await tester.pump();
      await waitFor(
        () =>
            find
                .textContaining('S044-PRIVATE-REPORT-RESULT')
                .evaluate()
                .length ==
            1,
        'Authorized report result readiness',
      );
      expect(find.byType(Dialog), findsOneWidget);
      expect(find.textContaining('S044-PRIVATE-REPORT-RESULT'), findsOneWidget);

      // A second real store verifies the owner credentials and removes the
      // live grant without replacing the original member session.
      await tester.runAsync(() async {
        final ownerStore = await LocalExtensionStore.open(
          factory: databaseFactoryFfiNoIsolate,
          path: databasePath,
          singleInstance: false,
        );
        try {
          await ownerStore.authenticateLocalOwner(
            username: 'workspace-owner',
            password: _ownerPassword,
          );
          await ownerStore.removeLocalRolePermission(
            roleId: roleId,
            permission: 'platform.records.read',
          );
        } finally {
          await ownerStore.close();
        }
      });
      expect(store.authenticatedLocalSession?.userId, memberUserId);

      // Exercise ExtensionDetailsPage's production app-resume recheck while
      // the local report result dialog is still the active nested route.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      await waitFor(
        () =>
            !navigatorKey.currentState!.canPop() &&
            find.byType(AlertDialog, skipOffstage: false).evaluate().isEmpty &&
            find.byType(Dialog, skipOffstage: false).evaluate().isEmpty &&
            find
                .byType(ExtensionDetailsPage, skipOffstage: false)
                .evaluate()
                .isEmpty,
        'Revoked report and page must clear',
      );

      expect(store.authenticatedLocalSession?.userId, memberUserId);
      expect(find.byType(Dialog, skipOffstage: false), findsNothing);
      expect(find.byType(AlertDialog, skipOffstage: false), findsNothing);
      expect(
        find.byType(ExtensionDetailsPage, skipOffstage: false),
        findsNothing,
      );
      expect(find.textContaining('S044-PRIVATE-REPORT-RESULT'), findsNothing);
      expect(find.text('S044 Protected Application'), findsNothing);
      expect(find.text('S044-PROTECTED-DESCRIPTION'), findsNothing);
      expect(navigatorKey.currentState!.canPop(), isFalse);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'S044-NAV01 unknown or removed section IDs keep the safe route selected',
    (tester) async {
      // Authored as source only; D-005 keeps this definition NOT_RUN.
      await tester.pumpWidget(app());
      expect(find.text('Safe workspace home'), findsOneWidget);

      // The target is deliberately absent from the shell's section catalog.
      // This exercises the existing selector's removed-target fallback; it
      // does not add a route or deep-link mechanism.
      await tester.tap(find.text('Open removed section directly'));
      await tester.pumpAndSettle();

      expect(find.text('Safe workspace home'), findsOneWidget);
      expect(find.text('Protected studio section'), findsNothing);
      expect(navigatorKey.currentState!.canPop(), isFalse);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'S044-CACHE01 removing the selected section clears nested report state',
    (tester) async {
      // Wait for actual asynchronous report readiness and route removal.
      await tester.pumpWidget(app());
      await tester.tap(find.text('Open protected section directly'));
      await waitForGap044(
        tester,
        () => find.text('Protected studio section').evaluate().length == 1,
        'Protected section selection readiness',
      );
      expect(find.text('Protected studio section'), findsOneWidget);

      await openProtectedReport(tester);
      expect(find.byType(Dialog), findsOneWidget);
      expect(find.textContaining('S044-PRIVATE-REPORT-RESULT'), findsOneWidget);

      // The selected section now disappears from the live shell catalog. The
      // shell must fall back to Home and clear the nested page/result stack.
      await tester.pumpWidget(app(includeStudio: false));
      await waitForProtectedRouteClear(tester);

      expect(find.text('Safe workspace home'), findsOneWidget);
      expect(find.text('Protected studio section'), findsNothing);
      expect(find.byType(Dialog, skipOffstage: false), findsNothing);
      expect(find.byType(AlertDialog, skipOffstage: false), findsNothing);
      expect(
        find.byType(ExtensionDetailsPage, skipOffstage: false),
        findsNothing,
      );
      expect(find.textContaining('S044-PRIVATE-REPORT-RESULT'), findsNothing);
      expect(find.text('S044-PROTECTED-DESCRIPTION'), findsNothing);
      expect(navigatorKey.currentState!.canPop(), isFalse);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'S044-CACHE01 and S044-REVOKE01 logout clears an open report and page',
    (tester) async {
      // Wait for actual asynchronous report readiness and route removal.
      await tester.pumpWidget(app());
      await openProtectedReport(tester);
      expect(find.textContaining('S044-PRIVATE-REPORT-RESULT'), findsOneWidget);

      store.signOutLocalOwner();
      await tester.pumpWidget(app());
      await waitForProtectedRouteClear(tester);

      expect(find.text('Safe workspace home'), findsOneWidget);
      expect(find.byType(Dialog, skipOffstage: false), findsNothing);
      expect(find.byType(AlertDialog, skipOffstage: false), findsNothing);
      expect(
        find.byType(ExtensionDetailsPage, skipOffstage: false),
        findsNothing,
      );
      expect(find.textContaining('S044-PRIVATE-REPORT-RESULT'), findsNothing);
      expect(find.text('S044-PROTECTED-DESCRIPTION'), findsNothing);
      expect(navigatorKey.currentState!.canPop(), isFalse);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'S044-CACHE01 and S044-REVOKE01 idle expiry clears an open report and page',
    (tester) async {
      // Wait for actual asynchronous report readiness and route removal.
      await tester.pumpWidget(app());
      await openProtectedReport(tester);
      expect(find.textContaining('S044-PRIVATE-REPORT-RESULT'), findsOneWidget);

      // The real store clock is frozen by the test fixture. Crossing the
      // existing 30-minute idle timeout makes the next authenticated read
      // invalidate the store-owned session and the shell revision.
      now = now.add(const Duration(minutes: 31));
      await tester.pumpWidget(app());
      await waitForProtectedRouteClear(tester);

      expect(store.authenticatedLocalSession, isNull);
      expect(find.text('Safe workspace home'), findsOneWidget);
      expect(find.byType(Dialog, skipOffstage: false), findsNothing);
      expect(find.byType(AlertDialog, skipOffstage: false), findsNothing);
      expect(
        find.byType(ExtensionDetailsPage, skipOffstage: false),
        findsNothing,
      );
      expect(find.textContaining('S044-PRIVATE-REPORT-RESULT'), findsNothing);
      expect(find.text('S044-PROTECTED-DESCRIPTION'), findsNothing);
      expect(navigatorKey.currentState!.canPop(), isFalse);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'S044-CACHE01 and S044-REVOKE01 absolute expiry clears an open report and page',
    (tester) async {
      // Wait for actual asynchronous report readiness and route removal.
      await tester.pumpWidget(app());
      await openProtectedReport(tester);
      expect(find.textContaining('S044-PRIVATE-REPORT-RESULT'), findsOneWidget);

      // Every 20-minute authenticated-session read refreshes the existing idle
      // timeout. At 11h40 the session is still live; expiry at 12h therefore
      // demonstrates the separate absolute timeout, not idle inactivity.
      final startedAt = now;
      for (var minute = 20; minute < 12 * 60; minute += 20) {
        now = startedAt.add(Duration(minutes: minute));
        expect(store.authenticatedLocalSession, isNotNull);
      }
      now = startedAt.add(const Duration(hours: 12));
      await tester.pumpWidget(app());
      await waitForProtectedRouteClear(tester);

      expect(store.authenticatedLocalSession, isNull);
      expect(find.text('Safe workspace home'), findsOneWidget);
      expect(find.byType(Dialog, skipOffstage: false), findsNothing);
      expect(find.byType(AlertDialog, skipOffstage: false), findsNothing);
      expect(
        find.byType(ExtensionDetailsPage, skipOffstage: false),
        findsNothing,
      );
      expect(find.textContaining('S044-PRIVATE-REPORT-RESULT'), findsNothing);
      expect(find.text('S044-PROTECTED-DESCRIPTION'), findsNothing);
      expect(navigatorKey.currentState!.canPop(), isFalse);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'S044-CACHE01 and S044-REVOKE01 workspace transition clears prior state',
    (tester) async {
      // Wait for actual asynchronous report readiness and route removal.
      await tester.pumpWidget(app());
      await openProtectedReport(tester);
      expect(find.textContaining('S044-PRIVATE-REPORT-RESULT'), findsOneWidget);

      final nextWorkspaceStore = (await tester.runAsync(() async {
        final nextStore = await LocalExtensionStore.open(
          factory: databaseFactoryFfiNoIsolate,
          path:
              '${temporary.path}${Platform.pathSeparator}next-workspace.sqlite3',
          clock: () => now,
        );
        additionalStores.add(nextStore);
        await nextStore.createLocalWorkspace(
          workspaceName: 'S044 next workspace',
          ownerDisplayName: 'Next Workspace Owner',
          username: 'next-workspace-owner',
          password: _ownerPassword,
        );
        return nextStore;
      }))!;
      expect(
        nextWorkspaceStore.authenticatedLocalSession?.workspaceId,
        isNot(store.authenticatedLocalSession?.workspaceId),
      );

      // Recompose the real shell with a separately authenticated workspace.
      // The changed workspace identity must discard the old nested route and
      // report result rather than carrying them into the new workspace.
      await tester.pumpWidget(app(activeStore: nextWorkspaceStore));
      await waitForProtectedRouteClear(tester);

      expect(find.text('Safe workspace home'), findsOneWidget);
      expect(find.byType(Dialog, skipOffstage: false), findsNothing);
      expect(find.byType(AlertDialog, skipOffstage: false), findsNothing);
      expect(
        find.byType(ExtensionDetailsPage, skipOffstage: false),
        findsNothing,
      );
      expect(find.textContaining('S044-PRIVATE-REPORT-RESULT'), findsNothing);
      expect(find.text('S044-PROTECTED-DESCRIPTION'), findsNothing);
      expect(navigatorKey.currentState!.canPop(), isFalse);
      expect(tester.takeException(), isNull);
    },
  );
}
