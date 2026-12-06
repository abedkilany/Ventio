import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_runtime/stage086_report_chart.dart';
import 'package:ventio_native_client/src/application_runtime/stage088_dashboard_composition.dart';
import 'package:ventio_native_client/src/application_runtime/stage088_dashboard_layout.dart';
import 'package:ventio_native_client/src/platform/applications/local_sample_report_service.dart';

ExtensionBundle _bundle() => ExtensionBundle.fromJson({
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
            {'name': 'period_key', 'type': 'text', 'required': false,
             'maxLength': 32, 'label': 'Period',
             'labelKey': 'extension.sales.invoice.period_key'},
            {'name': 'amount', 'type': 'decimal', 'required': false,
             'precision': 2, 'label': 'Amount',
             'labelKey': 'extension.sales.invoice.amount'},
          ],
          'ui': {
            'listColumns': ['period_key'],
            'formFields': ['period_key', 'amount'],
            'detailFields': ['period_key', 'amount'],
          },
        },
      ],
      'reports': [
        {
          'schemaVersion': 3,
          'id': 'usage',
          'docType': 'Invoice',
          'label': 'Usage',
          'labelKey': 'extension.sales.report.usage',
          'filters': ['period_key'],
          'groupBy': 'period_key',
          'descending': false,
          'aggregates': [
            {'id': 'records', 'operation': 'count', 'label': 'Records',
             'labelKey': 'extension.sales.report.records'},
          ],
          'charts': [
            {'schemaVersion': 1, 'id': 'usage_chart',
             'aggregateId': 'records', 'type': 'bar',
             'title': 'Usage', 'titleKey': 'extension.sales.report.chart',
             'maximumPoints': 100},
          ],
        },
      ],
      'dependencyVersions': <String, String>{},
      'englishCatalog': {
        'extension.sales.module.name': 'Sales',
        'extension.sales.invoice.name': 'Invoice',
        'extension.sales.invoice.read': 'Read invoices',
        'extension.sales.invoice.period_key': 'Period',
        'extension.sales.invoice.amount': 'Amount',
        'extension.sales.report.usage': 'Usage',
        'extension.sales.report.records': 'Records',
        'extension.sales.report.chart': 'Usage',
      },
    });

Stage086ReportChart _usageChart(ExtensionBundle bundle, String period) {
  final report = bundle.reports.single;
  final definition = Stage086ReportChartDefinition.fromInstalledMetadata(
    bundle: bundle,
    reportId: 'usage',
    chartId: 'usage_chart',
  )!;
  return Stage086ReportChart(
    bundle: bundle,
    definition: definition,
    result: LocalSampleReportResult(
      moduleId: 'sales',
      packageVersion: '1.0.0',
      reportId: 'usage',
      rowCount: 1,
      groups: [LocalSampleReportGroup(key: period, aggregates: {'records': 3})],
      appliedFilters: {'period_key': period},
    ),
  );
}

void main() {
  testWidgets('hides previous authorized values during refresh and on error',
      (tester) async {
    final pending = Completer<void>();
    final bundle = _bundle();
    final chart = _usageChart(bundle, 'Q1');
    final dashboard = Stage088DashboardComposition(
      layout: Stage088DashboardLayout(
        id: 'usage_dashboard',
        title: 'Usage',
        cards: const [
          Stage088DashboardCardLayout(
            id: 'usage_chart_card',
            kind: Stage088DashboardCardKind.chart,
            componentId: 'usage_chart',
            column: 0,
            row: 0,
            columnSpan: 12,
            rowSpan: 1,
          ),
        ],
      ),
      dataSources: {
        'usage_chart_card': Stage088DashboardDataSource(
          moduleId: 'sales',
          packageVersion: '1.0.0',
          report: bundle.reports.single,
          sourceFields: bundle.docTypes.single.fields,
        ),
      },
      reports: const {},
      charts: {'usage_chart_card': chart},
      kpis: const {},
      filters: [
        Stage088DashboardFilter(
          id: 'period',
          label: 'Period',
          initialValue: 'Q1',
          allowedValues: ['Q1', 'Q2'],
        ),
      ],
      filterBindings: const [
        Stage088DashboardFilterBinding(
          filterId: 'period',
          cardId: 'usage_chart_card',
          parameterId: 'period_key',
        ),
      ],
      onFiltersChanged: (_) => pending.future,
    );
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: SizedBox(width: 900, height: 700, child: dashboard)),
    ));
    expect(find.byType(Stage086ReportChart), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('s088-filter-period')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Q2').last);
    await tester.pump();
    expect(find.byType(Stage086ReportChart), findsNothing);
    pending.completeError(StateError('authorization or refresh failed'));
    await tester.pumpAndSettle();
    expect(find.byType(Stage086ReportChart), findsNothing);
    expect(find.text('Dashboard data could not be refreshed.'), findsOneWidget);
  });

  testWidgets('composes a chart and returns bounded filter values to S084',
      (tester) async {
    Map<String, Map<String, Object>>? submittedFilters;
    final bundle = _bundle();
    final dashboard = Stage088DashboardComposition(
      layout: Stage088DashboardLayout(
        id: 'usage_dashboard',
        title: 'Usage',
        cards: const [
          Stage088DashboardCardLayout(
            id: 'usage_chart_card',
            kind: Stage088DashboardCardKind.chart,
            componentId: 'usage_chart',
            column: 0,
            row: 0,
            columnSpan: 12,
            rowSpan: 1,
          ),
        ],
      ),
      dataSources: {
        'usage_chart_card': Stage088DashboardDataSource(
          moduleId: 'sales',
          packageVersion: '1.0.0',
          report: bundle.reports.single,
          sourceFields: bundle.docTypes.single.fields,
        ),
      },
      reports: const {},
      charts: {'usage_chart_card': _usageChart(bundle, 'Q1')},
      kpis: const {},
      filters: [
        Stage088DashboardFilter(
          id: 'period',
          label: 'Period',
          initialValue: 'Q1',
          allowedValues: ['Q1', 'Q2'],
        ),
      ],
      filterBindings: const [
        Stage088DashboardFilterBinding(
          filterId: 'period',
          cardId: 'usage_chart_card',
          parameterId: 'period_key',
        ),
      ],
      onFiltersChanged: (values) async {
        submittedFilters = values;
      },
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(width: 900, height: 700, child: dashboard),
        ),
      ),
    );
    expect(find.byType(Stage086ReportChart), findsOneWidget);
    expect(find.text('Usage'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('s088-filter-period')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Q2').last);
    await tester.pumpAndSettle();

    expect(
      submittedFilters,
      const {
        'usage_chart_card': {'period_key': 'Q2'},
      },
    );
  });

  testWidgets('keeps unresolved component data unavailable',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Stage088DashboardComposition(
            layout: Stage088DashboardLayout(
              id: 'unavailable',
              title: 'Private dashboard',
              cards: const [
                Stage088DashboardCardLayout(
                  id: 'restricted',
                  kind: Stage088DashboardCardKind.report,
                  componentId: 'restricted_report',
                  column: 0,
                  row: 0,
                  columnSpan: 12,
                  rowSpan: 1,
                ),
              ],
            ),
            dataSources: const {},
            reports: const {},
            charts: const {},
            kpis: const {},
          ),
        ),
      ),
    );

    expect(find.text('Dashboard card is unavailable.'), findsOneWidget);
  });
}
import 'dart:async';

