import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:ventio_core/ventio_core.dart';

import '../application_manager/local_extension_store.dart';

String _csvScopeIdentity(RecordScope scope) => canonicalJson({
  'organizationId': scope.organizationId,
  'companyId': scope.companyId,
  'branchId': scope.branchId,
});

class LocalCsvImportService {
  static Future<CsvImportPreview> preview({
    required LocalExtensionStore store,
    required String moduleId,
    required DocTypeDefinition definition,
    required RecordScope scope,
    required List<int> sourceBytes,
    required CsvImportDelimiter delimiter,
    required String recordIdHeader,
    required Map<String, String> mapping,
    required CsvImportMatchMode matchMode,
    required Set<String> writableFields,
  }) async {
    final csvRows = StructuredCsv.decodeUtf8Bytes(
      sourceBytes,
      delimiter: delimiter,
    );
    final headers = csvRows.first;
    final idIndex = headers.indexOf(recordIdHeader);
    if (idIndex < 0) {
      throw const ContractError(
        'INVALID_IMPORT_MAPPING',
        'Select a record ID column from the CSV headers.',
      );
    }
    final ids = <String>{
      for (final row in csvRows.skip(1))
        if (row.length == headers.length && row[idIndex].isNotEmpty)
          row[idIndex],
    };
    final existing = <String, CsvImportExistingRecord>{};
    for (final recordId in ids) {
      try {
        final record = await store.getRecord(
          moduleId: moduleId,
          docTypeName: definition.name,
          recordId: recordId,
          scope: scope,
        );
        if (record != null) {
          existing[recordId] = CsvImportExistingRecord(
            recordId: record.recordId,
            revision: record.revision,
            values: record.values,
          );
        }
      } on ExtensionStoreException catch (error) {
        if (error.code == 'LOCAL_RECORD_PERMISSION_DENIED') continue;
        throw const ContractError(
          'IMPORT_UNAVAILABLE',
          'Local record access is unavailable for this import.',
        );
      } on Object {
        throw const ContractError(
          'IMPORT_UNAVAILABLE',
          'Local record access is unavailable for this import.',
        );
      }
    }
    return previewLocalCsvImport(
      sourceBytes: sourceBytes,
      delimiter: delimiter,
      definition: definition,
      mapping: mapping,
      recordIdHeader: recordIdHeader,
      matchMode: matchMode,
      scopeIdentity: _csvScopeIdentity(scope),
      defaultTimeUtc: DateTime.now().toUtc(),
      writableFields: writableFields,
      existingRecords: existing,
    );
  }
}

class LocalCsvImportDialog extends StatefulWidget {
  const LocalCsvImportDialog({
    required this.store,
    required this.moduleId,
    required this.definition,
    required this.scope,
    required this.writableFields,
    super.key,
  });

  final LocalExtensionStore store;
  final String moduleId;
  final DocTypeDefinition definition;
  final RecordScope scope;
  final Set<String> writableFields;

  @override
  State<LocalCsvImportDialog> createState() => _LocalCsvImportDialogState();
}

