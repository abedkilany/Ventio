// S094 advanced analytics source definitions. NOT_RUN.
import 'package:test/test.dart';

import '../../../lib/src/contracts.dart';
import '../../../lib/src/data_aggregation.dart';
import '../../../lib/src/final16/b/stage094_advanced_analytics.dart';
import '../../../lib/src/multiple_currencies.dart';

void main() {
  const analytics = Stage094AdvancedAnalytics();

  test('pivot totals preserve empty cells and stable dimensions', () {
    final result = analytics.pivot(
      input: AggregateQueryResult([
        {'region': 'east', 'period': '2026-01', 'orders': 2},
        {'region': 'east', 'period': '2026-02', 'orders': 3},
        {'region': 'west', 'period': '2026-02', 'orders': 4},
      ]),
      plan: Stage094PivotPlan(
        rowKey: 'region',
        columnKey: 'period',
        measure: 'orders',
      ),
    );

    expect(result.rowValues, ['east', 'west']);
    expect(result.columnValues, ['2026-01', '2026-02']);
    expect(result.cells['east'], {'2026-01': 2, '2026-02': 3});
    expect(result.cells['west'], {'2026-01': BigInt.zero, '2026-02': 4});
    expect(result.rowTotals, {'east': BigInt.from(5), 'west': BigInt.from(4)});
    expect(result.columnTotals, {
      '2026-01': BigInt.from(2),
      '2026-02': BigInt.from(7),
    });
    expect(result.grandTotal, BigInt.from(9));
  });

  test('pivot registers groups with null measures as missing cells', () {
    final result = analytics.pivot(
      input: AggregateQueryResult([
        {'region': 'east', 'period': 'p1', 'orders': null},
        {'region': 'west', 'period': 'p2', 'orders': 3},
      ]),
      plan: Stage094PivotPlan(
        rowKey: 'region',
        columnKey: 'period',
        measure: 'orders',
      ),
    );

    expect(result.rowValues, ['east', 'west']);
    expect(result.columnValues, ['p1', 'p2']);
    expect(result.cells['east'], {'p1': BigInt.zero, 'p2': BigInt.zero});
    expect(result.cells['west'], {'p1': BigInt.zero, 'p2': 3});
    expect(result.grandTotal, BigInt.from(3));
  });

  test('pivot totals retain exact decimal scales', () {
    final result = analytics.pivot(
      input: AggregateQueryResult([
        {
          'region': 'east',
          'period': 'p1',
          'amount': AggregateDecimal(BigInt.from(125), 2),
        },
        {
          'region': 'east',
          'period': 'p2',
          'amount': AggregateDecimal(BigInt.from(250), 2),
        },
        {
          'region': 'west',
          'period': 'p2',
          'amount': AggregateDecimal(BigInt.from(125), 2),
        },
      ]),
      plan: Stage094PivotPlan(
        rowKey: 'region',
        columnKey: 'period',
        measure: 'amount',
      ),
    );
    expect((result.rowTotals['east'] as AggregateDecimal).toJson(), {
      'coefficient': '375',
      'scale': 2,
    });
    expect((result.columnTotals['p2'] as AggregateDecimal).toJson(), {
      'coefficient': '375',
      'scale': 2,
    });
    expect((result.grandTotal as AggregateDecimal).toJson(), {
      'coefficient': '500',
      'scale': 2,
    });
  });

  test(
    'pivot orders heterogeneous scalar dimensions without casting failures',
    () {
      final result = analytics.pivot(
        input: AggregateQueryResult([
          {'region': 'west', 'period': 1, 'orders': 1},
          {'region': false, 'period': 'later', 'orders': 1},
          {'region': 2, 'period': true, 'orders': 1},
        ]),
        plan: Stage094PivotPlan(
          rowKey: 'region',
          columnKey: 'period',
          measure: 'orders',
        ),
      );

      expect(result.rowValues, [false, 2, 'west']);
      expect(result.columnValues, [true, 1, 'later']);
    },
  );

  test('pivot rejects results beyond the canonical aggregate output bound', () {
    final groups = List.generate(
      maxAggregateOutputGroups + 1,
      (index) => <String, Object?>{
        'region': 'region_$index',
        'period': '2026-01',
        'orders': 1,
      },
    );

    expect(
      () => analytics.pivot(
        input: AggregateQueryResult(groups),
        plan: Stage094PivotPlan(
          rowKey: 'region',
          columnKey: 'period',
          measure: 'orders',
        ),
      ),
      throwsA(isA<ContractError>()),
    );
  });

  test('pivot rejects a cross-product larger than the cell bound', () {
    final groups = List.generate(
      142,
      (index) => <String, Object?>{
        'region': 'region_$index',
        'period': 'period_$index',
        'orders': 1,
      },
    );

    expect(
      () => analytics.pivot(
        input: AggregateQueryResult(groups),
        plan: Stage094PivotPlan(
          rowKey: 'region',
          columnKey: 'period',
          measure: 'orders',
        ),
      ),
      throwsA(isA<ContractError>()),
    );
  });

  test('pivot rejects unconverted or mixed currency cells', () {
    expect(
      () => analytics.pivot(
        input: AggregateQueryResult([
          {
            'region': 'east',
            'period': '2026-01',
            'revenue': MoneyAmount(
              currencyCode: 'USD',
              decimalScale: 2,
              minorUnits: BigInt.from(100),
            ),
          },
          {
            'region': 'east',
            'period': '2026-02',
            'revenue': MoneyAmount(
              currencyCode: 'EUR',
              decimalScale: 2,
              minorUnits: BigInt.from(100),
            ),
          },
        ]),
        plan: Stage094PivotPlan(
          rowKey: 'region',
          columnKey: 'period',
          measure: 'revenue',
        ),
      ),
      throwsA(isA<ContractError>()),
    );
  });

  test('pivot rejects inconsistent exact numeric scales', () {
    expect(
      () => analytics.pivot(
        input: AggregateQueryResult([
          {
            'region': 'east',
            'period': 'p1',
            'amount': AggregateDecimal(BigInt.from(100), 2),
          },
          {
            'region': 'east',
            'period': 'p2',
            'amount': AggregateDecimal(BigInt.from(10), 1),
          },
        ]),
        plan: Stage094PivotPlan(
          rowKey: 'region',
          columnKey: 'period',
          measure: 'amount',
        ),
      ),
      throwsA(isA<ContractError>()),
    );
  });

  test(
    'period comparison keeps money currency and rejects currency changes',
    () {
      final previous = MoneyAmount(
        currencyCode: 'USD',
        decimalScale: 2,
        minorUnits: BigInt.from(1000),
      );
      final current = MoneyAmount(
        currencyCode: 'USD',
        decimalScale: 2,
        minorUnits: BigInt.from(1500),
      );
      final result = Stage094PeriodComparison.compare(
        previous: AggregateQueryResult([
          {'total': previous},
        ]),
        current: AggregateQueryResult([
          {'total': current},
        ]),
        measure: 'total',
        scale: 2,
      );
      expect(result['previous'], previous);
      expect(result['currencyCode'], 'USD');
      expect(result['difference'], 5.0);
      expect(
        () => Stage094PeriodComparison.compare(
          previous: AggregateQueryResult([
            {'total': previous},
          ]),
          current: AggregateQueryResult([
            {
              'total': MoneyAmount(
                currencyCode: 'EUR',
                decimalScale: 2,
                minorUnits: BigInt.from(1500),
              ),
            },
          ]),
          measure: 'total',
          scale: 2,
        ),
        throwsA(isA<ContractError>()),
      );
    },
  );

  test('period comparison emits exact difference and percent change', () {
    final comparison = Stage094PeriodComparison.compare(
      previous: AggregateQueryResult([
        {'total': 40},
      ]),
      current: AggregateQueryResult([
        {'total': 50},
      ]),
      measure: 'total',
      scale: 0,
    );
    expect(comparison['difference'], 10);
    expect(comparison['percentChange'], 25.0);
  });

  test('period comparison rounds percent ties like trend analytics', () {
    final comparison = Stage094PeriodComparison.compare(
      previous: AggregateQueryResult([
        {'total': 2000000000},
      ]),
      current: AggregateQueryResult([
        {'total': 2000000010},
      ]),
      measure: 'total',
      scale: 0,
    );
    expect(comparison['percentChange'], 0.000001);
  });

  test('zero baseline is explicit and invalid expressions are rejected', () {
    final comparison = Stage094PeriodComparison.compare(
      previous: AggregateQueryResult([
        {'total': 0},
      ]),
      current: AggregateQueryResult([
        {'total': 4},
      ]),
      measure: 'total',
      scale: 0,
    );
    expect(comparison.containsKey('percentChange'), isTrue);
    expect(comparison['percentChange'], isNull);
    expect(
      () => Stage094PivotPlan(
        rowKey: 'region',
        columnKey: 'period',
        measure: 'amount + secret',
      ),
      throwsA(isA<ContractError>()),
    );
  });

  test('protected dimensions cannot be selected when absent upstream', () {
    expect(
      () => analytics.pivot(
        input: AggregateQueryResult([
          {'region': 'east', 'period': '2026-01', 'orders': 2},
        ]),
        plan: Stage094PivotPlan(
          rowKey: 'region',
          columnKey: 'secret',
          measure: 'orders',
        ),
      ),
      throwsA(isA<ContractError>()),
    );
  });
}
