// S071 manual rule UI source cases. Authored only; NOT_RUN under D-W02-003.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common/sqlite_api.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_builder/local_business_rule_run_page.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/identity/local_identity_repository.dart';
import 'package:ventio_native_client/src/local_data/local_store_transaction.dart';
import 'package:ventio_native_client/src/platform/applications/local_application_service.dart';
import 'package:ventio_native_client/src/records/local_record_field_permissions_repository.dart';
import 'package:ventio_native_client/src/schema/local_schema_repository.dart';

const _moduleId = 'com.example.s071_manual_rules';
const _username = 's071_manual_rule_owner';
const _password = 'S071-manual-rule-owner-password';
const _scope = RecordScope(
  organizationId: 's071-manual-org',
  companyId: 's071-manual-company',
  branchId: 's071-manual-branch',
);

Map<String, dynamic> _assetDefinition() => {
  'name': 'Asset',
  'moduleId': _moduleId,
  'schemaVersion': 1,
  'kind': 'operational',
  'label': 'Asset',
  'labelKey': 'extension.com_example_s071_manual_rules.asset.title',
  'operations': ['read', 'create', 'update', 'delete'],
  'permissions': {
    'read': 'extension.com_example_s071_manual_rules.asset.read',
    'create': 'extension.com_example_s071_manual_rules.asset.create',
    'update': 'extension.com_example_s071_manual_rules.asset.update',
    'delete': 'extension.com_example_s071_manual_rules.asset.delete',
  },
  'fields': [
    {
      'name': 'name',
      'type': 'text',
      'required': true,
      'maxLength': 120,
      'label': 'Name',
      'labelKey': 'extension.com_example_s071_manual_rules.asset.name',
    },
    {
      'name': 'amount',
      'type': 'integer',
      'required': true,
      'label': 'Amount',
      'labelKey': 'extension.com_example_s071_manual_rules.asset.amount',
    },
  ],
  'ui': {
    'listColumns': ['name', 'amount'],
    'formFields': ['name', 'amount'],
    'detailFields': ['name', 'amount'],
  },
};

class _Fixture {
  const _Fixture(this.directory, this.store);

  final Directory directory;
  final LocalExtensionStore store;
}

Future<_Fixture> _openFixture() async {
  final directory = await Directory.systemTemp.createTemp('s071_rule_ui_');
  final store = await LocalExtensionStore.open(
    factory: databaseFactoryFfiNoIsolate,
    path: '${directory.path}${Platform.pathSeparator}workspace.sqlite3',
    enforceLocalIdentity: true,
    singleInstance: false,
  );
  await store.createLocalWorkspace(
    workspaceName: 'S071 manual rule workspace',
    ownerDisplayName: 'S071 Owner',
    username: _username,
    password: _password,
  );
  await store.authenticateLocalOwner(username: _username, password: _password);
  await store.createExtension(
    moduleId: _moduleId,
    displayName: 'S071 manual rules',
    description: 'Synthetic UI rule catalog.',
  );
  await store.saveDocType(_assetDefinition());
  await store.installBundle(await store.exportBundle(_moduleId));
  await store.activate(_moduleId);
  await store.createRecord(
    moduleId: _moduleId,
    docTypeName: 'Asset',
    scope: _scope,
    recordId: 'asset-a',
    values: const {'name': 'Shared', 'amount': 7},
  );
  await store.createRecord(
    moduleId: _moduleId,
    docTypeName: 'Asset',
    scope: _scope,
    recordId: 'asset-b',
    values: const {'name': 'Shared', 'amount': 7},
  );
  return _Fixture(directory, store);
}

