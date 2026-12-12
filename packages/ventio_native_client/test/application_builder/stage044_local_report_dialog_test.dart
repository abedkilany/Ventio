import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_native_client/src/application_builder/extension_details_page.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/identity/local_identity_repository.dart';
import 'package:ventio_native_client/src/local_data/local_store_transaction.dart';
import 'package:ventio_native_client/src/records/local_record_field_permissions_repository.dart';
import 'package:ventio_native_client/src/schema/local_schema_repository.dart';

// S044-REPORT01, S044-COLS01 and S044-NAV01. These widget assertions exercise
// the saved report action on the real ExtensionDetailsPage and use its
// same-store LocalApplicationService authorization boundary.
const _moduleId = 'com.example.s044_report_dialog';
const _ownerPassword = 'S044-Dialog-Owner-Password-2026!';
const _memberPassword = 'S044-Dialog-Member-Password-2026!';
const _scope = RecordScope(
  organizationId: 'org-one',
  companyId: 'company-one',
  branchId: 'branch-one',
);
const _privateDepartmentOne = 'S044-HIDDEN-DEPARTMENT-ONE';
const _privateDepartmentTwo = 'S044-HIDDEN-DEPARTMENT-TWO';
const _privateAmountOne = 311;
const _privateAmountTwo = 719;

Map<String, dynamic> _assetDocType() => {
  'name': 'Asset',
  'moduleId': _moduleId,
  'schemaVersion': 1,
  'kind': 'operational',
  'label': 'Asset',
  'labelKey': 'extension.com_example_s044_report_dialog.asset.name',
  'operations': ['read', 'create', 'update', 'delete'],
  'permissions': {
    'read': 'extension.com_example_s044_report_dialog.asset.read',
    'create': 'extension.com_example_s044_report_dialog.asset.create',
    'update': 'extension.com_example_s044_report_dialog.asset.update',
    'delete': 'extension.com_example_s044_report_dialog.asset.delete',
  },
  'fields': [
    {
      'name': 'name',
      'type': 'text',
      'required': true,
      'maxLength': 120,
      'label': 'Name',
      'labelKey': 'extension.com_example_s044_report_dialog.asset.field.name',
    },
    {
      'name': 'department',
      'type': 'text',
      'required': true,
      'maxLength': 120,
      'label': 'Department',
      'labelKey':
          'extension.com_example_s044_report_dialog.asset.field.department',
    },
    {
      'name': 'amount',
      'type': 'integer',
      'required': true,
      'label': 'Amount',
      'labelKey': 'extension.com_example_s044_report_dialog.asset.field.amount',
    },
  ],
  'ui': {
    'listColumns': ['name'],
    'formFields': ['name', 'department', 'amount'],
    'detailFields': ['name', 'department', 'amount'],
  },
};

Map<String, dynamic> _report({
  required String id,
  required String label,
  required String labelKey,
  required String groupBy,
  required String aggregateId,
  required String aggregateOperation,
  String? aggregateField,
}) => {
  'id': id,
  'docType': 'Asset',
  'label': label,
  'labelKey': labelKey,
  'filters': const <String>[],
  'groupBy': groupBy,
  'sortBy': groupBy,
  'descending': false,
  'aggregates': [
    {
      'id': aggregateId,
      'operation': aggregateOperation,
      'field': ?aggregateField,
      'label': aggregateId,
      'labelKey': '$labelKey.$aggregateId',
    },
  ],
};

