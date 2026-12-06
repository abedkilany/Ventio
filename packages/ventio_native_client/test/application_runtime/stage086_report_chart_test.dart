import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio_native_client/src/application_runtime/stage086_report_chart.dart';
import 'package:ventio_native_client/src/platform/applications/local_sample_report_service.dart';

Stage086ReportChartDefinition _definition({
  Stage086ChartType type = Stage086ChartType.bar,
  int maximumPoints = 100,
  String moduleId = 'sales',
  String packageVersion = '1.0.0',
  String reportId = 'revenue_summary',
}) => Stage086ReportChartDefinition(
      id: 'revenue_chart',
      moduleId: moduleId,
      packageVersion: packageVersion,
      reportId: reportId,
      aggregateId: 'revenue',
      title: 'Revenue',
      type: type,
      maximumPoints: maximumPoints,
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
      final projection = Stage086ChartProjection.project(
        definition: _definition(),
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
      final projection = Stage086ChartProjection.project(
        definition: _definition(type: Stage086ChartType.line),
        result: _result([('Loss', {'revenue': -4})]),
      );
      expect(projection.status, Stage086ChartStatus.ready);
      expect(projection.points.single.value, -4);
    });

    test('returns an explicit empty state rather than inventing a point', () {
      final projection = Stage086ChartProjection.project(
        definition: _definition(),
        result: _result(const []),
      );
      expect(projection.status, Stage086ChartStatus.empty);
      expect(projection.points, isEmpty);
    });

    test('rejects a missing binding and a result from another identity', () {
      final missing = Stage086ChartProjection.project(
        definition: _definition(),
        result: _result([('North', {'other': 1})]),
      );
      final mismatched = Stage086ChartProjection.project(
        definition: _definition(),
        result: _result([('North', {'revenue': 1})], moduleId: 'payroll'),
      );
      expect(missing.status, Stage086ChartStatus.invalid);
      expect(mismatched.status, Stage086ChartStatus.invalid);
      expect(missing.points, isEmpty);
    });

    test('rejects null, malformed, non-finite and over-precision values', () {
      for (final value in [null, '01.2', '1e9', '1234567890123456', double.infinity]) {
        final projection = Stage086ChartProjection.project(
          definition: _definition(),
          result: _result([('North', {'revenue': value})]),
        );
        expect(projection.status, Stage086ChartStatus.invalid, reason: '$value');
      }
    });

    test('rejects duplicate or unsafe group labels', () {
      for (final groups in [
        [('North', {'revenue': 1}), ('North', {'revenue': 2})],
        [('   ', {'revenue': 1})],
      ]) {
        final projection = Stage086ChartProjection.project(
          definition: _definition(),
          result: _result(groups),
        );
        expect(projection.status, Stage086ChartStatus.invalid);
      }
    });

    test('labels an empty group without exposing a missing binding state', () {
      final projection = Stage086ChartProjection.project(
        definition: _definition(),
        result: _result([(null, {'revenue': 1})]),
      );
      expect(projection.status, Stage086ChartStatus.ready);
      expect(projection.points.single.label, '(empty)');
    });

    test('enforces configured and absolute point bounds', () {
      final configured = Stage086ChartProjection.project(
        definition: _definition(maximumPoints: 1),
        result: _result([('North', {'revenue': 1}), ('South', {'revenue': 2})]),
      );
      final invalidDefinition = _definition(maximumPoints: 101);
      final invalid = Stage086ChartProjection.project(
        definition: invalidDefinition,
        result: _result([('North', {'revenue': 1})]),
      );
      expect(configured.status, Stage086ChartStatus.invalid);
      expect(invalid.status, Stage086ChartStatus.invalid);
    });

    test('requires meaningful non-negative pie categories', () {
      for (final groups in [
        [('Only', {'revenue': 2})],
        [('A', {'revenue': 0}), ('B', {'revenue': 0})],
        [('A', {'revenue': -1}), ('B', {'revenue': 2})],
      ]) {
        expect(
          Stage086ChartProjection.project(
            definition: _definition(type: Stage086ChartType.pie),
            result: _result(groups),
          ).status,
          Stage086ChartStatus.invalid,
        );
      }
      expect(
        Stage086ChartProjection.project(
          definition: _definition(type: Stage086ChartType.pie),
          result: _result([('A', {'revenue': 1}), ('B', {'revenue': 2})]),
        ).status,
        Stage086ChartStatus.ready,
      );
    });

    test('round-trips a portable definition and rejects unknown keys', () {
      final definition = _definition(type: Stage086ChartType.pie);
      final decoded = Stage086ReportChartDefinition.tryDecode(definition.encode());
      expect(decoded?.toJson(), definition.toJson());
      expect(
        Stage086ReportChartDefinition.tryDecode(
          '${definition.encode().substring(0, definition.encode().length - 1)},"query":"unsafe"}',
        ),
        isNull,
      );
    });

    testWidgets('renders responsively and exposes empty state text', (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Stage086ReportChart(
            definition: _definition(),
            result: _result([('North', {'revenue': 10}), ('South', {'revenue': 5})]),
          ),
        ),
      ));
      expect(tester.getSize(find.byType(CustomPaint)).width, 360);
      expect(find.text('Category · revenue'), findsOneWidget);

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Stage086ReportChart(
            definition: _definition(),
            result: _result(const []),
          ),
        ),
      ));
      expect(find.text('No chart data is available.'), findsOneWidget);
    });
  });
}
