import 'package:ventio_core/ventio_core.dart';

import '../local_data/local_store_contracts.dart';
import 'local_record_condition.dart';
import 'local_record_models.dart';

const int maxLocalAggregateRows = 999;

class LocalAggregateDetailRow {
  LocalAggregateDetailRow({
    required this.recordId,
    required Map<String, Object?> values,
  }) : values = Map.unmodifiable(values);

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
    Map<String, String> tablesByModuleAndDocType = const <String, String>{},
    Map<String, String> installedModuleVersions = const <String, String>{},
  }) : sources = List.unmodifiable(sources),
       tablesByModuleAndDocType = Map.unmodifiable(tablesByModuleAndDocType),
       installedModuleVersions = Map.unmodifiable(installedModuleVersions);

  final AggregateSchema schema;
  final List<LocalAggregateSourceBinding> sources;
  final Map<String, String> tablesByModuleAndDocType;
  final Map<String, String> installedModuleVersions;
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

abstract interface class LocalReportAggregateMetadataPort {
  Future<LocalResolvedAggregateMetadata> resolveReport({
    required String moduleId,
    required String docTypeName,
    required RecordScope scope,
    required AggregateQueryPlan plan,
    required ReportDefinition report,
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

/// Store-owned transaction boundary. The callback receives a service whose
/// metadata, permissions and record reads all use the same SQLite snapshot.
abstract interface class LocalAggregateReadSnapshotPort {
  Future<T> read<T>(
    Future<T> Function(LocalDataAggregationService service) action,
  );
}

/// Performs aggregation only over rows fetched through the existing
/// permission checked record query port. SQL and caller supplied expressions
/// are never evaluated.
class LocalDataAggregationService {
  const LocalDataAggregationService({
    required this._records,
    required this._fieldAuthorization,
    required this._metadata,
    this._executor = const AggregateQueryExecutor(),
    this._readSnapshot,
  });

  final LocalRecordOperationsPort _records;
  final LocalAggregateFieldAuthorizationPort _fieldAuthorization;
  final LocalAggregateMetadataPort _metadata;
  final AggregateQueryExecutor _executor;
  final LocalAggregateReadSnapshotPort? _readSnapshot;

  /// Resolves schema and physical field mappings from trusted metadata before
  /// validating authorization or querying any record rows.
  Future<AggregateQueryResult> execute({
    required String moduleId,
    required String docTypeName,
    required RecordScope scope,
    required AggregateQueryPlan plan,
    ReportDefinition? report,
    String? expectedPackageVersion,
    int maxRows = maxLocalAggregateRows,
    int maxGroups = maxAggregateOutputGroups,
  }) async {
    final snapshot = _readSnapshot;
    if (snapshot != null) {
      return snapshot.read(
        (service) => service.execute(
          moduleId: moduleId,
          docTypeName: docTypeName,
          scope: scope,
          plan: plan,
          report: report,
          expectedPackageVersion: expectedPackageVersion,
          maxRows: maxRows,
          maxGroups: maxGroups,
        ),
      );
    }
    _validateLocalLimits(maxRows, maxGroups);
    final LocalResolvedAggregateMetadata resolved;
    if (report == null) {
      resolved = await _metadata.resolve(
        moduleId: moduleId,
        docTypeName: docTypeName,
        scope: scope,
        plan: plan,
      );
    } else {
      final metadata = _metadata;
      if (metadata is! LocalReportAggregateMetadataPort) {
        throw const ContractError(
          'INVALID_AGGREGATE',
          'Report relationships require trusted report metadata.',
        );
      }
      resolved = await (metadata as LocalReportAggregateMetadataPort)
          .resolveReport(
            moduleId: moduleId,
            docTypeName: docTypeName,
            scope: scope,
            plan: plan,
            report: report,
          );
      report.validateRelationshipSchema(
        schema: resolved.schema,
        plan: plan,
        tablesByModuleAndDocType: resolved.tablesByModuleAndDocType,
        installedDependencyVersions: resolved.installedModuleVersions,
      );
    }
    final schema = resolved.schema;
    final sourceList = resolved.sources;
    _requirePackageVersion(resolved, moduleId, expectedPackageVersion);
    final byTable = {for (final source in sourceList) source.tableName: source};
    if (byTable.length != sourceList.length) {
      throw const ContractError(
        'INVALID_AGGREGATE',
        'Aggregate source bindings are duplicated.',
      );
    }
    final usedTables = <String>{plan.sourceTable};
    for (final id in plan.joinPath) {
      final join = schema.join(id);
      if (join == null) {
        throw const ContractError(
          'INVALID_AGGREGATE',
          'Aggregate join path is not declared.',
        );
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
        throw const ContractError(
          'INVALID_AGGREGATE',
          'Aggregate source binding is missing.',
        );
      }
      final needed = _fieldsUsedByPlan(schema, plan, tableName);
      final storedFields = <String>{};
      for (final fieldName in needed) {
        final schemaField = table.field(fieldName);
        final storedField = binding.fieldNames[fieldName];
        if (schemaField == null ||
            storedField == null ||
            !RegExp(r'^[a-z][A-Za-z0-9_]{0,79}$').hasMatch(storedField)) {
          throw const ContractError(
            'INVALID_AGGREGATE',
            'Aggregate field binding is missing or invalid.',
          );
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
      final LocalRecordQueryResult page;
      try {
        page = await _records.queryRecords(
          moduleId: binding.moduleId,
          docTypeName: binding.docTypeName,
          scope: binding.scope,
          limit: maxRows + 1,
          readableFields: storedFields,
        );
      } on ArgumentError catch (error) {
        if (!_isRawCandidateLimit(error)) rethrow;
        throw const ContractError(
          'AGGREGATE_LIMIT',
          'Authorized rows exceed the supported processing limit.',
        );
      }
      if (page.records.length > maxRows) {
        throw const ContractError(
          'AGGREGATE_LIMIT',
          'Authorized rows exceed the requested aggregate bound.',
        );
      }
      final rows = <AggregateInputRow>[];
      for (final record in page.records) {
        final values = <String, Object?>{};
        for (final fieldName in needed) {
          final storedField = binding.fieldNames[fieldName]!;
          if (record.readableFields != null &&
              !record.readableFields!.contains(storedField)) {
            throw const ContractError(
              'PERMISSION_DENIED',
              'Aggregate field is not readable.',
            );
          }
          final raw = record.values[storedField];
          final field = table.field(fieldName)!;
          values[fieldName] =
              field.type == AggregateFieldType.money && raw != null
              ? MoneyAmount.fromJson(raw)
              : raw;
        }
        rows.add(AggregateInputRow(id: record.recordId, values: values));
      }
      data.add(AggregateTableData(tableName: tableName, rows: rows));
      allowedRowIds[tableName] = rows.map((row) => row.id).toSet();
      readableFields[tableName] = needed;
    }
    if (report != null) {
      // Production composition pins all endpoint reads to one transaction.
      // Compatibility fixtures without that boundary retain the defensive
      // re-read. Re-read every endpoint under the
      // current actor and policy after the last endpoint has been fetched.
      // Reject if revocation, scope visibility, or any selected value changed
      // while the cross-module join inputs were being assembled.
      for (final tableName in usedTables) {
        final binding = byTable[tableName]!;
        final prior = data.singleWhere((table) => table.tableName == tableName);
        final current = await _records.queryRecords(
          moduleId: binding.moduleId,
          docTypeName: binding.docTypeName,
          scope: binding.scope,
          limit: maxRows + 1,
          readableFields: storedByTable[tableName]!,
        );
        if (current.records.length > maxRows ||
            current.records.length != prior.rows.length) {
          throw const ContractError(
            'PERMISSION_DENIED',
            'A report endpoint changed during authorized execution.',
          );
        }
        final byId = {for (final row in current.records) row.recordId: row};
        if (byId.length != prior.rows.length) {
          throw const ContractError(
            'PERMISSION_DENIED',
            'A report endpoint changed during authorized execution.',
          );
        }
        final bindingFields = binding.fieldNames;
        for (final priorRow in prior.rows) {
          final currentRow = byId[priorRow.id];
          if (currentRow == null ||
              (currentRow.readableFields != null &&
                  !currentRow.readableFields!.containsAll(
                    storedByTable[tableName]!,
                  ))) {
            throw const ContractError(
              'PERMISSION_DENIED',
              'A report endpoint changed during authorized execution.',
            );
          }
          for (final field in neededByTable[tableName]!) {
            final stored = bindingFields[field]!;
            final priorValue = priorRow.values[field];
            final comparablePrior = priorValue is MoneyAmount
                ? priorValue.toJson()
                : priorValue;
            if (canonicalJson(currentRow.values[stored]) !=
                canonicalJson(comparablePrior)) {
              throw const ContractError(
                'PERMISSION_DENIED',
                'A report endpoint changed during authorized execution.',
              );
            }
          }
        }
      }
    }
    if (report != null) {
      final metadata = _metadata as LocalReportAggregateMetadataPort;
      final current = await metadata.resolveReport(
        moduleId: moduleId,
        docTypeName: docTypeName,
        scope: scope,
        plan: plan,
        report: report,
      );
      if (!_sameStringMap(
        resolved.installedModuleVersions,
        current.installedModuleVersions,
      )) {
        throw const ContractError(
          'INVALID_AGGREGATE',
          'A report dependency changed while authorized rows were read.',
        );
      }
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

  static void _requirePackageVersion(
    LocalResolvedAggregateMetadata resolved,
    String moduleId,
    String? expected,
  ) {
    if (expected != null &&
        resolved.installedModuleVersions[moduleId] != expected) {
      throw const ContractError(
        'INVALID_REPORT',
        'The active report package changed.',
      );
    }
  }

  static bool _sameStringMap(
    Map<String, String> left,
    Map<String, String> right,
  ) =>
      left.length == right.length &&
      left.entries.every((entry) => right[entry.key] == entry.value);

  /// Reads the detail projection declared by a ReportDefinition resolved from
  /// the current active installed bundle. The store applies row access before
  /// returning records, while this method enforces the saved report's field
  /// allowlists and authorizes every projected/filter/sort field.
  Future<LocalAggregateDetailResult> executeReportDetails({
    required String moduleId,
    required String docTypeName,
    required RecordScope scope,
    required ReportDefinition report,
    String? expectedPackageVersion,
    LocalRecordCondition? condition,
    int maxRows = maxLocalAggregateRows,
  }) async {
    final snapshot = _readSnapshot;
    if (snapshot != null) {
      return snapshot.read(
        (service) => service.executeReportDetails(
          moduleId: moduleId,
          docTypeName: docTypeName,
          scope: scope,
          report: report,
          expectedPackageVersion: expectedPackageVersion,
          condition: condition,
          maxRows: maxRows,
        ),
      );
    }
    _validateLocalLimits(maxRows, 1);
    final details = report.detailFields;
    final filters = report.filterFields;
    final sortField = report.sortBy;
    if (report.reportType != 'detail' ||
        report.relationshipJoinPath.isNotEmpty ||
        report.relationshipJoins.isNotEmpty ||
        report.docType != docTypeName ||
        report.groupBy != null ||
        report.aggregates.isNotEmpty ||
        details.isEmpty ||
        details.length > ReportDefinition.maxDetailFields ||
        details.toSet().length != details.length ||
        filters.length > ReportDefinition.maxFilters ||
        filters.toSet().length != filters.length ||
        (sortField != null && !details.contains(sortField))) {
      throw const ContractError(
        'INVALID_REPORT',
        'Detail report projection is invalid.',
      );
    }
    final filterReferences = condition?.referencedFields ?? const <String>{};
    if (!filters.toSet().containsAll(filterReferences) ||
        filterReferences.any((field) => field.isEmpty)) {
      throw const ContractError(
        'INVALID_REPORT',
        'Detail filters are not declared by the report.',
      );
    }

    // A count-only typed plan resolves the same trusted source schema without
    // introducing a second query language for detail rows.
    final sourceTable = report.docType.toLowerCase();
    final plan = AggregateQueryPlan(
      sourceTable: sourceTable,
      measures: const [
        AggregateMeasure(
          id: 'detail_rows',
          operation: AggregateOperation.count,
        ),
      ],
    );
    final metadata = _metadata;
    final resolved = metadata is LocalReportAggregateMetadataPort
        ? await (metadata as LocalReportAggregateMetadataPort).resolveReport(
            moduleId: moduleId,
            docTypeName: docTypeName,
            scope: scope,
            plan: plan,
            report: report,
          )
        : await metadata.resolve(
            moduleId: moduleId,
            docTypeName: docTypeName,
            scope: scope,
            plan: plan,
          );
    _requirePackageVersion(resolved, moduleId, expectedPackageVersion);
    final bindings = resolved.sources
        .where((item) => item.tableName == sourceTable)
        .toList();
    if (bindings.length != 1 ||
        bindings.single.moduleId != moduleId ||
        bindings.single.docTypeName != docTypeName ||
        !_sameScope(bindings.single.scope, scope)) {
      throw const ContractError(
        'INVALID_REPORT',
        'Detail source is not bound to the requested DocType and scope.',
      );
    }
    final binding = bindings.single;
    final table = resolved.schema.table(sourceTable);
    if (table == null) {
      throw const ContractError(
        'INVALID_REPORT',
        'Detail source table is not declared.',
      );
    }
    final aggregateFieldByStoredName = <String, String>{};
    for (final entry in binding.fieldNames.entries) {
      if (aggregateFieldByStoredName.containsKey(entry.value)) {
        throw const ContractError(
          'INVALID_REPORT',
          'Detail field mappings are ambiguous.',
        );
      }
      aggregateFieldByStoredName[entry.value] = entry.key;
    }
    final needed = <String>{...details, ...filters, ?sortField};
    final stored = <String>{};
    final aggregateFieldByReportName = <String, AggregateFieldDefinition>{};
    for (final reportFieldName in needed) {
      final aggregateFieldName = aggregateFieldByStoredName[reportFieldName];
      final field = aggregateFieldName == null
          ? null
          : table.field(aggregateFieldName);
      if (field == null ||
          !RegExp(r'^[a-z][A-Za-z0-9_]{0,79}$').hasMatch(reportFieldName)) {
        throw const ContractError(
          'INVALID_REPORT',
          'Detail field is not a declared scalar field.',
        );
      }
      aggregateFieldByReportName[reportFieldName] = field;
      stored.add(reportFieldName);
    }
    await _fieldAuthorization.requireReadableFields(
      moduleId: moduleId,
      docTypeName: docTypeName,
      scope: scope,
      fieldNames: stored,
    );
    final LocalRecordQueryResult records;
    try {
      records = await _records.queryRecords(
        moduleId: moduleId,
        docTypeName: docTypeName,
        scope: scope,
        limit: maxRows + 1,
        readableFields: stored,
        // ReportDefinition and LocalRecordCondition use physical DocType names;
        // only the detail output map is keyed by those report-declared names.
        condition: condition,
        sortTerms: sortField == null
            ? const []
            : [
                LocalRecordSortTerm(
                  fieldName: sortField,
                  ascending: !report.descending,
                ),
              ],
      );
    } on ArgumentError catch (error) {
      if (!_isRawCandidateLimit(error)) rethrow;
      throw const ContractError(
        'AGGREGATE_LIMIT',
        'Authorized rows exceed the supported processing limit.',
      );
    }
    if (records.records.length > maxRows) {
      throw const ContractError(
        'AGGREGATE_LIMIT',
        'Authorized detail rows exceed the requested bound.',
      );
    }
    final result = <LocalAggregateDetailRow>[];
    for (final record in records.records) {
      final values = <String, Object?>{};
      for (final reportFieldName in details) {
        if (record.readableFields != null &&
            !record.readableFields!.contains(reportFieldName)) {
          throw const ContractError(
            'PERMISSION_DENIED',
            'Detail field is not readable.',
          );
        }
        final raw = record.values[reportFieldName];
        values[reportFieldName] = _readDetailValue(
          aggregateFieldByReportName[reportFieldName]!,
          raw,
        );
      }
      result.add(
        LocalAggregateDetailRow(recordId: record.recordId, values: values),
      );
    }
    return LocalAggregateDetailResult(result);
  }

  static Object? _readDetailValue(
    AggregateFieldDefinition field,
    Object? value,
  ) {
    if (value == null) return null;
    switch (field.type) {
      case AggregateFieldType.text:
        if (value is! String) break;
        return value;
      case AggregateFieldType.integer:
        if (value is! int && value is! BigInt) break;
        return value;
      case AggregateFieldType.decimal:
        if (value is! num || !value.isFinite) break;
        return value;
      case AggregateFieldType.boolean:
        if (value is! bool) break;
        return value;
      case AggregateFieldType.money:
        return MoneyAmount.fromJson(value);
    }
    throw const ContractError(
      'INVALID_REPORT',
      'Detail value does not match its declared field type.',
    );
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

  static bool _isRawCandidateLimit(ArgumentError error) =>
      error.message == 'The query exceeds the supported processing limit.';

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
    for (final filter in plan.filters.where(
      (item) => item.field.table == table,
    )) {
      fields.add(filter.field.field);
    }
    for (final key in plan.groupBy.where((item) => item.field.table == table)) {
      fields.add(key.field.field);
    }
    for (final measure in plan.measures.where(
      (item) => item.field?.table == table,
    )) {
      fields.add(measure.field!.field);
    }
    return fields;
  }
}
