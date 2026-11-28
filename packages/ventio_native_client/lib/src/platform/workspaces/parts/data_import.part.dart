part of '../workspace_page.dart';

class _ImportPage extends StatefulWidget {
  const _ImportPage({
    required this.bundle,
    required this.definition,
    required this.profile,
    required this.request,
    required this.store,
  });
  final ExtensionBundle bundle;
  final DocTypeDefinition definition;
  final HostConnectionProfile profile;
  final _Request request;
  final WorkspaceStore store;
  @override
  State<_ImportPage> createState() => _ImportPageState();
}

class _ImportPageState extends State<_ImportPage> {
  final _csv = TextEditingController();
  List<String> _headers = [];
  final Map<String, String> _mapping = {};
  String? _idHeader;
  List<dynamic>? _preview;
  List<FieldDefinition> _fields = [];
  int? _schemaVersion;
  String? _error;
  bool _busy = false;
  @override
  void initState() {
    super.initState();
    _metadata();
  }

  @override
  void dispose() {
    _csv.dispose();
    super.dispose();
  }

  Future<void> _metadata() async {
    try {
      final result = await widget.request('metadata/effective', {
        'moduleId': widget.bundle.moduleId,
        'moduleVersion': widget.bundle.version,
        'docType': widget.definition.name,
      });
      final definition = ExtensionBundle.fromJson(
        requireMap(result['package'], 'package'),
      ).docTypes.singleWhere((item) => item.name == widget.definition.name);
      if (mounted) {
        setState(
          () => _fields = definition.fields
              .where(
                (field) => !field.readOnly && field.calculation == null && true,
              )
              .toList(),
        );
      }
    } catch (error) {
      _fail(error);
    }
  }

  void _fail(Object error) {
    if (!mounted) return;
    setState(() {
      _busy = false;
      _preview = null;
      _error = switch (error) {
        ContractError(:final details) => details,
        HostPackageTransportException(:final code) => code,
        _ => 'IMPORT_UNAVAILABLE',
      };
    });
  }

  void _readHeaders() {
    try {
      final rows = StructuredCsv.decode(_csv.text);
      setState(() {
        _headers = rows.first;
        _idHeader = _headers.contains('recordId') ? 'recordId' : _headers.first;
        _mapping.clear();
        _preview = null;
        _error = null;
      });
    } catch (error) {
      _fail(error);
    }
  }

  Future<void> _validate() async {
    setState(() {
      _busy = true;
      _preview = null;
      _error = null;
    });
    try {
      final result = await widget.request('imports/preview', {
        'moduleId': widget.bundle.moduleId,
        'moduleVersion': widget.bundle.version,
        'docType': widget.definition.name,
        'csv': _csv.text,
        'mapping': _mapping,
        'recordIdHeader': _idHeader,
      });
      if (mounted) {
        setState(() {
          _preview = requireList(result, 'rows');
          _schemaVersion = requireInt(result, 'schemaVersion', min: 1);
          _busy = false;
        });
      }
    } catch (error) {
      _fail(error);
    }
  }

  Future<void> _stage() async {
    setState(() => _busy = true);
    try {
      final batches = <List<Map<String, dynamic>>>[];
      final sourceRows = <String, int>{};
      var batch = <Map<String, dynamic>>[];
      for (final raw in _preview!) {
        final row = requireMap(raw, 'row');
        if (requireList(row, 'errors').isNotEmpty) continue;
        final command = ExtensionRecordCommand.create(
          commandId: createCommandId(),
          tenantId: widget.profile.tenantId,
          companyId: widget.profile.companyId,
          branchId: widget.profile.branchId,
          recordId: requireString(row, 'recordId'),
          actorId: widget.profile.actorId!,
          deviceId: widget.profile.deviceId!,
          moduleId: widget.bundle.moduleId,
          moduleVersion: widget.bundle.version,
          docType: widget.definition.name,
          schemaVersion: _schemaVersion!,
          values: requireMap(row['values'], 'values'),
        );
        if (batch.length == 25 ||
            utf8
                    .encode(
                      canonicalJson([...batch, command.envelope.original]),
                    )
                    .length >
                49152) {
          if (batch.isEmpty) {
            throw const ContractError(
              'ROW_TOO_LARGE',
              'A row exceeds the import batch size.',
            );
          }
          batches.add(batch);
          batch = [];
        }
        sourceRows[command.envelope.commandId] = requireInt(
          row,
          'rowNumber',
          min: 2,
        );
        batch.add(command.envelope.original);
      }
      if (batch.isNotEmpty) batches.add(batch);
      if (batches.isEmpty) {
        throw const ContractError(
          'EMPTY_IMPORT',
          'No valid rows are available.',
        );
      }
      await widget.store.stageJobs(
        batches,
        importId: createCommandId(),
        sourceRows: sourceRows,
      );
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      _fail(error);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: VentioText(
        'native.wave2.import_csv_b996b0f7',
        params: {'v0': (widget.definition.label)},
      ),
    ),
    body: ListView(
      padding: const EdgeInsets.all(20),
      children: [
        const VentioText(
          'native.wave2.create_records_from_utf_8_csv_maximum_500_rows_h_2a840a66',
        ),
        TextField(
          controller: _csv,
          maxLines: 8,
          decoration: InputDecoration(
            labelText: context.ventioText('native.wave2.csv_content_af497e28'),
          ),
          onChanged: (_) => setState(() {
            _preview = null;
            _headers = [];
            _mapping.clear();
          }),
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton(
            onPressed: _busy ? null : _readHeaders,
            child: const VentioText('native.wave2.read_headers_cad53df4'),
          ),
        ),
        if (_headers.isNotEmpty) ...[
          DropdownButtonFormField<String>(
            isExpanded: true,
            initialValue: _idHeader,
            decoration: InputDecoration(
              labelText: context.ventioText(
                'native.wave2.record_id_column_286e88e6',
              ),
            ),
            items: [
              for (final header in _headers)
                DropdownMenuItem(value: header, child: Text(header)),
            ],
            onChanged: (value) => setState(() {
              _idHeader = value;
              _mapping.remove(value);
              _preview = null;
            }),
          ),
          for (final header in _headers.where((item) => item != _idHeader))
            DropdownButtonFormField<String>(
              isExpanded: true,
              decoration: InputDecoration(labelText: header),
              items: [
                const DropdownMenuItem(
                  value: '',
                  child: VentioText('native.wave2.ignore_column_5151f9e5'),
                ),
                for (final field in _fields)
                  DropdownMenuItem(value: field.name, child: Text(field.label)),
              ],
              onChanged: (value) => setState(() {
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
            child: FilledButton(
              onPressed: _busy || _mapping.isEmpty ? null : _validate,
              child: const VentioText(
                'native.wave2.validate_with_host_30c3751c',
              ),
            ),
          ),
        ],
        if (_busy) const LinearProgressIndicator(),
        if (_error != null) Text(_error!),
        if (_preview != null) ...[
          for (final raw in _preview!)
            ListTile(
              title: VentioText(
                'native.wave2.row_15d860a1',
                params: {
                  'v0': ((raw as Map)['rowNumber']),
                  'v1': (raw['recordId']),
                },
              ),
              subtitle: Text(
                (raw['errors'] as List).isEmpty
                    ? 'Valid provisional row'
                    : (raw['errors'] as List).join(', '),
              ),
            ),
          FilledButton(
            onPressed: _busy ? null : _stage,
            child: const VentioText(
              'native.wave2.submit_valid_rows_as_host_jobs_e266c3b4',
            ),
          ),
        ],
      ],
    ),
  );
}
