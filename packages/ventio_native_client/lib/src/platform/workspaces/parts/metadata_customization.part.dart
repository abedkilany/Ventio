part of '../workspace_page.dart';

class MetadataCustomizationEditor extends StatefulWidget {
  const MetadataCustomizationEditor({
    required this.body,
    required this.base,
    required this.definition,
    required this.namespace,
    super.key,
  });
  final Map<String, dynamic> body;
  final ExtensionBundle base;
  final DocTypeDefinition definition;
  final String namespace;
  @override
  State<MetadataCustomizationEditor> createState() =>
      _CustomizationEditorState();
}

class _CustomizationEditorState extends State<MetadataCustomizationEditor> {
  late final _label = TextEditingController(
    text:
        (widget.body['properties'] as Map)['label'] as String? ??
        widget.definition.label,
  );
  late final _pageTitle = TextEditingController(
    text:
        (widget.body['ui'] as Map)['pageTitle'] as String? ??
        widget.definition.pageTitle,
  );
  late final _pageOrder = TextEditingController(
    text:
        '${(widget.body['ui'] as Map)['pageOrder'] ?? widget.definition.pageOrder}',
  );
  late String _pageIcon =
      (widget.body['ui'] as Map)['pageIcon'] as String? ??
      widget.definition.pageIcon;
  final _fieldName = TextEditingController(text: 'custom_');
  final _fieldLabel = TextEditingController();
  String _type = 'text';
  late final _fields = List<Map<String, dynamic>>.from(
    (widget.body['fields'] as List).map((field) => requireMap(field, 'field')),
  );
  late final _layouts = {
    for (final name in ['listColumns', 'formFields', 'detailFields'])
      name: List<String>.from(
        (widget.body['ui'] as Map)[name] as List? ??
            switch (name) {
              'listColumns' => widget.definition.listColumns,
              'formFields' => widget.definition.formFields,
              _ => widget.definition.detailFields,
            },
      ),
  };
  String? _error;
  @override
  void dispose() {
    _label.dispose();
    _pageTitle.dispose();
    _pageOrder.dispose();
    _fieldName.dispose();
    _fieldLabel.dispose();
    super.dispose();
  }

