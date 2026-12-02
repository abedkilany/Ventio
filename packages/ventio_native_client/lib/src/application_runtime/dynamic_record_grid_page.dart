import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:ventio_core/ventio_core.dart';

import '../application_manager/local_extension_store.dart';
import '../platform/applications/local_application_service.dart';
import '../platform/applications/local_grid_preferences_service.dart';
import 'dynamic_record_details_page.dart';
import 'dynamic_record_form_page.dart';

const _gridPageSize = 50;
const _gridMaximumRecords = 1000;

/// Internal standalone-local spreadsheet-like record surface. Authorization is
/// re-evaluated through LocalApplicationService at every read/write boundary.
class DynamicRecordGridPage extends StatefulWidget {
  const DynamicRecordGridPage({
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
  State<DynamicRecordGridPage> createState() => _DynamicRecordGridPageState();
}

class _DynamicRecordGridPageState extends State<DynamicRecordGridPage> {
  LocalApplicationService get _applications =>
      widget.applicationService ?? LocalApplicationService(widget.store);
  late final LocalGridPreferencesService _preferences =
      LocalGridPreferencesService(widget.store);
  final _searchController = TextEditingController();
  final _filterController = TextEditingController();
  final Map<String, FocusNode> _focusNodes = {};
  List<LocalExtensionRecord> _records = const [];
  List<LocalGridColumnPreference> _columns = const [];
  Set<String> _readableFields = const {};
  Set<String> _writableFields = const {};
  String? _sortField;
  String? _filterField;
  bool _ascending = true;
  bool _loading = true;
  bool _saving = false;
  bool _hasNextPage = false;
  bool _limitReached = false;
  String? _error;
  int _pageIndex = 0;
  int _generation = 0;
  String? _selectedRecordId;
  String? _selectedField;
  String? _editingRecordId;
  String? _editingField;
  String? _editError;
  TextEditingController? _editController;

  List<LocalGridColumnPreference> get _visibleColumns => [
    for (final column in _columns)
      if (_readableFields.contains(column.fieldName) &&
          widget.definition.fields.any(
            (field) => field.name == column.fieldName,
          ))
        column,
  ];

  List<(String, String)> get _editableCells => [
    for (final record in _records)
      for (final column in _visibleColumns)
        if (_writableFields.contains(column.fieldName) &&
            _field(column.fieldName).calculation == null &&
            !_field(column.fieldName).readOnly)
          (record.recordId, column.fieldName),
  ];

  @override
  void initState() {
    super.initState();
    _loadPage(reset: true);
  }

  @override
  void didUpdateWidget(covariant DynamicRecordGridPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.store != widget.store ||
        oldWidget.moduleId != widget.moduleId ||
        oldWidget.definition.name != widget.definition.name ||
        oldWidget.scope != widget.scope) {
      _pageIndex = 0;
      _clearEditor();
      _loadPage(reset: true);
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    _filterController.dispose();
    _clearEditor();
    for (final node in _focusNodes.values) {
      node.dispose();
    }
    super.dispose();
  }

  FieldDefinition _field(String name) => widget.definition.fields.firstWhere(
    (field) => field.name == name,
  );

  Future<void> _loadPage({bool reset = false}) async {
    if (!widget.definition.operations.contains('read')) {
      _records = const [];
      _columns = const [];
      _readableFields = const {};
      _writableFields = const {};
      _loading = false;
      return;
    }
    if (reset) _pageIndex = 0;
    if (_pageIndex >= _gridMaximumRecords ~/ _gridPageSize) {
      _pageIndex = (_gridMaximumRecords ~/ _gridPageSize) - 1;
    }
    _clearFocusNodes();
    final generation = ++_generation;
    setState(() {
      _loading = true;
      _error = null;
      _hasNextPage = false;
      _limitReached = false;
    });
    try {
      final readable = await _applications.listReadableLocalFields(
        moduleId: widget.moduleId,
        docTypeName: widget.definition.name,
      );
      final writable = await widget.store.writableLocalGridFieldNames(
        moduleId: widget.moduleId,
        docTypeName: widget.definition.name,
      );
      final preferences = await _preferences.read(
        moduleId: widget.moduleId,
        docTypeName: widget.definition.name,
      );
      final sort = _sortField != null && readable.contains(_sortField)
          ? _sortField
          : null;
      if (sort == null) _sortField = null;
      final filter = _filterField != null && readable.contains(_filterField)
          ? _filterField
          : null;
      if (filter == null) _filterField = null;
      final loaded = await _applications.listRecords(
        moduleId: widget.moduleId,
        docTypeName: widget.definition.name,
        scope: widget.scope,
        search: _searchController.text,
        filterField: filter,
        filterContains: _filterController.text,
        sortField: sort,
        ascending: _ascending,
        offset: _pageIndex * _gridPageSize,
        limit: _gridPageSize + 1,
      );
      if (!mounted || generation != _generation) return;
      final hasMore = loaded.length > _gridPageSize;
      final visible = loaded.take(_gridPageSize).toList(growable: false);
      final canLookAhead = (_pageIndex + 1) * _gridPageSize <
          _gridMaximumRecords;
      setState(() {
        _readableFields = readable;
        _writableFields = writable.intersection(readable);
        _columns = preferences.columns;
        _records = visible;
        _hasNextPage = hasMore && canLookAhead;
        _limitReached = hasMore && !canLookAhead;
        _loading = false;
        _error = null;
        if (_editingField != null &&
            (!_readableFields.contains(_editingField) ||
                !_writableFields.contains(_editingField) ||
                !_records.any((row) => row.recordId == _editingRecordId))) {
          _clearEditor();
        }
      });
      _pruneFocusNodes();
      _reconcileSelection();
    } on Object {
      if (!mounted || generation != _generation) return;
      setState(() {
        _records = const [];
        _columns = const [];
        _readableFields = const {};
        _writableFields = const {};
        _filterField = null;
        _sortField = null;
        _selectedField = null;
        _selectedRecordId = null;
        _loading = false;
        _error = 'Records are unavailable for the current session.';
      });
      _clearEditor();
    }
  }

  void _reconcileSelection() {
    final cells = _editableCells;
    if (cells.isEmpty) {
      _selectedRecordId = null;
      _selectedField = null;
      _clearEditor();
      return;
    }
    if (cells.any(
      (cell) =>
          cell.$1 == _selectedRecordId && cell.$2 == _selectedField,
    )) {
      _focusSelected();
      return;
    }
    _selectedRecordId = cells.first.$1;
    _selectedField = cells.first.$2;
    _focusSelected();
  }

  void _pruneFocusNodes() {
    final allowed = <String>{
      for (final record in _records)
        for (final column in _visibleColumns)
          _cellKey(record.recordId, column.fieldName),
    };
    final stale = _focusNodes.keys
        .where((key) => !allowed.contains(key))
        .toList(growable: false);
    for (final key in stale) {
      _focusNodes.remove(key)?.dispose();
    }
  }

  void _clearFocusNodes() {
    for (final node in _focusNodes.values) {
      node.dispose();
    }
    _focusNodes.clear();
  }

  String _cellKey(String recordId, String fieldName) =>
      '$recordId:$fieldName';

  FocusNode _focusNode(String recordId, String fieldName) =>
      _focusNodes.putIfAbsent(
        _cellKey(recordId, fieldName),
        () => FocusNode(debugLabel: 'local-record-grid-cell'),
      );

  void _focusSelected() {
    final recordId = _selectedRecordId;
    final fieldName = _selectedField;
    if (recordId == null || fieldName == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _editingField != null) return;
      _focusNode(recordId, fieldName).requestFocus();
    });
  }

