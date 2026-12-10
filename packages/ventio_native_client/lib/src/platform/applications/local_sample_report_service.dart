import 'package:ventio_core/ventio_core.dart';

import '../../application_runtime/stage094_analytics_runtime.dart';
import '../../application_manager/local_extension_store.dart';
import '../../records/local_record_condition.dart';

class LocalSampleReportRow {
  LocalSampleReportRow({
    required this.recordId,
    required Map<String, Object?> values,
  }) : values = Map.unmodifiable(values);

  final String recordId;
  final Map<String, Object?> values;
}

/// One grouped row returned by the internal local sample-report boundary.
class LocalSampleReportGroup {
  const LocalSampleReportGroup({required this.key, required this.aggregates});

  final Object? key;
  final Map<String, Object?> aggregates;
}

/// A bounded, in-memory result for one installed local package version.
class LocalSampleReportResult {
  LocalSampleReportResult({
    required this.moduleId,
    required this.packageVersion,
    required this.reportId,
    required this.rowCount,
    this.groups = const [],
    this.rows = const [],
    this.analyticsResult,
    Map<String, Object?> appliedFilters = const {},
  }) : appliedFilters = Map.unmodifiable(appliedFilters);

  final String moduleId;
  final String packageVersion;
  final String reportId;
  final int rowCount;
  final List<LocalSampleReportGroup> groups;
  final List<LocalSampleReportRow> rows;
  final Stage094AnalyticsResult? analyticsResult;
  final Map<String, Object?> appliedFilters;
}

/// Executes only package-declared bounded reports over already authorized
/// local record projections. This intentionally has no export or Host route.
class LocalSampleReportService {
  const LocalSampleReportService(this._store);

  static const int _maximumRows = 1000;
  final LocalExtensionStore _store;

