import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_builder/extension_details_page.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/platform/applications/local_application_service.dart';
import 'package:ventio_native_client/src/platform/applications/local_sample_report_service.dart';

const _moduleId = 'com.example.s083_report_preview';
const _username = 's083.report.preview.owner';
const _password = 'S083-report-preview-owner-2026!';
const _scope = RecordScope(
  organizationId: 's083-report-preview-org',
  companyId: 's083-report-preview-company',
  branchId: 's083-report-preview-branch',
);

Map<String, dynamic> _docType() => {
  'name': 'Invoice',
  'moduleId': _moduleId,
  'schemaVersion': 1,
  'kind': 'operational',
  'label': 'Invoice',
  'labelKey': 'extension.com_example_s083_report_preview.invoice.name',
  'permissions': {
    'read': 'extension.com_example_s083_report_preview.invoice.read',
    'create': 'extension.com_example_s083_report_preview.invoice.create',
    'update': 'extension.com_example_s083_report_preview.invoice.update',
  },
  'operations': ['read', 'create', 'update'],
  'fields': [
    {
      'name': 'customer',
      'type': 'text',
      'required': true,
      'maxLength': 80,
      'label': 'Customer',
      'labelKey': 'extension.com_example_s083_report_preview.invoice.customer',
    },
    {
      'name': 'amount',
      'type': 'integer',
      'required': true,
      'label': 'Amount',
      'labelKey': 'extension.com_example_s083_report_preview.invoice.amount',
    },
    {
      'name': 'unitPrice',
      'type': 'decimal',
      'precision': 2,
      'required': true,
      'label': 'Unit price',
      'labelKey':
          'extension.com_example_s083_report_preview.invoice.unit_price',
    },
    {
      'name': 'total',
      'type': 'currency',
      'required': true,
      'label': 'Total',
      'labelKey': 'extension.com_example_s083_report_preview.invoice.total',
    },
    {
      'name': 'active',
      'type': 'boolean',
      'required': true,
      'label': 'Active',
      'labelKey': 'extension.com_example_s083_report_preview.invoice.active',
    },
  ],
  'ui': {
    'listColumns': ['customer', 'amount'],
    'formFields': ['customer', 'amount', 'unitPrice', 'total', 'active'],
    'detailFields': ['customer', 'amount', 'unitPrice', 'total'],
  },
};

Map<String, dynamic> _detailReport() => {
  'id': 'invoice_detail',
  'docType': 'Invoice',
  'label': 'Invoice detail',
  'labelKey': 'extension.com_example_s083_report_preview.report.invoice_detail',
  'filters': ['customer', 'unitPrice', 'active'],
  'descending': false,
  'reportType': 'detail',
  'detailFields': ['customer', 'amount', 'unitPrice', 'total'],
  'aggregates': <Object>[],
};

Map<String, dynamic> _summaryReport() => {
  'id': 'invoice_summary',
  'docType': 'Invoice',
  'label': 'Invoice summary',
  'labelKey':
      'extension.com_example_s083_report_preview.report.invoice_summary',
  'filters': <String>[],
  'groupBy': 'customer',
  'sortBy': 'customer',
  'descending': false,
  'aggregates': [
    {
      'id': 'invoice_count',
      'operation': 'count',
      'label': 'Invoice count',
      'labelKey':
          'extension.com_example_s083_report_preview.report.invoice_count',
    },
    {
      'id': 'unit_price_sum',
      'operation': 'sum',
      'field': 'unitPrice',
      'label': 'Unit price sum',
      'labelKey':
          'extension.com_example_s083_report_preview.report.unit_price_sum',
    },
  ],
};

class _ReportPreviewService extends LocalApplicationService {
  _ReportPreviewService(
    super.store, {
    required this.readableFields,
    required this.resultFor,
    this.readableFieldSnapshots,
  });

  final Set<String> readableFields;
  final List<Set<String>>? readableFieldSnapshots;
  final LocalSampleReportResult Function(
    String reportId,
    Map<String, Object?> filters,
  )
  resultFor;
  int readableFieldCalls = 0;
  Map<String, Object?>? lastFilters;
  String? lastReportId;
  String? lastDocTypeName;

