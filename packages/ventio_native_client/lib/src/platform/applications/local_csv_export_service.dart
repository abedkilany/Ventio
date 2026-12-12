import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../../records/local_record_models.dart';
import 'local_application_service.dart';
import 'local_report_staging.dart';
import 'stage089_report_csv_export_service.dart'
    show
        LocalReportCsvDestinationAlreadyExists,
        LocalReportCsvFilePublisher,
        WindowsNoReplaceReportCsvPublisher,
        PosixNoReplaceReportCsvPublisher;

typedef LocalCsvExportCellFormatter =
    Future<Object?> Function(String fieldName, Object? value);

/// Narrow, authorized read boundary used by the CSV exporter.
abstract interface class LocalCsvExportSource {
  Future<Set<String>> listReadableFields({
    required String moduleId,
    required String docTypeName,
  });

  Future<LocalRecordQueryResult> queryRecords({
    required String moduleId,
    required String docTypeName,
    required RecordScope scope,
    required String search,
    required String? filterField,
    required String filterContains,
    required List<LocalRecordSortTerm> sortTerms,
    required int offset,
    required int limit,
    required Set<String> readableFields,
  });
}

/// Adapter that keeps exports behind LocalApplicationService's local policy.
class LocalApplicationCsvExportSource implements LocalCsvExportSource {
  const LocalApplicationCsvExportSource(this._applications);

  final LocalApplicationService _applications;

  @override
  Future<Set<String>> listReadableFields({
    required String moduleId,
    required String docTypeName,
  }) => _applications.listReadableLocalFields(
    moduleId: moduleId,
    docTypeName: docTypeName,
  );

  @override
  Future<LocalRecordQueryResult> queryRecords({
    required String moduleId,
    required String docTypeName,
    required RecordScope scope,
    required String search,
    required String? filterField,
    required String filterContains,
    required List<LocalRecordSortTerm> sortTerms,
    required int offset,
    required int limit,
    required Set<String> readableFields,
  }) => _applications.queryRecords(
    moduleId: moduleId,
    docTypeName: docTypeName,
    scope: scope,
    search: search,
    filterField: filterField,
    filterContains: filterContains,
    sortTerms: sortTerms,
    offset: offset,
    limit: limit,
    readableFields: readableFields,
  );
}

class LocalCsvExportCancelled implements Exception {
  const LocalCsvExportCancelled();

  @override
  String toString() => 'CSV export was cancelled.';
}

class LocalCsvExportLimitExceeded implements Exception {
  const LocalCsvExportLimitExceeded(this.maximumRecords);

  final int maximumRecords;

  @override
  String toString() => 'CSV export exceeds $maximumRecords records.';
}

class LocalCsvExportResult {
  const LocalCsvExportResult({required this.file, required this.recordCount});

  final File file;
  final int recordCount;
}

/// Writes bounded UTF-8 CSV from the current local authorized record view.
class LocalCsvExportService {
  const LocalCsvExportService(
    this._source, {
    this.pageSize = 200,
    this.maximumRecords = 10000,
    this.publisher,
  });

  final LocalCsvExportSource _source;
  final int pageSize;
  final int maximumRecords;
  final LocalReportCsvFilePublisher? publisher;

