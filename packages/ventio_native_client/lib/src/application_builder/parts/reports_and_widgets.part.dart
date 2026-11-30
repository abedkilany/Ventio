part of '../extension_studio_page.dart';

class _ExtensionFormValues {
  const _ExtensionFormValues({
    required this.moduleId,
    required this.displayName,
    required this.description,
    required this.version,
    required this.dependencies,
  });

  final String moduleId;
  final String displayName;
  final String description;
  final String version;
  final Map<String, String> dependencies;
}

class _ReportBuilderDialog extends StatefulWidget {
  const _ReportBuilderDialog({required this.moduleId, required this.docTypes});

  final String moduleId;
  final List<Map<String, dynamic>> docTypes;

  @override
  State<_ReportBuilderDialog> createState() => _ReportBuilderDialogState();
}

class _ReportBuilderDialogState extends State<_ReportBuilderDialog> {
  final _formKey = GlobalKey<FormState>();
  final _id = TextEditingController();
  final _label = TextEditingController();
  String? _docType;
  String? _filter;
  String? _group;
  String? _sum;

  @override
  void initState() {
    super.initState();
    _docType = widget.docTypes.first['name'] as String;
  }

  @override
  void dispose() {
    _id.dispose();
    _label.dispose();
    super.dispose();
  }

  List<Map<String, dynamic>> get _fields =>
      ((widget.docTypes.firstWhere((type) => type['name'] == _docType)['fields']
                  as List)
              .cast<Map<String, dynamic>>())
          .where((field) => field['type'] != 'table')
          .toList();

  void _save() {
    if (!_formKey.currentState!.validate()) return;
    final id = _id.text.trim();
    final slug = widget.moduleId.toLowerCase().replaceAll(
      RegExp(r'[^a-z0-9]+'),
      '_',
    );
    final key = 'extension.$slug.report.$id';
    final aggregates = <Map<String, dynamic>>[
      {
        'id': 'row_count',
        'operation': 'count',
        'label': 'Count',
        'labelKey': '$key.row_count',
      },
      if (_sum != null)
        {
          'id': 'sum_total',
          'operation': 'sum',
          'field': _sum,
          'label': 'Total',
          'labelKey': '$key.sum_total',
        },
    ];
    Navigator.pop(context, <String, dynamic>{
      'id': id,
      'docType': _docType,
      'label': _label.text.trim(),
      'labelKey': key,
      if (_filter != null) 'filters': [_filter!],
      if (_group != null) 'groupBy': _group,
      if (_sum != null) 'sortBy': 'sum_total',
      'descending': true,
      'aggregates': aggregates,
    });
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const VentioText('native.ui.create_report'),
    content: SizedBox(
      width: 520,
      child: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: _id,
                decoration: InputDecoration(
                  labelText: context.ventioText('native.ui.report_id'),
                ),
                validator: (value) =>
                    RegExp(
                      r'^[a-z][a-z0-9_]{0,63}$',
                    ).hasMatch(value?.trim() ?? '')
                    ? null
                    : context.ventioText('native.ui.enter_valid_report_id'),
              ),
              TextFormField(
                controller: _label,
                decoration: InputDecoration(
                  labelText: context.ventioText('native.ui.report_label'),
                ),
                validator: (value) => (value?.trim().isNotEmpty ?? false)
                    ? null
                    : context.ventioText('native.ui.enter_report_label'),
              ),
              DropdownButtonFormField<String>(
                initialValue: _docType,
                decoration: InputDecoration(
                  labelText: context.ventioText('native.ui.source_doctype'),
                ),
                items: widget.docTypes
                    .map(
                      (type) => DropdownMenuItem(
                        value: type['name'] as String,
                        child: Text(type['label'] as String),
                      ),
                    )
                    .toList(),
                onChanged: (value) => setState(() {
                  _docType = value;
                  _filter = null;
                  _group = null;
                  _sum = null;
                }),
              ),
              _fieldDropdown(
                'native.ui.report_filter_field',
                _filter,
                (value) => _filter = value,
                nullable: true,
              ),
              _fieldDropdown(
                'native.ui.group_by_field',
                _group,
                (value) => _group = value,
                nullable: true,
              ),
              _fieldDropdown(
                'native.ui.sum_numeric_field',
                _sum,
                (value) => _sum = value,
                numericOnly: true,
                nullable: true,
              ),
            ],
          ),
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const VentioText('native.ui.cancel'),
      ),
      FilledButton(
        onPressed: _save,
        child: const VentioText('native.ui.save_report'),
      ),
    ],
  );

  Widget _fieldDropdown(
    String key,
    String? value,
    ValueChanged<String?> update, {
    bool numericOnly = false,
    bool nullable = false,
  }) {
    final fields = _fields
        .where(
          (field) =>
              !numericOnly ||
              const {'integer', 'decimal'}.contains(field['type']),
        )
        .toList();
    return DropdownButtonFormField<String>(
      initialValue: value,
      decoration: InputDecoration(labelText: context.ventioText(key)),
      items: [
        if (nullable)
          DropdownMenuItem<String>(
            value: null,
            child: Text(context.ventioText('native.ui.none')),
          ),
        ...fields.map(
          (field) => DropdownMenuItem(
            value: field['name'] as String,
            child: Text(field['label'] as String),
          ),
        ),
      ],
      onChanged: update,
    );
  }
}