class _LocalCsvImportDialogState extends State<LocalCsvImportDialog> {
  final _csvController = TextEditingController();
  List<String> _headers = const [];
  final Map<String, String> _mapping = {};
  String? _recordIdHeader;
  CsvImportDelimiter _delimiter = CsvImportDelimiter.comma;
  CsvImportMatchMode _matchMode = CsvImportMatchMode.createOnly;
  CsvImportPreview? _preview;
  CsvImportApplyReport? _report;
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _csvController.dispose();
    super.dispose();
  }

  void _readHeaders() {
    try {
      final rows = StructuredCsv.decodeUtf8Bytes(
        utf8.encode(_csvController.text),
        delimiter: _delimiter,
      );
      setState(() {
        _headers = rows.first;
        _recordIdHeader = _headers.contains('recordId')
            ? 'recordId'
            : _headers.first;
        _mapping.clear();
        _preview = null;
        _report = null;
        _error = null;
      });
    } on Object catch (error) {
      setState(() {
        _headers = const [];
        _preview = null;
        _report = null;
        _error = _errorCode(error);
      });
    }
  }

  Future<void> _buildPreview() async {
    setState(() {
      _busy = true;
      _preview = null;
      _report = null;
      _error = null;
    });
    try {
      final preview = await LocalCsvImportService.preview(
        store: widget.store,
        moduleId: widget.moduleId,
        definition: widget.definition,
        scope: widget.scope,
        sourceBytes: List.unmodifiable(utf8.encode(_csvController.text)),
        delimiter: _delimiter,
        recordIdHeader: _recordIdHeader!,
        mapping: Map.unmodifiable(_mapping),
        matchMode: _matchMode,
        writableFields: widget.writableFields,
      );
      if (mounted) setState(() => _preview = preview);
    } on Object catch (error) {
      if (mounted) setState(() => _error = _errorCode(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _apply() async {
    final preview = _preview;
    if (preview == null || !preview.canApply) return;
    setState(() {
      _busy = true;
      _report = null;
      _error = null;
    });
    try {
      final report = await widget.store.applyLocalCsvImport(
        preview: preview,
        scope: widget.scope,
      );
      if (mounted) setState(() => _report = report);
    } on Object catch (error) {
      if (mounted) setState(() => _error = _errorCode(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _errorCode(Object error) => switch (error) {
    ContractError(:final code) => code,
    ExtensionStoreException(:final code) => code,
    _ => 'IMPORT_FAILED',
  };

  @override
  Widget build(BuildContext context) {
    final preview = _preview;
    final report = _report;
    return AlertDialog(
      title: Text('Import CSV · ${widget.definition.label}'),
      content: SizedBox(
        width: 720,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Paste UTF-8 CSV content. The whole import is atomic.',
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<CsvImportDelimiter>(
                initialValue: _delimiter,
                decoration: const InputDecoration(labelText: 'Delimiter'),
                items: const [
                  DropdownMenuItem(
                    value: CsvImportDelimiter.comma,
                    child: Text('Comma'),
                  ),
                  DropdownMenuItem(
                    value: CsvImportDelimiter.semicolon,
                    child: Text('Semicolon'),
                  ),
                  DropdownMenuItem(
                    value: CsvImportDelimiter.tab,
                    child: Text('Tab'),
                  ),
                ],
                onChanged: _busy
                    ? null
                    : (value) => setState(() {
                        _delimiter = value ?? CsvImportDelimiter.comma;
                        _headers = const [];
                        _mapping.clear();
                        _preview = null;
                        _report = null;
                      }),
              ),
              TextField(
                controller: _csvController,
                maxLines: 8,
                decoration: const InputDecoration(labelText: 'CSV content'),
                onChanged: (_) => setState(() {
                  _preview = null;
                  _report = null;
                  _headers = const [];
                  _mapping.clear();
                }),
              ),
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton(
                  onPressed: _busy ? null : _readHeaders,
                  child: const Text('Read headers'),
                ),
              ),
              if (_headers.isNotEmpty) ...[
                DropdownButtonFormField<String>(
                  initialValue: _recordIdHeader,
                  decoration: const InputDecoration(
                    labelText: 'Record ID column',
                  ),
                  items: [
                    for (final header in _headers)
                      DropdownMenuItem(value: header, child: Text(header)),
                  ],
                  onChanged: _busy
                      ? null
                      : (value) => setState(() {
                          _recordIdHeader = value;
                          if (value != null) _mapping.remove(value);
                          _preview = null;
                        }),
                ),
                DropdownButtonFormField<CsvImportMatchMode>(
                  initialValue: _matchMode,
                  decoration: const InputDecoration(labelText: 'Match mode'),
                  items: const [
                    DropdownMenuItem(
                      value: CsvImportMatchMode.createOnly,
                      child: Text('Create only'),
                    ),
                    DropdownMenuItem(
                      value: CsvImportMatchMode.updateOnly,
                      child: Text('Update exact record IDs'),
                    ),
                    DropdownMenuItem(
                      value: CsvImportMatchMode.createOrUpdateByRecordId,
                      child: Text('Create or update exact record IDs'),
                    ),
                  ],
                  onChanged: _busy
                      ? null
                      : (value) => setState(() {
                          _matchMode = value ?? CsvImportMatchMode.createOnly;
                          _preview = null;
                        }),
                ),
                for (final header in _headers.where(
                  (item) => item != _recordIdHeader,
                ))
                  DropdownButtonFormField<String>(
                    initialValue: _mapping[header] ?? '',
                    decoration: InputDecoration(labelText: header),
                    items: [
                      const DropdownMenuItem(value: '', child: Text('Ignore')),
                      for (final field in widget.definition.fields)
                        if (widget.writableFields.contains(field.name) &&
                            !field.readOnly &&
                            field.calculation == null)
                          DropdownMenuItem(
                            value: field.name,
                            child: Text(field.label),
                          ),
                    ],
                    onChanged: _busy
                        ? null
                        : (value) => setState(() {
                            if (value == null || value.isEmpty) {
                              _mapping.remove(header);
                            } else {
                              _mapping[header] = value;
                            }
                            _preview = null;
                          }),
                  ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: FilledButton.tonal(
                    onPressed:
                        _busy || _mapping.isEmpty || _recordIdHeader == null
                        ? null
                        : _buildPreview,
                    child: const Text('Preview import'),
                  ),
                ),
              ],
              if (_busy) const LinearProgressIndicator(),
              if (_error != null) Text('Import unavailable: $_error'),
              if (preview != null) ...[
                Text(
                  'Preview: ${preview.rows.length} rows · ${preview.rows.where((row) => row.errors.isEmpty).length} valid · ${preview.rows.where((row) => row.errors.isNotEmpty).length} errors',
                ),
                for (final row in preview.rows)
                  ListTile(
                    dense: true,
                    title: Text(
                      'Row ${row.sourceRow} · ${row.recordId} · ${row.operation.name}',
                    ),
                    subtitle: Text(
                      row.errors.isEmpty
                          ? canonicalJson(row.effectiveValues)
                          : row.errors.join(', '),
                    ),
                  ),
                FilledButton(
                  onPressed: _busy || !preview.canApply ? null : _apply,
                  child: const Text('Apply all atomically'),
                ),
              ],
              if (report != null)
                Text(
                  'Attempted ${report.attempted} · succeeded ${report.succeeded} · failed ${report.failed}${report.committed ? ' · committed' : ' · rolled back'}',
                ),
              if (report != null)
                for (final row in report.rows)
                  ListTile(
                    dense: true,
                    title: Text('Row ${row.sourceRow} · ${row.status}'),
                    subtitle: Text(row.errorCode ?? row.recordId),
                  ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy
              ? null
              : () => Navigator.of(context).pop(report?.committed ?? false),
          child: Text(report == null ? 'Cancel' : 'Done'),
        ),
      ],
    );
  }
}
