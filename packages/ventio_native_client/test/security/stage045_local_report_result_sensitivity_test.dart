import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_native_client/src/application_builder/extension_details_page.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/diagnostics/local_diagnostics.dart';
import 'package:ventio_native_client/src/identity/local_identity_repository.dart';
import 'package:ventio_native_client/src/local_data/local_store_transaction.dart';
import 'package:ventio_native_client/src/platform/applications/local_application_service.dart';
import 'package:ventio_native_client/src/records/local_record_field_permissions_repository.dart';
import 'package:ventio_native_client/src/schema/local_schema_repository.dart';

// S045 report-result boundary source assertion. Uses the same store-owned
// identity for owner and member credential verification; intentionally NOT_RUN.
const _moduleId = 'com.example.s045_report_result_sensitivity';
const _ownerPassword = 'S045-Report-Owner-Password-2026!';
const _memberPassword = 'S045-Report-Member-Password-2026!';
const _sentinelOne = 'S045-REPORT-SECRET-SENTINEL-ONE-74B2';
const _sentinelTwo = 'S045-REPORT-SECRET-SENTINEL-TWO-91D8';
const _scope = RecordScope(
  organizationId: 's045-report-org',
  companyId: 's045-report-company',
  branchId: 's045-report-branch',
);

Map<String, dynamic> _caseDocType() => {
  'name': 'Case',
  'moduleId': _moduleId,
  'schemaVersion': 1,
  'kind': 'sensitive',
  'label': 'Case',
  'labelKey': 'extension.com_example_s045_report_result_sensitivity.case.name',
  'operations': ['read', 'create'],
  'permissions': {
    'read': 'extension.com_example_s045_report_result_sensitivity.case.read',
    'create':
        'extension.com_example_s045_report_result_sensitivity.case.create',
  },
  'fields': [
    {
      'name': 'category',
      'type': 'text',
      'required': true,
      'maxLength': 80,
      'label': 'Category',
      'labelKey':
          'extension.com_example_s045_report_result_sensitivity.case.category',
    },
    {
      'name': 'amount',
      'type': 'integer',
      'required': true,
      'label': 'Amount',
      'labelKey':
          'extension.com_example_s045_report_result_sensitivity.case.amount',
    },
    {
      'name': 'secretTag',
      'type': 'text',
      'required': true,
      'maxLength': 120,
      'label': 'Sensitive tag',
      'labelKey':
          'extension.com_example_s045_report_result_sensitivity.case.secret_tag',
    },
  ],
  'ui': {
    'listColumns': ['category'],
    'formFields': ['category', 'amount', 'secretTag'],
  },
};

Map<String, dynamic> _report({
  required String id,
  required String label,
  required String labelKey,
  List<String> filters = const [],
  String? groupBy,
  String? sortBy,
  required List<Map<String, dynamic>> aggregates,
}) => {
  'id': id,
  'docType': 'Case',
  'label': label,
  'labelKey': labelKey,
  'filters': filters,
  ...?groupBy == null ? null : {'groupBy': groupBy},
  ...?sortBy == null ? null : {'sortBy': sortBy},
  'descending': false,
  'aggregates': aggregates,
};

Map<String, dynamic> _countAggregate(String labelKey) => {
  'id': 'count',
  'operation': 'count',
  'label': 'Count',
  'labelKey': '$labelKey.count',
};

Map<String, dynamic> _sumAggregate(String labelKey) => {
  'id': 'total',
  'operation': 'sum',
  'field': 'amount',
  'label': 'Total',
  'labelKey': '$labelKey.total',
};