  Future<LocalSampleReportResult> run({
    required String moduleId,
    required String reportId,
    required RecordScope scope,
    Map<String, Object?> filters = const {},
  }) async {
    // Snapshot scalar inputs before any asynchronous authorization or storage
    // calls so the result context cannot diverge from the executed query.
    final suppliedValues = Map<String, Object?>.unmodifiable(filters);
    final session = _store.authenticatedLocalSession;
    void requireCurrentSession() {
      if (!identical(session, _store.authenticatedLocalSession)) {
        throw _denied();
      }
    }

    // Gate both frozen read operations before looking up the extension or
    // report ID so an extensions-only caller cannot probe saved report IDs.
    // The record repository still rechecks records.read on every query below.
    await _store.requireLocalPermission('platform.extensions.read');
    await _store.requireLocalPermission('platform.records.read');
    scope.validate();

    requireCurrentSession();
    // These store boundaries also re-resolve the current session; no caller
    // subject or permission result is accepted or retained by this service.
    final extension = await _store.getExtension(moduleId);
    if (extension == null ||
        !extension.isInstalled ||
        extension.state != ExtensionState.active) {
      throw _denied();
    }
    final ExtensionBundle bundle;
    try {
      bundle = await _store.readInstalledBundle(moduleId);
    } on ExtensionStoreException catch (error) {
      if (error.code == 'LOCAL_PACKAGE_INTEGRITY_FAILED') throw _denied();
      rethrow;
    }
    if (bundle.moduleId != moduleId || bundle.version != extension.version) {
      throw _denied();
    }
    final matches = bundle.reports.where((report) => report.id == reportId);
    if (matches.length != 1) throw _denied();
    final report = matches.single;
    final definition = bundle.docTypes.where(
      (type) => type.name == report.docType,
    );
    if (definition.length != 1) throw _denied();
    final sourceDocType = definition.single;
    final Map<String, Object?> appliedFilters;
    try {
      appliedFilters = report.resolveParameterFilters(
        suppliedValues: suppliedValues,
        sourceDocType: sourceDocType,
      );
      await _requireCompatibleRelationshipDependencies(report);
    } on ContractError {
      throw _denied();
    } on ExtensionStoreException {
      throw _denied();
    }
    final fields = {
      for (final field in sourceDocType.fields) field.name: field,
    };
    final declaredFilters = report.filterFields.toSet();
    if (!declaredFilters.containsAll(appliedFilters.keys) ||
        appliedFilters.keys.any((field) => fields[field]!.type == 'currency') ||
        appliedFilters.values.any(_isUnsupportedFilterValue)) {
      throw _denied();
    }

    final projectedFieldNames = <String>{
      ...report.filterFields,
      ...report.detailFields,
      ?report.groupBy,
      for (final aggregate in report.aggregates) ?aggregate.field,
    };
    if (projectedFieldNames.any((field) => !fields.containsKey(field)) ||
        projectedFieldNames.any((field) => fields[field]!.type == 'table')) {
      throw _denied();
    }
    if (report.reportType == 'detail') {
      final LocalRecordCondition? condition;
      try {
        condition = _filterCondition(appliedFilters);
      } on ContractError {
        throw _denied();
      }
      requireCurrentSession();
      try {
        final result = await _store.aggregates.executeReportDetails(
          moduleId: moduleId,
          docTypeName: report.docType,
          scope: scope,
          report: report,
          expectedPackageVersion: bundle.version,
          condition: condition,
          maxRows: _maximumRows - 1,
        );
        final rows = <LocalSampleReportRow>[];
        for (final row in result.rows) {
          final values = report.calculatedColumns.isEmpty
              ? row.values
              : report.evaluateCalculatedColumns(
                  declaredOutputs: row.values,
                  sourceDocType: sourceDocType,
                  // executeReportDetails authorizes the complete declared
                  // projection before reading rows and checks each row mask.
                  readableFields: report.detailFields.toSet(),
                );
          rows.add(
            LocalSampleReportRow(recordId: row.recordId, values: values),
          );
        }
        requireCurrentSession();
        return LocalSampleReportResult(
          moduleId: moduleId,
          packageVersion: bundle.version,
          reportId: report.id,
          rowCount: result.rows.length,
          appliedFilters: appliedFilters,
          rows: List.unmodifiable(rows),
        );
      } on ContractError {
        throw _denied();
      }
    }

    final AggregateQueryPlan reportPlan;
    try {
      reportPlan = report.buildAggregatePlan(
        suppliedValues: suppliedValues,
        sourceDocType: sourceDocType,
      );
    } on ContractError {
      throw _denied();
    }
    // The S083 execute API currently owns schema resolution and does not
    // expose its resolved AggregateSchema. Keep its joinPath intact and let
    // that trusted executor fail closed for an unresolved path; do not create
    // a report-local join/schema resolver here. The Core relationship-binding
    // validator can be wired once Wave03 supplies a schema handoff.
    final groupKeyId = report.groupBy == null || reportPlan.groupBy.isEmpty
        ? null
        : reportPlan.groupBy.first.id;
    var rowCountId = 'ventio_row_count';
    final usedIds = <String>{
      ...reportPlan.measures.map((measure) => measure.id),
      ...reportPlan.groupBy.map((group) => group.id),
    };
    while (usedIds.contains(rowCountId)) {
      rowCountId = '${rowCountId}_';
    }
    final plan = AggregateQueryPlan(
      sourceTable: reportPlan.sourceTable,
      joinPath: reportPlan.joinPath,
      filters: reportPlan.filters,
      groupBy: reportPlan.groupBy,
      analyticsGroupKeyIdsByField: reportPlan.analyticsGroupKeyIdsByField,
      analyticsMeasureShapesById: reportPlan.analyticsMeasureShapesById,
      canonicalDateTimeFields: reportPlan.canonicalDateTimeFields,
      measures: [
        ...reportPlan.measures,
        AggregateMeasure(id: rowCountId, operation: AggregateOperation.count),
      ],
    );
    final AggregateQueryResult result;
    requireCurrentSession();
    try {
      result = await _store.aggregates.execute(
        moduleId: moduleId,
        docTypeName: report.docType,
        scope: scope,
        plan: plan,
        report: report,
        expectedPackageVersion: bundle.version,
        maxRows: _maximumRows - 1,
      );
    } on ContractError {
      throw _denied();
    }
    final Stage094AnalyticsResult? analyticsResult;
    final analytics = report.analytics?.canonicalizedPeriods({
      for (final field in sourceDocType.fields) field.name: field.type,
    });
    if (analytics == null) {
      analyticsResult = null;
    } else {
      final analyticsFields = <String>{
        if (analytics.rowField != null) analytics.rowField!,
        if (analytics.columnField != null) analytics.columnField!,
      };
      // Forward the exact authorized plan and its installed-metadata shape;
      // the runner never regenerates IDs or trusts a caller-selected scale.
      try {
        analyticsResult = const Stage094ReportAnalyticsRunner().execute(
          definition: analytics,
          aggregateResult: result,
          trustedPlan: plan,
          // The authorized aggregate query above includes every dimension as
          // a group key. Its successful return proves current row/field access.
          authorizedDimensionFields: analyticsFields,
          authorizedPeriodLabelFields: {
            for (final field in sourceDocType.fields)
              if (const {'text', 'date', 'datetime'}.contains(field.type))
                field.name,
          },
          authorizedPeriodFieldTypes: {
            for (final field in sourceDocType.fields)
              if (const {'text', 'date', 'datetime'}.contains(field.type))
                field.name: field.type,
          },
          declaredAggregateIds: report.aggregates
              .map((aggregate) => aggregate.id)
              .toSet(),
          moduleId: moduleId,
          packageVersion: bundle.version,
          reportId: report.id,
          appliedFilters: appliedFilters,
        );
      } on ContractError {
        throw _denied();
      } on FormatException {
        throw _denied();
      }
    }
    final rawGroups = result.groups.toList();
    final sortBy = report.sortBy;
    if (sortBy != null) {
      rawGroups.sort((left, right) {
        final leftValue = sortBy == report.groupBy
            ? left[groupKeyId]
            : left[sortBy];
        final rightValue = sortBy == report.groupBy
            ? right[groupKeyId]
            : right[sortBy];
        final comparison = _compareReportValues(leftValue, rightValue);
        return report.descending ? -comparison : comparison;
      });
    }
    final groups = <LocalSampleReportGroup>[];
    var rowCount = 0;
    for (final group in rawGroups) {
      rowCount += group[rowCountId] as int;
      final aggregates = <String, Object?>{
        for (final aggregate in report.aggregates)
          aggregate.id: _reportValue(group[aggregate.id]),
      };
      if (report.calculatedColumns.isNotEmpty) {
        try {
          final declaredOutputs = <String, Object?>{
            if (report.groupBy != null) report.groupBy!: group[groupKeyId],
            ...aggregates,
          };
          final evaluated = report.evaluateCalculatedColumns(
            declaredOutputs: declaredOutputs,
            sourceDocType: sourceDocType,
            // The existing S083 executor authorizes every filter, group and
            // measure source field before returning a result.
            readableFields: {
              if (report.groupBy != null) report.groupBy!,
              for (final aggregate in report.aggregates)
                if (aggregate.field != null) aggregate.field!,
            },
          );
          for (final column in report.calculatedColumns) {
            aggregates[column.id] = evaluated[column.id];
          }
        } on ContractError {
          throw _denied();
        }
      }
      groups.add(
        LocalSampleReportGroup(
          key: groupKeyId == null ? null : group[groupKeyId],
          aggregates: aggregates,
        ),
      );
    }
    requireCurrentSession();
    return LocalSampleReportResult(
      moduleId: moduleId,
      packageVersion: bundle.version,
      reportId: report.id,
      rowCount: rowCount,
      groups: List.unmodifiable(groups),
      appliedFilters: appliedFilters,
      analyticsResult: analyticsResult,
    );
  }

