import 'dart:convert';
import 'dart:io';
import 'dart:ui' show PointerDeviceKind, Tristate;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/application_runtime/dynamic_record_grid_page.dart';
import 'package:ventio_native_client/src/identity/local_identity_repository.dart';
import 'package:ventio_native_client/src/local_data/local_store_transaction.dart';
import 'package:ventio_native_client/src/platform/applications/local_application_service.dart';
import 'package:ventio_native_client/src/records/local_record_field_permissions_repository.dart';
import 'package:ventio_native_client/src/schema/local_schema_repository.dart';

// S050 local grid assertions compose the internal widget with the real
// store-owned service and disposable SQLite. They do not create public
// non-owner navigation. Every assertion remains NOT_RUN under D-005.
const _moduleId = 'com.example.s050_local_grid';
const _ownerUsername = 's050-grid-owner';
const _ownerPassword = 'S050-Grid-Owner-Password-2026!';
const _memberUsername = 's050-grid-member';
const _memberPassword = 'S050-Grid-Member-Password-2026!';
const _scope = RecordScope(
  organizationId: 's050-grid-org',
  companyId: 's050-grid-company',
  branchId: 's050-grid-branch',
);
const _protectedSentinel = 'S050-PROTECTED-CELL-SENTINEL-8F41';

Map<String, dynamic> _assetDocType() => {
  'name': 'Asset',
  'moduleId': _moduleId,
  'schemaVersion': 1,
  'kind': 'operational',
  'label': 'Asset',
  'labelKey': 'extension.com_example_s050_local_grid.asset.label',
  'operations': ['read', 'create', 'update', 'delete'],
  'permissions': {
    'read': 'extension.com_example_s050_local_grid.asset.read',
    'create': 'extension.com_example_s050_local_grid.asset.create',
    'update': 'extension.com_example_s050_local_grid.asset.update',
    'delete': 'extension.com_example_s050_local_grid.asset.delete',
  },
  'fields': [
    {
      'name': 'name',
      'type': 'text',
      'required': true,
      'maxLength': 120,
      'label': 'Name',
      'labelKey': 'extension.com_example_s050_local_grid.asset.name',
    },
    {
      'name': 'quantity',
      'type': 'integer',
      'required': true,
      'minValue': 1,
      'maxValue': 100000,
      'label': 'Quantity',
      'labelKey': 'extension.com_example_s050_local_grid.asset.quantity',
    },
    {
      'name': 'secret',
      'type': 'text',
      'required': false,
      'maxLength': 120,
      'label': 'Secret',
      'labelKey': 'extension.com_example_s050_local_grid.asset.secret',
    },
    {
      'name': 'lines',
      'type': 'table',
      'required': false,
      'label': 'Lines',
      'labelKey': 'extension.com_example_s050_local_grid.asset.lines',
      'childDocType': {
        'name': 'AssetLine',
        'label': 'Asset line',
        'labelKey': 'extension.com_example_s050_local_grid.asset_line.label',
        'fields': [
          {
            'name': 'sku',
            'type': 'text',
            'required': true,
            'maxLength': 80,
            'label': 'SKU',
            'labelKey': 'extension.com_example_s050_local_grid.asset_line.sku',
          },
          {
            'name': 'lineQuantity',
            'type': 'integer',
            'required': true,
            'minValue': 1,
            'label': 'Line quantity',
            'labelKey':
                'extension.com_example_s050_local_grid.asset_line.quantity',
          },
        ],
      },
    },
  ],
  'ui': {
    'listColumns': ['name', 'quantity', 'secret'],
    'formFields': ['name', 'quantity', 'secret', 'lines'],
    'detailFields': ['name', 'quantity', 'lines'],
  },
};

