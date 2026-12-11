import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:ventio_core/ventio_core.dart';

import '../application_manager/host_extension_packages.dart';
import '../platform/applications/local_sample_report_service.dart';
import '../platform/applications/stage089_report_csv_export_service.dart';
import 'stage086_report_chart.dart';

Future<(pw.Font, pw.Font)?>? _systemFontCache;

/// Accepts only the exact Host response for a single record and approved
/// package. Callers must obtain [page] with the authenticated exact-record API.
Map<String, dynamic> verifiedHostPrintValues({
  required HostExtensionRecordPage page,
  required String recordId,
  required int minimumRevision,
  required String approvedPackageDigest,
  required Iterable<String> requiredFields,
  required bool fieldPermissionsDeclared,
}) {
  if (page.packageSha256 != approvedPackageDigest ||
      page.records.length != 1 ||
      page.hasMore ||
      page.records.single.recordId != recordId ||
      page.records.single.revision < minimumRevision ||
      (fieldPermissionsDeclared && page.readableFields == null) ||
      (page.readableFields != null &&
          requiredFields.any(
            (field) => !page.readableFields!.contains(field),
          ))) {
    throw const HostPackageTransportException(
      'HOST_PRINT_AUTHORIZATION_FAILED',
    );
  }
  return Map.unmodifiable(page.records.single.values);
}

/// Renders only validated, data-only print metadata and an authorized record.
/// The renderer has no API for HTML, scripts, expressions, or arbitrary assets.
Future<List<int>> buildPrintFormatPdf({
  required PrintFormatDefinition format,
  required DocTypeDefinition docType,
  required Map<String, String> englishCatalog,
  required Map<String, dynamic> record,
  bool useSystemFonts = true,
}) async {
  if (format.docType != docType.name) {
    throw const FormatException(
      'Print format and record DocType do not match.',
    );
  }
  _validatePrintData(record);
  final fields = {for (final field in docType.fields) field.name: field};
  final page =
      (format.pageSize == 'letter' ? PdfPageFormat.letter : PdfPageFormat.a4)
          .copyWith(
            marginLeft: 36,
            marginTop: 36,
            marginRight: 36,
            marginBottom: 36,
          );
  final pageFormat = format.orientation == 'landscape'
      ? page.landscape
      : page.portrait;
  if (!useSystemFonts &&
      _containsNonAscii(<Object?>[
        format.label,
        format.header,
        format.footer,
        for (final block in format.blocks) block.text,
        ...record.values,
      ])) {
    throw const FormatException('PDF_FONT_UNAVAILABLE');
  }
  final fonts = useSystemFonts ? await _loadSystemFonts() : null;
  final content = <pw.Widget>[
    pw.Text(
      englishCatalog[format.labelKey] ?? format.label,
      style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold),
    ),
    pw.SizedBox(height: 18),
  ];
  for (final block in format.blocks) {
    if (block.type == 'page_break') {
      content.add(pw.NewPage());
      continue;
    }
    final field = fields[block.field];
    if (field == null) {
      throw const FormatException('Print format references an unknown field.');
    }
    if (!record.containsKey(field.name)) {
      throw FormatException(
        'The authorized Host response omitted ${field.name}.',
      );
    }
    if (block.type == 'field') {
      content.add(
        _fieldValue(
          englishCatalog[field.labelKey] ?? field.label,
          record[field.name],
        ),
      );
      content.add(pw.SizedBox(height: 8));
      continue;
    }
    final rows = record[field.name];
    if (rows is! List || rows.length > 500 || field.childDocType == null) {
      throw const FormatException(
        'The authorized table value is invalid or too large.',
      );
    }
    final childFields = {
      for (final childField in field.childDocType!.fields)
        childField.name: childField,
    };
    final columns = block.columns
        .map((name) {
          final child = childFields[name];
          if (child == null) {
            throw const FormatException(
              'Print table references an unknown child field.',
            );
          }
          return child;
        })
        .toList(growable: false);
    content.add(
      pw.Table(
        border: pw.TableBorder.all(color: PdfColors.grey600, width: .5),
        children: [
          pw.TableRow(
            repeat: true,
            decoration: const pw.BoxDecoration(color: PdfColors.grey300),
            children: columns
                .map(
                  (column) => _cell(
                    englishCatalog[column.labelKey] ?? column.label,
                    bold: true,
                  ),
                )
                .toList(growable: false),
          ),
          for (final rawRow in rows)
            if (rawRow is Map<String, dynamic>)
              pw.TableRow(
                children: columns
                    .map((column) {
                      if (!rawRow.containsKey(column.name)) {
                        throw FormatException(
                          'The authorized Host response omitted ${column.name}.',
                        );
                      }
                      return _cell(_displayValue(rawRow[column.name]));
                    })
                    .toList(growable: false),
              )
            else
              throw const FormatException(
                'A print table row is not an object.',
              ),
        ],
      ),
    );
    content.add(pw.SizedBox(height: 12));
  }
  final document = pw.Document(
    theme: fonts == null
        ? null
        : pw.ThemeData.withFont(
            base: fonts.$1,
            bold: fonts.$1,
            italic: fonts.$1,
            boldItalic: fonts.$1,
            fontFallback: [fonts.$2],
          ),
  );
  document.addPage(
    pw.MultiPage(pageFormat: pageFormat, maxPages: 100, build: (_) => content),
  );
  return document.save();
}