  Future<LocalCsvExportResult> export({
    required File destination,
    required String moduleId,
    required String docTypeName,
    required RecordScope scope,
    required List<String> selectedFields,
    String search = '',
    String? filterField,
    String filterContains = '',
    List<LocalRecordSortTerm> sortTerms = const [],
    LocalCsvExportCellFormatter? formatCell,
    bool Function()? isCancelled,
  }) async {
    if (pageSize < 1 || pageSize > 1000) {
      throw ArgumentError.value(pageSize, 'pageSize', 'Must be from 1 to 1000');
    }
    if (maximumRecords < 1 || maximumRecords > 10000) {
      throw ArgumentError.value(
        maximumRecords,
        'maximumRecords',
        'Must be from 1 to 10000',
      );
    }
    if (selectedFields.isEmpty ||
        selectedFields.toSet().length != selectedFields.length) {
      throw ArgumentError('Select one or more distinct fields to export.');
    }

    final readable = await _source.listReadableFields(
      moduleId: moduleId,
      docTypeName: docTypeName,
    );
    if (!readable.containsAll(selectedFields) ||
        (filterField != null && !readable.contains(filterField)) ||
        sortTerms.any((term) => !readable.contains(term.fieldName))) {
      throw ArgumentError('The export includes a field that is not readable.');
    }

    final targetPath = p.absolute(destination.path);
    final parentPath = p.dirname(targetPath);
    final parentType = await FileSystemEntity.type(
      parentPath,
      followLinks: false,
    );
    if (parentType != FileSystemEntityType.directory) {
      throw FileSystemException('Export folder is unavailable.', parentPath);
    }
    final existingType = await FileSystemEntity.type(
      targetPath,
      followLinks: false,
    );
    // Refuse symlinks and existing files so no export follows a link or
    // replaces an artifact without an explicit save-path decision.
    if (existingType != FileSystemEntityType.notFound) {
      throw FileSystemException(
        'Export destination already exists.',
        targetPath,
      );
    }

    final staging = await LocalReportStaging.create(targetPath);
    RandomAccessFile? handle;
    var count = 0;
    try {
      handle = await staging.openForWrite();
      await handle.writeString('\uFEFF');
      await handle.writeString(
        '${selectedFields.map(_csvCell).join(',')}\r\n',
        encoding: utf8,
      );
      var offset = 0;
      while (true) {
        if (isCancelled?.call() ?? false) throw const LocalCsvExportCancelled();
        final page = await _source.queryRecords(
          moduleId: moduleId,
          docTypeName: docTypeName,
          scope: scope,
          search: search,
          filterField: filterField,
          filterContains: filterContains,
          sortTerms: sortTerms,
          offset: offset,
          limit: pageSize,
          readableFields: readable,
        );
        if (page.records.isEmpty) break;
        for (final record in page.records) {
          if (isCancelled?.call() ?? false) {
            throw const LocalCsvExportCancelled();
          }
          if (count >= maximumRecords) {
            throw LocalCsvExportLimitExceeded(maximumRecords);
          }
          final cells = <String>[];
          for (final field in selectedFields) {
            if (isCancelled?.call() ?? false) {
              throw const LocalCsvExportCancelled();
            }
            final value = record.values[field];
            final formatted = formatCell == null
                ? value
                : await formatCell(field, value);
            if (isCancelled?.call() ?? false) {
              throw const LocalCsvExportCancelled();
            }
            cells.add(_csvCell(formatted));
          }
          final row = cells.join(',');
          await handle.writeString('$row\r\n', encoding: utf8);
          count++;
        }
        offset += page.records.length;
        if (page.records.length < pageSize) break;
      }
      await handle.flush();
      await handle.close();
      handle = null;
      if (isCancelled?.call() ?? false) throw const LocalCsvExportCancelled();
      final destinationType = await FileSystemEntity.type(
        targetPath,
        followLinks: false,
      );
      if (destinationType != FileSystemEntityType.notFound) {
        throw FileSystemException(
          'Export destination already exists.',
          targetPath,
        );
      }
      try {
        final publish =
            publisher ??
            (Platform.isWindows
                ? const WindowsNoReplaceReportCsvPublisher().publish
                : const PosixNoReplaceReportCsvPublisher().publish);
        // Recheck field admission after the potentially long export and all
        // destination I/O. Cancellation must also be checked after staging
        // validation, immediately before the no-replace publisher is called.
        final currentReadable = await _source.listReadableFields(
          moduleId: moduleId,
          docTypeName: docTypeName,
        );
        if (!currentReadable.containsAll(selectedFields) ||
            (filterField != null && !currentReadable.contains(filterField)) ||
            sortTerms.any(
              (term) => !currentReadable.contains(term.fieldName),
            )) {
          throw const LocalCsvExportCancelled();
        }
        await staging.validateForPublish();
        if (isCancelled?.call() ?? false) throw const LocalCsvExportCancelled();
        await publish(staging.file, File(targetPath));
      } on LocalReportCsvDestinationAlreadyExists {
        throw FileSystemException(
          'Export destination already exists.',
          targetPath,
        );
      }
      return LocalCsvExportResult(file: File(targetPath), recordCount: count);
    } finally {
      try {
        await handle?.close();
      } finally {
        await staging.dispose();
      }
    }
  }

  static String _csvCell(Object? value) {
    final raw = switch (value) {
      null => '',
      String() => value,
      DateTime() => value.toIso8601String(),
      Map() || List() => jsonEncode(value),
      _ => value.toString(),
    };
    final firstSignificant = raw.runes.firstWhere(
      (rune) => !_isLeadingIgnorable(rune),
      orElse: () => 0,
    );
    final safe = '=+-@'.runes.contains(firstSignificant) ? "'$raw" : raw;
    return '"${safe.replaceAll('"', '""')}"';
  }

  static bool _isLeadingIgnorable(int rune) =>
      rune <= 0x20 || rune == 0x7f || rune == 0x00a0 || rune == 0xfeff;
}