  Map<String, dynamic> get _body => {
    ...widget.body,
    'fields': _fields,
    'properties': {
      'label': _label.text,
      'labelKey': _labelKey('label', _label.text),
    },
    'ui': {
      ...requireMap(widget.body['ui'], 'ui'),
      ..._layouts,
      'pageTitle': _pageTitle.text,
      'pageTitleKey': _labelKey('page_title', _pageTitle.text),
      'pageIcon': _pageIcon,
      'pageOrder': int.tryParse(_pageOrder.text) ?? -1,
    },
  };
  String _labelKey(String part, String value) =>
      '${widget.namespace}.custom.${widget.definition.name.toLowerCase()}.$part.v_${sha256.convert(utf8.encode(value))}';
  Future<void> _editCustomLabel(Map<String, dynamic> field) async {
    final controller = TextEditingController(text: field['label'] as String);
    try {
      final value = await showDialog<String>(
        context: context,
        builder: (_) => AlertDialog(
          title: const VentioText('native.wave2.edit_custom_field_label'),
          content: TextField(controller: controller, maxLength: 120),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const VentioText('native.wave2.cancel_19766ed6'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, controller.text.trim()),
              child: const VentioText('native.wave2.save_reviewed_label'),
            ),
          ],
        ),
      );
      if (value == null || value.isEmpty || !mounted) return;
      setState(() {
        field['label'] = value;
        field['labelKey'] = _labelKey(
          (field['name'] as String).toLowerCase(),
          value,
        );
      });
    } finally {
      controller.dispose();
    }
  }

  void _addField() {
    try {
      final candidate = <String, dynamic>{
        'name': _fieldName.text,
        'type': _type,
        'required': false,
        'label': _fieldLabel.text,
        'labelKey': _labelKey(_fieldName.text.toLowerCase(), _fieldLabel.text),
        if (_type == 'text' || _type == 'long_text')
          'maxLength': _type == 'text' ? 255 : 4000,
        if (_type == 'decimal') 'precision': 2,
        'readPermission': widget.definition.permissions['read'],
        'writePermission': widget.definition.permissions['update'],
      };
      MetadataCustomization.fromJson({
        ..._body,
        'fields': [..._fields, candidate],
      });
      setState(() {
        _fields.add(candidate);
        for (final layout in _layouts.values) {
          layout.add(candidate['name'] as String);
        }
        _fieldName.text = 'custom_';
        _fieldLabel.clear();
        _error = null;
      });
    } on ContractError catch (error) {
      setState(() => _error = error.details);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const VentioText('native.wave2.customize_metadata_4327cfc6'),
    content: SizedBox(
      width: 680,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const VentioText(
              'native.wave2.saved_changes_remain_a_local_draft_until_the_hos_d77e3ea8',
            ),
            TextField(
              controller: _label,
              decoration: InputDecoration(
                labelText: context.ventioText(
                  'native.wave2.doctype_label_ad7cd347',
                ),
              ),
            ),
            TextField(
              controller: _pageTitle,
              maxLength: 120,
              decoration: InputDecoration(
                labelText: context.ventioText(
                  'native.wave2.navigation_title_16e6d160',
                ),
              ),
            ),
            TextField(
              controller: _pageOrder,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                labelText: context.ventioText(
                  'native.wave2.navigation_order_0_to_10000_cbbe3acf',
                ),
              ),
            ),
            DropdownButtonFormField<String>(
              initialValue: _pageIcon,
              decoration: InputDecoration(
                labelText: context.ventioText(
                  'native.wave2.navigation_icon_0f9ef86b',
                ),
              ),
              items: [
                for (final icon in [
                  'list',
                  'folder',
                  'article',
                  'location',
                  'business',
                  'tag',
                  'event',
                  'checklist',
                  'grid',
                ])
                  DropdownMenuItem(value: icon, child: Text(icon)),
              ],
              onChanged: (value) => setState(() => _pageIcon = value!),
            ),
            const Divider(),
            for (final field in _fields)
              ListTile(
                title: Text(field['label'] as String),
                subtitle: Text('${field['name']} · ${field['type']}'),
              ),
            TextField(
              controller: _fieldName,
              decoration: InputDecoration(
                labelText: context.ventioText(
                  'native.wave2.custom_field_identifier_b1bffb4f',
                ),
              ),
            ),
            TextField(
              controller: _fieldLabel,
              decoration: InputDecoration(
                labelText: context.ventioText(
                  'native.wave2.custom_field_label_aac7f6f5',
                ),
              ),
            ),
            DropdownButtonFormField<String>(
              isExpanded: true,
              initialValue: _type,
              decoration: InputDecoration(
                labelText: context.ventioText(
                  'native.wave2.field_type_01f04ff7',
                ),
              ),
              items:
                  [
                        'text',
                        'long_text',
                        'integer',
                        'decimal',
                        'boolean',
                        'date',
                        'datetime',
                      ]
                      .map(
                        (type) =>
                            DropdownMenuItem(value: type, child: Text(type)),
                      )
                      .toList(),
              onChanged: (value) => setState(() => _type = value!),
            ),
            TextButton.icon(
              onPressed: _addField,
              icon: const Icon(Icons.add),
              label: const VentioText(
                'native.wave2.add_optional_field_ecf829c3',
              ),
            ),
            for (final field in _fields)
              ListTile(
                title: Text(field['label'] as String),
                subtitle: Text('${field['name']} / ${field['type']}'),
                trailing: IconButton(
                  onPressed: () => _editCustomLabel(field),
                  icon: const Icon(Icons.edit),
                ),
              ),
            for (final layout in _layouts.entries) ...[
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(
                  context.ventioText(switch (layout.key) {
                    'listColumns' => 'native.wave2.list_columns',
                    'formFields' => 'native.wave2.form_fields',
                    _ => 'native.wave2.detail_fields',
                  }),
                ),
              ),
              Wrap(
                spacing: 8,
                children: [
                  for (final field in <Map<String, dynamic>>[
                    for (final field in widget.definition.fields)
                      {'name': field.name, 'label': field.label},
                    ..._fields,
                  ])
                    FilterChip(
                      label: Text(field['label'] as String),
                      selected: layout.value.contains(field['name']),
                      onSelected: (selected) => setState(() {
                        selected
                            ? layout.value.add(field['name'] as String)
                            : layout.value.remove(field['name']);
                      }),
                    ),
                ],
              ),
              Wrap(
                spacing: 8,
                children: [
                  for (final name in layout.value)
                    ActionChip(
                      label: Text('$name ↑'),
                      onPressed: () => setState(() {
                        final index = layout.value.indexOf(name);
                        if (index > 0) {
                          layout.value.removeAt(index);
                          layout.value.insert(index - 1, name);
                        }
                      }),
                    ),
                ],
              ),
            ],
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
            MetadataCustomization.fromJson(_body).merge(widget.base);
            Navigator.pop(context, _body);
          } on ContractError catch (error) {
            setState(() => _error = error.details);
          }
        },
        child: const VentioText('native.wave2.save_local_draft_960fc7ca'),
      ),
    ],
  );
}
