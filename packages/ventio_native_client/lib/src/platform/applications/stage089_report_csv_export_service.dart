import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import 'local_report_staging.dart';
import 'package:ventio_core/ventio_core.dart';

import 'local_sample_report_service.dart';

/// Physical source fields required by a validated report. Calculated operands
/// are report output identifiers, not extra DocType fields. The canonical
/// report engine validates their dependency graph and access.
Set<String> requiredReportCsvSourceFields(ReportDefinition report) => {
  ...report.filterFields,
  ...report.parameters.map((parameter) => parameter.field),
  ...report.detailFields,
  if (report.groupBy != null) report.groupBy!,
  ?report.analytics?.rowField,
  ?report.analytics?.columnField,
  for (final aggregate in report.aggregates)
    if (aggregate.field != null) aggregate.field!,
};

/// Shared ratio projection for interactive and scheduled CSV/PDF. The
/// analytics runner has already authorized and calculated these exact values.
/// Never match against the legacy summary's group keys: its grouping can differ.
List<List<Object?>>? authorizedRatioExportRows(LocalSampleReportResult result) {
  final analytics = result.analyticsResult;
  if (analytics == null ||
      analytics.definition.kind != Stage094AnalyticsKind.ratio) {
    return null;
  }
  if (!analytics.matchesRun(
        moduleId: result.moduleId,
        packageVersion: result.packageVersion,
        reportId: result.reportId,
        appliedFilters: result.appliedFilters,
      ) ||
      result.rowCount < 0 ||
      result.rowCount > LocalReportCsvExportService.maximumRows ||
      analytics.ratios.length > LocalReportCsvExportService.maximumRows ||
      analytics.ratios.isEmpty ||
      (analytics.definition.rowField == null && analytics.ratios.length != 1)) {
    throw const LocalReportCsvSerializationException(
      'The authorized ratio projection is invalid.',
    );
  }
  return [
    ['Group', 'Ratio'],
    for (final ratio in analytics.ratios)
      [
        analytics.definition.rowField == null ? 'Total' : ratio.groupValue,
        ratio.value,
      ],
  ];
}

