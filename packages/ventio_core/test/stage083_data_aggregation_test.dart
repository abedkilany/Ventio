import 'package:ventio_core/ventio_core.dart';
// S083 bounded aggregation contract tests. Source-only; NOT_RUN.
import 'support/wave2_cases.dart';

final _schema = AggregateSchema(
  tables: [
    AggregateTableDefinition(
      name: 'order',
      fields: [
        AggregateFieldDefinition(
          name: 'customer_id',
          type: AggregateFieldType.text,
        ),
        AggregateFieldDefinition(
          name: 'region_hint',
          type: AggregateFieldType.text,
        ),
        AggregateFieldDefinition(
          name: 'amount',
          type: AggregateFieldType.decimal,
          decimalScale: 2,
        ),
        AggregateFieldDefinition(
          name: 'posted',
          type: AggregateFieldType.money,
        ),
      ],
    ),
    AggregateTableDefinition(
      name: 'customer',
      fields: [
        AggregateFieldDefinition(name: 'id', type: AggregateFieldType.text),
        AggregateFieldDefinition(name: 'region', type: AggregateFieldType.text),
        AggregateFieldDefinition(name: 'secret', type: AggregateFieldType.text),
      ],
    ),
  ],
  joins: [
    AggregateJoinDefinition(
      id: 'order_customer',
      fromTable: 'order',
      fromField: 'customer_id',
      toTable: 'customer',
      toField: 'id',
      maxMatches: 1,
    ),
  ],
);

final _orders = AggregateTableData(
  tableName: 'order',
  rows: [
    AggregateInputRow(
      id: 'o1',
      values: {
        'customer_id': 'c1',
        'amount': 10.10,
        'region_hint': 'forged',
        'posted': MoneyAmount(
          currencyCode: 'USD',
          decimalScale: 2,
          minorUnits: BigInt.from(1000),
        ),
      },
    ),
    AggregateInputRow(
      id: 'o2',
      values: {
        'customer_id': 'c1',
        'amount': null,
        'region_hint': 'forged',
        'posted': MoneyAmount(
          currencyCode: 'EUR',
          decimalScale: 2,
          minorUnits: BigInt.from(200),
        ),
      },
    ),
    AggregateInputRow(
      id: 'o3',
      values: {
        'customer_id': 'c2',
        'amount': 5.20,
        'region_hint': 'forged',
        'posted': MoneyAmount(
          currencyCode: 'USD',
          decimalScale: 2,
          minorUnits: BigInt.from(520),
        ),
      },
    ),
    AggregateInputRow(
      id: 'o4-hidden',
      values: {
        'customer_id': 'c2',
        'amount': 999.99,
        'region_hint': 'forged',
        'posted': MoneyAmount(
          currencyCode: 'USD',
          decimalScale: 2,
          minorUnits: BigInt.from(99999),
        ),
      },
    ),
  ],
);

final _customers = AggregateTableData(
  tableName: 'customer',
  rows: [
    AggregateInputRow(
      id: 'c1-row',
      values: {'id': 'c1', 'region': 'east', 'secret': 'hidden-east'},
    ),
    AggregateInputRow(
      id: 'c2-row',
      values: {'id': 'c2', 'region': 'west', 'secret': 'hidden-west'},
    ),
  ],
);

AggregateAccessScope _access({bool readSecret = false}) => AggregateAccessScope(
      allowedRowIds: {
        'order': {'o1', 'o2', 'o3'},
        'customer': {'c1-row', 'c2-row'},
      },
      readableFields: {
        'order': {'customer_id', 'amount', 'posted'},
        'customer': {'id', 'region', if (readSecret) 'secret'},
      },
    );