class _PrintFormatBuilderDialog extends StatefulWidget {
  const _PrintFormatBuilderDialog({
    required this.moduleId,
    required this.docTypes,
  });

  final String moduleId;
  final List<Map<String, dynamic>> docTypes;

  @override
  State<_PrintFormatBuilderDialog> createState() =>
      _PrintFormatBuilderDialogState();
}

class _PrintFormatBuilderDialogState extends State<_PrintFormatBuilderDialog> {
  final _formKey = GlobalKey<FormState>();
  final _id = TextEditingController();
  final _label = TextEditingController();
  late String _docType;
  String _pageSize = 'a4';
  String _orientation = 'portrait';
  String? _field;
  String? _table;
  final List<Map<String, dynamic>> _blocks = [];

  Map<String, dynamic> get _selectedType =>
      widget.docTypes.firstWhere((type) => type['name'] == _docType);
  List<Map<String, dynamic>> get _fields =>
      (_selectedType['fields'] as List).cast<Map<String, dynamic>>();
  List<Map<String, dynamic>> get _scalarFields =>
      _fields.where((field) => field['type'] != 'table').toList();
  List<Map<String, dynamic>> get _tableFields =>
      _fields.where((field) => field['type'] == 'table').toList();

  @override
  void initState() {
    super.initState();
    _docType = widget.docTypes.first['name'] as String;
  }

  @override
  void dispose() {
    _id.dispose();
    _label.dispose();
    super.dispose();
  }

  void _appendField() {
    final field = _field;
    if (field == null || _blocks.length >= PrintFormatDefinition.maxBlocks) {
      return;
    }
    setState(() => _blocks.add({'type': 'field', 'field': field}));
  }

  void _appendTable() {
    final tableName = _table;
    if (tableName == null ||
        _blocks.length >= PrintFormatDefinition.maxBlocks) {
      return;
    }
    final table = _tableFields.firstWhere(
      (field) => field['name'] == tableName,
    );
    final child = table['childDocType'] as Map<String, dynamic>;
    final columns = (child['fields'] as List)
        .cast<Map<String, dynamic>>()
        .where((field) => field['type'] != 'table')
        .take(PrintFormatDefinition.maxColumnsPerTable)
        .map((field) => field['name'] as String)
        .toList();
    if (columns.isEmpty) return;
    setState(
      () => _blocks.add({
        'type': 'table',
        'field': tableName,
        'columns': columns,
      }),
    );
  }