/// Returns every top-level and child field that the renderer can read from
/// an authorized print snapshot. Child paths are explicit so a parent table
/// grant cannot silently expose protected child columns.
Set<String> requiredPrintFormatFields(PrintFormatDefinition format) {
  final required = <String>{};
  for (final block in format.blocks) {
    final field = block.field;
    if (field == null) continue;
    required.add(field);
    if (block.type == 'table') {
      required.addAll(block.columns.map((column) => '$field.$column'));
    }
  }
  return Set.unmodifiable(required);
}

/// Renders an already authorized, bounded local report snapshot. The input is
/// the S085 result contract; this function has no database or raw-record API.
Future<List<int>> buildAuthorizedReportPdf({
  required String title,
  required LocalSampleReportResult result,
  required List<LocalReportCsvColumn> columns,
  ExtensionBundle? chartBundle,
  String? barChartId,
  bool useSystemFonts = true,
}) async {
  if (title.trim().isEmpty ||
      title.length > 160 ||
      result.rowCount < 0 ||
      result.rowCount > 1000 ||
      columns.isEmpty ||
      columns.length > 9) {
    throw const FormatException('The authorized report is outside PDF bounds.');
  }
  Stage086ReportChartDefinition? chart;
  Stage086ChartProjection? chartProjection;
  if (barChartId != null) {
    if (chartBundle == null) {
      throw const FormatException('Report chart metadata is unavailable.');
    }
    chart = Stage086ReportChartDefinition.fromInstalledMetadata(
      bundle: chartBundle, reportId: result.reportId, chartId: barChartId,
    );
    if (chart == null || chart.type != Stage086ChartType.bar) {
      throw const FormatException('The configured bar chart is unavailable.');
    }
    chartProjection = Stage086ChartProjection.project(
      bundle: chartBundle, definition: chart, result: result,
    );
    if (chartProjection.status != Stage086ChartStatus.ready) {
      throw const FormatException('The authorized chart data is unavailable.');
    }
  }
  final analyticsRows = authorizedAnalyticsExportRows(result);
  final detail = columns.any((column) => column.isDetailField);
  final List<List<String>> rows;
  if (analyticsRows != null) {
    if (analyticsRows.length >
        LocalReportCsvExportService.maximumRows + 1) {
      throw const FormatException(
        'The authorized analytics output exceeds the PDF row bound.',
      );
    }
    rows = [
      for (final row in analyticsRows)
        [
          for (final value in row)
            if (value is AggregateDecimal)
              exactReportDecimalText(value)
            else
              _reportPdfCell(value),
        ],
    ];
  } else if (detail) {
    final names = columns.map((column) => column.fieldName).toList();
    if (columns.any((column) => !column.isDetailField) ||
        names.any((name) => name == null || name.isEmpty) ||
        names.toSet().length != names.length ||
        result.groups.isNotEmpty ||
        result.rows.length != result.rowCount ||
        result.rows.any(
          (row) => names.any((name) => !row.values.containsKey(name)),
        )) {
      throw const FormatException(
        'The authorized detail result does not match its columns.',
      );
    }
    rows = [
      columns.map((column) => column.label).toList(growable: false),
      for (final row in result.rows)
        [for (final name in names) _reportPdfCell(row.values[name])],
    ];
  } else {
    final groupColumns = columns.where((column) => column.isGroupKey).length;
    final aggregateIds = columns
        .where((column) => !column.isGroupKey)
        .map((column) => column.aggregateId)
        .toList(growable: false);
    if (groupColumns > 1 ||
        aggregateIds.isEmpty ||
        aggregateIds.any((id) => id == null || id.isEmpty) ||
        aggregateIds.toSet().length != aggregateIds.length ||
        result.groups.length > 1000 ||
        (groupColumns == 0 && result.groups.length != 1) ||
        (groupColumns == 1 &&
            (result.groups.length > result.rowCount ||
                (result.rowCount == 0) != result.groups.isEmpty))) {
      throw const FormatException(
        'The authorized summary result does not match its columns.',
      );
    }
    for (final group in result.groups) {
      if (group.aggregates.keys.toSet().length != aggregateIds.length ||
          !group.aggregates.keys.toSet().containsAll(
            aggregateIds.cast<String>(),
          )) {
        throw const FormatException(
          'The authorized summary result has an invalid aggregate shape.',
        );
      }
    }
    rows = [
      columns.map((column) => column.label).toList(growable: false),
      for (final group in result.groups)
        [
          for (final column in columns)
            _reportPdfCell(
              column.isGroupKey
                  ? group.key
                  : group.aggregates[column.aggregateId],
            ),
        ],
    ];
  }
  if (rows.any((row) => row.any((cell) => cell.length > 2048))) {
    throw const FormatException(
      'An authorized report cell exceeds the PDF text bound.',
    );
  }
  final filterCells = result.appliedFilters.entries
      .map((filter) => _reportPdfCell(filter.value))
      .toList(growable: false);
  if (filterCells.any((cell) => cell.length > 2048)) {
    throw const FormatException(
      'An authorized report filter exceeds the PDF text bound.',
    );
  }
  if (!useSystemFonts &&
      _containsNonAscii(<Object?>[
        title,
        ...filterCells,
        ...rows.expand((row) => row),
        if (chart != null) chart.title,
        if (chartProjection != null)
          ...chartProjection.points.map((point) => point.label),
      ])) {
    throw const FormatException('PDF_FONT_UNAVAILABLE');
  }
  final fonts = useSystemFonts ? await _loadSystemFonts() : null;
  final document = pw.Document(
    theme: fonts == null
        ? null
        : pw.ThemeData.withFont(
            base: fonts.$1,
            bold: fonts.$1,
            italic: fonts.$1,
            boldItalic: fonts.$1,
            fontFallback: [fonts.$2],
          ),
  );
  const rowsPerTable = 25;
  final content = <pw.Widget>[
    pw.Text(
      title,
      style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold),
    ),
    pw.Text('${result.rowCount} records'),
    for (var index = 0; index < result.appliedFilters.length; index++)
      pw.Text(
        '${result.appliedFilters.keys.elementAt(index)}: ${filterCells[index]}',
      ),
    pw.SizedBox(height: 12),
  ];
  if (chart != null && chartProjection != null) {
    final points = chartProjection.points;
    var largest = 0.0;
    for (final point in points) {
      if (point.value.abs() > largest) largest = point.value.abs();
    }
    content.add(pw.Text(chart.title,
      style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold)));
    if (chart.yAxisLabel != null) content.add(pw.Text(chart.yAxisLabel!));
    for (final point in points) {
      final extent = largest == 0 ? 0.0 : 100 * point.value.abs() / largest;
      content.add(pw.Padding(
        padding: const pw.EdgeInsets.symmetric(vertical: 5),
        child: pw.Row(children: [
          pw.SizedBox(width: 110, child: pw.Text(point.label)),
          pw.SizedBox(width: 100, child: pw.Align(
            alignment: pw.Alignment.centerRight,
            child: pw.Container(height: 12,
              width: point.value < 0 ? extent : 0,
              color: PdfColors.blue700),
          )),
          pw.Container(width: 1, height: 16, color: PdfColors.grey700),
          pw.SizedBox(width: 100, child: pw.Align(
            alignment: pw.Alignment.centerLeft,
            child: pw.Container(height: 12,
              width: point.value > 0 ? extent : 0,
              color: PdfColors.blue700),
          )),
          pw.SizedBox(width: 8),
          pw.Expanded(child: pw.Text(_reportPdfCell(point.sourceValue))),
        ]),
      ));
    }
    if (chart.xAxisLabel != null) content.add(pw.Text(chart.xAxisLabel!));
  }
  final dataRows = barChartId == null
      ? rows.skip(1).toList(growable: false)
      : const <List<String>>[];
  if (barChartId == null && dataRows.isEmpty) {
    content.add(
      pw.Table(
        border: pw.TableBorder.all(color: PdfColors.grey600, width: .5),
        children: [
          pw.TableRow(
            repeat: true,
            decoration: const pw.BoxDecoration(color: PdfColors.grey300),
            children: [for (final cell in rows.first) _cell(cell, bold: true)],
          ),
        ],
      ),
    );
  }
  for (var start = 0; start < dataRows.length; start += rowsPerTable) {
    if (start > 0) content.add(pw.NewPage());
    final slice = dataRows.skip(start).take(rowsPerTable);
    content.add(
      pw.Table(
        border: pw.TableBorder.all(color: PdfColors.grey600, width: .5),
        children: [
          pw.TableRow(
            repeat: true,
            decoration: const pw.BoxDecoration(color: PdfColors.grey300),
            children: [for (final cell in rows.first) _cell(cell, bold: true)],
          ),
          for (final row in slice)
            pw.TableRow(children: [for (final cell in row) _cell(cell)]),
        ],
      ),
    );
  }
  document.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      maxPages: 100,
      build: (_) => content,
    ),
  );
  return document.save();
}

