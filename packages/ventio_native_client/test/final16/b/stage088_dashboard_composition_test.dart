import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_runtime/stage086_report_chart.dart';
import 'package:ventio_native_client/src/application_runtime/stage088_dashboard_composition.dart';
import 'package:ventio_native_client/src/application_runtime/stage088_dashboard_layout.dart';
import 'package:ventio_native_client/src/platform/applications/local_sample_report_service.dart';

const _sourceReport = ReportDefinition(
  id: 'usage',
  moduleId: 'sales',
  docType: 'Invoice',
  label: 'Usage',
  labelKey: 'extension.sales.report.usage',
  filterFields: ['period_key'],
  groupBy: 'period_key',
  aggregates: [
    ReportAggregateDefinition(
      id: 'records',
      operation: 'count',
      label: 'Records',
      labelKey: 'extension.sales.report.records',
    ),
  ],
  descending: false,
);

const _periodField = FieldDefinition(
  name: 'period_key',
  type: 'text',
  required: false,
  label: 'Period',
  labelKey: 'extension.sales.invoice.period_key',
  maxLength: 32,
  enumValues: [],
  referenceTo: null,
);

void main() {
  testWidgets('hides previous authorized values during refresh and on error',
      (tester) async {
    final pending = Completer<void>();
    final chart = Stage086ReportChart(
      definition: Stage086ReportChartDefinition(
        id: 'usage_chart',
        moduleId: 'sales',
        packageVersion: '1.0.0',
        reportId: 'usage',
        aggregateId: 'records',
        title: 'Usage by period',
        type: Stage086ChartType.bar,
      ),
      result: const LocalSampleReportResult(
        moduleId: 'sales',
        packageVersion: '1.0.0',
        reportId: 'usage',
        rowCount: 1,
        groups: [LocalSampleReportGroup(key: 'Q1', aggregates: {'records': 3})],
        appliedFilters: {'period_key': 'Q1'},
      ),
    );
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
          report: _sourceReport,
          sourceFields: const [_periodField],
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
          report: _sourceReport,
          sourceFields: const [_periodField],
        ),
      },
      reports: const {},
      charts: {
        'usage_chart_card': Stage086ReportChart(
          definition: Stage086ReportChartDefinition(
            id: 'usage_chart',
            moduleId: 'sales',
            packageVersion: '1.0.0',
            reportId: 'usage',
            aggregateId: 'records',
            title: 'Usage by period',
            type: Stage086ChartType.bar,
          ),
          result: const LocalSampleReportResult(
            moduleId: 'sales',
            packageVersion: '1.0.0',
            reportId: 'usage',
            rowCount: 1,
            groups: [
              LocalSampleReportGroup(
                key: 'Q1',
                aggregates: {'records': 3},
              ),
            ],
            appliedFilters: {'period_key': 'Q1'},
          ),
        ),
      },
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

