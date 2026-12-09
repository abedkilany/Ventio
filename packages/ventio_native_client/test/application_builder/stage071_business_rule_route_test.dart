// S071 builder route source cases. Authored only; NOT_RUN under D-W02-003.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/applications/local_extension.dart';
import 'package:ventio_native_client/src/application_builder/extension_details_page.dart';
import 'package:ventio_native_client/src/application_builder/local_business_rule_run_page.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/platform/applications/local_application_service.dart';

const _moduleId = 'com.example.s071_rule_route';
const _username = 's071_rule_route_owner';
const _password = 'S071-rule-route-owner-password';
const _scope = RecordScope(
  organizationId: 's071-rule-route-org',
  companyId: 's071-rule-route-company',
  branchId: 's071-rule-route-branch',
);

Map<String, dynamic> _assetDefinition() => {
  'name': 'Asset',
  'moduleId': _moduleId,
  'schemaVersion': 1,
  'kind': 'operational',
  'label': 'Asset',
  'labelKey': 'extension.com_example_s071_rule_route.asset.title',
  'operations': ['read', 'create', 'update'],
  'permissions': {
    'read': 'extension.com_example_s071_rule_route.asset.read',
    'create': 'extension.com_example_s071_rule_route.asset.create',
    'update': 'extension.com_example_s071_rule_route.asset.update',
  },
  'fields': [
    {
      'name': 'name',
      'type': 'text',
      'required': true,
      'maxLength': 120,
      'label': 'Name',
      'labelKey': 'extension.com_example_s071_rule_route.asset.name',
    },
  ],
  'ui': {
    'listColumns': ['name'],
    'formFields': ['name'],
    'detailFields': ['name'],
  },
};

class _Fixture {
  const _Fixture(this.directory, this.store);

  final Directory directory;
  final LocalExtensionStore store;
}

const _mismatchedRouteVersion = '9.9.9';

class _MismatchedVersionApplicationService extends LocalApplicationService {
  _MismatchedVersionApplicationService(super.store);

  @override
  Future<LocalExtension?> getExtension(String moduleId) async {
    final extension = await super.getExtension(moduleId);
    if (extension == null) return null;
    return LocalExtension(
      moduleId: extension.moduleId,
      displayName: extension.displayName,
      description: extension.description,
      version: _mismatchedRouteVersion,
      dependencies: extension.dependencies,
      reportDefinitions: extension.reportDefinitions,
      printFormatDefinitions: extension.printFormatDefinitions,
      state: extension.state,
      isInstalled: extension.isInstalled,
      updatedAtUtc: extension.updatedAtUtc,
    );
  }
}

Future<_Fixture> _openFixture({
  required bool activate,
  bool disableAfterActivation = false,
  bool uninstallAfterSetup = false,
}) async {
  final directory = await Directory.systemTemp.createTemp('s071_route_');
  final store = await LocalExtensionStore.open(
    factory: databaseFactoryFfiNoIsolate,
    path: '${directory.path}${Platform.pathSeparator}workspace.sqlite3',
    enforceLocalIdentity: true,
    singleInstance: false,
  );
  await store.createLocalWorkspace(
    workspaceName: 'S071 route workspace',
    ownerDisplayName: 'S071 Route Owner',
    username: _username,
    password: _password,
  );
  await store.authenticateLocalOwner(username: _username, password: _password);
  await store.createExtension(
    moduleId: _moduleId,
    displayName: 'S071 route application',
    description: 'Synthetic route fixture.',
  );
  await store.saveDocType(_assetDefinition());
  if (activate) {
    await store.activate(_moduleId);
    if (disableAfterActivation) await store.disable(_moduleId);
  }
  if (uninstallAfterSetup) await store.uninstall(_moduleId);
  return _Fixture(directory, store);
}

Future<void> _closeFixture(_Fixture fixture) async {
  fixture.store.signOutLocalOwner();
  await fixture.store.close();
  await fixture.directory.delete(recursive: true);
}

