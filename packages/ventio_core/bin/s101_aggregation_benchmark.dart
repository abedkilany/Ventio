// Bounded synthetic S101 baseline/candidate benchmark for the existing S083
// core aggregation executor. Build/run outside the timed loop with:
//   dart run bin/s101_aggregation_benchmark.dart --rows=900 --warmups=20 --repetitions=100
// Keep this exact workload and command for both immutable source revisions.
import 'dart:convert';
import 'dart:io';

import '../lib/src/contracts.dart';
import '../lib/src/data_aggregation.dart';
import '../lib/src/multiple_currencies.dart';

const _dimensionRows = 90;

void main(List<String> args) {
  final options = _parseArgs(args);
  final rowCount = options['rows']!;
  final warmups = options['warmups']!;
  final repetitions = options['repetitions']!;
  if (rowCount < 1 ||
      rowCount > 999 ||
      warmups < 0 ||
      warmups > 100 ||
      repetitions < 3 ||
      repetitions > 100) {
    stderr.writeln('rows must be 1..999, warmups 0..100, repetitions 3..100');
    exitCode = 64;
    return;
  }

  final workload = _buildWorkload(rowCount);
  const executor = AggregateQueryExecutor();
  final warmupDurations = <int>[];
  final durations = <int>[];
  String? expectedSignature;
  var observedGroups = 0;

  final rssBefore = ProcessInfo.currentRss;
  final coldStarted = Stopwatch()..start();
  final coldResult = _execute(executor, workload);
  coldStarted.stop();
  expectedSignature = _signature(coldResult);
  observedGroups = coldResult.groups.length;
  final coldElapsedMicroseconds = coldStarted.elapsedMicroseconds;

  for (var index = 0; index < warmups + repetitions; index++) {
    final started = Stopwatch()..start();
    final result = _execute(executor, workload);
    started.stop();
    final signature = _signature(result);
    observedGroups = result.groups.length;
    if (expectedSignature == null) {
      expectedSignature = signature;
    } else if (signature != expectedSignature) {
      stderr.writeln('Aggregate output changed across identical repetitions.');
      exitCode = 2;
      return;
    }
    if (index < warmups) {
      warmupDurations.add(started.elapsedMicroseconds);
    } else {
      durations.add(started.elapsedMicroseconds);
    }
  }
  final rssAfter = ProcessInfo.currentRss;
  durations.sort();

  stdout.writeln(
    jsonEncode({
      'kind': 's101_aggregation_benchmark',
      'workload': {
        'sourceRows': rowCount,
        'dimensionRows': workload.data.last.rows.length,
        'authorizedSourceRows':
            workload.access.allowedRowIds['invoice']!.length,
        'authorizedDimensionRows':
            workload.access.allowedRowIds['customer']!.length,
        'joinFanOut': 1,
        'observedGroups': observedGroups,
        'filter': 'state == posted',
        'measures': ['count', 'sum(amount)', 'average(amount)'],
        'seed': 101014,
      },
      'warmups': warmups,
      'coldElapsedMicroseconds': coldElapsedMicroseconds,
      'warmupElapsedMicroseconds': warmupDurations,
      'repetitions': repetitions,
      'elapsedMicroseconds': durations,
      'summaryMicroseconds': {
        'min': durations.first,
        'median': _percentile(durations, 0.5),
        'p90': _percentile(durations, 0.9),
        'max': durations.last,
      },
      'rssBytes': {
        'before': rssBefore,
        'after': rssAfter,
        'delta': rssAfter - rssBefore,
      },
      'outputSignature': expectedSignature,
      'measurementNotes':
          'RSS is process-wide current RSS sampled around the full trial set; it is not per-call allocation or peak RSS. Setup is excluded from timed trials.',
    }),
  );
}

AggregateQueryResult _execute(
  AggregateQueryExecutor executor,
  _Workload workload,
) => executor.execute(
  schema: workload.schema,
  plan: workload.plan,
  data: workload.data,
  access: workload.access,
);

Map<String, int> _parseArgs(List<String> args) {
  final values = {'rows': 900, 'warmups': 3, 'repetitions': 15};
  for (final arg in args) {
    final match = RegExp(
      r'^--(rows|warmups|repetitions)=(\d+)$',
    ).firstMatch(arg);
    if (match == null) {
      stderr.writeln('Unknown argument: $arg');
      exitCode = 64;
      return values;
    }
    values[match.group(1)!] = int.parse(match.group(2)!);
  }
  return values;
}

