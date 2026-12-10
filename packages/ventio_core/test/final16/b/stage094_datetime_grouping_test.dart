// S094 timezone-equivalent datetime aggregation regression. NOT_RUN.
import 'package:test/test.dart';

import '../../../lib/src/data_aggregation.dart';

void main() {
  test('trusted datetime group keys normalize equivalent offsets to UTC', () {
    const field = 'occurred_at';
    final plan = AggregateQueryPlan(
      sourceTable: 'event',
      groupBy: const [
        AggregateGroupKey(
          id: 'period_key',
          field: AggregateFieldRef(table: 'event', field: field),
        ),
      ],
      measures: const [
        AggregateMeasure(
          id: 'event_count',
          operation: AggregateOperation.count,
        ),
      ],
      canonicalDateTimeFields: const {field},
    );
    final result = const AggregateQueryExecutor().execute(
      schema: AggregateSchema(
        tables: [
          AggregateTableDefinition(
            name: 'event',
            fields: [
              AggregateFieldDefinition(
                name: field,
                type: AggregateFieldType.text,
              ),
            ],
          ),
        ],
      ),
      plan: plan,
      data: [
        AggregateTableData(
          tableName: 'event',
          rows: [
            AggregateInputRow(
              id: 'one',
              values: {field: '2026-01-01T00:00:00Z'},
            ),
            AggregateInputRow(
              id: 'two',
              values: {field: '2026-01-01T03:00:00+03:00'},
            ),
          ],
        ),
      ],
      access: AggregateAccessScope(
        allowedRowIds: {
          'event': {'one', 'two'},
        },
        readableFields: {
          'event': {field},
        },
      ),
    );

    expect(result.groups, [
      {'period_key': '2026-01-01T00:00:00.000Z', 'event_count': 2},
    ]);
  });
}
