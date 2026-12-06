import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:ventio_core/ventio_core.dart';

import '../application_manager/host_extension_packages.dart';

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
    if (value is String && value.runes.any((rune) => rune > 0x7f)) return true;
    if (value is Iterable && _containsNonAscii(value.cast<Object?>())) return true;
    if (value is Map && _containsNonAscii(value.values.cast<Object?>())) return true;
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
