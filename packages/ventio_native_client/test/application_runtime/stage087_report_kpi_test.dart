import 'package:ventio_core/ventio_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio_native_client/src/application_runtime/stage087_report_kpi.dart';
import 'package:ventio_native_client/src/platform/applications/local_sample_report_service.dart';

AggregateQueryResult _result(
  Map<String, Object?> aggregates, {
  bool empty = false,
  bool includeDefaults = true,
}) => AggregateQueryResult(
  empty
      ? const []
      : [
          {
            if (includeDefaults) ...{
              'revenue': 10,
              'completed': 3,
              'total': 4,
              'previous': 8,
              'record_count': 12,
            },
            ...aggregates,
          },
        ],
);

({ExtensionBundle package, ReportDefinition report}) _resolvedSource({
  String moduleId = 'sales',
  String packageVersion = '1.0.0',
  String reportId = 'revenue_summary',
  String? groupBy,
  String amountType = 'decimal',
}) {
  final namespace = moduleId.replaceAll(RegExp(r'[^a-zA-Z0-9]+'), '_');
  final prefix = 'extension.$namespace';
  final package = ExtensionBundle.fromJson({
    'manifest': {
      'manifestVersion': 0,
      'moduleId': moduleId,
      'version': packageVersion,
      'minPlatformApi': '0.1.0',
      'displayName': 'Sales',
      'displayNameKey': '$prefix.module.name',
      'englishCatalog': 'localization/en.$namespace.json',
      'dependencies': <String>[],
      'docTypes': ['Invoice'],
      'commands': <Object>[],
      'requiredCapabilities': <String>[],
      'offline': {'enabled': false, 'allowedCommands': <String>[]},
    },
    'docTypes': [
      {
        'name': 'Invoice',
        'moduleId': moduleId,
        'schemaVersion': 1,
        'kind': 'operational',
        'label': 'Invoice',
        'labelKey': '$prefix.invoice.name',
        'operations': ['read'],
        'permissions': {'read': '$prefix.invoice.read'},
        'fields': [
          for (final field in [
            'amount',
            'done',
            'total',
            'prior',
            'period_key',
            'region',
          ])
            {
              'name': field,
              'type': field == 'period_key' || field == 'region'
                  ? 'text'
                  : field == 'amount'
                  ? amountType
                  : 'decimal',
              'required': false,
              if (field != 'period_key' &&
                  field != 'region' &&
                  (field != 'amount' || amountType == 'decimal'))
                'precision': 2,
              'label': field,
              'labelKey': '$prefix.invoice.$field',
            },
        ],
        'ui': {
          'listColumns': ['amount'],
          'formFields': ['amount'],
          'detailFields': ['amount'],
        },
      },
    ],
    'reports': [
      {
        'id': reportId,
        'docType': 'Invoice',
        'label': 'Revenue summary',
        'labelKey': '$prefix.report.$reportId',
        'filters': ['amount', 'period_key', 'region'],
        'groupBy': ?groupBy,
        'descending': false,
        'aggregates': [
          for (final item in [
            ('revenue', 'sum', 'amount'),
            ('completed', 'sum', 'done'),
            ('total', 'sum', 'total'),
            ('previous', 'sum', 'prior'),
            ('record_count', 'count', null),
          ])
            {
              'id': item.$1,
              'operation': item.$2,
              if (item.$3 != null) 'field': item.$3,
              'label': item.$1,
              'labelKey': '$prefix.report.${item.$1}',
            },
        ],
      },
    ],
    'dependencyVersions': <String, String>{},
    'englishCatalog': {
      '$prefix.module.name': 'Sales',
      '$prefix.invoice.name': 'Invoice',
      for (final field in [
        'amount',
        'done',
        'total',
        'prior',
        'period_key',
        'region',
      ])
        '$prefix.invoice.$field': field,
      '$prefix.report.$reportId': 'Revenue summary',
      for (final id in [
        'revenue',
        'completed',
        'total',
        'previous',
        'record_count',
      ])
        '$prefix.report.$id': id,
    },
  });
  return (package: package, report: package.reports.single);
}