  Future<void> _requireCompatibleRelationshipDependencies(
    ReportDefinition report,
  ) async {
    if (report.relationshipJoins.isEmpty) return;
    final dependencyIds = <String>{
      for (final join in report.relationshipJoins)
        if (join.fromModuleId != report.moduleId) join.fromModuleId,
      for (final join in report.relationshipJoins)
        if (join.toModuleId != report.moduleId) join.toModuleId,
    };
    for (final dependencyId in dependencyIds) {
      final requiredVersion = report.dependencyVersions[dependencyId];
      if (requiredVersion == null) throw _denied();
      final extension = await _store.getExtension(dependencyId);
      if (extension == null ||
          !extension.isInstalled ||
          extension.state != ExtensionState.active) {
        throw _denied();
      }
      final dependencyBundle = await _store.readInstalledBundle(dependencyId);
      if (dependencyBundle.moduleId != dependencyId ||
          dependencyBundle.version != extension.version ||
          compareSemver(dependencyBundle.version, requiredVersion) < 0) {
        throw _denied();
      }
    }
  }

  static bool _isUnsupportedFilterValue(Object? value) =>
      value != null && value is! String && value is! num && value is! bool;

  static LocalRecordCondition? _filterCondition(Map<String, Object?> filters) {
    if (filters.isEmpty) return null;
    final conditions = [
      for (final entry in filters.entries)
        if (entry.value == null)
          {'op': 'isNull', 'field': entry.key}
        else
          {'op': 'eq', 'field': entry.key, 'value': entry.value},
    ];
    return LocalRecordCondition.parse(
      conditions.length == 1
          ? conditions.single
          : {'op': 'and', 'children': conditions},
    );
  }