/// Flat, deterministic export rows for every authorized Stage094 projection.
/// Pivot cells are emitted as long-form rows to keep wide pivots usable by
/// spreadsheet and print consumers without dropping dimensions.
List<List<Object?>>? authorizedAnalyticsExportRows(
  LocalSampleReportResult result,
) {
  final analytics = result.analyticsResult;
  if (analytics == null) return null;
  if (!analytics.matchesRun(
        moduleId: result.moduleId,
        packageVersion: result.packageVersion,
        reportId: result.reportId,
        appliedFilters: result.appliedFilters,
      ) ||
      result.rowCount < 0 ||
      result.rowCount > LocalReportCsvExportService.maximumRows) {
    throw const LocalReportCsvSerializationException(
      'The authorized analytics projection is invalid.',
    );
  }
  switch (analytics.definition.kind) {
    case Stage094AnalyticsKind.ratio:
      return authorizedRatioExportRows(result);
    case Stage094AnalyticsKind.pivot:
      final pivot = analytics.pivot;
      final pivotOutputRows = pivot == null
          ? 0
          : pivot.rowValues.length * pivot.columnValues.length +
                pivot.rowValues.length +
                pivot.columnValues.length +
                1;
      if (pivot == null ||
          pivot.rowValues.length * pivot.columnValues.length > 20000 ||
          pivotOutputRows > LocalReportCsvExportService.maximumRows) {
        throw const LocalReportCsvSerializationException(
          'The authorized pivot projection is invalid or exceeds its bound.',
        );
      }
      final rows = <List<Object?>>[
        const ['Row', 'Column', 'Measure'],
      ];
      for (final row in pivot.rowValues) {
        for (final column in pivot.columnValues) {
          rows.add([
            _analyticsDimension(row),
            _analyticsDimension(column),
            pivot.cells[row]?[column] ?? 0,
          ]);
        }
        rows.add([
          _analyticsDimension(row),
          'All columns',
          pivot.rowTotals[row] ?? 0,
        ]);
      }
      for (final column in pivot.columnValues) {
        rows.add([
          'All rows',
          _analyticsDimension(column),
          pivot.columnTotals[column] ?? 0,
        ]);
      }
      rows.add(['All rows', 'All columns', pivot.grandTotal]);
      return rows;
    case Stage094AnalyticsKind.periodComparison:
      final comparison = analytics.comparison;
      if (comparison == null ||
          !comparison.containsKey('previous') ||
          !comparison.containsKey('current') ||
          !comparison.containsKey('difference') ||
          !comparison.containsKey('percentChange')) {
        throw const LocalReportCsvSerializationException(
          'The authorized comparison projection is invalid.',
        );
      }
      final scale = analytics.definition.outputScale;
      final currency = comparison['currencyCode'];
      if (currency != null && currency is! String) {
        throw const LocalReportCsvSerializationException(
          'The comparison currency is invalid.',
        );
      }
      AggregateDecimal exact(Object? value, int outputScale) {
        final BigInt coefficient;
        final int sourceScale;
        if (value is AggregateDecimal) {
          coefficient = value.coefficient;
          sourceScale = value.scale;
        } else if (value is MoneyAmount) {
          if (currency != value.currencyCode) {
            throw const LocalReportCsvSerializationException(
              'The comparison currency is inconsistent.',
            );
          }
          coefficient = value.minorUnits;
          sourceScale = value.decimalScale;
        } else if (value is BigInt) {
          coefficient = value;
          sourceScale = 0;
        } else if (value is int) {
          coefficient = BigInt.from(value);
          sourceScale = 0;
        } else if (value is num && value.isFinite) {
          coefficient = ExactDecimal.toScaledInteger(value, outputScale);
          sourceScale = outputScale;
        } else {
          throw const LocalReportCsvSerializationException(
            'The authorized comparison value is invalid.',
          );
        }
        if (sourceScale < 0 || sourceScale > 9) {
          throw const LocalReportCsvSerializationException(
            'The authorized comparison scale is invalid.',
          );
        }
        if (sourceScale <= outputScale) {
          return AggregateDecimal(
            coefficient * BigInt.from(10).pow(outputScale - sourceScale),
            outputScale,
          );
        }
        final divisor = BigInt.from(10).pow(sourceScale - outputScale);
        if (coefficient.remainder(divisor) != BigInt.zero) {
          throw const LocalReportCsvSerializationException(
            'The authorized comparison value exceeds its declared scale.',
          );
        }
        return AggregateDecimal(coefficient ~/ divisor, outputScale);
      }
      return [
        const ['Metric', 'Value', 'Unit'],
        [
          'Previous (${analytics.definition.periods.first})',
          exact(comparison['previous'], scale),
          currency ?? '',
        ],
        [
          'Current (${analytics.definition.periods.last})',
          exact(comparison['current'], scale),
          currency ?? '',
        ],
        ['Difference', exact(comparison['difference'], scale), currency ?? ''],
        [
          'Percent change',
          if (comparison['percentChange'] == null)
            ''
          else
            exact(comparison['percentChange'], 6),
          '%',
        ],
      ];
    case Stage094AnalyticsKind.trend:
      if (analytics.trend.isEmpty || analytics.trend.length > 120) {
        throw const LocalReportCsvSerializationException(
          'The authorized trend projection is invalid.',
        );
      }
      return [
        [
          'Period',
          analytics.trend.first.currencyCode == null
              ? 'Value'
              : 'Value (${analytics.trend.first.currencyCode})',
          'Change',
          'Percent change',
        ],
        for (final point in analytics.trend)
          [point.period, point.value, point.change, point.percentChange ?? ''],
      ];
  }
}

String _analyticsDimension(Object? value) => switch (value) {
  null => '(empty)',
  String() => value,
  int() || BigInt() || bool() => value.toString(),
  _ => throw const LocalReportCsvSerializationException(
    'The authorized analytics dimension is invalid.',
  ),
};

