import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_builder/extension_details_page.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/platform/navigation/unified_workspace_shell.dart';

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
  'ui': {'listColumns': ['name'], 'formFields': ['name', 'amount']},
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
  });

  final LocalExtensionStore store;
  final GlobalKey<NavigatorState> navigatorKey;

  @override
  Widget build(BuildContext context) => MaterialApp(
    home: VentioWorkspaceShell(
      navigatorKey: navigatorKey,
      authorizationRevision:
          store.authenticatedLocalSession?.userId ?? 'anonymous',
      authorizeSection: (sectionId) async {
        if (sectionId == 'studio' || sectionId == 'applications') {
          await store.requireLocalPermission('platform.extensions.read');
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
            ],
          ),
        ),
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

void main() {
  setUpAll(sqfliteFfiInit);

  late Directory temporary;
  late String databasePath;
  late LocalExtensionStore store;
  late String memberUsername;
  late GlobalKey<NavigatorState> navigatorKey;

  Future<void> authenticateMember() async {
    await store.internalAuthenticateLocalUser(
      username: memberUsername,
      password: _memberPassword,
    );
  }

  Widget app() => _StoreShellHarness(
    store: store,
    navigatorKey: navigatorKey,
  );

  Future<void> pushProtectedPage(WidgetTester tester) async {
    navigatorKey.currentState!.push<void>(
      MaterialPageRoute<void>(
        builder: (_) => ExtensionDetailsPage(
          store: store,
          moduleId: _moduleId,
          scope: _scope,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  setUp(() async {
    temporary = await Directory.systemTemp.createTemp('ventio_s044_nav_');
    databasePath = '${temporary.path}${Platform.pathSeparator}workspace.sqlite3';
    navigatorKey = GlobalKey<NavigatorState>();
    store = await LocalExtensionStore.open(
      factory: databaseFactoryFfiNoIsolate,
      path: databasePath,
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
    await store.close();
    await temporary.delete(recursive: true);
  });

  testWidgets(
    'S044-NAV01 and S044-DEEP01 denied member cannot bypass section or page gates',
    (tester) async {
      await authenticateMember();
      await tester.pumpWidget(app());
      expect(find.text('Safe workspace home'), findsOneWidget);

      // A direct section request bypasses menu visibility but still reaches the
      // real store-owned platform.extensions.read check before selection.
      await tester.tap(find.text('Open protected section directly'));
      await tester.pumpAndSettle();
      expect(find.text('Safe workspace home'), findsOneWidget);
      expect(find.text('Protected studio section'), findsNothing);

      // A direct MaterialPageRoute bypasses the section callback as well. The
      // concrete page must recheck through LocalApplicationService on entry.
      await pushProtectedPage(tester);
      expect(find.text('S044 Protected Application'), findsNothing);
      expect(find.text('S044-PROTECTED-DESCRIPTION'), findsNothing);
      expect(
        find.textContaining('S044-PRIVATE-REPORT-RESULT'),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'S044-CACHE01 and S044-REVOKE01 session change clears report and page state',
    (tester) async {
      await tester.pumpWidget(app());
      await pushProtectedPage(tester);
      expect(find.text('S044 Protected Application'), findsWidgets);

      await tester.tap(find.byTooltip('Run local report'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('S044-PRIVATE-REPORT-RESULT'),
        findsOneWidget,
      );

      // The same store-owned identity authenticates a real member session with
      // no report/page grant. A changed revision must clear the nested dialog
      // and protected page, not retain data behind a now-denied route.
      await authenticateMember();
      await tester.pumpWidget(app());
      await tester.pumpAndSettle();

      expect(find.text('Safe workspace home'), findsOneWidget);
      expect(find.text('S044 Protected Application'), findsNothing);
      expect(find.text('S044-PROTECTED-DESCRIPTION'), findsNothing);
      expect(
        find.textContaining('S044-PRIVATE-REPORT-RESULT'),
        findsNothing,
      );
      expect(navigatorKey.currentState!.canPop(), isFalse);
      expect(tester.takeException(), isNull);
    },
  );
}
