import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:ventio_core/ventio_core.dart';

import '../platform/localization/app_localization.dart';

typedef AuthorizedPrintPreviewLoader = Future<Map<String, dynamic>> Function();
typedef CurrentPrintPermittedFields = Future<Set<String>> Function();
typedef AuthorizedPrintPreviewSnapshotLoader =
    Future<({Map<String, dynamic> values, Set<String> permittedFields})>
    Function();

/// Visual editor for a bounded, data-only print layout.
///
/// [loadCurrentPermittedFields] and [loadAuthorizedPreviewData] must consult the
/// current actor, scope, record, row and field policy. The loader returns a
/// fresh projection for each preview request. This editor never derives access
/// from the layout itself.
class Stage090PrintLayoutEditorDialog extends StatefulWidget {
  const Stage090PrintLayoutEditorDialog({
    super.key,
    required this.moduleId,
    required this.docType,
    required this.loadCurrentPermittedFields,
    required this.loadAuthorizedPreviewData,
    required this.previewContextKey,
    this.usedIds = const {},
    this.loadAuthorizedPreviewSnapshot,
    this.isPreviewContextCurrent,
    this.initialMetadata,
  });

  final String moduleId;
  final DocTypeDefinition docType;
  final CurrentPrintPermittedFields loadCurrentPermittedFields;
  final AuthorizedPrintPreviewLoader loadAuthorizedPreviewData;
  final Object previewContextKey;
  final Set<String> usedIds;
  final AuthorizedPrintPreviewSnapshotLoader? loadAuthorizedPreviewSnapshot;
  final bool Function()? isPreviewContextCurrent;
  final Map<String, dynamic>? initialMetadata;

  @override
  State<Stage090PrintLayoutEditorDialog> createState() =>
      _Stage090PrintLayoutEditorDialogState();
}