  void _save() {
    if (!_formKey.currentState!.validate() || _blocks.isEmpty) return;
    final id = _id.text.trim();
    final slug = widget.moduleId.toLowerCase().replaceAll(
      RegExp(r'[^a-z0-9]+'),
      '_',
    );
    Navigator.pop(context, <String, dynamic>{
      'id': id,
      'docType': _docType,
      'label': _label.text.trim(),
      'labelKey': 'extension.$slug.print.$id',
      'pageSize': _pageSize,
      'orientation': _orientation,
      'blocks': _blocks,
    });
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const VentioText('native.ui.create_print_format'),
    content: SizedBox(
      width: 600,
      child: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: _id,
                decoration: InputDecoration(
                  labelText: context.ventioText('native.ui.print_format_id'),
                ),
                validator: (value) =>
                    RegExp(
                      r'^[a-z][a-z0-9_]{0,63}$',
                    ).hasMatch(value?.trim() ?? '')
                    ? null
                    : context.ventioText(
                        'native.ui.enter_valid_print_format_id',
                      ),
              ),
              TextFormField(
                controller: _label,
                decoration: InputDecoration(
                  labelText: context.ventioText('native.ui.print_format_label'),
                ),
                validator: (value) => value?.trim().isNotEmpty == true
                    ? null
                    : context.ventioText('native.ui.enter_print_format_label'),
              ),
              DropdownButtonFormField<String>(
                initialValue: _docType,
                decoration: InputDecoration(
                  labelText: context.ventioText('native.ui.source_doctype'),
                ),
                items: widget.docTypes
                    .map(
                      (type) => DropdownMenuItem(
                        value: type['name'] as String,
                        child: Text(type['label'] as String),
                      ),
                    )
                    .toList(),
                onChanged: (value) => setState(() {
                  _docType = value!;
                  _field = null;
                  _table = null;
                }),
              ),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      initialValue: _pageSize,
                      decoration: InputDecoration(
                        labelText: context.ventioText('native.ui.page_size'),
                      ),
                      items: [
                        DropdownMenuItem(
                          value: 'a4',
                          child: Text(context.ventioText('native.ui.a4')),
                        ),
                        DropdownMenuItem(
                          value: 'letter',
                          child: Text(context.ventioText('native.ui.letter')),
                        ),
                      ],
                      onChanged: (value) => setState(() => _pageSize = value!),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      initialValue: _orientation,
                      decoration: InputDecoration(
                        labelText: context.ventioText('native.ui.orientation'),
                      ),
                      items: [
                        DropdownMenuItem(
                          value: 'portrait',
                          child: Text(context.ventioText('native.ui.portrait')),
                        ),
                        DropdownMenuItem(
                          value: 'landscape',
                          child: Text(
                            context.ventioText('native.ui.landscape'),
                          ),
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
                            _scalarFields.any(
                              (field) => field['name'] == _field,
                            )
                            ? _field
                            : null,
                        decoration: InputDecoration(
                          labelText: context.ventioText(
                            'native.ui.field_block',
                          ),
                        ),
                        items: _scalarFields
                            .map(
                              (field) => DropdownMenuItem(
                                value: field['name'] as String,
                                child: Text(field['label'] as String),
                              ),
                            )
                            .toList(),
                        onChanged: (value) => setState(() => _field = value),
                      ),
                    ),
                    IconButton(
                      onPressed: _appendField,
                      icon: const Icon(Icons.add),
                      tooltip: context.ventioText('native.ui.add_field_block'),
                    ),
                  ],
                ),
              if (_tableFields.isNotEmpty)
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        initialValue:
                            _tableFields.any((field) => field['name'] == _table)
                            ? _table
                            : null,
                        decoration: InputDecoration(
                          labelText: context.ventioText(
                            'native.ui.child_table_block',
                          ),
                        ),
                        items: _tableFields
                            .map(
                              (field) => DropdownMenuItem(
                                value: field['name'] as String,
                                child: Text(field['label'] as String),
                              ),
                            )
                            .toList(),
                        onChanged: (value) => setState(() => _table = value),
                      ),
                    ),
                    IconButton(
                      onPressed: _appendTable,
                      icon: const Icon(Icons.add),
                      tooltip: context.ventioText('native.ui.add_table_block'),
                    ),
                  ],
                ),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: _blocks.length >= PrintFormatDefinition.maxBlocks
                      ? null
                      : () =>
                            setState(() => _blocks.add({'type': 'page_break'})),
                  icon: const Icon(Icons.insert_page_break_outlined),
                  label: const VentioText('native.ui.add_page_break'),
                ),
              ),
              for (var index = 0; index < _blocks.length; index++)
                ListTile(
                  dense: true,
                  leading: Icon(
                    _blocks[index]['type'] == 'page_break'
                        ? Icons.insert_page_break_outlined
                        : _blocks[index]['type'] == 'table'
                        ? Icons.table_rows_outlined
                        : Icons.text_fields_outlined,
                  ),
                  title: Text(
                    _blocks[index]['type'] == 'page_break'
                        ? context.ventioText('native.ui.page_break')
                        : '${_blocks[index]['type'] == 'table' ? context.ventioText('native.ui.table') : context.ventioText('native.ui.field')}: ${_blocks[index]['field']}',
                  ),
                  trailing: IconButton(
                    onPressed: () => setState(() => _blocks.removeAt(index)),
                    icon: const Icon(Icons.remove_circle_outline),
                    tooltip: context.ventioText('native.ui.remove_block'),
                  ),
                ),
              if (_blocks.isEmpty)
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    context.ventioText('native.ui.add_print_content_block'),
                  ),
                ),
            ],
          ),
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const VentioText('native.ui.cancel'),
      ),
      FilledButton(
        onPressed: _save,
        child: const VentioText('native.ui.save_print_format'),
      ),
    ],
  );
}