void main() {
  setUpAll(sqfliteFfiInit);

  late Directory temporary;
  late String databasePath;
  late LocalExtensionStore store;
  late Map<String, dynamic> definitionJson;

  Future<void> openStore({bool authenticateOwner = true}) async {
    store = await LocalExtensionStore.open(
      factory: databaseFactoryFfiNoIsolate,
      path: databasePath,
      enforceLocalIdentity: true,
      singleInstance: false,
      clock: () => DateTime.utc(2026, 12, 2, 10),
    );
    if (authenticateOwner) {
      await store.authenticateLocalOwner(
        username: _ownerUsername,
        password: _ownerPassword,
      );
    }
  }

  Future<LocalExtensionRecord> seedAsset({
    required String recordId,
    required String name,
    required int quantity,
    String? secret,
    List<Map<String, Object?>> lines = const [],
  }) => store.createRecord(
    moduleId: _moduleId,
    docTypeName: 'Asset',
    recordId: recordId,
    scope: _scope,
    values: {
      'name': name,
      'quantity': quantity,
      'secret': ?secret,
      'lines': lines,
    },
  );

  Future<void> installMemberReadPolicies() async {
    final member = await store.createLocalUser(
      username: _memberUsername,
      displayName: 'S050 Grid Member',
      password: _memberPassword,
    );
    final role = await store.createLocalRole(name: 'S050 Grid Reader');
    await store.assignLocalRole(userId: member.userId, roleId: role.roleId);
    await store.setLocalRolePermission(
      roleId: role.roleId,
      permission: 'platform.records.read',
      effect: LocalPermissionEffect.allow,
    );
    await store.setLocalRolePermission(
      roleId: role.roleId,
      permission: 'platform.records.update',
      effect: LocalPermissionEffect.allow,
    );
    await store.setLocalRecordPolicy(
      roleId: role.roleId,
      moduleId: _moduleId,
      docTypeName: 'Asset',
      operation: 'read',
      effect: 'ALLOW',
      predicate: {'op': 'true'},
    );
    await store.setLocalRecordPolicy(
      roleId: role.roleId,
      moduleId: _moduleId,
      docTypeName: 'Asset',
      operation: 'update',
      effect: 'ALLOW',
      predicate: {'op': 'true'},
    );

    final policyDatabase = await databaseFactoryFfiNoIsolate.openDatabase(
      databasePath,
      options: OpenDatabaseOptions(singleInstance: false),
    );
    final transactions = LocalStoreTransactionCoordinator(
      policyDatabase,
      databasePath,
    );
    final ownerIdentity = LocalIdentityRepository(
      transactions: transactions,
      enforceIdentity: true,
      clock: () => DateTime.utc(2026, 12, 2, 10),
    );
    await ownerIdentity.authenticateLocalOwner(
      username: _ownerUsername,
      password: _ownerPassword,
    );
    final fieldPolicies = LocalRecordFieldPermissionsRepository(
      transactions: transactions,
      identity: ownerIdentity,
      schema: LocalSchemaRepository(
        transactions: transactions,
        identity: ownerIdentity,
      ),
    );
    for (final fieldName in const ['name', 'quantity']) {
      await fieldPolicies.setPolicy(
        roleId: role.roleId,
        moduleId: _moduleId,
        docTypeName: 'Asset',
        fieldPath: fieldName,
        operation: 'read',
        effect: 'ALLOW',
      );
      await fieldPolicies.setPolicy(
        roleId: role.roleId,
        moduleId: _moduleId,
        docTypeName: 'Asset',
        fieldPath: fieldName,
        operation: 'update',
        effect: 'ALLOW',
      );
    }
    await fieldPolicies.setPolicy(
      roleId: role.roleId,
      moduleId: _moduleId,
      docTypeName: 'Asset',
      fieldPath: 'secret',
      operation: 'read',
      effect: 'DENY',
    );
    await fieldPolicies.setPolicy(
      roleId: role.roleId,
      moduleId: _moduleId,
      docTypeName: 'Asset',
      fieldPath: 'secret',
      operation: 'update',
      effect: 'DENY',
    );
    ownerIdentity.signOutLocalOwner();
    await transactions.close();
  }

  Future<void> setParentWriteFailureTrigger({required bool enabled}) async {
    final database = await databaseFactoryFfi.openDatabase(
      databasePath,
      options: OpenDatabaseOptions(singleInstance: false),
    );
    if (enabled) {
      await database.execute('''
        CREATE TRIGGER fail_s050_parent_write
        BEFORE UPDATE ON local_extension_records
        WHEN OLD.record_id = 'asset-child-001'
        BEGIN
          SELECT RAISE(ABORT, 'S050 controlled parent write failure');
        END
      ''');
    } else {
      await database.execute('DROP TRIGGER fail_s050_parent_write');
    }
    await database.close();
  }

  setUp(() async {
    temporary = await Directory.systemTemp.createTemp('ventio_s050_grid_ui_');
    databasePath =
        '${temporary.path}${Platform.pathSeparator}workspace.sqlite3';
    definitionJson = _assetDocType();
    await openStore(authenticateOwner: false);
    await store.createLocalWorkspace(
      workspaceName: 'S050 local grid workspace',
      ownerDisplayName: 'S050 Grid Owner',
      username: _ownerUsername,
      password: _ownerPassword,
    );
    await store.createExtension(
      moduleId: _moduleId,
      displayName: 'S050 Local Grid',
      description: 'Synthetic local grid widget fixture.',
    );
    await store.saveDocType(definitionJson);
    await store.activate(_moduleId);
  });

  tearDown(() async {
    store.signOutLocalOwner();
    await store.close();
    await temporary.delete(recursive: true);
  });

  Widget app() => MaterialApp(
    home: DynamicRecordGridPage(
      store: store,
      applicationService: LocalApplicationService(store),
      moduleId: _moduleId,
      definition: DocTypeDefinition.fromJson(definitionJson),
      scope: _scope,
      attachmentServiceFactory: (_) async {
        throw StateError('Attachments are outside this grid test.');
      },
    ),
  );

  Future<void> reveal(WidgetTester tester, Finder finder) async {
    await tester.scrollUntilVisible(
      finder,
      420,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
  }

  Future<void> pumpUntilReady(WidgetTester tester, Finder finder) async {
    for (var attempt = 0; attempt < 100; attempt++) {
      if (finder.evaluate().isNotEmpty) return;
      await tester.pump(const Duration(milliseconds: 100));
    }
    fail('Timed out waiting for the local record details projection.');
  }

  testWidgets(
    'S050 validates text and numeric edits at the trusted write boundary',
    (tester) async {
      final semantics = tester.ensureSemantics();
      await seedAsset(
        recordId: 'asset-edit-001',
        name: 'Before edit',
        quantity: 2,
      );
      await tester.pumpWidget(app());
      await tester.pumpAndSettle();
      expect(find.text('Before edit'), findsOneWidget);
      expect(find.text('2'), findsOneWidget);

      final nameCell = find.byKey(
        const ValueKey('s050-grid-cell:asset-edit-001:name'),
      );
      await tester.tap(nameCell, kind: PointerDeviceKind.mouse);
      await tester.pump();
      expect(tester.widget<Focus>(nameCell).focusNode!.hasFocus, isTrue);
      final nameEditor = find.byKey(
        const ValueKey('s050-grid-editor:asset-edit-001:name'),
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(nameEditor, findsNothing, reason: 'Enter does not start editing');
      await tester.sendKeyEvent(LogicalKeyboardKey.f2);
      await tester.pumpAndSettle();
      expect(nameEditor, findsOneWidget);
      await tester.enterText(nameEditor, 'Updated from grid');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      var persisted = (await store.getRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        recordId: 'asset-edit-001',
        scope: _scope,
      ))!;
      expect(persisted.values['name'], 'Updated from grid');

      final quantityCell = find.byKey(
        const ValueKey('s050-grid-cell:asset-edit-001:quantity'),
      );
      await pumpUntilReady(tester, find.text('Updated from grid'));
      await tester.tap(quantityCell, kind: PointerDeviceKind.mouse);
      await tester.pump();
      expect(tester.widget<Focus>(quantityCell).focusNode!.hasFocus, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.f2);
      await tester.pumpAndSettle();
      final quantityEditor = find.byKey(
        const ValueKey('s050-grid-editor:asset-edit-001:quantity'),
      );
      expect(quantityEditor, findsOneWidget);
      await tester.enterText(quantityEditor, 'not-an-integer');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      persisted = (await store.getRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        recordId: 'asset-edit-001',
        scope: _scope,
      ))!;
      expect(persisted.values['quantity'], 2);
      expect(
        quantityEditor,
        findsOneWidget,
        reason: 'failed validation retains editor',
      );
      expect(
        tester
                .getSemantics(
                  find.descendant(
                    of: quantityEditor,
                    matching: find.byType(EditableText),
                  ),
                )
                .flagsCollection
                .isFocused ==
            Tristate.isTrue,
        isTrue,
        reason: 'failed validation retains the editor focus',
      );

      await tester.enterText(quantityEditor, '7');
      await tester.tap(nameCell, kind: PointerDeviceKind.mouse);
      await tester.pumpAndSettle();
      expect(quantityEditor, findsNothing);
      persisted = (await store.getRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        recordId: 'asset-edit-001',
        scope: _scope,
      ))!;
      expect(persisted.values['quantity'], 7);
      semantics.dispose();
    },
  );

  testWidgets(
    'S050 keyboard focus traverses cells and Escape cancels editing',
    (tester) async {
      await seedAsset(
        recordId: 'asset-keyboard-001',
        name: 'Keyboard row',
        quantity: 3,
      );
      await seedAsset(
        recordId: 'asset-keyboard-002',
        name: 'Second keyboard row',
        quantity: 6,
      );
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(app());
      await tester.pumpAndSettle();
      final firstCell = find.byKey(
        const ValueKey('s050-grid-cell:asset-keyboard-001:name'),
      );
      final nextCell = find.byKey(
        const ValueKey('s050-grid-cell:asset-keyboard-001:quantity'),
      );
      await tester.tap(firstCell);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      expect(
        tester.getSemantics(nextCell).flagsCollection.isFocused ==
            Tristate.isTrue,
        isTrue,
        reason: 'Tab advances row-major to the next visible editable cell',
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.f2);
      await tester.pumpAndSettle();
      final editor = find.byKey(
        const ValueKey('s050-grid-editor:asset-keyboard-001:quantity'),
      );
      expect(editor, findsOneWidget);
      await tester.enterText(editor, '99');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(editor, findsNothing);
      expect(
        (await store.getRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: 'asset-keyboard-001',
          scope: _scope,
        ))!.values['quantity'],
        3,
        reason: 'Escape restores the previously persisted value',
      );

      final previousCell = find.byKey(
        const ValueKey('s050-grid-cell:asset-keyboard-001:name'),
      );
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pumpAndSettle();
      expect(
        tester.getSemantics(previousCell).flagsCollection.isFocused ==
            Tristate.isTrue,
        isTrue,
        reason: 'Shift+Tab traverses backward in row-major visible order',
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pumpAndSettle();
      expect(
        tester
                .getSemantics(
                  find.byKey(
                    const ValueKey('s050-grid-cell:asset-keyboard-002:name'),
                  ),
                )
                .flagsCollection
                .isFocused ==
            Tristate.isTrue,
        isTrue,
        reason: 'arrows navigate cells when no text editor is active',
      );
      semantics.dispose();
    },
  );

  // Owner/member password verification and live S043 fixture setup exceed the
  // shared one-minute Windows widget budget on this host.
  testWidgets(
    'S050 member grid omits S043-denied field names and values',
    (tester) async {
      final memberRecord = await tester.runAsync(() async {
        await seedAsset(
          recordId: 'asset-protected-001',
          name: 'Visible asset',
          quantity: 4,
          secret: _protectedSentinel,
        );
        await seedAsset(
          recordId: 'asset-protected-002',
          name: 'Second visible asset',
          quantity: 5,
          secret: 'S050-SECOND-PROTECTED-SENTINEL-9640',
        );
        await installMemberReadPolicies();
        await store.internalAuthenticateLocalUser(
          username: _memberUsername,
          password: _memberPassword,
        );

        final record = await LocalApplicationService(store).getRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: 'asset-protected-001',
          scope: _scope,
        );
        await expectLater(
          LocalApplicationService(store).updateRecord(
            moduleId: _moduleId,
            docTypeName: 'Asset',
            recordId: 'asset-protected-001',
            scope: _scope,
            expectedRevision: record!.revision,
            values: {'secret': 'S050-UNAUTHORIZED-PATCH-SENTINEL-ACD1'},
          ),
          throwsA(
            isA<ExtensionStoreException>().having(
              (error) => error.code,
              'code',
              'LOCAL_FIELD_PERMISSION_DENIED',
            ),
          ),
        );
        return record;
      });
      expect(memberRecord, isNotNull);

      await tester.pumpWidget(app());
      await tester.pumpAndSettle();
      expect(find.text('Visible asset'), findsOneWidget);
      expect(find.text(_protectedSentinel), findsNothing);
      expect(find.text('Secret'), findsNothing);
      expect(
        find.byKey(const ValueKey('s050-grid-cell:asset-protected-001:secret')),
        findsNothing,
      );
      expect(
        tester
            .widgetList<EditableText>(find.byType(EditableText))
            .every(
              (editor) => !editor.controller.text.contains(_protectedSentinel),
            ),
        isTrue,
      );
      final semantics = tester.ensureSemantics();
      final firstNameCell = find.byKey(
        const ValueKey('s050-grid-cell:asset-protected-001:name'),
      );
      final firstQuantityCell = find.byKey(
        const ValueKey('s050-grid-cell:asset-protected-001:quantity'),
      );
      final nextRowNameCell = find.byKey(
        const ValueKey('s050-grid-cell:asset-protected-002:name'),
      );
      await tester.tap(firstNameCell);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      expect(
        tester.getSemantics(firstQuantityCell).flagsCollection.isFocused ==
            Tristate.isTrue,
        isTrue,
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      expect(
        tester.getSemantics(nextRowNameCell).flagsCollection.isFocused ==
            Tristate.isTrue,
        isTrue,
        reason: 'Tab skips the denied secret field and continues row-major',
      );
      final authorized = await LocalApplicationService(
        store,
      ).listRecords(moduleId: _moduleId, docTypeName: 'Asset', scope: _scope);
      expect(authorized.map((record) => record.values['name']), [
        'Visible asset',
        'Second visible asset',
      ]);
      expect(
        authorized.every((record) => !record.values.containsKey('secret')),
        isTrue,
      );
      expect(
        authorized.any(
          (record) => canonicalJson(record.values).contains(_protectedSentinel),
        ),
        isFalse,
      );
      await tester.pumpWidget(const SizedBox.shrink());
      final ownerRecord = await tester.runAsync(() async {
        store.signOutLocalOwner();
        await store.authenticateLocalOwner(
          username: _ownerUsername,
          password: _ownerPassword,
        );
        return store.getRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: 'asset-protected-001',
          scope: _scope,
        );
      });
      expect(ownerRecord, isNotNull);
      expect(
        ownerRecord!.values['secret'],
        _protectedSentinel,
        reason: 'the hidden column did not authorize a direct member patch',
      );
      semantics.dispose();
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );

  // This case verifies invalid and failed transactional edits before a final
  // successful aggregate save against the local SQLite workspace.
  testWidgets(
    'S050 child reorder and edits save once through parent aggregate',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final created = await seedAsset(
        recordId: 'asset-child-001',
        name: 'Parent asset',
        quantity: 2,
        lines: const [
          {'sku': 'SKU-A', 'lineQuantity': 1},
          {'sku': 'SKU-B', 'lineQuantity': 2},
        ],
      );
      final before = created;

      // Read internal identities from this disposable fixture, never from
      // the public record projection.
      Future<List<String>> persistedChildIds() async {
        final database = await databaseFactoryFfiNoIsolate.openDatabase(
          databasePath,
          options: OpenDatabaseOptions(singleInstance: false),
        );
        try {
          final rows = await database.query(
            'local_extension_records',
            columns: ['data_json'],
            where:
                'record_id = ? AND module_id = ? AND doctype_name = ? '
                'AND organization_id = ? AND company_id = ? AND branch_id = ?',
            whereArgs: [
              'asset-child-001',
              _moduleId,
              'Asset',
              _scope.organizationId,
              _scope.companyId,
              _scope.branchId,
            ],
          );
          expect(rows, hasLength(1));
          final values = jsonDecode(rows.single['data_json']! as String) as Map;
          final lines = values['lines'] as List;
          expect(lines, hasLength(2));
          return [
            for (final line in lines)
              (line as Map)[childRowIdentityKey] as String,
          ];
        } finally {
          await database.close();
        }
      }

      final initialIds = (await tester.runAsync(persistedChildIds))!;
      expect(initialIds, everyElement(isNotEmpty));
      expect(initialIds.toSet(), hasLength(2));
      await tester.pumpWidget(app());
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('s050-grid-open-record:asset-child-001')),
      );
      final detailsRoute = find.byKey(
        const ValueKey('dynamic-record-details:asset-child-001'),
      );
      await pumpUntilReady(tester, detailsRoute);
      final editAction = find.descendant(
        of: detailsRoute,
        matching: find.byIcon(Icons.edit_outlined),
      );
      await pumpUntilReady(tester, editAction);
      await tester.tap(editAction.hitTestable().last);
      await tester.pumpAndSettle();

      final moveUp = find.byIcon(Icons.arrow_upward);
      await pumpUntilReady(tester, moveUp);
      expect(moveUp, findsNWidgets(2));
      final reorderButton =
          find
                  .ancestor(of: moveUp.at(1), matching: find.byType(IconButton))
                  .evaluate()
                  .single
                  .widget
              as IconButton;
      reorderButton.onPressed!.call();
      await tester.pump();
      Future<void> pressSave() async {
        final saveButton =
            find
                    .ancestor(
                      of: find.byIcon(Icons.save_outlined).last,
                      matching: find.byType(FilledButton),
                    )
                    .evaluate()
                    .single
                    .widget
                as FilledButton;
        final save = saveButton.onPressed!;
        await tester.runAsync(() async {
          await (save as dynamic)().timeout(const Duration(seconds: 15));
        });
      }

      final skuEditors = find.byWidgetPredicate(
        (widget) =>
            widget is TextFormField &&
            widget.key is ValueKey<String> &&
            (widget.key! as ValueKey<String>).value.endsWith(':sku:text'),
      );
      final lineQuantityEditors = find.byWidgetPredicate(
        (widget) =>
            widget is TextFormField &&
            widget.key is ValueKey<String> &&
            (widget.key! as ValueKey<String>).value.endsWith(
              ':lineQuantity:text',
            ),
      );
      expect(skuEditors, findsNWidgets(2));
      expect(lineQuantityEditors, findsNWidgets(2));
      await tester.enterText(skuEditors.first, 'SKU-B-UPDATED');
      await tester.enterText(lineQuantityEditors.first, '0');
      await tester.pump();
      await pressSave();
      await tester.pump();

      final rejected = (await store.getRecord(
        moduleId: _moduleId,
        docTypeName: 'Asset',
        recordId: 'asset-child-001',
        scope: _scope,
      ))!;
      expect(rejected.revision, before.revision);
      expect(
        canonicalJson(rejected.values['lines']),
        canonicalJson(before.values['lines']),
        reason:
            'invalid mixed parent/child edits persist no partial child changes',
      );
      expect(await tester.runAsync(persistedChildIds), initialIds);

      await tester.enterText(lineQuantityEditors.first, '3');
      await tester.pump();
      await tester.runAsync(() => setParentWriteFailureTrigger(enabled: true));
      await pressSave();

      final failedWrite = await tester.runAsync(
        () => store.getRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: 'asset-child-001',
          scope: _scope,
        ),
      );
      expect(failedWrite, isNotNull);
      expect(failedWrite!.revision, before.revision);
      expect(
        canonicalJson(failedWrite.values['lines']),
        canonicalJson(before.values['lines']),
        reason: 'failed parent transaction rolls back mixed child changes',
      );
      expect(await tester.runAsync(persistedChildIds), initialIds);
      await tester.runAsync(() => setParentWriteFailureTrigger(enabled: false));

      await pressSave();
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();

      final saved = await tester.runAsync(
        () => store.getRecord(
          moduleId: _moduleId,
          docTypeName: 'Asset',
          recordId: 'asset-child-001',
          scope: _scope,
        ),
      );
      expect(saved, isNotNull);
      final savedLines = (saved!.values['lines'] as List).cast<Map>();
      expect(saved.revision, before.revision + 1);
      expect(savedLines.map((line) => line['sku']), ['SKU-B-UPDATED', 'SKU-A']);
      expect(savedLines.map((line) => line['lineQuantity']), [3, 1]);
      expect(
        await tester.runAsync(persistedChildIds),
        initialIds.reversed.toList(),
        reason: 'aggregate save preserves both original row identities',
      );
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );

  // This single case seeds and pages the full bounded 1,000-row window on
  // Windows; retain its exact ceiling and assertions under a scoped budget.
  testWidgets(
    'S050 uses stable ties and stops at 1,000 with generic lookahead',
    (tester) async {
      final semantics = tester.ensureSemantics();
      tester.view.physicalSize = const Size(1200, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.runAsync(() async {
        await seedAsset(
          recordId: 'asset-0000',
          name: 'Same sort key',
          quantity: 1,
        );
        final database = await databaseFactoryFfiNoIsolate.openDatabase(
          databasePath,
          options: OpenDatabaseOptions(singleInstance: false),
        );
        try {
          final batch = database.batch();
          final timestamp = DateTime.utc(2026, 12, 3).toIso8601String();
          for (var index = 1; index < 1001; index++) {
            final recordSuffix = index.toString().padLeft(4, '0');
            batch.insert('local_extension_records', {
              'record_id': 'asset-$recordSuffix',
              'module_id': _moduleId,
              'doctype_name': 'Asset',
              'organization_id': _scope.organizationId,
              'company_id': _scope.companyId,
              'branch_id': _scope.branchId,
              'data_json': canonicalJson({
                'name': 'Same sort key',
                'quantity': index + 1,
                'lines': const [],
              }),
              'schema_version': 1,
              'revision': 1,
              'created_at_utc': timestamp,
              'updated_at_utc': timestamp,
            });
          }
          await batch.commit(noResult: true);
        } finally {
          await database.close();
        }
      });
      await tester.pumpWidget(app());
      await tester.pumpAndSettle();
      final firstAction = find.byKey(
        const ValueKey('s050-grid-open-record:asset-0000'),
      );
      final secondAction = find.byKey(
        const ValueKey('s050-grid-open-record:asset-0001'),
      );
      expect(firstAction, findsOneWidget);
      expect(secondAction, findsOneWidget);
      expect(
        tester.getTopLeft(firstAction).dy,
        lessThan(tester.getTopLeft(secondAction).dy),
      );
      expect(
        find.byKey(const ValueKey('s050-grid-open-record:asset-0050')),
        findsNothing,
      );
      await reveal(
        tester,
        find.byKey(const ValueKey('s050-grid-open-record:asset-0049')),
      );
      expect(
        find.byKey(const ValueKey('s050-grid-open-record:asset-0049')),
        findsOneWidget,
      );

      final nextPage = find.byKey(const ValueKey('s050-grid-page-next'));
      final previousPage = find.byKey(
        const ValueKey('s050-grid-page-previous'),
      );
      await reveal(tester, previousPage);
      expect(
        tester.getSemantics(previousPage).flagsCollection.isEnabled ==
            Tristate.isTrue,
        isFalse,
        reason: 'previous page is disabled at the first local page',
      );
      await reveal(tester, nextPage);
      await tester.tap(nextPage);
      await tester.pumpAndSettle();
      await reveal(
        tester,
        find.byKey(const ValueKey('s050-grid-open-record:asset-0050')),
      );
      expect(
        find.byKey(const ValueKey('s050-grid-open-record:asset-0050')),
        findsOneWidget,
      );
      await reveal(tester, previousPage);
      await tester.tap(previousPage);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('s050-grid-open-record:asset-0000')),
        findsOneWidget,
        reason: 'previous-page navigation returns to the prior stable row set',
      );
      for (var pageIndex = 1; pageIndex < 20; pageIndex++) {
        await reveal(tester, nextPage);
        await tester.tap(nextPage);
        await tester.pumpAndSettle();
      }
      final firstPageTwentyAction = find.byKey(
        const ValueKey('s050-grid-open-record:asset-0950'),
      );
      await reveal(tester, firstPageTwentyAction);
      expect(firstPageTwentyAction, findsOneWidget);
      final lastAction = find.byKey(
        const ValueKey('s050-grid-open-record:asset-0999'),
      );
      await reveal(tester, lastAction);
      expect(lastAction, findsOneWidget);
      expect(
        find.byKey(const ValueKey('s050-grid-open-record:asset-1000')),
        findsNothing,
      );
      final limitMessage = find.textContaining('Further records are not shown');
      expect(limitMessage, findsOneWidget);
      await tester.ensureVisible(limitMessage);
      await tester.pumpAndSettle();
      final limitLabel = tester.getSemantics(limitMessage).label;
      expect(limitLabel, isNot(contains('1000')));
      expect(limitLabel, isNot(contains('1001')));
      await reveal(tester, nextPage);
      expect(
        tester.getSemantics(nextPage).flagsCollection.isEnabled ==
            Tristate.isTrue,
        isFalse,
        reason: 'the 1,000-record session ceiling disables further paging',
      );
      expect(find.text('asset-1000'), findsNothing);
      expect(find.text('1001'), findsNothing);
      semantics.dispose();
    },
    timeout: const Timeout(Duration(minutes: 5)),
  );
}