String _reportPdfCell(Object? value) {
  if (value == null) return '';
  if (value is String) return value;
  if (value is DateTime) return value.toIso8601String();
  if (value is bool || value is num || value is BigInt) return value.toString();
  if (value is AggregateDecimal) {
    var digits = value.coefficient.abs().toString().padLeft(
      value.scale + 1,
      '0',
    );
    if (value.scale == 0) return value.coefficient.toString();
    final split = digits.length - value.scale;
    final fraction = digits.substring(split).replaceFirst(RegExp(r'0+$'), '');
    return '${value.coefficient.isNegative ? '-' : ''}${digits.substring(0, split)}'
        '${fraction.isEmpty ? '' : '.$fraction'}';
  }
  if (value is MoneyAmount) {
    final decimal = AggregateDecimal(value.minorUnits, value.decimalScale);
    return '${_reportPdfCell(decimal)} ${value.currencyCode}';
  }
  throw const FormatException(
    'The authorized report contains an unsupported PDF cell.',
  );
}

Future<(pw.Font, pw.Font)?> _loadSystemFonts() =>
    _systemFontCache ??= _readSystemFonts();

Future<(pw.Font, pw.Font)?> _readSystemFonts() async {
  final candidates = Platform.isWindows
      ? [
          '${Platform.environment['WINDIR'] ?? r'C:\Windows'}\\Fonts\\segoeui.ttf',
          '${Platform.environment['WINDIR'] ?? r'C:\Windows'}\\Fonts\\arial.ttf',
        ]
      : Platform.isLinux
      ? const [
          '/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf',
          '/usr/share/fonts/truetype/liberation2/LiberationSans-Regular.ttf',
        ]
      : Platform.isMacOS
      ? const [
          '/System/Library/Fonts/Supplemental/Arial.ttf',
          '/System/Library/Fonts/Supplemental/Arial Unicode.ttf',
        ]
      : Platform.isAndroid
      ? const [
          '/system/fonts/Roboto-Regular.ttf',
          '/system/fonts/NotoSansArabic-Regular.ttf',
        ]
      : const <String>[];
  File? primary;
  for (final candidate in candidates) {
    final file = File(candidate);
    if (await file.exists()) {
      primary = file;
      break;
    }
  }
  if (primary == null) throw const FormatException('PDF_FONT_UNAVAILABLE');
  final font = pw.Font.ttf(ByteData.sublistView(await primary.readAsBytes()));
  final fallbackPath = Platform.isWindows
      ? '${Platform.environment['WINDIR'] ?? r'C:\Windows'}\\Fonts\\ARIALUNI.ttf'
      : null;
  final fallbackFile = fallbackPath == null ? null : File(fallbackPath);
  final fallback = fallbackFile != null && await fallbackFile.exists()
      ? pw.Font.ttf(ByteData.sublistView(await fallbackFile.readAsBytes()))
      : font;
  return (font, fallback);
}