  void _select(String recordId, String fieldName) {
    setState(() {
      _selectedRecordId = recordId;
      _selectedField = fieldName;
    });
    _focusNode(recordId, fieldName).requestFocus();
  }

  void _moveSelection({required bool backwards}) {
    final cells = _editableCells;
    if (cells.isEmpty) return;
    final index = cells.indexWhere(
      (cell) =>
          cell.$1 == _selectedRecordId && cell.$2 == _selectedField,
    );
    final next = backwards
        ? (index <= 0 ? cells.length - 1 : index - 1)
        : (index < 0 || index + 1 == cells.length ? 0 : index + 1);
    _select(cells[next].$1, cells[next].$2);
  }

  KeyEventResult _handleCellKey(
    String recordId,
    String fieldName,
    KeyEvent event,
  ) {
    if (event is! KeyDownEvent || _editingField != null || _loading) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    final backwards = HardwareKeyboard.instance.isShiftPressed;
    if (key == LogicalKeyboardKey.tab) {
      _moveSelection(backwards: backwards);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.enter || key == LogicalKeyboardKey.f2) {
      if (_writableFields.contains(fieldName)) {
        _beginEdit(recordId, fieldName);
        return KeyEventResult.handled;
      }
    }
    if (key == LogicalKeyboardKey.arrowDown ||
        key == LogicalKeyboardKey.arrowUp) {
      final cells = _editableCells;
      final rowIndex = _records.indexWhere((row) => row.recordId == recordId);
      final targetRow = rowIndex + (key == LogicalKeyboardKey.arrowDown ? 1 : -1);
      if (targetRow >= 0 && targetRow < _records.length) {
        final match = cells.where(
          (cell) =>
              cell.$1 == _records[targetRow].recordId &&
              cell.$2 == fieldName,
        );
        if (match.isNotEmpty) _select(match.first.$1, match.first.$2);
      }
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowLeft ||
        key == LogicalKeyboardKey.arrowRight) {
      final cells = _editableCells;
      final index = cells.indexWhere(
        (cell) => cell.$1 == recordId && cell.$2 == fieldName,
      );
      if (index >= 0 && cells.isNotEmpty) {
        final next = index +
            (key == LogicalKeyboardKey.arrowRight ? 1 : -1);
        if (next >= 0 && next < cells.length) {
          _select(cells[next].$1, cells[next].$2);
        }
      }
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _beginEdit(String recordId, String fieldName) {
    final record = _records.where((row) => row.recordId == recordId).firstOrNull;
    if (record == null || !_writableFields.contains(fieldName)) return;
    final value = record.values[fieldName];
    setState(() {
      _selectedRecordId = recordId;
      _selectedField = fieldName;
      _editingRecordId = recordId;
      _editingField = fieldName;
      _editError = null;
      _editController = TextEditingController(text: value?.toString() ?? '');
    });
  }

  void _clearEditor() {
    _editController?.dispose();
    _editController = null;
    _editingRecordId = null;
    _editingField = null;
    _editError = null;
  }

  void _cancelEdit() {
    setState(_clearEditor);
    _focusSelected();
  }

  Object? _parseValue(FieldDefinition field, String raw) {
    final value = raw.trim();
    if (value.isEmpty) return null;
    return switch (field.type) {
      'integer' => int.tryParse(value),
      'decimal' => num.tryParse(value),
      'boolean' => value == 'true'
          ? true
          : value == 'false'
          ? false
          : null,
      _ => raw,
    };
  }

  Future<void> _commitEdit() async {
    final recordId = _editingRecordId;
    final fieldName = _editingField;
    final controller = _editController;
    if (recordId == null || fieldName == null || controller == null || _saving) {
      return;
    }
    final record = _records.where((row) => row.recordId == recordId).firstOrNull;
    if (record == null || !_readableFields.contains(fieldName)) {
      _cancelEdit();
      return;
    }
    final field = _field(fieldName);
    final value = _parseValue(field, controller.text);
    if ((controller.text.trim().isNotEmpty && value == null) ||
        field.validate(value) != null) {
      setState(() => _editError = 'Enter a valid value.');
      return;
    }
    setState(() {
      _saving = true;
      _editError = null;
    });
    try {
      await _applications.updateRecord(
        moduleId: widget.moduleId,
        docTypeName: widget.definition.name,
        recordId: recordId,
        scope: widget.scope,
        expectedRevision: record.revision,
        values: {fieldName: value},
      );
      if (!mounted) return;
      _clearEditor();
      setState(() => _saving = false);
      await _loadPage();
      _focusSelected();
    } on Object {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _editError = 'The value could not be saved.';
      });
    }
  }

