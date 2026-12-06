import 'package:ventio_core/ventio_core.dart';

import '../../local_data/local_store_contracts.dart';
import 'local_record_condition.dart';
import 'local_record_models.dart';

const int maxLocalAggregateRows = 999;

class LocalAggregateDetailRow {
  LocalAggregateDetailRow({required this.recordId, required Map<String, Object?> values})
      : values = Map.unmodifiable(values);

  final String recordId;
  final Map<String, Object?> values;
}

class LocalAggregateDetailResult {
  LocalAggregateDetailResult(Iterable<LocalAggregateDetailRow> rows)
      : rows = List.unmodifiable(rows);

  final List<LocalAggregateDetailRow> rows;
}

/// A schema table backed by a DocType query. The store applies record, row,
/// field and scope permissions while resolving this binding.
class LocalAggregateSourceBinding {
  LocalAggregateSourceBinding({
    required this.tableName,
    required this.moduleId,
    required this.docTypeName,
    required this.scope,
    required Map<String, String> fieldNames,
  }) : fieldNames = Map.unmodifiable(fieldNames);

  final String tableName;
  final String moduleId;
  final String docTypeName;
  final RecordScope scope;
  /// Aggregate field name to stored DocType field name.
  final Map<String, String> fieldNames;
}

/// Trusted result produced from installed extension metadata. Callers select a
/// module/DocType and typed plan; they do not submit table schemas or field
/// mappings directly to the execution service.
class LocalResolvedAggregateMetadata {
  LocalResolvedAggregateMetadata({
    required this.schema,
    required Iterable<LocalAggregateSourceBinding> sources,
  }) : sources = List.unmodifiable(sources);

  final AggregateSchema schema;
  final List<LocalAggregateSourceBinding> sources;
}

/// Resolves an aggregate request against active, trusted extension metadata.
/// Implementations must reject unknown fields, type mismatches and joins that
/// are not declared by the installed schema.
abstract interface class LocalAggregateMetadataPort {
  Future<LocalResolvedAggregateMetadata> resolve({
    required String moduleId,
    required String docTypeName,
    required RecordScope scope,
    required AggregateQueryPlan plan,
  });
}

/// Adapter to the store's current schema and field permission evaluator.
/// This check runs even when the selected DocType has no matching rows.
abstract interface class LocalAggregateFieldAuthorizationPort {
  Future<void> requireReadableFields({
    required String moduleId,
    required String docTypeName,
    required RecordScope scope,
    required Set<String> fieldNames,
  });
}

/// Performs aggregation only over rows fetched through the existing
/// permission checked record query port. SQL and caller supplied expressions
/// are never evaluated.
class LocalDataAggregationService {
  const LocalDataAggregationService({
    required LocalRecordOperationsPort records,
    required LocalAggregateFieldAuthorizationPort fieldAuthorization,
    required LocalAggregateMetadataPort metadata,
    AggregateQueryExecutor executor = const AggregateQueryExecutor(),
  }) : _records = records,
       _fieldAuthorization = fieldAuthorization,
       _metadata = metadata,
       _executor = executor;

  final LocalRecordOperationsPort _records;
  final LocalAggregateFieldAuthorizationPort _fieldAuthorization;
  final LocalAggregateMetadataPort _metadata;
  final AggregateQueryExecutor _executor;