  @override
  Future<Set<String>> listReadableLocalFields({
    required String moduleId,
    required String docTypeName,
  }) async {
    lastDocTypeName = docTypeName;
    readableFieldCalls++;
    final snapshots = readableFieldSnapshots;
    if (snapshots == null || snapshots.isEmpty) return readableFields;
    final snapshotIndex = readableFieldCalls - 1;
    return snapshots[snapshotIndex < 0
        ? 0
        : snapshotIndex >= snapshots.length
        ? snapshots.length - 1
        : snapshotIndex];
  }

  @override
  Future<Set<String>> requireReadableReportFields({
    required String moduleId,
    required String docTypeName,
    required Iterable<String> requiredFields,
  }) async {
    final readable = await listReadableLocalFields(
      moduleId: moduleId,
      docTypeName: docTypeName,
    );
    if (requiredFields.any((field) => !readable.contains(field))) {
      throw const FormatException('The requested local field is unavailable.');
    }
    return readable;
  }

  @override
  Future<LocalSampleReportResult> runLocalReport({
    required String moduleId,
    required String reportId,
    required RecordScope scope,
    Map<String, Object?> filters = const {},
  }) async {
    lastReportId = reportId;
    lastFilters = Map.unmodifiable(filters);
    return resultFor(reportId, filters);
  }
}

class _Fixture {
  const _Fixture(this.directory, this.store, this.packageVersion);

  final Directory directory;
  final LocalExtensionStore store;
  final String packageVersion;
}

Future<_Fixture> _openFixture({
  required List<Map<String, dynamic>> reports,
}) async {
  final directory = await Directory.systemTemp.createTemp(
    's083_report_preview_',
  );
  final store = await LocalExtensionStore.open(
    factory: databaseFactoryFfiNoIsolate,
    path: '${directory.path}${Platform.pathSeparator}workspace.sqlite3',
    enforceLocalIdentity: true,
    singleInstance: false,
  );
  await store.createLocalWorkspace(
    workspaceName: 'S083 report preview workspace',
    ownerDisplayName: 'Report Preview Owner',
    username: _username,
    password: _password,
  );
  await store.createExtension(
    moduleId: _moduleId,
    displayName: 'S083 report preview',
    description: 'Synthetic report preview source fixture.',
  );
  await store.saveDocType(_docType());
  for (final report in reports) {
    await store.saveReportDefinition(moduleId: _moduleId, metadata: report);
  }
  final package = await store.exportLocalPackage(_moduleId);
  await store.remove(_moduleId);
  await store.installLocalPackage(package);
  await store.activate(_moduleId);
  final extension = await store.getExtension(_moduleId);
  return _Fixture(directory, store, extension!.version);
}

Future<_Fixture> _openFixtureForTest(
  WidgetTester tester, {
  required List<Map<String, dynamic>> reports,
}) async => (await tester.runAsync(() => _openFixture(reports: reports)))!;

Future<void> _closeFixture(_Fixture fixture) async {
  fixture.store.signOutLocalOwner();
  await fixture.store.close();
  await fixture.directory.delete(recursive: true);
}

