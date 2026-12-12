import 'dart:convert';
import 'dart:io';
import 'dart:ui' show Tristate, SemanticsAction;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_native_client/src/application_builder/doctype_builder_page.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/identity/local_identity_repository.dart';
import 'package:ventio_native_client/src/local_data/local_store_transaction.dart';
import 'package:ventio_native_client/src/platform/applications/local_application_service.dart';
import 'package:ventio_native_client/src/records/local_record_field_permissions_repository.dart';
import 'package:ventio_native_client/src/schema/local_schema_repository.dart';

// S049 acceptance-gap source assertions. Fixtures use synthetic SQLite only.
// Member rendering authenticates through the store-owned internal seam and
// directly composes the runtime widget; it does not expose public member entry.
// Every definition remains NOT_RUN under D-005.
const _moduleId = 'com.example.s049_list_acceptance';
const _ownerPassword = 'S049-List-Acceptance-Owner-Password-2026!';
const _memberPassword = 'S049-List-Acceptance-Member-Password-2026!';
const _scope = RecordScope(
  organizationId: 's049-acceptance-org',
  companyId: 's049-acceptance-company',
  branchId: 's049-acceptance-branch',
);
const _protectedFieldSentinel = 'S049-PROTECTED-FIELD-SENTINEL-7C31';
const _hiddenRowSentinel = 'S049-HIDDEN-ROW-SENTINEL-9D42';

Map<String, dynamic> _itemDocType() => {
  'name': 'Item',
  'moduleId': _moduleId,
  'schemaVersion': 1,
  'kind': 'operational',
  'label': 'Item',
  'labelKey': 'extension.com_example_s049_list_acceptance.item.label',
  'operations': ['read', 'create', 'update', 'delete'],
  'permissions': {
    'read': 'extension.com_example_s049_list_acceptance.item.read',
    'create': 'extension.com_example_s049_list_acceptance.item.create',
    'update': 'extension.com_example_s049_list_acceptance.item.update',
    'delete': 'extension.com_example_s049_list_acceptance.item.delete',
  },
  'fields': [
    {
      'name': 'name',
      'type': 'text',
      'required': true,
      'maxLength': 120,
      'label': 'Name',
      'labelKey': 'extension.com_example_s049_list_acceptance.item.name',
    },
    {
      'name': 'visibility',
      'type': 'text',
      'required': true,
      'maxLength': 16,
      'label': 'Visibility',
      'labelKey': 'extension.com_example_s049_list_acceptance.item.visibility',
    },
    {
      'name': 'secret',
      'type': 'text',
      'required': false,
      'maxLength': 120,
      'label': 'Secret',
      'labelKey': 'extension.com_example_s049_list_acceptance.item.secret',
    },
  ],
  'ui': {
    'listColumns': ['name', 'secret'],
    'formFields': ['name', 'visibility', 'secret'],
    'detailFields': ['name'],
    'pageTitle': 'Items',
    'pageTitleKey':
        'extension.com_example_s049_list_acceptance.item.page_title',
    'pageIcon': 'list',
    'pageOrder': 0,
  },
};

