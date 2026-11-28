part of '../workspace_page.dart';

typedef _Request =
    Future<Map<String, dynamic>> Function(
      String action,
      Map<String, Object?> body,
    );

class _ViewEditor extends StatefulWidget {
  const _ViewEditor({required this.body, required this.definition});
  final Map<String, dynamic> body;
  final DocTypeDefinition definition;
  @override
  State<_ViewEditor> createState() => _ViewEditorState();
}

class _ViewEditorState extends State<_ViewEditor> {
  late final _title = TextEditingController(
    text: widget.body['title'] as String,
  );
  late final _search = TextEditingController(
    text: widget.body['search'] as String,
  );
  late final _filter = TextEditingController();
  late final _columns = Set<String>.from(widget.body['columns'] as List);
  late String? _sort = widget.body['sortField'] as String?;
  late bool _descending = widget.body['descending'] as bool;
  String? _filterField;
  String? _error;
  @override
  void dispose() {
    _title.dispose();
    _search.dispose();
    _filter.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const VentioText('native.wave2.saved_record_view_e2c68077'),
    content: SizedBox(
      width: 600,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _title,
              decoration: InputDecoration(
                labelText: context.ventioText('native.wave2.title_7e8cd205'),
              ),
            ),
            TextField(
              controller: _search,
              decoration: InputDecoration(
                labelText: context.ventioText('native.wave2.search_49c266ba'),
              ),
            ),
            DropdownButtonFormField<String>(
              isExpanded: true,
              initialValue: _sort,
              decoration: InputDecoration(
                labelText: context.ventioText(
                  'native.wave2.sort_field_e6d34452',
                ),
              ),
              items: [
                for (final field in widget.definition.fields)
                  DropdownMenuItem(value: field.name, child: Text(field.label)),
              ],
              onChanged: (value) => setState(() => _sort = value),
            ),
            SwitchListTile(
              title: const VentioText('native.wave2.descending_order_d1439cc4'),
              value: _descending,
              onChanged: (value) => setState(() => _descending = value),
            ),
            DropdownButtonFormField<String>(
              isExpanded: true,
              decoration: InputDecoration(
                labelText: context.ventioText(
                  'native.wave2.add_an_exact_filter_c8bc2ef3',
                ),
              ),
              items: [
                for (final field in widget.definition.fields.where(
                  (item) => item.type == 'text',
                ))
                  DropdownMenuItem(value: field.name, child: Text(field.label)),
              ],
              onChanged: (value) => _filterField = value,
            ),
            TextField(
              controller: _filter,
              decoration: InputDecoration(
                labelText: context.ventioText(
                  'native.wave2.filter_value_d9542a27',
                ),
              ),
            ),
            Wrap(
              spacing: 8,
              children: [
                for (final field in widget.definition.fields)
                  FilterChip(
                    label: Text(field.label),
                    selected: _columns.contains(field.name),
                    onSelected: (selected) => setState(() {
                      selected
                          ? _columns.add(field.name)
                          : _columns.remove(field.name);
                    }),
                  ),
              ],
            ),
            if (_error != null) Text(_error!),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const VentioText('native.wave2.cancel_19766ed6'),
      ),
      FilledButton(
        onPressed: () {
          try {
            final result = {
              ...widget.body,
              'title': _title.text,
              'search': _search.text,
              'sortField': _sort,
              'descending': _descending,
              'columns': _columns.toList(),
              'filters': {
                ...requireMap(widget.body['filters'], 'filters'),
                ?_filterField: _filter.text,
              },
            };
            SavedRecordView.fromJson(result);
            Navigator.pop(context, result);
          } on ContractError catch (error) {
            setState(() => _error = error.details);
          }
        },
        child: const VentioText('native.wave2.save_local_draft_960fc7ca'),
      ),
    ],
  );
}

class _RecordViewPage extends StatefulWidget {
  const _RecordViewPage({
    required this.view,
    required this.request,
    required this.editRecord,
  });
  final SavedRecordView view;
  final _Request request;
  final Future<void> Function(
    Map<String, dynamic> view,
    Map<String, dynamic>? record,
  )
  editRecord;
  @override
  State<_RecordViewPage> createState() => _RecordViewPageState();
}

class _RecordViewPageState extends State<_RecordViewPage> {
  Map<String, dynamic>? _result;
  String? _error, _cursor;
  bool _busy = false;
  @override
  void initState() {
    super.initState();
    _load();
  }