Future<void> _waitFor(WidgetTester tester, Finder finder) async {
  for (var attempt = 0; attempt < 100; attempt++) {
    if (finder.evaluate().isNotEmpty) return;
    final reportSurface = find.byType(ExtensionDetailsPage);
    final scrollables = find.descendant(
      of: reportSurface,
      matching: find.byType(Scrollable),
    );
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

Future<void> _tapRunLocalReport(WidgetTester tester) async {
  final runButton = find.byTooltip('Run local report');
  await _waitFor(tester, runButton);
  await tester.ensureVisible(runButton);
  await tester.pumpAndSettle();
  final visibleRunButton = runButton.hitTestable();
  await _waitFor(tester, visibleRunButton);
  await tester.tap(visibleRunButton);
  await tester.pumpAndSettle();
}

Future<void> _openDetailReportAndSubmitFilters(
  WidgetTester tester,
  _Fixture fixture,
  _ReportPreviewService service,
) async {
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
  await _tapRunLocalReport(tester);
  for (final field in ['customer', 'unitPrice', 'active']) {
    await _waitFor(
      tester,
      find.byKey(ValueKey('report.filter.$field')),
    );
  }
  await tester.enterText(
    find.byKey(const ValueKey('report.filter.customer')),
    'Acme',
  );
  await tester.enterText(
    find.byKey(const ValueKey('report.filter.unitPrice')),
    '12.34',
  );
  await tester.enterText(
    find.byKey(const ValueKey('report.filter.active')),
    'true',
  );
  await tester.tap(find.byKey(const ValueKey('report.filters.apply')));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(sqfliteFfiInit);

  testWidgets(
    'S083-PAGE01 sends only declared filter values and renders projected detail rows',
    (tester) async {
      final fixture = await _openFixtureForTest(
        tester,
        reports: [_detailReport()],
      );
      addTearDown(() => tester.runAsync(() => _closeFixture(fixture)));
      final service = _ReportPreviewService(
        fixture.store,
        readableFields: const {
          'customer',
          'amount',
          'unitPrice',
          'total',
          'active',
        },
        resultFor: (reportId, filters) => LocalSampleReportResult(
          moduleId: _moduleId,
          packageVersion: fixture.packageVersion,
          reportId: reportId,
          rowCount: 1,
          appliedFilters: filters,
          rows: [
            LocalSampleReportRow(
              recordId: 'invoice-1',
              values: {
                'customer': 'Acme',
                'amount': 42,
                'unitPrice': 12.34,
                'total': MoneyAmount(
                  currencyCode: 'USD',
                  decimalScale: 2,
                  minorUnits: BigInt.from(1234),
                ),
              },
            ),
          ],
        ),
      );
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
      await _tapRunLocalReport(tester);
      await tester.enterText(
        find.byKey(const ValueKey('report.filter.customer')),
        'Acme',
      );
      await tester.enterText(
        find.byKey(const ValueKey('report.filter.unitPrice')),
        '12.34',
      );
      await tester.enterText(
        find.byKey(const ValueKey('report.filter.active')),
        'true',
      );
      await tester.tap(find.byKey(const ValueKey('report.filters.apply')));
      await tester.pumpAndSettle();

      expect(service.lastReportId, 'invoice_detail');
      expect(service.lastDocTypeName, 'Invoice');
      expect(service.lastFilters, const {
        'customer': 'Acme',
        'unitPrice': 12.34,
        'active': true,
      });
      final detailTable = find.descendant(
        of: find.byType(Dialog),
        matching: find.byType(DataTable),
      );
      expect(detailTable, findsOneWidget);
      expect(
        find.descendant(of: detailTable, matching: find.text('Customer')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: detailTable, matching: find.text('Amount')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: detailTable, matching: find.text('Unit price')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: detailTable, matching: find.text('Total')),
        findsOneWidget,
      );
      final table = tester.widget<DataTable>(detailTable);
      expect(table.rows.single.cells.map((cell) => (cell.child as Text).data), [
        'Acme',
        '42',
        '12.34',
        'USD 12.34',
      ]);
      expect(find.text('Customer: Acme'), findsOneWidget);
      expect(find.text('Unit price: 12.34'), findsOneWidget);
    },
  );

  testWidgets('S083-PAGE02 renders projected summary groups', (tester) async {
    final fixture = await _openFixtureForTest(
      tester,
      reports: [_summaryReport()],
    );
    addTearDown(() => tester.runAsync(() => _closeFixture(fixture)));
    final service = _ReportPreviewService(
      fixture.store,
      readableFields: const {'customer', 'unitPrice'},
      resultFor: (reportId, _) => LocalSampleReportResult(
        moduleId: _moduleId,
        packageVersion: fixture.packageVersion,
        reportId: reportId,
        rowCount: 1,
        groups: [
          LocalSampleReportGroup(
            key: 'Acme',
            aggregates: {
              'invoice_count': 1,
              'unit_price_sum': AggregateDecimal(BigInt.from(1234), 2),
            },
          ),
        ],
      ),
    );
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
    await _tapRunLocalReport(tester);

    expect(service.lastFilters, isEmpty);
    final summaryTable = find.descendant(
      of: find.byType(Dialog),
      matching: find.byType(DataTable),
    );
    expect(summaryTable, findsOneWidget);
    expect(
      find.descendant(of: summaryTable, matching: find.text('Customer')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: summaryTable, matching: find.text('Invoice count')),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: summaryTable,
        matching: find.text('Unit price sum'),
      ),
      findsOneWidget,
    );
    final table = tester.widget<DataTable>(summaryTable);
    expect(table.rows.first.cells.map((cell) => (cell.child as Text).data), [
      'Acme',
      '1',
      '12.34',
    ]);
  });

  testWidgets(
    'S083-PAGE03 rejects a result whose declared detail field is hidden',
    (tester) async {
      final fixture = await _openFixtureForTest(
        tester,
        reports: [_detailReport()],
      );
      addTearDown(() => tester.runAsync(() => _closeFixture(fixture)));
      final service = _ReportPreviewService(
        fixture.store,
        readableFields: const {'customer', 'unitPrice', 'total', 'active'},
        resultFor: (reportId, filters) => LocalSampleReportResult(
          moduleId: _moduleId,
          packageVersion: fixture.packageVersion,
          reportId: reportId,
          rowCount: 1,
          appliedFilters: filters,
          rows: [
            LocalSampleReportRow(
              recordId: 'invoice-1',
              values: {
                'customer': 'Acme',
                'amount': 42,
                'unitPrice': 12.34,
                'total': MoneyAmount(
                  currencyCode: 'USD',
                  decimalScale: 2,
                  minorUnits: BigInt.from(1234),
                ),
              },
            ),
          ],
        ),
      );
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
      await _tapRunLocalReport(tester);
      await tester.enterText(
        find.byKey(const ValueKey('report.filter.customer')),
        'Acme',
      );
      await tester.enterText(
        find.byKey(const ValueKey('report.filter.unitPrice')),
        '12.34',
      );
      await tester.enterText(
        find.byKey(const ValueKey('report.filter.active')),
        'true',
      );
      await tester.tap(find.byKey(const ValueKey('report.filters.apply')));
      await tester.pumpAndSettle();

      expect(find.textContaining('LOCAL_REPORT_UNAVAILABLE'), findsNothing);
      expect(find.text('amount: 42'), findsNothing);
      expect(find.text('total: USD 12.34'), findsNothing);
      expect(find.text('customer: Acme'), findsNothing);
      expect(
        find.text(
          'The selected report fields may no longer be available or supported. Review the report fields or access and try again.',
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'S083-PAGE04 rejects inexact decimal filters and cancel skips the report',
    (tester) async {
      final fixture = await _openFixtureForTest(
        tester,
        reports: [_detailReport()],
      );
      addTearDown(() => tester.runAsync(() => _closeFixture(fixture)));
      final service = _ReportPreviewService(
        fixture.store,
        readableFields: const {'customer', 'unitPrice', 'active'},
        resultFor: (reportId, filters) => LocalSampleReportResult(
          moduleId: _moduleId,
          packageVersion: fixture.packageVersion,
          reportId: reportId,
          rowCount: 0,
          appliedFilters: filters,
          rows: const [],
        ),
      );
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
      await _tapRunLocalReport(tester);
      await tester.enterText(
        find.byKey(const ValueKey('report.filter.unitPrice')),
        '12.345',
      );
      await tester.tap(find.byKey(const ValueKey('report.filters.apply')));
      await tester.pumpAndSettle();

      expect(find.text('Enter a valid value for unitPrice.'), findsOneWidget);
      expect(service.lastReportId, isNull);
      await tester.enterText(
        find.byKey(const ValueKey('report.filter.unitPrice')),
        '9007199254740993.12',
      );
      await tester.tap(find.byKey(const ValueKey('report.filters.apply')));
      await tester.pumpAndSettle();
      expect(find.text('Enter a valid value for unitPrice.'), findsOneWidget);
      expect(service.lastReportId, isNull);

      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(service.lastReportId, isNull);
    },
  );

  testWidgets('S083-PAGE05 rejects malformed aggregate decimal scale safely', (
    tester,
  ) async {
    final fixture = await _openFixtureForTest(
      tester,
      reports: [_summaryReport()],
    );
    addTearDown(() => tester.runAsync(() => _closeFixture(fixture)));
    final service = _ReportPreviewService(
      fixture.store,
      readableFields: const {'customer', 'unitPrice'},
      resultFor: (reportId, _) => LocalSampleReportResult(
        moduleId: _moduleId,
        packageVersion: fixture.packageVersion,
        reportId: reportId,
        rowCount: 1,
        groups: [
          LocalSampleReportGroup(
            key: 'Acme',
            aggregates: {
              'invoice_count': 1,
              'unit_price_sum': AggregateDecimal(BigInt.from(1), 10),
            },
          ),
        ],
      ),
    );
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
    await _tapRunLocalReport(tester);

    expect(
      find.text(
        'The local report could not be completed. Stage: result projection.',
      ),
      findsOneWidget,
    );
    expect(find.text('unit_price_sum: 0.0000000001'), findsNothing);
  });

  testWidgets('S083-PAGE06 rejects a detail row missing a declared field', (
    tester,
  ) async {
    final fixture = await _openFixtureForTest(
      tester,
      reports: [_detailReport()],
    );
    addTearDown(() => tester.runAsync(() => _closeFixture(fixture)));
    final service = _ReportPreviewService(
      fixture.store,
      readableFields: const {
        'customer',
        'amount',
        'unitPrice',
        'total',
        'active',
      },
      resultFor: (reportId, filters) => LocalSampleReportResult(
        moduleId: _moduleId,
        packageVersion: fixture.packageVersion,
        reportId: reportId,
        rowCount: 1,
        appliedFilters: filters,
        rows: [
          LocalSampleReportRow(
            recordId: 'invoice-missing-total',
            values: const {
              'customer': 'Acme',
              'amount': 42,
              'unitPrice': 12.34,
            },
          ),
        ],
      ),
    );

    await _openDetailReportAndSubmitFilters(tester, fixture, service);

    expect(find.text('Acme'), findsNothing);
    expect(
      find.text(
        'The selected report fields may no longer be available or supported. Review the report fields or access and try again.',
      ),
      findsOneWidget,
    );
  });

  testWidgets(
    'S083-PAGE07 rejects applied filters that differ from submitted values',
    (tester) async {
      final fixture = await _openFixtureForTest(
        tester,
        reports: [_detailReport()],
      );
      addTearDown(() => tester.runAsync(() => _closeFixture(fixture)));
      final service = _ReportPreviewService(
        fixture.store,
        readableFields: const {
          'customer',
          'amount',
          'unitPrice',
          'total',
          'active',
        },
        resultFor: (reportId, _) => LocalSampleReportResult(
          moduleId: _moduleId,
          packageVersion: fixture.packageVersion,
          reportId: reportId,
          rowCount: 0,
          appliedFilters: const {
            'customer': 'Other',
            'unitPrice': 12.34,
            'active': true,
          },
          rows: const [],
        ),
      );

      await _openDetailReportAndSubmitFilters(tester, fixture, service);

      expect(find.text('Other'), findsNothing);
      expect(
        find.text(
          'The local report could not be completed. Stage: result context.',
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'S083-PAGE08 re-resolves the field mask after filter interaction',
    (tester) async {
      final fixture = await _openFixtureForTest(
        tester,
        reports: [_detailReport()],
      );
      addTearDown(() => tester.runAsync(() => _closeFixture(fixture)));
      final service = _ReportPreviewService(
        fixture.store,
        readableFields: const {
          'customer',
          'amount',
          'unitPrice',
          'total',
          'active',
        },
        readableFieldSnapshots: [
          const {'customer', 'amount', 'unitPrice', 'total', 'active'},
          const {'customer', 'unitPrice', 'total', 'active'},
        ],
        resultFor: (reportId, filters) => LocalSampleReportResult(
          moduleId: _moduleId,
          packageVersion: fixture.packageVersion,
          reportId: reportId,
          rowCount: 0,
          appliedFilters: filters,
          rows: const [],
        ),
      );

      await _openDetailReportAndSubmitFilters(tester, fixture, service);

      expect(service.readableFieldCalls, 2);
      expect(service.lastReportId, isNull);
      expect(
        find.text(
          'The selected report fields may no longer be available or supported. Review the report fields or access and try again.',
        ),
        findsOneWidget,
      );
    },
  );
}