class _ExtensionFormDialog extends StatefulWidget {
  const _ExtensionFormDialog({
    this.extension,
    this.availableExtensions = const [],
  });

  final LocalExtension? extension;
  final List<LocalExtension> availableExtensions;

  @override
  State<_ExtensionFormDialog> createState() => _ExtensionFormDialogState();
}

class _ExtensionFormDialogState extends State<_ExtensionFormDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _moduleId;
  late final TextEditingController _name;
  late final TextEditingController _description;
  late final TextEditingController _version;
  late final Map<String, String> _dependencies;

  @override
  void initState() {
    super.initState();
    final extension = widget.extension;
    _moduleId = TextEditingController(
      text: extension?.moduleId ?? 'com.example.new_extension',
    );
    _name = TextEditingController(text: extension?.displayName ?? '');
    _description = TextEditingController(text: extension?.description ?? '');
    _version = TextEditingController(text: extension?.version ?? '0.1.0');
    _dependencies = Map.of(extension?.dependencies ?? const {});
  }

  @override
  void dispose() {
    _moduleId.dispose();
    _name.dispose();
    _description.dispose();
    _version.dispose();
    super.dispose();
  }

  void _save() {
    if (!_formKey.currentState!.validate()) return;
    Navigator.pop(
      context,
      _ExtensionFormValues(
        moduleId: _moduleId.text.trim(),
        displayName: _name.text.trim(),
        description: _description.text.trim(),
        version: _version.text.trim(),
        dependencies: Map.unmodifiable(_dependencies),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.extension != null;
    return AlertDialog(
      title: Text(editing ? 'Edit extension details' : 'Create extension'),
      content: SizedBox(
        width: 520,
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  controller: _moduleId,
                  readOnly: editing,
                  decoration: InputDecoration(
                    labelText: context.ventioText('native.ui.module_id'),
                    hintText: context.ventioText(
                      'native.ui.com_example_asset_register',
                    ),
                    helperText: context.ventioText(
                      'native.ui.stable_namespaced_id_it_cannot_be_changed_later',
                    ),
                  ),
                  validator: (value) => _identifierError(
                    value,
                    RegExp(r'^[a-z][a-z0-9]*(?:[._-][a-z0-9]+)*$'),
                    'Use lowercase words separated by dots, such as com.example.assets.',
                  ),
                ),
                const SizedBox(height: 8),
                TextFormField(
                  controller: _name,
                  decoration: InputDecoration(
                    labelText: context.ventioText('native.ui.display_name'),
                  ),
                  validator: (value) => _requiredText(value, 'Enter a name.'),
                ),
                const SizedBox(height: 8),
                TextFormField(
                  controller: _description,
                  minLines: 2,
                  maxLines: 4,
                  decoration: InputDecoration(
                    labelText: context.ventioText('native.ui.description'),
                  ),
                ),
                const SizedBox(height: 8),
                TextFormField(
                  controller: _version,
                  decoration: InputDecoration(
                    labelText: context.ventioText('native.ui.version'),
                    helperText: context.ventioText(
                      'native.ui.semantic_version_for_example_0_1_0',
                    ),
                  ),
                  validator: (value) {
                    final raw = value?.trim() ?? '';
                    if (!RegExp(
                      r'^(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)$',
                    ).hasMatch(raw)) {
                      return context.ventioText(
                        'native.ui.enter_semantic_version',
                      );
                    }
                    final previous = widget.extension?.version;
                    if (previous != null && compareSemver(raw, previous) < 0) {
                      return context.ventioText(
                        'native.ui.version_cannot_move_backwards',
                      );
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 12),
                const Align(
                  alignment: Alignment.centerLeft,
                  child: VentioText(
                    'native.ui.dependencies',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Padding(
                    padding: const EdgeInsets.only(top: 4, bottom: 4),
                    child: Text(
                      widget.extension?.state == ExtensionState.active
                          ? 'Disable this extension before changing dependencies.'
                          : 'Dependencies must be installed locally. Version 0.x dependencies accept patch updates only; later versions accept updates within the same major version.',
                    ),
                  ),
                ),
                if (widget.availableExtensions
                    .where(
                      (item) => item.moduleId != widget.extension?.moduleId,
                    )
                    .isEmpty)
                  const Align(
                    alignment: Alignment.centerLeft,
                    child: VentioText(
                      'native.ui.create_another_extension_to_add_a_dependency',
                    ),
                  )
                else
                  for (final dependency in widget.availableExtensions.where(
                    (item) => item.moduleId != widget.extension?.moduleId,
                  ))
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      value: _dependencies.containsKey(dependency.moduleId),
                      title: Text(dependency.displayName),
                      subtitle: Text(
                        '${dependency.moduleId} · ${_dependencyVersionRange(MapEntry(dependency.moduleId, _dependencies[dependency.moduleId] ?? dependency.version))}',
                      ),
                      onChanged:
                          widget.extension?.state == ExtensionState.active
                          ? null
                          : (selected) {
                              setState(() {
                                if (selected == true) {
                                  _dependencies[dependency.moduleId] =
                                      _dependencies[dependency.moduleId] ??
                                      dependency.version;
                                } else {
                                  _dependencies.remove(dependency.moduleId);
                                }
                              });
                            },
                    ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const VentioText('native.ui.cancel'),
        ),
        FilledButton(
          onPressed: _save,
          child: Text(editing ? 'Save changes' : 'Create draft'),
        ),
      ],
    );
  }
}

class _ExtensionCard extends StatelessWidget {
  const _ExtensionCard({required this.extension, required this.onTap});

  final LocalExtension extension;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: ListTile(
        onTap: onTap,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 18,
          vertical: 10,
        ),
        leading: const CircleAvatar(child: Icon(Icons.extension_outlined)),
        title: Text(extension.displayName),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            context.ventioText(
              'native.ui.extension_module_version',
              params: {
                'moduleId': extension.moduleId,
                'version': extension.version,
              },
            ),
          ),
        ),
        trailing: Wrap(
          spacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            _StatusPill(label: extension.state.databaseValue),
            const Icon(Icons.chevron_right),
          ],
        ),
      ),
    );
  }
}

