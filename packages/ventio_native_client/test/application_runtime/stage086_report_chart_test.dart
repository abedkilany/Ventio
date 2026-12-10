import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_runtime/stage086_report_chart.dart';
import 'package:ventio_native_client/src/platform/applications/local_sample_report_service.dart';

ExtensionBundle _bundle({
  Stage086ChartType type = Stage086ChartType.bar,
  int maximumPoints = 100,
}) => ExtensionBundle.fromJson({
  'manifest': {
    'manifestVersion': 0,
    'moduleId': 'sales',
    'version': '1.0.0',
    'minPlatformApi': '0.1.0',
    'displayName': 'Sales',
    'displayNameKey': 'extension.sales.module.name',
    'englishCatalog': 'localization/en.sales.json',
    'dependencies': <String>[],
    'docTypes': ['Invoice'],
    'commands': <Object>[],
    'requiredCapabilities': <String>[],
    'offline': {'enabled': false, 'allowedCommands': <String>[]},
  },
  'docTypes': [
    {
      'name': 'Invoice',
      'moduleId': 'sales',
      'schemaVersion': 1,
      'kind': 'operational',
      'label': 'Invoice',
      'labelKey': 'extension.sales.invoice.name',
      'operations': ['read'],
      'permissions': {'read': 'extension.sales.invoice.read'},
      'fields': [
        {
          'name': 'region',
          'type': 'text',
          'required': false,
          'maxLength': 40,
          'label': 'Region',
          'labelKey': 'extension.sales.invoice.region',
        },
        {
          'name': 'amount',
          'type': 'decimal',
          'required': false,
          'precision': 2,
          'label': 'Amount',
          'labelKey': 'extension.sales.invoice.amount',
        },
      ],
      'ui': {
        'listColumns': ['region'],
        'formFields': ['region', 'amount'],
        'detailFields': ['region', 'amount'],
      },
    },
  ],
  'reports': [
    {
      'schemaVersion': 3,
      'id': 'revenue_summary',
      'docType': 'Invoice',
      'label': 'Revenue summary',
      'labelKey': 'extension.sales.report.revenue_summary',
      'filters': <Object>[],
      'groupBy': 'region',
      'descending': false,
      'aggregates': [
        {
          'id': 'revenue',
          'operation': 'sum',
          'field': 'amount',
          'label': 'Revenue',
          'labelKey': 'extension.sales.report.revenue',
        },
      ],
      'charts': [
        {
          'schemaVersion': 1,
          'id': 'revenue_chart',
          'aggregateId': 'revenue',
          'type': type.name,
          'title': 'Revenue',
          'titleKey': 'extension.sales.report.chart_revenue',
          'maximumPoints': maximumPoints,
        },
      ],
    },
  ],
  'dependencyVersions': <String, String>{},
  'englishCatalog': {
    'extension.sales.module.name': 'Sales',
    'extension.sales.invoice.name': 'Invoice',
    'extension.sales.invoice.read': 'Read invoices',
    'extension.sales.invoice.region': 'Region',
    'extension.sales.invoice.amount': 'Amount',
    'extension.sales.report.revenue_summary': 'Revenue summary',
    'extension.sales.report.revenue': 'Revenue',
    'extension.sales.report.chart_revenue': 'Revenue chart',
  },
});

({ExtensionBundle bundle, Stage086ReportChartDefinition definition}) _chart({
  Stage086ChartType type = Stage086ChartType.bar,
  int maximumPoints = 100,
}) {
  final bundle = _bundle(type: type, maximumPoints: maximumPoints);
  final definition = Stage086ReportChartDefinition.fromInstalledMetadata(
    bundle: bundle,
    reportId: 'revenue_summary',
    chartId: 'revenue_chart',
  );
  if (definition == null) throw StateError('Chart metadata did not bind.');
  return (bundle: bundle, definition: definition);
}

Stage086ChartProjection _project({
  required ({ExtensionBundle bundle, Stage086ReportChartDefinition definition})
  chart,
  required LocalSampleReportResult result,
}) => Stage086ChartProjection.project(
  bundle: chart.bundle,
  definition: chart.definition,
  result: result,
);

LocalSampleReportResult _result(
  List<(Object?, Map<String, Object?>)> groups, {
  String moduleId = 'sales',
  String packageVersion = '1.0.0',
  String reportId = 'revenue_summary',
}) => LocalSampleReportResult(
  moduleId: moduleId,
  packageVersion: packageVersion,
  reportId: reportId,
  rowCount: groups.length,
  groups: [
    for (final group in groups)
      LocalSampleReportGroup(key: group.$1, aggregates: group.$2),
  ],
);