AggregateQueryPlan _decimalPlan() => AggregateQueryPlan(
      sourceTable: 'order',
      joinPath: const ['order_customer'],
      groupBy: const [
        AggregateGroupKey(
          id: 'region',
          field: AggregateFieldRef(table: 'customer', field: 'region'),
        ),
      ],
      measures: const [
        AggregateMeasure(id: 'rows', operation: AggregateOperation.count),
        AggregateMeasure(
          id: 'amount_sum',
          operation: AggregateOperation.sum,
          field: AggregateFieldRef(table: 'order', field: 'amount'),
        ),
        AggregateMeasure(
          id: 'amount_min',
          operation: AggregateOperation.min,
          field: AggregateFieldRef(table: 'order', field: 'amount'),
        ),
        AggregateMeasure(
          id: 'amount_max',
          operation: AggregateOperation.max,
          field: AggregateFieldRef(table: 'order', field: 'amount'),
        ),
        AggregateMeasure(
          id: 'amount_average',
          operation: AggregateOperation.average,
          field: AggregateFieldRef(table: 'order', field: 'amount'),
          averageScale: 2,
          roundingMode: CurrencyRoundingMode.halfAwayFromZero,
        ),
      ],
    );

Future<void> main() async {
  final cases = W2Cases();
  const executor = AggregateQueryExecutor();

  await cases.run(
    'S083-CORE01',
    'S083',
    'Authorized bounded join groups fixture counts and exact decimal totals with nulls',
    () {
      final result = executor.execute(
        schema: _schema,
        plan: _decimalPlan(),
        data: [_orders, _customers],
        access: _access(),
      );
      final byRegion = {
        for (final group in result.groups) group['region']: group,
      };
      final regions = byRegion.keys.cast<String>().toList()..sort();
      w2Equal(
          regions,
          [
            'east',
            'west',
          ],
          'Fixture groups are incomplete or include an unauthorized row.');
      w2Equal(
        byRegion['east']!['rows'],
        2,
        'Count-all must include a row with a null measure.',
      );
      w2Equal(
        (byRegion['east']!['amount_sum'] as AggregateDecimal).toJson(),
        {'coefficient': '1010', 'scale': 2},
        'East decimal sum is incorrect.',
      );
      w2Equal(
        (byRegion['east']!['amount_min'] as AggregateDecimal).toJson(),
        {'coefficient': '1010', 'scale': 2},
        'East minimum is incorrect.',
      );
      w2Equal(
        (byRegion['east']!['amount_max'] as AggregateDecimal).toJson(),
        {'coefficient': '1010', 'scale': 2},
        'East maximum is incorrect.',
      );
      w2Equal(
        (byRegion['east']!['amount_average'] as AggregateDecimal).toJson(),
        {'coefficient': '1010', 'scale': 2},
        'East average is incorrect.',
      );
      w2Equal(
        (byRegion['west']!['amount_sum'] as AggregateDecimal).toJson(),
        {'coefficient': '520', 'scale': 2},
        'Unauthorized row altered the west sum.',
      );
      w2Expect(
        !byRegion.values.any((group) => group.containsKey('secret')),
        'A field outside the aggregate projection leaked into output.',
      );
    },
  );

  await cases.run(
    'S083-CORE02',
    'S083',
    'Denied fields and rows are enforced before aggregate evaluation',
    () {
      final deniedField = AggregateQueryPlan(
        sourceTable: 'order',
        joinPath: const ['order_customer'],
        groupBy: const [
          AggregateGroupKey(
            id: 'secret',
            field: AggregateFieldRef(table: 'customer', field: 'secret'),
          ),
        ],
        measures: const [
          AggregateMeasure(id: 'rows', operation: AggregateOperation.count),
        ],
      );
      w2Contract(
        () => executor.execute(
          schema: _schema,
          plan: deniedField,
          data: [_orders, _customers],
          access: _access(),
        ),
        code: 'INVALID_AGGREGATE',
      );
      final restricted = AggregateAccessScope(
        allowedRowIds: {
          'order': {'o1', 'o2'},
          'customer': {'c1-row'},
        },
        readableFields: {
          'order': {'customer_id', 'amount'},
          'customer': {'id', 'region'},
        },
      );
      final result = executor.execute(
        schema: _schema,
        plan: _decimalPlan(),
        data: [_orders, _customers],
        access: restricted,
      );
      w2Equal(
        result.groups.length,
        1,
        'Unauthorized records must be filtered before grouping.',
      );
      w2Equal(
        result.groups.single['region'],
        'east',
        'Unauthorized customer row influenced aggregate output.',
      );
      w2Equal(
        result.groups.single['rows'],
        2,
        'Authorized row scope was not applied before count.',
      );
    },
  );

  await cases.run(
    'S083-CORE03',
    'S083',
    'Money SUM rejects mixed currencies unless explicit snapshots convert to a declared target',
    () {
      final sum = (MoneyAggregatePolicy policy) => AggregateQueryPlan(
            sourceTable: 'order',
            measures: [
              AggregateMeasure(
                id: 'posted_total',
                operation: AggregateOperation.sum,
                field: const AggregateFieldRef(table: 'order', field: 'posted'),
                moneyPolicy: policy,
              ),
            ],
          );
      w2Contract(
        () => executor.execute(
          schema: _schema,
          plan: sum(MoneyAggregatePolicy.sameCurrency(currencyCode: 'USD')),
          data: [_orders],
          access: _access(),
        ),
        code: 'INVALID_AGGREGATE',
      );
      final eurToUsd = CurrencyRateRecord(
        id: 'eur_usd_snapshot',
        baseCurrency: 'EUR',
        quoteCurrency: 'USD',
        rateCoefficient: BigInt.from(110),
        rateScale: 2,
        effectiveAt: DateTime.utc(2026, 1, 1),
        source: 'approved historical source',
      ).snapshot(capturedAt: DateTime.utc(2026, 1, 2));
      final converted = executor.execute(
        schema: _schema,
        plan: sum(
          MoneyAggregatePolicy.convert(
            targetCurrency: CurrencyDefinition(code: 'USD', decimalScale: 2),
            rateSnapshots: {'EUR': eurToUsd},
            roundingMode: CurrencyRoundingMode.halfAwayFromZero,
          ),
        ),
        data: [_orders],
        access: _access(),
      );
      w2Equal(
        (converted.groups.single['posted_total'] as MoneyAmount)
            .minorUnits
            .toString(),
        '1740',
        'Explicit EUR-to-USD conversion did not reconcile to USD 17.40.',
      );
      final missingSnapshot = sum(
        MoneyAggregatePolicy.convert(
          targetCurrency: CurrencyDefinition(code: 'USD', decimalScale: 2),
          rateSnapshots: const {},
          roundingMode: CurrencyRoundingMode.floor,
        ),
      );
      w2Contract(
        () => executor.execute(
          schema: _schema,
          plan: missingSnapshot,
          data: [_orders],
          access: _access(),
        ),
        code: 'INVALID_AGGREGATE',
      );
    },
  );

  await cases.run(
    'S083-CORE04',
    'S083',
    'Injection-shaped text remains a typed literal and undeclared joins are rejected',
    () {
      final literal = "' OR 1=1 --";
      final schema = AggregateSchema(
        tables: [
          AggregateTableDefinition(
            name: 'note',
            fields: [
              AggregateFieldDefinition(
                name: 'label',
                type: AggregateFieldType.text,
              ),
            ],
          ),
        ],
      );
      final data = AggregateTableData(
        tableName: 'note',
        rows: [
          AggregateInputRow(id: 'n1', values: {'label': literal}),
          AggregateInputRow(id: 'n2', values: {'label': 'ordinary'}),
        ],
      );
      final plan = AggregateQueryPlan(
        sourceTable: 'note',
        filters: [
          AggregateFilter(
            field: const AggregateFieldRef(table: 'note', field: 'label'),
            equals: literal,
          ),
        ],
        measures: const [
          AggregateMeasure(id: 'matching', operation: AggregateOperation.count),
        ],
      );
      final result = executor.execute(
        schema: schema,
        plan: plan,
        data: [data],
        access: AggregateAccessScope(
          allowedRowIds: {
            'note': {'n1', 'n2'},
          },
          readableFields: {
            'note': {'label'},
          },
        ),
      );
      w2Equal(
        result.groups.single['matching'],
        1,
        'Injection-shaped input was interpreted instead of compared as a literal.',
      );
      final invalidJoin = AggregateQueryPlan(
        sourceTable: 'order',
        joinPath: const ['missing_join'],
        measures: const [
          AggregateMeasure(id: 'rows', operation: AggregateOperation.count),
        ],
      );
      w2Contract(
        () => executor.execute(
          schema: _schema,
          plan: invalidJoin,
          data: [_orders],
          access: _access(),
        ),
        code: 'INVALID_AGGREGATE',
      );
    },
  );

  await cases.run(
    'S083-CORE05',
    'S083',
    'Input rows groups and declared join fan-out remain bounded',
    () {
      w2Contract(
        () => executor.execute(
          schema: _schema,
          plan: _decimalPlan(),
          data: [_orders, _customers],
          access: _access(),
          limits: AggregateExecutionLimits(maxRows: 2),
        ),
        code: 'AGGREGATE_LIMIT',
      );
      w2Contract(
        () => executor.execute(
          schema: _schema,
          plan: _decimalPlan(),
          data: [_orders, _customers],
          access: _access(),
          limits: AggregateExecutionLimits(maxGroups: 1),
        ),
        code: 'AGGREGATE_LIMIT',
      );
      final duplicateCustomer = AggregateTableData(
        tableName: 'customer',
        rows: [
          ..._customers.rows,
          AggregateInputRow(
            id: 'c1-duplicate',
            values: {'id': 'c1', 'region': 'east', 'secret': null},
          ),
        ],
      );
      final broadAccess = AggregateAccessScope(
        allowedRowIds: {
          'order': {'o1'},
          'customer': {'c1-row', 'c2-row', 'c1-duplicate'},
        },
        readableFields: {
          'order': {'customer_id', 'amount'},
          'customer': {'id', 'region'},
        },
      );
      w2Contract(
        () => executor.execute(
          schema: _schema,
          plan: _decimalPlan(),
          data: [_orders, duplicateCustomer],
          access: broadAccess,
        ),
        code: 'AGGREGATE_LIMIT',
      );
    },
  );

  await cases.run(
    'S083-CORE07',
    'S083',
    'Trusted joins may target internal record IDs without making IDs queryable fields',
    () {
      final idSchema = AggregateSchema(
        tables: [
          AggregateTableDefinition(
            name: 'invoice',
            fields: [
              AggregateFieldDefinition(
                name: 'customer_ref',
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
            fromField: 'customer_ref',
            toTable: 'customer',
            toField: aggregateRecordIdJoinKey,
          ),
        ],
      );
      final invoiceData = AggregateTableData(
        tableName: 'invoice',
        rows: [
          AggregateInputRow(
            id: 'invoice-1',
            values: {'customer_ref': 'customer-1', 'amount': 7},
          ),
          AggregateInputRow(
            id: 'invoice-2',
            values: {'customer_ref': 'customer-2', 'amount': 9},
          ),
        ],
      );
      final customerData = AggregateTableData(
        tableName: 'customer',
        rows: [
          AggregateInputRow(id: 'customer-1', values: {'region': 'east'}),
          AggregateInputRow(id: 'customer-2', values: {'region': 'west'}),
          AggregateInputRow(
            id: 'customer-hidden',
            values: {'region': 'hidden'},
          ),
        ],
      );
      final idAccess = AggregateAccessScope(
        allowedRowIds: {
          'invoice': {'invoice-1', 'invoice-2'},
          // The unauthorized target must be excluded before the internal-ID join.
          'customer': {'customer-1', 'customer-2'},
        },
        readableFields: {
          'invoice': {'customer_ref', 'amount'},
          // No permission is granted for the synthetic key.
          'customer': {'region'},
        },
      );
      final result = executor.execute(
        schema: idSchema,
        plan: AggregateQueryPlan(
          sourceTable: 'invoice',
          joinPath: const ['invoice_customer'],
          groupBy: const [
            AggregateGroupKey(
              id: 'region',
              field: AggregateFieldRef(table: 'customer', field: 'region'),
            ),
          ],
          measures: const [
            AggregateMeasure(
              id: 'amount_total',
              operation: AggregateOperation.sum,
              field: AggregateFieldRef(table: 'invoice', field: 'amount'),
            ),
          ],
        ),
        data: [invoiceData, customerData],
        access: idAccess,
      );
      final byRegion = {
        for (final group in result.groups) group['region']: group,
      };
      w2Equal(
        byRegion.keys.cast<String>().toList()..sort(),
        ['east', 'west'],
        'Internal IDs joined rows or leaked the denied customer.',
      );
      w2Expect(
        byRegion['east']!['amount_total'] == BigInt.from(7),
        'Join to the target row ID failed.',
      );
      w2Expect(
        byRegion['west']!['amount_total'] == BigInt.from(9),
        'Join to the second target row ID failed.',
      );

      final idRef = const AggregateFieldRef(
        table: 'customer',
        field: aggregateRecordIdJoinKey,
      );
      final idPlans = [
        AggregateQueryPlan(
          sourceTable: 'invoice',
          joinPath: const ['invoice_customer'],
          filters: [AggregateFilter(field: idRef, equals: 'customer-1')],
          measures: const [
            AggregateMeasure(id: 'rows', operation: AggregateOperation.count),
          ],
        ),
        AggregateQueryPlan(
          sourceTable: 'invoice',
          joinPath: const ['invoice_customer'],
          groupBy: [AggregateGroupKey(id: 'record', field: idRef)],
          measures: const [
            AggregateMeasure(id: 'rows', operation: AggregateOperation.count),
          ],
        ),
        AggregateQueryPlan(
          sourceTable: 'invoice',
          joinPath: const ['invoice_customer'],
          measures: [
            AggregateMeasure(
              id: 'record_total',
              operation: AggregateOperation.sum,
              field: idRef,
            ),
          ],
        ),
      ];
      for (final plan in idPlans) {
        w2Contract(
          () => executor.execute(
            schema: idSchema,
            plan: plan,
            data: [invoiceData, customerData],
            access: idAccess,
          ),
          code: 'INVALID_AGGREGATE',
        );
      }
      w2Contract(
        () => AggregateFieldDefinition(
          name: aggregateRecordIdJoinKey,
          type: AggregateFieldType.text,
        ),
        code: 'INVALID_AGGREGATE',
      );

      w2Contract(
        () => AggregateSchema(
          tables: idSchema.tables,
          joins: [
            AggregateJoinDefinition(
              id: 'unbounded_id_match',
              fromTable: 'invoice',
              fromField: 'customer_ref',
              toTable: 'customer',
              toField: aggregateRecordIdJoinKey,
              maxMatches: 2,
            ),
          ],
        ),
        code: 'INVALID_AGGREGATE',
      );
    },
  );

  await cases.run(
    'S083-CORE08',
    'S083',
    'Internal record-ID joins require a declared target table',
    () {
      w2Contract(
        () => AggregateSchema(
          tables: [
            AggregateTableDefinition(
              name: 'invoice',
              fields: [
                AggregateFieldDefinition(
                  name: 'customer_ref',
                  type: AggregateFieldType.text,
                ),
              ],
            ),
          ],
          joins: [
            AggregateJoinDefinition(
              id: 'invoice_missing_customer',
              fromTable: 'invoice',
              fromField: 'customer_ref',
              toTable: 'missing_customer',
              toField: aggregateRecordIdJoinKey,
            ),
          ],
        ),
        code: 'INVALID_AGGREGATE',
      );
    },
  );
}