class _DocTypeCard extends StatelessWidget {
  const _DocTypeCard({
    required this.metadata,
    required this.active,
    required this.onEdit,
    required this.onPreview,
    required this.onOpen,
  });

  final Map<String, dynamic> metadata;
  final bool active;
  final VoidCallback onEdit;
  final VoidCallback onPreview;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final fields = metadata['fields'] as List;
    final label = metadata['label'] as String;
    final ui = metadata['ui'];
    final pageTitle = ui is Map && ui['pageTitle'] is String
        ? ui['pageTitle'] as String
        : label;
    final pageIcon = ui is Map && ui['pageIcon'] is String
        ? ui['pageIcon'] as String
        : 'list';
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 12,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Icon(_generatedPageIcon(pageIcon)),
                Text(pageTitle, style: Theme.of(context).textTheme.titleMedium),
                _StatusPill(label: 'SCHEMA ${metadata['schemaVersion']}'),
                Text(
                  context.ventioText(
                    'native.ui.fields_count',
                    params: {'count': fields.length},
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              context.ventioText(
                'native.ui.operational_doctype',
                params: {'label': label},
              ),
            ),
            if (pageTitle != label) ...[
              const SizedBox(height: 2),
              Text(
                context.ventioText(
                  'native.ui.record_label',
                  params: {'label': label},
                ),
              ),
            ],
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final item in fields.take(6))
                  Chip(
                    visualDensity: VisualDensity.compact,
                    label: Text('${item['label']} · ${item['type']}'),
                  ),
                if (fields.length > 6)
                  Chip(
                    label: Text(
                      context.ventioText(
                        'native.ui.more_fields',
                        params: {'count': fields.length - 6},
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: onPreview,
                  icon: const Icon(Icons.preview_outlined),
                  label: const VentioText('native.ui.preview'),
                ),
                if (active)
                  FilledButton.tonalIcon(
                    onPressed: onOpen,
                    icon: const Icon(Icons.open_in_new),
                    label: const VentioText('native.ui.open_records'),
                  ),
                TextButton.icon(
                  onPressed: onEdit,
                  icon: const Icon(Icons.edit_outlined),
                  label: const VentioText('native.ui.edit_schema'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _FieldCard extends StatelessWidget {
  const _FieldCard({
    required this.field,
    this.isCustom = false,
    required this.onEdit,
    required this.onDelete,
    this.onMoveUp,
    this.onMoveDown,
  });

  final Map<String, dynamic> field;
  final bool isCustom;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final VoidCallback? onMoveUp;
  final VoidCallback? onMoveDown;

  @override
  Widget build(BuildContext context) {
    final detail = field['type'] == 'reference'
        ? context.ventioText(
            'native.ui.related_to',
            params: {'referenceTo': field['referenceTo']},
          )
        : field['type'] == 'enum'
        ? (field['enumValues'] as List).join(', ')
        : field['type'] == 'text'
        ? context.ventioText(
            'native.ui.maximum_characters',
            params: {'maxLength': field['maxLength']},
          )
        : field['type'] as String;
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        leading: const Icon(Icons.drag_indicator),
        title: Text(
          '${field['label']} · ${field['name']}'
          '${isCustom ? ' · Custom' : ''}',
        ),
        subtitle: Text(
          context.ventioText(
            'native.ui.field_card_summary',
            params: {
              'detail': detail,
              'requiredness': context.ventioText(
                field['required'] == true
                    ? 'native.ui.required'
                    : 'native.ui.optional',
              ),
            },
          ),
        ),
        trailing: Wrap(
          children: [
            if (isCustom) ...[
              IconButton(
                onPressed: onMoveUp,
                tooltip: context.ventioText('native.ui.move_custom_field_up'),
                icon: const Icon(Icons.keyboard_arrow_up),
              ),
              IconButton(
                onPressed: onMoveDown,
                tooltip: context.ventioText('native.ui.move_custom_field_down'),
                icon: const Icon(Icons.keyboard_arrow_down),
              ),
            ],
            IconButton(
              onPressed: onEdit,
              tooltip: context.ventioText('native.ui.edit_field'),
              icon: const Icon(Icons.edit_outlined),
            ),
            IconButton(
              onPressed: onDelete,
              tooltip: context.ventioText('native.ui.remove_field'),
              icon: const Icon(Icons.delete_outline),
            ),
          ],
        ),
      ),
    );
  }
}

class _RecordCard extends StatelessWidget {
  const _RecordCard({
    required this.record,
    required this.columns,
    required this.onTap,
  });

  final LocalExtensionRecord record;
  final List<FieldDefinition> columns;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final primary = columns.isEmpty ? null : columns.first;
    final revisionLabel = switch (record.authorityState) {
      'HOST_ACCEPTED' => 'native.ui.record_revision_host_confirmed',
      'LOCAL_ONLY' => 'native.ui.record_revision_local_only',
      _ => 'native.ui.record_revision',
    };
    final revision = record.authorityState == 'HOST_ACCEPTED'
        ? record.hostRevision ?? record.revision
        : record.revision;
    final summary = (primary == null ? columns : columns.skip(1)).take(3).map((
      field,
    ) {
      return '${context.extensionMetadataText(field.labelKey, field.label)}: ${_displayValue(context, field, record.values[field.name])}';
    }).toList();
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: ListTile(
        onTap: onTap,
        leading: const CircleAvatar(child: Icon(Icons.description_outlined)),
        title: Text(
          primary == null
              ? context.ventioText(
                  'native.ui.record_id_fallback',
                  params: {'recordId': record.recordId},
                )
              : _displayValue(context, primary, record.values[primary.name]),
        ),
        subtitle: Text(
          [
            if (summary.isNotEmpty) summary.join(' · '),
            context.ventioText(revisionLabel, params: {'revision': revision}),
          ].join(' · '),
        ),
        trailing: const Icon(Icons.chevron_right),
      ),
    );
  }
}

class _MetadataText extends StatelessWidget {
  const _MetadataText({required this.label, required this.value});
  final String label;
  final String value;
  @override
  Widget build(BuildContext context) => RichText(
    text: TextSpan(
      style: DefaultTextStyle.of(context).style,
      children: [
        TextSpan(
          text: '$label: ',
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        TextSpan(text: value),
      ],
    ),
  );
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.secondaryContainer,
      borderRadius: BorderRadius.circular(99),
    ),
    child: Text(label, style: Theme.of(context).textTheme.labelSmall),
  );
}

