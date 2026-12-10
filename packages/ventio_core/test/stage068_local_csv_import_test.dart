// S068 source-only local CSV contract tests. NOT_RUN pending Coordinator authorization.
import 'dart:convert';

import 'package:ventio_core/ventio_core.dart';

import 'support/wave2_cases.dart';
import 'support/wave2_fixtures.dart';

DocTypeDefinition _definition() =>
    ExtensionBundle.fromJson(w2BundleJson()).docTypes.single;

DocTypeDefinition _typedDefinition() {
  final source = w2BundleJson();
  final docType = (source['docTypes'] as List).single as Map<String, dynamic>;
  docType['fields'] = [
    {
      'name': 'name',
      'type': 'text',
      'required': true,
      'maxLength': 120,
      'label': 'Name',
      'labelKey': '$w2Label.name',
    },
    {
      'name': 'amount',
      'type': 'decimal',
      'precision': 2,
      'required': false,
      'label': 'Amount',
      'labelKey': '$w2Label.amount',
    },
    {
      'name': 'effectiveDate',
      'type': 'date',
      'required': false,
      'label': 'Effective date',
      'labelKey': '$w2Label.effective_date',
    },
    {
      'name': 'notes',
      'type': 'text',
      'required': false,
      'maxLength': 120,
      'label': 'Notes',
      'labelKey': '$w2Label.notes',
    },
  ];
  docType['ui'] = {
    'listColumns': ['name'],
    'formFields': ['name', 'amount', 'effectiveDate', 'notes'],
    'detailFields': ['name', 'amount', 'effectiveDate', 'notes'],
  };
  return DocTypeDefinition.fromJson(docType);
}

