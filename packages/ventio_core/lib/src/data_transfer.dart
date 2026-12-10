import 'dart:convert';

import 'contracts.dart';
import 'metadata.dart';
import 'exact_decimal.dart';

/// RFC 4180-style UTF-8 CSV with explicit bounds. No formula evaluation,
/// locale inference, script handlers or SQL fragments are accepted.
enum CsvImportDelimiter {
  comma(','),
  semicolon(';'),
  tab('\t');

  const CsvImportDelimiter(this.value);
  final String value;
}

enum CsvImportMatchMode { createOnly, updateOnly, createOrUpdateByRecordId }

enum CsvImportOperation { create, update, none }

class StructuredCsv {
  static const maxBytes = 512 * 1024;
  static const maxRows = 500;
  static const maxColumns = 100;
  static const maxCellLength = 65535;

  static List<List<String>> decode(String source, {String delimiter = ','}) {
    if (delimiter.length != 1 ||
        delimiter == '"' ||
        delimiter == '\r' ||
        delimiter == '\n') {
      throw const ContractError(
        'INVALID_CSV_DELIMITER',
        'Unsupported CSV delimiter.',
      );
    }
    if (utf8.encode(source).length > maxBytes) {
      throw const ContractError(
        'CSV_TOO_LARGE',
        'CSV exceeds the import bound.',
      );
    }
    if (source.startsWith('\uFEFF')) source = source.substring(1);
    final rows = <List<String>>[];
    var row = <String>[];
    var cell = StringBuffer();
    var quoted = false;
    var closedQuote = false;
    var started = false;
    void finishCell() {
      if (cell.length > maxCellLength || row.length >= maxColumns) {
        throw const ContractError(
          'CSV_LIMIT',
          'CSV cell or column limit exceeded.',
        );
      }
      row.add(cell.toString());
      cell = StringBuffer();
      closedQuote = false;
      started = false;
    }

    void finishRow() {
      finishCell();
      rows.add(List.unmodifiable(row));
      row = <String>[];
      if (rows.length > maxRows + 1) {
        throw const ContractError(
          'CSV_LIMIT',
          'At most 500 data rows are allowed.',
        );
      }
    }

    for (var i = 0; i < source.length; i++) {
      final character = source[i];
      if (character == '\u0000')
        throw const ContractError(
          'INVALID_CSV',
          'NUL characters are not supported.',
        );
      if (quoted) {
        if (character == '"') {
          if (i + 1 < source.length && source[i + 1] == '"') {
            cell.write('"');
            i++;
          } else {
            quoted = false;
            closedQuote = true;
          }
        } else {
          cell.write(character);
        }
      } else if (character == delimiter) {
        finishCell();
      } else if (character == '\n' || character == '\r') {
        finishRow();
        if (character == '\r' && i + 1 < source.length && source[i + 1] == '\n')
          i++;
      } else if (character == '"' && !started && cell.isEmpty && !closedQuote) {
        quoted = true;
        started = true;
      } else {
        if (closedQuote || character == '"' || character == '\u0000') {
          throw const ContractError(
            'INVALID_CSV',
            'Unexpected CSV character or quote.',
          );
        }
        cell.write(character);
        started = true;
      }
      if (cell.length > maxCellLength) {
        throw const ContractError('CSV_LIMIT', 'CSV cell limit exceeded.');
      }
    }
    if (quoted)
      throw const ContractError('INVALID_CSV', 'Unterminated CSV quote.');
    if (started || cell.isNotEmpty || row.isNotEmpty || closedQuote)
      finishRow();
    if (rows.isEmpty ||
        rows.first.any((header) => header.trim().isEmpty) ||
        rows.first.toSet().length != rows.first.length) {
      throw const ContractError(
        'INVALID_CSV',
        'Unique nonempty headers are required.',
      );
    }
    return List.unmodifiable(rows);
  }

