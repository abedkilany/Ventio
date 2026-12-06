import 'package:flutter_test/flutter_test.dart';
import 'package:ventio_native_client/src/application_runtime/print_format_renderer.dart';
import 'package:ventio_native_client/src/platform/applications/local_sample_report_service.dart';
import 'package:ventio_native_client/src/platform/applications/stage089_report_csv_export_service.dart';
import 'package:ventio_native_client/src/platform/applications/stage092_report_pdf_export.dart';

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
}