int _percentile(List<int> sorted, double fraction) =>
    sorted[((sorted.length - 1) * fraction).ceil()];

String _signature(AggregateQueryResult result) {
  final canonical = result.groups
      .map(
        (group) => {
          for (final key in group.keys.toList()..sort())
            key: _canonical(group[key]),
        },
      )
      .toList();
  return base64Url.encode(utf8.encode(jsonEncode(canonical)));
}

String _canonical(Object? value) {
  if (value is BigInt) return 'bigint:${value.toString()}';
  if (value is AggregateDecimal)
    return 'decimal:${value.coefficient}:${value.scale}';
  return '${value.runtimeType}:$value';
}

_Workload _buildWorkload(int rowCount) {
  const scopeOrg =
      'synthetic-org'; // Labels only; authorization uses row and field grants below.
  if (scopeOrg.isEmpty) throw StateError('Unreachable workload seed.');
  final schema = AggregateSchema(
    tables: [
      AggregateTableDefinition(
        name: 'invoice',
        fields: [
          AggregateFieldDefinition(
            name: 'customer_id',
            type: AggregateFieldType.text,
          ),
          AggregateFieldDefinition(
            name: 'state',
            type: AggregateFieldType.text,
          ),
          AggregateFieldDefinition(
            name: 'amount',
            type: AggregateFieldType.integer,
          ),
        ],
      ),
      AggregateTableDefinition(
        name: 'customer',
        fields: [
          AggregateFieldDefinition(name: 'id', type: AggregateFieldType.text),
          AggregateFieldDefinition(
            name: 'region',
            type: AggregateFieldType.text,
          ),
        ],
      ),
    ],
    joins: [
      AggregateJoinDefinition(
        id: 'invoice_customer',
        fromTable: 'invoice',
        fromField: 'customer_id',
        toTable: 'customer',
        toField: 'id',
        maxMatches: 1,
      ),
    ],
  );
  final invoices = AggregateTableData(
    tableName: 'invoice',
    rows: [
      for (var index = 0; index < rowCount; index++)
        AggregateInputRow(
          id: 'inv-${index.toString().padLeft(4, '0')}',
          values: {
            'customer_id': 'cust-${index % _dimensionRows}',
            'state': index % 3 == 0 ? 'draft' : 'posted',
            'amount': 100 + ((index * 37 + 101014) % 9900),
          },
        ),
    ],
  );
  final customers = AggregateTableData(
    tableName: 'customer',
    rows: [
      for (var index = 0; index < _dimensionRows; index++)
        AggregateInputRow(
          id: 'cust-row-${index.toString().padLeft(3, '0')}',
          values: {'id': 'cust-$index', 'region': 'region-${index % 12}'},
        ),
    ],
  );
  final plan = AggregateQueryPlan(
    sourceTable: 'invoice',
    joinPath: const ['invoice_customer'],
    filters: const [
      AggregateFilter(
        field: AggregateFieldRef(table: 'invoice', field: 'state'),
        equals: 'posted',
      ),
    ],
    groupBy: const [
      AggregateGroupKey(
        id: 'region',
        field: AggregateFieldRef(table: 'customer', field: 'region'),
      ),
    ],
    measures: const [
      AggregateMeasure(id: 'row_count', operation: AggregateOperation.count),
      AggregateMeasure(
        id: 'amount_sum',
        operation: AggregateOperation.sum,
        field: AggregateFieldRef(table: 'invoice', field: 'amount'),
      ),
      AggregateMeasure(
        id: 'amount_average',
        operation: AggregateOperation.average,
        field: AggregateFieldRef(table: 'invoice', field: 'amount'),
        averageScale: 2,
        roundingMode: CurrencyRoundingMode.halfAwayFromZero,
      ),
    ],
  );
  final access = AggregateAccessScope(
    allowedRowIds: {
      'invoice': invoices.rows.map((row) => row.id).toSet(),
      'customer': customers.rows.map((row) => row.id).toSet(),
    },
    readableFields: {
      'invoice': {'customer_id', 'state', 'amount'},
      'customer': {'id', 'region'},
    },
  );
  return _Workload(
    schema: schema,
    plan: plan,
    data: [invoices, customers],
    access: access,
  );
}

class _Workload {
  const _Workload({
    required this.schema,
    required this.plan,
    required this.data,
    required this.access,
  });
  final AggregateSchema schema;
  final AggregateQueryPlan plan;
  final List<AggregateTableData> data;
  final AggregateAccessScope access;
}
