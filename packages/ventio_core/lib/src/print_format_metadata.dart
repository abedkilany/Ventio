import 'dart:convert';

import 'contracts.dart';
import 'metadata.dart';

final RegExp _printFormatIdentifier = RegExp(r'^[a-z][a-z0-9_]{0,63}$');

/// One data-only content block in a reviewed print format.
class PrintFormatBlockDefinition {
  const PrintFormatBlockDefinition._({
    required this.type,
    this.text,
    this.field,
    this.columns = const [],
  });

  final String type;
  final String? text;
  final String? field;
  final List<String> columns;

  factory PrintFormatBlockDefinition.fromJson(
    Map<String, dynamic> json, {
    required DocTypeDefinition docType,
    Set<String>? permittedFields,
  }) {
    final type = requireString(json, 'type');
    switch (type) {
      case 'text':
        _checkPrintKeys(json, const {'type', 'text'});
        final text = requireString(json, 'text', nonEmpty: false);
        if (text.length > PrintFormatDefinition.maxTextLength) {
          throw const ContractError(
            'INVALID_PRINT_FORMAT',
            'Print text exceeds the supported length.',
          );
        }
        return PrintFormatBlockDefinition._(type: type, text: text);
      case 'field':
        _checkPrintKeys(json, const {'type', 'field'});
        final fieldName = requireString(json, 'field');
        final field = docType.fields.where((item) => item.name == fieldName);
        if (field.length != 1 ||
            field.single.type == 'table' ||
            (permittedFields != null && !permittedFields.contains(fieldName))) {
          throw const ContractError(
            'INVALID_PRINT_FORMAT',
            'A field block must reference a scalar source field.',
          );
        }
        return PrintFormatBlockDefinition._(type: type, field: fieldName);
      case 'table':
        _checkPrintKeys(json, const {'type', 'field', 'columns'});
        final fieldName = requireString(json, 'field');
        final matches = docType.fields.where((item) => item.name == fieldName);
        if (matches.length != 1 ||
            matches.single.childDocType == null ||
            (permittedFields != null && !permittedFields.contains(fieldName))) {
          throw const ContractError(
            'INVALID_PRINT_FORMAT',
            'A table block must reference a declared Child Table field.',
          );
        }
        final rawColumns = requireList(json, 'columns');
        final childFields = matches.single.childDocType!.fields;
        if (rawColumns.isEmpty ||
            rawColumns.length > PrintFormatDefinition.maxColumnsPerTable ||
            rawColumns.any(
              (column) =>
                  column is! String ||
                  !childFields.any(
                    (childField) =>
                        childField.name == column && childField.type != 'table',
                  ),
            ) ||
            (permittedFields != null &&
                rawColumns.any(
                  (column) =>
                      column is! String ||
                      !permittedFields.contains('$fieldName.$column'),
                )) ||
            rawColumns.toSet().length != rawColumns.length) {
          throw const ContractError(
            'INVALID_PRINT_FORMAT',
            'Table columns must be unique scalar fields from its Child DocType.',
          );
        }
        return PrintFormatBlockDefinition._(
          type: type,
          field: fieldName,
          columns: List.unmodifiable(rawColumns.cast<String>()),
        );
      case 'page_break':
        _checkPrintKeys(json, const {'type'});
        return const PrintFormatBlockDefinition._(type: 'page_break');
      default:
        throw const ContractError(
          'INVALID_PRINT_FORMAT',
          'Print formats support only text, field, table, and page-break blocks.',
        );
    }
  }

  Map<String, dynamic> toJson() => {
        'type': type,
        if (text != null) 'text': text,
        if (field != null) 'field': field,
        if (type == 'table') 'columns': columns,
      };
}

/// A bounded printable layout that contains no executable template language.
class PrintFormatDefinition {
  const PrintFormatDefinition({
    required this.id,
    required this.docType,
    required this.label,
    required this.labelKey,
    required this.pageSize,
    required this.orientation,
    required this.blocks,
    this.version = currentVersion,
    this.header,
    this.footer,
  });

  static const maxFormatsPerBundle = 32;
  static const maxBlocks = 64;
  static const maxColumnsPerTable = 10;
  static const maxTextLength = 4000;
  static const maxPreviewRows = 500;
  static const currentVersion = 1;

  final String id;
  final String docType;
  final String label;
  final String labelKey;
  final String pageSize;
  final String orientation;
  final List<PrintFormatBlockDefinition> blocks;
  final int version;
  final String? header;
  final String? footer;

