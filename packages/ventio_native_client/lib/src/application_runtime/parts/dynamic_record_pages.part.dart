part of '../../application_builder/extension_studio_page.dart';

class DynamicRecordFormPage extends StatefulWidget {
  const DynamicRecordFormPage({
    required this.store,
    this.queue,
    this.applicationService,
    required this.moduleId,
    required this.definition,
    required this.scope,
    this.moduleVersion,
    this.hostProfile,
    this.credentialVault,
    this.hostPackageClientFactory,
    this.record,
    this.initialValues,
    this.initialChangedFields = const {},
    this.initialRecordId,
    this.readableFields,
    this.writableFields,
    this.creatableFields,
    this.previewOnly = false,
    this.submitGovernedDraft,
    this.referenceLoader,
    super.key,
  });

  final LocalExtensionStore store;
  final LocalCommandQueue? queue;
  final LocalApplicationService? applicationService;
  final String moduleId;
  final DocTypeDefinition definition;
  final RecordScope scope;
  final String? moduleVersion;
  final HostConnectionProfile? hostProfile;
  final HostCredentialVault? credentialVault;
  final HostExtensionPackageClientFactory? hostPackageClientFactory;
  final LocalExtensionRecord? record;
  final Map<String, dynamic>? initialValues;
  final Set<String> initialChangedFields;
  final String? initialRecordId;
  final Set<String>? readableFields;
  final Set<String>? writableFields;
  final Set<String>? creatableFields;
  final bool previewOnly;

  /// Optional persistence adapter for separately governed effective metadata.
  /// The default Wave 1 local-record and command behavior remains unchanged.
  final Future<void> Function(String recordId, Map<String, dynamic> values)?
  submitGovernedDraft;
  final Future<List<LocalExtensionRecord>> Function(String docType)?
  referenceLoader;

  @override
  State<DynamicRecordFormPage> createState() => _DynamicRecordFormPageState();
}

class _DynamicRecordFormPageState extends State<DynamicRecordFormPage> {
  LocalApplicationService get _applications =>
      widget.applicationService ?? LocalApplicationService(widget.store);

  final _formKey = GlobalKey<FormState>();
  String? _newRecordId;
  final Map<String, TextEditingController> _controllers = {};
  // A missing protected value is unknown, never an empty value. Replacement
  // requires explicit intent for every field, including booleans and tables.
  final Set<String> _replaceProtected = {};
  Map<String, dynamic> _initialControlValues = {};
  final Map<String, bool?> _booleans = {};
  final Map<String, String?> _selections = {};
  final Map<String, List<LocalExtensionRecord>> _references = {};
  final Map<String, List<Map<String, dynamic>>> _childRows = {};
  final Map<String, List<Object>> _childRowKeys = {};
  bool _loadingReferences = false;
  bool _saving = false;

  Set<String> get _effectiveReadableFields =>
      widget.readableFields ??
      widget.definition.fields
          .where((field) => field.readPermission == null)
          .map((field) => field.name)
          .toSet();

  Set<String> get _effectiveWritableFields =>
      widget.writableFields ??
      widget.definition.fields
          .where((field) => field.writePermission == null)
          .map((field) => field.name)
          .toSet();

  Set<String> get _effectiveCreatableFields =>
      widget.creatableFields ??
      widget.definition.fields
          .where(
            (field) =>
                field.writePermission == null && field.readPermission == null,
          )
          .map((field) => field.name)
          .toSet();

  bool _isEditable(FieldDefinition field) => widget.previewOnly
      ? !field.readOnly
      : widget.record == null
      ? !field.readOnly && _effectiveCreatableFields.contains(field.name)
      : !field.readOnly && _effectiveWritableFields.contains(field.name);

  bool get _canSaveOperation {
    final editing = widget.record != null;
    if (!widget.definition.operations.contains(editing ? 'update' : 'create')) {
      return false;
    }
    if (editing) return _formFields.any(_isEditable);
    final requiredFields = widget.definition.fields.where(
      (field) =>
          field.required && !field.hasDefault && field.calculation == null,
    );
    return requiredFields.every(
      (field) => _effectiveCreatableFields.contains(field.name),
    );
  }

  List<FieldDefinition> get _formFields {
    final byName = {
      for (final field in widget.definition.fields) field.name: field,
    };
    return widget.definition.formFields
        .map((name) => byName[name]!)
        .where(
          (field) =>
              widget.previewOnly ||
              (widget.record == null
                  ? _effectiveCreatableFields.contains(field.name) ||
                        (field.readOnly &&
                            _effectiveReadableFields.contains(field.name))
                  : _effectiveReadableFields.contains(field.name) ||
                        _effectiveWritableFields.contains(field.name)),
        )
        .toList(growable: false);
  }

  @override
  void initState() {
    super.initState();
    _newRecordId = widget.initialRecordId;
    if (widget.record == null && widget.definition.namingSeries != null) {
      _newRecordId ??= createCommandId();
    }
    final creationDefaults = widget.record == null
        ? widget.store.defaultValuesForNewRecord(widget.definition)
        : const <String, dynamic>{};
    for (final field in _formFields) {
      final initialValues = widget.initialValues;
      final canRead =
          widget.previewOnly || _effectiveReadableFields.contains(field.name);
      final value = !canRead
          ? null
          : initialValues != null && initialValues.containsKey(field.name)
          ? initialValues[field.name]
          : widget.record != null &&
                widget.record!.values.containsKey(field.name)
          ? widget.record!.values[field.name]
          : creationDefaults[field.name];
      final displayValue =
          value == null && widget.definition.namingSeries?.field == field.name
          ? widget.hostProfile == null
                ? null
                : widget.definition.namingSeries!.provisionalName(_newRecordId!)
          : value;
      if (field.type == 'boolean') {
        _booleans[field.name] = displayValue as bool?;
      } else if (field.type == 'enum' || field.type == 'reference') {
        _selections[field.name] = displayValue as String?;
      } else if (field.type == 'table' && field.childDocType != null) {
        final child = field.childDocType!;
        final sourceRows = displayValue is List
            ? displayValue.whereType<Map>().toList()
            : [];
        _childRows[field.name] = [
          for (final row in sourceRows)
            {
              if (row[childRowIdentityKey] is String)
                childRowIdentityKey: row[childRowIdentityKey],
              for (final childField in child.fields)
                if (row.containsKey(childField.name))
                  childField.name: row[childField.name],
            },
        ];
        _childRowKeys[field.name] = List<Object>.generate(
          sourceRows.length,
          (index) =>
              sourceRows[index][childRowIdentityKey] as String? ?? Object(),
        );
      } else if (field.type == 'table') {
        _controllers[field.name] = TextEditingController(
          text: displayValue == null ? '[]' : jsonEncode(displayValue),
        );
      } else {
        _controllers[field.name] = TextEditingController(
          text: displayValue?.toString() ?? '',
        );
      }
    }
    _initialControlValues = requireMap(
      jsonDecode(canonicalJson(_values(changedOnly: false))),
      'initial controls',
    );
    _loadNumberPreview();
    _loadReferences();
  }

  Future<void> _loadNumberPreview() async {
    final series = widget.definition.namingSeries;
    if (widget.previewOnly ||
        widget.record != null ||
        widget.hostProfile != null ||
        series == null) {
      return;
    }
    try {
      final preview = await _applications.previewDocumentNumber(
        moduleId: widget.moduleId,
        docTypeName: widget.definition.name,
        scope: widget.scope,
      );
      if (!mounted || preview == null) return;
      _controllers[series.field]?.text = preview;
      _initialControlValues[series.field] = preview;
      setState(() {});
    } on Object {
      // The display remains empty if metadata is not active yet; allocation
      // still happens only in the record-create transaction.
    }
  }

