import 'package:flutter/material.dart';
import 'package:ventio_core/ventio_core.dart';

import '../application_manager/local_extension_store.dart';
import '../platform/applications/local_application_service.dart';
import 'runtime_presentation_support.dart';

const _kanbanMaximumRecords = 1000;

/// A local Kanban view whose columns come only from readable enum metadata.
/// Record reads and writes always pass through the authorized local service.
class DynamicRecordKanbanPage extends StatefulWidget {
  const DynamicRecordKanbanPage({
    required this.store,
    this.applicationService,
    required this.moduleId,
    required this.definition,
    required this.scope,
    super.key,
  });

  final LocalExtensionStore store;
  final LocalApplicationService? applicationService;
  final String moduleId;
  final DocTypeDefinition definition;
  final RecordScope scope;

  @override
  State<DynamicRecordKanbanPage> createState() =>
      _DynamicRecordKanbanPageState();
}

class _DynamicRecordKanbanPageState extends State<DynamicRecordKanbanPage> {
  LocalApplicationService get _applications =>
      widget.applicationService ?? LocalApplicationService(widget.store);

  List<LocalExtensionRecord> _records = const [];
  Set<String> _readableFields = const {};
  Map<RuntimeReferenceKey, String> _referenceLabels = const {};
  List<FieldDefinition> _statusFields = const [];
  String? _statusFieldName;
  final Map<String, String> _pendingValues = {};
  bool _loading = true;
  bool _saving = false;
  bool _canUpdate = false;
  String? _error;
  int _generation = 0;
  late final LocalAuthenticatedSessionListener _sessionListener =
      _onAuthenticatedSessionChanged;

  void _onAuthenticatedSessionChanged(LocalWorkspaceSession? _) {
    if (mounted) _load();
  }

  FieldDefinition? get _statusField {
    for (final field in _statusFields) {
      if (field.name == _statusFieldName) return field;
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    widget.store.addAuthenticatedLocalSessionListener(_sessionListener);
    _load();
  }

  @override
  void didUpdateWidget(covariant DynamicRecordKanbanPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.store != widget.store) {
      oldWidget.store.removeAuthenticatedLocalSessionListener(_sessionListener);
      widget.store.addAuthenticatedLocalSessionListener(_sessionListener);
    }
    if (oldWidget.store != widget.store ||
        oldWidget.moduleId != widget.moduleId ||
        !identical(oldWidget.applicationService, widget.applicationService) ||
        !identical(oldWidget.definition, widget.definition) ||
        oldWidget.scope != widget.scope) {
      _load();
    }
  }

  @override
  void dispose() {
    widget.store.removeAuthenticatedLocalSessionListener(_sessionListener);
    super.dispose();
  }

  Future<void> _load() async {
    final generation = ++_generation;
    setState(() {
      _loading = true;
      _error = null;
      _records = const [];
      _readableFields = const {};
      _referenceLabels = const {};
      _statusFields = const [];
      _canUpdate = false;
      _pendingValues.clear();
    });
    try {
      await widget.store.requireLocalPermission('platform.records.read');
      if (!widget.definition.operations.contains('read')) {
        throw StateError('Record read is unavailable.');
      }
      final readable = await _applications.listReadableLocalFields(
        moduleId: widget.moduleId,
        docTypeName: widget.definition.name,
      );
      final statusFields = widget.definition.fields
          .where(
            (field) =>
                readable.contains(field.name) &&
                field.type == 'enum' &&
                field.enumValues.isNotEmpty,
          )
          .toList(growable: false);
      if (statusFields.isEmpty) {
        throw StateError('No readable enum fields are available.');
      }
      var canUpdate = false;
      if (widget.definition.operations.contains('update')) {
        try {
          await widget.store.requireLocalPermission('platform.records.update');
          canUpdate = true;
        } on Object {
          // Keep the board readable, but do not offer a move affordance.
        }
      }
      final result = await _applications.queryRecords(
        moduleId: widget.moduleId,
        docTypeName: widget.definition.name,
        scope: widget.scope,
        offset: 0,
        limit: _kanbanMaximumRecords,
        readableFields: readable,
      );
      final referenceLabels = await loadRuntimeReferenceLabels(
        applications: _applications,
        moduleId: widget.moduleId,
        scope: widget.scope,
        fields: widget.definition.fields.where(
          (field) => readable.contains(field.name),
        ),
        records: result.records,
        isCurrent: () => mounted && generation == _generation,
      );
      if (!mounted || generation != _generation) return;
      final selected =
          statusFields.any((field) => field.name == _statusFieldName)
          ? _statusFieldName!
          : statusFields.first.name;
      setState(() {
        _records = result.records;
        _readableFields = readable;
        _referenceLabels = referenceLabels;
        _statusFields = statusFields;
        _statusFieldName = selected;
        _canUpdate = canUpdate;
        _loading = false;
      });
    } on Object {
      if (!mounted || generation != _generation) return;
      setState(() {
        _records = const [];
        _readableFields = const {};
        _referenceLabels = const {};
        _statusFields = const [];
        _statusFieldName = null;
        _canUpdate = false;
        _loading = false;
        _error = 'Kanban records are unavailable for the current session.';
      });
    }
  }

