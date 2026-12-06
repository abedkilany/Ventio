// S083 authorized local aggregation coverage. Source-only; NOT_RUN.
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/local_data/local_store_contracts.dart';
import 'package:ventio_native_client/src/records/local_data_aggregation_service.dart';
import 'package:ventio_native_client/src/records/local_record_condition.dart';
import 'package:ventio_native_client/src/records/local_record_models.dart';

class _Records implements LocalRecordOperationsPort {
  _Records(this.rows);

  final List<LocalExtensionRecord> rows;
  Set<String>? requestedFields;
  int? requestedLimit;
  bool deny = false;

  @override
  Future<LocalRecordQueryResult> queryRecords({
    required String moduleId,
    required String docTypeName,
    required RecordScope scope,
    String search = '',
    String? filterField,
    String filterContains = '',
    List<LocalRecordSortTerm> sortTerms = const [],
    String? groupBy,
    int offset = 0,
    int limit = 200,
    Set<String>? readableFields,
    LocalRecordCondition? condition,
  }) async {
    requestedFields = readableFields;
    requestedLimit = limit;
    if (deny) throw const ContractError('PERMISSION_DENIED', 'Store denied the aggregate query.');
    return LocalRecordQueryResult(records: rows.take(limit), groupCounts: const []);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FieldAuthorization implements LocalAggregateFieldAuthorizationPort {
  bool deny = false;
  Set<String>? checkedFields;

  @override
  Future<void> requireReadableFields({
    required String moduleId,
    required String docTypeName,
    required RecordScope scope,
    required Set<String> fieldNames,
  }) async {
    checkedFields = fieldNames;
    if (deny) throw const ContractError('PERMISSION_DENIED', 'Field access denied.');
  }
}

class _Metadata implements LocalAggregateMetadataPort {
  _Metadata(this.schema, this.sources);

  final AggregateSchema schema;
  final List<LocalAggregateSourceBinding> sources;
  int resolutions = 0;

  @override
  Future<LocalResolvedAggregateMetadata> resolve({
    required String moduleId,
    required String docTypeName,
    required RecordScope scope,
    required AggregateQueryPlan plan,
  }) async {
    resolutions++;
    if (moduleId != 'sample' || docTypeName != 'Invoice' ||
        scope.organizationId != 'org' || scope.companyId != 'co' ||
        scope.branchId != 'br') {
      throw const ContractError('INVALID_AGGREGATE', 'Source is not a trusted test DocType.');
    }
    return LocalResolvedAggregateMetadata(schema: schema, sources: sources);
  }
}

void main() {
  const scope = RecordScope(organizationId: 'org', companyId: 'co', branchId: 'br');
  final usd = CurrencyDefinition(code: 'USD', decimalScale: 2);
  final schema = AggregateSchema(tables: [
    AggregateTableDefinition(name: 'invoices', fields: [
      AggregateFieldDefinition(name: 'region', type: AggregateFieldType.text),
      AggregateFieldDefinition(name: 'amount', type: AggregateFieldType.money),
    ]),
  ]);
  final plan = AggregateQueryPlan(
    sourceTable: 'invoices',
    groupBy: const [AggregateGroupKey(id: 'region', field: AggregateFieldRef(table: 'invoices', field: 'region'))],
    measures: [AggregateMeasure(
      id: 'total',
      operation: AggregateOperation.sum,
      field: const AggregateFieldRef(table: 'invoices', field: 'amount'),
      moneyPolicy: MoneyAggregatePolicy.sameCurrency(currencyCode: 'USD'),
    )],
  );
  final sources = [LocalAggregateSourceBinding(
    tableName: 'invoices', moduleId: 'sample', docTypeName: 'Invoice', scope: scope,
    fieldNames: const {'region': 'area', 'amount': 'gross'},
  )];

  test('S083-SVC01 aggregates only records returned by the permission checked query port', () async {
    final records = _Records([
      LocalExtensionRecord(
        recordId: 'inv-1', moduleId: 'sample', docTypeName: 'Invoice', scope: scope,
        schemaVersion: 1, revision: 1, values: {
          'area': 'west',
          'gross': MoneyAmount.fromMajorUnits(3.20, usd).toJson(),
        }, updatedAtUtc: DateTime.utc(2026), readableFields: ['area', 'gross'],
      ),
      LocalExtensionRecord(
        recordId: 'inv-2', moduleId: 'sample', docTypeName: 'Invoice', scope: scope,
        schemaVersion: 1, revision: 1, values: {
          'area': 'west',
          'gross': MoneyAmount.fromMajorUnits(4.10, usd).toJson(),
        }, updatedAtUtc: DateTime.utc(2026), readableFields: ['area', 'gross'],
      ),
    ]);
    final fieldAuthorization = _FieldAuthorization();
    final metadata = _Metadata(schema, sources);
    final result = await LocalDataAggregationService(
      records: records,
      fieldAuthorization: fieldAuthorization,
      metadata: metadata,
    ).execute(
      moduleId: 'sample',
      docTypeName: 'Invoice',
      scope: scope,
      plan: plan,
    );
    expect(result.groups.single['region'], 'west');
    expect((result.groups.single['total'] as MoneyAmount).minorUnits, BigInt.from(730));
    expect(records.requestedFields, {'area', 'gross'});
    expect(records.requestedLimit, maxLocalAggregateRows + 1);
    expect(fieldAuthorization.checkedFields, {'area', 'gross'});
    expect(metadata.resolutions, 1);
  });

  test('S083-SVC02 propagates store denial and bounds candidate rows', () async {
    final denied = _Records(const [])..deny = true;
    await expectLater(
      LocalDataAggregationService(
        records: denied,
        fieldAuthorization: _FieldAuthorization(),
        metadata: _Metadata(schema, sources),
      ).execute(
        moduleId: 'sample',
        docTypeName: 'Invoice',
        scope: scope,
        plan: plan,
      ),
      throwsA(isA<ContractError>().having((error) => error.code, 'code', 'PERMISSION_DENIED')),
    );
    final allowed = _Records(const []);
    final fieldAuthorization = _FieldAuthorization();
    await expectLater(
      LocalDataAggregationService(
        records: allowed,
        fieldAuthorization: fieldAuthorization,
        metadata: _Metadata(schema, sources),
      ).execute(
        moduleId: 'sample',
        docTypeName: 'Invoice',
        scope: scope,
        plan: plan,
        maxRows: maxLocalAggregateRows + 1,
      ),
      throwsA(isA<ContractError>().having((error) => error.code, 'code', 'AGGREGATE_LIMIT')),
    );
    final fieldDenied = _FieldAuthorization()..deny = true;
    final fieldDeniedRecords = _Records(const []);
    await expectLater(
      LocalDataAggregationService(
        records: fieldDeniedRecords,
        fieldAuthorization: fieldDenied,
        metadata: _Metadata(schema, sources),
      ).execute(
        moduleId: 'sample',
        docTypeName: 'Invoice',
        scope: scope,
        plan: plan,
      ),
      throwsA(isA<ContractError>().having((error) => error.code, 'code', 'PERMISSION_DENIED')),
    );
    expect(fieldDeniedRecords.requestedLimit, isNull);
    final oversizedRows = _Records(List.generate(1000, (index) => LocalExtensionRecord(
      recordId: 'inv-$index', moduleId: 'sample', docTypeName: 'Invoice', scope: scope,
      schemaVersion: 1, revision: 1, values: {
        'area': 'west',
        'gross': MoneyAmount.fromMajorUnits(1, usd).toJson(),
      }, updatedAtUtc: DateTime.utc(2026), readableFields: ['area', 'gross'],
    )));
    await expectLater(
      LocalDataAggregationService(
        records: oversizedRows,
        fieldAuthorization: _FieldAuthorization(),
        metadata: _Metadata(schema, sources),
      ).execute(
        moduleId: 'sample',
        docTypeName: 'Invoice',
        scope: scope,
        plan: plan,
      ),
      throwsA(isA<ContractError>().having((error) => error.code, 'code', 'AGGREGATE_LIMIT')),
    );
  });

  test('S083-SVC03 rejects invented fields types and joins before querying records', () async {
    final invalidPlans = <AggregateQueryPlan>[
      AggregateQueryPlan(
        sourceTable: 'invoices',
        filters: const [AggregateFilter(
          field: AggregateFieldRef(table: 'invoices', field: 'secret'),
          equals: 'unexpected',
        )],
        measures: const [AggregateMeasure(
          id: 'rows', operation: AggregateOperation.count,
        )],
      ),
      AggregateQueryPlan(
        sourceTable: 'invoices',
        measures: const [AggregateMeasure(
          id: 'bad_total',
          operation: AggregateOperation.sum,
          field: AggregateFieldRef(table: 'invoices', field: 'region'),
        )],
      ),
      AggregateQueryPlan(
        sourceTable: 'invoices',
        joinPath: const ['invented_join'],
        measures: const [AggregateMeasure(
          id: 'rows', operation: AggregateOperation.count,
        )],
      ),
    ];
    for (final invalidPlan in invalidPlans) {
      final records = _Records(const []);
      final fieldAuthorization = _FieldAuthorization();
      await expectLater(
        LocalDataAggregationService(
          records: records,
          fieldAuthorization: fieldAuthorization,
          metadata: _Metadata(schema, sources),
        ).execute(
          moduleId: 'sample',
          docTypeName: 'Invoice',
          scope: scope,
          plan: invalidPlan,
        ),
        throwsA(isA<ContractError>().having((error) => error.code, 'code', 'INVALID_AGGREGATE')),
      );
      expect(records.requestedLimit, isNull);
      expect(fieldAuthorization.checkedFields, isNull);
    }

    final rejectedSource = _Records(const []);
    await expectLater(
      LocalDataAggregationService(
        records: rejectedSource,
        fieldAuthorization: _FieldAuthorization(),
        metadata: _Metadata(schema, sources),
      ).execute(
        moduleId: 'untrusted',
        docTypeName: 'Invoice',
        scope: scope,
        plan: plan,
      ),
      throwsA(isA<ContractError>().having((error) => error.code, 'code', 'INVALID_AGGREGATE')),
    );
    expect(rejectedSource.requestedLimit, isNull);
  });
}
