import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ventio_native_client/src/application_runtime/print_format_renderer.dart';
import 'package:ventio_native_client/src/platform/applications/local_sample_report_service.dart';
import 'package:ventio_native_client/src/platform/applications/stage089_report_csv_export_service.dart';
import 'package:ventio_native_client/src/platform/applications/stage092_report_pdf_export.dart';
import 'package:ventio_native_client/src/platform/applications/stage092_pdf_file_service.dart';

void main() {
  test('renders bounded authorized detail rows as a local PDF', () async {
    final result = LocalSampleReportResult(
      moduleId: 'inventory',
      packageVersion: '1.2.0',
      reportId: 'stock',
      rowCount: 2,
      appliedFilters: const {'warehouse': 'north'},
      rows: [
        LocalSampleReportRow(recordId: 'internal-id-1', values: const {'sku': 'A-1'}),
        LocalSampleReportRow(recordId: 'internal-id-2', values: const {'sku': 'B-2'}),
      ],
    );
    final bytes = await buildAuthorizedReportPdf(
      title: 'Stock report',
      result: result,
      columns: const [LocalReportCsvColumn.detailField(fieldName: 'sku', label: 'SKU')],
      useSystemFonts: false,
    );

    expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
    expect(bytes.length, lessThan(10 * 1024 * 1024));
  });

  test('rejects report columns that do not match the authorized result', () async {
    final result = LocalSampleReportResult(
      moduleId: 'inventory',
      packageVersion: '1.2.0',
      reportId: 'stock',
      rowCount: 1,
      rows: [LocalSampleReportRow(recordId: 'internal-id', values: const {'sku': 'A-1'})],
    );
    await expectLater(
      buildAuthorizedReportPdf(
        title: 'Stock report',
        result: result,
        columns: const [LocalReportCsvColumn.detailField(fieldName: 'salary', label: 'Salary')],
        useSystemFonts: false,
      ),
      throwsFormatException,
    );
  });

  test('supports an empty authorized detail report with its header shape', () async {
    final result = LocalSampleReportResult(
      moduleId: 'inventory',
      packageVersion: '1.2.0',
      reportId: 'stock',
      rowCount: 0,
    );
    final bytes = await buildAuthorizedReportPdf(
      title: 'Empty stock report',
      result: result,
      columns: const [
        LocalReportCsvColumn.detailField(fieldName: 'sku', label: 'SKU'),
      ],
      useSystemFonts: false,
    );

    expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
    expect(latin1.decode(bytes, allowInvalid: true), contains('%%EOF'));
  });

  test('bounds and paginates long authorized detail tables', () async {
    final longCell = List.filled(120, 'x').join();
    final result = LocalSampleReportResult(
      moduleId: 'inventory',
      packageVersion: '1.2.0',
      reportId: 'stock',
      rowCount: 500,
      rows: [
        for (var index = 0; index < 500; index++)
          LocalSampleReportRow(
            recordId: 'row-$index',
            values: {'sku': '$index-$longCell'},
          ),
      ],
    );
    final bytes = await buildAuthorizedReportPdf(
      title: 'Long stock report',
      result: result,
      columns: const [
        LocalReportCsvColumn.detailField(fieldName: 'sku', label: 'SKU'),
      ],
      useSystemFonts: false,
    );
    final pageObjects = RegExp(r'/Type\s*/Page\b')
        .allMatches(latin1.decode(bytes, allowInvalid: true))
        .length;

    expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
    expect(pageObjects, greaterThan(1));
    expect(pageObjects, lessThanOrEqualTo(100));
  });

  test('parsed multi-page output repeats headers and excludes unselected fields', () async {
    final result = LocalSampleReportResult(
      moduleId: 'inventory',
      packageVersion: '1.2.0',
      reportId: 'stock',
      rowCount: 60,
      rows: [
        for (var index = 0; index < 60; index++)
          LocalSampleReportRow(
            recordId: 'row-$index',
            values: {
              'sku': 'SKU-$index',
              'privateNote': 'private-note-$index',
            },
          ),
      ],
    );
    final bytes = await buildAuthorizedReportPdf(
      title: 'Authorized stock report',
      result: result,
      columns: const [
        LocalReportCsvColumn.detailField(fieldName: 'sku', label: 'SKU'),
      ],
    );

    final pages = await _extractPdfPagesWithPoppler(bytes);
    if (pages == null) {
      // These parsed-PDF assertions require the system `pdftotext` utility.
      // They remain source-defined for an environment that provides Poppler.
      return;
    }
    expect(pages.length, greaterThan(1));
    expect(pages.every((page) => page.contains('SKU')), isTrue);
    expect(pages.join('\n'), contains('SKU-59'));
    expect(pages.join('\n'), isNot(contains('private-note-')));
  });

  test('parsed PDF text preserves authorized Unicode values when fonts exist', () async {
    final result = LocalSampleReportResult(
      moduleId: 'inventory',
      packageVersion: '1.2.0',
      reportId: 'stock',
      rowCount: 1,
      rows: [
        LocalSampleReportRow(
          recordId: 'row-1',
          values: const {'sku': 'مخزون-42'},
        ),
      ],
    );
    final bytes = await buildAuthorizedReportPdf(
      title: 'Stock report',
      result: result,
      columns: const [
        LocalReportCsvColumn.detailField(fieldName: 'sku', label: 'SKU'),
      ],
    );

    final pages = await _extractPdfPagesWithPoppler(bytes);
    if (pages == null) return;
    expect(pages.join('\n'), contains('مخزون-42'));
  });

  test('rejects Unicode output when an approved font is unavailable', () async {
    final result = LocalSampleReportResult(
      moduleId: 'inventory',
      packageVersion: '1.2.0',
      reportId: 'stock',
      rowCount: 1,
      rows: [LocalSampleReportRow(recordId: 'internal-id', values: const {'sku': 'مخزون'})],
    );
    await expectLater(
      buildAuthorizedReportPdf(
        title: 'Stock report',
        result: result,
        columns: const [LocalReportCsvColumn.detailField(fieldName: 'sku', label: 'SKU')],
        useSystemFonts: false,
      ),
      throwsA(isA<FormatException>().having((error) => error.message, 'message', 'PDF_FONT_UNAVAILABLE')),
    );
  });

  test('does not pick or publish a PDF after session and scope context drift', () async {
    final session = Object();
    final changedSession = Object();
    final initial = LocalReportCsvExportContext(
      sessionIdentity: session,
      moduleId: 'inventory',
      scopeIdentity: 'scope-one',
      packageVersion: '1.2.0',
      reportId: 'stock',
      reportMetadataIdentity: 'metadata-one',
      resolvedFilters: const {'warehouse': 'north'},
    );
    final changed = LocalReportCsvExportContext(
      sessionIdentity: changedSession,
      moduleId: 'inventory',
      scopeIdentity: 'scope-two',
      packageVersion: '1.2.0',
      reportId: 'stock',
      reportMetadataIdentity: 'metadata-one',
      resolvedFilters: const {'warehouse': 'north'},
    );
    var pickedDestination = false;

    await expectLater(
      const LocalReportPdfExportWorkflow().export(
        title: 'Stock report',
        initialContext: initial,
        readCurrentContext: () async => changed,
        pickDestination: () async {
          pickedDestination = true;
          return null;
        },
        loadAuthorizedResult: () async => throw StateError('must not load'),
        columns: const [LocalReportCsvColumn.aggregate(aggregateId: 'count', label: 'Count')],
      ),
      throwsA(isA<LocalReportCsvExportContextChanged>()),
    );
    expect(pickedDestination, isFalse);
  });

  test('does not publish after the authorized report rows change during staging', () async {
    final directory = await Directory.systemTemp.createTemp('ventio-pdf-reauth-');
    try {
      final session = Object();
      final context = LocalReportCsvExportContext(
        sessionIdentity: session,
        moduleId: 'inventory',
        scopeIdentity: 'scope-one',
        packageVersion: '1.2.0',
        reportId: 'stock',
        reportMetadataIdentity: 'metadata-one',
        resolvedFilters: const {'warehouse': 'north'},
      );
      LocalSampleReportResult result(String sku) => LocalSampleReportResult(
        moduleId: 'inventory',
        packageVersion: '1.2.0',
        reportId: 'stock',
        rowCount: 1,
        appliedFilters: const {'warehouse': 'north'},
        rows: [LocalSampleReportRow(recordId: 'row-1', values: {'sku': sku})],
      );
      var loadCount = 0;
      var publisherInvoked = false;
      final workflow = LocalReportPdfExportWorkflow(
        pdfFiles: Stage092PdfFileService(
          publisher: (_, _) async {
            publisherInvoked = true;
            fail('changed report data must not be published');
          },
        ),
      );

      await expectLater(
        workflow.export(
          title: 'Stock report',
          initialContext: context,
          readCurrentContext: () async => context,
          pickDestination: () async => File('${directory.path}/stock.pdf'),
          loadAuthorizedResult: () async =>
              result(++loadCount == 1 ? 'A-1' : 'A-2'),
          columns: const [
            LocalReportCsvColumn.detailField(fieldName: 'sku', label: 'SKU'),
          ],
        ),
        throwsA(isA<LocalReportCsvExportContextChanged>()),
      );

      expect(loadCount, 2);
      expect(publisherInvoked, isFalse);
      expect(directory.listSync(), isEmpty);
    } finally {
      await directory.delete(recursive: true);
    }
  });
}

/// Parses page text with Poppler when it is available on the host. This keeps
/// extraction out of production code and avoids adding a PDF-parser dependency.
/// Returns null on hosts without the optional system utility.
Future<List<String>?> _extractPdfPagesWithPoppler(List<int> bytes) async {
  if (!Platform.isLinux) return null;
  final Process process;
  try {
    process = await Process.start('pdftotext', ['-layout', '-', '-']);
  } on ProcessException {
    return null;
  }
  final output = process.stdout.transform(utf8.decoder).join();
  final errors = process.stderr.transform(utf8.decoder).join();
  process.stdin.add(bytes);
  await process.stdin.close();
  final exitCode = await process.exitCode;
  if (exitCode != 0) {
    throw StateError('pdftotext failed with exit code $exitCode: ${await errors}');
  }
  return (await output)
      .split('\f')
      .where((page) => page.trim().isNotEmpty)
      .toList(growable: false);
}