Future<_Fixture> _openUpdateDeniedFixture() async {
  final ownerFixture = await _openFixture();
  final ownerStore = ownerFixture.store;
  final member = await ownerStore.createLocalUser(
    username: 's071_rule_update_denied',
    displayName: 'S071 Update Denied',
    password: 'S071-update-denied-member-password',
  );
  final role = await ownerStore.createLocalRole(name: 'S071 Update Denied');
  await ownerStore.assignLocalRole(userId: member.userId, roleId: role.roleId);

  final grantedPermissions = [
    'platform.extensions.read',
    'platform.records.read',
    'platform.records.update',
    'extension.$_moduleId.asset.read',
  ];
  for (final permission in grantedPermissions) {
    await ownerStore.setLocalRolePermission(
      roleId: role.roleId,
      permission: permission,
      effect: LocalPermissionEffect.allow,
    );
  }
  await ownerStore.setLocalRolePermission(
    roleId: role.roleId,
    permission: 'extension.$_moduleId.asset.update',
    effect: LocalPermissionEffect.deny,
  );
  final resolvedPermissions = await ownerStore.resolveLocalUserPermissions(
    userId: member.userId,
  );
  if (!resolvedPermissions.grants.contains('platform.records.update') ||
      !resolvedPermissions.denies.contains(
        'extension.$_moduleId.asset.update',
      )) {
    throw StateError(
      'The S071 update-denial permissions were not established.',
    );
  }
  for (final operation in ['read', 'update']) {
    await ownerStore.setLocalRecordPolicy(
      roleId: role.roleId,
      moduleId: _moduleId,
      docTypeName: 'Asset',
      operation: operation,
      effect: 'ALLOW',
      predicate: const {'op': 'true'},
    );
  }

  final path =
      '${ownerFixture.directory.path}${Platform.pathSeparator}workspace.sqlite3';
  await ownerStore.close();
  final database = await databaseFactoryFfiNoIsolate.openDatabase(
    path,
    options: OpenDatabaseOptions(singleInstance: false),
  );
  final transactions = LocalStoreTransactionCoordinator(database, path);
  final ownerIdentity = LocalIdentityRepository(
    transactions: transactions,
    enforceIdentity: true,
    clock: DateTime.now,
  );
  try {
    await ownerIdentity.authenticateLocalOwner(
      username: _username,
      password: _password,
    );
    final schema = LocalSchemaRepository(
      transactions: transactions,
      identity: ownerIdentity,
    );
    final fieldPermissions = LocalRecordFieldPermissionsRepository(
      transactions: transactions,
      identity: ownerIdentity,
      schema: schema,
    );
    for (final field in ['name', 'amount']) {
      for (final operation in ['read', 'update']) {
        await fieldPermissions.setPolicy(
          roleId: role.roleId,
          moduleId: _moduleId,
          docTypeName: 'Asset',
          fieldPath: field,
          operation: operation,
          effect: 'ALLOW',
        );
      }
    }
  } finally {
    ownerIdentity.signOutLocalOwner();
    await transactions.close();
  }

  final memberStore = await LocalExtensionStore.open(
    factory: databaseFactoryFfiNoIsolate,
    path: path,
    enforceLocalIdentity: true,
    singleInstance: false,
  );
  final memberSession = await memberStore.internalAuthenticateLocalUser(
    username: 's071_rule_update_denied',
    password: 'S071-update-denied-member-password',
  );
  if (memberSession == null) {
    throw StateError('The S071 update-denied member could not authenticate.');
  }
  return _Fixture(ownerFixture.directory, memberStore);
}

Future<void> _closeFixture(WidgetTester tester, _Fixture fixture) async {
  await tester.runAsync(() async {
    fixture.store.signOutLocalOwner();
    await fixture.store.close();
    await fixture.directory.delete(recursive: true);
  });
}

Widget _page(_Fixture fixture) => MaterialApp(
  home: LocalBusinessRuleRunPage(
    store: fixture.store,
    applicationService: LocalApplicationService(fixture.store),
    moduleId: _moduleId,
    scope: _scope,
  ),
);

Future<void> _waitForRuleUi(WidgetTester tester, Finder finder) async {
  for (var attempt = 0; attempt < 200; attempt++) {
    if (finder.evaluate().isNotEmpty) return;
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
    await tester.pump(const Duration(milliseconds: 25));
  }
  expect(finder, findsOneWidget);
}