  static List<List<String>> decodeUtf8Bytes(
    List<int> source, {
    required CsvImportDelimiter delimiter,
  }) {
    if (source.length > maxBytes) {
      throw const ContractError(
        'CSV_TOO_LARGE',
        'CSV exceeds the import bound.',
      );
    }
    final bytes =
        source.length >= 3 &&
            source[0] == 0xef &&
            source[1] == 0xbb &&
            source[2] == 0xbf
        ? source.sublist(3)
        : source;
    try {
      return decode(
        utf8.decode(bytes, allowMalformed: false),
        delimiter: delimiter.value,
      );
    } on FormatException {
      throw const ContractError('INVALID_UTF8', 'CSV must be valid UTF-8.');
    }
  }

  /// Prefix spreadsheet formulas on export. This is a presentation escape;
  /// imports do not remove it or interpret it as code.
  static String encode(Iterable<List<Object?>> rows) {
    String cell(Object? value) {
      var text = value == null
          ? ''
          : value is Map || value is List
          ? jsonEncode(value)
          : '$value';
      if (value is String &&
          (RegExp(r'^[\s]*[=+@-]').hasMatch(text) || text.startsWith('\t')))
        text = "'$text";
      return '"${text.replaceAll('"', '""')}"';
    }

    return rows.map((row) => row.map(cell).join(',')).join('\r\n');
  }
}

class CsvImportExistingRecord {
  CsvImportExistingRecord({
    required this.recordId,
    required this.revision,
    required Map<String, dynamic> values,
  }) : values = _freezeCsvMap(values);

  final String recordId;
  final int revision;
  final Map<String, dynamic> values;
}

class CsvImportPreviewRow {
  CsvImportPreviewRow({
    required this.sourceRow,
    required this.recordId,
    required this.operation,
    required this.expectedRevision,
    required Map<String, dynamic> patchValues,
    required Map<String, dynamic> effectiveValues,
    required Iterable<String> errors,
  }) : patchValues = _freezeCsvMap(patchValues),
       effectiveValues = _freezeCsvMap(effectiveValues),
       errors = List.unmodifiable(errors);

  final int sourceRow;
  final String recordId;
  final CsvImportOperation operation;
  final int? expectedRevision;
  final Map<String, dynamic> patchValues;
  final Map<String, dynamic> effectiveValues;
  final List<String> errors;

  Map<String, dynamic> toJson() => {
    'sourceRow': sourceRow,
    'recordId': recordId,
    'operation': operation.name,
    'expectedRevision': expectedRevision,
    'patchValues': patchValues,
    'effectiveValues': effectiveValues,
    'errors': errors,
  };
}

Map<String, dynamic> _freezeCsvMap(Map<String, dynamic> source) =>
    Map.unmodifiable({
      for (final entry in source.entries)
        entry.key: _freezeCsvValue(entry.value),
    });

Object? _freezeCsvValue(Object? value) => switch (value) {
  Map() => Map.unmodifiable({
    for (final entry in value.entries) entry.key: _freezeCsvValue(entry.value),
  }),
  List() => List.unmodifiable(value.map(_freezeCsvValue)),
  _ => value,
};

class CsvImportPreview {
  CsvImportPreview({
    required List<int> sourceBytes,
    required this.delimiter,
    required this.recordIdHeader,
    required Map<String, String> mapping,
    required this.matchMode,
    required this.moduleId,
    required this.docTypeName,
    required this.schemaVersion,
    required this.scopeIdentity,
    required this.defaultTimeUtc,
    required Iterable<String> writableFields,
    required Iterable<CsvImportPreviewRow> rows,
  }) : sourceBytes = List.unmodifiable(sourceBytes),
       mapping = Map.unmodifiable(mapping),
       writableFields = Set.unmodifiable(writableFields),
       rows = List.unmodifiable(rows);

  final List<int> sourceBytes;
  final CsvImportDelimiter delimiter;
  final String recordIdHeader;
  final Map<String, String> mapping;
  final CsvImportMatchMode matchMode;
  final String moduleId;
  final String docTypeName;
  final int schemaVersion;
  final String scopeIdentity;
  final DateTime defaultTimeUtc;
  final Set<String> writableFields;
  final List<CsvImportPreviewRow> rows;

