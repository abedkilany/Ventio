// S068 source-only local CSV contract tests. NOT_RUN pending Coordinator authorization.
import 'dart:convert';

import 'package:ventio_core/ventio_core.dart';

import 'support/wave2_cases.dart';
import 'support/wave2_fixtures.dart';

DocTypeDefinition _definition() =>
    ExtensionBundle.fromJson(w2BundleJson()).docTypes.single;

Future<void> main() async {
  final cases = W2Cases();

  await cases.run(
    'S068-CORE-01',
    'S068',
    'Strict UTF-8 bytes support BOM and selected delimiters',
    () {
      final rows = StructuredCsv.decodeUtf8Bytes(
        [0xef, 0xbb, 0xbf, ...utf8.encode('id;Name\r\na;"Comma, value"')],
        delimiter: CsvImportDelimiter.semicolon,
      );
      w2Equal(rows, [
        ['id', 'Name'],
        ['a', 'Comma, value'],
      ], 'BOM or selected delimiter changed');
      w2Contract(
        () => StructuredCsv.decodeUtf8Bytes(
          [0xff, 0xfe],
          delimiter: CsvImportDelimiter.comma,
        ),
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
        sourceBytes: utf8.encode('id,Name\nnew-asset,New name\nexisting,Changed'),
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
        duplicates.rows.every((row) => row.errors.contains('DUPLICATE_RECORD_ID')),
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
}