/// Keep the declared scale, including trailing zeros, without double conversion.
String exactReportDecimalText(AggregateDecimal value) {
  if (value.scale < 0 || value.scale > 9) {
    throw const LocalReportCsvSerializationException('Invalid report scale.');
  }
  final digits = value.coefficient.abs().toString().padLeft(
    value.scale + 1,
    '0',
  );
  final sign = value.coefficient.isNegative ? '-' : '';
  if (value.scale == 0) return '$sign$digits';
  final split = digits.length - value.scale;
  return '$sign${digits.substring(0, split)}.${digits.substring(split)}';
}

/// Canonical scalar identity for freshness checks of the newly exported data.
List<List<Object?>>? authorizedRatioExportIdentity(
  LocalSampleReportResult result,
) => authorizedRatioExportRows(result)
    ?.map(
      (row) => row
          .map(
            (cell) =>
                cell is AggregateDecimal ? exactReportDecimalText(cell) : cell,
          )
          .toList(growable: false),
    )
    .toList(growable: false);

List<List<Object?>>? authorizedAnalyticsExportIdentity(
  LocalSampleReportResult result,
) => authorizedAnalyticsExportRows(result)
    ?.map(
      (row) => row
          .map(
            (cell) =>
                cell is AggregateDecimal ? exactReportDecimalText(cell) : cell,
          )
          .toList(growable: false),
    )
    .toList(growable: false);

/// A column in the already-authorized local report result being serialized.
///
/// The caller supplies the report's visible labels and aggregate IDs in the
/// order declared by the report metadata. This serializer never queries data
/// or decides which fields a user may read.
class LocalReportCsvColumn {
  const LocalReportCsvColumn.groupKey({required this.label})
    : aggregateId = null,
      fieldName = null;

  const LocalReportCsvColumn.aggregate({
    required String this.aggregateId,
    required this.label,
  }) : fieldName = null;

  const LocalReportCsvColumn.detailField({
    required String this.fieldName,
    required this.label,
  }) : aggregateId = null;

  final String label;
  final String? aggregateId;
  final String? fieldName;

  bool get isGroupKey => aggregateId == null && fieldName == null;
  bool get isDetailField => fieldName != null;
}

/// Raised when a valid report result would exceed the export size bound.
class LocalReportCsvLimitExceeded implements Exception {
  const LocalReportCsvLimitExceeded(this.maximumBytes);

  final int maximumBytes;

  @override
  String toString() =>
      'Report CSV exceeds the supported $maximumBytes byte limit.';
}

/// Raised when the result or column definition cannot be serialized safely.
class LocalReportCsvSerializationException implements Exception {
  const LocalReportCsvSerializationException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Serializes a bounded, authorized report result to deterministic UTF-8 CSV.
///
/// The serializer preserves the input group order and the caller's aggregate
/// column order. It intentionally performs no filesystem access: selecting a
/// destination, reauthorizing a report run, and publishing a file belong to
/// the application boundary.
class LocalReportCsvExportService {
  const LocalReportCsvExportService();

  static const int maximumRows = 1000;
  static const int maximumColumns = 9;
  static const int maximumCellBytes = 64 * 1024;
  static const int maximumOutputBytes = 4 * 1024 * 1024;

  Uint8List serialize(
    LocalSampleReportResult result, {
    required List<LocalReportCsvColumn> columns,
  }) {
    final analyticsRows = authorizedAnalyticsExportRows(result);
    if (analyticsRows == null) _validate(result, columns);

    final output = BytesBuilder(copy: false);
    // Match the existing CSV export's Excel-friendly UTF-8 signature.
    output.add(const [0xef, 0xbb, 0xbf]);
    var outputBytes = 3;

    void appendRow(Iterable<Object?> values) {
      final line = '${values.map(_cell).join(',')}\r\n';
      final bytes = utf8.encode(line);
      if (outputBytes + bytes.length > maximumOutputBytes) {
        throw const LocalReportCsvLimitExceeded(maximumOutputBytes);
      }
      output.add(bytes);
      outputBytes += bytes.length;
    }

    if (analyticsRows != null) {
      for (final row in analyticsRows) {
        appendRow(row);
      }
      return output.takeBytes();
    }
    appendRow(columns.map((column) => column.label));
    if (columns.any((column) => column.isDetailField)) {
      for (final row in result.rows) {
        appendRow([for (final column in columns) row.values[column.fieldName]]);
      }
    } else {
      for (final group in result.groups) {
        appendRow([
          for (final column in columns)
            if (column.isGroupKey)
              group.key
            else
              group.aggregates[column.aggregateId],
        ]);
      }
    }
    return output.takeBytes();
  }