void main() {
  setUpAll(sqfliteFfiInit);

  late Directory temporary;
  late String databasePath;
  late LocalExtensionStore store;
  late Database fieldDatabase;
  late LocalStoreTransactionCoordinator fieldTransactions;
  late LocalIdentityRepository fieldOwnerIdentity;
  late LocalRecordFieldPermissionsRepository fieldPermissions;
  late String memberId;
  late String memberRoleId;

  Future<void> authenticateOwner() async {
    await store.internalAuthenticateLocalUser(
      username: 'workspace-owner',
      password: _ownerPassword,
    );
  }

  Future<void> authenticateMember() async {
    await store.internalAuthenticateLocalUser(
      username: 'Report.Dialog.Member',
      password: _memberPassword,
    );
  }

  Future<void> allowMember(String permission) async {
    await authenticateOwner();
    await store.setLocalRolePermission(
      roleId: memberRoleId,
      permission: permission,
      effect: LocalPermissionEffect.allow,
    );
  }

  Future<void> waitFor(WidgetTester tester, Finder finder) async {
    final deadline = Stopwatch()..start();
    while (finder.evaluate().isEmpty &&
        deadline.elapsed < const Duration(seconds: 8)) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(
      finder,
      findsOneWidget,
      reason:
          'Visible text: ${tester.widgetList<Text>(find.byType(Text)).map((text) => text.data).whereType<String>().join(' | ')}',
    );
  }

  Future<void> openReport(
    WidgetTester tester,
    String reportId, {
    bool denied = false,
  }) async {
    tester.view.physicalSize = const Size(1200, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.runAsync(() async {
      await tester.pumpWidget(
        MaterialApp(
          home: ExtensionDetailsPage(
            store: store,
            moduleId: _moduleId,
            scope: _scope,
          ),
        ),
      );
    });
    final reportTile = find.widgetWithText(ListTile, '$reportId · Asset');
    final deadline = Stopwatch()..start();
    while (find.byType(CircularProgressIndicator).evaluate().isNotEmpty &&
        deadline.elapsed < const Duration(seconds: 8)) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(find.byType(CircularProgressIndicator), findsNothing);
    if (reportTile.evaluate().isEmpty) {
      await tester.scrollUntilVisible(
        reportTile,
        260,
        scrollable: find.byType(Scrollable).first,
      );
    }
    final runButton = find.descendant(
      of: reportTile,
      matching: find.byTooltip('Run local report'),
    );
    final runAction = find.ancestor(
      of: runButton,
      matching: find.byType(IconButton),
    );
    await Scrollable.ensureVisible(tester.element(runButton), alignment: 0.5);
    await tester.pumpAndSettle();
    final actionReady = Stopwatch()..start();
    while (actionReady.elapsed < const Duration(seconds: 8)) {
      if (runAction.evaluate().length == 1 &&
          tester.widget<IconButton>(runAction).onPressed != null &&
          runButton.hitTestable().evaluate().length == 1) {
        break;
      }
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(runButton.hitTestable(), findsOneWidget);
    expect(tester.widget<IconButton>(runAction).onPressed, isNotNull);
    await tester.runAsync(() => tester.tap(runAction.hitTestable()));
    await waitFor(
      tester,
      denied
          ? find.text(
              'The local report could not be completed. Stage: filter access.',
            )
          : find.byType(Dialog),
    );
    await tester.pumpAndSettle();
    if (!denied) {
      final label = reportId == 'department_totals'
          ? 'Department totals'
          : 'Asset counts by name';
      expect(
        find.descendant(of: find.byType(Dialog), matching: find.text(label)),
        findsOneWidget,
      );
    }
  }

  setUp(() async {
    temporary = await Directory.systemTemp.createTemp(
      'ventio_s044_report_dialog_',
    );
    addTearDown(() => temporary.delete(recursive: true));
    databasePath =
        '${temporary.path}${Platform.pathSeparator}workspace.sqlite3';
    store = await LocalExtensionStore.open(
      factory: databaseFactoryFfiNoIsolate,
      path: databasePath,
    );
    addTearDown(() async {
      store.signOutLocalOwner();
      await store.close();
    });
    await store.createLocalWorkspace(
      workspaceName: 'S044 report dialog workspace',
      ownerDisplayName: 'Workspace Owner',
      username: 'workspace-owner',
      password: _ownerPassword,
    );
    final member = await store.createLocalUser(
      username: 'Report.Dialog.Member',
      displayName: 'Report Dialog Member',
      password: _memberPassword,
    );
    memberId = member.userId;
    final role = await store.createLocalRole(name: 'Report dialog reader');
    memberRoleId = role.roleId;
    await store.assignLocalRole(userId: memberId, roleId: memberRoleId);

    await store.createExtension(
      moduleId: _moduleId,
      displayName: 'Report dialog fixture',
      description: 'Synthetic local records for the S044 report dialog.',
    );
    await store.saveDocType(_assetDocType());
    await store.activate(_moduleId);
    await store.saveReportDefinition(
      moduleId: _moduleId,
      metadata: _report(
        id: 'department_totals',
        label: 'Department totals',
        labelKey:
            'extension.com_example_s044_report_dialog.report.department_totals',
        groupBy: 'department',
        aggregateId: 'total',
        aggregateOperation: 'sum',
        aggregateField: 'amount',
      ),
    );
    await store.saveReportDefinition(
      moduleId: _moduleId,
      metadata: _report(
        id: 'asset_counts_by_name',
        label: 'Asset counts by name',
        labelKey:
            'extension.com_example_s044_report_dialog.report.asset_counts_by_name',
        groupBy: 'name',
        aggregateId: 'count',
        aggregateOperation: 'count',
      ),
    );
    await store.createRecord(
      moduleId: _moduleId,
      docTypeName: 'Asset',
      recordId: 'asset-one',
      scope: _scope,
      values: const {
        'name': 'Asset One',
        'department': _privateDepartmentOne,
        'amount': _privateAmountOne,
      },
    );
    await store.createRecord(
      moduleId: _moduleId,
      docTypeName: 'Asset',
      recordId: 'asset-two',
      scope: _scope,
      values: const {
        'name': 'Asset Two',
        'department': _privateDepartmentTwo,
        'amount': _privateAmountTwo,
      },
    );

    fieldDatabase = await databaseFactoryFfiNoIsolate.openDatabase(
      databasePath,
      options: OpenDatabaseOptions(singleInstance: false),
    );
    fieldTransactions = LocalStoreTransactionCoordinator(
      fieldDatabase,
      databasePath,
    );
    addTearDown(fieldTransactions.close);
    fieldOwnerIdentity = LocalIdentityRepository(
      transactions: fieldTransactions,
      enforceIdentity: true,
      clock: DateTime.now,
    );
    addTearDown(fieldOwnerIdentity.signOutLocalOwner);
    final schema = LocalSchemaRepository(
      transactions: fieldTransactions,
      identity: fieldOwnerIdentity,
    );
    fieldPermissions = LocalRecordFieldPermissionsRepository(
      transactions: fieldTransactions,
      identity: fieldOwnerIdentity,
      schema: schema,
    );
    await fieldOwnerIdentity.authenticateLocalOwner(
      username: 'workspace-owner',
      password: _ownerPassword,
    );
    await fieldPermissions.setPolicy(
      roleId: memberRoleId,
      moduleId: _moduleId,
      docTypeName: 'Asset',
      fieldPath: 'name',
      operation: 'read',
      effect: 'ALLOW',
    );
  });

  testWidgets('owner sees the saved local report result dialog', (
    tester,
  ) async {
    await tester.runAsync(authenticateOwner);
    await openReport(tester, 'department_totals');

    expect(find.text('2 records'), findsOneWidget);
    final summaryTable = find.descendant(
      of: find.byType(Dialog),
      matching: find.byType(DataTable),
    );
    expect(summaryTable, findsOneWidget);
    expect(
      find.descendant(of: summaryTable, matching: find.text('Department')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: summaryTable, matching: find.text('total')),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: summaryTable,
        matching: find.text(_privateDepartmentOne),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: summaryTable,
        matching: find.text(_privateDepartmentTwo),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: summaryTable, matching: find.text('311')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: summaryTable, matching: find.text('719')),
      findsOneWidget,
    );
    final table = tester.widget<DataTable>(summaryTable);
    expect(
      table.rows.map(
        (row) => row.cells.map((cell) => (cell.child as Text).data).toList(),
      ),
      [
        [_privateDepartmentOne, '311'],
        [_privateDepartmentTwo, '719'],
        ['Grand total', '1030'],
      ],
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('granted member dialog contains no unreadable field values', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await allowMember('platform.extensions.read');
      await allowMember('platform.records.read');
      await store.setLocalRecordPolicy(
        roleId: memberRoleId,
        moduleId: _moduleId,
        docTypeName: 'Asset',
        operation: 'read',
        effect: 'ALLOW',
        predicate: const {'op': 'true'},
      );
      await authenticateMember();
    });
    await openReport(tester, 'asset_counts_by_name');

    final reportDialog = find.byType(Dialog);
    final dialog = find.descendant(
      of: reportDialog,
      matching: find.byWidgetPredicate(
        (widget) =>
            widget is Scrollable && widget.axisDirection == AxisDirection.down,
      ),
    );
    expect(dialog, findsOneWidget);
    final extension = await tester.runAsync(
      () => store.getExtension(_moduleId),
    );
    expect(extension, isNotNull);
    expect(find.text('2 records'), findsOneWidget);
    expect(find.textContaining('Asset One'), findsOneWidget);
    expect(find.textContaining('Asset Two'), findsOneWidget);
    final summaryTable = find.descendant(
      of: find.byType(Dialog),
      matching: find.byType(DataTable),
    );
    expect(summaryTable, findsOneWidget);
    expect(
      find.descendant(of: summaryTable, matching: find.text('Name')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: summaryTable, matching: find.text('count')),
      findsOneWidget,
    );
    final table = tester.widget<DataTable>(summaryTable);
    expect(
      table.rows.map(
        (row) => row.cells.map((cell) => (cell.child as Text).data).toList(),
      ),
      [
        ['Asset One', '1'],
        ['Asset Two', '1'],
        ['Grand total', '2'],
      ],
    );
    expect(
      find.descendant(of: summaryTable, matching: find.text('1')),
      findsNWidgets(2),
    );
    expect(find.textContaining(_privateDepartmentOne), findsNothing);
    expect(find.textContaining(_privateDepartmentTwo), findsNothing);
    expect(find.textContaining('$_privateAmountOne'), findsNothing);
    expect(find.textContaining('$_privateAmountTwo'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('missing records.read shows generic denial without report data', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await allowMember('platform.extensions.read');
      for (final field in ['department', 'amount']) {
        await fieldPermissions.setPolicy(
          roleId: memberRoleId,
          moduleId: _moduleId,
          docTypeName: 'Asset',
          fieldPath: field,
          operation: 'read',
          effect: 'ALLOW',
        );
      }
      await store.setLocalRecordPolicy(
        roleId: memberRoleId,
        moduleId: _moduleId,
        docTypeName: 'Asset',
        operation: 'read',
        effect: 'ALLOW',
        predicate: const {'op': 'true'},
      );
      await authenticateMember();
    });
    await openReport(tester, 'department_totals', denied: true);

    expect(
      find.text(
        'The local report could not be completed. Stage: filter access.',
      ),
      findsOneWidget,
    );
    expect(find.byType(Dialog), findsNothing);
    expect(find.textContaining(_privateDepartmentOne), findsNothing);
    expect(find.textContaining(_privateDepartmentTwo), findsNothing);
    expect(find.textContaining('$_privateAmountOne'), findsNothing);
    expect(find.textContaining('$_privateAmountTwo'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