  Future<void> _changePage(int delta) async {
    if (_loading) return;
    final next = _pageIndex + delta;
    if (next < 0 || next >= _gridMaximumRecords ~/ _gridPageSize) return;
    if (delta > 0 && !_hasNextPage) return;
    _clearEditor();
    setState(() => _pageIndex = next);
    await _loadPage();
    _reconcileSelection();
  }

  Future<void> _saveColumnOrder(List<LocalGridColumnPreference> columns) async {
    try {
      final saved = await _preferences.save(
        moduleId: widget.moduleId,
        docTypeName: widget.definition.name,
        orderedFieldNames: [for (final column in columns) column.fieldName],
        widthsByFieldName: {
          for (final column in columns)
            column.fieldName: column.widthLogicalPixels,
        },
      );
      if (mounted) setState(() => _columns = saved.columns);
    } on Object {
      if (mounted) {
        setState(() => _error = 'Grid preferences could not be saved.');
      }
    }
  }

  Future<void> _adjustColumn(String name, String action) async {
    final current = _visibleColumns.toList();
    final index = current.indexWhere((column) => column.fieldName == name);
    if (index < 0) return;
    if (action == 'left' && index > 0) {
      final item = current.removeAt(index);
      current.insert(index - 1, item);
    } else if (action == 'right' && index + 1 < current.length) {
      final item = current.removeAt(index);
      current.insert(index + 1, item);
    } else if (action == 'wider' || action == 'narrower') {
      final old = current[index];
      current[index] = LocalGridColumnPreference(
        fieldName: name,
        widthLogicalPixels: (old.widthLogicalPixels +
                (action == 'wider' ? 20 : -20))
            .clamp(80, 600)
            .toInt(),
      );
    }
    await _saveColumnOrder(current);
  }