  bool get canApply =>
      rows.isNotEmpty &&
      rows.every(
        (row) => row.errors.isEmpty && row.operation != CsvImportOperation.none,
      );

  bool equivalentTo(CsvImportPreview other) =>
      sourceBytes.length == other.sourceBytes.length &&
      _sameBytes(sourceBytes, other.sourceBytes) &&
      delimiter == other.delimiter &&
      recordIdHeader == other.recordIdHeader &&
      canonicalJson(mapping) == canonicalJson(other.mapping) &&
      canonicalJson(writableFields.toList()..sort()) ==
          canonicalJson(other.writableFields.toList()..sort()) &&
      matchMode == other.matchMode &&
      moduleId == other.moduleId &&
      docTypeName == other.docTypeName &&
      schemaVersion == other.schemaVersion &&
      scopeIdentity == other.scopeIdentity &&
      defaultTimeUtc.toUtc() == other.defaultTimeUtc.toUtc() &&
      canonicalJson(rows.map((row) => row.toJson()).toList()) ==
          canonicalJson(other.rows.map((row) => row.toJson()).toList());
}

class CsvImportRowResult {
  const CsvImportRowResult({
    required this.sourceRow,
    required this.recordId,
    required this.operation,
    required this.status,
    this.errorCode,
  });

  final int sourceRow;
  final String recordId;
  final CsvImportOperation operation;
  final String status;
  final String? errorCode;
}

class CsvImportApplyReport {
  CsvImportApplyReport({
    required this.attempted,
    required this.succeeded,
    required this.failed,
    required this.committed,
    required Iterable<CsvImportRowResult> rows,
  }) : rows = List.unmodifiable(rows);

  final int attempted;
  final int succeeded;
  final int failed;
  final bool committed;
  final List<CsvImportRowResult> rows;
}

bool _sameBytes(List<int> left, List<int> right) {
  for (var index = 0; index < left.length; index++) {
    if (left[index] != right[index]) return false;
  }
  return true;
}