  static void _validate(
    LocalSampleReportResult result,
    List<LocalReportCsvColumn> columns,
  ) {
    if (result.rowCount < 0 || result.rowCount > maximumRows) {
      throw const LocalReportCsvSerializationException(
        'The report row count is outside the supported range.',
      );
    }
    if (columns.isEmpty || columns.length > maximumColumns) {
      throw const LocalReportCsvSerializationException(
        'The report has an unsupported number of export columns.',
      );
    }
    final detailColumns = columns.where((column) => column.isDetailField);
    final aggregateColumns = columns.where(
      (column) => !column.isGroupKey && !column.isDetailField,
    );
    final detailFields = detailColumns
        .map((column) => column.fieldName!)
        .toList(growable: false);
    if (detailFields.any((field) => field.isEmpty) ||
        detailFields.toSet().length != detailFields.length ||
        (detailColumns.isNotEmpty &&
            (detailColumns.length != columns.length ||
                result.groups.isNotEmpty ||
                result.rows.length != result.rowCount ||
                result.rows.any(
                  (row) => detailFields.any(
                    (field) => !row.values.containsKey(field),
                  ),
                )))) {
      throw const LocalReportCsvSerializationException(
        'Detail export columns do not match the authorized report rows.',
      );
    }
    if (columns.where((column) => column.isGroupKey).length > 1) {
      throw const LocalReportCsvSerializationException(
        'A report can export at most one group key column.',
      );
    }
    if (columns.any((column) => column.label.trim().isEmpty)) {
      throw const LocalReportCsvSerializationException(
        'Report export column labels must not be empty.',
      );
    }
    if (detailColumns.isNotEmpty) return;
    final aggregateIds = aggregateColumns
        .map((column) => column.aggregateId!)
        .toList(growable: false);
    if (aggregateIds.isEmpty ||
        aggregateIds.any((id) => id.isEmpty) ||
        aggregateIds.toSet().length != aggregateIds.length) {
      throw const LocalReportCsvSerializationException(
        'Report aggregate columns must have distinct IDs.',
      );
    }

    final hasGroupKey = columns.any((column) => column.isGroupKey);
    if (result.groups.length > maximumRows ||
        (!hasGroupKey && result.groups.length != 1) ||
        (hasGroupKey &&
            (result.groups.length > result.rowCount ||
                (result.rowCount == 0) != result.groups.isEmpty))) {
      throw const LocalReportCsvSerializationException(
        'The report groups do not match the supported result shape.',
      );
    }
    for (final group in result.groups) {
      if (group.aggregates.keys.toSet().length != aggregateIds.length ||
          !group.aggregates.keys.toSet().containsAll(aggregateIds)) {
        throw const LocalReportCsvSerializationException(
          'The report group does not match its declared aggregate columns.',
        );
      }
    }
  }

