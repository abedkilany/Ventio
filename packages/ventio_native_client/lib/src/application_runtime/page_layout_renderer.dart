import 'package:flutter/material.dart';
import 'package:ventio_core/ventio_core.dart';

import '../application_manager/local_extension_store.dart';
import '../platform/applications/local_application_service.dart';
import '../platform/applications/local_ui_action_dispatcher.dart';
import '../platform/localization/app_localization.dart';
import '../platform/navigation/unified_workspace_shell.dart';
import 'dynamic_record_details_page.dart';
import 'dynamic_record_form_page.dart';
import 'dynamic_record_grid_page.dart';
import 'page_layout_icon_registry.dart' show builderGeneratedPageIcon;
import 'runtime_presentation_support.dart';

@visibleForTesting
const pageLayoutRecordLimit = 50;

@visibleForTesting
const pageLayoutOverflowNotice = 'Showing the first 50 authorized records.';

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
    this.previewActionLabels,
    super.key,
  });

  final LocalExtensionStore store;
  final LocalApplicationService applicationService;
  final String moduleId;
  final DocTypeDefinition definition;
  final RecordScope scope;
  final bool previewOnly;
  final Map<String, dynamic>? previewValues;
  final Map<String, String>? previewActionLabels;

  @override
  State<PageLayoutRenderer> createState() => _PageLayoutRendererState();
}

class _PageLayoutRendererState extends State<PageLayoutRenderer> {
  Map<String, DocTypeDefinition> _definitions = const {};
  Map<String, List<LocalExtensionRecord>> _records = const {};
  Map<RuntimeReferenceKey, String> _referenceLabels = const {};
  int _loadGeneration = 0;
  late final LocalAuthenticatedSessionListener _sessionListener =
      _handleAuthenticatedSessionChanged;

  void _handleAuthenticatedSessionChanged(LocalWorkspaceSession? _) {
    if (mounted) _load();
  }

  Map<String, Set<String>> _readableFields = const {};
  Set<String> _overflowBindings = const {};
  ExtensionBundle? _ownerBundle;
  LocalExtensionRecord? _selectedRecord;
  bool _loading = true;
  bool _available = true;
  bool _openingRecords = false;
  ModalRoute<dynamic>? _previewLeaveGuardRoute;

  PageLayoutDefinition? get _layout => widget.definition.pageLayout;

  String _key(String moduleId, String docType) => '$moduleId::$docType';

  @override
  void initState() {
    super.initState();
    widget.store.addAuthenticatedLocalSessionListener(_sessionListener);
    _load();
  }

  @override
  void didUpdateWidget(covariant PageLayoutRenderer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.previewOnly != widget.previewOnly) {
      _updatePreviewLeaveGuard();
    }
    if (oldWidget.store != widget.store) {
      oldWidget.store.removeAuthenticatedLocalSessionListener(_sessionListener);
      widget.store.addAuthenticatedLocalSessionListener(_sessionListener);
    }
    if (oldWidget.store != widget.store ||
        oldWidget.applicationService != widget.applicationService ||
        oldWidget.moduleId != widget.moduleId ||
        oldWidget.definition.name != widget.definition.name ||
        oldWidget.definition.pageLayout != widget.definition.pageLayout ||
        oldWidget.scope != widget.scope ||
        oldWidget.previewOnly != widget.previewOnly) {
      _load();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _updatePreviewLeaveGuard();
  }

  void _updatePreviewLeaveGuard() {
    final route = widget.previewOnly ? ModalRoute.of(context) : null;
    if (identical(route, _previewLeaveGuardRoute)) return;
    if (_previewLeaveGuardRoute != null) {
      WorkspaceRouteLeaveGuard.unregister(_previewLeaveGuardRoute!);
    }
    _previewLeaveGuardRoute = route;
    if (route != null) {
      WorkspaceRouteLeaveGuard.register(route, _allowPreviewRouteLeave);
    }
  }

