import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:ventio_core/ventio_core.dart';

import '../../application_runtime/print_format_renderer.dart';
import '../../application_runtime/stage086_report_chart.dart';
import 'local_sample_report_service.dart';
import 'stage089_report_csv_export_service.dart';
import 'stage092_pdf_file_service.dart';

typedef LocalAuthorizedReportPdfLoader =
    Future<LocalSampleReportResult> Function();

final class LocalReportPdfExportOutcome {
  const LocalReportPdfExportOutcome._({this.file, required this.cancelled});

  const LocalReportPdfExportOutcome.cancelled() : this._(cancelled: true);

  const LocalReportPdfExportOutcome.succeeded(File file)
    : this._(file: file, cancelled: false);

  final File? file;
  final bool cancelled;
  bool get isSuccess => file != null;
}

/// Reauthorizes the exact S085 report context before loading and immediately
/// before safely publishing a PDF. This workflow accepts no SQL, raw records,
/// arbitrary paths in report metadata, or caller-supplied authorization facts.
final class LocalReportPdfExportWorkflow {
  const LocalReportPdfExportWorkflow({
    this.pdfFiles = const Stage092PdfFileService(),
  });

  final Stage092PdfFileService pdfFiles;

  Future<LocalReportPdfExportOutcome> export({
    required String title,
    required LocalReportCsvExportContext initialContext,
    required LocalReportCsvExportContextReader readCurrentContext,
    required LocalReportCsvDestinationPicker pickDestination,
    required LocalAuthorizedReportPdfLoader loadAuthorizedResult,
    required List<LocalReportCsvColumn> columns,
    Map<String, LocalReportPdfAggregateTotal> aggregateTotals = const {},
    String grandTotalLabel = 'Grand total',
    Map<String, String> filterLabels = const {},
    Set<String> referenceFieldNames = const {},
    bool groupKeyIsReference = false,
    String unavailableValue = 'Unavailable',
    ExtensionBundle? chartBundle,
    Future<Stage086ReferenceLabels?> Function(LocalSampleReportResult)?
        loadReferenceLabels,
    String? chartId,
    @Deprecated('Use chartId. Retained for scheduled payload compatibility.')
    String? barChartId,
  }) async {
    await _requireCurrentContext(initialContext, readCurrentContext);
    final destination = await pickDestination();
    if (destination == null) {
      return const LocalReportPdfExportOutcome.cancelled();
    }
    await _requireCurrentContext(initialContext, readCurrentContext);
    await _validateDestination(destination);

    final result = await loadAuthorizedResult();
    await _requireCurrentContext(initialContext, readCurrentContext);
    if (!initialContext.matchesResult(result)) {
      throw const LocalReportCsvExportContextChanged();
    }
    final referenceLabels = await loadReferenceLabels?.call(result);
    await _requireCurrentContext(initialContext, readCurrentContext);
    if (referenceLabels != null &&
        !identical(referenceLabels.result, result)) {
      throw const LocalReportCsvExportContextChanged();
    }
    final pdf = await buildAuthorizedReportPdf(
      title: title,
      result: result,
      columns: columns,
      aggregateTotals: aggregateTotals,
      grandTotalLabel: grandTotalLabel,
      filterLabels: filterLabels,
      referenceFieldNames: referenceFieldNames,
      groupKeyIsReference: groupKeyIsReference,
      unavailableValue: unavailableValue,
      chartBundle: chartBundle,
      referenceLabels: referenceLabels,
      chartId: chartId,
      barChartId: barChartId,
    );
    Future<void> reauthorizeForPublication() async {
      await _requireCurrentContext(initialContext, readCurrentContext);
      final latest = await loadAuthorizedResult();
      await _requireCurrentContext(initialContext, readCurrentContext);
      if (!initialContext.matchesResult(latest) ||
          _resultIdentity(latest) != _resultIdentity(result)) {
        throw const LocalReportCsvExportContextChanged();
      }
      if (loadReferenceLabels != null) {
        final latestLabels = await loadReferenceLabels(latest);
        await _requireCurrentContext(initialContext, readCurrentContext);
        if ((latestLabels != null &&
                !identical(latestLabels.result, latest)) ||
            canonicalJson(latestLabels?.labels) !=
                canonicalJson(referenceLabels?.labels)) {
          throw const LocalReportCsvExportContextChanged();
        }
      }
    }

    final published = await pdfFiles.publish(
      pdfBytes: Uint8List.fromList(pdf),
      destination: destination,
      authorizeBeforePublish: () async {
        await reauthorizeForPublication();
        await _validateDestination(destination);
      },
    );
    return LocalReportPdfExportOutcome.succeeded(published);
  }

  static Future<void> _requireCurrentContext(
    LocalReportCsvExportContext expected,
    LocalReportCsvExportContextReader readCurrentContext,
  ) async {
    final current = await readCurrentContext();
    if (!current.sameAs(expected)) {
      throw const LocalReportCsvExportContextChanged();
    }
  }

  static Future<void> _validateDestination(File destination) async {
    final path = destination.absolute.path;
    if (p.split(destination.path).contains('..') ||
        !path.toLowerCase().endsWith('.pdf')) {
      throw const LocalReportCsvExportContextChanged();
    }
    final parent = Directory(destination.parent.path);
    if (await FileSystemEntity.type(parent.path, followLinks: false) !=
        FileSystemEntityType.directory) {
      throw FileSystemException(
        'The PDF destination folder is unavailable.',
        parent.path,
      );
    }
    final canonicalParent = await parent.resolveSymbolicLinks();
    if (p.normalize(p.absolute(canonicalParent)) !=
        p.normalize(p.absolute(parent.path))) {
      throw const LocalReportCsvExportContextChanged();
    }
    if (await FileSystemEntity.type(path, followLinks: false) !=
        FileSystemEntityType.notFound) {
      throw const Stage092PdfDestinationExists();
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
}