bool _containsNonAscii(Iterable<Object?> values) {
  for (final value in values) {
    if (value is String && value.runes.any((rune) => rune > 0x7f)) {
      return true;
    }
    if (value is Iterable && _containsNonAscii(value.cast<Object?>())) {
      return true;
    }
    if (value is Map && _containsNonAscii(value.values.cast<Object?>())) {
      return true;
    }
  }
  return false;
}

pw.Widget _fieldValue(String label, Object? value) => pw.Row(
  crossAxisAlignment: pw.CrossAxisAlignment.start,
  children: [
    pw.SizedBox(
      width: 150,
      child: pw.Text(
        label,
        style: pw.TextStyle(fontWeight: pw.FontWeight.bold),
      ),
    ),
    pw.Expanded(child: pw.Text(_displayValue(value))),
  ],
);

pw.Widget _cell(String value, {bool bold = false}) => pw.Padding(
  padding: const pw.EdgeInsets.all(5),
  child: pw.Text(
    value,
    style: pw.TextStyle(
      fontSize: 9,
      fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
    ),
  ),
);

String _displayValue(Object? value) {
  if (value == null) return '';
  if (value is String || value is num || value is bool) return value.toString();
  return jsonEncode(value);
}

void _validatePrintData(Object? value) {
  const maxStringLength = 64 * 1024;
  const maxDepth = 32;
  const maxNodes = 10000;
  var visitedNodes = 0;
  final activeContainers = HashSet<Object>.identity();

  void visit(Object? current, int depth) {
    if (++visitedNodes > maxNodes || depth > maxDepth) {
      throw const FormatException('Print data exceeds renderer bounds.');
    }
    if (current == null || current is bool || current is int) return;
    if (current is double) {
      if (!current.isFinite) {
        throw const FormatException('Print data contains a non-finite number.');
      }
      return;
    }
    if (current is String) {
      if (current.length > maxStringLength) {
        throw const FormatException('Print text exceeds renderer bounds.');
      }
      return;
    }
    if (current is Map) {
      if (current.length > 1000 || !activeContainers.add(current)) {
        throw const FormatException('Print data exceeds renderer bounds.');
      }
      for (final entry in current.entries) {
        if (entry.key is! String) {
          throw const FormatException('Print data has an invalid object key.');
        }
        visit(entry.value, depth + 1);
      }
      activeContainers.remove(current);
      return;
    }
    if (current is Iterable) {
      if (current is List && current.length > 500 ||
          !activeContainers.add(current)) {
        throw const FormatException('Print data exceeds renderer bounds.');
      }
      for (final item in current) {
        visit(item, depth + 1);
      }
      activeContainers.remove(current);
      return;
    }
    if (current is num) {
      throw const FormatException('Print data contains an invalid number.');
    }
    throw const FormatException('Print data contains an unsupported value.');
  }

  visit(value, 0);
}