Future<void> _waitFor(WidgetTester tester, Finder finder) async {
  for (var attempt = 0; attempt < 100; attempt++) {
    if (finder.evaluate().isNotEmpty) return;
    final scrollables = find.byType(Scrollable);
    if (scrollables.evaluate().isNotEmpty) {
      await tester.drag(scrollables.first, const Offset(0, -240));
      await tester.pump(const Duration(milliseconds: 20));
      if (finder.evaluate().isNotEmpty) return;
    }
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 20));
  }
  expect(finder, findsOneWidget);
}

void main() {
  setUpAll(sqfliteFfiInit);

  testWidgets(
    'S071-ROUTE01 active installed extension opens the scoped manual rule page',
    (tester) async {
      final fixture = (await tester.runAsync(
        () => _openFixture(activate: true),
      ))!;
      addTearDown(() => tester.runAsync(() => _closeFixture(fixture)));
      final service = LocalApplicationService(fixture.store);
      final extension = await fixture.store.getExtension(_moduleId);
      expect(extension?.isInstalled, isTrue);
      expect(extension?.state, ExtensionState.active);
      await tester.pumpWidget(
        MaterialApp(
          home: ExtensionDetailsPage(
            store: fixture.store,
            applicationService: service,
            moduleId: _moduleId,
            scope: _scope,
          ),
        ),
      );

      final entry = find.byKey(const ValueKey('s071-open-runner'));
      await _waitFor(tester, entry);
      await tester.ensureVisible(entry);
      await tester.tap(entry);
      await tester.pumpAndSettle();

      final runPage = tester.widget<LocalBusinessRuleRunPage>(
        find.byType(LocalBusinessRuleRunPage),
      );
      expect(identical(runPage.store, fixture.store), isTrue);
      expect(identical(runPage.applicationService, service), isTrue);
      expect(runPage.moduleId, _moduleId);
      expect(runPage.scope, _scope);
    },
  );

  testWidgets(
    'S071-ROUTE02 installed but disabled and preview-only applications have no run entry',
    (tester) async {
      final fixture = (await tester.runAsync(
        () => _openFixture(
          activate: true,
          disableAfterActivation: true,
        ),
      ))!;
      addTearDown(() => tester.runAsync(() => _closeFixture(fixture)));
      final extension = await fixture.store.getExtension(_moduleId);
      expect(extension?.isInstalled, isTrue);
      expect(extension?.state, ExtensionState.disabled);
      await tester.pumpWidget(
        MaterialApp(
          home: ExtensionDetailsPage(
            store: fixture.store,
            moduleId: _moduleId,
            scope: _scope,
          ),
        ),
      );

      final entry = find.byKey(const ValueKey('s071-open-runner'));
      await tester.pumpAndSettle();
      expect(entry, findsNothing);
      final preview = find.byKey(const ValueKey('s071-preview-application'));
      await _waitFor(tester, preview);
      expect(entry, findsNothing);
      await tester.tap(preview);
      await tester.pumpAndSettle();

      expect(find.byType(LocalApplicationPreviewPage), findsOneWidget);
      expect(entry, findsNothing);
      expect(find.byType(LocalBusinessRuleRunPage), findsNothing);
    },
  );

  testWidgets(
    'S071-ROUTE03 extension read denial blocks a stale runner entry',
    (tester) async {
      final fixture = (await tester.runAsync(
        () => _openFixture(activate: true),
      ))!;
      addTearDown(() => tester.runAsync(() => _closeFixture(fixture)));
      final memberRole = (await tester.runAsync(
        () => fixture.store.listLocalRoles(),
      ))!.singleWhere((role) => role.isDefaultMemberRole);
      await tester.runAsync(
        () => fixture.store.setLocalRolePermission(
          roleId: memberRole.roleId,
          permission: 'platform.extensions.read',
          effect: LocalPermissionEffect.deny,
        ),
      );
      final memberUser = (await tester.runAsync(
        () => fixture.store.createLocalUser(
          username: 's071_rule_route_member',
          displayName: 'S071 Restricted Member',
          password: 'S071-rule-route-member-password',
        ),
      ))!;
      final memberPermissions = (await tester.runAsync(
        () => fixture.store.resolveLocalUserPermissions(
          userId: memberUser.userId,
        ),
      ))!;
      expect(
        memberPermissions.allows('platform.extensions.read'),
        isFalse,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: ExtensionDetailsPage(
            store: fixture.store,
            moduleId: _moduleId,
            scope: _scope,
          ),
        ),
      );
      final entry = find.byKey(const ValueKey('s071-open-runner'));
      await _waitFor(tester, entry);
      fixture.store.signOutLocalOwner();
      final member = await tester.runAsync(
        () => fixture.store.internalAuthenticateLocalUser(
          username: 's071_rule_route_member',
          password: 'S071-rule-route-member-password',
        ),
      );
      expect(member, isNotNull);
      await tester.ensureVisible(entry);
      await tester.tap(entry);
      await tester.pumpAndSettle();

      expect(find.byType(LocalBusinessRuleRunPage), findsNothing);
      expect(
        find.text(
          'Business rules are unavailable for the active local application.',
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'S071-ROUTE04 installed bundle version mismatch blocks runner navigation',
    (tester) async {
      final fixture = (await tester.runAsync(
        () => _openFixture(activate: true),
      ))!;
      addTearDown(() => tester.runAsync(() => _closeFixture(fixture)));
      final extension = (await tester.runAsync(
        () => fixture.store.getExtension(_moduleId),
      ))!;
      final bundle = (await tester.runAsync(
        () => fixture.store.readInstalledBundle(_moduleId),
      ))!;
      expect(extension.isInstalled, isTrue);
      expect(extension.state, ExtensionState.active);
      expect(bundle.version, isNot(_mismatchedRouteVersion));

      await tester.pumpWidget(
        MaterialApp(
          home: ExtensionDetailsPage(
            store: fixture.store,
            applicationService: _MismatchedVersionApplicationService(
              fixture.store,
            ),
            moduleId: _moduleId,
            scope: _scope,
          ),
        ),
      );
      final entry = find.byKey(const ValueKey('s071-open-runner'));
      await _waitFor(tester, entry);
      await tester.ensureVisible(entry);
      await tester.tap(entry);
      await tester.pumpAndSettle();

      expect(find.byType(LocalBusinessRuleRunPage), findsNothing);
      expect(
        find.text(
          'Business rules are unavailable for the active local application.',
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'S071-ROUTE05 uninstalled application preview has no runner entry',
    (tester) async {
      final fixture = (await tester.runAsync(
        () => _openFixture(
          activate: true,
          uninstallAfterSetup: true,
        ),
      ))!;
      addTearDown(() => tester.runAsync(() => _closeFixture(fixture)));
      final extension = await fixture.store.getExtension(_moduleId);
      expect(extension?.isInstalled, isFalse);
      expect(extension?.state, ExtensionState.disabled);
      await tester.pumpWidget(
        MaterialApp(
          home: ExtensionDetailsPage(
            store: fixture.store,
            moduleId: _moduleId,
            scope: _scope,
          ),
        ),
      );

      final entry = find.byKey(const ValueKey('s071-open-runner'));
      final preview = find.byKey(const ValueKey('s071-preview-application'));
      await _waitFor(tester, preview);
      expect(entry, findsNothing);
      await tester.ensureVisible(preview);
      await tester.tap(preview);
      await tester.pumpAndSettle();

      expect(find.byType(LocalApplicationPreviewPage), findsOneWidget);
      expect(entry, findsNothing);
      expect(find.byType(LocalBusinessRuleRunPage), findsNothing);
    },
  );

  testWidgets(
    'S071-ROUTE06 stale active entry rechecks installation state before navigation',
    (tester) async {
      final fixture = (await tester.runAsync(
        () => _openFixture(activate: true),
      ))!;
      addTearDown(() => tester.runAsync(() => _closeFixture(fixture)));
      await tester.pumpWidget(
        MaterialApp(
          home: ExtensionDetailsPage(
            store: fixture.store,
            moduleId: _moduleId,
            scope: _scope,
          ),
        ),
      );

      final entry = find.byKey(const ValueKey('s071-open-runner'));
      await _waitFor(tester, entry);
      await tester.ensureVisible(entry);
      await fixture.store.disable(_moduleId);
      await tester.tap(entry);
      await tester.pumpAndSettle();

      expect(find.byType(LocalBusinessRuleRunPage), findsNothing);
      expect(
        find.text(
          'Business rules are unavailable for the active local application.',
        ),
        findsOneWidget,
      );
    },
  );
}