CsvImportPreview previewLocalCsvImport({
  required List<int> sourceBytes,
  required CsvImportDelimiter delimiter,
  required DocTypeDefinition definition,
  required Map<String, String> mapping,
  required String recordIdHeader,
  required CsvImportMatchMode matchMode,
  required String scopeIdentity,
  DateTime? defaultTimeUtc,
  required Set<String> writableFields,
  required Map<String, CsvImportExistingRecord> existingRecords,
}) {
  final resolvedDefaultTime = defaultTimeUtc?.toUtc() ?? DateTime.now().toUtc();
  final records = StructuredCsv.decodeUtf8Bytes(
    sourceBytes,
    delimiter: delimiter,
  );
  final headers = records.first;
  if (!headers.contains(recordIdHeader) ||
      mapping.isEmpty ||
      mapping.containsKey(recordIdHeader) ||
      !mapping.keys.every(headers.contains) ||
      mapping.values.toSet().length != mapping.length) {
    throw const ContractError(
      'INVALID_IMPORT_MAPPING',
      'Mapping and record ID header must be unambiguous.',
    );
  }
  final fields = {for (final field in definition.fields) field.name: field};
  if (mapping.values.any(
    (name) =>
        !fields.containsKey(name) ||
        !writableFields.contains(name) ||
        fields[name]!.readOnly ||
        fields[name]!.calculation != null,
  )) {
    throw const ContractError(
      'IMPORT_FIELD_DENIED',
      'Import mapping contains an unavailable or unsupported field.',
    );
  }

  final idIndex = headers.indexOf(recordIdHeader);
  final idCounts = <String, int>{};
  for (final row in records.skip(1)) {
    if (row.length == headers.length) {
      idCounts.update(row[idIndex], (value) => value + 1, ifAbsent: () => 1);
    }
  }

  final previewRows = records
      .skip(1)
      .indexed
      .map((entry) {
        final sourceRow = entry.$1 + 2;
        final row = entry.$2;
        final errors = <String>[];
        if (row.length != headers.length) {
          return CsvImportPreviewRow(
            sourceRow: sourceRow,
            recordId: '',
            operation: CsvImportOperation.none,
            expectedRevision: null,
            patchValues: const {},
            effectiveValues: const {},
            errors: const ['COLUMN_COUNT_MISMATCH'],
          );
        }
        final recordId = row[idIndex];
        if (!RegExp(
          r'^[A-Za-z0-9][A-Za-z0-9_.:-]{0,127}$',
        ).hasMatch(recordId)) {
          errors.add('INVALID_RECORD_ID');
        }
        if (idCounts[recordId]! > 1) errors.add('DUPLICATE_RECORD_ID');

        final patch = <String, dynamic>{};
        for (final entry in mapping.entries) {
          final field = fields[entry.value]!;
          final text = row[headers.indexOf(entry.key)];
          Object? value;
          if (text.isEmpty) {
            value = null;
          } else {
            value = switch (field.type) {
              'integer' =>
                RegExp(r'^[+-]?[0-9]+$').hasMatch(text)
                    ? int.tryParse(text)
                    : null,
              'decimal' => _decimalCell(text, field.precision),
              'table' => _tableCell(text),
              'boolean' => switch (text) {
                'true' => true,
                'false' => false,
                _ => null,
              },
              _ => text,
            };
            if (value == null)
              errors.add('${field.name}:INVALID_${field.type.toUpperCase()}');
          }
          patch[field.name] = value;
        }

        final existing = existingRecords[recordId];
        var operation = CsvImportOperation.none;
        int? expectedRevision;
        Map<String, dynamic> effective = const {};
        if (errors.isEmpty) {
          if (matchMode == CsvImportMatchMode.createOnly && existing != null) {
            errors.add('RECORD_ALREADY_EXISTS');
          } else if (matchMode == CsvImportMatchMode.updateOnly &&
              existing == null) {
            errors.add('RECORD_UNAVAILABLE');
          } else if (existing != null &&
              matchMode != CsvImportMatchMode.createOnly) {
            operation = CsvImportOperation.update;
            expectedRevision = existing.revision;
            effective = Map<String, dynamic>.of(existing.values)..addAll(patch);
          } else {
            operation = CsvImportOperation.create;
            effective = patch;
          }
        }

        if (errors.isEmpty) {
          try {
            effective = definition.calculateValues(
              effective,
              applyDefaults: operation == CsvImportOperation.create,
              now: resolvedDefaultTime,
            );
            final validation = definition.validatePayload(
              effective,
              partial: operation == CsvImportOperation.update,
            );
            errors.addAll(validation);
          } on ContractError catch (error) {
            errors.add(error.code);
          }
        }
        if (errors.isNotEmpty) operation = CsvImportOperation.none;
        return CsvImportPreviewRow(
          sourceRow: sourceRow,
          recordId: recordId,
          operation: operation,
          expectedRevision: expectedRevision,
          patchValues: patch,
          effectiveValues: effective,
          errors: errors,
        );
      })
      .toList(growable: false);

  return CsvImportPreview(
    sourceBytes: sourceBytes,
    delimiter: delimiter,
    recordIdHeader: recordIdHeader,
    mapping: mapping,
    matchMode: matchMode,
    moduleId: definition.moduleId,
    docTypeName: definition.name,
    schemaVersion: definition.schemaVersion,
    scopeIdentity: scopeIdentity,
    defaultTimeUtc: resolvedDefaultTime,
    writableFields: writableFields,
    rows: previewRows,
  );
}

class ImportPreviewRow {
  const ImportPreviewRow(
    this.rowNumber,
    this.recordId,
    this.values,
    this.errors,
  );
  final int rowNumber;
  final String recordId;
  final Map<String, dynamic> values;
  final List<String> errors;
  Map<String, dynamic> toJson() => {
    'rowNumber': rowNumber,
    'recordId': recordId,
    'values': values,
    'errors': errors,
  };
}

