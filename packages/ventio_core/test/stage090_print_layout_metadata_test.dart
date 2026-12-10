import 'package:test/test.dart';
import 'package:ventio_core/ventio_core.dart';

FieldDefinition _field(
  String name, {
  String type = 'text',
  ChildDocTypeDefinition? child,
}) =>
    FieldDefinition(
      name: name,
      type: type,
      required: false,
      label: name,
      labelKey: 'ventio.$name',
      maxLength: null,
      enumValues: const [],
      referenceTo: null,
      childDocType: child,
    );

DocTypeDefinition _source() {
  final child = ChildDocTypeDefinition(
    name: 'Line',
    label: 'Line',
    labelKey: 'ventio.line',
    fields: [
      _field('description'),
      _field('quantity', type: 'integer'),
    ],
  );
  return DocTypeDefinition(
    name: 'Invoice',
    moduleId: 'com.example.billing',
    schemaVersion: 1,
    kind: 'transaction',
    label: 'Invoice',
    labelKey: 'ventio.invoice',
    operations: const [],
    permissions: const {},
    fields: [
      _field('customer'),
      _field('secret'),
      _field('lines', type: 'table', child: child),
    ],
    listColumns: const [],
    formFields: const [],
    detailFields: const [],
    pageTitle: 'Invoice',
    pageTitleKey: 'ventio.invoice',
  );
}

Map<String, dynamic> _layout({List<Object?>? blocks}) => {
      'id': 'invoice_print',
      'version': 1,
      'docType': 'Invoice',
      'label': 'Invoice',
      'labelKey': 'extension.com_example_billing.print.invoice_print',
      'pageSize': 'a4',
      'orientation': 'landscape',
      'header': 'Invoice',
      'footer': 'Private local document',
      'blocks': blocks ??
          [
            {'type': 'text', 'text': 'Résumé'},
            {'type': 'field', 'field': 'customer'},
            {
              'type': 'table',
              'field': 'lines',
              'columns': ['description', 'quantity'],
            },
            {'type': 'page_break'},
          ],
    };

void main() {
  final source = _source();
  const readable = {'customer', 'lines', 'lines.description', 'lines.quantity'};

  test('S090 layout metadata versions and round-trips', () {
    final layout = PrintFormatDefinition.fromJson(
      _layout(),
      moduleId: source.moduleId,
      docTypes: [source],
      permittedFields: readable,
    );
    final roundTrip = PrintFormatDefinition.fromJson(
      layout.toJson(),
      moduleId: source.moduleId,
      docTypes: [source],
      permittedFields: readable,
    );
    expect(roundTrip.version, PrintFormatDefinition.currentVersion);
    expect(roundTrip.header, 'Invoice');
    expect(roundTrip.footer, 'Private local document');
    final legacyJson = _layout()
      ..remove('version')
      ..remove('header')
      ..remove('footer');
    final legacy = PrintFormatDefinition.fromJson(
      legacyJson,
      moduleId: source.moduleId,
      docTypes: [source],
      permittedFields: readable,
    );
    expect(legacy.version, PrintFormatDefinition.currentVersion);
  });

  test('S090 authorized preview preserves text and child column order', () {
    final layout = PrintFormatDefinition.fromJson(
      _layout(),
      moduleId: source.moduleId,
      docTypes: [source],
      permittedFields: readable,
    );
    final preview = layout.preview({
      'customer': 'Zoë',
      'lines': [
        {'description': 'Café equipment', 'quantity': 2},
      ],
    });
    expect(preview.pageSize, 'a4');
    expect(preview.orientation, 'landscape');
    expect((preview.elements.first as PrintPreviewText).value, 'Résumé');
    expect((preview.elements[2] as PrintPreviewTable).rows.single, [
      'Café equipment',
      '2',
    ]);
    expect(preview.elements.last, isA<PrintPreviewPageBreak>());
  });

  test('S090 rejects missing or unauthorized fields and child columns', () {
    expect(
      () => PrintFormatDefinition.fromJson(
        _layout(
          blocks: [
            {'type': 'field', 'field': 'missing'},
          ],
        ),
        moduleId: source.moduleId,
        docTypes: [source],
        permittedFields: readable,
      ),
      throwsA(
        isA<ContractError>().having(
          (e) => e.code,
          'code',
          'INVALID_PRINT_FORMAT',
        ),
      ),
    );
    expect(
      () => PrintFormatDefinition.fromJson(
        _layout(
          blocks: [
            {'type': 'field', 'field': 'secret'},
          ],
        ),
        moduleId: source.moduleId,
        docTypes: [source],
        permittedFields: readable,
      ),
      throwsA(
        isA<ContractError>().having(
          (e) => e.code,
          'code',
          'INVALID_PRINT_FORMAT',
        ),
      ),
    );
    expect(
      () => PrintFormatDefinition.fromJson(
        _layout(
          blocks: [
            {
              'type': 'table',
              'field': 'lines',
              'columns': ['unauthorized'],
            },
          ],
        ),
        moduleId: source.moduleId,
        docTypes: [source],
        permittedFields: readable,
      ),
      throwsA(
        isA<ContractError>().having(
          (e) => e.code,
          'code',
          'INVALID_PRINT_FORMAT',
        ),
      ),
    );
  });

  test(
    'S090 rejects unsafe metadata, unsupported versions and oversized text',
    () {
      for (final json in [
        {..._layout(), 'script': 'run()'},
        {..._layout(), 'version': PrintFormatDefinition.currentVersion + 1},
        _layout(
          blocks: [
            {
              'type': 'text',
              'text': List.filled(
                PrintFormatDefinition.maxTextLength + 1,
                'x',
              ).join(),
            },
          ],
        ),
      ]) {
        expect(
          () => PrintFormatDefinition.fromJson(
            json,
            moduleId: source.moduleId,
            docTypes: [source],
            permittedFields: readable,
          ),
          throwsA(
            isA<ContractError>().having(
              (e) => e.code,
              'code',
              'INVALID_PRINT_FORMAT',
            ),
          ),
        );
      }
    },
  );

  test(
    'S090 preview fails closed when the authorized projection is incomplete',
    () {
      final layout = PrintFormatDefinition.fromJson(
        _layout(),
        moduleId: source.moduleId,
        docTypes: [source],
        permittedFields: readable,
      );
      expect(
        () => layout.preview({'lines': []}),
        throwsA(
          isA<ContractError>().having(
            (e) => e.code,
            'code',
            'PRINT_PREVIEW_FIELD_MISSING',
          ),
        ),
      );
    },
  );
}