  static String _cell(Object? value) {
    final raw = switch (value) {
      null => '',
      String() => value,
      DateTime() => value.toIso8601String(),
      int() => _number(value),
      BigInt() => value.toString(),
      double() => _number(value),
      AggregateDecimal() => exactReportDecimalText(value),
      bool() => value ? 'true' : 'false',
      _ => throw const LocalReportCsvSerializationException(
        'Report CSV supports only scalar values.',
      ),
    };
    final addFormulaPrefix = value is String && _startsWithFormulaOperator(raw);
    // Count the exact field bytes, including CSV enclosure, escaped quotes,
    // and the formula-neutralizing apostrophe, before constructing the cell.
    var encodedCellBytes = 2 + (addFormulaPrefix ? 1 : 0);
    for (final rune in raw.runes) {
      encodedCellBytes += switch (rune) {
        <= 0x7f => 1,
        <= 0x7ff => 2,
        <= 0xffff => 3,
        _ => 4,
      };
      if (rune == 0x22) encodedCellBytes++;
      if (encodedCellBytes > maximumCellBytes) {
        throw const LocalReportCsvLimitExceeded(maximumCellBytes);
      }
    }
    final safe = addFormulaPrefix ? "'$raw" : raw;
    return '"${safe.replaceAll('"', '""')}"';
  }

  static String _number(num value) {
    if (value is double && !value.isFinite) {
      throw const LocalReportCsvSerializationException(
        'Non-finite report numbers cannot be exported.',
      );
    }
    return value.toString();
  }

  static bool _startsWithFormulaOperator(String value) {
    final firstSignificant = value.runes.firstWhere(
      (rune) => !_isLeadingIgnorable(rune),
      orElse: () => 0,
    );
    return const {0x3d, 0x2b, 0x2d, 0x40}.contains(firstSignificant);
  }

  static bool _isLeadingIgnorable(int rune) =>
      rune <= 0x20 || rune == 0x7f || rune == 0x00a0 || rune == 0xfeff;
}

typedef LocalReportCsvDestinationPicker = Future<File?> Function();
typedef LocalAuthorizedReportLoader =
    Future<LocalSampleReportResult> Function();
typedef LocalReportCsvExportContextReader =
    Future<LocalReportCsvExportContext> Function();
typedef LocalReportCsvTempWriter =
    Future<void> Function(RandomAccessFile temporaryFile, Uint8List bytes);
typedef LocalReportCsvFilePublisher =
    Future<void> Function(File source, File destination);

/// Immutable context captured when the user starts an export from a report.
/// [sessionIdentity] must identify the authenticated session instance, not
/// merely the account name. Scope and metadata identities are canonical,
/// opaque strings computed by the trusted report UI.
class LocalReportCsvExportContext {
  LocalReportCsvExportContext({
    required this.sessionIdentity,
    required this.moduleId,
    required this.scopeIdentity,
    required this.packageVersion,
    required this.reportId,
    required this.reportMetadataIdentity,
    required Map<String, Object?> resolvedFilters,
  }) : filtersIdentity = canonicalJson(resolvedFilters),
       identity = canonicalJson({
         'sessionIdentityHash': identityHashCode(sessionIdentity),
         'module': moduleId,
         'scope': scopeIdentity,
         'packageVersion': packageVersion,
         'report': reportId,
         'reportMetadata': reportMetadataIdentity,
         'filters': canonicalJson(resolvedFilters),
       }) {
    if (moduleId.isEmpty ||
        scopeIdentity.isEmpty ||
        packageVersion.isEmpty ||
        reportId.isEmpty ||
        reportMetadataIdentity.isEmpty) {
      throw const FormatException('The report export context is incomplete.');
    }
  }

  final Object sessionIdentity;
  final String moduleId;
  final String scopeIdentity;
  final String packageVersion;
  final String reportId;
  final String reportMetadataIdentity;
  final String filtersIdentity;
  final String identity;

  bool sameAs(LocalReportCsvExportContext other) =>
      identical(sessionIdentity, other.sessionIdentity) &&
      moduleId == other.moduleId &&
      scopeIdentity == other.scopeIdentity &&
      packageVersion == other.packageVersion &&
      reportId == other.reportId &&
      reportMetadataIdentity == other.reportMetadataIdentity &&
      filtersIdentity == other.filtersIdentity;

  bool matchesResult(LocalSampleReportResult result) =>
      result.moduleId == moduleId &&
      result.packageVersion == packageVersion &&
      result.reportId == reportId &&
      canonicalJson(result.appliedFilters) == filtersIdentity;
}

class LocalReportCsvExportContextChanged implements Exception {
  const LocalReportCsvExportContextChanged();