Stage087ReportKpiDefinition _definition({
  String aggregateId = 'revenue',
  Stage087MetricFormat format = Stage087MetricFormat.number,
  String? denominatorAggregateId,
  String? comparisonAggregateId,
  Map<String, Object?> filters = const {},
  List<String> periodFilterFields = const [],
  DateTime? periodStartInclusive,
  DateTime? periodEndExclusive,
  Map<String, Object?> comparisonFilters = const {},
  DateTime? comparisonPeriodStartInclusive,
  DateTime? comparisonPeriodEndExclusive,
  num? targetValue,
  String? currencyCode,
  String moduleId = 'sales',
  String packageVersion = '1.0.0',
  String reportId = 'revenue_summary',
}) => Stage087ReportKpiDefinition(
  id: 'revenue_kpi',
  moduleId: moduleId,
  packageVersion: packageVersion,
  reportId: reportId,
  title: 'Revenue',
  aggregateId: aggregateId,
  format: format,
  denominatorAggregateId: denominatorAggregateId,
  comparisonAggregateId: comparisonAggregateId,
  filters: filters,
  periodFilterFields: periodFilterFields,
  periodStartInclusive: periodStartInclusive,
  periodEndExclusive: periodEndExclusive,
  comparisonFilters: comparisonFilters,
  comparisonPeriodStartInclusive: comparisonPeriodStartInclusive,
  comparisonPeriodEndExclusive: comparisonPeriodEndExclusive,
  targetValue: targetValue,
  currencyCode: currencyCode,
  periodLabel: filters.isNotEmpty || periodStartInclusive != null
      ? 'This month'
      : null,
  comparisonLabel: comparisonAggregateId == null ? null : 'Previous month',
);

Stage087MetricValue _project({
  required AggregateQueryResult result,
  required Stage087ReportKpiDefinition definition,
  AggregateQueryResult? comparisonResult,
  String resultModuleId = 'sales',
  String resultPackageVersion = '1.0.0',
  String resultReportId = 'revenue_summary',
  String comparisonReportId = 'revenue_summary',
  Map<String, Object?>? appliedFilters,
  Map<String, Object?>? comparisonAppliedFilters,
  Object? groupKey,
  Object? comparisonGroupKey,
  Map<String, CurrencyConversionResult> currencyConversions = const {},
  Map<String, CurrencyConversionResult> comparisonCurrencyConversions =
      const {},
  DateTime? periodStartInclusive,
  DateTime? periodEndExclusive,
  DateTime? comparisonStartInclusive,
  DateTime? comparisonEndExclusive,
  ({ExtensionBundle package, ReportDefinition report})? source,
}) {
  final resolved = source ?? _resolvedSource();
  return Stage087MetricValue.fromResult(
    run: _run(
      result,
      moduleId: resultModuleId,
      packageVersion: resultPackageVersion,
      reportId: resultReportId,
      appliedFilters: appliedFilters ?? definition.filters,
      groupKey: groupKey,
      currencyConversions: currencyConversions,
      periodStartInclusive:
          periodStartInclusive ?? definition.periodStartInclusive,
      periodEndExclusive: periodEndExclusive ?? definition.periodEndExclusive,
    ),
    definition: definition,
    resolvedPackage: resolved.package,
    report: resolved.report,
    comparisonRun: comparisonResult == null
        ? null
        : _run(
            comparisonResult,
            reportId: comparisonReportId,
            appliedFilters:
                comparisonAppliedFilters ?? definition.comparisonFilters,
            groupKey: comparisonGroupKey,
            currencyConversions: comparisonCurrencyConversions,
            periodStartInclusive:
                comparisonStartInclusive ??
                definition.comparisonPeriodStartInclusive,
            periodEndExclusive:
                comparisonEndExclusive ??
                definition.comparisonPeriodEndExclusive,
          ),
  );
}

Stage087ReportRunContext _run(
  AggregateQueryResult result, {
  String moduleId = 'sales',
  String packageVersion = '1.0.0',
  String reportId = 'revenue_summary',
  Map<String, Object?> appliedFilters = const {},
  Object? groupKey,
  Map<String, CurrencyConversionResult> currencyConversions = const {},
  DateTime? executedAt,
  DateTime? periodStartInclusive,
  DateTime? periodEndExclusive,
}) {
  return Stage087ReportRunContext(
    moduleId: moduleId,
    packageVersion: packageVersion,
    reportId: reportId,
    result: LocalSampleReportResult(
      moduleId: moduleId,
      packageVersion: packageVersion,
      reportId: reportId,
      rowCount: result.groups.isEmpty ? 0 : 1,
      groups: [
        for (final group in result.groups)
          LocalSampleReportGroup(
            key: groupKey,
            aggregates: Map.unmodifiable(group),
          ),
      ],
      rows: const [],
      appliedFilters: Map.unmodifiable(appliedFilters),
    ),
    executedAt: executedAt ?? DateTime.utc(2026, 12, 6, 1),
    currencyConversions: currencyConversions,
    periodStartInclusive: periodStartInclusive,
    periodEndExclusive: periodEndExclusive,
  );
}

