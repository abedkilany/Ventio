// S075 application recovery caller and safe outcome visibility; source only,
// NOT_RUN under D-W02-003.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_native_client/src/application_builder/extension_details_page.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';

const _moduleId = 'com.example.s075_lifecycle_recovery';
const _username = 's075_recovery_owner';
const _password = 'S075-recovery-owner-password';
const _scope = RecordScope(
  organizationId: 's075-recovery-org',
  companyId: 's075-recovery-company',
  branchId: 's075-recovery-branch',
);

class _Fixture {
  const _Fixture(this.directory, this.store);

  final Directory directory;
  final LocalExtensionStore store;
}

Future<_Fixture> _openActiveFixture() async {
  final directory = await Directory.systemTemp.createTemp('s075_recovery_');
  final store = await LocalExtensionStore.open(
    factory: databaseFactoryFfiNoIsolate,
    path: '${directory.path}${Platform.pathSeparator}workspace.sqlite3',
    enforceLocalIdentity: true,
    singleInstance: false,
  );
  await store.createLocalWorkspace(
    workspaceName: 'S075 recovery workspace',
    ownerDisplayName: 'S075 Recovery Owner',
    username: _username,
    password: _password,
  );
  await store.authenticateLocalOwner(username: _username, password: _password);
  await store.createExtension(
    moduleId: _moduleId,
    displayName: 'S075 recovery application',
    description: 'Synthetic app-local lifecycle recovery fixture.',
  );
  await store.saveDocType({
    'name': 'Item',
    'moduleId': _moduleId,
    'schemaVersion': 1,
    'kind': 'operational',
    'label': 'Item',
    'labelKey': 'extension.com_example_s075_lifecycle_recovery.item.label',
    'operations': ['read', 'create'],
    'permissions': {
      'read': 'extension.com_example_s075_lifecycle_recovery.item.read',
      'create': 'extension.com_example_s075_lifecycle_recovery.item.create',
    },
    'fields': [
      {
        'name': 'title',
        'type': 'text',
        'required': true,
        'maxLength': 80,
        'label': 'Title',
        'labelKey': 'extension.com_example_s075_lifecycle_recovery.item.title',
      },
    ],
    'ui': {
      'listColumns': ['title'],
      'formFields': ['title'],
      'detailFields': ['title'],
    },
  });
  final exported = await store.exportLocalPackage(_moduleId);
  await store.remove(_moduleId);
  await store.installLocalPackage(exported);
  await store.activate(_moduleId);
  return _Fixture(directory, store);
}

Future<void> _closeFixture(WidgetTester tester, _Fixture fixture) async {
  await tester.runAsync(() async {
    fixture.store.signOutLocalOwner();
    await fixture.store.close();
    await fixture.directory.delete(recursive: true);
  });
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

Future<void> _revealPendingAction(WidgetTester tester) async {
  final list = find.byKey(const ValueKey('extension-details-scroll'));
  await _waitFor(tester, list);
  final pending = find.byKey(const ValueKey('s075-process-pending'));
  if (pending.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      pending,
      240,
      scrollable: find
          .descendant(of: list, matching: find.byType(Scrollable))
          .first,
      maxScrolls: 40,
    );
  }
  await tester.ensureVisible(pending);
  await tester.pump();
  expect(pending.hitTestable(), findsOneWidget);
}

void main() {
  setUpAll(sqfliteFfiInit);

  testWidgets(
    'S075-APP01 active installed app exposes bounded pending action processing',
    (tester) async {
      final fixture = (await tester.runAsync(_openActiveFixture))!;
      addTearDown(() => _closeFixture(tester, fixture));
      await tester.pumpWidget(
        MaterialApp(
          home: ExtensionDetailsPage(
            store: fixture.store,
            moduleId: _moduleId,
            scope: _scope,
          ),
        ),
      );
      await _revealPendingAction(tester);

      await tester.runAsync(
        () => tester.tap(find.byKey(const ValueKey('s075-process-pending'))),
      );
      await tester.pump();
      await _waitFor(
        tester,
        find.text('No pending automations were available.'),
      );

      expect(find.textContaining('completed ·'), findsNothing);
      expect(find.textContaining('failed'), findsNothing);
    },
  );

  testWidgets(
    'S075-APP02 unavailable identity shows only bounded recovery guidance',
    (tester) async {
      final fixture = (await tester.runAsync(_openActiveFixture))!;
      addTearDown(() => _closeFixture(tester, fixture));
      await tester.pumpWidget(
        MaterialApp(
          home: ExtensionDetailsPage(
            store: fixture.store,
            moduleId: _moduleId,
            scope: _scope,
          ),
        ),
      );
      await _revealPendingAction(tester);
      fixture.store.signOutLocalOwner();

      await tester.runAsync(
        () => tester.tap(find.byKey(const ValueKey('s075-process-pending'))),
      );
      await tester.pump();
      await _waitFor(
        tester,
        find.text(
          'Pending automations could not be processed. Sign in again or review local access.',
        ),
      );

      expect(find.textContaining('LOCAL_IDENTITY_REQUIRED'), findsNothing);
      expect(find.textContaining('Exception'), findsNothing);
    },
  );
}
