import 'package:ventio_core/ventio_core.dart';

import '../../application_manager/local_extension_store.dart';
import '../../applications/local_application_navigation_catalog.dart';
import '../../records/local_record_models.dart';
import 'local_application_service.dart';

/// Typed identity and safe display metadata for one authorized local result.
/// Record values are deliberately not retained in the result object.
class LocalGlobalSearchResult {
  const LocalGlobalSearchResult({
    required this.moduleId,
    required this.moduleVersion,
    required this.moduleName,
    required this.docTypeName,
    required this.docTypeLabel,
    required this.recordId,
    required this.recordLabel,
  });

  final String moduleId;
  final String moduleVersion;
  final String moduleName;
  final String docTypeName;
  final String docTypeLabel;
  final String recordId;
  final String recordLabel;

  String get routeId =>
      LocalApplicationNavigationTarget.routeIdFor(moduleId, docTypeName);
}

class LocalGlobalSearchResponse {
  const LocalGlobalSearchResponse({
    required this.results,
    required this.isTruncated,
  });

  final List<LocalGlobalSearchResult> results;
  final bool isTruncated;
}

/// Request-time search over the current authorized local navigation catalog.
///
/// Search has no durable index and caches no record text: every request
/// rebuilds its bounded result list from the current active entry points and
/// permission-filtered [LocalApplicationService.listRecords] queries. Edits,
/// deletes, permission changes, and app activation changes therefore affect
/// the next request; reopening the workspace starts with an empty result set.
class LocalGlobalSearchService {
  LocalGlobalSearchService({
    required LocalExtensionStore store,
    required this.scope,
    LocalApplicationService? applications,
  }) : _applications = applications ?? LocalApplicationService(store),
       _catalog = LocalApplicationNavigationCatalog(store);

  static const int maxQueryCharacters = 256;
  static const int maxResults = 50;
  static const int maxSearchablePages = 128;
  static const int _perPageReadLimit = maxResults + 1;

  final LocalApplicationService _applications;
  final LocalApplicationNavigationCatalog _catalog;
  final RecordScope scope;

  Future<LocalGlobalSearchResponse> search(String rawQuery) async {
    final query = _validateQuery(rawQuery);
    if (query.isEmpty) {
      return const LocalGlobalSearchResponse(
        results: [],
        isTruncated: false,
      );
    }

    final targets = await _catalog.loadEntries();
    if (targets.length > maxSearchablePages) {
      throw const LocalGlobalSearchException(
        'Search is unavailable because this workspace exceeds the '
        'supported page bound.',
      );
    }

    final candidates = <LocalGlobalSearchResult>[];
    var perPageOverflow = false;
    for (final target in targets) {
      final rawDefinition = await _applications.getDocType(
        target.moduleId,
        target.docTypeName,
      );
      if (rawDefinition == null) {
        // A stale or mismatched target invalidates this request; never
        // silently omit an installed page from a supposedly complete search.
        throw const LocalGlobalSearchException(
          'Search is unavailable under the current workspace policy.',
        );
      }
      final definition = DocTypeDefinition.fromJson(rawDefinition);
      if (definition.moduleId != target.moduleId ||
          definition.name != target.docTypeName) {
        throw const LocalGlobalSearchException(
          'Search is unavailable under the current workspace policy.',
        );
      }
      if (!definition.operations.contains('read')) continue;

      // The record service rechecks current row and field permissions and
      // searches only values in each caller's current readable projection.
      final records = await _applications.listRecords(
        moduleId: target.moduleId,
        docTypeName: target.docTypeName,
        scope: scope,
        search: query,
        limit: _perPageReadLimit,
      );
      if (records.length > maxResults) perPageOverflow = true;
      for (final record in records.take(_perPageReadLimit)) {
        candidates.add(
          LocalGlobalSearchResult(
            moduleId: target.moduleId,
            moduleVersion: target.moduleVersion,
            moduleName: target.moduleName,
            docTypeName: target.docTypeName,
            docTypeLabel: target.pageTitle,
            recordId: record.recordId,
            recordLabel: _recordLabel(definition, record),
          ),
        );
      }
    }

    candidates.sort(_compareResults);
    final unique = <LocalGlobalSearchResult>[];
    final seen = <String>{};
    for (final result in candidates) {
      final key =
          '${result.moduleId}\u0000${result.docTypeName}\u0000${result.recordId}';
      if (seen.add(key)) unique.add(result);
    }
    final truncated = perPageOverflow || unique.length > maxResults;
    return LocalGlobalSearchResponse(
      results: List.unmodifiable(unique.take(maxResults)),
      isTruncated: truncated,
    );
  }

  static String _validateQuery(String rawQuery) {
    if (rawQuery.length > maxQueryCharacters ||
        RegExp(r'[\x00-\x1f\x7f]').hasMatch(rawQuery)) {
      throw ArgumentError('Search text is invalid or exceeds its bound.');
    }
    return rawQuery.trim();
  }

  static String _recordLabel(
    DocTypeDefinition definition,
    LocalExtensionRecord record,
  ) {
    for (final fieldName in definition.listColumns) {
      final value = record.values[fieldName];
      if ((value is String && value.trim().isNotEmpty) ||
          value is num ||
          value is bool) {
        return value.toString();
      }
    }
    return record.recordId;
  }

  static int _compareResults(
    LocalGlobalSearchResult left,
    LocalGlobalSearchResult right,
  ) {
    final byModule = left.moduleId.compareTo(right.moduleId);
    if (byModule != 0) return byModule;
    final byType = left.docTypeName.compareTo(right.docTypeName);
    if (byType != 0) return byType;
    return left.recordId.compareTo(right.recordId);
  }
}

class LocalGlobalSearchException implements Exception {
  const LocalGlobalSearchException(this.message);

  final String message;

  @override
  String toString() => message;
}