  /// Resolves schema and physical field mappings from trusted metadata before
  /// validating authorization or querying any record rows.
  Future<AggregateQueryResult> execute({
    required String moduleId,
    required String docTypeName,
    required RecordScope scope,
    required AggregateQueryPlan plan,
    int maxRows = maxLocalAggregateRows,
    int maxGroups = maxAggregateOutputGroups,
  }) async {
    _validateLocalLimits(maxRows, maxGroups);
    final resolved = await _metadata.resolve(
      moduleId: moduleId,
      docTypeName: docTypeName,
      scope: scope,
      plan: plan,
    );
    final schema = resolved.schema;
    final sourceList = resolved.sources;
    final byTable = {for (final source in sourceList) source.tableName: source};
    if (byTable.length != sourceList.length) {
      throw const ContractError('INVALID_AGGREGATE', 'Aggregate source bindings are duplicated.');
    }
    final usedTables = <String>{plan.sourceTable};
    for (final id in plan.joinPath) {
      final join = schema.join(id);
      if (join == null) {
        throw const ContractError('INVALID_AGGREGATE', 'Aggregate join path is not declared.');
      }
      usedTables.addAll([join.fromTable, join.toTable]);
    }
    final source = byTable[plan.sourceTable];
    if (source == null ||
        source.moduleId != moduleId ||
        source.docTypeName != docTypeName ||
        !_sameScope(source.scope, scope)) {
      throw const ContractError(
        'INVALID_AGGREGATE',
        'Trusted metadata does not bind the requested source DocType and scope.',
      );
    }
    for (final binding in sourceList) {
      if (!_sameScope(binding.scope, scope)) {
        throw const ContractError(
          'INVALID_AGGREGATE',
          'Aggregate source bindings must use the requested record scope.',
        );
      }
    }
    final tableByName = <String, AggregateTableDefinition>{};
    final neededByTable = <String, Set<String>>{};
    final storedByTable = <String, Set<String>>{};
    for (final tableName in usedTables) {
      final table = schema.table(tableName);
      final binding = byTable[tableName];
      if (table == null || binding == null) {
        throw const ContractError('INVALID_AGGREGATE', 'Aggregate source binding is missing.');
      }
      final needed = _fieldsUsedByPlan(schema, plan, tableName);
      final storedFields = <String>{};
      for (final fieldName in needed) {
        final schemaField = table.field(fieldName);
        final storedField = binding.fieldNames[fieldName];
        if (schemaField == null || storedField == null ||
            !RegExp(r'^[a-z][A-Za-z0-9_]{0,79}$').hasMatch(storedField)) {
          throw const ContractError('INVALID_AGGREGATE', 'Aggregate field binding is missing or invalid.');
        }
        storedFields.add(storedField);
      }
      tableByName[tableName] = table;
      neededByTable[tableName] = needed;
      storedByTable[tableName] = storedFields;
    }

    // Run the core's typed plan validation over empty tables first. This
    // rejects invented fields, incompatible measure types and undeclared or
    // disconnected joins before the metadata reaches the record query port.
    _executor.execute(
      schema: schema,
      plan: plan,
      data: [
        for (final tableName in usedTables)
          AggregateTableData(tableName: tableName, rows: const []),
      ],
      access: AggregateAccessScope(
        allowedRowIds: {for (final name in usedTables) name: <String>{}},
        readableFields: neededByTable,
      ),
      limits: AggregateExecutionLimits(maxRows: maxRows, maxGroups: maxGroups),
    );

    final data = <AggregateTableData>[];
    final allowedRowIds = <String, Set<String>>{};
    final readableFields = <String, Set<String>>{};
    // Authorize every participating table and every referenced field before
    // reading any source rows. A denial on a joined table must not leave a
    // partially acquired dataset to downstream code.
    for (final tableName in usedTables) {
      final binding = byTable[tableName]!;
      await _fieldAuthorization.requireReadableFields(
        moduleId: binding.moduleId,
        docTypeName: binding.docTypeName,
        scope: binding.scope,
        fieldNames: storedByTable[tableName]!,
      );
    }
    for (final tableName in usedTables) {
      final table = tableByName[tableName]!;
      final binding = byTable[tableName]!;
      final needed = neededByTable[tableName]!;
      final storedFields = storedByTable[tableName]!;
      final page = await _records.queryRecords(
        moduleId: binding.moduleId,
        docTypeName: binding.docTypeName,
        scope: binding.scope,
        limit: maxRows + 1,
        readableFields: storedFields,
      );
      if (page.records.length > maxRows) {
        throw const ContractError('AGGREGATE_LIMIT', 'Authorized rows exceed the requested aggregate bound.');
      }
      final rows = <AggregateInputRow>[];
      for (final record in page.records) {
        final values = <String, Object?>{};
        for (final fieldName in needed) {
          final storedField = binding.fieldNames[fieldName]!;
          if (record.readableFields != null &&
              !record.readableFields!.contains(storedField)) {
            throw const ContractError('PERMISSION_DENIED', 'Aggregate field is not readable.');
          }
          final raw = record.values[storedField];
          final field = table.field(fieldName)!;
          values[fieldName] = field.type == AggregateFieldType.money && raw != null
              ? MoneyAmount.fromJson(raw)
              : raw;
        }
        rows.add(AggregateInputRow(id: record.recordId, values: values));
      }
      data.add(AggregateTableData(tableName: tableName, rows: rows));
      allowedRowIds[tableName] = rows.map((row) => row.id).toSet();
      readableFields[tableName] = needed;
    }
    return _executor.execute(
      schema: schema,
      plan: plan,
      data: data,
      access: AggregateAccessScope(
        allowedRowIds: allowedRowIds,
        readableFields: readableFields,
      ),
      limits: AggregateExecutionLimits(maxRows: maxRows, maxGroups: maxGroups),
    );
  }

