import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/application_builder/builder_reports_and_widgets.dart';
import 'package:ventio_native_client/src/platform/applications/local_sample_report_service.dart';

const _moduleId = 'com.example.s084_reports';
const _namespace = 'extension.com_example_s084_reports';

Map<String, dynamic> _sourceDocTypeJson() => {
  'name': 'Invoice',
  'moduleId': _moduleId,
  'schemaVersion': 1,
  'kind': 'operational',
  'label': 'Invoice',
  'labelKey': '$_namespace.invoice.label',
  'operations': ['read', 'create', 'update', 'delete'],
  'permissions': {
    'read': '$_namespace.invoice.read',
    'create': '$_namespace.invoice.create',
    'update': '$_namespace.invoice.update',
    'delete': '$_namespace.invoice.delete',
  },
  'fields': [
    {
      'name': 'customer',
      'type': 'text',
      'required': true,
      'maxLength': 80,
      'label': 'Customer',
      'labelKey': '$_namespace.invoice.customer',
    },
    {
      'name': 'amount',
      'type': 'decimal',
      'required': true,
      'precision': 2,
      'label': 'Amount',
      'labelKey': '$_namespace.invoice.amount',
    },
    {
      'name': 'privateNote',
      'type': 'text',
      'required': false,
      'maxLength': 80,
      'label': 'Private note',
      'labelKey': '$_namespace.invoice.private_note',
    },
    {
      'name': 'invoiceDate',
      'type': 'date',
      'required': false,
      'label': 'Invoice date',
      'labelKey': '$_namespace.invoice.date',
    },
    {
      'name': 'occurredAt',
      'type': 'datetime',
      'required': false,
      'label': 'Occurred at',
      'labelKey': '$_namespace.invoice.occurred_at',
    },
    {
      'name': 'privatePeriod',
      'type': 'date',
      'required': false,
      'readPermission': '$_namespace.invoice.private_period.read',
      'label': 'Private period',
      'labelKey': '$_namespace.invoice.private_period',
    },
    {
      'name': 'lines',
      'type': 'table',
      'required': false,
      'label': 'Lines',
      'labelKey': '$_namespace.invoice.lines',
      'childDocType': {
        'name': 'InvoiceLine',
        'label': 'Invoice line',
        'labelKey': '$_namespace.invoice_line.label',
        'fields': [
          {
            'name': 'description',
            'type': 'text',
            'required': false,
            'label': 'Description',
            'labelKey': '$_namespace.invoice_line.description',
          },
        ],
      },
    },
  ],
  'ui': {
    'listColumns': ['customer'],
    'formFields': ['customer', 'amount'],
    'detailFields': ['customer', 'amount'],
  },
};

final _sourceDocType = DocTypeDefinition.fromJson(_sourceDocTypeJson());

Map<String, dynamic> _reportMetadata({
  required String id,
  required String reportType,
  List<String> filters = const [],
  List<String> detailFields = const [],
  String? groupBy,
  String? sortBy,
  List<Map<String, dynamic>> aggregates = const [],
}) => {
  'id': id,
  'docType': 'Invoice',
  'label': 'Invoice $id',
  'labelKey': '$_namespace.report.$id',
  'filters': filters,
  'groupBy': ?groupBy,
  'sortBy': ?sortBy,
  'descending': false,
  'reportType': reportType,
  'detailFields': detailFields,
  'aggregates': aggregates,
};

Map<String, dynamic> _countAggregate() => {
  'id': 'row_count',
  'operation': 'count',
  'label': 'Count',
  'labelKey': '$_namespace.report.summary.row_count',
};

Map<String, dynamic> _sumAggregate() => {
  'id': 'sum_amount',
  'operation': 'sum',
  'field': 'amount',
  'label': 'Total amount',
  'labelKey': '$_namespace.report.summary.total_amount',
};