  factory PrintFormatDefinition.fromJson(
    Map<String, dynamic> json, {
    required String moduleId,
    required List<DocTypeDefinition> docTypes,
    Set<String>? permittedFields,
  }) {
    _checkPrintKeys(json, const {
      'id',
      'docType',
      'label',
      'labelKey',
      'pageSize',
      'orientation',
      'blocks',
      'version',
      'header',
      'footer',
    });
    final id = requireString(json, 'id');
    final docTypeName = requireString(json, 'docType');
    final label = requireString(json, 'label');
    final labelKey = requireString(json, 'labelKey');
    final pageSize = requireString(json, 'pageSize');
    final orientation = requireString(json, 'orientation');
    final version = json.containsKey('version')
        ? requireInt(json, 'version', min: 1)
        : currentVersion;
    final header = optionalString(json, 'header');
    final footer = optionalString(json, 'footer');
    if (!_printFormatIdentifier.hasMatch(id) ||
        !RegExp(r'^[A-Z][A-Za-z0-9_]{0,79}$').hasMatch(docTypeName) ||
        label.trim().isEmpty ||
        label.length > 120 ||
        !_validPrintMessageKey(labelKey) ||
        !labelKey.startsWith(_printNamespace(moduleId)) ||
        !{'a4', 'letter'}.contains(pageSize) ||
        !{'portrait', 'landscape'}.contains(orientation) ||
        version != currentVersion ||
        (header != null && header.length > maxTextLength) ||
        (footer != null && footer.length > maxTextLength)) {
      throw const ContractError(
        'INVALID_PRINT_FORMAT',
        'Invalid print format identity, labels, or page settings.',
      );
    }
    final matches = docTypes.where((item) => item.name == docTypeName);
    if (matches.length != 1) {
      throw const ContractError(
        'INVALID_PRINT_FORMAT',
        'A print format must reference one DocType in its extension.',
      );
    }
    final rawBlocks = requireList(json, 'blocks');
    if (rawBlocks.isEmpty || rawBlocks.length > maxBlocks) {
      throw const ContractError(
        'INVALID_PRINT_FORMAT',
        'A print format must define between one and 64 content blocks.',
      );
    }
    final blocks = rawBlocks
        .map(
          (raw) => PrintFormatBlockDefinition.fromJson(
            requireMap(raw, 'blocks[]'),
            docType: matches.single,
            permittedFields: permittedFields,
          ),
        )
        .toList(growable: false);
    if (!blocks.any((block) => block.type != 'page_break')) {
      throw const ContractError(
        'INVALID_PRINT_FORMAT',
        'A print format must contain printable content.',
      );
    }
    return PrintFormatDefinition(
      id: id,
      docType: docTypeName,
      label: label,
      labelKey: labelKey,
      pageSize: pageSize,
      orientation: orientation,
      blocks: List.unmodifiable(blocks),
      version: version,
      header: header,
      footer: footer,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'version': version,
        'docType': docType,
        'label': label,
        'labelKey': labelKey,
        'pageSize': pageSize,
        'orientation': orientation,
        if (header != null) 'header': header,
        if (footer != null) 'footer': footer,
        'blocks': blocks.map((block) => block.toJson()).toList(),
      };

  /// Renders a deterministic preview over a caller-supplied authorized
  /// projection. Layout metadata never supplies or widens permissions.
  PrintLayoutPreview preview(Map<String, dynamic> permittedData) {
    final elements = <PrintPreviewElement>[];
    for (final block in blocks) {
      if (block.type == 'text') {
        elements.add(PrintPreviewText(block.text!));
      } else if (block.type == 'field') {
        final name = block.field!;
        if (!permittedData.containsKey(name)) {
          throw const ContractError(
            'PRINT_PREVIEW_FIELD_MISSING',
            'Authorized preview data is missing a required field.',
          );
        }
        elements.add(PrintPreviewText(_printDisplayValue(permittedData[name])));
      } else if (block.type == 'table') {
        final name = block.field!;
        final value = permittedData[name];
        if (value is! List || value.length > maxPreviewRows) {
          throw const ContractError(
            'INVALID_PRINT_PREVIEW_TABLE',
            'Authorized preview child rows are missing or exceed the bound.',
          );
        }
        final rows = <List<String>>[];
        for (final row in value) {
          if (row is! Map) {
            throw const ContractError(
              'INVALID_PRINT_PREVIEW_TABLE',
              'An authorized preview child row is not an object.',
            );
          }
          final cells = <String>[];
          for (final column in block.columns) {
            if (!row.containsKey(column)) {
              throw const ContractError(
                'PRINT_PREVIEW_FIELD_MISSING',
                'Authorized preview child data is missing a required field.',
              );
            }
            cells.add(_printDisplayValue(row[column]));
          }
          rows.add(List.unmodifiable(cells));
        }
        elements.add(
          PrintPreviewTable(
            columns: block.columns,
            rows: List.unmodifiable(rows),
          ),
        );
      } else {
        elements.add(const PrintPreviewPageBreak());
      }
    }
    return PrintLayoutPreview(
      pageSize: pageSize,
      orientation: orientation,
      header: header,
      footer: footer,
      elements: List.unmodifiable(elements),
    );
  }
}

void _checkPrintKeys(Map<String, dynamic> json, Set<String> allowed) {
  if (json.keys.any((key) => !allowed.contains(key))) {
    throw const ContractError(
      'INVALID_PRINT_FORMAT',
      'Print format metadata contains unsupported properties.',
    );
  }
}

bool _validPrintMessageKey(String value) =>
    RegExp(r'^[a-z][a-z0-9_]*(\.[a-z][a-z0-9_]*){2,}$').hasMatch(value) &&
    value.length <= 200;

String _printNamespace(String moduleId) =>
    'extension.${moduleId.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '_')}.print.';

sealed class PrintPreviewElement {
  const PrintPreviewElement();
}

class PrintPreviewText extends PrintPreviewElement {
  const PrintPreviewText(this.value);
  final String value;
}

class PrintPreviewTable extends PrintPreviewElement {
  const PrintPreviewTable({required this.columns, required this.rows});
  final List<String> columns;
  final List<List<String>> rows;
}

class PrintPreviewPageBreak extends PrintPreviewElement {
  const PrintPreviewPageBreak();
}

class PrintLayoutPreview {
  const PrintLayoutPreview({
    required this.pageSize,
    required this.orientation,
    required this.header,
    required this.footer,
    required this.elements,
  });
  final String pageSize;
  final String orientation;
  final String? header;
  final String? footer;
  final List<PrintPreviewElement> elements;
}

String _printDisplayValue(Object? value) {
  if (value == null) return '';
  if (value is String || value is num || value is bool) return value.toString();
  return jsonEncode(value);
}