Future<void> main() async {
  final cases = W2Cases();

  await cases.run(
    'S068-CORE-01',
    'S068',
    'Strict UTF-8 bytes support BOM and selected delimiters',
    () {
      final rows = StructuredCsv.decodeUtf8Bytes([
        0xef,
        0xbb,
        0xbf,
        ...utf8.encode('id;Name\r\na;"Comma, value"'),
      ], delimiter: CsvImportDelimiter.semicolon);
      w2Equal(
          rows,
          [
            ['id', 'Name'],
            ['a', 'Comma, value'],
          ],
          'BOM or selected delimiter changed');
      w2Contract(
        () => StructuredCsv.decodeUtf8Bytes([
          0xff,
          0xfe,
        ], delimiter: CsvImportDelimiter.comma),
        code: 'INVALID_UTF8',
      );
    },
  );

  await cases.run(
    'S068-CORE-02',
    'S068',
    'Preview maps typed rows to deterministic create and update operations',
    () {
      final definition = _definition();
      final preview = previewLocalCsvImport(
        sourceBytes: utf8.encode(
          'id,Name\nnew-asset,New name\nexisting,Changed',
        ),
        delimiter: CsvImportDelimiter.comma,
        definition: definition,
        mapping: const {'Name': 'name'},
        recordIdHeader: 'id',
        matchMode: CsvImportMatchMode.createOrUpdateByRecordId,
        scopeIdentity: '{"branchId":"b","companyId":"c","organizationId":"o"}',
        writableFields: const {'name'},
        existingRecords: {
          'existing': CsvImportExistingRecord(
            recordId: 'existing',
            revision: 7,
            values: const {'name': 'Before'},
          ),
        },
      );
      w2Expect(preview.canApply, 'Valid preview rejected');
      w2Equal(
        preview.rows.map((row) => row.toJson()).toList(),
        [
          {
            'sourceRow': 2,
            'recordId': 'new-asset',
            'operation': 'create',
            'expectedRevision': null,
            'patchValues': {'name': 'New name'},
            'effectiveValues': {'name': 'New name'},
            'errors': [],
          },
          {
            'sourceRow': 3,
            'recordId': 'existing',
            'operation': 'update',
            'expectedRevision': 7,
            'patchValues': {'name': 'Changed'},
            'effectiveValues': {'name': 'Changed'},
            'errors': [],
          },
        ],
        'Preview did not preserve row IDs, operations or revisions',
      );
      final changedScope = previewLocalCsvImport(
        sourceBytes: preview.sourceBytes,
        delimiter: preview.delimiter,
        definition: definition,
        mapping: preview.mapping,
        recordIdHeader: preview.recordIdHeader,
        matchMode: preview.matchMode,
        scopeIdentity: 'other-scope',
        writableFields: preview.writableFields,
        existingRecords: {
          'existing': CsvImportExistingRecord(
            recordId: 'existing',
            revision: 7,
            values: const {'name': 'Before'},
          ),
        },
      );
      w2Expect(!preview.equivalentTo(changedScope), 'Scope change was ignored');
    },
  );

  await cases.run(
    'S068-CORE-03',
    'S068',
    'Duplicate IDs and invalid match outcomes reject every affected row',
    () {
      final definition = _definition();
      final duplicates = previewLocalCsvImport(
        sourceBytes: utf8.encode('id,Name\nsame,First\nsame,Second'),
        delimiter: CsvImportDelimiter.comma,
        definition: definition,
        mapping: const {'Name': 'name'},
        recordIdHeader: 'id',
        matchMode: CsvImportMatchMode.createOnly,
        scopeIdentity: 'scope',
        writableFields: const {'name'},
        existingRecords: const {},
      );
      w2Expect(!duplicates.canApply, 'Duplicate IDs were applyable');
      w2Expect(
        duplicates.rows.every(
          (row) => row.errors.contains('DUPLICATE_RECORD_ID'),
        ),
        'Duplicate source rows were not rejected consistently',
      );
      final updateMissing = previewLocalCsvImport(
        sourceBytes: utf8.encode('id,Name\nmissing,Value'),
        delimiter: CsvImportDelimiter.comma,
        definition: definition,
        mapping: const {'Name': 'name'},
        recordIdHeader: 'id',
        matchMode: CsvImportMatchMode.updateOnly,
        scopeIdentity: 'scope',
        writableFields: const {'name'},
        existingRecords: const {},
      );
      w2Expect(
        updateMissing.rows.single.errors.contains('RECORD_UNAVAILABLE'),
        'Missing update target did not produce a generic unavailable error',
      );
    },
  );

  await cases.run(
    'S068-CORE-04',
    'S068',
    'Create-only matching rejects existing IDs and unauthorized mappings',
    () {
      final definition = _definition();
      final existing = previewLocalCsvImport(
        sourceBytes: utf8.encode('id,Name\nasset-1,Changed'),
        delimiter: CsvImportDelimiter.comma,
        definition: definition,
        mapping: const {'Name': 'name'},
        recordIdHeader: 'id',
        matchMode: CsvImportMatchMode.createOnly,
        scopeIdentity: 'scope',
        writableFields: const {'name'},
        existingRecords: {
          'asset-1': CsvImportExistingRecord(
            recordId: 'asset-1',
            revision: 1,
            values: const {'name': 'Existing'},
          ),
        },
      );
      w2Expect(
        existing.rows.single.errors.contains('RECORD_ALREADY_EXISTS'),
        'Create-only mode accepted an existing ID',
      );
      w2Contract(
        () => previewLocalCsvImport(
          sourceBytes: utf8.encode('id,Secret\nasset-1,private'),
          delimiter: CsvImportDelimiter.comma,
          definition: definition,
          mapping: const {'Secret': 'secret'},
          recordIdHeader: 'id',
          matchMode: CsvImportMatchMode.createOnly,
          scopeIdentity: 'scope',
          writableFields: const {'name'},
          existingRecords: const {},
        ),
        code: 'IMPORT_FIELD_DENIED',
      );
    },
  );

  await cases.run(
    'S068-CORE-05',
    'S068',
    'Local import preserves non-ASCII text and quoted delimiters',
    () {
      final preview = previewLocalCsvImport(
        sourceBytes: utf8.encode('id,Name\nasset-unicode,"Zażółć, 東京"'),
        delimiter: CsvImportDelimiter.comma,
        definition: _definition(),
        mapping: const {'Name': 'name'},
        recordIdHeader: 'id',
        matchMode: CsvImportMatchMode.createOnly,
        scopeIdentity: 'scope',
        writableFields: const {'name'},
        existingRecords: const {},
      );
      w2Expect(preview.canApply, 'Unicode row was rejected');
      w2Equal(
        preview.rows.single.patchValues['name'],
        'Zażółć, 東京',
        'Unicode or quoted comma was changed',
      );
    },
  );

  await cases.run(
    'S068-CORE-06',
    'S068',
    'Local import reports malformed rows and rejects malformed CSV quoting',
    () {
      final mismatch = previewLocalCsvImport(
        sourceBytes: utf8.encode('id,Name\nasset-1,Valid\nasset-2'),
        delimiter: CsvImportDelimiter.comma,
        definition: _definition(),
        mapping: const {'Name': 'name'},
        recordIdHeader: 'id',
        matchMode: CsvImportMatchMode.createOnly,
        scopeIdentity: 'scope',
        writableFields: const {'name'},
        existingRecords: const {},
      );
      w2Expect(!mismatch.canApply, 'A short row was applyable');
      w2Equal(mismatch.rows.last.sourceRow, 3, 'Source row number changed');
      w2Expect(
        mismatch.rows.last.errors.contains('COLUMN_COUNT_MISMATCH'),
        'Short row error was not reported',
      );
      w2Contract(
        () => previewLocalCsvImport(
          sourceBytes: utf8.encode('id,Name\nasset-1,"unterminated'),
          delimiter: CsvImportDelimiter.comma,
          definition: _definition(),
          mapping: const {'Name': 'name'},
          recordIdHeader: 'id',
          matchMode: CsvImportMatchMode.createOnly,
          scopeIdentity: 'scope',
          writableFields: const {'name'},
          existingRecords: const {},
        ),
        code: 'INVALID_CSV',
      );
    },
  );

  await cases.run(
    'S068-CORE-07',
    'S068',
    'Local import parses decimal and date values and retains null cells',
    () {
      final preview = previewLocalCsvImport(
        sourceBytes: utf8.encode(
          'id,Name,Amount,Effective date,Notes\n'
          'asset-typed,Crème,1234.50,2026-12-05,',
        ),
        delimiter: CsvImportDelimiter.comma,
        definition: _typedDefinition(),
        mapping: const {
          'Name': 'name',
          'Amount': 'amount',
          'Effective date': 'effectiveDate',
          'Notes': 'notes',
        },
        recordIdHeader: 'id',
        matchMode: CsvImportMatchMode.createOnly,
        scopeIdentity: 'scope',
        defaultTimeUtc: DateTime.utc(2026, 12, 5),
        writableFields: const {'name', 'amount', 'effectiveDate', 'notes'},
        existingRecords: const {},
      );
      w2Expect(preview.canApply, 'Valid typed row was rejected');
      w2Equal(
        preview.rows.single.patchValues['name'],
        'Crème',
        'Unicode changed',
      );
      w2Equal(
        preview.rows.single.patchValues['amount'],
        1234.5,
        'Decimal changed',
      );
      w2Equal(
        preview.rows.single.patchValues['effectiveDate'],
        '2026-12-05',
        'Date text changed',
      );
      w2Expect(
        preview.rows.single.patchValues.containsKey('notes') &&
            preview.rows.single.patchValues['notes'] == null,
        'An empty cell did not remain null',
      );
    },
  );

  await cases.run(
    'S068-CORE-08',
    'S068',
    'Local import accepts the bounded fixture and rejects one row over the limit',
    () {
      String sourceWithRows(int rowCount) {
        final source = StringBuffer('id,Name\n');
        for (var index = 0; index < rowCount; index++) {
          source.writeln('asset-$index,Name $index');
        }
        return source.toString();
      }

      CsvImportPreview preview(int rowCount) => previewLocalCsvImport(
            sourceBytes: utf8.encode(sourceWithRows(rowCount)),
            delimiter: CsvImportDelimiter.comma,
            definition: _definition(),
            mapping: const {'Name': 'name'},
            recordIdHeader: 'id',
            matchMode: CsvImportMatchMode.createOnly,
            scopeIdentity: 'scope',
            defaultTimeUtc: DateTime.utc(2026, 12, 5),
            writableFields: const {'name'},
            existingRecords: const {},
          );

      final maximum = preview(StructuredCsv.maxRows);
      w2Expect(maximum.canApply, 'The supported row limit was rejected');
      w2Equal(maximum.rows.length, StructuredCsv.maxRows, 'Rows were dropped');
      w2Equal(
        maximum.rows.last.recordId,
        'asset-${StructuredCsv.maxRows - 1}',
        'Final bounded row was changed',
      );
      w2Contract(() => preview(StructuredCsv.maxRows + 1), code: 'CSV_LIMIT');
    },
  );
}