  /// Reads a bounded detail projection declared by trusted report metadata.
  /// The store applies row access before returning records; this service
  /// authorizes every projected/filter/sort field and emits no undeclared data.
  Future<LocalAggregateDetailResult> executeDetails({
    required String moduleId,
    required String docTypeName,
    required RecordScope scope,
    required String sourceTable,
    required Iterable<String> detailFields,
    Iterable<String> filterFields = const [],
    LocalRecordCondition? condition,
    String? sortField,
    bool ascending = true,
    int maxRows = maxLocalAggregateRows,
  }) async {
    _validateLocalLimits(maxRows, 1);
    final details = List<String>.of(detailFields);
    final filters = List<String>.of(filterFields);
    if (details.isEmpty || details.length > ReportDefinition.maxDetailFields ||
        details.toSet().length != details.length ||
        filters.length > ReportDefinition.maxFilters ||
        filters.toSet().length != filters.length ||
        (sortField != null && !details.contains(sortField))) {
      throw const ContractError('INVALID_REPORT', 'Detail report projection is invalid.');
    }
    final filterReferences = condition?.referencedFields ?? const <String>{};
    if (!filters.toSet().containsAll(filterReferences)) {
      throw const ContractError('INVALID_REPORT', 'Detail filters are not declared by the report.');
    }

    // A count-only typed plan resolves the same trusted source schema without
    // introducing a second query language for detail rows.
    final resolved = await _metadata.resolve(
      moduleId: moduleId,
      docTypeName: docTypeName,
      scope: scope,
      plan: AggregateQueryPlan(
        sourceTable: sourceTable,
        measures: const [AggregateMeasure(id: 'detail_rows', operation: AggregateOperation.count)],
      ),
    );
    final bindings = resolved.sources.where((item) => item.tableName == sourceTable).toList();
    if (bindings.length != 1 || bindings.single.moduleId != moduleId ||
        bindings.single.docTypeName != docTypeName ||
        !_sameScope(bindings.single.scope, scope)) {
      throw const ContractError('INVALID_REPORT', 'Detail source is not bound to the requested DocType and scope.');
    }
    final binding = bindings.single;
    final table = resolved.schema.table(sourceTable);
    if (table == null) {
      throw const ContractError('INVALID_REPORT', 'Detail source table is not declared.');
    }
    final needed = <String>{...details, ...filters, if (sortField != null) sortField};
    final stored = <String>{};
    for (final fieldName in needed) {
      final field = table.field(fieldName);
      final storedField = binding.fieldNames[fieldName];
      if (field == null || storedField == null ||
          !RegExp(r'^[a-z][A-Za-z0-9_]{0,79}$').hasMatch(storedField)) {
        throw const ContractError('INVALID_REPORT', 'Detail field is not a declared scalar field.');
      }
      stored.add(storedField);
    }
    await _fieldAuthorization.requireReadableFields(
      moduleId: moduleId,
      docTypeName: docTypeName,
      scope: scope,
      fieldNames: stored,
    );
    final records = await _records.queryRecords(
      moduleId: moduleId,
      docTypeName: docTypeName,
      scope: scope,
      limit: maxRows + 1,
      readableFields: stored,
      condition: condition,
      sortTerms: sortField == null
          ? const []
          : [LocalRecordSortTerm(fieldName: binding.fieldNames[sortField]!, ascending: ascending)],
    );
    if (records.records.length > maxRows) {
      throw const ContractError('AGGREGATE_LIMIT', 'Authorized detail rows exceed the requested bound.');
    }
    final result = <LocalAggregateDetailRow>[];
    for (final record in records.records) {
      final values = <String, Object?>{};
      for (final fieldName in details) {
        final storedField = binding.fieldNames[fieldName]!;
        if (record.readableFields != null && !record.readableFields!.contains(storedField)) {
          throw const ContractError('PERMISSION_DENIED', 'Detail field is not readable.');
        }
        final raw = record.values[storedField];
        values[fieldName] = table.field(fieldName)!.type == AggregateFieldType.money && raw != null
            ? MoneyAmount.fromJson(raw)
            : raw;
      }
      result.add(LocalAggregateDetailRow(recordId: record.recordId, values: values));
    }
    return LocalAggregateDetailResult(result);
  }

  static void _validateLocalLimits(int maxRows, int maxGroups) {
    if (maxRows < 1 || maxRows > maxLocalAggregateRows) {
      throw const ContractError(
        'AGGREGATE_LIMIT',
        'Local aggregate row bound must be between 1 and 999.',
      );
    }
    if (maxGroups < 1 || maxGroups > maxAggregateOutputGroups) {
      throw const ContractError(
        'AGGREGATE_LIMIT',
        'Aggregate group bound exceeds the supported maximum.',
      );
    }
  }

  static bool _sameScope(RecordScope left, RecordScope right) =>
      left.organizationId == right.organizationId &&
      left.companyId == right.companyId &&
      left.branchId == right.branchId;

  static Set<String> _fieldsUsedByPlan(
    AggregateSchema schema,
    AggregateQueryPlan plan,
    String table,
  ) {
    final fields = <String>{};
    for (final joinId in plan.joinPath) {
      final join = schema.join(joinId)!;
      if (join.fromTable == table) fields.add(join.fromField);
      if (join.toTable == table && join.toField != aggregateRecordIdJoinKey) {
        fields.add(join.toField);
      }
    }
    for (final filter in plan.filters.where((item) => item.field.table == table)) {
      fields.add(filter.field.field);
    }
    for (final key in plan.groupBy.where((item) => item.field.table == table)) {
      fields.add(key.field.field);
    }
    for (final measure in plan.measures.where((item) => item.field?.table == table)) {
      fields.add(measure.field!.field);
    }
    return fields;
  }
}