  List<String> get _visibleColumns {
    if (_result == null) return const [];
    final readable = strings(
      requireList(_result!, 'readableFields'),
      'readableFields',
    ).toSet();
    return strings(
      requireList(widget.view.json, 'columns'),
      'columns',
    ).where(readable.contains).toList();
  }

  Map<String, Object?> get _query => {...widget.view.json}
    ..remove('title')
    ..remove('contractVersion');
  Future<void> _load({bool next = false}) async {
    setState(() {
      _busy = true;
      _error = null;
      if (!next) _cursor = null;
      _result = null;
    });
    try {
      final result = await widget.request('records/query', {
        ..._query,
        'columns': <String>[],
        'cursor': _cursor,
      });
      if (mounted) {
        setState(() {
          _result = result;
          _busy = false;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = error is HostPackageTransportException
              ? error.code
              : 'RECORDS_UNAVAILABLE';
          _busy = false;
        });
      }
    }
  }

  Future<void> _export() async {
    final columns = _visibleColumns;
    if (columns.isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
      _result = null;
    });
    try {
      final result = await widget.request('exports/page', {
        ..._query,
        'columns': columns,
        'cursor': _cursor,
      });
      if (!mounted) return;
      final copy = await showDialog<bool>(
        context: context,
        builder: (_) => AlertDialog(
          title: const VentioText(
            'native.wave2.csv_export_current_page_1e618968',
          ),
          content: SingleChildScrollView(
            child: SelectableText(
              requireString(result, 'csv', nonEmpty: false),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const VentioText('native.wave2.close_7d9eb7ac'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const VentioText('native.wave2.copy_csv_e64fbdd5'),
            ),
          ],
        ),
      );
      if (copy == true) {
        await Clipboard.setData(ClipboardData(text: result['csv'] as String));
      }
      await _load(next: true);
    } catch (error) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = error is HostPackageTransportException
              ? error.code
              : 'EXPORT_UNAVAILABLE';
        });
      }
    }
  }

  Future<void> _lookupHistory() async {
    final id = TextEditingController();
    try {
      final record = await showDialog<String>(
        context: context,
        builder: (_) => AlertDialog(
          title: const VentioText('native.wave2.lookup_document_history'),
          content: TextField(
            controller: id,
            decoration: InputDecoration(
              labelText: context.ventioText(
                'native.wave2.record_id_including_deleted',
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const VentioText('native.wave2.cancel_19766ed6'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, id.text.trim()),
              child: const VentioText('native.wave2.lookup_document_history'),
            ),
          ],
        ),
      );
      if (record == null || record.isEmpty || !mounted) return;
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => DocumentActivityPage(
            request: widget.request,
            binding: {
              'moduleId': widget.view.json['moduleId'],
              'moduleVersion': widget.view.json['moduleVersion'],
              'docType': widget.view.json['docType'],
              'recordId': record,
            },
          ),
        ),
      );
    } finally {
      id.dispose();
    }
  }

  Future<void> _detail(Map<String, dynamic> record) async {
    try {
      // Re-read the visible record immediately before opening detail so a
      // revoked field grant cannot leave an older list snapshot in the dialog.
      final current = await widget.request('records/query', {
        ..._query,
        'columns': <String>[],
        'search': '',
        'sortField': null,
        'filters': <String, dynamic>{},
        'limit': 1,
        'cursor': null,
        'recordId': record['recordId'],
      });
      final matches = requireList(current, 'records')
          .map((item) => requireMap(item, 'record'))
          .where((item) => item['recordId'] == record['recordId'])
          .toList();
      if (matches.length != 1 || !mounted) return;
      final values = requireMap(matches.single['values'], 'values');
      final metadata = await widget.request('metadata/effective', {
        'moduleId': widget.view.json['moduleId'],
        'moduleVersion': widget.view.json['moduleVersion'],
        'docType': widget.view.json['docType'],
      });
      final definition =
          ExtensionBundle.fromJson(requireMap(metadata['package'], 'package'))
              .docTypes
              .singleWhere((item) => item.name == widget.view.json['docType']);
      final fields = {for (final field in definition.fields) field.name: field};
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (_) => AlertDialog(
          title: Text(record['recordId'] as String),
          content: SizedBox(
            width: 600,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final name in definition.detailFields.where(
                    values.containsKey,
                  ))
                    ListTile(
                      title: Text(fields[name]!.label),
                      subtitle: SelectableText('${values[name] ?? ''}'),
                    ),
                  const Divider(),
                  TextButton.icon(
                    icon: const Icon(Icons.history),
                    label: const VentioText(
                      'native.wave2.open_authorized_document_activity_75b54388',
                    ),
                    onPressed: () {
                      Navigator.pop(context);
                      Navigator.of(context).push<void>(
                        MaterialPageRoute(
                          builder: (_) => DocumentActivityPage(
                            request: widget.request,
                            binding: {
                              'moduleId': widget.view.json['moduleId'],
                              'moduleVersion':
                                  widget.view.json['moduleVersion'],
                              'docType': widget.view.json['docType'],
                              'recordId': record['recordId'],
                            },
                          ),
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () async {
                Navigator.pop(context);
                await widget.editRecord(widget.view.json, matches.single);
              },
              child: const VentioText(
                'native.wave2.edit_provisional_draft_dc2fefe0',
              ),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const VentioText('native.wave2.close_7d9eb7ac'),
            ),
          ],
        ),
      );
    } catch (error) {
      if (mounted) {
        setState(() {
          _result = null;
          _error = error is HostPackageTransportException
              ? error.code
              : 'HISTORY_UNAVAILABLE';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final records = _result == null
        ? <dynamic>[]
        : requireList(_result!, 'records');
    final columns = _visibleColumns;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.view.json['title'] as String),
        actions: [
          IconButton(
            onPressed: _busy ? null : _lookupHistory,
            tooltip: context.ventioText('native.wave2.lookup_document_history'),
            icon: const Icon(Icons.history),
          ),
          IconButton(
            onPressed: _busy
                ? null
                : () async {
                    setState(() {
                      _result = null;
                      _busy = true;
                    });
                    await widget.editRecord(widget.view.json, null);
                    if (mounted) await _load();
                  },
            tooltip: context.ventioText(
              'native.wave2.new_provisional_record_f47a13fc',
            ),
            icon: const Icon(Icons.add),
          ),
          IconButton(
            onPressed: _busy || _visibleColumns.isEmpty ? null : _export,
            tooltip: context.ventioText(
              'native.wave2.export_current_page_as_csv_b45b4c10',
            ),
            icon: const Icon(Icons.download),
          ),
          IconButton(
            onPressed: _busy ? null : () => _load(),
            tooltip: context.ventioText('native.wave2.refresh_0e916101'),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: Column(
        children: [
          if (_busy) const LinearProgressIndicator(),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.all(24),
              child: VentioText(
                'native.wave2.data_unavailable_or_access_denied_291bc5c5',
                params: {'v0': (_error)},
              ),
            ),
          if (!_busy && _error == null && records.isEmpty)
            const Padding(
              padding: EdgeInsets.all(24),
              child: VentioText(
                'native.wave2.no_records_match_this_view_3bec7146',
              ),
            ),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) => constraints.maxWidth < 650
                  ? ListView(
                      children: [
                        for (final raw in records)
                          ListTile(
                            title: Text((raw as Map)['recordId'] as String),
                            subtitle: Text(
                              columns
                                  .map(
                                    (field) =>
                                        '$field: ${(raw['values'] as Map)[field] ?? ''}',
                                  )
                                  .join('\n'),
                            ),
                            onTap: () => _detail(requireMap(raw, 'record')),
                          ),
                      ],
                    )
                  : SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: SingleChildScrollView(
                        child: DataTable(
                          columns: [
                            const DataColumn(
                              label: VentioText('native.wave2.record_bfdd5106'),
                            ),
                            for (final field in columns)
                              DataColumn(label: Text(field)),
                          ],
                          rows: [
                            for (final raw in records)
                              DataRow(
                                cells: [
                                  DataCell(
                                    Text((raw as Map)['recordId'] as String),
                                    onTap: () =>
                                        _detail(requireMap(raw, 'record')),
                                  ),
                                  for (final field in columns)
                                    DataCell(
                                      Text(
                                        '${(raw['values'] as Map)[field] ?? ''}',
                                      ),
                                    ),
                                ],
                              ),
                          ],
                        ),
                      ),
                    ),
            ),
          ),
          if (_result?['hasMore'] == true)
            FilledButton(
              onPressed: _busy
                  ? null
                  : () {
                      _cursor = _result!['nextCursor'] as String;
                      _load(next: true);
                    },
              child: const VentioText('native.wave2.next_page_c08ac736'),
            ),
        ],
      ),
    );
  }
}

/// Edits a validated overlay while retaining its immutable package binding.
