// S094 authorized-result runner and stale projection cases. NOT_RUN.
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio_core/src/data_aggregation.dart';
import 'package:ventio_core/src/final16/b/stage094_analytics_definition.dart';
import 'package:ventio_native_client/src/application_runtime/stage094_analytics_runtime.dart';

void main() {
  const runner = Stage094ReportAnalyticsRunner();

  AggregateQueryPlan trustedPlan({
    required Map<String, String> groupKeyIds,
    required Set<String> aggregateIds,
    Map<String, AggregateMeasureResultShape> shapes = const {},
  }) => AggregateQueryPlan(
    sourceTable: 'invoices',
    groupBy: [
      for (final entry in groupKeyIds.entries)
        AggregateGroupKey(
          id: entry.value,
          field: AggregateFieldRef(table: 'invoices', field: entry.key),
        ),
    ],
    measures: [
      for (final id in aggregateIds)
        shapes[id]?.kind == AggregateMeasureResultKind.decimal
            ? AggregateMeasure(
                id: id,
                operation: AggregateOperation.sum,
                field: AggregateFieldRef(table: 'invoices', field: 'amount'),
              )
            : AggregateMeasure(id: id, operation: AggregateOperation.count),
    ],
    analyticsGroupKeyIdsByField: groupKeyIds,
    analyticsMeasureShapesById: {
      for (final id in aggregateIds)
        id: shapes[id] ?? const AggregateMeasureResultShape.integer(),
    },
  );

  test(
    'runner pivots only canonical aggregate groups by trusted group IDs',
    () {
      final result = runner.execute(
        definition: Stage094AnalyticsDefinition(
          kind: Stage094AnalyticsKind.pivot,
          rowField: 'region',
          columnField: 'period',
          measureId: 'orders',
        ),
        aggregateResult: AggregateQueryResult([
          {'region_key': 'east', 'period_key': 'p1', 'orders': 2},
          {'region_key': 'east', 'period_key': 'p2', 'orders': 3},
          {'region_key': 'west', 'period_key': 'p2', 'orders': 4},
        ]),
        trustedPlan: trustedPlan(
          groupKeyIds: const {'region': 'region_key', 'period': 'period_key'},
          aggregateIds: const {'orders'},
        ),
        authorizedDimensionFields: const {'region', 'period'},
        authorizedPeriodLabelFields: const {'period'},
        authorizedPeriodFieldTypes: const {'period': 'text'},
        declaredAggregateIds: const {'orders'},
        moduleId: 'module_a',
        packageVersion: '1.0.0',
        reportId: 'orders_by_region',
        appliedFilters: const {'status': 'open'},
      );

      expect(result.pivot!.rowValues, ['east', 'west']);
      expect(result.pivot!.cells['west']?['p1'], BigInt.zero);
      expect(result.pivot!.rowTotals, {
        'east': BigInt.from(5),
        'west': BigInt.from(4),
      });
      expect(result.pivot!.columnTotals, {
        'p1': BigInt.from(2),
        'p2': BigInt.from(7),
      });
      expect(result.pivot!.grandTotal, BigInt.from(9));
      expect(
        result.matchesRun(
          moduleId: 'module_a',
          packageVersion: '1.0.0',
          reportId: 'orders_by_region',
          appliedFilters: const {'status': 'open'},
        ),
        isTrue,
      );
      expect(
        result.matchesRun(
          moduleId: 'module_a',
          packageVersion: '1.0.0',
          reportId: 'orders_by_region',
          appliedFilters: const {'status': 'closed'},
        ),
        isFalse,
      );
    },
  );

  test(
    'all-null decimal pivot cells and totals retain installed source scale',
    () {
      final result = runner.execute(
        definition: Stage094AnalyticsDefinition(
          kind: Stage094AnalyticsKind.pivot,
          rowField: 'region',
          columnField: 'period',
          measureId: 'amount_sum',
          outputScale: 0,
        ),
        aggregateResult: AggregateQueryResult([
          {'region_key': 'east', 'period_key': 'p1', 'amount_sum': null},
        ]),
        trustedPlan: trustedPlan(
          groupKeyIds: const {'region': 'region_key', 'period': 'period_key'},
          aggregateIds: const {'amount_sum'},
          shapes: const {
            'amount_sum': AggregateMeasureResultShape.decimal(scale: 3),
          },
        ),
        authorizedDimensionFields: const {'region', 'period'},
        authorizedPeriodLabelFields: const {'period'},
        authorizedPeriodFieldTypes: const {'period': 'text'},
        declaredAggregateIds: const {'amount_sum'},
        moduleId: 'module_a',
        packageVersion: '1.0.0',
        reportId: 'amounts_by_region',
        appliedFilters: const {},
      );

      expect(
        (result.pivot!.cells['east']?['p1'] as AggregateDecimal).toJson(),
        {'coefficient': '0', 'scale': 3},
      );
      expect((result.pivot!.rowTotals['east'] as AggregateDecimal).toJson(), {
        'coefficient': '0',
        'scale': 3,
      });
      expect((result.pivot!.grandTotal as AggregateDecimal).toJson(), {
        'coefficient': '0',
        'scale': 3,
      });
    },
  );

  test(
    'runner refuses periods absent from the authorized aggregate result',
    () {
      expect(
        () => runner.execute(
          definition: Stage094AnalyticsDefinition(
            kind: Stage094AnalyticsKind.trend,
            columnField: 'period',
            measureId: 'sales',
            periods: ['p1', 'p2'],
          ),
          aggregateResult: AggregateQueryResult([
            {'period_key': 'p1', 'sales': 10},
          ]),
          trustedPlan: trustedPlan(
            groupKeyIds: const {'period': 'period_key'},
            aggregateIds: const {'sales'},
          ),
          authorizedDimensionFields: const {'period'},
          authorizedPeriodLabelFields: const {'period'},
          authorizedPeriodFieldTypes: const {'period': 'text'},
          declaredAggregateIds: const {'sales'},
          moduleId: 'module_a',
          packageVersion: '1.0.0',
          reportId: 'sales_by_period',
          appliedFilters: const {},
        ),
        throwsA(isA<FormatException>()),
      );
    },
  );

  test(
    'ratio is calculated per authorized group and not over unselected fields',
    () {
      final result = runner.execute(
        definition: Stage094AnalyticsDefinition(
          kind: Stage094AnalyticsKind.ratio,
          rowField: 'region',
          numeratorAggregateId: 'sales',
          denominatorAggregateId: 'orders',
          outputScale: 2,
        ),
        aggregateResult: AggregateQueryResult([
          {'region_key': 'east', 'sales': 100, 'orders': 10},
        ]),
        trustedPlan: trustedPlan(
          groupKeyIds: const {'region': 'region_key'},
          aggregateIds: const {'sales', 'orders'},
        ),
        authorizedDimensionFields: const {'region'},
        authorizedPeriodLabelFields: const {},
        authorizedPeriodFieldTypes: const {},
        declaredAggregateIds: const {'sales', 'orders'},
        moduleId: 'module_a',
        packageVersion: '1.0.0',
        reportId: 'sales_per_order',
        appliedFilters: const {},
      );

      expect(result.ratios.single.groupValue, 'east');
      expect(result.ratios.single.value.coefficient, BigInt.from(1000));
    },
  );
}