class _Stage090PrintLayoutEditorDialogState
    extends State<Stage090PrintLayoutEditorDialog>
    with WidgetsBindingObserver {
  final _formKey = GlobalKey<FormState>();
  final _id = TextEditingController();
  final _label = TextEditingController();
  final _header = TextEditingController();
  final _footer = TextEditingController();
  final _text = TextEditingController();
  late String _pageSize;
  late String _orientation;
  int _version = PrintFormatDefinition.currentVersion;
  String? _initialDocType;
  String? _field;
  String? _table;
  Set<String> _tableColumns = {};
  String? _previewError;
  PrintLayoutPreview? _preview;
  int _previewRequest = 0;
  int _permissionRefresh = 0;
  int _saveRequest = 0;
  Set<String> _displayedPermittedFields = const {};
  bool _idCustomized = false;
  final List<Map<String, dynamic>> _blocks = [];

  Set<String> get _permittedFields => _displayedPermittedFields;

  List<FieldDefinition> get _scalarFields {
    final permitted = _permittedFields;
    return widget.docType.fields
        .where(
          (field) => field.type != 'table' && permitted.contains(field.name),
        )
        .toList(growable: false);
  }

  List<FieldDefinition> get _tableFields {
    final permitted = _permittedFields;
    return widget.docType.fields
        .where(
          (field) =>
              field.type == 'table' &&
              field.childDocType != null &&
              permitted.contains(field.name) &&
              field.childDocType!.fields.any(
                (child) =>
                    child.type != 'table' &&
                    permitted.contains('${field.name}.${child.name}'),
              ),
        )
        .toList(growable: false);
  }

  List<FieldDefinition> _readableChildFields(FieldDefinition table) {
    final permitted = _permittedFields;
    return table.childDocType!.fields
        .where(
          (field) =>
              field.type != 'table' &&
              permitted.contains('${table.name}.${field.name}'),
        )
        .take(PrintFormatDefinition.maxColumnsPerTable)
        .toList(growable: false);
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refreshDisplayedPermissions();
    final initial = widget.initialMetadata;
    _id.text = initial?['id'] as String? ?? '';
    _idCustomized = initial != null;
    _label.text = initial?['label'] as String? ?? '';
    _header.text = initial?['header'] as String? ?? '';
    _footer.text = initial?['footer'] as String? ?? '';
    _pageSize = initial?['pageSize'] as String? ?? 'a4';
    _orientation = initial?['orientation'] as String? ?? 'portrait';
    final version = initial?['version'];
    if (version is int) _version = version;
    _initialDocType = initial?['docType'] as String?;
    final rawBlocks = initial?['blocks'];
    if (rawBlocks is List) {
      _blocks.addAll(
        rawBlocks.whereType<Map>().map(
          (block) => Map<String, dynamic>.from(block),
        ),
      );
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _previewRequest++;
    _permissionRefresh++;
    _saveRequest++;
    _id.dispose();
    _label.dispose();
    _header.dispose();
    _footer.dispose();
    _text.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant Stage090PrintLayoutEditorDialog oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.previewContextKey != widget.previewContextKey ||
        oldWidget.loadAuthorizedPreviewSnapshot !=
            widget.loadAuthorizedPreviewSnapshot ||
        oldWidget.isPreviewContextCurrent != widget.isPreviewContextCurrent ||
        oldWidget.moduleId != widget.moduleId ||
        oldWidget.docType.name != widget.docType.name ||
        oldWidget.loadAuthorizedPreviewData !=
            widget.loadAuthorizedPreviewData ||
        oldWidget.loadCurrentPermittedFields !=
            widget.loadCurrentPermittedFields) {
      _previewRequest++;
      _saveRequest++;
      _preview = null;
      _previewError = null;
      _refreshDisplayedPermissions();
    }
  }

  bool get _contextCurrent => widget.isPreviewContextCurrent?.call() ?? true;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _previewRequest++;
    _permissionRefresh++;
    _saveRequest++;
    if (!mounted) return;
    setState(() {
      _preview = null;
      _previewError = null;
      _displayedPermittedFields = const {};
    });
    if (state == AppLifecycleState.resumed && _contextCurrent) {
      _refreshDisplayedPermissions();
    }
  }

  Future<void> _refreshDisplayedPermissions() async {
    final refresh = ++_permissionRefresh;
    try {
      final current = await widget.loadCurrentPermittedFields();
      if (!mounted || refresh != _permissionRefresh) return;
      setState(() {
        _displayedPermittedFields = _contextCurrent
            ? Set.unmodifiable(current)
            : const {};
        if (!_contextCurrent) _preview = null;
      });
    } catch (_) {
      if (!mounted || refresh != _permissionRefresh) return;
      setState(() => _displayedPermittedFields = const {});
    }
  }

  void _append(Map<String, dynamic> block) {
    if (_blocks.length >= PrintFormatDefinition.maxBlocks) return;
    setState(() => _blocks.add(block));
  }

  void _appendTable() {
    final tableName = _table;
    if (tableName == null) return;
    final field = _tableFields.where((item) => item.name == tableName);
    if (field.length != 1) return;
    final columns = _readableChildFields(field.single)
        .where((child) => _tableColumns.contains(child.name))
        .map((child) => child.name)
        .toList(growable: false);
    if (columns.isEmpty) return;
    _append({'type': 'table', 'field': tableName, 'columns': columns});
  }

  Map<String, dynamic> _metadata() {
    final id = _id.text.trim();
    final slug = widget.moduleId.toLowerCase().replaceAll(
      RegExp(r'[^a-z0-9]+'),
      '_',
    );
    return {
      'id': id,
      'version': _version,
      'docType': _initialDocType ?? widget.docType.name,
      'label': _label.text.trim(),
      'labelKey': 'extension.$slug.print.$id',
      'pageSize': _pageSize,
      'orientation': _orientation,
      if (_header.text.isNotEmpty) 'header': _header.text,
      if (_footer.text.isNotEmpty) 'footer': _footer.text,
      'blocks': _blocks
          .map((block) => Map<String, dynamic>.from(block))
          .toList(),
    };
  }

  String _suggestPrintLayoutId(String label) {
    final words = RegExp(r'[A-Za-z0-9]+')
        .allMatches(label.toLowerCase())
        .map((match) => match.group(0)!)
        .toList(growable: false);
    var base = words.isEmpty ? 'print_layout' : words.join('_');
    if (!RegExp(r'^[a-z]').hasMatch(base)) base = 'print_layout_$base';
    if (base.length > 64) {
      base = base.substring(0, 64).replaceFirst(RegExp(r'_+$'), '');
    }
    var candidate = base;
    var suffix = 2;
    while (widget.usedIds.any(
      (id) => id.toLowerCase() == candidate.toLowerCase(),
    )) {
      final tail = '_$suffix';
      final head = base.substring(
        0,
        (64 - tail.length).clamp(1, base.length).toInt(),
      );
      candidate = '$head$tail';
      suffix++;
    }
    return candidate;
  }

  PrintFormatDefinition _validatedDefinition(Set<String> permittedFields) {
    if (_initialDocType != null && _initialDocType != widget.docType.name) {
      throw const FormatException(
        'The saved layout belongs to a different DocType.',
      );
    }
    return PrintFormatDefinition.fromJson(
      _metadata(),
      moduleId: widget.moduleId,
      docTypes: [widget.docType],
      permittedFields: permittedFields,
    );
  }

  Future<void> _showPreview() async {
    final request = ++_previewRequest;
    final contextKey = widget.previewContextKey;
    setState(() {
      _preview = null;
      _previewError = null;
    });
    try {
      final Map<String, dynamic> sample;
      final Set<String> permittedFields;
      final loader = widget.loadAuthorizedPreviewSnapshot;
      if (loader != null) {
        final snapshot = await loader();
        if (!mounted ||
            request != _previewRequest ||
            contextKey != widget.previewContextKey ||
            !_contextCurrent) {
          return;
        }
        sample = snapshot.values;
        permittedFields = Set.unmodifiable(snapshot.permittedFields);
      } else {
        // Compatibility for existing isolated editor fixtures. Production
        // always supplies the single transaction-bound snapshot loader.
        sample = await widget.loadAuthorizedPreviewData();
        if (!mounted ||
            request != _previewRequest ||
            contextKey != widget.previewContextKey ||
            !_contextCurrent) {
          return;
        }
        // Permissions are read after the asynchronous row projection completes,
        // so a policy change during the fetch cannot authorize stale bindings.
        permittedFields = Set.unmodifiable(
          await widget.loadCurrentPermittedFields(),
        );
        if (!mounted ||
            request != _previewRequest ||
            contextKey != widget.previewContextKey ||
            !_contextCurrent) {
          return;
        }
        // Recheck the exact authorized projection after the field policy read.
        // This closes the gap where a row or child-row grant changes while the
        // editor is awaiting its field permissions. A changed projection is
        // discarded instead of being rendered from the earlier read.
        final confirmedSample = await widget.loadAuthorizedPreviewData();
        if (!mounted ||
            request != _previewRequest ||
            contextKey != widget.previewContextKey ||
            !_contextCurrent) {
          return;
        }
        if (jsonEncode(sample) != jsonEncode(confirmedSample)) {
          throw const ContractError(
            'PERMISSION_DENIED',
            'The authorized preview row changed while it was being loaded.',
          );
        }
      }
      if (!_contextCurrent) return;
      _permissionRefresh++;
      setState(() => _displayedPermittedFields = permittedFields);
      final definition = _validatedDefinition(permittedFields);
      final preview = definition.preview(Map.unmodifiable(sample));
      if (!mounted ||
          request != _previewRequest ||
          contextKey != widget.previewContextKey ||
          !_contextCurrent) {
        return;
      }
      setState(() {
        _preview = preview;
        _previewError = null;
      });
    } on ContractError catch (error) {
      if (!mounted ||
          request != _previewRequest ||
          contextKey != widget.previewContextKey ||
          !_contextCurrent) {
        return;
      }
      setState(() {
        _preview = null;
        _previewError = error.code;
      });
    } on FormatException catch (error) {
      if (!mounted ||
          request != _previewRequest ||
          contextKey != widget.previewContextKey ||
          !_contextCurrent) {
        return;
      }
      setState(() {
        _preview = null;
        _previewError = error.message;
      });
    } catch (_) {
      if (!mounted ||
          request != _previewRequest ||
          contextKey != widget.previewContextKey ||
          !_contextCurrent) {
        return;
      }
      setState(() {
        _preview = null;
        _previewError = 'AUTHORIZED_PREVIEW_UNAVAILABLE';
      });
    }
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final request = ++_saveRequest;
    final contextKey = widget.previewContextKey;
    try {
      final permittedFields = Set.unmodifiable(
        await widget.loadCurrentPermittedFields(),
      );
      if (!mounted ||
          request != _saveRequest ||
          contextKey != widget.previewContextKey ||
          !_contextCurrent) {
        return;
      }
      _permissionRefresh++;
      setState(() => _displayedPermittedFields = permittedFields);
      _validatedDefinition(permittedFields);
      Navigator.pop(context, _metadata());
    } on ContractError catch (error) {
      if (!mounted ||
          request != _saveRequest ||
          contextKey != widget.previewContextKey ||
          !_contextCurrent) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Layout is invalid: ${error.code}')),
      );
    } on FormatException catch (error) {
      if (!mounted ||
          request != _saveRequest ||
          contextKey != widget.previewContextKey ||
          !_contextCurrent) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Layout is invalid: ${error.message}')),
      );
    } catch (_) {
      if (!mounted ||
          request != _saveRequest ||
          contextKey != widget.previewContextKey ||
          !_contextCurrent) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Current permissions could not be verified.'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: VentioText(
      widget.initialMetadata == null
          ? 'native.ui.create_print_layout'
          : 'native.ui.edit_print_layout',
    ),
    content: SizedBox(
      width: 680,
      child: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextFormField(
                controller: _id,
                readOnly: widget.initialMetadata != null,
                onChanged: (_) => _idCustomized = true,
                decoration: InputDecoration(
                  labelText: context.ventioText('native.ui.print_layout_id'),
                ),
                validator: (value) {
                  final id = value?.trim() ?? '';
                  if (widget.usedIds.any(
                    (existing) => existing.toLowerCase() == id.toLowerCase(),
                  )) {
                    return context.ventioText(
                      'native.ui.print_format_id_in_use',
                    );
                  }
                  return RegExp(r'^[a-z][a-z0-9_]{0,63}$').hasMatch(id)
                      ? null
                      : context.ventioText(
                          'native.ui.invalid_print_layout_id',
                        );
                },
              ),
              TextFormField(
                controller: _label,
                onChanged: (label) {
                  if (!_idCustomized) {
                    _id.text = _suggestPrintLayoutId(label);
                  }
                },
                decoration: InputDecoration(
                  labelText: context.ventioText(
                    'native.ui.print_layout_label',
                  ),
                ),
                validator: (value) =>
                    value?.trim().isNotEmpty == true &&
                        value!.trim().length <= 120
                    ? null
                    : context.ventioText(
                        'native.ui.enter_print_layout_label',
                      ),
              ),
              TextFormField(
                controller: _header,
                maxLength: PrintFormatDefinition.maxTextLength,
                decoration: const InputDecoration(labelText: 'Header'),
              ),
              TextFormField(
                controller: _footer,
                maxLength: PrintFormatDefinition.maxTextLength,
                decoration: const InputDecoration(labelText: 'Footer'),
              ),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      initialValue: _pageSize,
                      decoration: const InputDecoration(labelText: 'Page size'),
                      items: const [
                        DropdownMenuItem(value: 'a4', child: Text('A4')),
                        DropdownMenuItem(
                          value: 'letter',
                          child: Text('Letter'),
                        ),
                      ],
                      onChanged: (value) => setState(() => _pageSize = value!),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      initialValue: _orientation,
                      decoration: const InputDecoration(
                        labelText: 'Orientation',
                      ),
                      items: const [
                        DropdownMenuItem(
                          value: 'portrait',
                          child: Text('Portrait'),
                        ),
                        DropdownMenuItem(
                          value: 'landscape',
                          child: Text('Landscape'),
                        ),
                      ],
                      onChanged: (value) =>
                          setState(() => _orientation = value!),
                    ),
                  ),
                ],
              ),
              if (_scalarFields.isNotEmpty)
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        initialValue:
                            _scalarFields.any((field) => field.name == _field)
                            ? _field
                            : null,
                        decoration: const InputDecoration(
                          labelText: 'Permitted field',
                        ),
                        items: _scalarFields
                            .map(
                              (field) => DropdownMenuItem(
                                value: field.name,
                                child: Text(field.label),
                              ),
                            )
                            .toList(growable: false),
                        onChanged: (value) => setState(() => _field = value),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Add field',
                      onPressed: _field == null
                          ? null
                          : () => _append({'type': 'field', 'field': _field}),
                      icon: const Icon(Icons.add),
                    ),
                  ],
                ),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      key: const ValueKey('s090-static-text'),
                      controller: _text,
                      maxLength: PrintFormatDefinition.maxTextLength,
                      decoration: const InputDecoration(
                        labelText: 'Static text block',
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Add text',
                    onPressed: _text.text.isEmpty
                        ? null
                        : () => _append({'type': 'text', 'text': _text.text}),
                    icon: const Icon(Icons.add),
                  ),
                ],
              ),
              if (_tableFields.isNotEmpty)
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        initialValue:
                            _tableFields.any((field) => field.name == _table)
                            ? _table
                            : null,
                        decoration: const InputDecoration(
                          labelText: 'Permitted child table',
                        ),
                        items: _tableFields
                            .map(
                              (field) => DropdownMenuItem(
                                value: field.name,
                                child: Text(field.label),
                              ),
                            )
                            .toList(growable: false),
                        onChanged: (value) => setState(() {
                          _table = value;
                          final selected = _tableFields.where(
                            (field) => field.name == value,
                          );
                          _tableColumns = selected.length == 1
                              ? _readableChildFields(
                                  selected.single,
                                ).map((field) => field.name).toSet()
                              : <String>{};
                        }),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Add table',
                      onPressed: _table == null ? null : _appendTable,
                      icon: const Icon(Icons.add),
                    ),
                  ],
                ),
              if (_table != null)
                Wrap(
                  spacing: 8,
                  children: _tableFields
                      .where((field) => field.name == _table)
                      .expand(_readableChildFields)
                      .map(
                        (field) => FilterChip(
                          label: Text(field.label),
                          selected: _tableColumns.contains(field.name),
                          onSelected: (selected) => setState(() {
                            if (selected &&
                                _tableColumns.length <
                                    PrintFormatDefinition.maxColumnsPerTable) {
                              _tableColumns.add(field.name);
                            } else if (!selected) {
                              _tableColumns.remove(field.name);
                            }
                          }),
                        ),
                      )
                      .toList(growable: false),
                ),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: _blocks.length >= PrintFormatDefinition.maxBlocks
                      ? null
                      : () => _append({'type': 'page_break'}),
                  icon: const Icon(Icons.insert_page_break_outlined),
                  label: const Text('Add page break'),
                ),
              ),
              for (var index = 0; index < _blocks.length; index++)
                ListTile(
                  dense: true,
                  title: Text(_blockLabel(_blocks[index])),
                  leading: IconButton(
                    tooltip: 'Move up',
                    onPressed: index == 0
                        ? null
                        : () => setState(() {
                            final block = _blocks.removeAt(index);
                            _blocks.insert(index - 1, block);
                          }),
                    icon: const Icon(Icons.arrow_upward),
                  ),
                  trailing: IconButton(
                    tooltip: 'Remove block',
                    onPressed: () => setState(() => _blocks.removeAt(index)),
                    icon: const Icon(Icons.remove_circle_outline),
                  ),
                ),
              OutlinedButton.icon(
                onPressed: _blocks.isEmpty ? null : () => _showPreview(),
                icon: const Icon(Icons.preview_outlined),
                label: const Text('Preview authorized data'),
              ),
              if (_previewError != null)
                Text(
                  'Preview unavailable: $_previewError',
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              if (_contextCurrent && _preview != null) _buildPreview(_preview!),
            ],
          ),
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(onPressed: () => _save(), child: const Text('Save layout')),
    ],
  );

  String _blockLabel(Map<String, dynamic> block) {
    final type = block['type'];
    if (type == 'field') {
      final name = block['field'];
      return _scalarFields.any((field) => field.name == name)
          ? 'Field: $name'
          : 'Unavailable block (permission changed)';
    }
    if (type == 'table') {
      final name = block['field'];
      final tables = _tableFields.where((field) => field.name == name);
      final columns = block['columns'];
      if (tables.length != 1 ||
          columns is! List ||
          columns.any(
            (column) => !_readableChildFields(
              tables.single,
            ).any((field) => field.name == column),
          )) {
        return 'Unavailable block (permission changed)';
      }
      return 'Table: $name (${columns.join(', ')})';
    }
    if (type == 'text') return 'Text: ${block['text']}';
    return 'Page break';
  }

  Widget _buildPreview(PrintLayoutPreview preview) => Card(
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('${preview.pageSize.toUpperCase()} · ${preview.orientation}'),
          if (preview.header != null) Text(preview.header!),
          for (final element in preview.elements)
            switch (element) {
              PrintPreviewText(:final value) => Text(value),
              PrintPreviewTable(:final columns, :final rows) => DataTable(
                columns: columns
                    .map((name) => DataColumn(label: Text(name)))
                    .toList(),
                rows: rows
                    .map(
                      (row) => DataRow(
                        cells: row
                            .map((value) => DataCell(Text(value)))
                            .toList(),
                      ),
                    )
                    .toList(),
              ),
              PrintPreviewPageBreak() => const Divider(),
            },
          if (preview.footer != null) Text(preview.footer!),
        ],
      ),
    ),
  );
}