  @override
  String toString() => 'The report context changed during export.';
}

class LocalReportCsvDestinationAlreadyExists implements Exception {
  const LocalReportCsvDestinationAlreadyExists();

  @override
  String toString() => 'Export destination already exists.';
}

class LocalReportCsvNativePublishFailure implements Exception {
  const LocalReportCsvNativePublishFailure(this.code, this.message);

  final String code;
  final String message;

  @override
  String toString() => '$code: $message';
}

/// Calls the Windows runner's MoveFileW no-replace publisher.
class WindowsNoReplaceReportCsvPublisher {
  const WindowsNoReplaceReportCsvPublisher({
    this.channel = const MethodChannel('ventio/stage089_no_replace_publisher'),
  });

  final MethodChannel channel;

  Future<void> publish(File source, File destination) async {
    try {
      final moved = await channel.invokeMethod<bool>('moveFileNoReplace', {
        'sourcePath': source.absolute.path,
        'destinationPath': destination.absolute.path,
      });
      if (moved != true) {
        throw const LocalReportCsvNativePublishFailure(
          'invalid_response',
          'The Windows publisher did not confirm the move.',
        );
      }
    } on PlatformException catch (error) {
      if (error.code == 'destination_exists') {
        throw const LocalReportCsvDestinationAlreadyExists();
      }
      throw LocalReportCsvNativePublishFailure(error.code, error.message ?? '');
    }
  }
}

Future<void> _platformReportCsvPublisher(File source, File destination) async {
  if (Platform.isWindows) {
    await const WindowsNoReplaceReportCsvPublisher().publish(
      source,
      destination,
    );
    return;
  }
  await const PosixNoReplaceReportCsvPublisher().publish(source, destination);
}

typedef _PosixLinkNative = Int32 Function(Pointer<Utf8>, Pointer<Utf8>);
typedef _PosixLinkDart = int Function(Pointer<Utf8>, Pointer<Utf8>);

/// Publishes a flushed same-directory temporary file with an atomic POSIX
/// hard-link operation. `link` fails if the destination name already exists,
/// so it cannot replace a file that appears after destination selection.
class PosixNoReplaceReportCsvPublisher {
  const PosixNoReplaceReportCsvPublisher();

  Future<void> publish(File source, File destination) async {
    if (!(Platform.isLinux ||
        Platform.isMacOS ||
        Platform.isAndroid ||
        Platform.isIOS)) {
      throw const LocalReportCsvNativePublishFailure(
        'unsupported_platform',
        'Atomic no-replace report publication is unavailable on this platform.',
      );
    }

    final sourcePath = source.absolute.path;
    final destinationPath = destination.absolute.path;
    if (sourcePath.codeUnits.contains(0) ||
        destinationPath.codeUnits.contains(0)) {
      throw const LocalReportCsvNativePublishFailure(
        'invalid_path',
        'Report publication paths cannot contain NUL bytes.',
      );
    }

    Pointer<Utf8>? nativeSource;
    Pointer<Utf8>? nativeDestination;
    var linkResult = -1;
    try {
      final sourcePointer = sourcePath.toNativeUtf8(allocator: malloc);
      nativeSource = sourcePointer;
      final destinationPointer = destinationPath.toNativeUtf8(
        allocator: malloc,
      );
      nativeDestination = destinationPointer;
      final link = DynamicLibrary.process()
          .lookupFunction<_PosixLinkNative, _PosixLinkDart>('link');
      linkResult = link(sourcePointer, destinationPointer);
    } on Object catch (error) {
      throw LocalReportCsvNativePublishFailure(
        'link_unavailable',
        'The platform no-replace publisher could not link the report file: $error',
      );
    } finally {
      if (nativeSource != null) malloc.free(nativeSource);
      if (nativeDestination != null) malloc.free(nativeDestination);
    }

    if (linkResult != 0) {
      final targetType = await FileSystemEntity.type(
        destinationPath,
        followLinks: false,
      );
      if (targetType != FileSystemEntityType.notFound) {
        throw const LocalReportCsvDestinationAlreadyExists();
      }
      throw const LocalReportCsvNativePublishFailure(
        'link_failed',
        'The platform could not atomically publish the report file.',
      );
    }

    try {
      await source.delete();
    } on Object catch (error) {
      throw LocalReportCsvNativePublishFailure(
        'temporary_cleanup_failed',
        'The report was published but its temporary name could not be removed: $error',
      );
    }
  }
}

enum LocalReportCsvExportStatus { cancelled, succeeded }

class LocalReportCsvExportOutcome {
  const LocalReportCsvExportOutcome.cancelled()
    : status = LocalReportCsvExportStatus.cancelled,
      file = null,
      exportedRows = 0;