Future<void> _openRulePage(WidgetTester tester, _Fixture fixture) async {
  tester.view.physicalSize = const Size(1280, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.runAsync(() => tester.pumpWidget(_page(fixture)));
  await _waitForRuleUi(tester, find.byKey(const ValueKey('s071_rule_add_binding')));
}

void main() {
  setUpAll(sqfliteFfiInit);

  testWidgets(
    'S071-RUNUI01 builds a cross-record validation from current fields',
    (tester) async {
      final fixture = (await tester.runAsync(_openFixture))!;
      addTearDown(() => _closeFixture(tester, fixture));
      await _openRulePage(tester, fixture);

      await tester.tap(find.byKey(const ValueKey('s071_rule_add_binding')));
      await tester.pumpAndSettle();
      final submit = find.byKey(const ValueKey('s071_rule_run_submit'));
      await tester.ensureVisible(submit);
      await tester.runAsync(() => tester.tap(submit));
      await _waitForRuleUi(tester, find.textContaining('Committed:'));

      expect(
        find.textContaining('Invocation 1: SUCCEEDED'),
        findsOneWidget,
      );
      expect(find.textContaining('Committed: yes'), findsOneWidget);
    },
  );

  testWidgets(
    'S071-RUNUI02 applies a typed setField rule and shows changed outcome',
    (tester) async {
      final fixture = (await tester.runAsync(_openFixture))!;
      addTearDown(() => _closeFixture(tester, fixture));
      await _openRulePage(tester, fixture);
      await tester.tap(find.byKey(const ValueKey('s071_rule_add_binding')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('s071_rule_mode_update')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('s071_rule_target_field')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('name').last);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('s071_rule_literal_value')),
        'Updated from manual rule',
      );
      final submit = find.byKey(const ValueKey('s071_rule_run_submit'));
      await tester.ensureVisible(submit);
      await tester.runAsync(() => tester.tap(submit));
      await _waitForRuleUi(tester, find.textContaining('Committed:'));

      expect(
        find.textContaining('Invocation 1: SUCCEEDED'),
        findsOneWidget,
      );
      expect(find.textContaining('Changed records: 1'), findsOneWidget);
    },
  );

  testWidgets(
    'S071-RUNUI03 stale UI revisions surface the apply-time conflict',
    (tester) async {
      final fixture = (await tester.runAsync(_openFixture))!;
      addTearDown(() => _closeFixture(tester, fixture));
      await _openRulePage(tester, fixture);
      await tester.tap(find.byKey(const ValueKey('s071_rule_add_binding')));
      await tester.pumpAndSettle();
      for (final recordId in const ['asset-a', 'asset-b']) {
        await tester.runAsync(() => fixture.store.updateRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: recordId,
          scope: _scope,
          expectedRevision: 1,
          values: const {'amount': 8},
        ));
      }
      final submit = find.byKey(const ValueKey('s071_rule_run_submit'));
      await tester.ensureVisible(submit);
      await tester.runAsync(() => tester.tap(submit));
      await _waitForRuleUi(tester, find.textContaining('Committed:'));

      expect(find.textContaining('Code: REVISION_CONFLICT'), findsOneWidget);
      expect(
        find.textContaining('The rule batch was rejected; no changes were committed.'),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'S071-RUNUI04 selected readable rows show denied update without mutation',
    (tester) async {
      final fixture = (await tester.runAsync(_openUpdateDeniedFixture))!;
      addTearDown(() => _closeFixture(tester, fixture));
      await _openRulePage(tester, fixture);

      await tester.tap(find.byKey(const ValueKey('s071_rule_add_binding')));
      await tester.pumpAndSettle();
      final leftBinding = tester.widget<DropdownButtonFormField<String>>(
        find.byKey(const ValueKey('s071_rule_left_record_1')),
      );
      final rightBinding = tester.widget<DropdownButtonFormField<String>>(
        find.byKey(const ValueKey('s071_rule_right_record_1')),
      );
      expect(leftBinding.initialValue, isNotNull);
      expect(rightBinding.initialValue, isNotNull);
      expect(leftBinding.initialValue, isNot(rightBinding.initialValue));

      await tester.tap(find.byKey(const ValueKey('s071_rule_mode_update')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('s071_rule_target_field')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('name').last);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('s071_rule_literal_value')),
        'Denied update must not persist',
      );
      final submit = find.byKey(const ValueKey('s071_rule_run_submit'));
      await tester.ensureVisible(submit);
      await tester.runAsync(() => tester.tap(submit));
      await _waitForRuleUi(tester, find.textContaining('Committed:'));

      expect(
        find.text('Committed: no · 0 succeeded · 0 skipped · 1 failed'),
        findsOneWidget,
      );
      expect(find.textContaining('Invocation 1: FAILED'), findsOneWidget);
      expect(
        find.textContaining('Code: LOCAL_PERMISSION_DENIED'),
        findsOneWidget,
      );
      expect(find.textContaining('Changed records: 0'), findsOneWidget);
      for (final recordId in const ['asset-a', 'asset-b']) {
        final saved = await fixture.store.getRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: recordId,
          scope: _scope,
        );
        expect(saved?.values['name'], 'Shared');
        expect(saved?.revision, 1);
      }
    },
  );
}
