// S094 trusted report analytics runner regressions. NOT_RUN under D-FINAL16-010.
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio_core/src/contracts.dart';
import 'package:ventio_core/src/data_aggregation.dart';
import 'package:ventio_core/src/final16/b/stage094_analytics_definition.dart';
import 'package:ventio_core/src/multiple_currencies.dart';
import 'package:ventio_native_client/src/application_runtime/stage094_analytics_runtime.dart';

void main() {
  const runner = Stage094ReportAnalyticsRunner();

  AggregateQueryPlan trustedPlan({
    required Map<String, String> groupKeyIds,
    required Set<String> aggregateIds,
    Map<String, AggregateMeasureResultShape> shapes = const {},
  }) => AggregateQueryPlan(
    sourceTable: 'sales',
    groupBy: [
      for (final entry in groupKeyIds.entries)
        AggregateGroupKey(
          id: entry.value,
          field: AggregateFieldRef(table: 'sales', field: entry.key),
        ),
    ],
    measures: [
      for (final id in aggregateIds)
        shapes[id]?.kind == AggregateMeasureResultKind.decimal
            ? AggregateMeasure(
                id: id,
                operation: AggregateOperation.sum,
                field: AggregateFieldRef(table: 'sales', field: 'amount'),
              )
            : AggregateMeasure(id: id, operation: AggregateOperation.count),
    ],
    analyticsGroupKeyIdsByField: groupKeyIds,
    analyticsMeasureShapesById: {
      for (final id in aggregateIds)
        id: shapes[id] ?? const AggregateMeasureResultShape.integer(),
    },
  );

  Stage094AnalyticsResult execute({
    required Stage094AnalyticsDefinition definition,
    required List<Map<String, Object?>> groups,
    required Map<String, String> groupKeyIds,
    required Set<String> dimensions,
    Set<String> periodFields = const {'period'},
    String periodFieldType = 'text',
    Set<String> aggregates = const {'sales', 'orders'},
  }) => runner.execute(
    definition: definition,
    aggregateResult: AggregateQueryResult(groups),
    trustedPlan: trustedPlan(
      groupKeyIds: groupKeyIds,
      aggregateIds: aggregates,
    ),
    authorizedDimensionFields: dimensions,
    authorizedPeriodLabelFields: periodFields,
    authorizedPeriodFieldTypes: {
      for (final field in periodFields) field: periodFieldType,
    },
    declaredAggregateIds: aggregates,
    moduleId: 'module_a',
    packageVersion: '1.0.0',
    reportId: 'sales_report',
    appliedFilters: const {'state': 'posted'},
  );

  test('trusted period comparison uses the two selected groups', () {
    final result = execute(
      definition: Stage094AnalyticsDefinition(
        kind: Stage094AnalyticsKind.periodComparison,
        columnField: 'period',
        measureId: 'sales',
        periods: const ['p1', 'p2'],
      ),
      groups: const [
        {'period_key': 'p2', 'sales': 15},
        {'period_key': 'p1', 'sales': 10},
      ],
      groupKeyIds: const {'period': 'period_key'},
      dimensions: const {'period'},
    );

    expect(result.comparison, isNotNull);
    expect(result.comparison!['previous'], 10);
    expect(result.comparison!['current'], 15);
    expect(result.comparison!['difference'], isNotNull);
    expect(result.comparison!['percentChange'], isNotNull);
  });

  test('period comparison represents a zero baseline without division', () {
    final result = execute(
      definition: Stage094AnalyticsDefinition(
        kind: Stage094AnalyticsKind.periodComparison,
        columnField: 'period',
        measureId: 'sales',
        periods: const ['p1', 'p2'],
      ),
      groups: const [
        {'period_key': 'p1', 'sales': 0},
        {'period_key': 'p2', 'sales': 10},
      ],
      groupKeyIds: const {'period': 'period_key'},
      dimensions: const {'period'},
    );

    expect(result.comparison!['previous'], 0);
    expect(result.comparison!['current'], 10);
    expect(result.comparison!['percentChange'], isNull);
  });

  test(
    'trusted trend preserves explicit period order from aggregate groups',
    () {
      final result = execute(
        definition: Stage094AnalyticsDefinition(
          kind: Stage094AnalyticsKind.trend,
          columnField: 'period',
          measureId: 'sales',
          periods: const ['p1', 'p2'],
        ),
        groups: const [
          {'period_key': 'p2', 'sales': 15},
          {'period_key': 'p1', 'sales': 10},
        ],
        groupKeyIds: const {'period': 'period_key'},
        dimensions: const {'period'},
      );

      expect(result.trend.map((point) => point.period), ['p1', 'p2']);
      expect(result.trend[0].value.coefficient, BigInt.from(1000));
      expect(result.trend[1].change.coefficient, BigInt.from(500));
    },
  );

  test('date period selection matches canonical installed date groups', () {
    final result = execute(
      definition: Stage094AnalyticsDefinition(
        kind: Stage094AnalyticsKind.periodComparison,
        columnField: 'period',
        measureId: 'sales',
        periods: const ['2026-03-01', '2026-03-02'],
      ),
      groups: const [
        {'period_key': '2026-03-02', 'sales': 15},
        {'period_key': '2026-03-01', 'sales': 10},
      ],
      groupKeyIds: const {'period': 'period_key'},
      dimensions: const {'period'},
      periodFieldType: 'date',
    );

    expect(result.comparison!['previous'], 10);
    expect(result.comparison!['current'], 15);
  });

  test('datetime period selection normalizes offsets to trusted UTC keys', () {
    final result = execute(
      definition: Stage094AnalyticsDefinition(
        kind: Stage094AnalyticsKind.trend,
        columnField: 'period',
        measureId: 'sales',
        periods: const [
          '2026-03-01T00:00:00-05:00',
          '2026-03-02T00:00:00-05:00',
        ],
      ),
      groups: const [
        {'period_key': '2026-03-02T05:00:00.000Z', 'sales': 15},
        {'period_key': '2026-03-01T05:00:00.000Z', 'sales': 10},
      ],
      groupKeyIds: const {'period': 'period_key'},
      dimensions: const {'period'},
      periodFieldType: 'datetime',
    );

    expect(result.trend.map((point) => point.period), [
      '2026-03-01T05:00:00.000Z',
      '2026-03-02T05:00:00.000Z',
    ]);
    expect(result.trend.map((point) => point.value.coefficient), [
      BigInt.from(1000),
      BigInt.from(1500),
    ]);
  });

  test(
    'runner rejects a group mapping that disagrees with the executed plan',
    () {
      expect(
        () => execute(
          definition: Stage094AnalyticsDefinition(
            kind: Stage094AnalyticsKind.periodComparison,
            columnField: 'period',
            measureId: 'sales',
            periods: const ['p1', 'p2'],
          ),
          groups: const [
            {'other_key': 'p1', 'sales': 1},
            {'other_key': 'p2', 'sales': 2},
          ],
          groupKeyIds: const {'period': 'period_key'},
          dimensions: const {'period'},
        ),
        throwsA(isA<FormatException>()),
      );
    },
  );

  test('trusted ratio returns one exact value for each authorized group', () {
    final result = execute(
      definition: Stage094AnalyticsDefinition(
        kind: Stage094AnalyticsKind.ratio,
        rowField: 'region',
        numeratorAggregateId: 'sales',
        denominatorAggregateId: 'orders',
        outputScale: 2,
      ),
      groups: const [
        {'region_key': 'east', 'sales': 25, 'orders': 5},
        {'region_key': 'west', 'sales': 18, 'orders': 3},
      ],
      groupKeyIds: const {'region': 'region_key'},
      dimensions: const {'region'},
    );

    expect(result.ratios.map((group) => group.groupValue), ['east', 'west']);
    expect(result.ratios.map((group) => group.value.coefficient), [
      BigInt.from(500),
      BigInt.from(600),
    ]);
  });

  test('ratio rejects a zero denominator and trend marks a zero baseline', () {
    expect(
      () => execute(
        definition: Stage094AnalyticsDefinition(
          kind: Stage094AnalyticsKind.ratio,
          numeratorAggregateId: 'sales',
          denominatorAggregateId: 'orders',
        ),
        groups: const [
          {'sales': 25, 'orders': 0},
        ],
        groupKeyIds: const {},
        dimensions: const {},
      ),
      throwsA(isA<ContractError>()),
    );
    final zeroBaselineTrend = execute(
      definition: Stage094AnalyticsDefinition(
        kind: Stage094AnalyticsKind.trend,
        columnField: 'period',
        measureId: 'sales',
        periods: const ['p1', 'p2'],
      ),
      groups: const [
        {'period_key': 'p1', 'sales': 0},
        {'period_key': 'p2', 'sales': 10},
      ],
      groupKeyIds: const {'period': 'period_key'},
      dimensions: const {'period'},
    );
    expect(zeroBaselineTrend.trend, hasLength(2));
    expect(zeroBaselineTrend.trend.last.percentChange, isNull);
  });

  test(
    'comparison and trend fail closed when an explicit period is missing',
    () {
      for (final kind in [
        Stage094AnalyticsKind.periodComparison,
        Stage094AnalyticsKind.trend,
      ]) {
        expect(
          () => execute(
            definition: Stage094AnalyticsDefinition(
              kind: kind,
              columnField: 'period',
              measureId: 'sales',
              periods: const ['p1', 'p2'],
            ),
            groups: const [
              {'period_key': 'p1', 'sales': 10},
            ],
            groupKeyIds: const {'period': 'period_key'},
            dimensions: const {'period'},
          ),
          throwsA(isA<FormatException>()),
        );
      }
    },
  );

  test('ratio, trend, and pivot reject incompatible currency contexts', () {
    final usd = MoneyAmount(
      currencyCode: 'USD',
      decimalScale: 2,
      minorUnits: BigInt.from(1000),
    );
    final eur = MoneyAmount(
      currencyCode: 'EUR',
      decimalScale: 2,
      minorUnits: BigInt.from(1200),
    );

    expect(
      () => execute(
        definition: Stage094AnalyticsDefinition(
          kind: Stage094AnalyticsKind.ratio,
          numeratorAggregateId: 'sales',
          denominatorAggregateId: 'orders',
        ),
        groups: [
          {'sales': usd, 'orders': eur},
        ],
        groupKeyIds: const {},
        dimensions: const {},
      ),
      throwsA(isA<ContractError>()),
    );
    expect(
      () => execute(
        definition: Stage094AnalyticsDefinition(
          kind: Stage094AnalyticsKind.periodComparison,
          columnField: 'period',
          measureId: 'sales',
          periods: const ['p1', 'p2'],
        ),
        groups: [
          {'period_key': 'p1', 'sales': usd},
          {'period_key': 'p2', 'sales': eur},
        ],
        groupKeyIds: const {'period': 'period_key'},
        dimensions: const {'period'},
      ),
      throwsA(isA<ContractError>()),
    );
    expect(
      () => execute(
        definition: Stage094AnalyticsDefinition(
          kind: Stage094AnalyticsKind.trend,
          columnField: 'period',
          measureId: 'sales',
          periods: const ['p1', 'p2'],
        ),
        groups: [
          {'period_key': 'p1', 'sales': usd},
          {'period_key': 'p2', 'sales': eur},
        ],
        groupKeyIds: const {'period': 'period_key'},
        dimensions: const {'period'},
      ),
      throwsA(isA<ContractError>()),
    );
    expect(
      () => execute(
        definition: Stage094AnalyticsDefinition(
          kind: Stage094AnalyticsKind.pivot,
          rowField: 'region',
          columnField: 'period',
          measureId: 'sales',
        ),
        groups: [
          {'region_key': 'east', 'period_key': 'p1', 'sales': usd},
          {'region_key': 'east', 'period_key': 'p2', 'sales': eur},
        ],
        groupKeyIds: const {'region': 'region_key', 'period': 'period_key'},
        dimensions: const {'region', 'period'},
      ),
      throwsA(isA<ContractError>()),
    );
  });

  test('runner rejects aggregate output beyond the canonical group bound', () {
    final groups = List.generate(
      maxAggregateOutputGroups + 1,
      (index) => <String, Object?>{
        'region_key': 'r$index',
        'period_key': 'p1',
        'sales': index,
      },
    );
    expect(
      () => execute(
        definition: Stage094AnalyticsDefinition(
          kind: Stage094AnalyticsKind.pivot,
          rowField: 'region',
          columnField: 'period',
          measureId: 'sales',
        ),
        groups: groups,
        groupKeyIds: const {'region': 'region_key', 'period': 'period_key'},
        dimensions: const {'region', 'period'},
      ),
      throwsA(isA<FormatException>()),
    );
  });

  test('runner rejects missing group keys and empty non-pivot outputs', () {
    expect(
      () => execute(
        definition: Stage094AnalyticsDefinition(
          kind: Stage094AnalyticsKind.trend,
          columnField: 'period',
          measureId: 'sales',
          periods: const ['p1', 'p2'],
        ),
        groups: const [
          {'sales': 10},
        ],
        groupKeyIds: const {'period': 'period_key'},
        dimensions: const {'period'},
      ),
      throwsA(isA<FormatException>()),
    );
    expect(
      () => execute(
        definition: Stage094AnalyticsDefinition(
          kind: Stage094AnalyticsKind.ratio,
          numeratorAggregateId: 'sales',
          denominatorAggregateId: 'orders',
        ),
        groups: const [],
        groupKeyIds: const {},
        dimensions: const {},
      ),
      throwsA(isA<FormatException>()),
    );
  });
}