  const LocalReportCsvExportOutcome.succeeded({
    required this.file,
    required this.exportedRows,
  }) : status = LocalReportCsvExportStatus.succeeded;

  final LocalReportCsvExportStatus status;
  final File? file;
  final int exportedRows;

  bool get isCancelled => status == LocalReportCsvExportStatus.cancelled;
  bool get isSuccess => status == LocalReportCsvExportStatus.succeeded;
}

enum LocalReportCsvExportFailureStage {
  context,
  destination,
  loadAuthorizedResult,
  serialize,
  publish,
}

class LocalReportCsvExportFailure implements Exception {
  const LocalReportCsvExportFailure({
    required this.stage,
    required this.cause,
    required this.stackTrace,
  });

  final LocalReportCsvExportFailureStage stage;
  final Object cause;
  final StackTrace stackTrace;

  @override
  String toString() => 'Report CSV export failed during ${stage.name}: $cause';
}

/// Orchestrates destination choice, fresh authorization, serialization, and
/// local publication. Windows uses the runner's MoveFileW adapter; POSIX uses
/// an atomic hard link. UI file pickers and report authorization stay injected
/// at the edge; no report query or SQL text is accepted here.
class LocalReportCsvExportWorkflow {
  const LocalReportCsvExportWorkflow({
    this.serializer = const LocalReportCsvExportService(),
    this.tempWriter,
    this.publisher,
  });

  final LocalReportCsvExportService serializer;

  /// Injectable solely for deterministic filesystem-failure coverage.
  final LocalReportCsvTempWriter? tempWriter;

  /// Injectable to verify the native handoff without invoking a platform API.
  final LocalReportCsvFilePublisher? publisher;