void main() {
  test(
    'KPI component configuration round-trips and rejects unknown fields',
    () {
      final definition = _definition(
        format: Stage087MetricFormat.percent,
        denominatorAggregateId: 'total',
        comparisonAggregateId: 'prior_rate',
        filters: const {'period_key': 'current'},
        periodFilterFields: const ['period_key'],
        periodStartInclusive: DateTime.utc(2026, 12, 1),
        periodEndExclusive: DateTime.utc(2027, 1, 1),
        comparisonFilters: const {'period_key': 'previous'},
        comparisonPeriodStartInclusive: DateTime.utc(2026, 11, 1),
        comparisonPeriodEndExclusive: DateTime.utc(2026, 12, 1),
        targetValue: 90,
      );
      final restored = Stage087ReportKpiDefinition.fromJson(
        definition.toJson(),
      );

      expect(restored.id, definition.id);
      expect(restored.denominatorAggregateId, 'total');
      expect(restored.comparisonAggregateId, 'prior_rate');
      expect(restored.filters, {'period_key': 'current'});
      expect(restored.periodFilterFields, ['period_key']);
      expect(restored.periodStartInclusive, DateTime.utc(2026, 12, 1));
      expect(restored.comparisonFilters, {'period_key': 'previous'});
      expect(
        restored.comparisonPeriodStartInclusive,
        DateTime.utc(2026, 11, 1),
      );
      expect(
        () => restored.filters['period_key'] = 'mutated',
        throwsUnsupportedError,
      );
      expect(
        () => Stage087ReportKpiDefinition.fromJson({
          ...definition.toJson(),
          'query': 'arbitrary expression',
        }),
        throwsFormatException,
      );
    },
  );

  group('Stage087MetricValue', () {
    test('projects a finite value from one report group', () {
      final metric = _project(
        result: _result({'revenue': 125.5}),
        definition: _definition(),
      );

      expect(metric.status, Stage087MetricStatus.ready);
      expect(metric.value, 125.5);
    });

    test('projects integer values and canonical decimal strings', () {
      final integer = _project(
        result: _result({'revenue': BigInt.from(125)}),
        definition: _definition(),
      );
      final decimal = _project(
        result: _result({'revenue': '125.5'}),
        definition: _definition(),
      );

      expect(integer.status, Stage087MetricStatus.ready);
      expect(integer.value, 125);
      expect(decimal.status, Stage087MetricStatus.ready);
      expect(decimal.value, 125.5);
    });

    test('projects canonical decimal strings from the S083 result shape', () {
      final source = _resolvedSource();
      final result = LocalSampleReportResult(
        moduleId: 'sales',
        packageVersion: '1.0.0',
        reportId: 'revenue_summary',
        rowCount: 2,
        groups: const [
          LocalSampleReportGroup(
            key: null,
            aggregates: {
              'revenue': '125.5',
              'completed': '3',
              'total': '4',
              'previous': '8',
              'record_count': 12,
            },
          ),
        ],
        appliedFilters: const {'period_key': 'current'},
      );
      final definition = _definition(
        filters: const {'period_key': 'current'},
        periodStartInclusive: DateTime.utc(2026, 12, 1),
        periodEndExclusive: DateTime.utc(2027, 1, 1),
      );
      final metric = Stage087MetricValue.fromResult(
        run: Stage087ReportRunContext(
          moduleId: 'sales',
          packageVersion: '1.0.0',
          reportId: 'revenue_summary',
          result: result,
          executedAt: DateTime.utc(2026, 12, 15),
          periodStartInclusive: DateTime.utc(2026, 12, 1),
          periodEndExclusive: DateTime.utc(2027, 1, 1),
        ),
        definition: definition,
        resolvedPackage: source.package,
        report: source.report,
      );
      final resultIdentityMismatch = Stage087MetricValue.fromResult(
        run: Stage087ReportRunContext(
          moduleId: 'sales',
          packageVersion: '1.0.0',
          reportId: 'revenue_summary',
          result: LocalSampleReportResult(
            moduleId: 'other_module',
            packageVersion: '1.0.0',
            reportId: 'revenue_summary',
            rowCount: 2,
            groups: result.groups,
            appliedFilters: result.appliedFilters,
          ),
          executedAt: DateTime.utc(2026, 12, 15),
          periodStartInclusive: DateTime.utc(2026, 12, 1),
          periodEndExclusive: DateTime.utc(2027, 1, 1),
        ),
        definition: definition,
        resolvedPackage: source.package,
        report: source.report,
      );

      expect(metric.status, Stage087MetricStatus.ready);
      expect(metric.value, 125.5);
      expect(resultIdentityMismatch.status, Stage087MetricStatus.invalidData);
    });

    test('rejects malformed canonical decimal strings', () {
      for (final value in [
        '01.5',
        '1.50',
        '+1.5',
        '1e2',
        ' -1.5',
        '-0',
        '1.1234567890',
        List.filled(129, '1').join(),
      ]) {
        final metric = _project(
          result: _result({'revenue': value}),
          definition: _definition(),
        );
        expect(metric.status, Stage087MetricStatus.invalidData, reason: value);
      }
    });

    test(
      'binds the selected filter and period to the executed result context',
      () {
        final definition = _definition(
          filters: const {'period_key': 'current'},
          periodStartInclusive: DateTime.utc(2026, 12, 1),
          periodEndExclusive: DateTime.utc(2027, 1, 1),
        );
        final wrongFilter = _project(
          result: _result({'revenue': 12}),
          definition: definition,
          appliedFilters: const {'period_key': 'previous'},
        );
        final wrongPeriod = _project(
          result: _result({'revenue': 12}),
          definition: definition,
          periodStartInclusive: DateTime.utc(2026, 11, 1),
        );
        final mismatchedEmptyResult = _project(
          result: _result(const {}, empty: true),
          definition: definition,
          appliedFilters: const {'period_key': 'previous'},
        );

        expect(wrongFilter.status, Stage087MetricStatus.invalidData);
        expect(wrongPeriod.status, Stage087MetricStatus.invalidData);
        expect(mismatchedEmptyResult.status, Stage087MetricStatus.invalidData);
      },
    );

    test('rejects integer sums that lose precision as doubles', () {
      final exactBoundary = BigInt.from(2).pow(53);
      final exact = _project(
        result: _result({'revenue': exactBoundary}),
        definition: _definition(),
        source: _resolvedSource(amountType: 'integer'),
      );
      final inexact = _project(
        result: _result({'revenue': exactBoundary + BigInt.one}),
        definition: _definition(),
        source: _resolvedSource(amountType: 'integer'),
      );

      expect(exact.status, Stage087MetricStatus.ready);
      expect(exact.value, exactBoundary.toDouble());
      expect(inexact.status, Stage087MetricStatus.invalidData);
    });

    test('requires typed money output and accepts source-currency totals', () {
      final money = MoneyAmount(
        currencyCode: 'USD',
        decimalScale: 2,
        minorUnits: BigInt.from(12550),
      );
      final valid = Stage087MetricValue.fromResult(
        run: _run(_result({'revenue': money})),
        definition: _definition(
          format: Stage087MetricFormat.currency,
          currencyCode: 'USD',
        ),
        resolvedPackage: _resolvedSource().package,
        report: _resolvedSource().report,
      );
      final untyped = _project(
        result: _result({'revenue': 125.5}),
        definition: _definition(
          format: Stage087MetricFormat.currency,
          currencyCode: 'USD',
        ),
      );

      expect(valid.status, Stage087MetricStatus.ready);
      expect(valid.value, 125.5);
      expect(untyped.status, Stage087MetricStatus.invalidData);
    });

    test(
      'binds converted money to caller conversion and immutable rate snapshot',
      () {
        final rate = CurrencyRateRecord(
          id: 'usd_eur_dec',
          baseCurrency: 'USD',
          quoteCurrency: 'EUR',
          rateCoefficient: BigInt.from(90),
          rateScale: 2,
          effectiveAt: DateTime.utc(2026, 12, 1),
          source: 'Approved rate feed',
        ).snapshot(capturedAt: DateTime.utc(2026, 12, 2));
        final sourceAmount = MoneyAmount(
          currencyCode: 'USD',
          decimalScale: 2,
          minorUnits: BigInt.from(12550),
        );
        final conversion = CurrencyConversionResult.convert(
          amount: sourceAmount,
          targetCurrency: CurrencyDefinition(code: 'EUR', decimalScale: 2),
          rate: rate,
          roundingMode: CurrencyRoundingMode.halfAwayFromZero,
        );
        final metric = Stage087MetricValue.fromResult(
          run: _run(
            _result({'revenue': sourceAmount}),
            currencyConversions: {'revenue': conversion},
          ),
          definition: _definition(
            format: Stage087MetricFormat.currency,
            currencyCode: 'EUR',
          ),
          resolvedPackage: _resolvedSource().package,
          report: _resolvedSource().report,
        );

        expect(metric.status, Stage087MetricStatus.ready);
        expect(metric.value, 112.95);
      },
    );

    test('rejects missing or mismatched caller currency provenance', () {
      final rate = CurrencyRateRecord(
        id: 'usd_eur_dec',
        baseCurrency: 'USD',
        quoteCurrency: 'EUR',
        rateCoefficient: BigInt.from(90),
        rateScale: 2,
        effectiveAt: DateTime.utc(2026, 12, 1),
        source: 'Approved rate feed',
      ).snapshot(capturedAt: DateTime.utc(2026, 12, 2));
      final sourceAmount = MoneyAmount(
        currencyCode: 'USD',
        decimalScale: 2,
        minorUnits: BigInt.from(12550),
      );
      final matchingConversion = CurrencyConversionResult.convert(
        amount: sourceAmount,
        targetCurrency: CurrencyDefinition(code: 'EUR', decimalScale: 2),
        rate: rate,
        roundingMode: CurrencyRoundingMode.halfAwayFromZero,
      );
      final otherSourceConversion = CurrencyConversionResult.convert(
        amount: MoneyAmount(
          currencyCode: 'USD',
          decimalScale: 2,
          minorUnits: BigInt.from(9900),
        ),
        targetCurrency: CurrencyDefinition(code: 'EUR', decimalScale: 2),
        rate: rate,
        roundingMode: CurrencyRoundingMode.halfAwayFromZero,
      );
      final forgedConvertedAmount = CurrencyConversionResult(
        source: sourceAmount,
        converted: MoneyAmount(
          currencyCode: 'EUR',
          decimalScale: 2,
          minorUnits: BigInt.one,
        ),
        rateSnapshot: rate,
        roundingMode: CurrencyRoundingMode.halfAwayFromZero,
      );
      final missing = _project(
        result: _result({'revenue': sourceAmount}),
        definition: _definition(
          format: Stage087MetricFormat.currency,
          currencyCode: 'EUR',
        ),
      );
      final mismatched = _project(
        result: _result({'revenue': sourceAmount}),
        definition: _definition(
          format: Stage087MetricFormat.currency,
          currencyCode: 'EUR',
        ),
        currencyConversions: {'revenue': otherSourceConversion},
      );
      final forged = _project(
        result: _result({'revenue': sourceAmount}),
        definition: _definition(
          format: Stage087MetricFormat.currency,
          currencyCode: 'EUR',
        ),
        currencyConversions: {'revenue': forgedConvertedAmount},
      );
      final valid = _project(
        result: _result({'revenue': sourceAmount}),
        definition: _definition(
          format: Stage087MetricFormat.currency,
          currencyCode: 'EUR',
        ),
        currencyConversions: {'revenue': matchingConversion},
      );

      expect(missing.status, Stage087MetricStatus.invalidData);
      expect(mismatched.status, Stage087MetricStatus.invalidData);
      expect(forged.status, Stage087MetricStatus.invalidData);
      expect(valid.status, Stage087MetricStatus.ready);
    });

    test('calculates percentages and exposes a zero denominator', () {
      final percentage = _project(
        result: _result({'completed': 3, 'total': 4}),
        definition: _definition(
          aggregateId: 'completed',
          format: Stage087MetricFormat.percent,
          denominatorAggregateId: 'total',
        ),
      );
      final zeroDenominator = _project(
        result: _result({'completed': 3, 'total': 0}),
        definition: _definition(
          aggregateId: 'completed',
          format: Stage087MetricFormat.percent,
          denominatorAggregateId: 'total',
        ),
      );
      final overflow = _project(
        result: _result({'completed': 1e308, 'total': 1e-308}),
        definition: _definition(
          aggregateId: 'completed',
          format: Stage087MetricFormat.percent,
          denominatorAggregateId: 'total',
        ),
      );

      expect(percentage.value, 75);
      expect(zeroDenominator.status, Stage087MetricStatus.zeroDenominator);
      expect(zeroDenominator.value, isNull);
      expect(overflow.status, Stage087MetricStatus.invalidData);
    });

    test('fails closed for grouped, missing, or non-finite data', () {
      final multipleGroups = AggregateQueryResult([
        {'revenue': 5},
        {'revenue': 7},
      ]);
      final grouped = _project(
        result: multipleGroups,
        definition: _definition(),
      );
      final groupedSingle = _project(
        result: _result({'revenue': 5}),
        definition: _definition(),
        groupKey: 'North',
        source: _resolvedSource(groupBy: 'period_key'),
      );
      final missing = _project(
        result: _result(const {}, includeDefaults: false),
        definition: _definition(),
      );
      final nonFinite = _project(
        result: _result({'revenue': double.infinity}),
        definition: _definition(),
      );

      expect(grouped.status, Stage087MetricStatus.invalidData);
      expect(groupedSingle.status, Stage087MetricStatus.invalidData);
      expect(missing.status, Stage087MetricStatus.invalidData);
      expect(nonFinite.status, Stage087MetricStatus.invalidData);
    });

    test('binds selected and comparison values to declared report outputs', () {
      final hidden = _project(
        result: _result({'hidden_total': 999}),
        definition: _definition(),
      );
      final mismatchedIdentity = _project(
        result: _result({'revenue': 10}),
        definition: _definition(),
        resultReportId: 'another_report',
      );
      final undeclaredAppliedFilter = _project(
        result: _result({'revenue': 10}),
        definition: _definition(),
        appliedFilters: const {'undeclared_filter': 'previous'},
        periodStartInclusive: DateTime.utc(2026, 12, 1),
        periodEndExclusive: DateTime.utc(2027, 1, 1),
      );
      final comparison = _project(
        result: _result({'revenue': 125}),
        definition: _definition(
          comparisonAggregateId: 'previous',
          filters: const {'period_key': 'current'},
          periodFilterFields: const ['period_key'],
          periodStartInclusive: DateTime.utc(2026, 12, 1),
          periodEndExclusive: DateTime.utc(2027, 1, 1),
          comparisonFilters: const {'period_key': 'previous'},
          comparisonPeriodStartInclusive: DateTime.utc(2026, 11, 1),
          comparisonPeriodEndExclusive: DateTime.utc(2026, 12, 1),
        ),
        comparisonResult: _result({'previous': 100}),
        appliedFilters: const {'period_key': 'current'},
        comparisonAppliedFilters: const {'period_key': 'previous'},
        periodStartInclusive: DateTime.utc(2026, 12, 1),
        periodEndExclusive: DateTime.utc(2027, 1, 1),
        comparisonStartInclusive: DateTime.utc(2026, 11, 1),
        comparisonEndExclusive: DateTime.utc(2026, 12, 1),
      );
      final mismatchedComparison = _project(
        result: _result({'revenue': 125}),
        definition: _definition(
          comparisonAggregateId: 'previous',
          filters: const {'period_key': 'current'},
          periodFilterFields: const ['period_key'],
          periodStartInclusive: DateTime.utc(2026, 12, 1),
          periodEndExclusive: DateTime.utc(2027, 1, 1),
          comparisonFilters: const {'period_key': 'previous'},
          comparisonPeriodStartInclusive: DateTime.utc(2026, 11, 1),
          comparisonPeriodEndExclusive: DateTime.utc(2026, 12, 1),
        ),
        comparisonResult: _result({'previous': 100}),
        comparisonReportId: 'another_report',
        appliedFilters: const {'period_key': 'current'},
        comparisonAppliedFilters: const {'period_key': 'previous'},
        periodStartInclusive: DateTime.utc(2026, 12, 1),
        periodEndExclusive: DateTime.utc(2027, 1, 1),
        comparisonStartInclusive: DateTime.utc(2026, 11, 1),
        comparisonEndExclusive: DateTime.utc(2026, 12, 1),
      );
      final samePeriodComparison = _project(
        result: _result({'revenue': 125}),
        definition: _definition(
          comparisonAggregateId: 'previous',
          filters: const {'period_key': 'current'},
          periodStartInclusive: DateTime.utc(2026, 12, 1),
          periodEndExclusive: DateTime.utc(2027, 1, 1),
          comparisonFilters: const {'period_key': 'current'},
          comparisonPeriodStartInclusive: DateTime.utc(2026, 12, 1),
          comparisonPeriodEndExclusive: DateTime.utc(2027, 1, 1),
        ),
        comparisonResult: _result({'previous': 100}),
        periodStartInclusive: DateTime.utc(2026, 12, 1),
        periodEndExclusive: DateTime.utc(2027, 1, 1),
        comparisonStartInclusive: DateTime.utc(2026, 12, 1),
        comparisonEndExclusive: DateTime.utc(2027, 1, 1),
        appliedFilters: const {'period_key': 'current'},
        comparisonAppliedFilters: const {'period_key': 'current'},
      );
      final sameFiltersDifferentPeriods = _project(
        result: _result({'revenue': 125}),
        definition: _definition(
          comparisonAggregateId: 'previous',
          filters: const {'period_key': 'current'},
          periodStartInclusive: DateTime.utc(2026, 12, 1),
          periodEndExclusive: DateTime.utc(2027, 1, 1),
          comparisonFilters: const {'period_key': 'current'},
          comparisonPeriodStartInclusive: DateTime.utc(2026, 11, 1),
          comparisonPeriodEndExclusive: DateTime.utc(2026, 12, 1),
        ),
        comparisonResult: _result({'previous': 100}),
        appliedFilters: const {'period_key': 'current'},
        comparisonAppliedFilters: const {'period_key': 'current'},
        periodStartInclusive: DateTime.utc(2026, 12, 1),
        periodEndExclusive: DateTime.utc(2027, 1, 1),
        comparisonStartInclusive: DateTime.utc(2026, 11, 1),
        comparisonEndExclusive: DateTime.utc(2026, 12, 1),
      );

      expect(hidden.status, Stage087MetricStatus.invalidData);
      expect(mismatchedIdentity.status, Stage087MetricStatus.invalidData);
      expect(undeclaredAppliedFilter.status, Stage087MetricStatus.invalidData);
      expect(comparison.status, Stage087MetricStatus.ready);
      expect(mismatchedComparison.status, Stage087MetricStatus.invalidData);
      expect(samePeriodComparison.status, Stage087MetricStatus.invalidData);
      expect(sameFiltersDifferentPeriods.status, Stage087MetricStatus.ready);
    });

    test('binds period filters and requires matching shared filters', () {
      final current = {'region': 'north', 'period_key': '2026-12'};
      final previous = {'region': 'north', 'period_key': '2026-11'};
      Stage087MetricValue run({
        Map<String, Object?>? currentFilters,
        Map<String, Object?>? comparisonFilters,
        Map<String, Object?>? currentApplied,
        Map<String, Object?>? comparisonApplied,
        List<String> periodFields = const ['period_key'],
      }) {
        final selectedCurrent = currentFilters ?? current;
        final selectedComparison = comparisonFilters ?? previous;
        return _project(
          result: _result({'revenue': 125}),
          definition: _definition(
            comparisonAggregateId: 'previous',
            filters: selectedCurrent,
            periodFilterFields: periodFields,
            periodStartInclusive: DateTime.utc(2026, 12),
            periodEndExclusive: DateTime.utc(2027, 1),
            comparisonFilters: selectedComparison,
            comparisonPeriodStartInclusive: DateTime.utc(2026, 11),
            comparisonPeriodEndExclusive: DateTime.utc(2026, 12),
          ),
          comparisonResult: _result({'previous': 100}),
          appliedFilters: currentApplied ?? selectedCurrent,
          comparisonAppliedFilters: comparisonApplied ?? selectedComparison,
          periodStartInclusive: DateTime.utc(2026, 12),
          periodEndExclusive: DateTime.utc(2027, 1),
          comparisonStartInclusive: DateTime.utc(2026, 11),
          comparisonEndExclusive: DateTime.utc(2026, 12),
        );
      }

      final matching = run();
      final changedSharedFilter = run(
        comparisonFilters: const {'region': 'south', 'period_key': '2026-11'},
      );
      final mismatchedPeriodResult = run(
        comparisonApplied: const {'region': 'north', 'period_key': '2026-10'},
      );
      final missingPeriodFilter = run(
        currentFilters: const {'region': 'north'},
        comparisonFilters: const {'region': 'north'},
      );

      expect(matching.status, Stage087MetricStatus.ready);
      expect(changedSharedFilter.status, Stage087MetricStatus.invalidData);
      expect(mismatchedPeriodResult.status, Stage087MetricStatus.invalidData);
      expect(missingPeriodFilter.status, Stage087MetricStatus.invalidData);
    });

    test('an empty result stays empty', () {
      final metric = _project(
        result: _result(const {}, empty: true),
        definition: _definition(
          format: Stage087MetricFormat.currency,
          currencyCode: 'USD',
        ),
      );

      expect(metric.status, Stage087MetricStatus.empty);
    });
  });

  testWidgets('renders currency, target, comparison, and freshness', (
    tester,
  ) async {
    final now = DateTime.utc(2026, 12, 6, 0, 31);
    final source = _resolvedSource();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Stage087ReportKpiCard(
            run: _run(
              _result({
                'revenue': MoneyAmount(
                  currencyCode: 'USD',
                  decimalScale: 2,
                  minorUnits: BigInt.from(12550),
                ),
                'previous': MoneyAmount(
                  currencyCode: 'USD',
                  decimalScale: 2,
                  minorUnits: BigInt.from(11000),
                ),
              }),
              appliedFilters: const {'period_key': 'current'},
              periodStartInclusive: DateTime.utc(2026, 12, 1),
              periodEndExclusive: DateTime.utc(2027, 1, 1),
              executedAt: now,
            ),
            comparisonRun: _run(
              _result({
                'revenue': MoneyAmount(
                  currencyCode: 'USD',
                  decimalScale: 2,
                  minorUnits: BigInt.from(12550),
                ),
                'previous': MoneyAmount(
                  currencyCode: 'USD',
                  decimalScale: 2,
                  minorUnits: BigInt.from(11000),
                ),
              }),
              appliedFilters: const {'period_key': 'previous'},
              periodStartInclusive: DateTime.utc(2026, 11, 1),
              periodEndExclusive: DateTime.utc(2026, 12, 1),
              executedAt: now,
            ),
            definition: _definition(
              format: Stage087MetricFormat.currency,
              currencyCode: 'USD',
              comparisonAggregateId: 'previous',
              filters: const {'period_key': 'current'},
              periodFilterFields: const ['period_key'],
              periodStartInclusive: DateTime.utc(2026, 12, 1),
              periodEndExclusive: DateTime.utc(2027, 1, 1),
              comparisonFilters: const {'period_key': 'previous'},
              comparisonPeriodStartInclusive: DateTime.utc(2026, 11, 1),
              comparisonPeriodEndExclusive: DateTime.utc(2026, 12, 1),
              targetValue: 120,
            ),
            resolvedPackage: source.package,
            report: source.report,
            now: () => now,
          ),
        ),
      ),
    );

    expect(find.text('USD 125.50'), findsOneWidget);
    expect(find.text('This month'), findsOneWidget);
    expect(find.text('Previous month: USD 110.00'), findsOneWidget);
    expect(find.text('Target: USD 120.00'), findsOneWidget);
    expect(find.text('Updated ${now.toIso8601String()}'), findsOneWidget);
  });

  testWidgets('renders zero-denominator as explicit unavailable percentage', (
    tester,
  ) async {
    final source = _resolvedSource();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Stage087ReportKpiCard(
            run: _run(
              _result({'completed': 3, 'total': 0}),
              executedAt: DateTime.utc(2026, 12, 6),
            ),
            resolvedPackage: source.package,
            report: source.report,
            definition: Stage087ReportKpiDefinition(
              id: 'completion_rate',
              moduleId: 'sales',
              packageVersion: '1.0.0',
              reportId: 'revenue_summary',
              title: 'Completion',
              aggregateId: 'completed',
              denominatorAggregateId: 'total',
              format: Stage087MetricFormat.percent,
            ),
            now: () => DateTime.utc(2026, 12, 6),
          ),
        ),
      ),
    );

    expect(find.text('—'), findsOneWidget);
    expect(
      find.text('A percentage cannot be calculated from zero.'),
      findsOneWidget,
    );
  });

  testWidgets('hides stale metric values and requests a refresh', (
    tester,
  ) async {
    final source = _resolvedSource();
    final now = DateTime.utc(2026, 12, 6, 1);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Stage087ReportKpiCard(
            run: _run(
              _result({'revenue': 125.5}),
              executedAt: now.subtract(const Duration(minutes: 16)),
            ),
            definition: _definition(
              format: Stage087MetricFormat.currency,
              currencyCode: 'USD',
            ),
            resolvedPackage: source.package,
            report: source.report,
            now: () => now,
          ),
        ),
      ),
    );

    expect(find.text('Data may be out of date'), findsOneWidget);
    expect(
      find.text('Refresh this report to see a current value.'),
      findsOneWidget,
    );
    expect(find.text('USD 125.50'), findsNothing);
  });
}
