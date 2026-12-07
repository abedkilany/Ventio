// S094 portable report analytics metadata definitions. NOT_RUN.
import 'package:test/test.dart';

import '../../../lib/src/contracts.dart';
import '../../../lib/src/final16/b/stage094_analytics_definition.dart';

void main() {
  test('pivot metadata has typed row, column, and aggregate operands', () {
    final definition = Stage094AnalyticsDefinition.fromJson({
      'schemaVersion': 1,
      'kind': 'pivot',
      'rowField': 'region',
      'columnField': 'period',
      'measureId': 'orders',
    });

    definition.validateForReport(
      supportedDimensionFields: {'region', 'period'},
      periodLabelFields: {'period'},
      aggregateIds: {'orders'},
    );
    expect(definition.toJson()['kind'], 'pivot');
  });

  test('period operations require explicit unique bounded period keys', () {
    expect(
      () => Stage094AnalyticsDefinition.fromJson({
        'schemaVersion': 1,
        'kind': 'periodComparison',
        'columnField': 'period',
        'measureId': 'orders',
        'periods': ['2026-01', '2026-01'],
      }),
      throwsA(isA<ContractError>()),
    );
    expect(
      () => Stage094AnalyticsDefinition.fromJson({
        'schemaVersion': 1,
        'kind': 'trend',
        'columnField': 'period',
        'measureId': 'orders',
        'periods': ['p0'],
      }),
      throwsA(isA<ContractError>()),
    );
  });

  test('metadata rejects executable expressions and undeclared operands', () {
    expect(
      () => Stage094AnalyticsDefinition.fromJson({
        'schemaVersion': 1,
        'kind': 'ratio',
        'numeratorAggregateId': 'sales / secret',
        'denominatorAggregateId': 'orders',
      }),
      throwsA(isA<ContractError>()),
    );
    final ratio = Stage094AnalyticsDefinition(
      kind: Stage094AnalyticsKind.ratio,
      numeratorAggregateId: 'sales',
      denominatorAggregateId: 'orders',
    );
    expect(
      () => ratio.validateForReport(
        supportedDimensionFields: const {},
        periodLabelFields: const {},
        aggregateIds: {'sales'},
      ),
      throwsA(isA<ContractError>()),
    );
  });
}