void main() {
  setUpAll(sqfliteFfiInit);

  late Directory temporary;
  late String databasePath;
  late LocalExtensionStore store;
  late Map<String, dynamic> definitionJson;
  late String memberRoleId;
  var storeOpen = false;

  DateTime clock() => DateTime.utc(2026, 12, 2, 11);

  Future<void> openStore({
    required bool authenticateOwner,
    DatabaseFactory? factory,
  }) async {
    store = await LocalExtensionStore.open(
      factory: factory ?? databaseFactoryFfiNoIsolate,
      path: databasePath,
      singleInstance: false,
      clock: clock,
    );
    storeOpen = true;
    if (authenticateOwner) {
      await store.authenticateLocalOwner(
        username: 'workspace-owner',
        password: _ownerPassword,
      );
    }
  }

  Future<void> addMemberPoliciesAndAuthenticate() async {
    final member = await store.createLocalUser(
      username: 's049-list-member',
      displayName: 'S049 List Member',
      password: _memberPassword,
    );
    final role = await store.createLocalRole(name: 'S049 List Reader');
    memberRoleId = role.roleId;
    await store.assignLocalRole(userId: member.userId, roleId: role.roleId);
    await store.setLocalRolePermission(
      roleId: role.roleId,
      permission: 'platform.records.read',
      effect: LocalPermissionEffect.allow,
    );
    await store.setLocalRecordPolicy(
      roleId: role.roleId,
      moduleId: _moduleId,
      docTypeName: 'Item',
      operation: 'read',
      effect: 'ALLOW',
      predicate: {'op': 'eq', 'field': 'visibility', 'value': 'visible'},
    );

    final policyDatabase = await databaseFactoryFfiNoIsolate.openDatabase(
      databasePath,
      options: OpenDatabaseOptions(singleInstance: false),
    );
    final policyTransactions = LocalStoreTransactionCoordinator(
      policyDatabase,
      databasePath,
    );
    final ownerIdentity = LocalIdentityRepository(
      transactions: policyTransactions,
      enforceIdentity: true,
      clock: clock,
    );
    await ownerIdentity.authenticateLocalOwner(
      username: 'workspace-owner',
      password: _ownerPassword,
    );
    final fieldPolicies = LocalRecordFieldPermissionsRepository(
      transactions: policyTransactions,
      identity: ownerIdentity,
      schema: LocalSchemaRepository(
        transactions: policyTransactions,
        identity: ownerIdentity,
      ),
    );
    await fieldPolicies.setPolicy(
      roleId: role.roleId,
      moduleId: _moduleId,
      docTypeName: 'Item',
      fieldPath: 'name',
      operation: 'read',
      effect: 'ALLOW',
    );
    await fieldPolicies.setPolicy(
      roleId: role.roleId,
      moduleId: _moduleId,
      docTypeName: 'Item',
      fieldPath: 'secret',
      operation: 'read',
      effect: 'DENY',
    );
    ownerIdentity.signOutLocalOwner();
    await policyTransactions.close();

    await store.internalAuthenticateLocalUser(
      username: 's049-list-member',
      password: _memberPassword,
    );
  }

  Future<void> setMemberSecretReadPolicy(String? effect) async {
    final policyDatabase = await databaseFactoryFfiNoIsolate.openDatabase(
      databasePath,
      options: OpenDatabaseOptions(singleInstance: false),
    );
    final policyTransactions = LocalStoreTransactionCoordinator(
      policyDatabase,
      databasePath,
    );
    final ownerIdentity = LocalIdentityRepository(
      transactions: policyTransactions,
      enforceIdentity: true,
      clock: clock,
    );
    await ownerIdentity.authenticateLocalOwner(
      username: 'workspace-owner',
      password: _ownerPassword,
    );
    final fieldPolicies = LocalRecordFieldPermissionsRepository(
      transactions: policyTransactions,
      identity: ownerIdentity,
      schema: LocalSchemaRepository(
        transactions: policyTransactions,
        identity: ownerIdentity,
      ),
    );
    if (effect == null) {
      await fieldPolicies.removePolicy(
        roleId: memberRoleId,
        moduleId: _moduleId,
        docTypeName: 'Item',
        fieldPath: 'secret',
        operation: 'read',
      );
    } else {
      await fieldPolicies.setPolicy(
        roleId: memberRoleId,
        moduleId: _moduleId,
        docTypeName: 'Item',
        fieldPath: 'secret',
        operation: 'read',
        effect: effect,
      );
    }
    ownerIdentity.signOutLocalOwner();
    await policyTransactions.close();
    await store.internalAuthenticateLocalUser(
      username: 's049-list-member',
      password: _memberPassword,
    );
  }

  Future<void> seedBulkRecords() async {
    final database = await databaseFactoryFfiNoIsolate.openDatabase(
      databasePath,
      options: OpenDatabaseOptions(singleInstance: false),
    );
    try {
      final batch = database.batch();
      final timestamp = clock().toIso8601String();
      for (var index = 1; index < 101; index++) {
        final suffix = index.toString().padLeft(3, '0');
        batch.insert('local_extension_records', {
          'record_id': 'item-$suffix',
          'module_id': _moduleId,
          'doctype_name': 'Item',
          'organization_id': _scope.organizationId,
          'company_id': _scope.companyId,
          'branch_id': _scope.branchId,
          'data_json': jsonEncode({
            'name': 'Allowed item $suffix',
            'visibility': 'visible',
            'secret': 'S049-SECRET-$suffix',
          }),
          'schema_version': 1,
          'revision': 1,
          'created_at_utc': timestamp,
          'updated_at_utc': timestamp,
        });
      }
      batch.insert('local_extension_records', {
        'record_id': 'hidden-item',
        'module_id': _moduleId,
        'doctype_name': 'Item',
        'organization_id': _scope.organizationId,
        'company_id': _scope.companyId,
        'branch_id': _scope.branchId,
        'data_json': jsonEncode({
          'name': _hiddenRowSentinel,
          'visibility': 'hidden',
          'secret': 'S049-HIDDEN-SECRET-4B72',
        }),
        'schema_version': 1,
        'revision': 1,
        'created_at_utc': timestamp,
        'updated_at_utc': timestamp,
      });
      await batch.commit(noResult: true);
    } finally {
      await database.close();
    }
  }

  setUp(() async {
    temporary = await Directory.systemTemp.createTemp(
      'ventio_s049_acceptance_',
    );
    databasePath =
        '${temporary.path}${Platform.pathSeparator}workspace.sqlite3';
    definitionJson = _itemDocType();
    await openStore(authenticateOwner: false);
    await store.createLocalWorkspace(
      workspaceName: 'S049 list acceptance workspace',
      ownerDisplayName: 'Workspace Owner',
      username: 'workspace-owner',
      password: _ownerPassword,
    );
    await store.createExtension(
      moduleId: _moduleId,
      displayName: 'S049 List Acceptance',
      description: 'Synthetic list acceptance fixture.',
    );
    await store.saveDocType(definitionJson);
    await store.activate(_moduleId);
    await store.createRecord(
      moduleId: _moduleId,
      docTypeName: 'Item',
      recordId: 'item-000',
      scope: _scope,
      values: {
        'name': 'Allowed item 000',
        'visibility': 'visible',
        'secret': _protectedFieldSentinel,
      },
    );
    await seedBulkRecords();
  });

  tearDown(() async {
    if (storeOpen) {
      store.signOutLocalOwner();
      await store.close();
      storeOpen = false;
    }
    await temporary.delete(recursive: true);
  });

  Widget app() => MaterialApp(
    home: DynamicDocTypePage(
      store: store,
      applicationService: LocalApplicationService(store),
      moduleId: _moduleId,
      metadata: definitionJson,
      scope: _scope,
      attachmentServiceFactory: (_) async {
        throw StateError('Attachments are outside this grid test.');
      },
    ),
  );

  Future<void> revealPageControls(WidgetTester tester) async {
    await tester.ensureVisible(
      find.byKey(const ValueKey('s050-grid-page-next')),
    );
    await tester.pump();
  }

  Future<String> pagePosition(WidgetTester tester) async {
    final labels = tester
        .widgetList<Text>(find.byType(Text))
        .map((text) => text.data)
        .where(
          (label) => label != null && RegExp(r'^Page \d+$').hasMatch(label),
        )
        .toList();
    return labels.single!;
  }

  Future<void> pumpUntilReady(WidgetTester tester, Finder finder) async {
    for (var attempt = 0; attempt < 100; attempt++) {
      if (finder.evaluate().isNotEmpty) return;
      await tester.pump(const Duration(milliseconds: 100));
    }
    fail('Timed out waiting for the local record details projection.');
  }

  Future<void> refreshGrid(
    WidgetTester tester, {
    required bool Function() ready,
  }) async {
    final loading = find.byKey(const ValueKey('s050-grid-loading'));
    final menu = find.byKey(const ValueKey('s055-actions-menu'));
    final refresh = find.byKey(const ValueKey('s050-grid-refresh'));

    Future<void> waitFor(bool Function() condition, String reason) async {
      final deadline = Stopwatch()..start();
      while (deadline.elapsed < const Duration(seconds: 10)) {
        await tester.pump();
        if (condition()) return;
        // The policy fixture reauthenticates using real SQLite work. Yield
        // real event-loop time as well as advancing the widget test clock.
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(condition(), isTrue, reason: reason);
    }

    await waitFor(
      () => loading.evaluate().isEmpty,
      'session-triggered projection settles before manual refresh',
    );
    if (menu.evaluate().isNotEmpty) {
      await tester.tap(menu);
    }
    await waitFor(() {
      if (refresh.hitTestable().evaluate().length != 1) return false;
      final action = tester.widget(refresh.hitTestable());
      return switch (action) {
        PopupMenuItem<String>(:final enabled) => enabled,
        IconButton(:final onPressed) => onPressed != null,
        _ => false,
      };
    }, 'refresh action is visible and enabled');
    await tester.runAsync(() => tester.tap(refresh.hitTestable()));
    await waitFor(
      () =>
          (menu.evaluate().isEmpty || refresh.evaluate().isEmpty) &&
          loading.evaluate().isEmpty &&
          ready(),
      'refresh finishes the expected authorized projection',
    );
  }

  List<String> dropdownFieldIds(WidgetTester tester, Finder dropdown) {
    final widget = tester.widget<DropdownButton<dynamic>>(dropdown);
    return (widget.items ?? const <DropdownMenuItem<dynamic>>[])
        .map((item) => item.value)
        .whereType<String>()
        .toList(growable: false);
  }

  List<String> dropdownFieldLabels(WidgetTester tester, Finder dropdown) {
    final widget = tester.widget<DropdownButton<dynamic>>(dropdown);
    return (widget.items ?? const <DropdownMenuItem<dynamic>>[])
        .where((item) => item.value != null)
        .map((item) => item.child)
        .whereType<Text>()
        .map((text) => text.data!)
        .toList(growable: false);
  }

  Future<void> pressFocusedButton(
    WidgetTester tester,
    Finder button,
    LogicalKeyboardKey key,
  ) async {
    await tester.ensureVisible(button);
    await tester.pumpAndSettle();
    final focusFinder = find.descendant(
      of: button,
      matching: find.byType(Focus),
    );
    final focusNode =
        (tester.state(focusFinder.last) as dynamic).focusNode as FocusNode;
    focusNode.requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(key);
    await tester.pumpAndSettle();
  }

  // Reopening the local store performs real owner-password verification.
  testWidgets(
    'S049 persisted rows reload into the reopened local list',
    (tester) async {
      await tester.pumpWidget(app());
      await pumpUntilReady(tester, find.text('Allowed item 000'));
      expect(find.text('Allowed item 000'), findsOneWidget);
      expect(find.text('Allowed item 100'), findsNothing);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      // SQLite/password work must run outside the widget test's fake clock
      // zone. Keep this a true same-path reopen using the original factory.
      final persistedRecord = await tester.runAsync(() async {
        store.signOutLocalOwner();
        await store.close();
        storeOpen = false;
        await openStore(authenticateOwner: true);
        return store.getRecord(
          moduleId: _moduleId,
          docTypeName: 'Item',
          recordId: 'item-000',
          scope: _scope,
        );
      });
      expect(persistedRecord?.values['name'], 'Allowed item 000');
      expect(persistedRecord?.values['secret'], _protectedFieldSentinel);

      await tester.pumpWidget(app());
      await pumpUntilReady(tester, find.text('Allowed item 000'));
      expect(find.text('Allowed item 000'), findsOneWidget);
      expect(find.text('Allowed item 100'), findsNothing);

      await revealPageControls(tester);
      await tester.tap(find.byKey(const ValueKey('s050-grid-page-next')));
      await pumpUntilReady(tester, find.text('Allowed item 050'));
      final pageTwoRecords = await store.queryLocalRecordPage(
        moduleId: _moduleId,
        docTypeName: 'Item',
        scope: _scope,
        offset: 50,
        limit: 51,
      );
      expect(
        pageTwoRecords.records.map((record) => record.recordId),
        contains('item-099'),
      );
      expect(
        find.byWidgetPredicate(
          (widget) => widget is Text && widget.data == 'Allowed item 050',
        ),
        findsOneWidget,
      );
      expect(find.text('Allowed item 049'), findsOneWidget);
      expect(find.text('Allowed item 098'), findsOneWidget);
      expect(find.text('Allowed item 099'), findsNothing);
      expect(find.text('Allowed item 100'), findsNothing);
      await revealPageControls(tester);
      await tester.tap(find.byKey(const ValueKey('s050-grid-page-next')));
      await pumpUntilReady(tester, find.text('Allowed item 099'));
      expect(find.text('Allowed item 099'), findsOneWidget);
      expect(find.text('Allowed item 100'), findsOneWidget);
    },
    timeout: const Timeout(Duration(seconds: 180)),
  );

  // This case performs multiple owner/member password verifications while
  // changing S043 field policy and refreshing the rendered local grid.
  testWidgets(
    'S049 member list omits denied rows and fields in rendered semantics',
    (tester) async {
      final semantics = tester.ensureSemantics();
      await tester.runAsync(() => addMemberPoliciesAndAuthenticate());
      await tester.pumpWidget(app());
      await tester.pumpAndSettle();

      expect(find.text('Allowed item 000'), findsOneWidget);
      expect(find.text(_hiddenRowSentinel), findsNothing);
      expect(find.textContaining(_protectedFieldSentinel), findsNothing);
      expect(
        find.bySemanticsLabel(RegExp(RegExp.escape(_hiddenRowSentinel))),
        findsNothing,
      );
      expect(
        find.bySemanticsLabel(RegExp(RegExp.escape(_protectedFieldSentinel))),
        findsNothing,
      );
      final renderedText = tester.widgetList<Text>(find.byType(Text));
      expect(
        renderedText.any(
          (text) => text.data?.contains(_hiddenRowSentinel) ?? false,
        ),
        isFalse,
      );
      expect(
        renderedText.any(
          (text) => text.data?.contains(_protectedFieldSentinel) ?? false,
        ),
        isFalse,
      );

      final dropdowns = find.byWidgetPredicate(
        (widget) => widget is DropdownButton,
      );
      final filterDropdown = dropdowns.at(0);
      final sortDropdown = dropdowns.at(1);
      for (final dropdown in [filterDropdown, sortDropdown]) {
        final labels = dropdownFieldLabels(tester, dropdown);
        expect(labels, contains('Name'));
        expect(labels, isNot(contains('Secret')));
        expect(dropdownFieldIds(tester, dropdown), contains('name'));
        expect(dropdownFieldIds(tester, dropdown), isNot(contains('secret')));
      }
      await tester.runAsync(
        () => expectLater(
          LocalApplicationService(store).listRecords(
            moduleId: _moduleId,
            docTypeName: 'Item',
            scope: _scope,
            filterField: 'secret',
            filterContains: _protectedFieldSentinel,
          ),
          throwsA(
            isA<ExtensionStoreException>().having(
              (error) => error.code,
              'code',
              'LOCAL_FIELD_PERMISSION_DENIED',
            ),
          ),
        ),
      );

      await tester.runAsync(() => setMemberSecretReadPolicy('ALLOW'));
      await refreshGrid(
        tester,
        ready: () =>
            dropdowns.evaluate().length >= 2 &&
            dropdownFieldIds(tester, filterDropdown).contains('secret'),
      );
      for (final dropdown in [filterDropdown, sortDropdown]) {
        expect(dropdownFieldLabels(tester, dropdown), contains('Secret'));
        expect(dropdownFieldIds(tester, dropdown), contains('secret'));
      }
      expect(find.textContaining(_protectedFieldSentinel), findsOneWidget);

      await tester.runAsync(() => setMemberSecretReadPolicy(null));
      await refreshGrid(
        tester,
        ready: () =>
            dropdowns.evaluate().length >= 2 &&
            !dropdownFieldIds(tester, filterDropdown).contains('secret'),
      );
      for (final dropdown in [filterDropdown, sortDropdown]) {
        expect(
          dropdownFieldLabels(tester, dropdown),
          isNot(contains('Secret')),
        );
        expect(dropdownFieldIds(tester, dropdown), isNot(contains('secret')));
      }
      expect(find.textContaining(_protectedFieldSentinel), findsNothing);
      await tester.runAsync(
        () => expectLater(
          LocalApplicationService(store).listRecords(
            moduleId: _moduleId,
            docTypeName: 'Item',
            scope: _scope,
            filterField: 'secret',
            filterContains: _protectedFieldSentinel,
          ),
          throwsA(
            isA<ExtensionStoreException>().having(
              (error) => error.code,
              'code',
              'LOCAL_FIELD_PERMISSION_DENIED',
            ),
          ),
        ),
      );
      semantics.dispose();
    },
    timeout: const Timeout(Duration(minutes: 5)),
  );

  testWidgets('S049 empty and failed queries present safe states', (
    tester,
  ) async {
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'no matching item');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(find.text('No matching records'), findsOneWidget);
    expect(find.textContaining('S049-SECRET'), findsNothing);

    await store.close();
    storeOpen = false;
    await refreshGrid(
      tester,
      ready: () =>
          find.byKey(const ValueKey('s050-grid-error')).evaluate().isNotEmpty,
    );
    expect(find.byKey(const ValueKey('s050-grid-error')), findsOneWidget);
    expect(find.textContaining('DatabaseException'), findsNothing);
    expect(find.textContaining('S049-SECRET'), findsNothing);
  });

  testWidgets('S049 pagination semantics and keyboard actions work both ways', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    await revealPageControls(tester);

    final previous = find.byKey(const ValueKey('s050-grid-page-previous'));
    final next = find.byKey(const ValueKey('s050-grid-page-next'));
    final previousData = tester.getSemantics(previous);
    final nextData = tester.getSemantics(next);
    expect(previousData.label, isNotEmpty);
    expect(nextData.label, isNotEmpty);
    expect(tester.widget<IconButton>(previous).tooltip, isNotEmpty);
    expect(previousData.flagsCollection.isEnabled == Tristate.isTrue, isFalse);
    expect(nextData.flagsCollection.isEnabled == Tristate.isTrue, isTrue);
    expect(nextData.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);

    final firstPage = await pagePosition(tester);
    await pressFocusedButton(tester, next, LogicalKeyboardKey.enter);
    final secondPage = await pagePosition(tester);
    expect(secondPage, isNot(firstPage));
    expect(find.text('Allowed item 050'), findsOneWidget);
    expect(
      tester.getSemantics(previous).flagsCollection.isEnabled ==
          Tristate.isTrue,
      isTrue,
    );
    semantics.dispose();

    await pressFocusedButton(tester, previous, LogicalKeyboardKey.space);
    expect(await pagePosition(tester), firstPage);
    expect(find.text('Allowed item 000'), findsOneWidget);

    await revealPageControls(tester);
    await tester.tap(next);
    await tester.pumpAndSettle();
    await revealPageControls(tester);
    await tester.tap(next);
    await tester.pumpAndSettle();
    await revealPageControls(tester);
    expect(
      tester.getSemantics(next).flagsCollection.isEnabled == Tristate.isTrue,
      isFalse,
    );
    expect(
      tester.getSemantics(previous).flagsCollection.isEnabled ==
          Tristate.isTrue,
      isTrue,
    );
  });

  testWidgets(
    'S049 detail edit returns changed and reloads the retained page',
    (tester) async {
      await tester.pumpWidget(app());
      await tester.pumpAndSettle();
      await revealPageControls(tester);
      await tester.tap(find.byKey(const ValueKey('s050-grid-page-next')));
      await tester.pumpAndSettle();
      final pageTwo = await pagePosition(tester);

      await tester.ensureVisible(
        find.byKey(const ValueKey('s050-grid-open-record:item-050')),
      );
      await tester.tap(
        find.byKey(const ValueKey('s050-grid-open-record:item-050')),
      );
      final detailsRoute = find.byKey(
        const ValueKey('dynamic-record-details:item-050'),
      );
      await pumpUntilReady(tester, detailsRoute);
      expect(
        find.byWidgetPredicate(
          (widget) => widget is Text && widget.data == 'Allowed item 050',
        ),
        findsOneWidget,
      );
      await tester.tap(
        find
            .descendant(
              of: detailsRoute,
              matching: find.byIcon(Icons.edit_outlined),
            )
            .hitTestable()
            .last,
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byType(TextField).first,
        'Edited in detail UI',
      );
      await tester.tap(find.byType(FilledButton));
      await tester.pumpAndSettle();

      expect(find.text('Allowed item 050'), findsNothing);
      expect(find.text('Edited in detail UI'), findsOneWidget);
      expect(await pagePosition(tester), pageTwo);
    },
  );
}