  @override
  void dispose() {
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _loadReferences() async {
    final references = <({String key, String docType})>[];
    for (final field in _formFields) {
      if (field.type == 'reference') {
        references.add((key: field.name, docType: field.referenceTo!));
      }
      if (field.type == 'table') {
        for (final childField
            in field.childDocType?.fields ?? const <FieldDefinition>[]) {
          if (childField.type == 'reference') {
            references.add((
              key: '${field.name}.${childField.name}',
              docType: childField.referenceTo!,
            ));
          }
        }
      }
    }
    if (references.isEmpty) return;
    setState(() => _loadingReferences = true);
    try {
      for (final reference in references) {
        if (widget.previewOnly) {
          final loader = widget.referenceLoader;
          _references[reference.key] = loader == null
              ? const <LocalExtensionRecord>[]
              : await loader(reference.docType);
        } else if (widget.referenceLoader != null) {
          _references[reference.key] = await widget.referenceLoader!(
            reference.docType,
          );
        } else if (widget.definition.hierarchy?.parentField == reference.key) {
          _references[reference.key] = await _applications
              .listHierarchyParentCandidates(
                moduleId: widget.moduleId,
                docTypeName: widget.definition.name,
                scope: widget.scope,
                currentRecordId: widget.record?.recordId ?? _newRecordId,
              );
        } else {
          _references[reference.key] = await _applications.listRecords(
            moduleId: widget.moduleId,
            docTypeName: reference.docType,
            scope: widget.scope,
            limit: 500,
          );
        }
      }
    } catch (_) {
      // A reference list can be empty in a preview; saving still validates it.
    } finally {
      if (mounted) setState(() => _loadingReferences = false);
    }
  }

  Map<String, dynamic> _values({bool changedOnly = true}) {
    final values = <String, dynamic>{};
    for (final field in _formFields) {
      if (!_isEditable(field)) continue;
      if (widget.record != null &&
          !_effectiveReadableFields.contains(field.name) &&
          !_replaceProtected.contains(field.name)) {
        continue;
      }
      if (field.type == 'table' && field.childDocType != null) {
        values[field.name] = [
          for (final row in _childRows[field.name] ?? const [])
            Map<String, dynamic>.of(row),
        ];
        continue;
      }
      if (field.type == 'boolean') {
        values[field.name] = _booleans[field.name];
      } else if (field.type == 'enum' || field.type == 'reference') {
        values[field.name] = _selections[field.name];
      } else {
        final raw = _controllers[field.name]!.text.trim();
        if (raw.isEmpty) {
          values[field.name] = null;
        } else if (field.type == 'table') {
          try {
            values[field.name] = jsonDecode(raw);
          } on FormatException {
            values[field.name] = raw;
          }
        } else if (field.type == 'integer') {
          values[field.name] = int.tryParse(raw);
        } else if (field.type == 'decimal') {
          values[field.name] = num.tryParse(raw);
        } else {
          values[field.name] = raw;
        }
      }
    }
    if (changedOnly && widget.record != null) {
      if (widget.submitGovernedDraft != null) {
        values.removeWhere(
          (name, value) =>
              _effectiveReadableFields.contains(name) &&
              !widget.initialChangedFields.contains(name) &&
              canonicalJson(value) ==
                  canonicalJson(_initialControlValues[name]),
        );
      } else {
        // An absent optional field on a historical record must remain absent
        // when the user edits an unrelated field.
        values.removeWhere(
          (name, value) =>
              !widget.record!.values.containsKey(name) &&
              canonicalJson(value) ==
                  canonicalJson(_initialControlValues[name]),
        );
      }
    }
    return values;
  }

  Future<void> _save() async {
    if (widget.previewOnly) return;
    final operation = widget.record == null ? 'create' : 'update';
    if (!widget.definition.operations.contains(operation)) {
      _message('native.ui.form_operation_not_declared');
      return;
    }
    if (!_formKey.currentState!.validate()) return;
    // A governed patch may omit protected dependencies. Only the Host can
    // calculate against their stored values; the client never guesses them.
    Map<String, dynamic> values;
    try {
      values = widget.submitGovernedDraft != null
          ? _values()
          : widget.definition.calculateValues(_values(), applyDefaults: false);
    } on ContractError {
      _message('native.ui.correct_form_errors_before_saving');
      return;
    }
    if (widget.submitGovernedDraft != null &&
        widget.record != null &&
        values.isEmpty) {
      _message('native.ui.no_record_changes');
      return;
    }
    final issues = widget.definition.validatePayload(
      values,
      partial: widget.record != null || widget.submitGovernedDraft != null,
    );
    if (issues.isNotEmpty) {
      _message('native.ui.correct_form_errors_before_saving');
      return;
    }
    setState(() => _saving = true);
    try {
      if (widget.submitGovernedDraft != null) {
        await widget.submitGovernedDraft!(
          widget.record?.recordId ?? _newRecordId ?? createCommandId(),
          values,
        );
        if (mounted) Navigator.pop(context, true);
        return;
      }
      late final LocalExtensionRecord saved;
      if (widget.record == null) {
        final recordId = _newRecordId ?? createCommandId();
        saved = await _applications.createRecord(
          moduleId: widget.moduleId,
          docTypeName: widget.definition.name,
          scope: widget.scope,
          values: values,
          recordId: recordId,
          readableFields: _effectiveReadableFields,
          writableFields: _effectiveWritableFields,
          creatableFields: _effectiveCreatableFields,
        );
      } else {
        saved = await _applications.updateRecord(
          moduleId: widget.moduleId,
          docTypeName: widget.definition.name,
          recordId: widget.record!.recordId,
          scope: widget.scope,
          expectedRevision: widget.record!.revision,
          values: values,
          readableFields: _effectiveReadableFields,
          writableFields: _effectiveWritableFields,
          creatableFields: _effectiveCreatableFields,
        );
      }
      try {
        await _queueDynamicRecordCommand(
          queue: widget.queue,
          store: widget.store,
          profile: widget.hostProfile,
          record: saved,
          moduleVersion: widget.moduleVersion,
          definition: widget.definition,
          values: values,
        );
      } catch (_) {
        _message('native.ui.saved_record_needs_queue_recovery');
      }
      if (mounted) Navigator.pop(context, true);
    } catch (_) {
      _message('native.ui.form_save_failed');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _message(String key) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: VentioText(key)));
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.record != null;
    final canSave = _canSaveOperation;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          editing
              ? context.ventioText(
                  'native.ui.edit_document',
                  params: {
                    'label': context.extensionMetadataText(
                      widget.definition.labelKey,
                      widget.definition.label,
                    ),
                  },
                )
              : context.ventioText(
                  'native.ui.new_document',
                  params: {
                    'label': context.extensionMetadataText(
                      widget.definition.labelKey,
                      widget.definition.label,
                    ),
                  },
                ),
        ),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: Form(
            key: _formKey,
            child: ListView(
              padding: const EdgeInsets.all(24),
              children: [
                _LocalOnlyNotice(
                  title: widget.previewOnly
                      ? context.ventioText('native.ui.preview_form')
                      : widget.record?.authorityState == 'HOST_ACCEPTED'
                      ? context.ventioText('native.ui.host_record_local_edits')
                      : context.ventioText(
                          'native.ui.provisional_device_record',
                        ),
                  body: widget.previewOnly
                      ? context.ventioText('native.ui.form_preview_cannot_save')
                      : widget.record?.authorityState == 'HOST_ACCEPTED'
                      ? context.ventioText(
                          'native.ui.host_record_revision_notice',
                          params: {
                            'revision':
                                widget.record!.hostRevision ??
                                widget.record!.revision,
                          },
                        )
                      : context.ventioText(
                          'native.ui.provisional_record_notice',
                        ),
                  icon: widget.previewOnly
                      ? Icons.preview_outlined
                      : Icons.save_outlined,
                ),
                const SizedBox(height: 20),
                for (final field in _formFields) ...[
                  _protectedFieldInput(field),
                  const SizedBox(height: 14),
                ],
                if (_loadingReferences) const LinearProgressIndicator(),
                const SizedBox(height: 12),
                Align(
                  alignment: Alignment.centerRight,
                  child: FilledButton.icon(
                    onPressed: _saving || widget.previewOnly || !canSave
                        ? null
                        : _save,
                    icon: const Icon(Icons.save_outlined),
                    label: Text(
                      widget.previewOnly
                          ? context.ventioText('native.ui.preview_only')
                          : !canSave
                          ? context.ventioText(
                              'native.ui.operation_not_declared',
                            )
                          : _saving
                          ? context.ventioText('native.ui.saving')
                          : editing
                          ? context.ventioText('native.ui.save_changes')
                          : context.ventioText('native.ui.save_on_device'),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  String _childReferenceKey(
    FieldDefinition tableField,
    FieldDefinition field,
  ) => '${tableField.name}.${field.name}';

  Widget _protectedFieldInput(FieldDefinition field) {
    if (widget.record == null ||
        _effectiveReadableFields.contains(field.name) ||
        widget.previewOnly) {
      return _fieldInput(field, editable: _isEditable(field));
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        CheckboxListTile(
          title: VentioText(
            'native.wave2.replace_protected_c247301c',
            params: {
              'v0': (context.extensionMetadataText(
                field.labelKey,
                field.label,
              )),
            },
          ),
          subtitle: const VentioText(
            'native.wave2.the_current_value_is_hidden_leave_unchecked_to_p_7a471b1e',
          ),
          value: _replaceProtected.contains(field.name),
          onChanged: _isEditable(field) && !_saving
              ? (value) => setState(() {
                  if (value == true) {
                    _replaceProtected.add(field.name);
                  } else {
                    _replaceProtected.remove(field.name);
                  }
                })
              : null,
        ),
        if (_replaceProtected.contains(field.name))
          _fieldInput(field, editable: true),
      ],
    );
  }

  void _addChildRow(FieldDefinition tableField) {
    final child = tableField.childDocType!;
    final rows = _childRows[tableField.name] ??= [];
    if (rows.length >= 500) return;
    setState(() {
      rows.add(widget.store.defaultValuesForNewChildRow(child));
      (_childRowKeys[tableField.name] ??= []).add(Object());
      _refreshCalculatedValues();
    });
  }

  void _moveChildRow(FieldDefinition tableField, int index, int delta) {
    final rows = _childRows[tableField.name]!;
    final destination = index + delta;
    if (destination < 0 || destination >= rows.length) return;
    setState(() {
      final row = rows.removeAt(index);
      rows.insert(destination, row);
      final keys = _childRowKeys[tableField.name]!;
      keys.insert(destination, keys.removeAt(index));
      _refreshCalculatedValues();
    });
  }

  void _removeChildRow(FieldDefinition tableField, int index) {
    setState(() {
      _childRows[tableField.name]!.removeAt(index);
      _childRowKeys[tableField.name]!.removeAt(index);
      _refreshCalculatedValues();
    });
  }

  void _setChildValue(
    FieldDefinition tableField,
    int rowIndex,
    FieldDefinition childField,
    dynamic value,
  ) {
    _childRows[tableField.name]![rowIndex][childField.name] = value;
    _refreshCalculatedValues();
  }

  void _refreshCalculatedValues() {
    for (final tableField in widget.definition.fields.where(
      (field) => field.childDocType != null,
    )) {
      final calculatedFields = tableField.childDocType!.fields
          .where((field) => field.calculation != null)
          .toList(growable: false);
      if (calculatedFields.isEmpty) continue;
      try {
        final calculated = widget.definition.calculateValues({
          tableField.name: _childRows[tableField.name] ?? const [],
        }, applyDefaults: false);
        _childRows[tableField.name] = (calculated[tableField.name] as List)
            .map((row) => Map<String, dynamic>.from(row as Map))
            .toList();
      } on ContractError {
        for (final row in _childRows[tableField.name] ?? const []) {
          for (final field in calculatedFields) {
            row.remove(field.name);
          }
        }
      }
    }
    if (widget.submitGovernedDraft != null) return;
    try {
      final calculated = widget.definition.calculateValues(
        _values(),
        applyDefaults: false,
      );
      for (final field in widget.definition.fields.where(
        (item) => item.calculation != null,
      )) {
        final controller = _controllers[field.name];
        final value = calculated[field.name];
        if (controller != null &&
            value != null &&
            controller.text != '$value') {
          controller.text = '$value';
        }
      }
    } on ContractError {
      for (final field in widget.definition.fields.where(
        (item) => item.calculation != null,
      )) {
        _controllers[field.name]?.clear();
      }
    }
  }

  dynamic _parseChildValue(FieldDefinition field, String raw) {
    final value = raw.trim();
    if (value.isEmpty) return null;
    return switch (field.type) {
      'integer' => int.tryParse(value) ?? value,
      'decimal' => num.tryParse(value) ?? value,
      _ => value,
    };
  }

  String? _validateChildValue(FieldDefinition field, dynamic value) {
    if (field.calculation != null) return null;
    if (value == null || (value is String && value.trim().isEmpty)) {
      if (!field.required) return null;
      return context.ventioText(
        'native.ui.enter_field',
        params: {
          'label': context
              .extensionMetadataText(field.labelKey, field.label)
              .toLowerCase(),
        },
      );
    }
    if (field.validate(value) != null) {
      return context.ventioText(
        'native.ui.child_row_field_invalid',
        params: {
          'label': context.extensionMetadataText(field.labelKey, field.label),
        },
      );
    }
    return null;
  }

  Widget _childRowsGrid(FieldDefinition tableField, {required bool editable}) {
    final child = tableField.childDocType!;
    final rows = _childRows[tableField.name] ?? const [];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                context.extensionMetadataText(child.labelKey, child.label),
                style: Theme.of(context).textTheme.titleSmall,
              ),
            ),
            Text(
              context.ventioText(
                'native.ui.child_row_count',
                params: {'count': rows.length},
              ),
            ),
            if (editable)
              IconButton(
                tooltip: context.ventioText('native.ui.add_child_row'),
                onPressed: rows.length >= 500
                    ? null
                    : () => _addChildRow(tableField),
                icon: const Icon(Icons.add),
              ),
          ],
        ),
        if (rows.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(context.ventioText('native.ui.no_child_rows')),
          )
        else
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: DataTable(
              columns: [
                DataColumn(
                  label: Text(context.ventioText('native.ui.row_number')),
                ),
                for (final field in child.fields)
                  DataColumn(
                    label: Text(
                      context.extensionMetadataText(
                        field.labelKey,
                        field.label,
                      ),
                    ),
                  ),
                if (editable)
                  DataColumn(
                    label: Text(context.ventioText('native.ui.row_actions')),
                  ),
              ],
              rows: [
                for (var rowIndex = 0; rowIndex < rows.length; rowIndex++)
                  DataRow(
                    key: ValueKey<Object>(
                      _childRowKeys[tableField.name]![rowIndex],
                    ),
                    cells: [
                      DataCell(Text('${rowIndex + 1}')),
                      for (final childField in child.fields)
                        DataCell(
                          SizedBox(
                            width: 176,
                            child: _childCell(
                              tableField,
                              childField,
                              rowIndex,
                              editable: editable,
                            ),
                          ),
                        ),
                      if (editable)
                        DataCell(
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                tooltip: context.ventioText(
                                  'native.ui.move_row_up',
                                ),
                                onPressed: rowIndex == 0
                                    ? null
                                    : () => _moveChildRow(
                                        tableField,
                                        rowIndex,
                                        -1,
                                      ),
                                icon: const Icon(Icons.arrow_upward),
                              ),
                              IconButton(
                                tooltip: context.ventioText(
                                  'native.ui.move_row_down',
                                ),
                                onPressed: rowIndex == rows.length - 1
                                    ? null
                                    : () => _moveChildRow(
                                        tableField,
                                        rowIndex,
                                        1,
                                      ),
                                icon: const Icon(Icons.arrow_downward),
                              ),
                              IconButton(
                                tooltip: context.ventioText(
                                  'native.ui.remove_child_row',
                                ),
                                onPressed: () =>
                                    _removeChildRow(tableField, rowIndex),
                                icon: const Icon(Icons.delete_outline),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _childCell(
    FieldDefinition tableField,
    FieldDefinition field,
    int rowIndex, {
    required bool editable,
  }) {
    final value = _childRows[tableField.name]![rowIndex][field.name];
    final rowKey = _childRowKeys[tableField.name]![rowIndex];
    if (field.calculation != null) {
      return Align(
        alignment: Alignment.centerLeft,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Text(value?.toString() ?? '—'),
        ),
      );
    }
    if (field.type == 'boolean') {
      return Checkbox(
        tristate: true,
        value: value as bool?,
        onChanged: editable
            ? (next) => setState(
                () => _setChildValue(tableField, rowIndex, field, next),
              )
            : null,
      );
    }
    if (field.type == 'enum' || field.type == 'reference') {
      final records = field.type == 'reference'
          ? _references[_childReferenceKey(tableField, field)] ??
                const <LocalExtensionRecord>[]
          : const <LocalExtensionRecord>[];
      final options = field.type == 'enum'
          ? field.enumValues
          : records.map((record) => record.recordId).toList();
      return DropdownButtonFormField<String?>(
        key: ValueKey<String>(
          '${rowKey.hashCode}:${field.name}:${field.enumValues.join(',')}',
        ),
        initialValue: value as String?,
        isExpanded: true,
        decoration: InputDecoration(
          labelText: context.extensionMetadataText(field.labelKey, field.label),
          border: const OutlineInputBorder(),
        ),
        items: [
          if (!field.required)
            const DropdownMenuItem<String?>(
              value: null,
              child: VentioText('native.ui.not_set'),
            ),
          if (widget.referenceLoader != null &&
              field.type == 'reference' &&
              value is String &&
              !options.contains(value))
            DropdownMenuItem<String?>(value: value, child: Text(value)),
          for (final option in options)
            DropdownMenuItem<String?>(
              value: option,
              child: Text(
                field.type == 'enum'
                    ? _enumLabel(context, field, option)
                    : _recordTitle(
                        records.firstWhere(
                          (record) => record.recordId == option,
                        ),
                      ),
              ),
            ),
          if (value is String && !options.contains(value))
            DropdownMenuItem<String?>(value: value, child: Text(value)),
        ],
        onChanged: editable
            ? (next) => setState(
                () => _setChildValue(tableField, rowIndex, field, next),
              )
            : null,
        validator: (next) => _validateChildValue(field, next),
      );
    }
    final raw = value?.toString() ?? '';
    return TextFormField(
      key: ValueKey<String>('${rowKey.hashCode}:${field.name}:text'),
      initialValue: raw,
      readOnly: !editable,
      keyboardType: switch (field.type) {
        'integer' => TextInputType.number,
        'decimal' => const TextInputType.numberWithOptions(decimal: true),
        _ => TextInputType.text,
      },
      decoration: InputDecoration(
        labelText: context.extensionMetadataText(field.labelKey, field.label),
        border: const OutlineInputBorder(),
      ),
      onChanged: editable
          ? (next) => _setChildValue(
              tableField,
              rowIndex,
              field,
              _parseChildValue(field, next),
            )
          : null,
      validator: (next) =>
          _validateChildValue(field, _parseChildValue(field, next ?? '')),
    );
  }

  Map<String, dynamic> _visibleValidationValues() {
    final values = <String, dynamic>{};
    for (final field in _formFields) {
      if (widget.record != null &&
          !_effectiveReadableFields.contains(field.name)) {
        continue;
      }
      if (field.type == 'boolean') {
        values[field.name] = _booleans[field.name];
      } else if (field.type == 'enum' || field.type == 'reference') {
        values[field.name] = _selections[field.name];
      } else if (field.type == 'table') {
        continue;
      } else {
        final raw = _controllers[field.name]?.text.trim() ?? '';
        if (raw.isEmpty) {
          values[field.name] = null;
        } else if (field.type == 'integer') {
          values[field.name] = int.tryParse(raw);
        } else if (field.type == 'decimal') {
          values[field.name] = num.tryParse(raw);
        } else {
          values[field.name] = raw;
        }
      }
    }
    return values;
  }

  String? _crossFieldValidationMessage(FieldDefinition field) {
    final values = _visibleValidationValues();
    for (final rule in widget.definition.crossFieldValidations.where(
      (rule) => rule.field == field.name,
    )) {
      final other = widget.definition.fields
          .where((candidate) => candidate.name == rule.otherField)
          .firstOrNull;
      if (other == null ||
          !values.containsKey(rule.otherField) ||
          !rule.fails(values, field, other)) {
        continue;
      }
      final messageKey = switch (rule.operator) {
        'equals' => 'native.ui.cross_field_equals',
        'notEquals' => 'native.ui.cross_field_not_equal',
        'greaterThan' => 'native.ui.cross_field_greater_than',
        'greaterThanOrEqual' => 'native.ui.cross_field_greater_than_or_equal',
        'lessThan' => 'native.ui.cross_field_less_than',
        'lessThanOrEqual' => 'native.ui.cross_field_less_than_or_equal',
        _ => null,
      };
      if (messageKey == null) continue;
      return context.ventioText(
        messageKey,
        params: {
          'otherField': context.extensionMetadataText(
            other.labelKey,
            other.label,
          ),
        },
      );
    }
    return null;
  }

  Widget _fieldInput(FieldDefinition field, {required bool editable}) {
    if (field.type == 'table' && field.childDocType != null) {
      return _childRowsGrid(field, editable: editable);
    }
    if (field.type == 'boolean') {
      return FormField<bool?>(
        initialValue: _booleans[field.name],
        validator: (value) {
          if (field.required && value == null) {
            return context.ventioText('native.ui.select_boolean_value');
          }
          return _crossFieldValidationMessage(field);
        },
        builder: (state) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              tristate: true,
              title: Text(
                context.extensionMetadataText(field.labelKey, field.label),
              ),
              subtitle: VentioText(
                field.required ? 'native.ui.required' : 'native.ui.optional',
              ),
              value: state.value,
              onChanged: !editable
                  ? null
                  : (value) {
                      state.didChange(value);
                      setState(() => _booleans[field.name] = value);
                    },
            ),
            if (state.errorText != null)
              Padding(
                padding: const EdgeInsetsDirectional.only(start: 16, bottom: 8),
                child: Text(
                  state.errorText!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
          ],
        ),
      );
    }
    if (field.type == 'enum') {
      return DropdownButtonFormField<String?>(
        initialValue: _selections[field.name],
        isExpanded: true,
        decoration: InputDecoration(
          labelText: context.extensionMetadataText(field.labelKey, field.label),
          border: const OutlineInputBorder(),
        ),
        items: [
          if (!field.required)
            const DropdownMenuItem<String?>(
              value: null,
              child: VentioText('native.ui.not_set'),
            ),
          for (final value in field.enumValues)
            DropdownMenuItem<String?>(
              value: value,
              child: Text(_enumLabel(context, field, value)),
            ),
        ],
        onChanged: !editable
            ? null
            : (value) => setState(() => _selections[field.name] = value),
        validator: (value) {
          if (field.required && value == null) {
            return context.ventioText(
              'native.ui.select_field',
              params: {
                'label': context
                    .extensionMetadataText(field.labelKey, field.label)
                    .toLowerCase(),
              },
            );
          }
          return _crossFieldValidationMessage(field);
        },
      );
    }
    if (field.type == 'reference') {
      final records = _references[field.name] ?? const <LocalExtensionRecord>[];
      return DropdownButtonFormField<String?>(
        initialValue: _selections[field.name],
        isExpanded: true,
        decoration: InputDecoration(
          labelText: context.extensionMetadataText(field.labelKey, field.label),
          helperText: context.ventioText(
            'native.ui.related_reference_scope',
            params: {'doctype': field.referenceTo!},
          ),
          border: const OutlineInputBorder(),
        ),
        items: [
          if (!field.required)
            const DropdownMenuItem<String?>(
              value: null,
              child: VentioText('native.ui.not_set'),
            ),
          if ((widget.referenceLoader != null ||
                  widget.definition.hierarchy?.parentField == field.name) &&
              _selections[field.name] != null &&
              !records.any(
                (record) => record.recordId == _selections[field.name],
              ))
            DropdownMenuItem<String?>(
              value: _selections[field.name],
              child: Text(_selections[field.name]!),
            ),
          for (final record in records)
            DropdownMenuItem<String?>(
              value: record.recordId,
              child: Text(_recordTitle(record)),
            ),
        ],
        onChanged: !editable
            ? null
            : (value) => setState(() => _selections[field.name] = value),
        validator: (value) {
          if (field.required && value == null) {
            return context.ventioText(
              'native.ui.select_related_record',
              params: {'doctype': field.referenceTo!},
            );
          }
          return _crossFieldValidationMessage(field);
        },
      );
    }
    final numericBounds = <String>[
      if (field.minValue != null)
        context.ventioText(
          'native.ui.minimum_value_summary',
          params: {'minimum': field.minValue!},
        ),
      if (field.maxValue != null)
        context.ventioText(
          'native.ui.maximum_value_summary',
          params: {'maximum': field.maxValue!},
        ),
    ];
    final lengthConstraints = <String>[
      if (field.minLength != null)
        context.ventioText(
          'native.ui.minimum_length_summary',
          params: {'minimum': field.minLength!},
        ),
      if (field.maxLength != null)
        context.ventioText(
          'native.ui.maximum_length_summary',
          params: {'maximum': field.maxLength!},
        ),
    ];
    if (field.precision != null) {
      numericBounds.add(
        context.ventioText(
          'native.ui.decimal_precision_summary',
          params: {'precision': field.precision!},
        ),
      );
    }
    return TextFormField(
      controller: _controllers[field.name],
      readOnly: !editable,
      keyboardType: field.type == 'long_text' || field.type == 'table'
          ? TextInputType.multiline
          : switch (field.type) {
              'integer' => TextInputType.number,
              'decimal' => const TextInputType.numberWithOptions(decimal: true),
              _ => TextInputType.text,
            },
      maxLength: field.type == 'text' || field.type == 'long_text'
          ? field.maxLength
          : null,
      maxLines: switch (field.type) {
        'long_text' => 4,
        'table' => 8,
        'text' when (field.maxLength ?? 0) > 500 => 4,
        _ => 1,
      },
      decoration: InputDecoration(
        labelText: context.extensionMetadataText(field.labelKey, field.label),
        helperText: [
          context.ventioText(switch (field.type) {
            'text' => 'native.ui.field_type_text',
            'long_text' => 'native.ui.field_type_long_text',
            'integer' => 'native.ui.field_type_integer',
            'decimal' => 'native.ui.field_type_decimal',
            'date' => 'native.ui.field_type_date',
            'datetime' => 'native.ui.field_type_datetime',
            'boolean' => 'native.ui.field_type_boolean',
            'enum' => 'native.ui.field_type_enum',
            'reference' => 'native.ui.field_type_reference',
            'table' => 'native.ui.field_type_table',
            _ => 'native.ui.field_type_text',
          }),
          context
              .ventioText(
                field.required ? 'native.ui.required' : 'native.ui.optional',
              )
              .toLowerCase(),
          ...lengthConstraints,
          ...numericBounds,
          if (field.description != null)
            context.extensionMetadataText(
              field.descriptionKey!,
              field.description!,
            ),
          if (field.type == 'table')
            context.ventioText('native.ui.table_json_help'),
        ].join(' · '),
        border: const OutlineInputBorder(),
      ),
      validator: (value) {
        final raw = value?.trim() ?? '';
        if (editable && field.required && raw.isEmpty) {
          return context.ventioText(
            'native.ui.enter_field',
            params: {
              'label': context
                  .extensionMetadataText(field.labelKey, field.label)
                  .toLowerCase(),
            },
          );
        }
        if (raw.isEmpty) return _crossFieldValidationMessage(field);
        if (field.type == 'text') {
          final issue = field.validate(raw);
          if (issue == 'TOO_SHORT') {
            return context.ventioText(
              'native.ui.too_short',
              params: {'minLength': field.minLength!},
            );
          }
          if (issue == 'TOO_LONG') {
            return context.ventioText(
              'native.ui.too_long',
              params: {'maxLength': field.maxLength!},
            );
          }
          if (issue == 'PATTERN_MISMATCH') {
            return context.ventioText('native.ui.pattern_mismatch');
          }
          if (issue == 'PATTERN_INPUT_TOO_LONG') {
            return context.ventioText('native.ui.pattern_input_too_long');
          }
        }
        if (field.type == 'long_text') {
          final issue = field.validate(raw);
          if (issue == 'TOO_SHORT') {
            return context.ventioText(
              'native.ui.too_short',
              params: {'minLength': field.minLength!},
            );
          }
          if (issue == 'TOO_LONG') {
            return context.ventioText(
              'native.ui.too_long',
              params: {'maxLength': field.maxLength!},
            );
          }
          if (issue == 'PATTERN_MISMATCH') {
            return context.ventioText('native.ui.pattern_mismatch');
          }
          if (issue == 'PATTERN_INPUT_TOO_LONG') {
            return context.ventioText('native.ui.pattern_input_too_long');
          }
        }
        if (field.type == 'table') {
          try {
            final decoded = jsonDecode(raw);
            if (field.validate(decoded) != null) {
              return context.ventioText('native.ui.table_json_error');
            }
          } on FormatException {
            return context.ventioText('native.ui.table_json_error');
          }
        }
        if (field.type == 'integer') {
          final parsed = int.tryParse(raw);
          if (parsed == null) {
            return context.ventioText('native.ui.enter_whole_number');
          }
          final message = _numericValidationMessage(field, parsed);
          return message ?? _crossFieldValidationMessage(field);
        }
        if (field.type == 'decimal') {
          final parsed = num.tryParse(raw);
          if (parsed == null) {
            return context.ventioText('native.ui.enter_number');
          }
          final issue = field.validate(parsed);
          if (issue == 'INVALID_DECIMAL') {
            return context.ventioText('native.ui.enter_finite_number');
          }
          if (issue == 'INVALID_PRECISION') {
            return context.ventioText(
              'native.ui.decimal_precision',
              params: {'precision': field.precision!},
            );
          }
          final message = _numericValidationMessage(field, parsed);
          return message ?? _crossFieldValidationMessage(field);
        }
        if (field.type == 'date' && field.validate(raw) != null) {
          return context.ventioText('native.ui.enter_valid_date');
        }
        if (field.type == 'datetime' && field.validate(raw) != null) {
          return context.ventioText('native.ui.enter_valid_datetime');
        }
        return _crossFieldValidationMessage(field);
      },
    );
  }

  String? _numericValidationMessage(FieldDefinition field, num value) {
    final issue = field.validate(value);
    if (issue == 'BELOW_MINIMUM') {
      return context.ventioText(
        'native.ui.value_at_least',
        params: {'minimum': field.minValue!},
      );
    }
    if (issue == 'ABOVE_MAXIMUM') {
      return context.ventioText(
        'native.ui.value_at_most',
        params: {'maximum': field.maxValue!},
      );
    }
    return null;
  }
}

Future<void> _queueDynamicRecordCommand({
  required LocalCommandQueue? queue,
  required LocalExtensionStore store,
  required HostConnectionProfile? profile,
  required LocalExtensionRecord record,
  required String? moduleVersion,
  required DocTypeDefinition definition,
  required Map<String, dynamic> values,
}) async {
  if (queue == null || profile == null) return;
  final actorId = profile.actorId;
  final deviceId = profile.deviceId;
  if (actorId == null || deviceId == null || moduleVersion == null) {
    throw StateError('Reconnect to Host to refresh the persistent identity.');
  }
  final hostValues = Map<String, dynamic>.of(values);
  final provisionalNameField = definition.namingSeries?.field;
  if (provisionalNameField != null) {
    hostValues.remove(provisionalNameField);
  }
  final commandId = createCommandId();
  final command = record.hostRevision == null
      ? ExtensionRecordCommand.create(
          commandId: commandId,
          tenantId: profile.tenantId,
          companyId: profile.companyId,
          branchId: profile.branchId,
          recordId: record.recordId,
          actorId: actorId,
          deviceId: deviceId,
          moduleId: record.moduleId,
          moduleVersion: moduleVersion,
          docType: definition.name,
          schemaVersion: definition.schemaVersion,
          values: hostValues,
        )
      : ExtensionRecordCommand.update(
          commandId: commandId,
          tenantId: profile.tenantId,
          companyId: profile.companyId,
          branchId: profile.branchId,
          recordId: record.recordId,
          expectedRevision: record.hostRevision!,
          actorId: actorId,
          deviceId: deviceId,
          moduleId: record.moduleId,
          moduleVersion: moduleVersion,
          docType: definition.name,
          schemaVersion: definition.schemaVersion,
          values: hostValues,
        );
  await queue.enqueue(command.envelope);
  await store.markRecordPending(
    recordId: record.recordId,
    scope: record.scope,
    commandId: commandId,
  );
}

class DynamicRecordDetailsPage extends StatefulWidget {
  const DynamicRecordDetailsPage({
    required this.store,
    this.queue,
    this.applicationService,
    required this.moduleId,
    required this.definition,
    required this.scope,
    this.moduleVersion,
    this.hostProfile,
    this.credentialVault,
    this.hostPackageClientFactory,
    this.readableFields,
    this.writableFields,
    this.creatableFields,
    this.printPdf,
    this.attachmentServiceFactory,
    required this.record,
    super.key,
  });

  final LocalExtensionStore store;
  final LocalCommandQueue? queue;
  final LocalApplicationService? applicationService;
  final String moduleId;
  final DocTypeDefinition definition;
  final RecordScope scope;
  final String? moduleVersion;
  final HostConnectionProfile? hostProfile;
  final HostCredentialVault? credentialVault;
  final HostExtensionPackageClientFactory? hostPackageClientFactory;
  final Set<String>? readableFields;
  final Set<String>? writableFields;
  final Set<String>? creatableFields;
  final Future<void> Function(String name, List<int> bytes)? printPdf;
  final LocalRecordAttachmentServiceFactory? attachmentServiceFactory;
  final LocalExtensionRecord record;

  @override
  State<DynamicRecordDetailsPage> createState() =>
      _DynamicRecordDetailsPageState();
}

class _DynamicRecordDetailsPageState extends State<DynamicRecordDetailsPage> {
  LocalApplicationService get _applications =>
      widget.applicationService ?? LocalApplicationService(widget.store);

  Future<LocalRecordAttachmentService>? _attachmentOpening;

  Future<LocalRecordAttachmentService> _openRecordAttachments() async {
    final existing = _recordAttachments;
    if (existing != null) return existing;

    final opening = _attachmentOpening ??=
        widget.attachmentServiceFactory?.call(widget.store) ??
        LocalRecordAttachmentService.openDefault(records: widget.store);

    try {
      final attachments = await opening;
      if (!mounted) {
        throw StateError('Record details page is no longer active.');
      }
      _recordAttachments = attachments;
      return attachments;
    } finally {
      if (identical(_attachmentOpening, opening)) {
        _attachmentOpening = null;
      }
    }
  }

  late LocalExtensionRecord _record;
  List<PrintFormatDefinition> _printFormats = const [];
  List<LocalRelationshipDefinition> _relationships = const [];
  final Map<String, List<LocalExtensionRecord>> _relationshipTargets = {};
  final Map<String, List<LocalExtensionRecord>> _relationshipChoices = {};
  bool _relationshipsLoading = false;
  String? _relationshipError;
  bool _refreshingConflict = false;
  String? _conflictRefreshError;
  bool _printingRecord = false;
  LocalRecordAttachmentService? _recordAttachments;
  String? _attachmentError;

  @override
  void initState() {
    super.initState();
    _record = widget.record;
    _loadRecord();
  }

  @override
  void dispose() {
    final attachments = _recordAttachments;
    final opening = _attachmentOpening;
    if (attachments != null) {
      unawaited(attachments.close());
    } else if (opening != null) {
      unawaited(
        opening.then<void>(
          (service) => service.close(),
          onError: (Object error, StackTrace stackTrace) {},
        ),
      );
    }
    super.dispose();
  }

  Future<void> _loadRecord() async {
    final latest = await _applications.getRecord(
      moduleId: widget.moduleId,
      docTypeName: widget.definition.name,
      recordId: _record.recordId,
      scope: widget.scope,
    );
    if (!mounted || latest == null) return;
    final extension = await _applications.getExtension(widget.moduleId);
    final typeDefinitions = (await _applications.listDocTypes(
      widget.moduleId,
    )).map(DocTypeDefinition.fromJson).toList(growable: false);
    final formats =
        extension?.printFormatDefinitions
            .map(
              (raw) => PrintFormatDefinition.fromJson(
                raw,
                moduleId: widget.moduleId,
                docTypes: typeDefinitions,
              ),
            )
            .where((format) => format.docType == widget.definition.name)
            .toList(growable: false) ??
        const <PrintFormatDefinition>[];
    LocalRecordAttachmentService? attachments = _recordAttachments;
    String? attachmentError = _attachmentError;
    if (attachments == null &&
        latest.hostRevision == null &&
        latest.pendingCommandId == null &&
        latest.authorityState == 'LOCAL_ONLY' &&
        widget.store.authenticatedLocalSession != null) {
      try {
        attachments = await _openRecordAttachments();
        attachmentError = null;
      } on Object {
        attachmentError = 'Local attachments could not be opened.';
      }
    }
    if (!mounted) {
      return;
    }
    setState(() {
      _record = latest;
      _printFormats = formats;
      _recordAttachments = attachments;
      _attachmentError = attachmentError;
    });
    await _loadRelationships();
    if (latest.authorityState == 'CONFLICT' && latest.conflictValues == null) {
      await _refreshConflictSnapshot();
    }
  }

  Future<void> _loadRelationships() async {
    if (_record.authorityState != 'LOCAL_ONLY' || _record.isDeleted) return;
    setState(() => _relationshipsLoading = true);
    try {
      final definitions = await widget.store.listLocalRelationships(
        moduleId: widget.moduleId,
        sourceDocType: widget.definition.name,
      );
      final targets = <String, List<LocalExtensionRecord>>{};
      final choices = <String, List<LocalExtensionRecord>>{};
      for (final relationship in definitions) {
        targets[relationship.id] = await widget.store.getRelationshipTargets(
          moduleId: widget.moduleId,
          sourceDocType: widget.definition.name,
          relationshipId: relationship.id,
          sourceRecordId: _record.recordId,
          scope: widget.scope,
        );
        choices[relationship.id] = await _applications.listRecords(
          moduleId: widget.moduleId,
          docTypeName: relationship.targetDocType,
          scope: widget.scope,
          limit: 500,
        );
      }
      if (!mounted) return;
      setState(() {
        _relationships = definitions;
        _relationshipError = null;
        _relationshipTargets
          ..clear()
          ..addAll(targets);
        _relationshipChoices
          ..clear()
          ..addAll(choices);
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _relationships = const [];
          _relationshipError = 'Related records could not be loaded.';
        });
      }
    } finally {
      if (mounted) setState(() => _relationshipsLoading = false);
    }
  }

  Future<void> _addRelationshipTarget(
    LocalRelationshipDefinition relationship,
  ) async {
    final linkedIds = (_relationshipTargets[relationship.id] ?? const [])
        .map((record) => record.recordId)
        .toSet();
    final available = (_relationshipChoices[relationship.id] ?? const [])
        .where((record) => !linkedIds.contains(record.recordId))
        .toList(growable: false);
    final selected = await showDialog<LocalExtensionRecord>(
      context: context,
      builder: (context) => SimpleDialog(
        title: VentioText(
          'native.ui.local_select',
          params: {'value1': relationship.targetDocType},
        ),
        children: [
          for (final target in available)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, target),
              child: Text(_relationshipRecordTitle(target)),
            ),
          if (available.isEmpty)
            const Padding(
              padding: EdgeInsets.all(16),
              child: VentioText('native.ui.local_no_available_local_records'),
            ),
        ],
      ),
    );
    if (selected == null) return;
    try {
      await widget.store.addRelationshipLink(
        moduleId: widget.moduleId,
        sourceDocType: widget.definition.name,
        relationshipId: relationship.id,
        sourceRecordId: _record.recordId,
        targetRecordId: selected.recordId,
        scope: widget.scope,
      );
      await _loadRelationships();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: VentioText('native.ui.local_the_relationship_could_not'),
          ),
        );
      }
    }
  }

  Future<void> _removeRelationshipTarget(
    LocalRelationshipDefinition relationship,
    LocalExtensionRecord target,
  ) async {
    try {
      await widget.store.removeRelationshipLink(
        moduleId: widget.moduleId,
        sourceDocType: widget.definition.name,
        relationshipId: relationship.id,
        sourceRecordId: _record.recordId,
        targetRecordId: target.recordId,
        scope: widget.scope,
      );
      await _loadRelationships();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: VentioText('native.ui.local_the_relationship_could_not_2'),
          ),
        );
      }
    }
  }

  String _relationshipRecordTitle(LocalExtensionRecord record) {
    for (final key in const ['name', 'title', 'label']) {
      final value = record.values[key];
      if (value is String && value.trim().isNotEmpty) return value;
    }
    return record.recordId;
  }

  Widget _relationshipCard(LocalRelationshipDefinition relationship) {
    final targets = _relationshipTargets[relationship.id] ?? const [];
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              relationship.name,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            Text('${relationship.cardinality} · ${relationship.targetDocType}'),
            for (final target in targets)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(_relationshipRecordTitle(target)),
                subtitle: Text(target.recordId),
                trailing: IconButton(
                  tooltip: context.ventioText(
                    'native.ui.local_remove_relationship',
                  ),
                  onPressed: _record.pendingCommandId == null
                      ? () => _removeRelationshipTarget(relationship, target)
                      : null,
                  icon: const Icon(Icons.link_off),
                ),
              ),
            Align(
              alignment: Alignment.centerRight,
              child: OutlinedButton.icon(
                onPressed: _record.pendingCommandId == null
                    ? () => _addRelationshipTarget(relationship)
                    : null,
                icon: const Icon(Icons.add_link),
                label: const VentioText('native.ui.local_add_related_record'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _printRecord() async {
    final profile = widget.hostProfile;
    final vault = widget.credentialVault;
    final moduleVersion = widget.moduleVersion;
    if (_printingRecord ||
        _printFormats.isEmpty ||
        _record.authorityState != 'HOST_ACCEPTED' ||
        _record.pendingCommandId != null ||
        _record.hostRevision == null ||
        _record.isDeleted ||
        profile == null ||
        vault == null ||
        moduleVersion == null) {
      return;
    }
    final selected = _printFormats.length == 1
        ? _printFormats.single
        : await showDialog<PrintFormatDefinition>(
            context: context,
            builder: (context) => SimpleDialog(
              title: const VentioText('native.ui.choose_print_format'),
              children: [
                for (final format in _printFormats)
                  SimpleDialogOption(
                    onPressed: () => Navigator.pop(context, format),
                    child: Text(
                      context.extensionMetadataText(
                        format.labelKey,
                        format.label,
                      ),
                    ),
                  ),
              ],
            ),
          );
    if (selected == null || !mounted) return;
    setState(() => _printingRecord = true);
    try {
      final bundle = await _applications.readInstalledBundle(widget.moduleId);
      if (bundle.version != moduleVersion) {
        throw const HostPackageTransportException(
          'LOCAL_PACKAGE_VERSION_DIFFERS_FROM_HOST_APPROVED_RELEASE',
        );
      }
      final digest = sha256
          .convert(utf8.encode(canonicalJson(bundle.toJson())))
          .toString();
      final client =
          widget.hostPackageClientFactory?.call(
            endpoint: Uri.parse(profile.endpoint),
            credentials: vault,
          ) ??
          HostExtensionPackageClient(
            endpoint: Uri.parse(profile.endpoint),
            credentials: vault,
          );
      final page = await client.queryRecords(
        companyId: profile.companyId,
        branchId: profile.branchId,
        moduleId: widget.moduleId,
        version: moduleVersion,
        docType: widget.definition.name,
        recordId: _record.recordId,
        sortField: null,
        limit: 1,
      );
      final requiredFields = selected.blocks
          .where((block) => block.field != null)
          .map((block) => block.field!)
          .toSet();
      final values = verifiedHostPrintValues(
        page: page,
        recordId: _record.recordId,
        minimumRevision: _record.hostRevision!,
        approvedPackageDigest: digest,
        requiredFields: requiredFields,
        fieldPermissionsDeclared: widget.definition.fields.any(
          (field) =>
              requiredFields.contains(field.name) &&
              field.readPermission != null,
        ),
      );
      final bytes = await buildPrintFormatPdf(
        format: selected,
        docType: widget.definition,
        englishCatalog: bundle.englishCatalog,
        record: values,
        useSystemFonts: widget.printPdf == null,
      );
      final safeRecordId = _record.recordId.replaceAll(
        RegExp(r'[^A-Za-z0-9_-]'),
        '_',
      );
      final name = '${selected.id}-$safeRecordId.pdf';
      if (widget.printPdf case final printPdf?) {
        await printPdf(name, bytes);
      } else {
        await Printing.layoutPdf(
          name: name,
          onLayout: (_) async => Uint8List.fromList(bytes),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: VentioText('native.ui.print_failed')),
        );
      }
    } finally {
      if (mounted) setState(() => _printingRecord = false);
    }
  }

  Future<void> _refreshConflictSnapshot() async {
    final profile = widget.hostProfile;
    final vault = widget.credentialVault;
    final version = widget.moduleVersion;
    if (profile == null || vault == null || version == null) {
      setState(() {
        _conflictRefreshError =
            'Connect to the authenticated Host to fetch its latest record.';
      });
      return;
    }
    setState(() {
      _refreshingConflict = true;
      _conflictRefreshError = null;
    });
    try {
      final client =
          widget.hostPackageClientFactory?.call(
            endpoint: Uri.parse(profile.endpoint),
            credentials: vault,
          ) ??
          HostExtensionPackageClient(
            endpoint: Uri.parse(profile.endpoint),
            credentials: vault,
          );
      final bundle = await _applications.readInstalledBundle(widget.moduleId);
      final digest = sha256
          .convert(utf8.encode(canonicalJson(bundle.toJson())))
          .toString();
      final page = await client.queryRecords(
        companyId: profile.companyId,
        branchId: profile.branchId,
        moduleId: widget.moduleId,
        version: version,
        docType: widget.definition.name,
        recordId: _record.recordId,
        sortField: null,
        limit: 1,
      );
      if (page.packageSha256 != digest) {
        throw const HostPackageTransportException(
          'LOCAL_PACKAGE_DIFFERS_FROM_HOST_APPROVED_RELEASE',
        );
      }
      if (widget.definition.fields.any(
            (field) =>
                field.readPermission != null || field.writePermission != null,
          ) &&
          (page.readableFields == null ||
              page.writableFields == null ||
              page.creatableFields == null)) {
        throw const HostPackageTransportException(
          'HOST_FIELD_PERMISSIONS_MISSING',
        );
      }
      if (page.records.length != 1 ||
          page.records.single.recordId != _record.recordId) {
        throw const HostPackageTransportException(
          'CONFLICT_RECORD_NOT_AVAILABLE',
        );
      }
      if (page.readableFields != null && page.writableFields != null) {
        await widget.store.applyHostFieldPermissions(
          moduleId: widget.moduleId,
          docTypeName: widget.definition.name,
          scope: widget.scope,
          readableFields: page.readableFields!,
          writableFields: page.writableFields!,
          creatableFields: page.creatableFields!,
          profile: profile,
        );
      }
      final hostRecord = page.records.single;
      final minimumRevision = _record.hostRevision ?? 0;
      if (hostRecord.revision < minimumRevision) {
        throw const HostPackageTransportException(
          'HOST_RETURNED_STALE_CONFLICT_SNAPSHOT',
        );
      }
      await widget.store.applyHostRecord(
        moduleId: widget.moduleId,
        docTypeName: widget.definition.name,
        scope: widget.scope,
        recordId: hostRecord.recordId,
        revision: hostRecord.revision,
        values: hostRecord.values,
        updatedAtUtc: DateTime.parse(hostRecord.updatedAtUtc),
        readableFields: page.readableFields,
        writableFields: page.writableFields,
        creatableFields: page.creatableFields,
      );
      final latest = await _applications.getRecord(
        moduleId: widget.moduleId,
        docTypeName: widget.definition.name,
        recordId: _record.recordId,
        scope: widget.scope,
      );
      if (mounted && latest != null) setState(() => _record = latest);
    } catch (error) {
      if (mounted) setState(() => _conflictRefreshError = error.toString());
    } finally {
      if (mounted) setState(() => _refreshingConflict = false);
    }
  }

  Future<void> _editRecord({Map<String, dynamic>? initialValues}) async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (context) => DynamicRecordFormPage(
          store: widget.store,
          applicationService: _applications,
          queue: widget.queue,
          moduleId: widget.moduleId,
          definition: widget.definition,
          scope: widget.scope,
          moduleVersion: widget.moduleVersion,
          hostProfile: widget.hostProfile,
          credentialVault: widget.credentialVault,
          hostPackageClientFactory: widget.hostPackageClientFactory,
          readableFields: widget.readableFields,
          writableFields: widget.writableFields,
          creatableFields: widget.creatableFields,
          record: _record,
          initialValues: initialValues,
        ),
      ),
    );
    if (!mounted || changed != true) return;
    await _loadRecord();
    if (mounted) Navigator.pop(context, true);
  }

  Future<void> _deleteRecord() async {
    if (_record.pendingCommandId != null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const VentioText('native.ui.delete_record'),
        content: const VentioText('native.ui.confirm_delete_record'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const VentioText('native.ui.cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const VentioText('native.ui.delete_record'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      if (_record.hostRevision == null) {
        final session = widget.store.authenticatedLocalSession;
        if (session != null) {
          final attachments =
              _recordAttachments ?? await _openRecordAttachments();
          if (!mounted) return;
          await attachments.deleteLocalRecord(
            record: _record,
            scope: widget.scope,
          );
        } else {
          await _applications.deleteLocalRecord(
            moduleId: widget.moduleId,
            docTypeName: widget.definition.name,
            recordId: _record.recordId,
            scope: widget.scope,
          );
        }
      } else {
        final profile = widget.hostProfile;
        final queue = widget.queue;
        final version = widget.moduleVersion;
        final actor = profile?.actorId;
        final device = profile?.deviceId;
        if (profile == null ||
            queue == null ||
            version == null ||
            actor == null ||
            device == null) {
          throw const ExtensionStoreException(
            'HOST_COMMAND_QUEUE_UNAVAILABLE',
            'The Host identity and durable command queue are required to delete a shared record.',
          );
        }
        final commandId = createCommandId();
        final command = ExtensionRecordCommand.delete(
          commandId: commandId,
          tenantId: profile.tenantId,
          companyId: profile.companyId,
          branchId: profile.branchId,
          recordId: _record.recordId,
          expectedRevision: _record.hostRevision!,
          actorId: actor,
          deviceId: device,
          moduleId: widget.moduleId,
          moduleVersion: version,
          docType: widget.definition.name,
          schemaVersion: widget.definition.schemaVersion,
        );
        await queue.enqueue(command.envelope);
        await widget.store.markRecordPending(
          recordId: _record.recordId,
          scope: widget.scope,
          commandId: commandId,
          operation: 'delete',
        );
      }
      if (mounted) Navigator.pop(context, true);
    } on AttachmentCleanupPendingException {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: VentioText('native.ui.local_the_record_was_deleted'),
          ),
        );
        Navigator.pop(context, true);
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: VentioText('native.ui.delete_record_failed')),
        );
      }
    }
  }

  Future<void> _executeBusinessOperation(
    BusinessOperationDefinition operation,
  ) async {
    final queue = widget.queue;
    final profile = widget.hostProfile;
    final moduleVersion = widget.moduleVersion;
    final actor = profile?.actorId;
    final device = profile?.deviceId;
    final transitions = operation.effects
        .where((effect) => effect.type == 'document.transition')
        .toList(growable: false);
    final amendments = operation.effects
        .where((effect) => effect.type == 'document.amend')
        .toList(growable: false);
    final isAmendment = amendments.length == 1 && transitions.isEmpty;
    if (queue == null ||
        profile == null ||
        moduleVersion == null ||
        actor == null ||
        device == null ||
        _record.hostRevision == null ||
        _record.pendingCommandId != null ||
        _record.authorityState != 'HOST_ACCEPTED' ||
        (isAmendment
            ? _record.documentStatus != 2
            : transitions.length != 1 ||
                  transitions.single.targetStatus == null)) {
      return;
    }
    if (!isAmendment) {
      final transition = transitions.single;
      if ((transition.targetStatus == 1 && _record.documentStatus != 0) ||
          (transition.targetStatus == 2 && _record.documentStatus != 1)) {
        return;
      }
    }
    if (operation.inputs.isNotEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: VentioText(
            'native.ui.business_operation_inputs_unavailable',
          ),
        ),
      );
      return;
    }
    final commandId = createCommandId();
    final command = ExtensionBusinessOperationCommand.execute(
      commandId: commandId,
      tenantId: profile.tenantId,
      companyId: profile.companyId,
      branchId: profile.branchId,
      recordId: _record.recordId,
      expectedRevision: _record.hostRevision!,
      actorId: actor,
      deviceId: device,
      moduleId: widget.moduleId,
      moduleVersion: moduleVersion,
      docType: widget.definition.name,
      schemaVersion: widget.definition.schemaVersion,
      operationId: operation.id,
      operationVersion: operation.version,
      inputs: const {},
    );
    try {
      await queue.enqueue(command.envelope);
      if (isAmendment) {
        await widget.store.createAmendmentDraft(
          moduleId: widget.moduleId,
          docTypeName: widget.definition.name,
          sourceRecordId: _record.recordId,
          scope: widget.scope,
          expectedSourceRevision: _record.hostRevision!,
          commandId: commandId,
          linkField: amendments.single.linkField!,
        );
      } else {
        await widget.store.markRecordPending(
          recordId: _record.recordId,
          scope: widget.scope,
          commandId: commandId,
        );
      }
      await _loadRecord();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: VentioText('native.ui.business_operation_queue_failed'),
          ),
        );
      }
    }
  }

  Future<void> _reviewConflict() async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (context) => DynamicRecordConflictPage(
          store: widget.store,
          queue: widget.queue,
          moduleId: widget.moduleId,
          definition: widget.definition,
          scope: widget.scope,
          moduleVersion: widget.moduleVersion,
          hostProfile: widget.hostProfile,
          credentialVault: widget.credentialVault,
          hostPackageClientFactory: widget.hostPackageClientFactory,
          readableFields: widget.readableFields,
          writableFields: widget.writableFields,
          creatableFields: widget.creatableFields,
          record: _record,
        ),
      ),
    );
    if (!mounted || changed != true) return;
    await _loadRecord();
    if (_record.authorityState != 'CONFLICT' && mounted) {
      Navigator.pop(context, true);
    }
  }

  List<FieldDefinition> get _detailFields => widget.definition.detailFields
      .map(
        (name) =>
            widget.definition.fields.firstWhere((field) => field.name == name),
      )
      .where(
        (field) =>
            widget.readableFields?.contains(field.name) ??
            field.readPermission == null,
      )
      .toList(growable: false);

  @override
  Widget build(BuildContext context) {
    final record = _record;
    final conflicted = record.authorityState == 'CONFLICT';
    return Scaffold(
      appBar: AppBar(
        title: Text(
          context.ventioText(
            'native.ui.details_for_doctype',
            params: {
              'label': context.extensionMetadataText(
                widget.definition.labelKey,
                widget.definition.label,
              ),
            },
          ),
        ),
        actions: [
          if (_printFormats.isNotEmpty)
            IconButton(
              tooltip: context.ventioText('native.ui.print_record'),
              onPressed:
                  !_printingRecord &&
                      record.authorityState == 'HOST_ACCEPTED' &&
                      record.pendingCommandId == null &&
                      record.hostRevision != null &&
                      !record.isDeleted
                  ? _printRecord
                  : null,
              icon: _printingRecord
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.print_outlined),
            ),
          if (widget.definition.operations.contains('delete'))
            IconButton(
              tooltip: context.ventioText('native.ui.delete_record'),
              onPressed: record.pendingCommandId == null ? _deleteRecord : null,
              icon: const Icon(Icons.delete_outline),
            ),
        ],
      ),
      floatingActionButton:
          !conflicted &&
              record.documentStatus == 0 &&
              widget.definition.operations.contains('update') &&
              widget.definition.formFields.any((name) {
                final field = widget.definition.fields.firstWhere(
                  (field) => field.name == name,
                );
                return widget.writableFields?.contains(field.name) ??
                    field.writePermission == null;
              })
          ? FloatingActionButton.extended(
              onPressed: _editRecord,
              icon: const Icon(Icons.edit_outlined),
              label: const VentioText('native.ui.edit_record'),
            )
          : null,
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 860),
          child: ListView(
            padding: const EdgeInsets.all(24),
            children: [
              _LocalOnlyNotice(
                title: switch (record.authorityState) {
                  'HOST_ACCEPTED' => 'Host accepted record',
                  'PENDING' => 'Waiting for Host receipt',
                  'CONFLICT' => 'Host revision conflict',
                  'REJECTED' => 'Host rejected this operation',
                  _ => 'Provisional device record',
                },
                body: switch (record.authorityState) {
                  'HOST_ACCEPTED' =>
                    'Host revision ${record.hostRevision ?? record.revision} is authoritative. Local edits remain provisional until accepted.',
                  'PENDING' =>
                    'This record has a durable command in the local queue and is not shared until the Host returns a real receipt.',
                  'CONFLICT' =>
                    'The Host has revision ${record.hostRevision ?? 'unknown'}. Local values are preserved separately until you review the latest Host version.',
                  'REJECTED' =>
                    'The Host denied the queued operation. Local values are preserved on this device.',
                  _ =>
                    'The record is stored locally. A Host receipt is required before it becomes shared data.',
                },
                icon: record.authorityState == 'HOST_ACCEPTED'
                    ? Icons.verified_user_outlined
                    : Icons.info_outline,
              ),
              for (final operation in widget.definition.businessOperations)
                if (operation.effects.any((effect) {
                  if (effect.type == 'document.amend') {
                    return record.documentStatus == 2;
                  }
                  return effect.type == 'document.transition' &&
                      ((effect.targetStatus == 1 &&
                              record.documentStatus == 0) ||
                          (effect.targetStatus == 2 &&
                              record.documentStatus == 1));
                })) ...[
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed:
                        record.authorityState == 'HOST_ACCEPTED' &&
                            record.pendingCommandId == null
                        ? () => _executeBusinessOperation(operation)
                        : null,
                    icon: Icon(
                      operation.effects.any(
                            (effect) =>
                                effect.type == 'document.transition' &&
                                effect.targetStatus == 1,
                          )
                          ? Icons.task_alt
                          : operation.effects.any(
                              (effect) => effect.type == 'document.amend',
                            )
                          ? Icons.copy_outlined
                          : Icons.cancel_outlined,
                    ),
                    label: VentioText(
                      operation.effects.any(
                            (effect) =>
                                effect.type == 'document.transition' &&
                                effect.targetStatus == 1,
                          )
                          ? 'native.ui.submit_document'
                          : operation.effects.any(
                              (effect) => effect.type == 'document.amend',
                            )
                          ? 'native.ui.amend_document'
                          : 'native.ui.cancel_document',
                    ),
                  ),
                ],
              if (conflicted) ...[
                const SizedBox(height: 12),
                if (_conflictRefreshError != null)
                  Text(
                    _conflictRefreshError!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                if (record.conflictValues == null)
                  FilledButton.icon(
                    onPressed: _refreshingConflict
                        ? null
                        : _refreshConflictSnapshot,
                    icon: _refreshingConflict
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.sync),
                    label: Text(
                      _refreshingConflict
                          ? 'Fetching Host version…'
                          : 'Fetch latest Host version',
                    ),
                  )
                else ...[
                  Text(
                    context.ventioText(
                      'native.ui.host_snapshot_revision',
                      params: {'revision': record.conflictRevision},
                    ),
                    style: Theme.of(context).textTheme.labelLarge,
                  ),
                  OutlinedButton.icon(
                    onPressed: _refreshingConflict
                        ? null
                        : _refreshConflictSnapshot,
                    icon: const Icon(Icons.refresh),
                    label: const VentioText('native.ui.refresh_host_version'),
                  ),
                  FilledButton.icon(
                    onPressed: _reviewConflict,
                    icon: const Icon(Icons.compare_arrows),
                    label: const VentioText(
                      'native.ui.review_and_resolve_conflict',
                    ),
                  ),
                ],
              ],
              const SizedBox(height: 16),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final field in _detailFields) ...[
                        Text(
                          context.extensionMetadataText(
                            field.labelKey,
                            field.label,
                          ),
                          style: Theme.of(context).textTheme.labelLarge,
                        ),
                        const SizedBox(height: 4),
                        SelectableText(
                          _displayValue(
                            context,
                            field,
                            record.values[field.name],
                          ),
                        ),
                        const Divider(height: 24),
                      ],
                      Text(
                        context.ventioText(
                          'native.ui.local_host_revision',
                          params: {
                            'localRevision': record.revision,
                            'hostRevision': record.hostRevision ?? 'none',
                            'syncState': record.syncState,
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (_relationshipsLoading) const LinearProgressIndicator(),
              if (_relationshipError case final error?) Text(error),
              for (final relationship in _relationships)
                _relationshipCard(relationship),
              if (_recordAttachments case final attachments?)
                LocalRecordAttachmentsPanel(
                  service: attachments,
                  record: record,
                  scope: widget.scope,
                )
              else if (_attachmentError != null)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Text(_attachmentError!),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class DynamicRecordConflictPage extends StatefulWidget {
  const DynamicRecordConflictPage({
    required this.store,
    required this.queue,
    required this.moduleId,
    required this.definition,
    required this.scope,
    required this.record,
    this.moduleVersion,
    this.hostProfile,
    this.credentialVault,
    this.hostPackageClientFactory,
    this.readableFields,
    this.writableFields,
    this.creatableFields,
    super.key,
  });

  final LocalExtensionStore store;
  final LocalCommandQueue? queue;
  final String moduleId;
  final DocTypeDefinition definition;
  final RecordScope scope;
  final LocalExtensionRecord record;
  final String? moduleVersion;
  final HostConnectionProfile? hostProfile;
  final HostCredentialVault? credentialVault;
  final HostExtensionPackageClientFactory? hostPackageClientFactory;
  final Set<String>? readableFields;
  final Set<String>? writableFields;
  final Set<String>? creatableFields;

  @override
  State<DynamicRecordConflictPage> createState() =>
      _DynamicRecordConflictPageState();
}

class _DynamicRecordConflictPageState extends State<DynamicRecordConflictPage> {
  late final Map<String, String> _sources = {
    for (final field in widget.definition.fields) field.name: 'local',
  };
  bool _saving = false;

  Future<void> _useHostVersion() async {
    final discard = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const VentioText('native.ui.use_host_version'),
        content: const VentioText(
          'native.ui.this_replaces_the_local_provisional_values_with_the_latest_host_values_o',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const VentioText('native.ui.cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const VentioText('native.ui.replace_local_values'),
          ),
        ],
      ),
    );
    if (discard != true || !mounted) return;
    setState(() => _saving = true);
    try {
      await widget.store.resolveConflictWithHostSnapshot(
        recordId: widget.record.recordId,
        scope: widget.scope,
        readableFields: widget.readableFields,
        writableFields: widget.writableFields,
        creatableFields: widget.creatableFields,
      );
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(error.toString())));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _mergeAndEdit() async {
    final hostValues = widget.record.conflictValues;
    if (hostValues == null) return;
    final merged = <String, dynamic>{};
    for (final field in widget.definition.fields.where(
      (field) =>
          widget.readableFields?.contains(field.name) ??
          field.readPermission == null,
    )) {
      final chooseHost = _sources[field.name] == 'host';
      if (chooseHost && hostValues.containsKey(field.name)) {
        merged[field.name] = hostValues[field.name];
      } else if (widget.record.values.containsKey(field.name)) {
        merged[field.name] = widget.record.values[field.name];
      } else if (hostValues.containsKey(field.name)) {
        merged[field.name] = hostValues[field.name];
      }
    }
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (context) => DynamicRecordFormPage(
          store: widget.store,
          queue: widget.queue,
          moduleId: widget.moduleId,
          definition: widget.definition,
          scope: widget.scope,
          moduleVersion: widget.moduleVersion,
          hostProfile: widget.hostProfile,
          credentialVault: widget.credentialVault,
          hostPackageClientFactory: widget.hostPackageClientFactory,
          readableFields: widget.readableFields,
          writableFields: widget.writableFields,
          creatableFields: widget.creatableFields,
          record: widget.record,
          initialValues: merged,
        ),
      ),
    );
    if (mounted && changed == true) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final hostValues = widget.record.conflictValues;
    if (hostValues == null || widget.record.conflictRevision == null) {
      return Scaffold(
        appBar: AppBar(
          title: const VentioText('native.ui.resolve_record_conflict'),
        ),
        body: const Center(
          child: VentioText(
            'native.ui.fetch_the_latest_host_version_before_reviewing_this_conflict',
          ),
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(
        title: const VentioText('native.ui.review_record_conflict'),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 900),
          child: ListView(
            padding: const EdgeInsets.all(24),
            children: [
              Text(
                context.ventioText(
                  'native.ui.choose_conflict_values',
                  params: {'revision': widget.record.conflictRevision},
                ),
              ),
              const SizedBox(height: 16),
              for (final field in widget.definition.fields.where(
                (field) =>
                    widget.readableFields?.contains(field.name) ??
                    field.readPermission == null,
              ))
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          context.extensionMetadataText(
                            field.labelKey,
                            field.label,
                          ),
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          context.ventioText(
                            'native.ui.local_value',
                            params: {
                              'value': _displayValue(
                                context,
                                field,
                                widget.record.values[field.name],
                              ),
                            },
                          ),
                        ),
                        Text(
                          context.ventioText(
                            'native.ui.host_value',
                            params: {
                              'value': _displayValue(
                                context,
                                field,
                                hostValues[field.name],
                              ),
                            },
                          ),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          children: [
                            ChoiceChip(
                              label: const VentioText('native.ui.keep_local'),
                              selected: _sources[field.name] == 'local',
                              onSelected: _saving
                                  ? null
                                  : (_) => setState(
                                      () => _sources[field.name] = 'local',
                                    ),
                            ),
                            ChoiceChip(
                              label: const VentioText('native.ui.use_host'),
                              selected: _sources[field.name] == 'host',
                              onSelected: _saving
                                  ? null
                                  : (_) => setState(
                                      () => _sources[field.name] = 'host',
                                    ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: _saving ? null : _useHostVersion,
                icon: const Icon(Icons.download_done),
                label: const VentioText(
                  'native.ui.discard_local_edits_and_use_host_version',
                ),
              ),
              if (widget.definition.operations.contains('update'))
                FilledButton.icon(
                  onPressed: _saving ? null : _mergeAndEdit,
                  icon: const Icon(Icons.merge_type),
                  label: const VentioText(
                    'native.ui.continue_with_selected_values',
                  ),
                )
              else
                const VentioText(
                  'native.ui.this_doctype_does_not_grant_the_update_operation_so_merged_values_cannot',
                ),
            ],
          ),
        ),
      ),
    );
  }
}
