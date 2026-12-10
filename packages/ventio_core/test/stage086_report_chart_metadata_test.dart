// S086 package chart metadata source regressions. NOT_RUN under D-W02-010.
import 'package:ventio_core/ventio_core.dart';

import 'support/wave2_cases.dart';
import 'support/wave2_fixtures.dart';

Map<String, dynamic> _report(Map<String, dynamic> bundle) =>
    (bundle['reports'] as List).single as Map<String, dynamic>;

Map<String, dynamic> _chart({String aggregateId = 'count'}) => {
      'schemaVersion': 1,
      'id': 'asset_chart',
      'aggregateId': aggregateId,
      'type': 'bar',
      'title': 'Asset count chart',
      'titleKey': '$w2Label.report.asset_chart',
      'xAxisLabel': 'Asset',
      'yAxisLabel': 'Count',
      'maximumPoints': 24,
    };

Future<void> main() async {
  final cases = W2Cases();
  await cases.run(
    'S086-CORE-META-01',
    'S086',
    'Grouped report chart bindings round-trip through installed package metadata with strict output binding and version checks',
    () {
      final source = w2BundleJson();
      _report(source)
        ..['schemaVersion'] = 3
        ..['charts'] = [_chart()];
      (source['englishCatalog']
              as Map<String, dynamic>)['$w2Label.report.asset_chart'] =
          'Asset count chart';

      final bundle = ExtensionBundle.fromJson(source);
      final chart = bundle.reports.single.charts.single;
      w2Expect(
        chart.aggregateId == 'count' &&
            chart.type == 'bar' &&
            chart.maximumPoints == 24,
        'The installed report must expose only the declared bounded chart binding.',
      );
      w2Equal(
        ExtensionBundle.fromJson(
          bundle.toJson(),
        ).reports.single.charts.single.toJson(),
        chart.toJson(),
        'Export/import must preserve the installed chart definition and its report binding.',
      );
      w2Equal(
        ReportDefinition.fromJson(
          bundle.reports.single.toJson(),
          moduleId: bundle.moduleId,
          docTypes: bundle.docTypes,
        ).charts.single.toJson(),
        chart.toJson(),
        'Report metadata itself must retain the chart through a strict round-trip.',
      );
    },
  );

  await cases.run(
    'S086-CORE-META-02',
    'S086',
    'Chart metadata rejects stale schema, undeclared outputs, and executable properties',
    () {
      final stale = w2BundleJson();
      _report(stale)
        ..['schemaVersion'] = 2
        ..['charts'] = [_chart()];
      w2Contract(() => ExtensionBundle.fromJson(stale), code: 'INVALID_REPORT');

      final undeclared = w2BundleJson();
      _report(undeclared)
        ..['schemaVersion'] = 3
        ..['charts'] = [_chart(aggregateId: 'secret')];
      (undeclared['englishCatalog']
              as Map<String, dynamic>)['$w2Label.report.asset_chart'] =
          'Asset count chart';
      w2Contract(
        () => ExtensionBundle.fromJson(undeclared),
        code: 'INVALID_REPORT',
      );

      final executable = w2BundleJson();
      _report(executable)
        ..['schemaVersion'] = 3
        ..['charts'] = [
          {..._chart(), 'query': 'select * from records'},
        ];
      (executable['englishCatalog']
              as Map<String, dynamic>)['$w2Label.report.asset_chart'] =
          'Asset count chart';
      w2Contract(
        () => ExtensionBundle.fromJson(executable),
        code: 'INVALID_REPORT',
      );
    },
  );

  await cases.run(
    'S086-CORE-META-03',
    'S086',
    'Chart definitions require a grouped summary and a translated package label',
    () {
      final ungrouped = w2BundleJson();
      final report = _report(ungrouped)
        ..['schemaVersion'] = 3
        ..['groupBy'] = null
        ..['charts'] = [_chart()];
      (ungrouped['englishCatalog']
              as Map<String, dynamic>)['$w2Label.report.asset_chart'] =
          'Asset count chart';
      w2Expect(
        report['charts'] is List,
        'The malformed chart fixture is present.',
      );
      w2Contract(
        () => ExtensionBundle.fromJson(ungrouped),
        code: 'INVALID_REPORT',
      );

      final unlabeled = w2BundleJson();
      _report(unlabeled)
        ..['schemaVersion'] = 3
        ..['charts'] = [_chart()];
      w2Contract(
        () => ExtensionBundle.fromJson(unlabeled),
        code: 'MISSING_ENGLISH_LABELS',
      );
    },
  );
}
