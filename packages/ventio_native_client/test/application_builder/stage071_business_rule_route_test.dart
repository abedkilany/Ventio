// S071 builder route source cases. Authored only; NOT_RUN under D-W02-003.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_builder/extension_details_page.dart';
import 'package:ventio_native_client/src/application_builder/local_business_rule_run_page.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';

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

Future<_Fixture> _openFixture({required bool activate}) async {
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
  if (activate) await store.activate(_moduleId);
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
      final fixture = await _openFixture(activate: true);
      addTearDown(() => _closeFixture(fixture));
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
      await tester.tap(entry);
      await tester.pumpAndSettle();

      expect(find.byType(LocalBusinessRuleRunPage), findsOneWidget);
    },
  );

  testWidgets(
    'S071-ROUTE02 inactive and preview-only applications have no run entry',
    (tester) async {
      final fixture = await _openFixture(activate: false);
      addTearDown(() => _closeFixture(fixture));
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
}