class _LocalOnlyNotice extends StatelessWidget {
  const _LocalOnlyNotice({
    required this.title,
    required this.body,
    required this.icon,
  });
  final String title;
  final String body;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Card(
    color: Theme.of(context).colorScheme.secondaryContainer,
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: Theme.of(context).textTheme.titleSmall),
                const SizedBox(height: 4),
                Text(body),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

class _StateCard extends StatelessWidget {
  const _StateCard({
    required this.icon,
    required this.title,
    required this.body,
    this.action,
  });

  final IconData icon;
  final String title;
  final String body;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 30),
          const SizedBox(height: 12),
          Text(title, style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 6),
          Text(body),
          if (action != null) ...[const SizedBox(height: 16), action!],
        ],
      ),
    ),
  );
}

String _messageNamespace(String moduleId) =>
    'extension.${moduleId.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '_')}';

String? _requiredText(String? value, String error) =>
    (value == null || value.trim().isEmpty) ? error : null;

String? _identifierError(String? value, RegExp pattern, String message) {
  final raw = value?.trim() ?? '';
  return pattern.hasMatch(raw) ? null : message;
}

String? _docTypeIdentifierError(String? value) => _identifierError(
  value,
  RegExp(r'^[A-Z][A-Za-z0-9_]*$'),
  'Use an identifier such as Asset or AssetAssignment.',
);

