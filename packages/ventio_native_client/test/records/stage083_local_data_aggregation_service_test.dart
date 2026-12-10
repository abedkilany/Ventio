// S083 authorized local aggregation coverage. Source-only; NOT_RUN.
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/local_data/local_store_contracts.dart';
import 'package:ventio_native_client/src/records/local_data_aggregation_service.dart';
import 'package:ventio_native_client/src/records/local_record_condition.dart';
import 'package:ventio_native_client/src/records/local_record_models.dart';

class _Records implements LocalRecordOperationsPort {
  _Records(this.rows, {this.rowsByDocType = const {}});

  final List<LocalExtensionRecord> rows;
  final Map<String, List<LocalExtensionRecord>> rowsByDocType;
  final queriedDocTypes = <String>[];
  Set<String>? requestedFields;
  int? requestedLimit;
  final requestedFieldsByDocType = <String, Set<String>?>{};
  final requestedLimitsByDocType = <String, int>{};
  LocalRecordCondition? requestedCondition;
  List<LocalRecordSortTerm> requestedSortTerms = const [];
  bool deny = false;
  bool rawCandidateLimit = false;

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
    queriedDocTypes.add(docTypeName);
    requestedFields = readableFields;
    requestedLimit = limit;
    requestedFieldsByDocType[docTypeName] = readableFields;
    requestedLimitsByDocType[docTypeName] = limit;
    requestedCondition = condition;
    requestedSortTerms = sortTerms;
    if (rawCandidateLimit) {
      throw ArgumentError('The query exceeds the supported processing limit.');
    }
    if (deny) {
      throw const ContractError(
        'PERMISSION_DENIED',
        'Store denied the aggregate query.',
      );
    }
    return LocalRecordQueryResult(
      records: (rowsByDocType[docTypeName] ?? rows).take(limit),
      groupCounts: const [],
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FieldAuthorization implements LocalAggregateFieldAuthorizationPort {
  bool deny = false;
  String? denyDocType;
  Set<String>? checkedFields;
  final checkedByDocType = <String, Set<String>>{};

  @override
  Future<void> requireReadableFields({
    required String moduleId,
    required String docTypeName,
    required RecordScope scope,
    required Set<String> fieldNames,
  }) async {
    checkedFields = fieldNames;
    checkedByDocType[docTypeName] = fieldNames;
    if (deny || denyDocType == docTypeName) {
      throw const ContractError('PERMISSION_DENIED', 'Field access denied.');
    }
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
    if (moduleId != 'sample' ||
        docTypeName != 'Invoice' ||
        scope.organizationId != 'org' ||
        scope.companyId != 'co' ||
        scope.branchId != 'br') {
      throw const ContractError(
        'INVALID_AGGREGATE',
        'Source is not a trusted test DocType.',
      );
    }
    return LocalResolvedAggregateMetadata(schema: schema, sources: sources);
  }
}

void main() {
  const scope = RecordScope(
    organizationId: 'org',
    companyId: 'co',
    branchId: 'br',
  );
  final usd = CurrencyDefinition(code: 'USD', decimalScale: 2);
  final schema = AggregateSchema(
    tables: [
      AggregateTableDefinition(
        name: 'invoices',
        fields: [
          AggregateFieldDefinition(
            name: 'region',
            type: AggregateFieldType.text,
          ),
          AggregateFieldDefinition(
            name: 'amount',
            type: AggregateFieldType.money,
          ),
        ],
      ),
    ],
  );
  final plan = AggregateQueryPlan(
    sourceTable: 'invoices',
    groupBy: const [
      AggregateGroupKey(
        id: 'region',
        field: AggregateFieldRef(table: 'invoices', field: 'region'),
      ),
    ],
    measures: [
      AggregateMeasure(
        id: 'total',
        operation: AggregateOperation.sum,
        field: const AggregateFieldRef(table: 'invoices', field: 'amount'),
        moneyPolicy: MoneyAggregatePolicy.sameCurrency(currencyCode: 'USD'),
      ),
    ],
  );
  final sources = [
    LocalAggregateSourceBinding(
      tableName: 'invoices',
      moduleId: 'sample',
      docTypeName: 'Invoice',
      scope: scope,
      fieldNames: const {'region': 'area', 'amount': 'gross'},
    ),
  ];

  test(
    'S083-SVC01 aggregates only records returned by the permission checked query port',
    () async {
      final records = _Records([
        LocalExtensionRecord(
          recordId: 'inv-1',
          moduleId: 'sample',
          docTypeName: 'Invoice',
          scope: scope,
          schemaVersion: 1,
          revision: 1,
          values: {
            'area': 'west',
            'gross': MoneyAmount.fromMajorUnits(3.20, usd).toJson(),
          },
          updatedAtUtc: DateTime.utc(2026),
          readableFields: ['area', 'gross'],
        ),
        LocalExtensionRecord(
          recordId: 'inv-2',
          moduleId: 'sample',
          docTypeName: 'Invoice',
          scope: scope,
          schemaVersion: 1,
          revision: 1,
          values: {
            'area': 'west',
            'gross': MoneyAmount.fromMajorUnits(4.10, usd).toJson(),
          },
          updatedAtUtc: DateTime.utc(2026),
          readableFields: ['area', 'gross'],
        ),
      ]);
      final fieldAuthorization = _FieldAuthorization();
      final metadata = _Metadata(schema, sources);
      final result =
          await LocalDataAggregationService(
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
      expect(
        (result.groups.single['total'] as MoneyAmount).minorUnits,
        BigInt.from(730),
      );
      expect(records.requestedFields, {'area', 'gross'});
      expect(records.requestedLimit, maxLocalAggregateRows + 1);
      expect(fieldAuthorization.checkedFields, {'area', 'gross'});
      expect(metadata.resolutions, 1);
    },
  );

  test(
    'S083-SVC06 saved detail reports return authorized physical fields and typed values',
    () async {
      final detailSchema = AggregateSchema(
        tables: [
          AggregateTableDefinition(
            name: 'invoice',
            fields: [
              AggregateFieldDefinition(
                name: 'region',
                type: AggregateFieldType.text,
              ),
              AggregateFieldDefinition(
                name: 'amount',
                type: AggregateFieldType.money,
              ),
            ],
          ),
        ],
      );
      final detailSources = [
        LocalAggregateSourceBinding(
          tableName: 'invoice',
          moduleId: 'sample',
          docTypeName: 'Invoice',
          scope: scope,
          fieldNames: const {'region': 'area', 'amount': 'gross'},
        ),
      ];
      final detailReport = ReportDefinition(
        id: 'invoice_detail',
        docType: 'Invoice',
        label: 'Invoice details',
        labelKey: 'extension.sample.report.invoice_detail',
        filterFields: const ['area'],
        aggregates: const [],
        descending: true,
        reportType: 'detail',
        detailFields: const ['area', 'gross'],
        sortBy: 'area',
      );
      final records = _Records([
        LocalExtensionRecord(
          recordId: 'inv-detail-1',
          moduleId: 'sample',
          docTypeName: 'Invoice',
          scope: scope,
          schemaVersion: 1,
          revision: 1,
          values: {
            'area': 'west',
            'gross': MoneyAmount.fromMajorUnits(3.20, usd).toJson(),
          },
          updatedAtUtc: DateTime.utc(2026),
          readableFields: ['area', 'gross'],
        ),
      ]);
      final fieldAuthorization = _FieldAuthorization();
      final result =
          await LocalDataAggregationService(
            records: records,
            fieldAuthorization: fieldAuthorization,
            metadata: _Metadata(detailSchema, detailSources),
          ).executeReportDetails(
            moduleId: 'sample',
            docTypeName: 'Invoice',
            scope: scope,
            report: detailReport,
            condition: LocalRecordCondition.parse({
              'op': 'eq',
              'field': 'area',
              'value': 'west',
            }),
          );
      expect(result.rows.single.recordId, 'inv-detail-1');
      expect(result.rows.single.values['area'], 'west');
      expect(
        (result.rows.single.values['gross'] as MoneyAmount).minorUnits,
        BigInt.from(320),
      );
      expect(result.rows.single.values.keys.toSet(), {'area', 'gross'});
      expect(fieldAuthorization.checkedFields, {'area', 'gross'});
      expect(records.requestedFields, {'area', 'gross'});
      expect(records.requestedCondition?.referencedFields, {'area'});
      expect(records.requestedSortTerms.single.fieldName, 'area');
      expect(records.requestedSortTerms.single.ascending, false);
    },
  );

  test(
    'S083-SVC07 detail reports reject undeclared fields and filters before querying',
    () async {
      final detailSchema = AggregateSchema(
        tables: [
          AggregateTableDefinition(
            name: 'invoice',
            fields: [
              AggregateFieldDefinition(
                name: 'region',
                type: AggregateFieldType.text,
              ),
            ],
          ),
        ],
      );
      final detailSources = [
        LocalAggregateSourceBinding(
          tableName: 'invoice',
          moduleId: 'sample',
          docTypeName: 'Invoice',
          scope: scope,
          fieldNames: const {'region': 'area'},
        ),
      ];
      ReportDefinition report({
        List<String> detailFields = const ['area'],
        List<String> filterFields = const ['area'],
        String docType = 'Invoice',
        String reportType = 'detail',
        String? sortBy,
      }) => ReportDefinition(
        id: 'invoice_detail',
        docType: docType,
        label: 'Invoice details',
        labelKey: 'extension.sample.report.invoice_detail',
        filterFields: filterFields,
        aggregates: const [],
        descending: false,
        reportType: reportType,
        detailFields: detailFields,
        sortBy: sortBy,
      );

      Future<void> expectInvalid({
        required ReportDefinition report,
        LocalRecordCondition? condition,
      }) async {
        final records = _Records(const []);
        await expectLater(
          LocalDataAggregationService(
            records: records,
            fieldAuthorization: _FieldAuthorization(),
            metadata: _Metadata(detailSchema, detailSources),
          ).executeReportDetails(
            moduleId: 'sample',
            docTypeName: 'Invoice',
            scope: scope,
            report: report,
            condition: condition,
          ),
          throwsA(
            isA<ContractError>().having(
              (error) => error.code,
              'code',
              'INVALID_REPORT',
            ),
          ),
        );
        expect(records.requestedLimit, isNull);
      }

      await expectInvalid(report: report(detailFields: const ['unknown']));
      await expectInvalid(
        report: report(),
        condition: LocalRecordCondition.parse({
          'op': 'eq',
          'field': 'unlisted',
          'value': 'value',
        }),
      );
      await expectInvalid(report: report(docType: 'Customer'));
      await expectInvalid(report: report(reportType: 'summary'));
      await expectInvalid(report: report(sortBy: 'unknown'));
    },
  );

  test(
    'S083-SVC08 detail reports preauthorize fields and bound output rows',
    () async {
      final detailSchema = AggregateSchema(
        tables: [
          AggregateTableDefinition(
            name: 'invoice',
            fields: [
              AggregateFieldDefinition(
                name: 'region',
                type: AggregateFieldType.text,
              ),
            ],
          ),
        ],
      );
      final detailSources = [
        LocalAggregateSourceBinding(
          tableName: 'invoice',
          moduleId: 'sample',
          docTypeName: 'Invoice',
          scope: scope,
          fieldNames: const {'region': 'area'},
        ),
      ];
      final detailReport = ReportDefinition(
        id: 'invoice_detail',
        docType: 'Invoice',
        label: 'Invoice details',
        labelKey: 'extension.sample.report.invoice_detail',
        filterFields: const [],
        aggregates: const [],
        descending: false,
        reportType: 'detail',
        detailFields: const ['area'],
      );
      final deniedRecords = _Records(const []);
      final deniedAuthorization = _FieldAuthorization()..deny = true;
      await expectLater(
        LocalDataAggregationService(
          records: deniedRecords,
          fieldAuthorization: deniedAuthorization,
          metadata: _Metadata(detailSchema, detailSources),
        ).executeReportDetails(
          moduleId: 'sample',
          docTypeName: 'Invoice',
          scope: scope,
          report: detailReport,
        ),
        throwsA(
          isA<ContractError>().having(
            (error) => error.code,
            'code',
            'PERMISSION_DENIED',
          ),
        ),
      );
      expect(deniedRecords.requestedLimit, isNull);

      final rows = List.generate(
        2,
        (index) => LocalExtensionRecord(
          recordId: 'inv-$index',
          moduleId: 'sample',
          docTypeName: 'Invoice',
          scope: scope,
          schemaVersion: 1,
          revision: 1,
          values: {'area': 'region-$index'},
          updatedAtUtc: DateTime.utc(2026),
          readableFields: ['area'],
        ),
      );
      final boundedRecords = _Records(rows);
      await expectLater(
        LocalDataAggregationService(
          records: boundedRecords,
          fieldAuthorization: _FieldAuthorization(),
          metadata: _Metadata(detailSchema, detailSources),
        ).executeReportDetails(
          moduleId: 'sample',
          docTypeName: 'Invoice',
          scope: scope,
          report: detailReport,
          maxRows: 1,
        ),
        throwsA(
          isA<ContractError>().having(
            (error) => error.code,
            'code',
            'AGGREGATE_LIMIT',
          ),
        ),
      );
      expect(boundedRecords.requestedLimit, 2);
    },
  );

  test(
    'S083-SVC09 maps raw scoped candidate exhaustion to the aggregate limit',
    () async {
      final aggregateRecords = _Records(const [])..rawCandidateLimit = true;
      await expectLater(
        LocalDataAggregationService(
          records: aggregateRecords,
          fieldAuthorization: _FieldAuthorization(),
          metadata: _Metadata(schema, sources),
        ).execute(
          moduleId: 'sample',
          docTypeName: 'Invoice',
          scope: scope,
          plan: plan,
        ),
        throwsA(
          isA<ContractError>().having(
            (error) => error.code,
            'code',
            'AGGREGATE_LIMIT',
          ),
        ),
      );

      final detailSchema = AggregateSchema(
        tables: [
          AggregateTableDefinition(
            name: 'invoice',
            fields: [
              AggregateFieldDefinition(
                name: 'region',
                type: AggregateFieldType.text,
              ),
            ],
          ),
        ],
      );
      final detailSources = [
        LocalAggregateSourceBinding(
          tableName: 'invoice',
          moduleId: 'sample',
          docTypeName: 'Invoice',
          scope: scope,
          fieldNames: const {'region': 'area'},
        ),
      ];
      final detailRecords = _Records(const [])..rawCandidateLimit = true;
      await expectLater(
        LocalDataAggregationService(
          records: detailRecords,
          fieldAuthorization: _FieldAuthorization(),
          metadata: _Metadata(detailSchema, detailSources),
        ).executeReportDetails(
          moduleId: 'sample',
          docTypeName: 'Invoice',
          scope: scope,
          report: ReportDefinition(
            id: 'invoice_detail',
            docType: 'Invoice',
            label: 'Invoice details',
            labelKey: 'extension.sample.report.invoice_detail',
            filterFields: const [],
            aggregates: const [],
            descending: false,
            reportType: 'detail',
            detailFields: const ['area'],
          ),
        ),
        throwsA(
          isA<ContractError>().having(
            (error) => error.code,
            'code',
            'AGGREGATE_LIMIT',
          ),
        ),
      );
    },
  );

  test(
    'S083-SVC02 propagates store denial and bounds candidate rows',
    () async {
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
        throwsA(
          isA<ContractError>().having(
            (error) => error.code,
            'code',
            'PERMISSION_DENIED',
          ),
        ),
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
        throwsA(
          isA<ContractError>().having(
            (error) => error.code,
            'code',
            'AGGREGATE_LIMIT',
          ),
        ),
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
        throwsA(
          isA<ContractError>().having(
            (error) => error.code,
            'code',
            'PERMISSION_DENIED',
          ),
        ),
      );
      expect(fieldDeniedRecords.requestedLimit, isNull);
      final oversizedRows = _Records(
        List.generate(
          1000,
          (index) => LocalExtensionRecord(
            recordId: 'inv-$index',
            moduleId: 'sample',
            docTypeName: 'Invoice',
            scope: scope,
            schemaVersion: 1,
            revision: 1,
            values: {
              'area': 'west',
              'gross': MoneyAmount.fromMajorUnits(1, usd).toJson(),
            },
            updatedAtUtc: DateTime.utc(2026),
            readableFields: ['area', 'gross'],
          ),
        ),
      );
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
        throwsA(
          isA<ContractError>().having(
            (error) => error.code,
            'code',
            'AGGREGATE_LIMIT',
          ),
        ),
      );
    },
  );

  test(
    'S083-SVC03 rejects invented fields types and joins before querying records',
    () async {
      final invalidPlans = <AggregateQueryPlan>[
        AggregateQueryPlan(
          sourceTable: 'invoices',
          filters: const [
            AggregateFilter(
              field: AggregateFieldRef(table: 'invoices', field: 'secret'),
              equals: 'unexpected',
            ),
          ],
          measures: const [
            AggregateMeasure(id: 'rows', operation: AggregateOperation.count),
          ],
        ),
        AggregateQueryPlan(
          sourceTable: 'invoices',
          measures: const [
            AggregateMeasure(
              id: 'bad_total',
              operation: AggregateOperation.sum,
              field: AggregateFieldRef(table: 'invoices', field: 'region'),
            ),
          ],
        ),
        AggregateQueryPlan(
          sourceTable: 'invoices',
          joinPath: const ['invented_join'],
          measures: const [
            AggregateMeasure(id: 'rows', operation: AggregateOperation.count),
          ],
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
          throwsA(
            isA<ContractError>().having(
              (error) => error.code,
              'code',
              'INVALID_AGGREGATE',
            ),
          ),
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
        throwsA(
          isA<ContractError>().having(
            (error) => error.code,
            'code',
            'INVALID_AGGREGATE',
          ),
        ),
      );
      expect(rejectedSource.requestedLimit, isNull);
    },
  );

  test(
    'S083-SVC04 follows only the declared bounded join after authorizing all tables',
    () async {
      final joinedSchema = AggregateSchema(
        tables: [
          AggregateTableDefinition(
            name: 'orders',
            fields: [
              AggregateFieldDefinition(
                name: 'customer_id',
                type: AggregateFieldType.text,
              ),
              AggregateFieldDefinition(
                name: 'amount',
                type: AggregateFieldType.decimal,
                decimalScale: 2,
              ),
            ],
          ),
          AggregateTableDefinition(
            name: 'customers',
            fields: [
              AggregateFieldDefinition(
                name: 'customer_key',
                type: AggregateFieldType.text,
              ),
              AggregateFieldDefinition(
                name: 'region',
                type: AggregateFieldType.text,
              ),
            ],
          ),
        ],
        joins: [
          AggregateJoinDefinition(
            id: 'order_customer',
            fromTable: 'orders',
            fromField: 'customer_id',
            toTable: 'customers',
            toField: 'customer_key',
            maxMatches: 1,
          ),
        ],
      );
      final joinedPlan = AggregateQueryPlan(
        sourceTable: 'orders',
        joinPath: const ['order_customer'],
        groupBy: const [
          AggregateGroupKey(
            id: 'sales_region',
            field: AggregateFieldRef(table: 'customers', field: 'region'),
          ),
        ],
        measures: const [
          AggregateMeasure(
            id: 'net_total',
            operation: AggregateOperation.sum,
            field: AggregateFieldRef(table: 'orders', field: 'amount'),
          ),
        ],
      );
      final joinedSources = [
        LocalAggregateSourceBinding(
          tableName: 'orders',
          moduleId: 'sample',
          docTypeName: 'Invoice',
          scope: scope,
          fieldNames: const {
            'customer_id': 'customerId',
            'amount': 'netAmount',
          },
        ),
        LocalAggregateSourceBinding(
          tableName: 'customers',
          moduleId: 'sample',
          docTypeName: 'Customer',
          scope: scope,
          fieldNames: const {
            'customer_key': 'customerKey',
            'region': 'salesRegion',
          },
        ),
      ];
      LocalExtensionRecord row({
        required String id,
        required String docType,
        required Map<String, Object?> values,
        required List<String> readable,
      }) => LocalExtensionRecord(
        recordId: id,
        moduleId: 'sample',
        docTypeName: docType,
        scope: scope,
        schemaVersion: 1,
        revision: 1,
        values: values,
        updatedAtUtc: DateTime.utc(2026),
        readableFields: readable,
      );

      final records = _Records(
        const [],
        rowsByDocType: {
          'Invoice': [
            row(
              id: 'inv-1',
              docType: 'Invoice',
              values: {'customerId': 'cust-1', 'netAmount': 10.50},
              readable: ['customerId', 'netAmount'],
            ),
            row(
              id: 'inv-2',
              docType: 'Invoice',
              values: {'customerId': 'cust-2', 'netAmount': 3.25},
              readable: ['customerId', 'netAmount'],
            ),
          ],
          'Customer': [
            row(
              id: 'cust-row-1',
              docType: 'Customer',
              values: {'customerKey': 'cust-1', 'salesRegion': 'west'},
              readable: ['customerKey', 'salesRegion'],
            ),
            row(
              id: 'cust-row-2',
              docType: 'Customer',
              values: {'customerKey': 'cust-2', 'salesRegion': 'east'},
              readable: ['customerKey', 'salesRegion'],
            ),
          ],
        },
      );
      final authorization = _FieldAuthorization();
      final result =
          await LocalDataAggregationService(
            records: records,
            fieldAuthorization: authorization,
            metadata: _Metadata(joinedSchema, joinedSources),
          ).execute(
            moduleId: 'sample',
            docTypeName: 'Invoice',
            scope: scope,
            plan: joinedPlan,
          );
      final totalsByRegion = {
        for (final group in result.groups)
          group['sales_region'] as String:
              group['net_total'] as AggregateDecimal,
      };
      expect(totalsByRegion['west']!.coefficient, BigInt.from(1050));
      expect(totalsByRegion['east']!.coefficient, BigInt.from(325));
      expect(records.queriedDocTypes, ['Invoice', 'Customer']);
      expect(records.requestedLimitsByDocType, {
        'Invoice': 1000,
        'Customer': 1000,
      });
      expect(authorization.checkedByDocType['Invoice'], {
        'customerId',
        'netAmount',
      });
      expect(authorization.checkedByDocType['Customer'], {
        'customerKey',
        'salesRegion',
      });

      final deniedJoinedField = _FieldAuthorization()..denyDocType = 'Customer';
      final noRowsRead = _Records(const []);
      await expectLater(
        LocalDataAggregationService(
          records: noRowsRead,
          fieldAuthorization: deniedJoinedField,
          metadata: _Metadata(joinedSchema, joinedSources),
        ).execute(
          moduleId: 'sample',
          docTypeName: 'Invoice',
          scope: scope,
          plan: joinedPlan,
        ),
        throwsA(
          isA<ContractError>().having(
            (error) => error.code,
            'code',
            'PERMISSION_DENIED',
          ),
        ),
      );
      expect(noRowsRead.queriedDocTypes, isEmpty);

      final excessiveFanout = _Records(
        const [],
        rowsByDocType: {
          'Invoice': [
            row(
              id: 'inv-1',
              docType: 'Invoice',
              values: {'customerId': 'cust-1', 'netAmount': 10.50},
              readable: ['customerId', 'netAmount'],
            ),
          ],
          'Customer': [
            row(
              id: 'cust-row-1',
              docType: 'Customer',
              values: {'customerKey': 'cust-1', 'salesRegion': 'west'},
              readable: ['customerKey', 'salesRegion'],
            ),
            row(
              id: 'cust-row-duplicate',
              docType: 'Customer',
              values: {'customerKey': 'cust-1', 'salesRegion': 'east'},
              readable: ['customerKey', 'salesRegion'],
            ),
          ],
        },
      );
      await expectLater(
        LocalDataAggregationService(
          records: excessiveFanout,
          fieldAuthorization: _FieldAuthorization(),
          metadata: _Metadata(joinedSchema, joinedSources),
        ).execute(
          moduleId: 'sample',
          docTypeName: 'Invoice',
          scope: scope,
          plan: joinedPlan,
        ),
        throwsA(
          isA<ContractError>().having(
            (error) => error.code,
            'code',
            'AGGREGATE_LIMIT',
          ),
        ),
      );
    },
  );

  test(
    'S083-SVC05 joins by internal target ID without projecting or authorizing it as a field',
    () async {
      final idJoinSchema = AggregateSchema(
        tables: [
          AggregateTableDefinition(
            name: 'orders',
            fields: [
              AggregateFieldDefinition(
                name: 'customer_ref',
                type: AggregateFieldType.text,
              ),
              AggregateFieldDefinition(
                name: 'amount',
                type: AggregateFieldType.decimal,
                decimalScale: 2,
              ),
            ],
          ),
          AggregateTableDefinition(
            name: 'customers',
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
            id: 'order_customer_by_id',
            fromTable: 'orders',
            fromField: 'customer_ref',
            toTable: 'customers',
            toField: aggregateRecordIdJoinKey,
            maxMatches: 1,
          ),
        ],
      );
      final idJoinPlan = AggregateQueryPlan(
        sourceTable: 'orders',
        joinPath: const ['order_customer_by_id'],
        groupBy: const [
          AggregateGroupKey(
            id: 'region',
            field: AggregateFieldRef(table: 'customers', field: 'region'),
          ),
        ],
        measures: const [
          AggregateMeasure(
            id: 'amount_total',
            operation: AggregateOperation.sum,
            field: AggregateFieldRef(table: 'orders', field: 'amount'),
          ),
        ],
      );
      final idJoinSources = [
        LocalAggregateSourceBinding(
          tableName: 'orders',
          moduleId: 'sample',
          docTypeName: 'Invoice',
          scope: scope,
          fieldNames: const {
            'customer_ref': 'customerRef',
            'amount': 'netAmount',
          },
        ),
        LocalAggregateSourceBinding(
          tableName: 'customers',
          moduleId: 'sample',
          docTypeName: 'Customer',
          scope: scope,
          // The row ID is supplied by LocalExtensionRecord.recordId, not a field mapping.
          fieldNames: const {'region': 'salesRegion'},
        ),
      ];
      LocalExtensionRecord row({
        required String id,
        required String docType,
        required Map<String, Object?> values,
        required List<String> readable,
      }) => LocalExtensionRecord(
        recordId: id,
        moduleId: 'sample',
        docTypeName: docType,
        scope: scope,
        schemaVersion: 1,
        revision: 1,
        values: values,
        updatedAtUtc: DateTime.utc(2026),
        readableFields: readable,
      );

      final records = _Records(
        const [],
        rowsByDocType: {
          'Invoice': [
            row(
              id: 'order-1',
              docType: 'Invoice',
              values: {'customerRef': 'customer-1', 'netAmount': 12.25},
              readable: ['customerRef', 'netAmount'],
            ),
            row(
              id: 'order-2',
              docType: 'Invoice',
              values: {'customerRef': 'customer-2', 'netAmount': 4.50},
              readable: ['customerRef', 'netAmount'],
            ),
          ],
          'Customer': [
            row(
              id: 'customer-1',
              docType: 'Customer',
              values: {'salesRegion': 'north'},
              readable: ['salesRegion'],
            ),
            row(
              id: 'customer-2',
              docType: 'Customer',
              values: {'salesRegion': 'south'},
              readable: ['salesRegion'],
            ),
          ],
        },
      );
      final authorization = _FieldAuthorization();
      final result =
          await LocalDataAggregationService(
            records: records,
            fieldAuthorization: authorization,
            metadata: _Metadata(idJoinSchema, idJoinSources),
          ).execute(
            moduleId: 'sample',
            docTypeName: 'Invoice',
            scope: scope,
            plan: idJoinPlan,
          );

      final totalsByRegion = {
        for (final group in result.groups)
          group['region'] as String: group['amount_total'] as AggregateDecimal,
      };
      expect(totalsByRegion['north']!.coefficient, BigInt.from(1225));
      expect(totalsByRegion['south']!.coefficient, BigInt.from(450));
      expect(records.requestedFieldsByDocType, {
        'Invoice': {'customerRef', 'netAmount'},
        'Customer': {'salesRegion'},
      });
      expect(authorization.checkedByDocType, {
        'Invoice': {'customerRef', 'netAmount'},
        'Customer': {'salesRegion'},
      });
      expect(
        records.requestedFieldsByDocType.values.expand(
          (fields) => fields ?? const <String>[],
        ),
        isNot(contains(aggregateRecordIdJoinKey)),
      );
      expect(
        authorization.checkedByDocType.values.expand((fields) => fields),
        isNot(contains(aggregateRecordIdJoinKey)),
      );
      for (final group in result.groups) {
        expect(group.keys.toSet(), {'region', 'amount_total'});
        expect(group.keys, isNot(contains(aggregateRecordIdJoinKey)));
      }
    },
  );
}
