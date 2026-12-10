// S094 exact ratio/trend regression definitions. NOT_RUN.
import 'package:test/test.dart';

import '../../../lib/src/contracts.dart';
import '../../../lib/src/data_aggregation.dart';
import '../../../lib/src/final16/b/stage094_ratio_trend.dart';
import '../../../lib/src/multiple_currencies.dart';

void main() {
  const calculator = Stage094RatioTrendCalculator();

  test('ratio uses exact output precision', () {
    final ratio = calculator.ratio(
      result: AggregateQueryResult([
        {'sales': 25, 'orders': 5},
      ]),
      definition: Stage094RatioDefinition(
        numerator: 'sales',
        denominator: 'orders',
        outputScale: 2,
      ),
    );
    expect(ratio, isA<AggregateDecimal>());
    expect(ratio.coefficient, BigInt.from(500));
    expect(ratio.scale, 2);
  });

  test('ratio rejects zero and absent inputs', () {
    expect(
      () => calculator.ratio(
        result: AggregateQueryResult([
          {'sales': 25, 'orders': 0},
        ]),
        definition: Stage094RatioDefinition(
          numerator: 'sales',
          denominator: 'orders',
        ),
      ),
      throwsA(isA<ContractError>()),
    );
    expect(
      () => calculator.ratio(
        result: AggregateQueryResult([
          {'sales': null, 'orders': 5},
        ]),
        definition: Stage094RatioDefinition(
          numerator: 'sales',
          denominator: 'orders',
        ),
      ),
      throwsA(isA<ContractError>()),
    );
  });

  test('ratio rejects a quotient that cannot fit its declared precision', () {
    expect(
      () => calculator.ratio(
        result: AggregateQueryResult([
          {'sales': 1, 'orders': 3},
        ]),
        definition: Stage094RatioDefinition(
          numerator: 'sales',
          denominator: 'orders',
          outputScale: 2,
        ),
      ),
      throwsA(isA<ContractError>()),
    );
  });

  test('ratio rejects operands from different currency contexts', () {
    expect(
      () => calculator.ratio(
        result: AggregateQueryResult([
          {
            'sales': MoneyAmount(
              currencyCode: 'USD',
              decimalScale: 2,
              minorUnits: BigInt.from(1000),
            ),
            'orders': MoneyAmount(
              currencyCode: 'EUR',
              decimalScale: 2,
              minorUnits: BigInt.from(500),
            ),
          },
        ]),
        definition: Stage094RatioDefinition(
          numerator: 'sales',
          denominator: 'orders',
        ),
      ),
      throwsA(isA<ContractError>()),
    );
  });

  test('trend preserves explicit period order and calculates deltas', () {
    final trend = calculator.trend(
      results: [
        AggregateQueryResult([
          {'total': 10},
        ]),
        AggregateQueryResult([
          {'total': 15},
        ]),
        AggregateQueryResult([
          {'total': 12},
        ]),
      ],
      definition: Stage094TrendDefinition(
        measure: 'total',
        periods: ['p1', 'p2', 'p3'],
        valueScale: 0,
      ),
    );
    expect(trend.map((point) => point.period), ['p1', 'p2', 'p3']);
    expect(trend[1].change.coefficient, BigInt.from(5));
    expect(trend[1].percentChange?.coefficient, BigInt.from(50000000));
    expect(trend[2].change.coefficient, BigInt.from(-3));
  });

  test(
    'trend rejects mixed currencies and represents zero percent baseline',
    () {
      expect(
        () => calculator.trend(
          results: [
            AggregateQueryResult([
              {
                'revenue': MoneyAmount(
                  currencyCode: 'USD',
                  decimalScale: 2,
                  minorUnits: BigInt.from(1000),
                ),
              },
            ]),
            AggregateQueryResult([
              {
                'revenue': MoneyAmount(
                  currencyCode: 'EUR',
                  decimalScale: 2,
                  minorUnits: BigInt.from(1100),
                ),
              },
            ]),
          ],
          definition: Stage094TrendDefinition(
            measure: 'revenue',
            periods: ['p1', 'p2'],
          ),
        ),
        throwsA(isA<ContractError>()),
      );
      final zeroBaseline = calculator.trend(
        results: [
          AggregateQueryResult([
            {'total': 0},
          ]),
          AggregateQueryResult([
            {'total': 4},
          ]),
        ],
        definition: Stage094TrendDefinition(
          measure: 'total',
          periods: ['p1', 'p2'],
          valueScale: 0,
        ),
      );
      expect(zeroBaseline[1].change.coefficient, BigInt.from(4));
      expect(zeroBaseline[1].percentChange, isNull);
    },
  );

  test('trend rejects values with precision beyond the declared scale', () {
    expect(
      () => calculator.trend(
        results: [
          AggregateQueryResult([
            {'total': AggregateDecimal(BigInt.from(1234), 3)},
          ]),
          AggregateQueryResult([
            {'total': AggregateDecimal(BigInt.from(2000), 3)},
          ]),
        ],
        definition: Stage094TrendDefinition(
          measure: 'total',
          periods: ['p1', 'p2'],
          valueScale: 2,
        ),
      ),
      throwsA(isA<ContractError>()),
    );
  });

  test(
    'trend and period percentage semantics use the shared half-away rule',
    () {
      final points = calculator.trend(
        results: [
          AggregateQueryResult([
            {'total': 2000000000},
          ]),
          AggregateQueryResult([
            {'total': 2000000010},
          ]),
        ],
        definition: Stage094TrendDefinition(
          measure: 'total',
          periods: ['p1', 'p2'],
          valueScale: 0,
        ),
      );
      expect(points[1].percentChange?.coefficient, BigInt.one);
      expect(points[1].percentChange?.scale, 6);
    },
  );

  test('trend enforces result, field, and period bounds', () {
    expect(
      () => calculator.trend(
        results: [
          AggregateQueryResult([
            {'total': 1},
          ]),
        ],
        definition: Stage094TrendDefinition(
          measure: 'total',
          periods: ['p1', 'p2'],
        ),
      ),
      throwsA(isA<ContractError>()),
    );
    expect(
      () =>
          Stage094TrendDefinition(measure: 'total', periods: ['same', 'same']),
      throwsA(isA<ContractError>()),
    );
  });
}