const _docTypes = <Map<String, dynamic>>[
  {
    'name': 'Invoice',
    'label': 'Invoice',
    'fields': [
      {'name': 'customer', 'label': 'Customer', 'type': 'text'},
      {'name': 'amount', 'label': 'Amount', 'type': 'decimal'},
      {'name': 'lines', 'label': 'Lines', 'type': 'table'},
    ],
  },
];

Future<Completer<Map<String, dynamic>?>> _openBuilder(
  WidgetTester tester, {
  List<Map<String, dynamic>> docTypes = _docTypes,
  String moduleId = 'com.example.reports',
}) async {
  final result = Completer<Map<String, dynamic>?>();
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () async {
              result.complete(
                await showDialog<Map<String, dynamic>>(
                  context: context,
                  builder: (_) => BuilderReportBuilderDialog(
                    moduleId: moduleId,
                    docTypes: docTypes,
                  ),
                ),
              );
            },
            child: const Text('Open report builder'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open report builder'));
  await tester.pumpAndSettle();
  return result;
}

Future<void> _fillIdentity(WidgetTester tester, String id) async {
  final fields = find.byType(TextFormField);
  await tester.enterText(fields.at(0), id);
  await tester.enterText(fields.at(1), 'Invoice report');
  tester.testTextInput.hide();
  await tester.pumpAndSettle();
}

Future<void> _chooseReportType(WidgetTester tester, String type) async {
  await tester.tap(find.byKey(const ValueKey('reportType')));
  await tester.pumpAndSettle();
  await tester.tap(
    find.text(type == 'detail' ? 'Detail rows' : 'Summary').last,
  );
  await tester.pumpAndSettle();
}

void main() {
  group('S084 report definition builder', () {
    testWidgets('detail definition has bounded fields and no aggregates', (
      tester,
    ) async {
      final result = await _openBuilder(tester);
      await _fillIdentity(tester, 'invoice_details');
      await _chooseReportType(tester, 'detail');

      await tester.tap(find.byKey(const ValueKey('detailField.customer')));
      await tester.tap(find.byKey(const ValueKey('detailField.amount')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('detailField.lines')), findsNothing);
      await tester.tap(find.text('Save report'));
      await tester.pumpAndSettle();

      final definition = await result.future;
      expect(definition, isNotNull);
      expect(definition!['reportType'], 'detail');
      expect(definition['detailFields'], ['customer', 'amount']);
      expect(definition['aggregates'], isEmpty);
      expect(definition.containsKey('groupBy'), isFalse);
      expect(definition.containsKey('sortBy'), isFalse);
      expect(definition['docType'], 'Invoice');
      expect(definition['filters'], isNull);
    });

    testWidgets('detail definition requires at least one field', (
      tester,
    ) async {
      final result = await _openBuilder(tester);
      await _fillIdentity(tester, 'invoice_details');
      await _chooseReportType(tester, 'detail');
      await tester.tap(find.text('Save report'));
      await tester.pumpAndSettle();

      expect(result.isCompleted, isFalse);
      expect(find.text('Choose at least one detail field.'), findsOneWidget);
    });

    testWidgets('summary can contain one count aggregate', (tester) async {
      final result = await _openBuilder(tester);
      await _fillIdentity(tester, 'invoice_counts');
      await tester.tap(find.text('Save report'));
      await tester.pumpAndSettle();

      final definition = await result.future;
      expect(definition!['reportType'], 'summary');
      expect(definition['detailFields'], isEmpty);
      expect(definition['aggregates'], hasLength(1));
      expect((definition['aggregates'] as List).single['operation'], 'count');
    });

    testWidgets('date and datetime periods use declared readable fields', (
      tester,
    ) async {
      final result = await _openBuilder(
        tester,
        docTypes: [_sourceDocTypeJson()],
        moduleId: _moduleId,
      );
      await _fillIdentity(tester, 'invoice_periods');
      final analyticsKind = find.byKey(const ValueKey('report.analytics.kind'));
      await tester.ensureVisible(analyticsKind);
      await tester.pumpAndSettle();
      await tester.tap(analyticsKind);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Period comparison').last);
      await tester.pumpAndSettle();

      final periodPicker = find.byKey(
        const ValueKey('report.analytics.period field'),
      );
      await tester.scrollUntilVisible(
        periodPicker,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(periodPicker);
      await tester.pumpAndSettle();
      await tester.tap(periodPicker);
      await tester.pumpAndSettle();
      expect(find.text('Invoice date').last, findsOneWidget);
      expect(find.text('Occurred at').last, findsOneWidget);
      expect(find.text('Private period'), findsNothing);
      await tester.tap(find.text('Invoice date').last);
      await tester.pumpAndSettle();
      expect(
        find.text('Use exact YYYY-MM-DD values from the selected field.'),
        findsOneWidget,
      );
      await tester.enterText(
        find.byKey(const ValueKey('report.analytics.periods')),
        '2026-03-01, 2026-03-02',
      );
      await tester.tap(find.text('Save report'));
      await tester.pumpAndSettle();

      final definition = await result.future;
      final analytics = definition!['analytics'] as Map<String, dynamic>;
      expect(analytics['columnField'], 'invoiceDate');
      expect(analytics['periods'], ['2026-03-01', '2026-03-02']);
      final parsed = ReportDefinition.fromJson(
        definition,
        moduleId: _moduleId,
        docTypes: [DocTypeDefinition.fromJson(_sourceDocTypeJson())],
      );
      expect(parsed.analytics?.columnField, 'invoiceDate');
      expect(parsed.analytics?.periods, ['2026-03-01', '2026-03-02']);
    });

    testWidgets('datetime periods retain explicit offsets in report metadata', (
      tester,
    ) async {
      final result = await _openBuilder(
        tester,
        docTypes: [_sourceDocTypeJson()],
        moduleId: _moduleId,
      );
      await _fillIdentity(tester, 'invoice_datetime_periods');
      final analyticsKind = find.byKey(const ValueKey('report.analytics.kind'));
      await tester.ensureVisible(analyticsKind);
      await tester.pumpAndSettle();
      await tester.tap(analyticsKind);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Period comparison').last);
      await tester.pumpAndSettle();
      final periodPicker = find.byKey(
        const ValueKey('report.analytics.period field'),
      );
      await tester.scrollUntilVisible(
        periodPicker,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(periodPicker);
      await tester.pumpAndSettle();
      await tester.tap(periodPicker);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Occurred at').last);
      await tester.pumpAndSettle();
      expect(
        find.text('Use ISO 8601 values with Z or an explicit UTC offset.'),
        findsOneWidget,
      );
      const periods = [
        '2026-03-01T00:00:00-05:00',
        '2026-03-02T00:00:00-05:00',
      ];
      await tester.enterText(
        find.byKey(const ValueKey('report.analytics.periods')),
        periods.join(', '),
      );
      await tester.tap(find.text('Save report'));
      await tester.pumpAndSettle();

      final definition = await result.future;
      final parsed = ReportDefinition.fromJson(
        definition!,
        moduleId: _moduleId,
        docTypes: [DocTypeDefinition.fromJson(_sourceDocTypeJson())],
      );
      expect(parsed.analytics?.columnField, 'occurredAt');
      expect(parsed.analytics?.periods, periods);
    });

    testWidgets('summary retains bounded metadata-backed aggregates', (
      tester,
    ) async {
      final result = await _openBuilder(tester);
      await _fillIdentity(tester, 'invoice_summary');
      await tester.tap(
        find.byKey(const ValueKey('field.native.ui.report_filter_field')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Customer').last);
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('field.native.ui.group_by_field')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Customer').last);
      await tester.pumpAndSettle();
      final amount = find.byKey(const ValueKey('summarySum.amount'));
      await tester.ensureVisible(amount);
      await tester.pumpAndSettle();
      await tester.tap(amount.hitTestable());
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save report'));
      await tester.pumpAndSettle();

      final definition = await result.future;
      expect(definition, isNotNull);
      expect(definition!['reportType'], 'summary');
      expect(definition['detailFields'], isEmpty);
      expect(definition['filters'], ['customer']);
      expect(definition['groupBy'], 'customer');
      expect(definition['sortBy'], 'sum_1');
      expect(definition['aggregates'], hasLength(2));
      expect(
        (definition['aggregates'] as List)
            .map((aggregate) => (aggregate as Map)['field'])
            .whereType<String>()
            .toList(),
        ['amount'],
      );
    });

    testWidgets('summary bounds output to count plus seven sum aggregates', (
      tester,
    ) async {
      final sumFields = [
        for (var index = 1; index <= 8; index++)
          {
            'name': 'amount_$index',
            'label': 'Amount $index',
            'type': 'decimal',
          },
      ];
      final result = await _openBuilder(
        tester,
        docTypes: [
          {
            'name': 'Invoice',
            'label': 'Invoice',
            'fields': [
              {'name': 'customer', 'label': 'Customer', 'type': 'text'},
              ...sumFields,
            ],
          },
        ],
      );
      await _fillIdentity(tester, 'invoice_summary');
      for (var index = 1; index <= 8; index++) {
        final chip = find.byKey(ValueKey('summarySum.amount_$index'));
        await tester.ensureVisible(chip);
        await tester.tap(chip);
        await tester.pump();
      }
      expect(
        find.text('A summary can contain at most 8 aggregates.'),
        findsWidgets,
      );
      await tester.tap(find.text('Save report'));
      await tester.pumpAndSettle();

      final definition = await result.future;
      final aggregates = definition!['aggregates'] as List;
      expect(aggregates, hasLength(8));
      expect(
        aggregates
            .cast<Map>()
            .where((aggregate) => aggregate['operation'] == 'sum')
            .map((aggregate) => aggregate['field'])
            .toList(),
        [
          'amount_1',
          'amount_2',
          'amount_3',
          'amount_4',
          'amount_5',
          'amount_6',
          'amount_7',
        ],
      );
      expect(
        find.text('A summary can contain at most 8 aggregates.'),
        findsNothing,
      );
      expect(find.text('Save report'), findsNothing);
    });
  });

  group('S084 report result projection', () {
    test(
      'projects bounded detail rows with stable IDs and immutable filters',
      () {
        final report = ReportDefinition.fromJson(
          _reportMetadata(
            id: 'invoice_details',
            reportType: 'detail',
            filters: const ['customer'],
            detailFields: const ['customer', 'amount'],
          ),
          moduleId: _moduleId,
          docTypes: [_sourceDocType],
        );
        final result = LocalSampleReportResult(
          moduleId: _moduleId,
          packageVersion: '1.0.0',
          reportId: report.id,
          rowCount: 1,
          rows: [
            LocalSampleReportRow(
              recordId: 'invoice-0042',
              values: const {'customer': 'Northwind', 'amount': 82.5},
            ),
          ],
          appliedFilters: const {'customer': 'Northwind'},
        );

        final projected = BuilderReportResultProjection.project(
          moduleId: _moduleId,
          report: report,
          result: result,
          sourceScalarFields: const {'customer', 'amount', 'privateNote'},
          permittedFields: const {'customer', 'amount'},
        );

        expect(projected.rows, hasLength(1));
        expect(projected.rows.single.recordId, 'invoice-0042');
        expect(projected.rows.single.values, {
          'customer': 'Northwind',
          'amount': 82.5,
        });
        expect(projected.groups, isEmpty);
        expect(projected.appliedFilters, {'customer': 'Northwind'});
        expect(
          () => projected.appliedFilters['customer'] = 'Contoso',
          throwsUnsupportedError,
        );
      },
    );

    test('projects grouped summary aggregates and exact applied filters', () {
      final report = ReportDefinition.fromJson(
        _reportMetadata(
          id: 'invoice_summary',
          reportType: 'summary',
          filters: const ['customer'],
          groupBy: 'customer',
          sortBy: 'sum_amount',
          aggregates: [_countAggregate(), _sumAggregate()],
        ),
        moduleId: _moduleId,
        docTypes: [_sourceDocType],
      );
      final result = LocalSampleReportResult(
        moduleId: _moduleId,
        packageVersion: '1.0.0',
        reportId: report.id,
        rowCount: 3,
        groups: const [
          LocalSampleReportGroup(
            key: 'Northwind',
            aggregates: {'row_count': 2, 'sum_amount': 42},
          ),
          LocalSampleReportGroup(
            key: 'Contoso',
            aggregates: {'row_count': 1, 'sum_amount': 21.5},
          ),
        ],
        appliedFilters: const {'customer': 'Northwind'},
      );

      final projected = BuilderReportResultProjection.project(
        moduleId: _moduleId,
        report: report,
        result: result,
        sourceScalarFields: const {'customer', 'amount'},
        permittedFields: const {'customer', 'amount'},
      );

      expect(projected.rows, isEmpty);
      expect(projected.groups, hasLength(2));
      expect(projected.groups.first.key, 'Northwind');
      expect(projected.groups.first.aggregates, {
        'row_count': 2,
        'sum_amount': 42,
      });
      expect(projected.appliedFilters, {'customer': 'Northwind'});
    });

    test(
      'rejects wrong report identity, unauthorized bindings, and bad shapes',
      () {
        final report = ReportDefinition.fromJson(
          _reportMetadata(
            id: 'invoice_details',
            reportType: 'detail',
            detailFields: const ['customer', 'amount'],
          ),
          moduleId: _moduleId,
          docTypes: [_sourceDocType],
        );
        LocalSampleReportResult result({
          String moduleId = _moduleId,
          String reportId = 'invoice_details',
          List<LocalSampleReportRow> rows = const [],
        }) => LocalSampleReportResult(
          moduleId: moduleId,
          packageVersion: '1.0.0',
          reportId: reportId,
          rowCount: rows.length,
          rows: rows,
        );
        BuilderReportResultProjection project(
          LocalSampleReportResult candidate, {
          Set<String> permittedFields = const {'customer', 'amount'},
        }) => BuilderReportResultProjection.project(
          moduleId: _moduleId,
          report: report,
          result: candidate,
          sourceScalarFields: const {'customer', 'amount', 'privateNote'},
          permittedFields: permittedFields,
        );

        expect(
          () => project(result(moduleId: 'com.example.other')),
          throwsA(isA<FormatException>()),
        );
        expect(
          () => project(result(reportId: 'another_report')),
          throwsA(isA<FormatException>()),
        );
        expect(
          () => project(
            result(
              rows: [
                LocalSampleReportRow(
                  recordId: 'invoice-1',
                  values: const {
                    'customer': 'Northwind',
                    'privateNote': 'secret',
                  },
                ),
              ],
            ),
          ),
          throwsA(isA<FormatException>()),
        );
        expect(
          () => project(
            result(
              rows: [
                LocalSampleReportRow(
                  recordId: 'invoice-1',
                  values: const {'customer': 'Northwind'},
                ),
              ],
            ),
            permittedFields: const {'customer'},
          ),
          throwsA(isA<FormatException>()),
        );
        final restrictedDefinition = ReportDefinition.fromJson(
          _reportMetadata(
            id: 'restricted_detail',
            reportType: 'detail',
            detailFields: const ['customer', 'privateNote'],
          ),
          moduleId: _moduleId,
          docTypes: [_sourceDocType],
        );
        expect(
          () => BuilderReportResultProjection.project(
            moduleId: _moduleId,
            report: restrictedDefinition,
            result: result(),
            sourceScalarFields: const {'customer', 'amount', 'privateNote'},
            permittedFields: const {'customer', 'amount'},
          ),
          throwsA(isA<FormatException>()),
        );
        expect(
          () => BuilderReportResultProjection.project(
            moduleId: _moduleId,
            report: report,
            result: result(
              rows: [
                LocalSampleReportRow(recordId: 'same', values: const {}),
                LocalSampleReportRow(recordId: 'same', values: const {}),
              ],
            ),
            sourceScalarFields: const {'customer', 'amount'},
            permittedFields: const {'customer', 'amount'},
          ),
          throwsA(isA<FormatException>()),
        );
        expect(
          () => ReportDefinition.fromJson(
            _reportMetadata(
              id: 'invalid_detail',
              reportType: 'detail',
              detailFields: const ['lines'],
            ),
            moduleId: _moduleId,
            docTypes: [_sourceDocType],
          ),
          throwsA(isA<ContractError>()),
        );
        expect(
          () => ReportDefinition.fromJson(
            _reportMetadata(
              id: 'invalid_detail',
              reportType: 'detail',
              detailFields: const ['customer'],
              aggregates: [_countAggregate()],
            ),
            moduleId: _moduleId,
            docTypes: [_sourceDocType],
          ),
          throwsA(isA<ContractError>()),
        );
      },
    );

    test(
      'ReportDefinition round-trips detail and grouped summary metadata',
      () {
        for (final metadata in [
          _reportMetadata(
            id: 'invoice_details',
            reportType: 'detail',
            filters: const ['customer'],
            detailFields: const ['customer', 'amount'],
          ),
          _reportMetadata(
            id: 'invoice_summary',
            reportType: 'summary',
            filters: const ['customer'],
            groupBy: 'customer',
            sortBy: 'sum_amount',
            aggregates: [_countAggregate(), _sumAggregate()],
          ),
        ]) {
          final report = ReportDefinition.fromJson(
            metadata,
            moduleId: _moduleId,
            docTypes: [_sourceDocType],
          );
          final reopened = ReportDefinition.fromJson(
            report.toJson(),
            moduleId: _moduleId,
            docTypes: [_sourceDocType],
          );
          expect(reopened.toJson(), report.toJson());
        }
      },
    );

    test('saved report remains available after local store reopen', () async {
      sqfliteFfiInit();
      final directory = await Directory.systemTemp.createTemp('s084-report-');
      final path =
          '${directory.path}${Platform.pathSeparator}workspace.sqlite3';
      final store = await LocalExtensionStore.open(
        factory: databaseFactoryFfiNoIsolate,
        path: path,
        enforceLocalIdentity: true,
      );
      try {
        await store.createLocalWorkspace(
          workspaceName: 'S084 report workspace',
          ownerDisplayName: 'Workspace Owner',
          username: 'workspace-owner',
          password: 'S084-Local-Owner-Password-2026!',
        );
        await store.authenticateLocalOwner(
          username: 'workspace-owner',
          password: 'S084-Local-Owner-Password-2026!',
        );
        await store.createExtension(
          moduleId: _moduleId,
          displayName: 'S084 reports',
          description: 'Temporary report-builder persistence fixture.',
        );
        await store.saveDocType(_sourceDocTypeJson());
        final report = _reportMetadata(
          id: 'invoice_details',
          reportType: 'detail',
          filters: const ['customer'],
          detailFields: const ['customer', 'amount'],
        );
        await store.saveReportDefinition(moduleId: _moduleId, metadata: report);
      } finally {
        await store.close();
      }

      final reopened = await LocalExtensionStore.open(
        factory: databaseFactoryFfiNoIsolate,
        path: path,
        enforceLocalIdentity: true,
      );
      try {
        await reopened.authenticateLocalOwner(
          username: 'workspace-owner',
          password: 'S084-Local-Owner-Password-2026!',
        );
        final extension = await reopened.getExtension(_moduleId);
        expect(extension, isNotNull);
        expect(extension!.reportDefinitions, hasLength(1));
        expect(extension.reportDefinitions.single['reportType'], 'detail');
        expect(extension.reportDefinitions.single['detailFields'], [
          'customer',
          'amount',
        ]);
      } finally {
        await reopened.close();
        await directory.delete(recursive: true);
      }
    });
  });
}