void main() {
  group('S086 chart projection', () {
    test('projects bar values from the selected report aggregate', () {
      final chart = _chart();
      final projection = _project(
        chart: chart,
        result: _result([
          ('North', {'revenue': '12.50', 'other': 800}),
          ('South', {'revenue': '7.25'}),
        ]),
      );

      expect(projection.status, Stage086ChartStatus.ready);
      expect(projection.points.map((point) => point.label), ['North', 'South']);
      expect(projection.points.map((point) => point.value), [12.5, 7.25]);
      expect(projection.points.first.sourceValue, '12.50');
    });

    test('accepts negative values for Cartesian charts', () {
      final chart = _chart(type: Stage086ChartType.line);
      final projection = _project(
        chart: chart,
        result: _result([
          ('Loss', {'revenue': -4}),
        ]),
      );
      expect(projection.status, Stage086ChartStatus.ready);
      expect(projection.points.single.value, -4);
    });

    test('returns an explicit empty state rather than inventing a point', () {
      final projection = _project(chart: _chart(), result: _result(const []));
      expect(projection.status, Stage086ChartStatus.empty);
      expect(projection.points, isEmpty);
    });

    test('rejects a missing binding and a result from another identity', () {
      final chart = _chart();
      final missing = _project(
        chart: chart,
        result: _result([
          ('North', {'other': 1}),
        ]),
      );
      final mismatched = _project(
        chart: chart,
        result: _result([
          ('North', {'revenue': 1}),
        ], moduleId: 'payroll'),
      );
      expect(missing.status, Stage086ChartStatus.invalid);
      expect(mismatched.status, Stage086ChartStatus.invalid);
      expect(missing.points, isEmpty);
    });

    test(
      'resolves chart configuration only from the installed report metadata',
      () {
        final bundle = _bundle();
        expect(
          Stage086ReportChartDefinition.fromInstalledMetadata(
            bundle: bundle,
            reportId: 'missing_report',
            chartId: 'revenue_chart',
          ),
          isNull,
        );
        expect(
          Stage086ReportChartDefinition.fromInstalledMetadata(
            bundle: bundle,
            reportId: 'revenue_summary',
            chartId: 'unlisted_chart',
          ),
          isNull,
        );
      },
    );

    test('rejects null, malformed, non-finite and over-precision values', () {
      for (final value in [
        null,
        '01.2',
        '1e9',
        '1234567890123456',
        double.infinity,
      ]) {
        final projection = _project(
          chart: _chart(),
          result: _result([
            ('North', {'revenue': value}),
          ]),
        );
        expect(
          projection.status,
          Stage086ChartStatus.invalid,
          reason: '$value',
        );
      }
    });

    test('rejects duplicate or unsafe group labels', () {
      for (final groups in [
        [
          ('North', {'revenue': 1}),
          ('North', {'revenue': 2}),
        ],
        [
          ('   ', {'revenue': 1}),
        ],
      ]) {
        final projection = _project(chart: _chart(), result: _result(groups));
        expect(projection.status, Stage086ChartStatus.invalid);
      }
    });

    test('labels an empty group without exposing a missing binding state', () {
      final projection = _project(
        chart: _chart(),
        result: _result([
          (null, {'revenue': 1}),
        ]),
      );
      expect(projection.status, Stage086ChartStatus.ready);
      expect(projection.points.single.label, '(empty)');
    });

    test('enforces configured and absolute point bounds', () {
      final configured = _project(
        chart: _chart(maximumPoints: 1),
        result: _result([
          ('North', {'revenue': 1}),
          ('South', {'revenue': 2}),
        ]),
      );
      final validChart = _chart();
      final invalidDefinition = Stage086ReportChartDefinition(
        id: validChart.definition.id,
        moduleId: validChart.definition.moduleId,
        packageVersion: validChart.definition.packageVersion,
        reportId: validChart.definition.reportId,
        aggregateId: validChart.definition.aggregateId,
        title: validChart.definition.title,
        type: validChart.definition.type,
        maximumPoints: 101,
      );
      final invalid = Stage086ChartProjection.project(
        bundle: validChart.bundle,
        definition: invalidDefinition,
        result: _result([
          ('North', {'revenue': 1}),
        ]),
      );
      expect(configured.status, Stage086ChartStatus.invalid);
      expect(invalid.status, Stage086ChartStatus.invalid);
    });

    test('requires meaningful non-negative pie categories', () {
      for (final groups in [
        [
          ('Only', {'revenue': 2}),
        ],
        [
          ('A', {'revenue': 0}),
          ('B', {'revenue': 0}),
        ],
        [
          ('A', {'revenue': -1}),
          ('B', {'revenue': 2}),
        ],
      ]) {
        expect(
          _project(
            chart: _chart(type: Stage086ChartType.pie),
            result: _result(groups),
          ).status,
          Stage086ChartStatus.invalid,
        );
      }
      expect(
        _project(
          chart: _chart(type: Stage086ChartType.pie),
          result: _result([
            ('A', {'revenue': 1}),
            ('B', {'revenue': 2}),
          ]),
        ).status,
        Stage086ChartStatus.ready,
      );
    });

    test('round-trips a portable definition and rejects unknown keys', () {
      final definition = _chart(type: Stage086ChartType.pie).definition;
      final decoded = Stage086ReportChartDefinition.tryDecode(
        definition.encode(),
      );
      expect(decoded?.toJson(), definition.toJson());
      expect(
        Stage086ReportChartDefinition.tryDecode(
          '${definition.encode().substring(0, definition.encode().length - 1)},"query":"unsafe"}',
        ),
        isNull,
      );
    });

    testWidgets('renders responsively and exposes empty state text', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(360, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Stage086ReportChart(
              bundle: _chart().bundle,
              definition: _chart().definition,
              result: _result([
                ('North', {'revenue': 10}),
                ('South', {'revenue': 5}),
              ]),
            ),
          ),
        ),
      );
      expect(
        tester
            .getSize(
              find.byKey(const ValueKey('stage086-report-chart-surface')),
            )
            .width,
        360,
      );
      expect(find.text('Category · revenue'), findsOneWidget);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Stage086ReportChart(
              bundle: _chart().bundle,
              definition: _chart().definition,
              result: _result(const []),
            ),
          ),
        ),
      );
      expect(find.text('No chart data is available.'), findsOneWidget);
    });
  });
}