  String? _valueFor(LocalExtensionRecord record) {
    final field = _statusField;
    if (field == null || !_readableFields.contains(field.name)) return null;
    final value = _pendingValues[record.recordId] ?? record.values[field.name];
    if (value is! String || !field.enumValues.contains(value)) return null;
    return value;
  }

  String _label(FieldDefinition field, String value) =>
      field.enumLabels[value] ?? value;

  Future<void> _move(LocalExtensionRecord record, String value) async {
    final field = _statusField;
    final previous = _valueFor(record);
    if (_saving ||
        field == null ||
        previous == null ||
        value == previous ||
        !_readableFields.contains(field.name) ||
        !field.enumValues.contains(value) ||
        !widget.definition.operations.contains('update') ||
        field.readOnly ||
        field.calculation != null) {
      return;
    }

    setState(() {
      _saving = true;
      _pendingValues[record.recordId] = value;
      _error = null;
    });
    try {
      await _applications.updateRecord(
        moduleId: widget.moduleId,
        docTypeName: widget.definition.name,
        recordId: record.recordId,
        scope: widget.scope,
        expectedRevision: record.revision,
        values: {field.name: value},
      );
      if (!mounted) return;
      await _load();
    } on Object {
      if (!mounted) return;
      setState(() {
        _pendingValues.remove(record.recordId);
      });
      await _load();
      if (mounted) {
        setState(
          () =>
              _error = 'The card could not be moved. The board was refreshed.',
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final field = _statusField;
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null && field == null) {
      return Center(child: Text(_error!, key: const Key('kanban-unavailable')));
    }
    if (field == null) return const SizedBox.shrink();
    final canMove = _canUpdate && !field.readOnly && field.calculation == null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_statusFields.length > 1)
          Padding(
            padding: const EdgeInsets.all(12),
            child: DropdownButtonFormField<String>(
              key: const Key('kanban-status-field'),
              initialValue: field.name,
              decoration: const InputDecoration(labelText: 'Group by'),
              items: [
                for (final candidate in _statusFields)
                  DropdownMenuItem(
                    value: candidate.name,
                    child: Text(candidate.label),
                  ),
              ],
              onChanged: _saving
                  ? null
                  : (value) => setState(() => _statusFieldName = value),
            ),
          ),
        if (_error != null)
          Semantics(
            liveRegion: true,
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Text(_error!, key: const Key('kanban-move-error')),
            ),
          ),
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) => SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final value in field.enumValues)
                    SizedBox(
                      width: 280,
                      height: constraints.maxHeight,
                      child: DragTarget<LocalExtensionRecord>(
                        key: ValueKey('kanban-column-$value'),
                        onWillAcceptWithDetails: (details) =>
                            canMove &&
                            !_saving &&
                            _valueFor(details.data) != null &&
                            _valueFor(details.data) != value,
                        onAcceptWithDetails: (details) =>
                            _move(details.data, value),
                        builder: (context, candidates, rejected) => Card(
                          color: candidates.isEmpty
                              ? null
                              : Theme.of(context).colorScheme.primaryContainer,
                          child: Column(
                            children: [
                              Padding(
                                padding: const EdgeInsets.all(12),
                                child: Text(
                                  _label(field, value),
                                  key: ValueKey('kanban-heading-$value'),
                                  style: Theme.of(
                                    context,
                                  ).textTheme.titleMedium,
                                ),
                              ),
                              Expanded(
                                child: ListView(
                                  children: [
                                    for (final record in _records)
                                      if (_valueFor(record) == value)
                                        _card(record, field, canMove),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _card(
    LocalExtensionRecord record,
    FieldDefinition statusField,
    bool canMove,
  ) {
    final titleField = widget.definition.fields.firstWhere(
      (field) =>
          _readableFields.contains(field.name) &&
          field.name != statusField.name &&
          field.childDocType == null,
      orElse: () => statusField,
    );
    final title = runtimeReferenceDisplayValue(
      context,
      titleField,
      record.values[titleField.name],
      moduleId: widget.moduleId,
      labels: _referenceLabels,
    );
    final card = Card(
      key: ValueKey('kanban-card-${record.recordId}'),
      child: ListTile(
        title: Text(
          title,
          key: ValueKey('kanban-card-title-${record.recordId}'),
        ),
      ),
    );
    return canMove && !_saving
        ? LongPressDraggable<LocalExtensionRecord>(
            data: record,
            feedback: SizedBox(
              width: 260,
              child: Material(elevation: 6, child: card),
            ),
            childWhenDragging: Opacity(opacity: 0.35, child: card),
            child: card,
          )
        : card;
  }
}