  Future<LocalReportCsvExportOutcome> export({
    required LocalReportCsvExportContext initialContext,
    required LocalReportCsvExportContextReader readCurrentContext,
    required LocalReportCsvDestinationPicker pickDestination,
    required LocalAuthorizedReportLoader loadAuthorizedResult,
    required List<LocalReportCsvColumn> columns,
  }) async {
    var stage = LocalReportCsvExportFailureStage.destination;
    LocalReportStaging? staging;
    try {
      stage = LocalReportCsvExportFailureStage.context;
      await _requireCurrentContext(initialContext, readCurrentContext);

      stage = LocalReportCsvExportFailureStage.destination;
      final chosenDestination = await pickDestination();
      if (chosenDestination == null) {
        return const LocalReportCsvExportOutcome.cancelled();
      }
      stage = LocalReportCsvExportFailureStage.context;
      await _requireCurrentContext(initialContext, readCurrentContext);
      stage = LocalReportCsvExportFailureStage.destination;
      final targetPath = await _validateDestination(chosenDestination);
      stage = LocalReportCsvExportFailureStage.context;
      await _requireCurrentContext(initialContext, readCurrentContext);

      stage = LocalReportCsvExportFailureStage.loadAuthorizedResult;
      final result = await loadAuthorizedResult();
      stage = LocalReportCsvExportFailureStage.context;
      await _requireCurrentContext(initialContext, readCurrentContext);
      if (!initialContext.matchesResult(result)) {
        throw const LocalReportCsvExportContextChanged();
      }

      stage = LocalReportCsvExportFailureStage.serialize;
      final bytes = serializer.serialize(result, columns: columns);

      stage = LocalReportCsvExportFailureStage.context;
      await _requireCurrentContext(initialContext, readCurrentContext);

      stage = LocalReportCsvExportFailureStage.publish;
      staging = await LocalReportStaging.create(targetPath);
      final temporary = staging.file;
      final handle = await staging.openForWrite();
      final writer = tempWriter;
      try {
        if (writer == null) {
          await handle.writeFrom(bytes);
        } else {
          await writer(handle, bytes);
        }
        await handle.flush();
      } finally {
        await handle.close();
      }
      stage = LocalReportCsvExportFailureStage.context;
      await _requireCurrentContext(initialContext, readCurrentContext);
      stage = LocalReportCsvExportFailureStage.publish;
      await staging.validateForPublish();
      final latestResult = await loadAuthorizedResult();
      await _requireCurrentContext(initialContext, readCurrentContext);
      if (!initialContext.matchesResult(latestResult) ||
          _resultIdentity(latestResult) != _resultIdentity(result)) {
        throw const LocalReportCsvExportContextChanged();
      }
      await staging.validateForPublish();
      // Windows uses MoveFileW; POSIX uses an atomic hard link followed by
      // removal of the temporary name. Both operations preserve an existing
      // destination and publish only the fully flushed report.
      await (publisher ?? _platformReportCsvPublisher)(
        temporary,
        File(targetPath),
      );
      if (await temporary.exists() ||
          await FileSystemEntity.type(targetPath, followLinks: false) !=
              FileSystemEntityType.file) {
        throw FileSystemException(
          'The publisher did not move the complete report into place.',
          targetPath,
        );
      }
      return LocalReportCsvExportOutcome.succeeded(
        file: File(targetPath),
        exportedRows: authorizedAnalyticsExportRows(result) != null
            ? authorizedAnalyticsExportRows(result)!.length - 1
            : columns.any((column) => column.isDetailField)
            ? result.rows.length
            : result.groups.length,
      );
    } on LocalReportCsvExportFailure {
      rethrow;
    } on Object catch (error, stackTrace) {
      throw LocalReportCsvExportFailure(
        stage: stage,
        cause: error,
        stackTrace: stackTrace,
      );
    } finally {
      if (staging != null) {
        try {
          await staging.dispose();
        } on Object catch (error, stackTrace) {
          // Report cleanup failure explicitly instead of implying that no
          // partial artifact remains.
          throw LocalReportCsvExportFailure(
            stage: LocalReportCsvExportFailureStage.publish,
            cause: error,
            stackTrace: stackTrace,
          );
        }
      }
    }
  }

  static String _resultIdentity(LocalSampleReportResult result) =>
      canonicalJson({
        'rowCount': result.rowCount,
        'filters': result.appliedFilters,
        'analytics': authorizedAnalyticsExportIdentity(result),
        'groups': result.groups
            .map((group) => {'key': group.key, 'aggregates': group.aggregates})
            .toList(growable: false),
        'rows': result.rows
            .map((row) => {'recordId': row.recordId, 'values': row.values})
            .toList(growable: false),
      });

  static Future<void> _requireCurrentContext(
    LocalReportCsvExportContext expected,
    LocalReportCsvExportContextReader readCurrentContext,
  ) async {
    final current = await readCurrentContext();
    if (!current.sameAs(expected)) {
      throw const LocalReportCsvExportContextChanged();
    }
  }

  static Future<String> _validateDestination(File destination) async {
    final targetPath = p.absolute(destination.path);
    final parentPath = p.dirname(targetPath);
    final parentType = await FileSystemEntity.type(
      parentPath,
      followLinks: false,
    );
    if (parentType != FileSystemEntityType.directory) {
      throw FileSystemException('Export folder is unavailable.', parentPath);
    }
    final targetType = await FileSystemEntity.type(
      targetPath,
      followLinks: false,
    );
    if (targetType != FileSystemEntityType.notFound) {
      throw const LocalReportCsvDestinationAlreadyExists();
    }
    return targetPath;
  }
}
