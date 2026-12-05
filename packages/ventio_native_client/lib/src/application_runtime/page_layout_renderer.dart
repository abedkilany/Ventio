import 'package:flutter/material.dart';
import 'package:ventio_core/ventio_core.dart';

import '../application_manager/local_extension_store.dart';
import '../applications/local_extension.dart';
import '../platform/applications/local_application_service.dart';
import '../platform/applications/local_ui_action_dispatcher.dart';
import '../platform/localization/app_localization.dart';
import '../records/local_record_models.dart';
import 'dynamic_record_details_page.dart';
import 'dynamic_record_form_page.dart';
import 'dynamic_record_grid_page.dart';

/// Renders only the validated, versioned S056 page layout tree. All record
/// reads use the local application service and its current authorization.
class PageLayoutRenderer extends StatefulWidget {
  const PageLayoutRenderer({
    required this.store,
    required this.applicationService,
    required this.moduleId,
    required this.definition,
    required this.scope,
    this.previewOnly = false,
    this.previewValues,
    super.key,
  });

  final LocalExtensionStore store;
  final LocalApplicationService applicationService;
  final String moduleId;
  final DocTypeDefinition definition;
  final RecordScope scope;
  final bool previewOnly;
  final Map<String, dynamic>? previewValues;

  @override
  State<PageLayoutRenderer> createState() => _PageLayoutRendererState();
}

class _PageLayoutRendererState extends State<PageLayoutRenderer> {
  Map<String, DocTypeDefinition> _definitions = const {};
  Map<String, List<LocalExtensionRecord>> _records = const {};
  ExtensionBundle? _ownerBundle;
  LocalExtensionRecord? _selectedRecord;
  bool _loading = true;
  bool _available = true;

  PageLayoutDefinition? get _layout => widget.definition.pageLayout;