  Future<bool> _allowPreviewRouteLeave() async => mounted;

  @override
  void dispose() {
    if (_previewLeaveGuardRoute != null) {
      WorkspaceRouteLeaveGuard.unregister(_previewLeaveGuardRoute!);
    }
    widget.store.removeAuthenticatedLocalSessionListener(_sessionListener);
    super.dispose();
  }

  Future<void> _load() async {
    final generation = ++_loadGeneration;
    final session = widget.store.authenticatedLocalSession;
    bool isCurrent() =>
        mounted &&
        generation == _loadGeneration &&
        identical(session, widget.store.authenticatedLocalSession);
    setState(() {
      _referenceLabels = const {};
      _loading = true;
      _available = true;
      _definitions = const {};
      _records = const {};
      _readableFields = const {};
      _overflowBindings = const {};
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
        final rootKey = _key(widget.moduleId, widget.definition.name);
        final readableFields = <String, Set<String>>{
          rootKey: widget.definition.fields
              .where((field) => field.type != 'table')
              .map((field) => field.name)
              .toSet(),
        };
        final attemptedBindings = <String>{};
        for (final node in _nodes(layout.root)) {
          final binding = node.binding;
          if (binding == null) continue;
          final bindingKey = _key(binding.moduleId, binding.docType);
          if (bindingKey == _key(widget.moduleId, widget.definition.name) ||
              definitions.containsKey(bindingKey) ||
              !attemptedBindings.add(bindingKey)) {
            continue;
          }
          try {
            final extension = await widget.store.getExtension(binding.moduleId);
            if (!isCurrent()) return;
            DocTypeDefinition? definition;
            final activeInstalled =
                extension != null &&
                extension.isInstalled &&
                extension.state == ExtensionState.active;
            var canUseAuthoringMetadata = extension != null && !activeInstalled;
            if (activeInstalled) {
              ExtensionBundle bundle;
              try {
                bundle = await widget.store.readInstalledBundle(
                  binding.moduleId,
                );
              } on Object {
                // An installed bundle failure is an authorization/integrity
                // failure. Do not use local draft metadata to hide it.
                continue;
              }
              if (!isCurrent()) return;
              if (bundle.moduleId != binding.moduleId) continue;
              definition = bundle.docTypes
                  .where((item) => item.name == binding.docType)
                  .firstOrNull;
              // The verified package can omit a newer sibling draft type;
              // that metadata is still safe for synthetic-only preview.
              canUseAuthoringMetadata = definition == null;
            }
            // A preview can use authoring metadata for a local inactive/draft
            // binding. The service checks extension-read permission; no rows
            // or live values are read on this path.
            var usingAuthoringDefinition = false;
            if (definition == null &&
                canUseAuthoringMetadata &&
                binding.moduleId == widget.moduleId) {
              usingAuthoringDefinition = true;
              final metadata = await widget.applicationService.listDocTypes(
                binding.moduleId,
              );
              if (!isCurrent()) return;
              final raw = metadata
                  .where((item) => item['name'] == binding.docType)
                  .firstOrNull;
              if (raw != null) {
                try {
                  definition = DocTypeDefinition.fromJson(raw);
                } on Object {
                  definition = null;
                }
              }
            }
            if (definition == null ||
                definition.moduleId != binding.moduleId ||
                !definition.operations.contains('read')) {
              continue;
            }
            final key = _key(binding.moduleId, binding.docType);
            Set<String> permittedPreviewFields;
            if (activeInstalled && !usingAuthoringDefinition) {
              permittedPreviewFields = await widget.applicationService
                  .listReadableLocalFields(
                    moduleId: binding.moduleId,
                    docTypeName: binding.docType,
                  );
              if (!isCurrent()) return;
            } else {
              // Only schema-backed synthetic values are rendered. This is an
              // authoring preview, not permission to read any record data.
              permittedPreviewFields = definition.fields
                  .where((field) => field.type != 'table')
                  .map((field) => field.name)
                  .toSet();
            }
            definitions[key] = definition;
            readableFields[key] = permittedPreviewFields;
          } on Object {
            // Keep the preview available while omitting unavailable bindings.
          }
          if (!isCurrent()) return;
        }
        if (!isCurrent()) return;
        setState(() {
          _definitions = Map.unmodifiable(definitions);
          _readableFields = Map.unmodifiable(readableFields);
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
        if (bundle.moduleId != moduleId) {
          throw LocalUiActionDispatcher.unavailable;
        }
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
      final readableFields = <String, Set<String>>{};
      final overflowBindings = <String>{};
      if (!widget.previewOnly) {
        for (final binding in bindings.values) {
          final definition =
              definitions[_key(binding.moduleId, binding.docType)]!;
          if (!definition.operations.contains('read')) {
            records[_key(binding.moduleId, binding.docType)] = const [];
            readableFields[_key(binding.moduleId, binding.docType)] = const {};
            continue;
          }
          final readable = await widget.applicationService
              .listReadableLocalFields(
                moduleId: binding.moduleId,
                docTypeName: binding.docType,
              );
          final key = _key(binding.moduleId, binding.docType);
          readableFields[key] = readable;
          final page = await widget.applicationService.listRecords(
            moduleId: binding.moduleId,
            docTypeName: binding.docType,
            scope: widget.scope,
            limit: pageLayoutRecordLimit,
            readableFields: readable,
          );
          records[key] = page;
          if (page.length == pageLayoutRecordLimit) {
            final overflow = await widget.applicationService.listRecords(
              moduleId: binding.moduleId,
              docTypeName: binding.docType,
              scope: widget.scope,
              offset: pageLayoutRecordLimit,
              limit: 1,
              readableFields: readable,
            );
            if (overflow.isNotEmpty) overflowBindings.add(key);
          }
        }
      }
      final referenceLabels = <RuntimeReferenceKey, String>{};
      for (final binding in bindings.values) {
        if (!isCurrent()) return;
        final key = _key(binding.moduleId, binding.docType);
        final readable = readableFields[key] ?? const <String>{};
        referenceLabels.addAll(
          await loadRuntimeReferenceLabels(
            applications: widget.applicationService,
            moduleId: binding.moduleId,
            scope: widget.scope,
            fields: definitions[key]!.fields.where(
              (field) => readable.contains(field.name),
            ),
            records: records[key] ?? const [],
            isCurrent: isCurrent,
          ),
        );
      }
      if (!isCurrent()) return;
      setState(() {
        _referenceLabels = Map.unmodifiable(referenceLabels);
        _definitions = Map.unmodifiable(definitions);
        _records = Map.unmodifiable(records);
        _readableFields = Map.unmodifiable(readableFields);
        _overflowBindings = Set.unmodifiable(overflowBindings);
        _ownerBundle = ownerBundle;
        _loading = false;
      });
    } on Object {
      if (!isCurrent()) return;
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

  // The custom page is a presentation, not a replacement for the full
  // authorized record grid. Never expose this shortcut in draft previews.
  Future<void> _openRecords() async {
    if (widget.previewOnly || _openingRecords || _loading || !_available) return;
    final definition = _definitions[_key(widget.moduleId, widget.definition.name)];
    if (definition == null || !definition.operations.contains('read')) return;
    final session = widget.store.authenticatedLocalSession;
    if (session == null) return;
    final generation = _loadGeneration;
    final store = widget.store;
    final service = widget.applicationService;
    final moduleId = widget.moduleId;
    final scope = widget.scope;
    setState(() => _openingRecords = true);
    try {
      await service.listReadableLocalFields(
        moduleId: moduleId,
        docTypeName: definition.name,
      );
      if (!mounted ||
          generation != _loadGeneration ||
          !identical(store, widget.store) ||
          !identical(session, store.authenticatedLocalSession)) {
        return;
      }
      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (context) => DynamicRecordGridPage(
            store: store,
            applicationService: service,
            moduleId: moduleId,
            definition: definition,
            scope: scope,
          ),
        ),
      );
      if (mounted && generation == _loadGeneration &&
          identical(session, store.authenticatedLocalSession)) {
        await _load();
      }
    } on Object {
      if (mounted && generation == _loadGeneration &&
          identical(session, store.authenticatedLocalSession)) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.ventioText('native.ui.records_could_not_be_loaded'))),
        );
      }
    } finally {
      if (mounted) setState(() => _openingRecords = false);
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
        actions: [
          if (!widget.previewOnly &&
              (_definitions[_key(widget.moduleId, widget.definition.name)]
                  ?.operations.contains('read') ?? false))
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 12),
              child: FilledButton.tonalIcon(
                key: const ValueKey('custom-page-open-records'),
                onPressed: _openingRecords ? null : _openRecords,
                icon: const Icon(Icons.table_rows_outlined),
                label: const VentioText('native.ui.open_records'),
              ),
            ),
        ],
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
      return _renderChildren(node, availableWidth);
    }
    if (node.type == 'section') return _renderSection(node, availableWidth);
    if (node.type == 'text') {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Text(node.value ?? ''),
      );
    }
    if (node.type == 'list') return _renderList(node);
    if (node.type == 'table') return _renderTable(node);
    if (node.type == 'metric') return _renderMetric(node);
    if (node.type == 'form') return _renderForm(node);
    if (node.type == 'action') return _renderAction(node);
    return const SizedBox.shrink();
  }

  Widget _renderChildren(PageLayoutNode node, double availableWidth) {
    final direction = node.direction == 'row' && availableWidth >= 640
        ? Axis.horizontal
        : Axis.vertical;
    final childWidth = direction == Axis.horizontal
        ? availableWidth / node.children.length
        : availableWidth;
    final children = node.children
        .map((child) => _renderNode(child, childWidth))
        .toList(growable: false);
    if (direction == Axis.horizontal) {
      return Row(
        key: ValueKey('s058-layout-row:${node.id}'),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [for (final child in children) Expanded(child: child)],
      );
    }
    return Column(
      key: ValueKey('s058-layout-column:${node.id}'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    );
  }

  Widget _renderSection(PageLayoutNode node, double availableWidth) => Card(
    key: ValueKey('s058-section:${node.id}'),
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            node.title ?? '',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          if (node.children.isNotEmpty) ...[
            const SizedBox(height: 8),
            _renderChildren(node, availableWidth - 24),
          ],
        ],
      ),
    ),
  );

  Widget _renderList(PageLayoutNode node) {
    final binding = node.binding!;
    final key = _key(binding.moduleId, binding.docType);
    final definition = _definitions[key];
    if (widget.previewOnly) {
      final fields = definition == null
          ? const <FieldDefinition>[]
          : definition.listColumns
                .map(
                  (name) => definition.fields
                      .where(
                        (field) => field.name == name && field.type != 'table',
                      )
                      .firstOrNull,
                )
                .whereType<FieldDefinition>()
                .where(
                  (field) =>
                      !_readableFields.containsKey(key) ||
                      _readableFields[key]!.contains(field.name),
                )
                .toList(growable: false);
      return Card(
        key: ValueKey('s058-list-preview:${node.id}'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ListTile(
              title: Text(
                definition?.pageTitle ??
                    context.ventioText('native.ui.layout_component_list'),
              ),
              subtitle: Text(
                context.ventioText('native.ui.layout_sample_data_only'),
              ),
            ),
            if (fields.isEmpty)
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  context.ventioText('native.ui.layout_no_preview_columns'),
                ),
              )
            else
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: DataTable(
                  columns: [
                    for (final field in fields)
                      DataColumn(
                        label: Text(
                          context.extensionMetadataText(
                            field.labelKey,
                            field.label,
                          ),
                        ),
                      ),
                  ],
                  rows: [
                    for (var row = 1; row <= 2; row++)
                      DataRow(
                        cells: [
                          for (final field in fields)
                            DataCell(
                              Text(
                                _sampleCellText(
                                  field,
                                  row,
                                  moduleId: binding.moduleId,
                                ),
                              ),
                            ),
                        ],
                      ),
                  ],
                ),
              ),
          ],
        ),
      );
    }
    if (definition == null || !definition.operations.contains('read')) {
      return const ListTile(
        title: Text('List unavailable under current permissions.'),
      );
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
    final readable = _readableFields[key] ?? const <String>{};
    final columns = definition.listColumns.where(
      (name) =>
          readable.contains(name) &&
          definition.fields.any((field) => field.name == name),
    );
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
                                  .map(
                                    (name) => _cellText(
                                      binding.moduleId,
                                      definition.fields.firstWhere(
                                        (field) => field.name == name,
                                      ),
                                      record.values[name],
                                    ),
                                  )
                                  .where((value) => value.isNotEmpty)
                                  .join(' · '),
                            ),
                            onTap: () =>
                                setState(() => _selectedRecord = record),
                            selected:
                                _selectedRecord?.recordId == record.recordId,
                          ),
                      ],
                    ),
            ),
            if (_overflowBindings.contains(key))
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                child: Text(pageLayoutOverflowNotice),
              ),
          ],
        ),
      ),
    );
  }

  Widget _renderTable(PageLayoutNode node) {
    final binding = node.binding!;
    final key = _key(binding.moduleId, binding.docType);
    final definition = _definitions[key];
    if (widget.previewOnly) {
      final columns = node.columns
          .map(
            (name) => definition?.fields
                .where((field) => field.name == name && field.type != 'table')
                .firstOrNull,
          )
          .whereType<FieldDefinition>()
          .where(
            (field) =>
                !_readableFields.containsKey(key) ||
                _readableFields[key]!.contains(field.name),
          )
          .toList(growable: false);
      return Card(
        key: ValueKey('s058-table-preview:${node.id}'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ListTile(
              title: Text(
                definition?.pageTitle ??
                    context.ventioText('native.ui.layout_component_table'),
              ),
              subtitle: Text(
                context.ventioText('native.ui.layout_sample_data_only'),
              ),
            ),
            if (columns.isEmpty)
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  context.ventioText('native.ui.layout_no_preview_columns'),
                ),
              )
            else
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: DataTable(
                  columns: [
                    for (final field in columns)
                      DataColumn(
                        label: Text(
                          context.extensionMetadataText(
                            field.labelKey,
                            field.label,
                          ),
                        ),
                      ),
                  ],
                  rows: [
                    for (var row = 1; row <= 2; row++)
                      DataRow(
                        cells: [
                          for (final field in columns)
                            DataCell(
                              Text(
                                _sampleCellText(
                                  field,
                                  row,
                                  moduleId: binding.moduleId,
                                ),
                              ),
                            ),
                        ],
                      ),
                  ],
                ),
              ),
          ],
        ),
      );
    }
    if (definition == null || !definition.operations.contains('read')) {
      return const ListTile(
        title: Text('Table unavailable under current permissions.'),
      );
    }
    final readable = _readableFields[key] ?? const <String>{};
    final columns = node.columns
        .where(readable.contains)
        .map(
          (name) => definition.fields
              .where((field) => field.name == name && field.type != 'table')
              .firstOrNull,
        )
        .whereType<FieldDefinition>()
        .toList(growable: false);
    if (columns.isEmpty) {
      return const ListTile(
        title: Text('Table unavailable under current permissions.'),
      );
    }
    final records = _records[key] ?? const <LocalExtensionRecord>[];
    return Card(
      key: ValueKey('s058-table:${node.id}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ListTile(title: Text(definition.pageTitle)),
          if (records.isEmpty)
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text('No records.'),
            )
          else
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: DataTable(
                columns: [
                  for (final field in columns)
                    DataColumn(
                      label: Text(
                        context.extensionMetadataText(
                          field.labelKey,
                          field.label,
                        ),
                      ),
                    ),
                ],
                rows: [
                  for (final record in records)
                    DataRow(
                      selected: _selectedRecord?.recordId == record.recordId,
                      onSelectChanged: (_) =>
                          setState(() => _selectedRecord = record),
                      cells: [
                        for (final field in columns)
                          DataCell(
                            Text(
                              _cellText(
                                binding.moduleId,
                                field,
                                record.values[field.name],
                              ),
                            ),
                          ),
                      ],
                    ),
                ],
              ),
            ),
          if (_overflowBindings.contains(key))
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Text(pageLayoutOverflowNotice),
            ),
        ],
      ),
    );
  }

  String _sampleCellText(
    FieldDefinition field,
    int row, {
    required String moduleId,
  }) {
    return switch (field.type) {
      'integer' => '${row * 10}',
      'decimal' => (row * 10).toStringAsFixed(field.precision ?? 2),
      'boolean' => row == 1 ? 'Yes' : 'No',
      'date' => '2026-01-0$row',
      'datetime' => '2026-01-0$row 09:00',
      'enum' =>
        field.enumValues.isEmpty
            ? '—'
            : field.enumLabels[field.enumValues.first] ??
                  field.enumValues.first,
      'reference' => _sampleReferenceCellText(field, row, moduleId: moduleId),
      _ => 'Example $row',
    };
  }

  String _sampleReferenceCellText(
    FieldDefinition field,
    int row, {
    required String moduleId,
  }) {
    final targetModuleId = field.referenceModuleId ?? moduleId;
    final targetName = field.referenceTo;
    final target = targetName == null
        ? null
        : _definitions[_key(targetModuleId, targetName)];
    final configuredTitleField = target?.titleField;
    final titleField = configuredTitleField == null
        ? _automaticPreviewTitleField(target)
        : target?.fields
              .where((candidate) => candidate.name == configuredTitleField)
              .firstOrNull;
    final readableTitleField =
        titleField != null &&
            (_readableFields[_key(targetModuleId, targetName ?? '')]?.contains(
                  titleField.name,
                ) ==
                true)
        ? titleField
        : null;
    final titleLabel = readableTitleField == null
        ? null
        : context.extensionMetadataText(
            readableTitleField.labelKey,
            readableTitleField.label,
          );
    if (titleLabel == null || titleLabel.trim().isEmpty) {
      return context.ventioText(
        'native.ui.layout_preview_reference',
        params: {'value1': row},
      );
    }
    return context.ventioText(
      'native.ui.layout_preview_reference_title',
      params: {'value1': titleLabel, 'value2': row},
    );
  }

  FieldDefinition? _automaticPreviewTitleField(DocTypeDefinition? target) {
    if (target == null) return null;
    final textFields = target.fields
        .where((field) => field.type == 'text' || field.type == 'long_text')
        .toList(growable: false);
    const preferredNames = [
      'display_name',
      'name',
      'title',
      'label',
      'product_name',
      'customer_name',
      'category_name',
      'employee_name',
      'code',
      'barcode',
    ];
    for (final name in preferredNames) {
      final field = textFields.where((item) => item.name == name).firstOrNull;
      if (field != null) return field;
    }
    return textFields.firstOrNull;
  }

  Widget _renderMetric(PageLayoutNode node) {
    final binding = node.binding!;
    final key = _key(binding.moduleId, binding.docType);
    final definition = _definitions[key];
    if (widget.previewOnly) {
      final aggregation = node.metricAggregation!;
      final field = definition?.fields
          .where((candidate) => candidate.name == node.metricField)
          .firstOrNull;
      final fieldIsReadable =
          field != null &&
          (!_readableFields.containsKey(key) ||
              _readableFields[key]!.contains(field.name));
      final fieldLabel = field == null || !fieldIsReadable
          ? 'Metric'
          : context.extensionMetadataText(field.labelKey, field.label);
      final label = aggregation == 'count'
          ? 'Records'
          : '$fieldLabel · ${aggregation[0].toUpperCase()}${aggregation.substring(1)}';
      final sample = aggregation != 'count' && !fieldIsReadable
          ? context.ventioText('native.ui.report_value_unavailable')
          : switch (aggregation) {
              'count' => '2',
              'sum' => '30',
              'average' => '15',
              'minimum' => '10',
              'maximum' => '20',
              _ => '—',
            };
      return Card(
        key: ValueKey('s058-metric-preview:${node.id}'),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(height: 8),
              Text(sample, style: Theme.of(context).textTheme.headlineMedium),
              Text(
                context.ventioText(
                  'native.ui.layout_sample_value_preview_only',
                ),
              ),
            ],
          ),
        ),
      );
    }
    if (definition == null || !definition.operations.contains('read')) {
      return const ListTile(
        title: Text('Metric unavailable under current permissions.'),
      );
    }
    final aggregation = node.metricAggregation!;
    final field = node.metricField == null
        ? null
        : definition.fields
              .where((candidate) => candidate.name == node.metricField)
              .firstOrNull;
    final readable = _readableFields[key] ?? const <String>{};
    final allowedField = field != null && readable.contains(field.name);
    final label = aggregation == 'count'
        ? 'Records'
        : field == null || !allowedField
        ? 'Metric'
        : '${context.extensionMetadataText(field.labelKey, field.label)} · ${aggregation[0].toUpperCase()}${aggregation.substring(1)}';
    final value = _metricValue(
      key: key,
      records: _records[key] ?? const [],
      aggregation: aggregation,
      field: allowedField ? field : null,
    );
    return Card(
      key: ValueKey('s058-metric:${node.id}'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 8),
            Text(value, style: Theme.of(context).textTheme.headlineMedium),
          ],
        ),
      ),
    );
  }

  String _metricValue({
    required String key,
    required List<LocalExtensionRecord> records,
    required String aggregation,
    required FieldDefinition? field,
  }) {
    if (aggregation == 'count') {
      return '${records.length}${_overflowBindings.contains(key) ? '+' : ''}';
    }
    if (field == null ||
        (field.type != 'integer' && field.type != 'decimal') ||
        _overflowBindings.contains(key)) {
      return 'Unavailable';
    }
    final values = <num>[];
    for (final record in records) {
      final value = record.values[field.name];
      if (value == null) continue;
      if (value is! num || !value.isFinite) return 'Unavailable';
      values.add(value);
    }
    final scale = field.type == 'integer' ? 0 : field.precision ?? 9;
    if (scale > 9 || (values.isEmpty && aggregation != 'sum')) {
      return 'Unavailable';
    }
    try {
      final scaledValues = values
          .map((value) => ExactDecimal.toScaledInteger(value, scale))
          .toList(growable: false);
      final total = scaledValues.fold<BigInt>(
        BigInt.zero,
        (sum, value) => sum + value,
      );
      return switch (aggregation) {
        'sum' => ExactDecimal.fromScaledInteger(total, scale).toString(),
        'average' => ExactDecimal.fromScaledInteger(
          ExactRational.fromInteger(total)
              .divide(ExactRational.fromInteger(BigInt.from(values.length)))
              .divide(ExactRational.fromInteger(BigInt.from(10).pow(scale)))
              .quantize(2, halfAwayFromZero: true),
          2,
        ).toString(),
        'minimum' => ExactDecimal.fromScaledInteger(
          scaledValues.reduce((left, right) => left < right ? left : right),
          scale,
        ).toString(),
        'maximum' => ExactDecimal.fromScaledInteger(
          scaledValues.reduce((left, right) => left > right ? left : right),
          scale,
        ).toString(),
        _ => 'Unavailable',
      };
    } on Object {
      return 'Unavailable';
    }
  }

  String _cellText(String moduleId, FieldDefinition field, Object? value) {
    if (value == null) return '';
    if (value is List || value is Map) return 'Available';
    final text = runtimeReferenceDisplayValue(
      context,
      field,
      value,
      moduleId: moduleId,
      labels: _referenceLabels,
    );
    return text.length <= 200 ? text : '${text.substring(0, 200)}…';
  }

  Widget _renderForm(PageLayoutNode node) {
    final binding = node.binding!;
    final definition = _definitions[_key(binding.moduleId, binding.docType)];
    if (widget.previewOnly) {
      final fields =
          definition?.formFields
              .map(
                (name) => definition.fields
                    .where((field) => field.name == name)
                    .firstOrNull,
              )
              .whereType<FieldDefinition>()
              .where(
                (field) =>
                    !_readableFields.containsKey(
                      _key(binding.moduleId, binding.docType),
                    ) ||
                    _readableFields[_key(binding.moduleId, binding.docType)]!
                        .contains(field.name),
              )
              .toList(growable: false) ??
          const <FieldDefinition>[];
      return Card(
        key: ValueKey('s056-form-preview:${node.id}'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ListTile(
              title: Text(
                definition?.label ??
                    context.ventioText('native.ui.layout_component_form'),
              ),
              subtitle: Text(
                context.ventioText('native.ui.layout_sample_data_only'),
              ),
            ),
            for (final field in fields)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: InputDecorator(
                  decoration: InputDecoration(
                    labelText: context.extensionMetadataText(
                      field.labelKey,
                      field.label,
                    ),
                    enabled: false,
                    border: const OutlineInputBorder(),
                  ),
                  child: Text(
                    _sampleCellText(field, 1, moduleId: binding.moduleId),
                  ),
                ),
              ),
            if (fields.isEmpty)
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  context.ventioText('native.ui.layout_no_preview_columns'),
                ),
              ),
          ],
        ),
      );
    }
    if (definition == null || !definition.operations.contains('create')) {
      return const ListTile(
        title: Text('Form unavailable under current permissions.'),
      );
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
        : widget.previewActionLabels?[action.id] ??
              _ownerBundle?.englishCatalog[action.labelKey] ??
              action.id
                  .split('_')
                  .where((part) => part.isNotEmpty)
                  .map((part) => part[0].toUpperCase() + part.substring(1))
                  .join(' ');
    final alignment = switch (node.alignment) {
      'center' => AlignmentDirectional.center,
      'end' => AlignmentDirectional.centerEnd,
      _ => AlignmentDirectional.centerStart,
    };
    final icon = node.iconId == null
        ? switch (action?.kind) {
            'createRecord' => Icons.add,
            'editRecord' => Icons.edit_outlined,
            'openRecord' => Icons.open_in_new,
            'openList' => Icons.list_alt,
            'deleteRecord' => Icons.delete_outline,
            _ => Icons.play_arrow_outlined,
          }
        : builderGeneratedPageIcon(node.iconId);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Align(
        alignment: alignment,
        child: LayoutBuilder(
          builder: (context, constraints) => SizedBox(
            width: node.width == 'full' && constraints.hasBoundedWidth
                ? constraints.maxWidth
                : null,
            child: FilledButton.icon(
              key: ValueKey('s056-action:${node.id}'),
              onPressed: action == null || widget.previewOnly
                  ? null
                  : () => _invokeAction(action),
              icon: Icon(icon),
              label: Text(
                label ??
                    context.ventioText('native.ui.layout_action_unavailable'),
              ),
            ),
          ),
        ),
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
              final changed = await Navigator.of(context).push<bool>(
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
              if (changed == true && mounted) await _load();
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
              final changed = await Navigator.of(context).push<bool>(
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
              if (changed == true && mounted) await _load();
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