  static Object? _reportValue(Object? value) {
    if (value is BigInt &&
        value >= BigInt.from(-9007199254740991) &&
        value <= BigInt.from(9007199254740991)) {
      return value.toInt();
    }
    if (value is AggregateDecimal) {
      final negative = value.coefficient.isNegative;
      var digits = value.coefficient.abs().toString();
      if (value.scale == 0) return value.coefficient.toString();
      digits = digits.padLeft(value.scale + 1, '0');
      final split = digits.length - value.scale;
      final fraction = digits.substring(split).replaceFirst(RegExp(r'0+$'), '');
      final whole = digits.substring(0, split);
      return '${negative ? '-' : ''}$whole${fraction.isEmpty ? '' : '.$fraction'}';
    }
    return value;
  }

  static int _compareReportValues(Object? left, Object? right) {
    if (left == null) return right == null ? 0 : -1;
    if (right == null) return 1;
    if (left is BigInt && right is BigInt) return left.compareTo(right);
    if (left is AggregateDecimal && right is AggregateDecimal) {
      final scale = left.scale > right.scale ? left.scale : right.scale;
      final leftValue =
          left.coefficient * BigInt.from(10).pow(scale - left.scale);
      final rightValue =
          right.coefficient * BigInt.from(10).pow(scale - right.scale);
      return leftValue.compareTo(rightValue);
    }
    if (left is MoneyAmount && right is MoneyAmount) {
      final code = left.currencyCode.compareTo(right.currencyCode);
      if (code != 0) return code;
      final scale = left.decimalScale.compareTo(right.decimalScale);
      if (scale != 0) return scale;
      return left.minorUnits.compareTo(right.minorUnits);
    }
    if (left is num && right is num) return left.compareTo(right);
    return left.toString().compareTo(right.toString());
  }

  static ExtensionStoreException _denied() => const ExtensionStoreException(
    'LOCAL_REPORT_UNAVAILABLE',
    'The local report is unavailable for the current workspace policy.',
  );
}