String _enumLabel(BuildContext context, FieldDefinition field, String value) {
  final raw = field.enumValues;
  if (!raw.contains(value)) return value;
  final fallback =
      field.enumLabels[value] ??
      value
          .replaceAll('_', ' ')
          .split(' ')
          .map((part) {
            if (part.isEmpty) return part;
            return '${part[0].toUpperCase()}${part.substring(1)}';
          })
          .join(' ');
  final key =
      field.enumLabelKeys[value] ??
      '${field.labelKey.substring(0, field.labelKey.lastIndexOf('.label'))}.enum.$value';
  return context.extensionMetadataText(key, fallback);
}

String _displayValue(
  BuildContext context,
  FieldDefinition field,
  Object? value,
) {
  if (value == null || value == '') return '—';
  if (field.type == 'enum') return _enumLabel(context, field, value.toString());
  return value.toString();
}

String _recordTitle(LocalExtensionRecord record) {
  final first = record.values.values.firstWhere(
    (value) => value != null && value.toString().isNotEmpty,
    orElse: () => record.recordId,
  );
  return first.toString();
}

bool _isHostRecordReadDenial(Object error) {
  if (error is! HostPackageTransportException) return false;
  if (error.statusCode == 401 ||
      error.statusCode == 403 ||
      error.statusCode == 404) {
    return true;
  }
  return const {
    'EXTENSION_NOT_APPROVED',
    'EXTENSION_REVOKED',
    'UPGRADE_REQUIRED',
    'LOCAL_PACKAGE_DIFFERS_FROM_HOST_APPROVED_RELEASE',
    'HOST_PACKAGE_INTEGRITY_FAILED',
  }.contains(error.code);
}

String _dependencyVersionRange(MapEntry<String, String> dependency) {
  final version = semverParts(dependency.value);
  final upperBound = version[0] == 0
      ? '0.${version[1] + 1}.0'
      : '${version[0] + 1}.0.0';
  return '>=${dependency.value}, <$upperBound';
}

final RegExp _enumValue = RegExp(r'^[a-z][a-z0-9_]*$');