void main() {
  setUpAll(sqfliteFfiInit);

  late Directory temporary;
  late String workspacePath;
  late String diagnosticsPath;
  late LocalExtensionStore store;
  late LocalApplicationService service;
  late LocalDiagnosticsStore diagnostics;
  late Database fieldDatabase;
  late LocalStoreTransactionCoordinator fieldTransactions;
  late LocalIdentityRepository fieldOwnerIdentity;
  late LocalRecordFieldPermissionsRepository fieldPermissions;
  late String memberRoleId;

  Future<void> authenticateOwner() async {
    final session = await store.internalAuthenticateLocalUser(
      username: 'report-owner',
      password: _ownerPassword,
    );
    expect(session?.userId, (await store.getLocalWorkspaceInfo())?.ownerUserId);
  }

  Future<void> authenticateMember() async {
    final session = await store.internalAuthenticateLocalUser(
      username: 'report-member',
      password: _memberPassword,
    );
    expect(session, isNotNull);
    expect(
      session!.userId,
      isNot((await store.getLocalWorkspaceInfo())?.ownerUserId),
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

  Future<void> tapReport(
    WidgetTester tester,
    String reportId, {
    bool denied = false,
  }) async {
    final reportTile = find.widgetWithText(ListTile, '$reportId · Case');
    if (reportTile.evaluate().isEmpty) {
      await tester.scrollUntilVisible(
        reportTile,
        260,
        scrollable: find.byType(Scrollable).first,
      );
    }
    expect(reportTile, findsOneWidget);
    final runButton = find.descendant(
      of: reportTile,
      matching: find.byWidgetPredicate(
        (widget) =>
            widget is IconButton && widget.tooltip == 'Run local report',
      ),
    );
    await Scrollable.ensureVisible(tester.element(runButton), alignment: 0.5);
    await tester.pumpAndSettle();
    // The previous report keeps _busy true until the dialog Future returns
    // to the real asynchronous zone. A visible disabled icon is not ready.
    final deadline = Stopwatch()..start();
    while (deadline.elapsed < const Duration(seconds: 8)) {
      if (runButton.evaluate().length == 1 &&
          tester.widget<IconButton>(runButton).onPressed != null &&
          find.byType(Dialog).evaluate().isEmpty) {
        break;
      }
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(runButton.hitTestable(), findsOneWidget);
    expect(
      tester.widget<IconButton>(runButton).onPressed,
      isNotNull,
      reason: 'Previous report must finish before opening $reportId.',
    );
    await tester.runAsync(() => tester.tap(runButton.hitTestable()));
    await waitFor(
      tester,
      denied
          ? find.text(
              'The local report could not be completed. Stage: filter access.',
            )
          : find.byKey(const ValueKey('report.filters.apply')),
    );
    if (!denied) {
      final apply = find.byKey(const ValueKey('report.filters.apply'));
      // Empty declared filters intentionally include every authorized row.
      await tester.runAsync(() => tester.tap(apply.hitTestable()));
      await waitFor(tester, find.byKey(const ValueKey('report.export.csv')));
    }
    await tester.pumpAndSettle();
  }

  setUp(() async {
    temporary = await Directory.systemTemp.createTemp(
      'ventio_s045_report_result_',
    );
    workspacePath =
        '${temporary.path}${Platform.pathSeparator}workspace.sqlite3';
    diagnosticsPath =
        '${temporary.path}${Platform.pathSeparator}diagnostics.sqlite3';
    store = await LocalExtensionStore.open(
      factory: databaseFactoryFfiNoIsolate,
      path: workspacePath,
      enforceLocalIdentity: true,
      singleInstance: false,
      clock: () => DateTime.utc(2026, 12, 2),
    );
    await store.createLocalWorkspace(
      workspaceName: 'S045 report result workspace',
      ownerDisplayName: 'Report Owner',
      username: 'report-owner',
      password: _ownerPassword,
    );
    final member = await store.createLocalUser(
      username: 'report-member',
      displayName: 'Report Member',
      password: _memberPassword,
    );
    final role = await store.createLocalRole(name: 'S045 report reader');
    memberRoleId = role.roleId;
    await store.assignLocalRole(userId: member.userId, roleId: memberRoleId);
    for (final permission in [
      'platform.extensions.read',
      'platform.records.read',
    ]) {
      await store.setLocalRolePermission(
        roleId: memberRoleId,
        permission: permission,
        effect: LocalPermissionEffect.allow,
      );
    }
    await store.createExtension(
      moduleId: _moduleId,
      displayName: 'S045 report result fixture',
      description: 'Synthetic local report sensitivity fixture.',
    );
    await store.saveDocType(_caseDocType());
    await store.activate(_moduleId);
    await store.setLocalRecordPolicy(
      roleId: memberRoleId,
      moduleId: _moduleId,
      docTypeName: 'Case',
      operation: 'read',
      effect: 'ALLOW',
      predicate: const {'op': 'true'},
    );
    const protectedReportKey =
        'extension.com_example_s045_report_result_sensitivity.report.secret_breakdown';
    const publicReportKey =
        'extension.com_example_s045_report_result_sensitivity.report.allowed_summary';
    await store.saveReportDefinition(
      moduleId: _moduleId,
      metadata: _report(
        id: 'secret_breakdown',
        label: 'Sensitive breakdown',
        labelKey: protectedReportKey,
        filters: const ['secretTag'],
        groupBy: 'secretTag',
        sortBy: 'secretTag',
        aggregates: [_countAggregate(protectedReportKey)],
      ),
    );
    await store.saveReportDefinition(
      moduleId: _moduleId,
      metadata: _report(
        id: 'allowed_summary',
        label: 'Allowed summary',
        labelKey: publicReportKey,
        filters: const ['category'],
        groupBy: 'category',
        sortBy: 'category',
        aggregates: [
          _countAggregate(publicReportKey),
          _sumAggregate(publicReportKey),
        ],
      ),
    );
    await store.createRecord(
      moduleId: _moduleId,
      docTypeName: 'Case',
      recordId: 's045-report-one',
      scope: _scope,
      values: {'category': 'North', 'amount': 31, 'secretTag': _sentinelOne},
    );
    await store.createRecord(
      moduleId: _moduleId,
      docTypeName: 'Case',
      recordId: 's045-report-two',
      scope: _scope,
      values: {'category': 'South', 'amount': 71, 'secretTag': _sentinelTwo},
    );

    fieldDatabase = await databaseFactoryFfiNoIsolate.openDatabase(
      workspacePath,
      options: OpenDatabaseOptions(singleInstance: false),
    );
    fieldTransactions = LocalStoreTransactionCoordinator(
      fieldDatabase,
      workspacePath,
    );
    fieldOwnerIdentity = LocalIdentityRepository(
      transactions: fieldTransactions,
      enforceIdentity: true,
      clock: () => DateTime.utc(2026, 12, 2),
    );
    await fieldOwnerIdentity.authenticateLocalOwner(
      username: 'report-owner',
      password: _ownerPassword,
    );
    fieldPermissions = LocalRecordFieldPermissionsRepository(
      transactions: fieldTransactions,
      identity: fieldOwnerIdentity,
      schema: LocalSchemaRepository(
        transactions: fieldTransactions,
        identity: fieldOwnerIdentity,
      ),
    );
    for (final field in ['category', 'amount']) {
      await fieldPermissions.setPolicy(
        roleId: memberRoleId,
        moduleId: _moduleId,
        docTypeName: 'Case',
        fieldPath: field,
        operation: 'read',
        effect: 'ALLOW',
      );
    }

    diagnostics = await LocalDiagnosticsStore.open(
      factory: databaseFactoryFfi,
      path: diagnosticsPath,
      clock: () => DateTime.utc(2026, 12, 2),
    );
    service = LocalApplicationService(
      store,
      diagnosticEventSource: diagnostics,
    );
  });

  tearDown(() async {
    store.signOutLocalOwner();
    fieldOwnerIdentity.signOutLocalOwner();
    await diagnostics.close();
    await fieldTransactions.close();
    await store.close();
    await temporary.delete(recursive: true);
  });

  testWidgets(
    'S045-A02/A04 local report results disclose only authorized projections',
    (tester) async {
      await tester.runAsync(authenticateOwner);
      final ownerResult = (await tester.runAsync(
        () => service.runLocalReport(
          moduleId: _moduleId,
          reportId: 'secret_breakdown',
          scope: _scope,
        ),
      ))!;
      expect(ownerResult.rowCount, 2);
      expect(ownerResult.groups.map((group) => group.key), [
        _sentinelOne,
        _sentinelTwo,
      ]);
      expect(ownerResult.groups.map((group) => group.aggregates), [
        const {'count': 1},
        const {'count': 1},
      ]);

      await tester.runAsync(authenticateMember);
      final filterFailure = await tester.runAsync(() async {
        try {
          await service.runLocalReport(
            moduleId: _moduleId,
            reportId: 'secret_breakdown',
            scope: _scope,
            filters: const {'secretTag': _sentinelOne},
          );
          fail('A member filter on an unreadable field must be denied.');
        } on Object catch (failure) {
          return failure;
        }
      });
      expect(filterFailure, isA<ExtensionStoreException>());
      final denied = filterFailure as ExtensionStoreException;
      expect(denied.code, 'LOCAL_FIELD_PERMISSION_DENIED');
      expect(
        denied.message,
        'The requested local field operation is unavailable.',
      );
      expect(denied.toString(), isNot(contains(_sentinelOne)));
      expect(denied.toString(), isNot(contains('secretTag')));

      tester.view.physicalSize = const Size(1200, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.runAsync(() async {
        await tester.pumpWidget(
          MaterialApp(
            home: ExtensionDetailsPage(
              store: store,
              applicationService: service,
              moduleId: _moduleId,
              scope: _scope,
            ),
          ),
        );
      });
      final deadline = Stopwatch()..start();
      while (find.byType(CircularProgressIndicator).evaluate().isNotEmpty &&
          deadline.elapsed < const Duration(seconds: 8)) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(find.byType(CircularProgressIndicator), findsNothing);
      await tapReport(tester, 'allowed_summary');
      final summaryTable = find.descendant(
        of: find.byType(Dialog),
        matching: find.byType(DataTable),
      );
      expect(summaryTable, findsOneWidget);
      expect(
        find.descendant(of: summaryTable, matching: find.text('Category')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: summaryTable, matching: find.text('Count')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: summaryTable, matching: find.text('Total')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: summaryTable, matching: find.text('North')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: summaryTable, matching: find.text('South')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: summaryTable, matching: find.text('1')),
        findsNWidgets(2),
      );
      expect(
        find.descendant(of: summaryTable, matching: find.text('31')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: summaryTable, matching: find.text('71')),
        findsOneWidget,
      );
      final table = tester.widget<DataTable>(summaryTable);
      expect(
        table.rows.map(
          (row) => row.cells.map((cell) => (cell.child as Text).data).toList(),
        ),
        [
          ['North', '1', '31'],
          ['South', '1', '71'],
          ['Grand total', '2', '102'],
        ],
      );
      expect(find.textContaining(_sentinelOne), findsNothing);
      expect(find.textContaining(_sentinelTwo), findsNothing);
      expect(tester.takeException(), isNull);

      final closeButton = find.descendant(
        of: find.byType(Dialog),
        matching: find.widgetWithText(TextButton, 'Close'),
      );
      expect(closeButton.hitTestable(), findsOneWidget);
      await tester.runAsync(() => tester.tap(closeButton.hitTestable()));
      await tester.pumpAndSettle();
      await tapReport(tester, 'secret_breakdown', denied: true);
      expect(find.byType(Dialog), findsNothing);
      expect(
        find.text(
          'The local report could not be completed. Stage: filter access.',
        ),
        findsOneWidget,
      );
      expect(find.textContaining(_sentinelOne), findsNothing);
      expect(find.textContaining(_sentinelTwo), findsNothing);
      expect(tester.takeException(), isNull);

      final events = (await tester.runAsync(diagnostics.recent))!;
      expect(events, hasLength(2));
      for (final event in events) {
        expect(event.code, 'LOCAL_FIELD_PERMISSION_DENIED');
        expect(event.safeExplanation, isNot(contains(_sentinelOne)));
        expect(event.safeExplanation, isNot(contains(_sentinelTwo)));
        expect(event.recommendedAction, isNot(contains(_sentinelOne)));
        expect(event.recommendedAction, isNot(contains(_sentinelTwo)));
      }
      final exportedDiagnostics = (await tester.runAsync(
        diagnostics.exportJson,
      ))!;
      expect(exportedDiagnostics, isNot(contains(_sentinelOne)));
      expect(exportedDiagnostics, isNot(contains(_sentinelTwo)));

      final persisted = (await tester.runAsync(() async {
        final persistedDatabase = await databaseFactoryFfi.openDatabase(
          diagnosticsPath,
        );
        try {
          return await persistedDatabase.query('local_diagnostic_events');
        } finally {
          await persistedDatabase.close();
        }
      }))!;
      expect(persisted, hasLength(2));
      final persistedText = persisted.expand((row) => row.values).join(' ');
      expect(persistedText, isNot(contains(_sentinelOne)));
      expect(persistedText, isNot(contains(_sentinelTwo)));
    },
  );
}