  String _key(String moduleId, String docType) => '$moduleId::$docType';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant PageLayoutRenderer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.store != widget.store ||
        oldWidget.moduleId != widget.moduleId ||
        oldWidget.definition.name != widget.definition.name ||
        oldWidget.definition.pageLayout != widget.definition.pageLayout ||
        oldWidget.scope != widget.scope) {
      _load();
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _available = true;
      _definitions = const {};
      _records = const {};
      _ownerBundle = null;
      _selectedRecord = null;
    });
    try {
      final layout = _layout;
      if (layout == null) throw LocalUiActionDispatcher.unavailable;
      if (widget.previewOnly) {
        final definitions = <String, DocTypeDefinition>{
          _key(widget.moduleId, widget.definition.name): widget.definition,
        };
        if (!mounted) return;
        setState(() {
          _definitions = Map.unmodifiable(definitions);
          _loading = false;
        });
        return;
      }
      final modules = <String>{widget.moduleId};
      final bindings = <String, PageLayoutBinding>{};
      for (final node in _nodes(layout.root)) {
        if (node.binding case final binding?) {
          modules.add(binding.moduleId);
          bindings[_key(binding.moduleId, binding.docType)] = binding;
        }
      }
      final bundles = <String, ExtensionBundle>{};
      for (final moduleId in modules) {
        final extension = await widget.store.getExtension(moduleId);
        if (extension == null ||
            !extension.isInstalled ||
            extension.state != ExtensionState.active) {
          throw LocalUiActionDispatcher.unavailable;
        }
        final bundle = await widget.store.readInstalledBundle(moduleId);
        if (bundle.moduleId != moduleId) throw LocalUiActionDispatcher.unavailable;
        bundles[moduleId] = bundle;
      }
      final ownerBundle = bundles[widget.moduleId];
      if (ownerBundle == null) throw LocalUiActionDispatcher.unavailable;
      final definitions = <String, DocTypeDefinition>{};
      for (final bundle in bundles.values) {
        for (final definition in bundle.docTypes) {
          definitions[_key(definition.moduleId, definition.name)] = definition;
        }
      }
      for (final binding in bindings.values) {
        if (!definitions.containsKey(_key(binding.moduleId, binding.docType))) {
          throw LocalUiActionDispatcher.unavailable;
        }
      }
      final records = <String, List<LocalExtensionRecord>>{};
      if (!widget.previewOnly) {
        for (final binding in bindings.values) {
          final definition = definitions[_key(binding.moduleId, binding.docType)]!;
          if (!definition.operations.contains('read')) {
            records[_key(binding.moduleId, binding.docType)] = const [];
            continue;
          }
          final readable = await widget.applicationService.listReadableLocalFields(
            moduleId: binding.moduleId,
            docTypeName: binding.docType,
          );
          records[_key(binding.moduleId, binding.docType)] = await widget
              .applicationService
              .listRecords(
                moduleId: binding.moduleId,
                docTypeName: binding.docType,
                scope: widget.scope,
                limit: 50,
                readableFields: readable,
              );
        }
      }
      if (!mounted) return;
      setState(() {
        _definitions = Map.unmodifiable(definitions);
        _records = Map.unmodifiable(records);
        _ownerBundle = ownerBundle;
        _loading = false;
      });
    } on Object {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _available = false;
      });
    }
  }

  Iterable<PageLayoutNode> _nodes(PageLayoutNode root) sync* {
    yield root;
    for (final child in root.children) {
      yield* _nodes(child);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (!_available || _layout == null) {
      return Scaffold(
        appBar: AppBar(title: Text(widget.definition.pageTitle)),
        body: const Center(child: Text('The page is unavailable.')),
      );
    }
    return Scaffold(
      appBar: AppBar(
        title: Text(
          context.extensionMetadataText(
            widget.definition.pageTitleKey,
            widget.definition.pageTitle,
          ),
        ),
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) => SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: ConstrainedBox(
              constraints: BoxConstraints(minWidth: constraints.maxWidth),
              child: _renderNode(_layout!.root, constraints.maxWidth),
            ),
          ),
        ),
      ),
    );
  }

  Widget _renderNode(PageLayoutNode node, double availableWidth) {
    if (node.type == 'container') {
      final direction = node.direction == 'row' && availableWidth >= 640
          ? Axis.horizontal
          : Axis.vertical;
      final children = node.children
          .map((child) => _renderNode(child, availableWidth))
          .toList(growable: false);
      if (direction == Axis.horizontal) {
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [for (final child in children) Expanded(child: child)],
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      );
    }
    if (node.type == 'text') {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Text(node.value ?? ''),
      );
    }
    if (node.type == 'list') return _renderList(node);
    if (node.type == 'form') return _renderForm(node);
    if (node.type == 'action') return _renderAction(node);
    return const SizedBox.shrink();
  }

  Widget _renderList(PageLayoutNode node) {
    final binding = node.binding!;
    final key = _key(binding.moduleId, binding.docType);
    final definition = _definitions[key];
    if (widget.previewOnly) {
      return Card(
        child: SizedBox(
          height: 180,
          child: Center(child: Text('List preview · ${binding.docType}')),
        ),
      );
    }
    if (definition == null || !definition.operations.contains('read')) {
      return const ListTile(title: Text('List unavailable under current permissions.'));
    }
    final items = widget.previewOnly
        ? <LocalExtensionRecord>[
            LocalExtensionRecord(
              recordId: 'preview-sample',
              moduleId: binding.moduleId,
              docTypeName: binding.docType,
              scope: widget.scope,
              schemaVersion: definition.schemaVersion,
              revision: 0,
              values: Map<String, dynamic>.of(widget.previewValues ?? const {}),
              updatedAtUtc: DateTime.utc(2000),
            ),
          ]
        : _records[key] ?? const [];
    final columns = definition.listColumns.where((name) =>
        definition.fields.any((field) => field.name == name));
    return Card(
      child: SizedBox(
        height: 260,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ListTile(title: Text(definition.pageTitle)),
            Expanded(
              child: items.isEmpty
                  ? const Center(child: Text('No records.'))
                  : ListView(
                      children: [
                        for (final record in items)
                          ListTile(
                            title: Text(
                              columns
                                  .map((field) => record.values[field]?.toString() ?? '')
                                  .where((value) => value.isNotEmpty)
                                  .join(' · '),
                            ),
                            onTap: () => setState(() => _selectedRecord = record),
                            selected: _selectedRecord?.recordId == record.recordId,
                          ),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _renderForm(PageLayoutNode node) {
    final binding = node.binding!;
    final definition = _definitions[_key(binding.moduleId, binding.docType)];
    if (widget.previewOnly) {
      return Card(
        child: SizedBox(
          height: 180,
          child: Center(child: Text('Form preview · ${binding.docType}')),
        ),
      );
    }
    if (definition == null || !definition.operations.contains('create')) {
      return const ListTile(title: Text('Form unavailable under current permissions.'));
    }
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ListTile(title: Text('Create ${definition.label}')),
            FilledButton.icon(
              key: ValueKey('s056-form-open:${node.id}'),
              onPressed: () => _openForm(binding, definition),
              icon: const Icon(Icons.edit_note),
              label: const Text('Open form'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openForm(
    PageLayoutBinding binding,
    DocTypeDefinition definition,
  ) async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (context) => DynamicRecordFormPage(
          store: widget.store,
          applicationService: widget.applicationService,
          moduleId: binding.moduleId,
          definition: definition,
          scope: widget.scope,
        ),
      ),
    );
    if (changed == true && mounted) await _load();
  }

  Widget _renderAction(PageLayoutNode node) {
    final action = widget.definition.actions
        .where((item) => item.id == node.actionId)
        .firstOrNull;
    final label = action == null
        ? null
        : _ownerBundle?.englishCatalog[action.labelKey] ?? action.id;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: FilledButton.icon(
        key: ValueKey('s056-action:${node.id}'),
        onPressed: action == null || widget.previewOnly
            ? null
            : () => _invokeAction(action),
        icon: const Icon(Icons.bolt_outlined),
        label: Text(label ?? 'Unavailable action'),
      ),
    );
  }

  Future<void> _invokeAction(LocalUiActionDefinition action) async {
    final dispatcher = LocalUiActionDispatcher(widget.store, widget.scope);
    try {
      await dispatcher.run<void>(
        moduleId: widget.moduleId,
        sourceDocType: widget.definition.name,
        placement: action.placement,
        action: action,
        record: _selectedRecord,
        perform: (invocation) async {
          if (!mounted) throw LocalUiActionDispatcher.unavailable;
          switch (action.kind) {
            case 'openList':
              await Navigator.of(context).push<void>(
                MaterialPageRoute<void>(
                  builder: (context) => DynamicRecordGridPage(
                    store: widget.store,
                    applicationService: widget.applicationService,
                    moduleId: widget.moduleId,
                    definition: invocation.target,
                    scope: widget.scope,
                  ),
                ),
              );
              return;
            case 'createRecord':
              await Navigator.of(context).push<bool>(
                MaterialPageRoute<bool>(
                  builder: (context) => DynamicRecordFormPage(
                    store: widget.store,
                    applicationService: widget.applicationService,
                    moduleId: widget.moduleId,
                    definition: invocation.target,
                    scope: widget.scope,
                  ),
                ),
              );
              return;
            case 'openRecord':
              final record = invocation.record;
              if (record == null) throw LocalUiActionDispatcher.unavailable;
              await Navigator.of(context).push<void>(
                MaterialPageRoute<void>(
                  builder: (context) => DynamicRecordDetailsPage(
                    store: widget.store,
                    applicationService: widget.applicationService,
                    moduleId: widget.moduleId,
                    definition: invocation.target,
                    scope: widget.scope,
                    record: record,
                  ),
                ),
              );
              return;
            case 'editRecord':
              final record = invocation.record;
              if (record == null) throw LocalUiActionDispatcher.unavailable;
              await Navigator.of(context).push<bool>(
                MaterialPageRoute<bool>(
                  builder: (context) => DynamicRecordFormPage(
                    store: widget.store,
                    applicationService: widget.applicationService,
                    moduleId: widget.moduleId,
                    definition: invocation.target,
                    scope: widget.scope,
                    record: record,
                  ),
                ),
              );
              return;
            case 'deleteRecord':
              final record = invocation.record;
              if (record == null) throw LocalUiActionDispatcher.unavailable;
              final confirmed = await showDialog<bool>(
                context: context,
                builder: (context) => AlertDialog(
                  title: const Text('Delete record'),
                  content: const Text('Delete this local record?'),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(context, false),
                      child: const Text('Cancel'),
                    ),
                    FilledButton(
                      onPressed: () => Navigator.pop(context, true),
                      child: const Text('Delete'),
                    ),
                  ],
                ),
              );
              if (confirmed == true && mounted) {
                await widget.applicationService.deleteLocalRecord(
                  moduleId: widget.moduleId,
                  docTypeName: widget.definition.name,
                  recordId: record.recordId,
                  scope: widget.scope,
                  expectedRevision: record.revision,
                );
                await _load();
              }
              return;
          }
        },
      );
    } on Object {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('The page action is unavailable.')),
        );
      }
    }
  }
}
