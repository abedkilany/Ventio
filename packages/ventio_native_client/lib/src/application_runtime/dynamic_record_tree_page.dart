import 'package:flutter/material.dart';
import 'package:ventio_core/ventio_core.dart';

import '../application_manager/local_extension_store.dart';
import '../records/local_record_condition.dart';
import '../records/local_record_models.dart';
import '../platform/applications/local_application_service.dart';

const _treePageSize = 50;
const _treeMaximumDepth = 32;

/// Permission-filtered tree view for DocTypes with a declared hierarchy.
/// Each expanded node queries only its direct children, with a bounded page.
class DynamicRecordTreePage extends StatefulWidget {
  const DynamicRecordTreePage({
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
  State<DynamicRecordTreePage> createState() => _DynamicRecordTreePageState();
}

class _TreeBranch {
  _TreeBranch(Iterable<LocalExtensionRecord> records)
    : records = List.of(records);

  final List<LocalExtensionRecord> records;
  int offset = _treePageSize;
  bool hasMore = false;
  bool loading = false;
  bool expanded = false;
}

class _DynamicRecordTreePageState extends State<DynamicRecordTreePage> {
  LocalApplicationService get _applications =>
      widget.applicationService ?? LocalApplicationService(widget.store);

  final Map<String?, _TreeBranch> _branches = {};
  Set<String> _readableFields = const {};
  bool _loading = true;
  bool _saving = false;
  String? _selectedId;
  String? _error;
  int _generation = 0;

  String get _parentField => widget.definition.hierarchy!.parentField;

  @override
  void initState() {
    super.initState();
    _loadRoots();
  }

  @override
  void didUpdateWidget(covariant DynamicRecordTreePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.store != widget.store ||
        oldWidget.applicationService != widget.applicationService ||
        oldWidget.moduleId != widget.moduleId ||
        oldWidget.definition.name != widget.definition.name ||
        oldWidget.scope != widget.scope) {
      _branches.clear();
      _selectedId = null;
      _loadRoots();
    }
  }

  LocalRecordCondition _condition(String? parentId) =>
      LocalRecordCondition.parse(
        parentId == null
            ? {'op': 'isNull', 'field': _parentField}
            : {'op': 'eq', 'field': _parentField, 'value': parentId},
      );

  Future<_TreeBranch> _queryBranch(String? parentId) async {
    final result = await _applications.queryRecords(
      moduleId: widget.moduleId,
      docTypeName: widget.definition.name,
      scope: widget.scope,
      offset: 0,
      limit: _treePageSize + 1,
      condition: _condition(parentId),
      readableFields: _readableFields,
    );
    final branch = _TreeBranch(result.records.take(_treePageSize));
    branch.hasMore = result.records.length > _treePageSize;
    return branch;
  }

  Future<void> _loadRoots() async {
    final generation = ++_generation;
    setState(() {
      _loading = true;
      _error = null;
      _branches.clear();
    });
    try {
      final readable = await _applications.listReadableLocalFields(
        moduleId: widget.moduleId,
        docTypeName: widget.definition.name,
      );
      if (!mounted || generation != _generation) return;
      if (!readable.contains(_parentField)) {
        throw const _TreeUnavailable();
      }
      _readableFields = readable;
      _branches[null] = await _queryBranch(null);
      if (!mounted || generation != _generation) return;
      setState(() => _loading = false);
    } on Object {
      if (!mounted || generation != _generation) return;
      setState(() {
        _loading = false;
        _error = 'This tree is not available.';
      });
    }
  }

  Future<void> _toggle(LocalExtensionRecord record) async {
    final generation = _generation;
    final id = record.recordId;
    final current = _branches[id];
    if (current?.expanded == true) {
      setState(() => current!.expanded = false);
      return;
    }
    if (current != null) {
      setState(() => current.expanded = true);
      return;
    }
    setState(() => _branches[id] = _TreeBranch(const [])..loading = true);
    try {
      final branch = await _queryBranch(id);
      if (!mounted || generation != _generation) return;
      setState(() {
        branch.expanded = true;
        _branches[id] = branch;
      });
    } on Object {
      if (!mounted) return;
      setState(() => _branches.remove(id));
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('This branch is not available.')),
      );
    }
  }

  Future<void> _loadMore(String? parentId, _TreeBranch branch) async {
    if (branch.loading || !branch.hasMore) return;
    setState(() => branch.loading = true);
    try {
      final result = await _applications.queryRecords(
        moduleId: widget.moduleId,
        docTypeName: widget.definition.name,
        scope: widget.scope,
        offset: branch.offset,
        limit: _treePageSize + 1,
        condition: _condition(parentId),
        readableFields: _readableFields,
      );
      if (!mounted) return;
      setState(() {
        branch.records.addAll(result.records.take(_treePageSize));
        branch.offset += _treePageSize;
        branch.hasMore = result.records.length > _treePageSize;
        branch.loading = false;
      });
    } on Object {
      if (!mounted) return;
      setState(() => branch.loading = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('More records are not available.')),
      );
    }
  }

  String _label(LocalExtensionRecord record) {
    for (final name in widget.definition.listColumns) {
      if (_readableFields.contains(name)) {
        final value = record.values[name];
        if (value != null && value.toString().trim().isNotEmpty) {
          return value.toString();
        }
      }
    }
    return record.recordId;
  }

  Future<void> _moveSelected() async {
    final recordId = _selectedId;
    if (recordId == null || _saving) return;
    final record = await _applications.getRecord(
      moduleId: widget.moduleId,
      docTypeName: widget.definition.name,
      recordId: recordId,
      scope: widget.scope,
    );
    if (!mounted || record == null) return;
    try {
      final candidates = await _applications.listHierarchyParentCandidates(
        moduleId: widget.moduleId,
        docTypeName: widget.definition.name,
        scope: widget.scope,
        currentRecordId: recordId,
      );
      if (!mounted) return;
      final parentId = await showDialog<String?>(
        context: context,
        builder: (context) => SimpleDialog(
          title: const Text('Move record'),
          children: [
            SimpleDialogOption(
              key: const ValueKey('tree-move-to-root'),
              onPressed: () => Navigator.pop(context, ''),
              child: const Text('Move to top level'),
            ),
            for (final candidate in candidates)
              SimpleDialogOption(
                key: ValueKey('tree-move-parent-${candidate.recordId}'),
                onPressed: () => Navigator.pop(context, candidate.recordId),
                child: Text(_label(candidate)),
              ),
          ],
        ),
      );
      if (!mounted || parentId == null) return;
      setState(() => _saving = true);
      await _applications.updateRecord(
        moduleId: widget.moduleId,
        docTypeName: widget.definition.name,
        recordId: recordId,
        scope: widget.scope,
        expectedRevision: record.revision,
        values: {_parentField: parentId.isEmpty ? null : parentId},
      );
      await _loadRoots();
    } on Object {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('The record could not be moved.')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _branch(String? parentId, int depth) {
    final branch = _branches[parentId];
    if (branch == null) return const SizedBox.shrink();
    return Column(
      children: [
        for (final record in branch.records) ...[
          ListTile(
            key: ValueKey('tree-node-${record.recordId}'),
            contentPadding: EdgeInsetsDirectional.only(
              start: 16.0 + (depth * 24),
              end: 16,
            ),
            leading: IconButton(
              tooltip: _branches[record.recordId]?.expanded == true
                  ? 'Collapse'
                  : 'Expand',
              icon: Icon(
                _branches[record.recordId]?.expanded == true
                    ? Icons.expand_more
                    : Icons.chevron_right,
              ),
              onPressed: depth >= _treeMaximumDepth
                  ? null
                  : () => _toggle(record),
            ),
            title: Text(_label(record)),
            selected: _selectedId == record.recordId,
            onTap: () => setState(() => _selectedId = record.recordId),
          ),
          if (_branches[record.recordId]?.loading == true)
            const LinearProgressIndicator(),
          if (_branches[record.recordId]?.expanded == true)
            _branch(record.recordId, depth + 1),
        ],
        if (branch.hasMore)
          TextButton(
            key: ValueKey('tree-more-${parentId ?? 'root'}'),
            onPressed: branch.loading
                ? null
                : () => _loadMore(parentId, branch),
            child: Text(branch.loading ? 'Loading…' : 'Load more'),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(widget.definition.pageTitle),
      actions: [
        IconButton(
          key: const ValueKey('tree-move-selected'),
          tooltip: 'Move selected record',
          onPressed: _selectedId == null || _saving ? null : _moveSelected,
          icon: const Icon(Icons.drive_file_move),
        ),
      ],
    ),
    body: _loading
        ? const Center(child: CircularProgressIndicator())
        : _error != null
        ? Center(child: Text(_error!))
        : ListView(
            children: [
              if (_saving) const LinearProgressIndicator(),
              _branch(null, 0),
              if (_branches[null]?.records.isEmpty == true)
                const Center(child: Text('No records are available.')),
            ],
          ),
  );
}

class _TreeUnavailable implements Exception {
  const _TreeUnavailable();
}
