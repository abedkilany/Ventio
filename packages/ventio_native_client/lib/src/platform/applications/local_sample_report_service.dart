import 'package:ventio_core/ventio_core.dart';

import '../../application_manager/local_extension_store.dart';
import '../../records/local_record_models.dart';

/// One grouped row returned by the internal local sample-report boundary.
class LocalSampleReportGroup {
  const LocalSampleReportGroup({required this.key, required this.aggregates});

  final Object? key;
  final Map<String, Object?> aggregates;
}

/// A bounded, in-memory result for one installed local package version.
class LocalSampleReportResult {
  const LocalSampleReportResult({
    required this.moduleId,
    required this.packageVersion,
    required this.reportId,
    required this.rowCount,
    required this.groups,
  });

  final String moduleId;
  final String packageVersion;
  final String reportId;
  final int rowCount;
  final List<LocalSampleReportGroup> groups;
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
    // Gate both frozen read operations before looking up the extension or
    // report ID so an extensions-only caller cannot probe saved report IDs.
    // The record repository still rechecks records.read on every query below.
    await _store.requireLocalPermission('platform.extensions.read');
    await _store.requireLocalPermission('platform.records.read');
    scope.validate();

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
    final fields = {
      for (final field in definition.single.fields) field.name: field,
    };
    final declaredFilters = report.filterFields.toSet();
    if (!declaredFilters.containsAll(filters.keys) ||
        filters.values.any(_isUnsupportedFilterValue)) {
      throw _denied();
    }

    final projectedFieldNames = <String>{
      ...report.filterFields,
      if (report.groupBy case final groupBy?) groupBy,
      for (final aggregate in report.aggregates)
        if (aggregate.field case final field?) field,
    };
    if (projectedFieldNames.any((field) => !fields.containsKey(field)) ||
        projectedFieldNames.any((field) => fields[field]!.type == 'table')) {
      throw _denied();
    }

    // listRecords is the trusted S041/S042/S043 boundary. Its projected values
    // are the only values consulted below. A sort-only preflight makes each
    // report input field fail closed under current field policy, even when the
    // current scope contains no visible records.
    for (final field in projectedFieldNames) {
      await _listRecords(
        moduleId: moduleId,
        docTypeName: report.docType,
        scope: scope,
        sortField: field,
        limit: 1,
        readableFields: {field},
      );
    }
    final records = await _listRecords(
      moduleId: moduleId,
      docTypeName: report.docType,
      scope: scope,
      limit: _maximumRows,
      readableFields: projectedFieldNames,
    );
    // The store API has a hard limit but no continuation token. Refuse to
    // return potentially truncated totals or aggregates at that boundary.
    if (records.length == _maximumRows) throw _denied();

    final selected = records.where((record) {
      for (final entry in filters.entries) {
        if (record.values[entry.key] != entry.value) return false;
      }
      return true;
    }).toList(growable: false);
    final grouped = <Object?, List<LocalExtensionRecord>>{};
    if (report.groupBy == null) {
      grouped[null] = selected;
    } else {
      for (final record in selected) {
        final key = record.values[report.groupBy];
        grouped.putIfAbsent(key, () => <LocalExtensionRecord>[]).add(record);
      }
    }

    final groups = <LocalSampleReportGroup>[];
    for (final entry in grouped.entries) {
      final aggregates = <String, Object?>{};
      for (final aggregate in report.aggregates) {
        if (aggregate.operation == 'count') {
          aggregates[aggregate.id] = entry.value.length;
          continue;
        }
        final field = aggregate.field;
        if (field == null) throw _denied();
        num total = 0;
        for (final record in entry.value) {
          final value = record.values[field];
          if (value == null) continue;
          if (value is! num) throw _denied();
          total += value;
        }
        aggregates[aggregate.id] = total;
      }
      groups.add(
        LocalSampleReportGroup(
          key: entry.key,
          aggregates: Map.unmodifiable(aggregates),
        ),
      );
    }

    final sortBy = report.sortBy;
    if (sortBy != null) {
      int compare(Object? left, Object? right) {
        if (left == null) return right == null ? 0 : -1;
        if (right == null) return 1;
        if (left is num && right is num) return left.compareTo(right);
        return left.toString().compareTo(right.toString());
      }

      groups.sort((left, right) {
        final leftValue = sortBy == report.groupBy
            ? left.key
            : left.aggregates[sortBy];
        final rightValue = sortBy == report.groupBy
            ? right.key
            : right.aggregates[sortBy];
        final result = compare(leftValue, rightValue);
        return report.descending ? -result : result;
      });
    }
    return LocalSampleReportResult(
      moduleId: moduleId,
      packageVersion: bundle.version,
      reportId: report.id,
      rowCount: selected.length,
      groups: List.unmodifiable(groups),
    );
  }

  static bool _isUnsupportedFilterValue(Object? value) =>
      value != null &&
      value is! String &&
      value is! num &&
      value is! bool;

  Future<List<LocalExtensionRecord>> _listRecords({
    required String moduleId,
    required String docTypeName,
    required RecordScope scope,
    String? sortField,
    required int limit,
    required Set<String> readableFields,
  }) async {
    try {
      return await _store.listRecords(
        moduleId: moduleId,
        docTypeName: docTypeName,
        scope: scope,
        sortField: sortField,
        limit: limit,
        readableFields: readableFields,
      );
    } on ArgumentError catch (error) {
      // The trusted query boundary can reject a scope whose raw candidate
      // count exceeds its scan bound. A report cannot summarize that partial
      // input, so normalize this bounded-query failure to the same generic
      // unavailable result used when the report result cap is reached.
      if (error.message !=
          'The query exceeds the supported processing limit.') {
        rethrow;
      }
      throw _denied();
    }
  }

  static ExtensionStoreException _denied() =>
      const ExtensionStoreException(
        'LOCAL_REPORT_UNAVAILABLE',
        'The local report is unavailable for the current workspace policy.',
      );
}
