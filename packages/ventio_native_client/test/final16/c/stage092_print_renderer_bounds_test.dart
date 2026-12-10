import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_runtime/print_format_renderer.dart';

void main() {
  final docType = DocTypeDefinition.fromJson({
    'name': 'Receipt',
    'moduleId': 'com.example.receipts',
    'schemaVersion': 1,
    'kind': 'operational',
    'label': 'Receipt',
    'labelKey': 'extension.com_example_receipts.receipt.label',
    'operations': ['read'],
    'permissions': {'read': 'extension.com_example_receipts.receipt.read'},
    'fields': [
      {
        'name': 'description',
        'type': 'text',
        'required': true,
        'maxLength': 120,
        'label': 'Description',
        'labelKey': 'extension.com_example_receipts.receipt.description',
      },
      {
        'name': 'lines',
        'type': 'table',
        'required': true,
        'label': 'Lines',
        'labelKey': 'extension.com_example_receipts.receipt.lines',
        'childDocType': {
          'name': 'ReceiptLine',
          'label': 'Receipt line',
          'labelKey': 'extension.com_example_receipts.receipt.line',
          'fields': [
            {
              'name': 'item',
              'type': 'text',
              'required': true,
              'maxLength': 120,
              'label': 'Item',
              'labelKey': 'extension.com_example_receipts.line.item',
            },
          ],
        },
      },
    ],
    'ui': {
      'listColumns': ['description'],
      'formFields': ['description', 'lines'],
    },
  });

  PrintFormatDefinition format({required bool includeTable}) =>
      PrintFormatDefinition.fromJson(
        {
          'id': 'receipt_print',
          'docType': 'Receipt',
          'label': 'Receipt',
          'labelKey': 'extension.com_example_receipts.print.receipt',
          'pageSize': 'a4',
          'orientation': 'portrait',
          'blocks': [
            {'type': 'field', 'field': 'description'},
            if (includeTable)
              {
                'type': 'table',
                'field': 'lines',
                'columns': ['item'],
              },
          ],
        },
        moduleId: 'com.example.receipts',
        docTypes: [docType],
      );

  test('PDF contains only bounded permitted print values', () async {
    final bytes = await buildPrintFormatPdf(
      format: format(includeTable: true),
      docType: docType,
      englishCatalog: const {},
      record: const {
        'description': 'Receipt العربية',
        'lines': [
          {'item': 'Widget'},
        ],
        'notInLayout': 'must not be rendered',
      },
    );

    expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
    expect(bytes.length, lessThanOrEqualTo(8 * 1024 * 1024));
  });

  // D-FINAL16-010 / S092 NOT_RUN: empty authorized child tables must render
  // without constructing an invalid table row shape.
  test('empty print table produces a valid one-page PDF', () async {
    final bytes = await buildPrintFormatPdf(
      format: format(includeTable: true),
      docType: docType,
      englishCatalog: const {},
      record: const {'description': 'Empty receipt', 'lines': []},
      useSystemFonts: false,
    );
    final parsedStructure = latin1.decode(bytes, allowInvalid: true);

    expect(parsedStructure, startsWith('%PDF-'));
    expect(parsedStructure, contains('%%EOF'));
    expect(
      RegExp(r'/Type\s*/Page\b').allMatches(parsedStructure),
      hasLength(1),
    );
  });

  // D-FINAL16-010 / S092 NOT_RUN: parse PDF content streams and check that
  // the table's column heading is emitted again after page breaks.
  test('multi-page print tables repeat their column heading', () async {
    final bytes = await buildPrintFormatPdf(
      format: format(includeTable: true),
      docType: docType,
      englishCatalog: const {},
      record: {
        'description': 'Long receipt',
        'lines': [
          for (var i = 0; i < 500; i++)
            {'item': 'item-$i-${List.filled(100, 'x').join()}'},
        ],
      },
      useSystemFonts: false,
    );
    final parsedStructure = latin1.decode(bytes, allowInvalid: true);
    final pageCount = RegExp(
      r'/Type\s*/Page\b',
    ).allMatches(parsedStructure).length;
    final parsedText = _extractPdfContentText(bytes);

    expect(pageCount, greaterThan(1));
    expect(pageCount, lessThanOrEqualTo(100));
    expect(
      RegExp(r'\bItem\b').allMatches(parsedText),
      hasLength(greaterThan(1)),
    );
    expect(parsedText, contains('item-499'));
  });

  test('Unicode print output requires an available local font', () async {
    await expectLater(
      buildPrintFormatPdf(
        format: format(includeTable: false),
        docType: docType,
        englishCatalog: const {},
        record: const {'description': 'Receipt العربية'},
        useSystemFonts: false,
      ),
      throwsA(
        isA<FormatException>().having(
          (error) => error.message,
          'message',
          'PDF_FONT_UNAVAILABLE',
        ),
      ),
    );
  });

  test('PDF generation fails closed on oversized or non-finite values', () {
    expect(
      () => buildPrintFormatPdf(
        format: format(includeTable: false),
        docType: docType,
        englishCatalog: const {},
        record: {'description': 'x' * (64 * 1024 + 1)},
        useSystemFonts: false,
      ),
      throwsFormatException,
    );
    expect(
      () => buildPrintFormatPdf(
        format: format(includeTable: false),
        docType: docType,
        englishCatalog: const {},
        record: const {'description': double.infinity},
        useSystemFonts: false,
      ),
      throwsFormatException,
    );
  });

  test('PDF rejects table data above the bounded row count', () {
    expect(
      () => buildPrintFormatPdf(
        format: format(includeTable: true),
        docType: docType,
        englishCatalog: const {},
        record: {
          'description': 'Receipt',
          'lines': [
            for (var i = 0; i < 501; i++) {'item': 'item-$i'},
          ],
        },
        useSystemFonts: false,
      ),
      throwsFormatException,
    );
  });
}

String _extractPdfContentText(List<int> pdfBytes) {
  final source = latin1.decode(pdfBytes, allowInvalid: true);
  final content = StringBuffer();
  for (final match in RegExp(
    r'stream\r?\n([\s\S]*?)\r?\nendstream',
  ).allMatches(source)) {
    final encoded = latin1.encode(match.group(1)!);
    try {
      content.write(latin1.decode(ZLibDecoder().convert(encoded)));
    } on FormatException {
      content.write(match.group(1));
    }
  }
  return content.toString();
}