/// Mapping is header -> metadata field. Record identity is explicit, making
/// duplicate detection deterministic without querying unauthorized records.
List<ImportPreviewRow> previewCsvImport({
  required String source,
  required DocTypeDefinition definition,
  required Map<String, String> mapping,
  required String recordIdHeader,
  required Set<String> writableFields,
}) {
  final rows = StructuredCsv.decode(source);
  final headers = rows.first;
  if (!headers.contains(recordIdHeader) ||
      mapping.isEmpty ||
      mapping.containsKey(recordIdHeader) ||
      !mapping.keys.every(headers.contains) ||
      mapping.values.toSet().length != mapping.length) {
    throw const ContractError(
      'INVALID_IMPORT_MAPPING',
      'Mapping and record ID header must be unambiguous.',
    );
  }
  final fields = {for (final field in definition.fields) field.name: field};
  if (mapping.values.any(
    (name) =>
        !fields.containsKey(name) ||
        !writableFields.contains(name) ||
        fields[name]!.readOnly ||
        fields[name]!.calculation != null,
  )) {
    throw const ContractError(
      'IMPORT_FIELD_DENIED',
      'Import mapping contains an unavailable or unsupported field.',
    );
  }
  final idCounts = <String, int>{};
  final idIndex = headers.indexOf(recordIdHeader);
  for (final row in rows.skip(1)) {
    if (row.length == headers.length)
      idCounts.update(row[idIndex], (count) => count + 1, ifAbsent: () => 1);
  }
  return List.unmodifiable(
    rows.skip(1).indexed.map((entry) {
      final row = entry.$2;
      final issues = <String>[];
      final values = <String, dynamic>{};
      if (row.length != headers.length) {
        return ImportPreviewRow(entry.$1 + 2, '', const {}, const [
          'COLUMN_COUNT_MISMATCH',
        ]);
      }
      final id = row[idIndex];
      if (!RegExp(r'^[A-Za-z0-9][A-Za-z0-9_.:-]{0,127}$').hasMatch(id))
        issues.add('INVALID_RECORD_ID');
      if (idCounts[id]! > 1) issues.add('DUPLICATE_RECORD_ID');
      for (final mappingEntry in mapping.entries) {
        final name = mappingEntry.value;
        final text = row[headers.indexOf(mappingEntry.key)];
        final field = fields[name]!;
        Object? value;
        if (text.isEmpty) {
          value = null;
        } else {
          value = switch (field.type) {
            'integer' =>
              RegExp(r'^[+-]?[0-9]+$').hasMatch(text)
                  ? int.tryParse(text)
                  : null,
            'decimal' => _decimalCell(text, field.precision),
            'table' => _tableCell(text),
            'boolean' => switch (text) {
              'true' => true,
              'false' => false,
              _ => null,
            },
            _ => text,
          };
          if (value == null)
            issues.add('$name:INVALID_${field.type.toUpperCase()}');
        }
        values[name] = value;
      }
      issues.addAll(
        definition.validatePayload(definition.applyDefaults(values)),
      );
      return ImportPreviewRow(
        entry.$1 + 2,
        id,
        Map.unmodifiable(values),
        List.unmodifiable(issues),
      );
    }),
  );
}

num? _decimalCell(String text, int? precision) {
  final match = RegExp(r'^([+-]?)([0-9]+)(?:\.([0-9]+))?$').firstMatch(text);
  if (match == null) return null;
  final fraction = (match.group(3) ?? '').replaceFirst(RegExp(r'0+$'), '');
  final scale = precision ?? fraction.length;
  if (scale > 9) return null;
  if (fraction.length > scale || match.group(2)!.length > 16) return null;
  var scaled = BigInt.parse(
    '${match.group(2)}${fraction.padRight(scale, '0')}',
  );
  if (match.group(1) == '-') scaled = -scaled;
  try {
    return ExactDecimal.fromScaledInteger(scaled, scale);
  } on FormatException {
    return null;
  }
}

Object? _tableCell(String text) {
  try {
    final value = jsonDecode(text);
    return value is List ? value : null;
  } on FormatException {
    return null;
  }
}