  Future<void> _openRecord(LocalExtensionRecord record) async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (context) => DynamicRecordDetailsPage(
          store: widget.store,
          applicationService: _applications,
          moduleId: widget.moduleId,
          definition: widget.definition,
          scope: widget.scope,
          record: record,
        ),
      ),
    );
    if (changed == true) {
      await _loadPage();
      while (_records.isEmpty && _pageIndex > 0) {
        _pageIndex--;
        await _loadPage();
      }
    }
  }

  Future<void> _createRecord() async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (context) => DynamicRecordFormPage(
          store: widget.store,
          applicationService: _applications,
          moduleId: widget.moduleId,
          definition: widget.definition,
          scope: widget.scope,
        ),
      ),
    );
    if (changed == true) await _loadPage(reset: true);
  }

  Widget _cell(LocalExtensionRecord record, LocalGridColumnPreference column) {
    final fieldName = column.fieldName;
    final field = _field(fieldName);
    final isEditing = _editingRecordId == record.recordId &&
        _editingField == fieldName;
    final selected = _selectedRecordId == record.recordId &&
        _selectedField == fieldName;
    final writable = _writableFields.contains(fieldName);
    final key = ValueKey<String>(
      's050-grid-cell:${record.recordId}:$fieldName',
    );
    return SizedBox(
      width: column.widthLogicalPixels.toDouble(),
      child: Focus(
        key: key,
        focusNode: _focusNode(record.recordId, fieldName),
        canRequestFocus: writable,
        onKeyEvent: (node, event) =>
            _handleCellKey(record.recordId, fieldName, event),
        child: InkWell(
          onTap: () => _select(record.recordId, fieldName),
          child: Container(
            constraints: const BoxConstraints(minHeight: 48),
            alignment: Alignment.centerLeft,
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            decoration: BoxDecoration(
              border: Border.all(
                color: selected
                    ? Theme.of(context).colorScheme.primary
                    : Theme.of(context).dividerColor,
              ),
            ),
            child: isEditing
                ? Focus(
                    onKeyEvent: (node, event) {
                      if (event is KeyDownEvent &&
                          event.logicalKey == LogicalKeyboardKey.escape) {
                        _cancelEdit();
                        return KeyEventResult.handled;
                      }
                      if (event is KeyDownEvent &&
                          event.logicalKey == LogicalKeyboardKey.enter) {
                        _commitEdit();
                        return KeyEventResult.handled;
                      }
                      return KeyEventResult.ignored;
                    },
                    child: TextField(
                      key: ValueKey<String>(
                        's050-grid-editor:${record.recordId}:$fieldName',
                      ),
                      controller: _editController,
                      autofocus: true,
                      enabled: !_saving,
                      keyboardType: field.type == 'integer' ||
                              field.type == 'decimal'
                          ? const TextInputType.numberWithOptions(decimal: true)
                          : TextInputType.text,
                      textInputAction: TextInputAction.done,
                      onSubmitted: (_) => _commitEdit(),
                      decoration: InputDecoration(
                        isDense: true,
                        errorText: _editError,
                        border: InputBorder.none,
                      ),
                    ),
                  )
                : Text(
                    _displayValue(record.values[fieldName]),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
          ),
        ),
      ),
    );
  }

  String _displayValue(Object? value) => switch (value) {
    null => '—',
    bool value => value ? 'true' : 'false',
    List() || Map() => '—',
    _ => value.toString(),
  };

  @override
  Widget build(BuildContext context) {
    final columns = _visibleColumns;
    final canCreate = widget.definition.operations.contains('create');
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.definition.pageTitle),
        actions: [
          IconButton(
            tooltip: 'Refresh records',
            onPressed: _loading ? null : _loadPage,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      floatingActionButton: canCreate
          ? FloatingActionButton.extended(
              onPressed: _loading ? null : _createRecord,
              icon: const Icon(Icons.add),
              label: const Text('New record'),
            )
          : null,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _searchController,
                decoration: const InputDecoration(
                  labelText: 'Search records',
                  prefixIcon: Icon(Icons.search),
                ),
                onChanged: (_) {
                  if (_pageIndex != 0) setState(() => _pageIndex = 0);
                },
                onSubmitted: (_) => _loadPage(reset: true),
              ),
              if (!_loading && _readableFields.isNotEmpty)
                Row(
                  children: [
                    DropdownButton<String>(
                      value: _filterField,
                      hint: const Text('Filter field'),
                      items: [
                        for (final name in _readableFields)
                          DropdownMenuItem(value: name, child: Text(name)),
                      ],
                      onChanged: (value) {
                        setState(() {
                          _filterField = value;
                          _pageIndex = 0;
                        });
                        _loadPage(reset: true);
                      },
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextField(
                        controller: _filterController,
                        decoration: const InputDecoration(
                          labelText: 'Filter contains',
                        ),
                        onChanged: (_) {
                          if (_pageIndex != 0) setState(() => _pageIndex = 0);
                        },
                        onSubmitted: (_) => _loadPage(reset: true),
                      ),
                    ),
                  ],
                ),
              const SizedBox(height: 12),
              if (_error != null)
                Text(_error!, key: const ValueKey('s050-grid-error')),
              Expanded(
                child: _loading
                    ? const Center(child: CircularProgressIndicator())
                    : _error != null
                    ? const SizedBox.shrink()
                    : _records.isEmpty
                    ? const Center(child: Text('No records are available.'))
                    : Scrollbar(
                        thumbVisibility: true,
                        child: SingleChildScrollView(
                          child: SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(minWidth: 640),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        const SizedBox(width: 72),
                                        for (final column in columns)
                                          SizedBox(
                                            width: column.widthLogicalPixels.toDouble(),
                                            child: Row(
                                              children: [
                                                Expanded(
                                                  child: InkWell(
                                                    onTap: () {
                                                      setState(() {
                                                        if (_sortField == column.fieldName) {
                                                          _ascending = !_ascending;
                                                        } else {
                                                          _sortField = column.fieldName;
                                                          _ascending = true;
                                                        }
                                                      });
                                                      _loadPage(reset: true);
                                                    },
                                                    child: Padding(
                                                      padding: const EdgeInsets.all(8),
                                                      child: Text(
                                                        column.fieldName,
                                                        overflow: TextOverflow.ellipsis,
                                                      ),
                                                  ),
                                                ),
                                                PopupMenuButton<String>(
                                                  tooltip: 'Column options',
                                                  onSelected: (action) =>
                                                      _adjustColumn(column.fieldName, action),
                                                  itemBuilder: (context) => const [
                                                    PopupMenuItem(value: 'left', child: Text('Move left')),
                                                    PopupMenuItem(value: 'right', child: Text('Move right')),
                                                    PopupMenuItem(value: 'wider', child: Text('Widen')),
                                                    PopupMenuItem(value: 'narrower', child: Text('Narrow')),
                                                  ],
                                                ),
                                              ],
                                            ),
                                          ),
                                      ],
                                    ),
                                    for (final record in _records)
                                      Row(
                                    children: [
                                      SizedBox(
                                        width: 72,
                                        child: IconButton(
                                          key: ValueKey<String>(
                                            's050-grid-open-record:${record.recordId}',
                                          ),
                                          tooltip: 'Open record',
                                          onPressed: () => _openRecord(record),
                                          icon: const Icon(Icons.open_in_new),
                                        ),
                                      ),
                                      for (final column in columns)
                                        _cell(record, column),
                                    ],
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
              ),
              if (_limitReached)
                const Padding(
                  padding: EdgeInsets.all(8),
                  child: Text(
                    'Further records are not shown in this grid session.',
                    key: ValueKey('s050-grid-limit-reached'),
                  ),
                ),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  IconButton(
                    key: const ValueKey('s050-grid-page-previous'),
                    tooltip: 'Previous page',
                    onPressed: _pageIndex > 0 && !_loading
                        ? () => _changePage(-1)
                        : null,
                    icon: const Icon(Icons.chevron_left),
                  ),
                  Text('Page ${_pageIndex + 1}'),
                  IconButton(
                    key: const ValueKey('s050-grid-page-next'),
                    tooltip: 'Next page',
                    onPressed: _hasNextPage && !_loading
                        ? () => _changePage(1)
                        : null,
                    icon: const Icon(Icons.chevron_right),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
