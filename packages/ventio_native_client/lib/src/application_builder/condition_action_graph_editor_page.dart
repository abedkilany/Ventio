import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:ventio_core/ventio_core.dart';

import '../database/app_database.dart' show ventioApplicationSupportDirectory;
import '../platform/localization/app_localization.dart';
import 'local_condition_action_graph_draft_store.dart';

/// Visual, draft-only authoring for a bounded S072 graph.
class ConditionActionGraphEditorPage extends StatefulWidget {
  const ConditionActionGraphEditorPage({
    required this.moduleId,
    required this.docTypeName,
    required this.resources,
    required this.drafts,
    super.key,
  });

  final String moduleId;
  final String docTypeName;
  final List<ConditionActionEditorResource> resources;
  final LocalConditionActionGraphDraftStore drafts;

  static Future<void> open({
    required BuildContext context,
    required String moduleId,
    required String docTypeName,
    required List<ConditionActionEditorResource> resources,
    required String workspaceId,
    required String userId,
  }) async {
    final support = await ventioApplicationSupportDirectory();
    if (!context.mounted) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (context) => ConditionActionGraphEditorPage(
          moduleId: moduleId,
          docTypeName: docTypeName,
          resources: resources,
          drafts: LocalConditionActionGraphDraftStore(
            directory: Directory(
              p.join(support.path, 'ventio', 'condition-action-drafts'),
            ),
            workspaceId: workspaceId,
            userId: userId,
          ),
        ),
      ),
    );
  }

  @override
  State<ConditionActionGraphEditorPage> createState() =>
      _ConditionActionGraphEditorPageState();
}

/// The resource catalog is schema data only; it does not carry a live row or
/// runtime authorization grant.
class ConditionActionEditorResource {
  ConditionActionEditorResource({
    required this.definition,
    required this.label,
    required this.createPermission,
    required this.updatePermission,
  });

  final BusinessRuleResourceDefinition definition;
  final String label;
  final String? createPermission;
  final String? updatePermission;

  String get alias => definition.recordAlias;
  String get docTypeName => definition.docTypeName;
}

class _ConditionActionGraphEditorPageState
    extends State<ConditionActionGraphEditorPage> {
  late List<Map<String, dynamic>> _nodes;
  final Map<String, _ConditionGroupDraft> _conditions = {};
  final Map<String, String> _actionValueText = {};
  final Map<String, String> _recordIdText = {};
  bool _loading = true;
  bool _saving = false;
  bool _hasDraft = false;
  String? _loadError;
  int _nextNode = 1;
  int _nextClause = 1;

  List<ConditionActionFieldChoice> get _fields => [
    for (final resource in widget.resources)
      for (final field in resource.definition.fields)
        ConditionActionFieldChoice(
          recordAlias: resource.alias,
          moduleId: resource.definition.moduleId,
          docTypeName: resource.docTypeName,
          field: field,
          resourceLabel: resource.label,
        ),
  ];

  @override
  void initState() {
    super.initState();
    _nodes = _emptyGraphNodes();
    _loadDraft();
  }

  List<Map<String, dynamic>> _emptyGraphNodes() => [
    {
      'id': 'branch_1',
      'kind': 'branch',
      'condition': const BusinessRuleLiteralExpression(
        BusinessRuleValueType.boolean,
        true,
      ).toJson(),
      'whenTrue': 'end_1',
      'whenFalse': 'end_1',
      'whenNull': 'end_1',
    },
    {'id': 'end_1', 'kind': 'end'},
  ];

  Future<void> _loadDraft() async {
    try {
      final graph = await widget.drafts.load(
        moduleId: widget.moduleId,
        docTypeName: widget.docTypeName,
      );
      if (!mounted) return;
      if (graph != null) {
        _nodes = graph.nodes.map((node) => node.toJson()).toList();
        _hasDraft = true;
        _nextNode = graph.nodes.length + 1;
        for (final node in graph.nodes) {
          switch (node) {
            case ConditionActionBranchNode(:final id, :final condition):
              _conditions[id] = _ConditionGroupDraft.fromExpression(
                condition,
                nextClauseId: () => _nextClause++,
              );
              break;
            case ConditionActionPerformNode(:final id, :final action):
              _loadActionValues(id, action);
              break;
            case ConditionActionEndNode():
              break;
          }
        }
      }
    } on Object catch (error) {
      _loadError = error.toString();
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _loadActionValues(String id, ConditionActionDefinition action) {
    switch (action) {
      case ConditionActionSetField(:final target, :final value):
        _actionValueText[id] = _literalText(value);
        _setLoadedActionValue(id, 'fieldKey', '${target.recordAlias}.${target.fieldName}');
        break;
      case ConditionActionCreateRecord(:final assignments):
        if (assignments.isNotEmpty) {
          _actionValueText[id] = _literalText(assignments.first.value);
          _setLoadedActionValue(
            id,
            'fieldKey',
            '${assignments.first.field.recordAlias}.${assignments.first.field.fieldName}',
          );
        }
        final create = action as ConditionActionCreateRecord;
        _setLoadedActionValue(id, 'targetAlias', create.target.recordAlias);
        break;
      case ConditionActionUpdateRecord(:final recordId, :final assignments):
        _recordIdText[id] = _literalText(recordId);
        if (assignments.isNotEmpty) {
          _actionValueText[id] = _literalText(assignments.first.value);
          _setLoadedActionValue(
            id,
            'fieldKey',
            '${assignments.first.field.recordAlias}.${assignments.first.field.fieldName}',
          );
        }
        final update = action as ConditionActionUpdateRecord;
        _setLoadedActionValue(id, 'targetAlias', update.target.recordAlias);
        break;
      case ConditionActionShowMessage(:final messageKey):
        _actionValueText[id] = messageKey;
        break;
    }
  }

  void _setLoadedActionValue(String id, String key, Object value) {
    final node = _nodes.firstWhereOrNull((item) => item['id'] == id);
    final action = node?['action'];
    if (action is Map<String, dynamic>) action[key] = value;
  }

  String _literalText(BusinessRuleExpression expression) => switch (expression) {
    BusinessRuleLiteralExpression(:final value) => value?.toString() ?? '',
    _ => '',
  };

  ConditionActionGraph _buildGraph() {
    final nodes = <Map<String, dynamic>>[];
    for (final node in _nodes) {
      final id = node['id']! as String;
      switch (node['kind']) {
        case 'branch':
          nodes.add({
            'id': id,
            'kind': 'branch',
            'condition': (_conditions[id] ?? _ConditionGroupDraft()).toExpression(
              _fields,
            ).toJson(),
            'whenTrue': node['whenTrue'],
            'whenFalse': node['whenFalse'],
            'whenNull': node['whenNull'],
          });
          break;
        case 'action':
          nodes.add({
            'id': id,
            'kind': 'action',
            'action': _buildAction(id, Map<String, dynamic>.from(node['action'] as Map)),
            'next': node['next'],
          });
          break;
        case 'end':
          nodes.add({'id': id, 'kind': 'end'});
          break;
      }
    }
    return ConditionActionGraph.fromJson({
      'version': 1,
      'entry': nodes.first['id'],
      'nodes': nodes,
    });
  }

  Map<String, dynamic> _buildAction(String id, Map<String, dynamic> raw) {
    final kind = raw['kind'] as String? ?? 'showMessage';
    if (kind == 'showMessage') {
      return {'kind': kind, 'messageKey': _actionValueText[id] ?? ''};
    }
    if (kind == 'setField') {
      final choice = _fieldByKey(raw['fieldKey'] as String?);
      if (choice == null || _resource(choice.recordAlias).updatePermission == null) {
        throw const FormatException('Choose a writable target field with an update operation.');
      }
      return {
        'kind': kind,
        'target': choice.reference.toJson(),
        'permission': _resource(choice.recordAlias).updatePermission!,
        'value': _valueExpression(choice.field.valueType, _actionValueText[id] ?? '').toJson(),
      };
    }
    final target = _resource(raw['targetAlias'] as String? ?? '');
    final permission = kind == 'createRecord'
        ? target.createPermission
        : target.updatePermission;
    if (permission == null) {
      throw const FormatException('The target DocType does not declare this operation.');
    }
    final targetFields = _writableFields(target.alias);
    final field = targetFields.firstWhereOrNull(
      (item) => item.key == raw['fieldKey'],
    );
    if (field == null) throw const FormatException('Choose a writable target field.');
    final action = <String, dynamic>{
      'kind': kind,
      'target': {
        'record': target.alias,
        'moduleId': target.definition.moduleId,
        'docType': target.docTypeName,
      },
      'assignments': [
        {
          'field': field.reference.toJson(),
          'value': _valueExpression(field.field.valueType, _actionValueText[id] ?? '').toJson(),
        },
      ],
      'permission': permission,
    };
    if (kind == 'updateRecord') {
      action['recordId'] = _valueExpression(
        BusinessRuleValueType.reference,
        _recordIdText[id] ?? '',
      ).toJson();
    }
    return action;
  }

  BusinessRuleLiteralExpression _valueExpression(
    BusinessRuleValueType type,
    String source,
  ) {
    final value = switch (type) {
      BusinessRuleValueType.boolean => source == 'true',
      BusinessRuleValueType.integer => int.tryParse(source),
      BusinessRuleValueType.decimal => double.tryParse(source),
      BusinessRuleValueType.text ||
      BusinessRuleValueType.longText ||
      BusinessRuleValueType.date ||
      BusinessRuleValueType.datetime ||
      BusinessRuleValueType.enumeration ||
      BusinessRuleValueType.reference => source,
    };
    if (value == null) throw const FormatException('Enter a value matching the selected field type.');
    return BusinessRuleLiteralExpression(type, value);
  }

  ConditionActionEditorResource _resource(String alias) => widget.resources
      .firstWhere((resource) => resource.alias == alias);

  ConditionActionFieldChoice? _fieldByKey(String? key) =>
      _setFieldTargets.firstWhereOrNull((field) => field.key == key);

  List<ConditionActionFieldChoice> get _setFieldTargets => _fields
      .where((field) =>
          field.isWritable &&
          _resource(field.recordAlias).updatePermission != null,
      )
      .toList(growable: false);

  List<ConditionActionFieldChoice> _writableFields(String alias) => _fields
      .where((field) => field.recordAlias == alias && field.isWritable)
      .toList(growable: false);

  List<ConditionActionEditorResource> _recordActionTargets(String kind) =>
      widget.resources.where((resource) {
        final permission = kind == 'createRecord'
            ? resource.createPermission
            : resource.updatePermission;
        return permission != null && _writableFields(resource.alias).isNotEmpty;
      }).toList(growable: false);

  Future<void> _saveDraft() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      final graph = _buildGraph();
      ConditionActionGraphValidator(
        widget.resources.map((resource) => resource.definition),
      ).validate(graph);
      await widget.drafts.save(
        moduleId: widget.moduleId,
        docTypeName: widget.docTypeName,
        graph: graph,
      );
      if (!mounted) return;
      setState(() => _hasDraft = true);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.ventioText('native.ui.s072_draft_saved'))),
      );
    } on Object catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error.toString())),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _deleteDraft() async {
    await widget.drafts.delete(
      moduleId: widget.moduleId,
      docTypeName: widget.docTypeName,
    );
    if (!mounted) return;
    setState(() {
      _nodes = _emptyGraphNodes();
      _conditions.clear();
      _actionValueText.clear();
      _recordIdText.clear();
      _hasDraft = false;
    });
  }

  void _addNode(String kind) {
    String id;
    do {
      id = '${kind}_${_nextNode++}';
    } while (_nodes.any((node) => node['id'] == id));
    final endIndex = _nodes.lastIndexWhere((node) => node['kind'] == 'end');
    final endId = _nodes[endIndex]['id']! as String;
    final node = switch (kind) {
      'branch' => <String, dynamic>{
        'id': id,
        'kind': 'branch',
        'condition': const BusinessRuleLiteralExpression(
          BusinessRuleValueType.boolean,
          true,
        ).toJson(),
        'whenTrue': _nodes.last['id'],
        'whenFalse': _nodes.last['id'],
        'whenNull': _nodes.last['id'],
      },
      _ => <String, dynamic>{
        'id': id,
        'kind': 'action',
        'action': _defaultAction(id, _defaultActionKind()),
        'next': _nodes.last['id'],
      },
    };
    setState(() {
      var connected = false;
      for (final previous in _nodes.take(endIndex).toList().reversed) {
        if (previous['kind'] == 'action' && previous['next'] == endId) {
          previous['next'] = id;
          connected = true;
          break;
        }
      }
      if (!connected) {
        for (final previous in _nodes.take(endIndex)) {
          if (previous['kind'] != 'branch') continue;
          for (final edge in const ['whenTrue', 'whenFalse', 'whenNull']) {
            if (previous[edge] == endId) {
              previous[edge] = id;
              connected = true;
              break;
            }
          }
          if (connected) break;
        }
      }
      _nodes.insert(endIndex, node);
    });
  }

  String _defaultActionKind() {
    if (_setFieldTargets.isNotEmpty) return 'setField';
    if (_recordActionTargets('createRecord').isNotEmpty) return 'createRecord';
    if (_recordActionTargets('updateRecord').isNotEmpty) return 'updateRecord';
    return 'showMessage';
  }

  void _removeNode(int index) {
    if (index != _nodes.length - 2 || _nodes[index]['kind'] != 'action') return;
    final id = _nodes[index]['id'];
    final successor = _nodes[index]['next']! as String;
    setState(() {
      _nodes.removeAt(index);
      _conditions.remove(id);
      _actionValueText.remove(id);
      _recordIdText.remove(id);
      for (final node in _nodes) {
        for (final edge in const ['whenTrue', 'whenFalse', 'whenNull', 'next']) {
          if (node[edge] == id) node[edge] = successor;
        }
      }
    });
  }

  List<MapEntry<String, String>> _laterTargets(int index) => [
    for (var targetIndex = index + 1; targetIndex < _nodes.length; targetIndex++)
      MapEntry(_nodes[targetIndex]['id'] as String, _nodes[targetIndex]['id'] as String),
  ];

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(context.ventioText('native.ui.s072_condition_action_graph')),
      actions: [
        if (_hasDraft)
          IconButton(
            tooltip: context.ventioText('native.ui.s072_delete_local_draft'),
            onPressed: _saving ? null : _deleteDraft,
            icon: const Icon(Icons.delete_outline),
          ),
        IconButton(
          key: const ValueKey('s072-save-draft'),
          tooltip: context.ventioText('native.ui.s072_save_local_draft'),
          onPressed: _loading || _saving ? null : _saveDraft,
          icon: _saving
              ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.save_outlined),
        ),
      ],
    ),
    body: _loading
        ? const Center(child: CircularProgressIndicator())
        : Form(
            child: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(widget.docTypeName, style: Theme.of(context).textTheme.titleLarge),
                        const SizedBox(height: 8),
                        Text(context.ventioText('native.ui.s072_draft_only_notice')),
                        if (_loadError != null) ...[
                          const SizedBox(height: 8),
                          Text(_loadError!, key: const ValueKey('s072-draft-load-error')),
                        ],
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                for (var index = 0; index < _nodes.length; index++)
                  _nodeCard(index, _nodes[index]),
                Wrap(
                  spacing: 8,
                  children: [
                    OutlinedButton.icon(
                      key: const ValueKey('s072-add-condition'),
                      onPressed: _nodes.length >= maxConditionActionGraphNodes
                          ? null
                          : () => _addNode('branch'),
                      icon: const Icon(Icons.account_tree_outlined),
                      label: Text(context.ventioText('native.ui.s072_add_condition')),
                    ),
                    OutlinedButton.icon(
                      key: const ValueKey('s072-add-action'),
                      onPressed: _nodes.length >= maxConditionActionGraphNodes
                          ? null
                          : () => _addNode('action'),
                      icon: const Icon(Icons.playlist_add),
                      label: Text(context.ventioText('native.ui.s072_add_action')),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: _loading || _saving ? null : _saveDraft,
                  icon: const Icon(Icons.save_outlined),
                  label: Text(context.ventioText('native.ui.s072_save_local_draft')),
                ),
              ],
            ),
          ),
  );

  Widget _nodeCard(int index, Map<String, dynamic> node) {
    final kind = node['kind'] as String;
    final id = node['id'] as String;
    return Card(
      key: ValueKey('s072-node-$id'),
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: Text('$kind · $id', style: Theme.of(context).textTheme.titleMedium)),
                if (index == _nodes.length - 2 && kind == 'action')
                  IconButton(
                    key: ValueKey('s072-remove-$id'),
                    tooltip: context.ventioText('native.ui.remove'),
                    onPressed: () => _removeNode(index),
                    icon: const Icon(Icons.remove_circle_outline),
                  ),
              ],
            ),
            if (kind == 'branch') ..._branchControls(index, id, node),
            if (kind == 'action') ..._actionControls(index, id, node),
            if (kind != 'end') ..._edgeControls(index, node),
          ],
        ),
      ),
    );
  }

  List<Widget> _branchControls(int index, String id, Map<String, dynamic> node) {
    final group = _conditions.putIfAbsent(id, _ConditionGroupDraft.new);
    return [
      DropdownButtonFormField<String>(
        key: ValueKey('s072-group-$id'),
        initialValue: group.operator,
        decoration: InputDecoration(labelText: context.ventioText('native.ui.s072_match_conditions')),
        items: [
          DropdownMenuItem(value: 'and', child: Text(context.ventioText('native.ui.s072_match_all'))),
          DropdownMenuItem(value: 'or', child: Text(context.ventioText('native.ui.s072_match_any'))),
        ],
        onChanged: (value) => setState(() => group.operator = value ?? 'and'),
      ),
      for (var clauseIndex = 0; clauseIndex < group.clauses.length; clauseIndex++)
        _conditionClause(id, group.clauses[clauseIndex], group.clauses),
      if (group.clauses.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Text(context.ventioText('native.ui.s072_unconditional_branch')),
        ),
      TextButton.icon(
        key: ValueKey('s072-add-clause-$id'),
        onPressed: _fields.isEmpty ? null : () => setState(() => group.addClause(_fields.first, _nextClause++)),
        icon: const Icon(Icons.add),
        label: Text(context.ventioText('native.ui.s072_add_condition_clause')),
      ),
    ];
  }

  Widget _conditionClause(
    String nodeId,
    _ConditionClauseDraft clause,
    List<_ConditionClauseDraft> siblings, {
    int depth = 0,
  }) {
    if (clause.groupOperator != null) {
      return Padding(
        key: ValueKey('s072-clause-$nodeId-${clause.id}'),
        padding: EdgeInsetsDirectional.only(top: 12, start: 12.0 * (depth + 1)),
        child: Column(
          children: [
            DropdownButtonFormField<String>(
              key: ValueKey('s072-nested-group-$nodeId-${clause.id}'),
              initialValue: clause.groupOperator,
              decoration: InputDecoration(labelText: context.ventioText('native.ui.s072_nested_group')),
              items: [
                DropdownMenuItem(value: 'and', child: Text(context.ventioText('native.ui.s072_match_all'))),
                DropdownMenuItem(value: 'or', child: Text(context.ventioText('native.ui.s072_match_any'))),
              ],
              onChanged: (value) => setState(() => clause.groupOperator = value ?? 'and'),
            ),
            for (final child in clause.children)
              _conditionClause(nodeId, child, clause.children, depth: depth + 1),
            SwitchListTile(
              key: ValueKey('s072-negate-group-$nodeId-${clause.id}'),
              contentPadding: EdgeInsets.zero,
              title: Text(context.ventioText('native.ui.s072_negate_condition')),
              value: clause.negated,
              onChanged: (value) => setState(() => clause.negated = value),
            ),
            TextButton.icon(
              onPressed: _fields.isEmpty || depth >= 7
                  ? null
                  : () => setState(() => clause.children.add(_ConditionClauseDraft.leaf(_fields.first, _nextClause++))),
              icon: const Icon(Icons.add),
              label: Text(context.ventioText('native.ui.s072_add_nested_condition')),
            ),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: TextButton.icon(
                onPressed: () => setState(() => siblings.remove(clause)),
                icon: const Icon(Icons.delete_outline),
                label: Text(context.ventioText('native.ui.remove')),
              ),
            ),
          ],
        ),
      );
    }
    if (clause.originalExpression != null) {
      return Card(
        key: ValueKey('s072-clause-$nodeId-${clause.id}'),
        child: ListTile(
          title: Text(context.ventioText('native.ui.s072_existing_condition')),
          subtitle: Text(canonicalJson(clause.originalExpression!.toJson())),
          trailing: IconButton(
            onPressed: () => setState(() => siblings.remove(clause)),
            icon: const Icon(Icons.delete_outline),
          ),
        ),
      );
    }
    final current = _fields.firstWhereOrNull((field) => field.key == clause.fieldKey);
    final operators = _operators(current?.field.valueType);
    if (!operators.contains(clause.operator)) clause.operator = 'eq';
    return Padding(
      key: ValueKey('s072-clause-$nodeId-${clause.id}'),
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        children: [
          DropdownButtonFormField<String>(
            key: ValueKey('s072-condition-field-$nodeId-${clause.id}'),
            initialValue: current?.key,
            decoration: InputDecoration(labelText: context.ventioText('native.ui.s072_field')),
            items: [
              for (final field in _fields)
                DropdownMenuItem(value: field.key, child: Text('${field.resourceLabel} · ${field.field.name} (${field.field.type})')),
            ],
            onChanged: (key) => setState(() {
              final selected = _fields.firstWhereOrNull((field) => field.key == key);
              if (selected != null) {
                clause.fieldKey = key!;
                clause.operator = 'eq';
                clause.value = _defaultValue(selected.field.valueType);
              }
            }),
          ),
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            key: ValueKey('s072-condition-operator-$nodeId-${clause.id}'),
            initialValue: operators.contains(clause.operator) ? clause.operator : operators.first,
            decoration: InputDecoration(labelText: context.ventioText('native.ui.s072_operator')),
            items: [for (final op in operators) DropdownMenuItem(value: op, child: Text(op))],
            onChanged: (value) => setState(() => clause.operator = value ?? 'eq'),
          ),
          if (clause.operator != 'isNull')
            TextFormField(
              key: ValueKey(
                's072-condition-value-$nodeId-${clause.id}-${current?.field.valueType.wireName}',
              ),
              initialValue: clause.value,
              decoration: InputDecoration(labelText: context.ventioText('native.ui.s072_value')),
              onChanged: (value) => clause.value = value,
            ),
          SwitchListTile(
            key: ValueKey('s072-negate-$nodeId-${clause.id}'),
            contentPadding: EdgeInsets.zero,
            title: Text(context.ventioText('native.ui.s072_negate_condition')),
            value: clause.negated,
            onChanged: (value) => setState(() => clause.negated = value),
          ),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: TextButton.icon(
              onPressed: () => setState(() => siblings.remove(clause)),
              icon: const Icon(Icons.delete_outline),
              label: Text(context.ventioText('native.ui.remove')),
            ),
          ),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: TextButton.icon(
              key: ValueKey('s072-nest-condition-$nodeId-${clause.id}'),
              onPressed: _fields.isEmpty || depth >= 7
                  ? null
                  : () => setState(() {
                      final child = _ConditionClauseDraft(
                        id: _nextClause++,
                        fieldKey: clause.fieldKey,
                        operator: clause.operator,
                        value: clause.value,
                        negated: clause.negated,
                      );
                      clause.groupOperator = 'and';
                      clause.children
                        ..add(child)
                        ..add(_ConditionClauseDraft.leaf(_fields.first, _nextClause++));
                      clause.fieldKey = '';
                      clause.operator = 'eq';
                      clause.value = '';
                      clause.negated = false;
                    }),
              icon: const Icon(Icons.account_tree_outlined),
              label: Text(context.ventioText('native.ui.s072_nest_condition')),
            ),
          ),
        ],
      ),
    );
  }

  List<String> _operators(BusinessRuleValueType? type) => [
    'eq',
    'neq',
    if (type == BusinessRuleValueType.integer || type == BusinessRuleValueType.decimal || type == BusinessRuleValueType.date || type == BusinessRuleValueType.datetime) ...[
      'gt',
      'gte',
      'lt',
      'lte',
    ],
    if (type == BusinessRuleValueType.text || type == BusinessRuleValueType.longText) 'contains',
    'isNull',
  ];

  String _defaultValue(BusinessRuleValueType type) => switch (type) {
    BusinessRuleValueType.boolean => 'true',
    BusinessRuleValueType.integer || BusinessRuleValueType.decimal => '0',
    _ => '',
  };

  List<Widget> _actionControls(int index, String id, Map<String, dynamic> node) {
    final action = node['action'] as Map<String, dynamic>;
    final kind = action['kind'] as String? ?? 'showMessage';
    return [
      DropdownButtonFormField<String>(
        key: ValueKey('s072-action-kind-$id'),
        initialValue: kind,
        decoration: InputDecoration(labelText: context.ventioText('native.ui.s072_action')),
        items: [
          DropdownMenuItem(
            value: 'setField',
            enabled: _setFieldTargets.isNotEmpty,
            child: Text(context.ventioText('native.ui.s072_set_field')),
          ),
          DropdownMenuItem(
            value: 'createRecord',
            enabled: _recordActionTargets('createRecord').isNotEmpty,
            child: Text(context.ventioText('native.ui.s072_create_record')),
          ),
          DropdownMenuItem(
            value: 'updateRecord',
            enabled: _recordActionTargets('updateRecord').isNotEmpty,
            child: Text(context.ventioText('native.ui.s072_update_record')),
          ),
          DropdownMenuItem(value: 'showMessage', child: Text(context.ventioText('native.ui.s072_show_message'))),
        ],
        onChanged: (value) => setState(() {
          final nextKind = value ?? 'showMessage';
          final replacement = _defaultAction(id, nextKind);
          node['action'] = replacement;
        }),
      ),
      if (kind == 'showMessage')
        TextFormField(
          key: ValueKey('s072-message-key-$id'),
          initialValue: _actionValueText[id] ?? action['messageKey'] as String? ?? '',
          decoration: InputDecoration(labelText: context.ventioText('native.ui.s072_message_key')),
          onChanged: (value) => _actionValueText[id] = value,
        ),
      if (kind == 'setField') ..._setFieldControls(id, action),
      if (kind == 'createRecord' || kind == 'updateRecord') ..._recordActionControls(id, action, kind),
    ];
  }

  Map<String, dynamic> _defaultAction(String id, String kind) {
    _actionValueText.remove(id);
    _recordIdText.remove(id);
    if (kind == 'showMessage') {
      _actionValueText[id] = '';
      return {'kind': kind, 'messageKey': _actionValueText[id]};
    }
    if (kind == 'setField') {
      final field = _setFieldTargets.firstOrNull;
      if (field == null) return {'kind': kind};
      _actionValueText[id] = _defaultValue(field.field.valueType);
      return {'kind': kind, 'fieldKey': field.key};
    }
    final targets = _recordActionTargets(kind);
    final target = targets.firstOrNull;
    final field = target == null ? null : _writableFields(target.alias).firstOrNull;
    if (target == null || field == null) return {'kind': kind};
    _actionValueText[id] = _defaultValue(field.field.valueType);
    _recordIdText[id] = '';
    return {'kind': kind, 'targetAlias': target.alias, 'fieldKey': field.key};
  }

  List<Widget> _setFieldControls(String id, Map<String, dynamic> action) {
    final fields = _setFieldTargets;
    if (fields.isEmpty) {
      return [Text(context.ventioText('native.ui.s072_no_set_field_target'))];
    }
    final key = action['fieldKey'] as String? ?? fields.firstOrNull?.key;
    final field = _fieldByKey(key);
    return [
      DropdownButtonFormField<String>(
        key: ValueKey('s072-set-target-$id-$key'),
        initialValue: fields.any((item) => item.key == key) ? key : null,
        decoration: InputDecoration(labelText: context.ventioText('native.ui.s072_action_target')),
        items: [for (final item in fields) DropdownMenuItem(value: item.key, child: Text('${item.resourceLabel} · ${item.field.name}'))],
        onChanged: (value) => setState(() {
          action['fieldKey'] = value;
          final selected = _fieldByKey(value);
          _actionValueText[id] = selected == null ? '' : _defaultValue(selected.field.valueType);
        }),
      ),
      if (field != null)
        _typedValueEditor(id, field.field.valueType, keySalt: key),
    ];
  }

  List<Widget> _recordActionControls(String id, Map<String, dynamic> action, String kind) {
    final targets = _recordActionTargets(kind);
    final target = targets.firstWhereOrNull((item) => item.alias == action['targetAlias']) ?? targets.firstOrNull;
    if (target == null) return [Text(context.ventioText('native.ui.s072_no_action_targets'))];
    final fields = _writableFields(target.alias);
    final currentFieldKey = fields.any((field) => field.key == action['fieldKey'])
        ? action['fieldKey'] as String
        : fields.firstOrNull?.key;
    final field = fields.firstWhereOrNull((item) => item.key == currentFieldKey);
    return [
      DropdownButtonFormField<String>(
        key: ValueKey('s072-record-target-$id-${target.alias}'),
        initialValue: target.alias,
        decoration: InputDecoration(labelText: context.ventioText('native.ui.s072_action_target')),
        items: [for (final item in targets) DropdownMenuItem(value: item.alias, child: Text(item.label))],
        onChanged: (value) => setState(() {
          action['targetAlias'] = value;
          final selected = widget.resources.firstWhereOrNull((item) => item.alias == value);
          final firstField = selected == null ? null : _writableFields(selected.alias).firstOrNull;
          action['fieldKey'] = firstField?.key;
          _actionValueText[id] = firstField == null ? '' : _defaultValue(firstField.field.valueType);
        }),
      ),
      DropdownButtonFormField<String>(
        key: ValueKey('s072-record-field-$id-${target.alias}-$currentFieldKey'),
        initialValue: currentFieldKey,
        decoration: InputDecoration(labelText: context.ventioText('native.ui.s072_assignment_field')),
        items: [for (final item in fields) DropdownMenuItem(value: item.key, child: Text(item.field.name))],
        onChanged: (value) => setState(() {
          action['fieldKey'] = value;
          final selected = fields.firstWhereOrNull((item) => item.key == value);
          _actionValueText[id] = selected == null ? '' : _defaultValue(selected.field.valueType);
        }),
      ),
      if (field != null)
        _typedValueEditor(id, field.field.valueType, keySalt: currentFieldKey),
      if (kind == 'updateRecord')
        TextFormField(
          key: ValueKey('s072-record-id-$id'),
          initialValue: _recordIdText[id] ?? '',
          decoration: InputDecoration(labelText: context.ventioText('native.ui.s072_record_id')),
          onChanged: (value) => _recordIdText[id] = value,
        ),
    ];
  }

  Widget _typedValueEditor(
    String id,
    BusinessRuleValueType type, {
    required String? keySalt,
  }) => switch (type) {
    BusinessRuleValueType.boolean => DropdownButtonFormField<String>(
      key: ValueKey('s072-value-$id-${type.wireName}-$keySalt'),
      initialValue: _actionValueText[id] == 'false' ? 'false' : 'true',
      decoration: InputDecoration(labelText: context.ventioText('native.ui.s072_value')),
      items: const [DropdownMenuItem(value: 'true', child: Text('true')), DropdownMenuItem(value: 'false', child: Text('false'))],
      onChanged: (value) => setState(() => _actionValueText[id] = value ?? 'true'),
    ),
    _ => TextFormField(
      key: ValueKey('s072-value-$id-${type.wireName}-$keySalt'),
      initialValue: _actionValueText[id] ?? '',
      decoration: InputDecoration(labelText: context.ventioText('native.ui.s072_value_type', params: {'value1': type.wireName})),
      onChanged: (value) => _actionValueText[id] = value,
    ),
  };

  List<Widget> _edgeControls(int index, Map<String, dynamic> node) {
    final options = _laterTargets(index);
    if (options.isEmpty) return const [];
    final isBranch = node['kind'] == 'branch';
    final edges = isBranch
        ? const ['whenTrue', 'whenFalse', 'whenNull']
        : const ['next'];
    return [
      for (final edge in edges)
        DropdownButtonFormField<String>(
          key: ValueKey('s072-edge-${node['id']}-$edge'),
          initialValue: options.any((option) => option.key == node[edge])
              ? node[edge] as String
              : options.first.key,
          decoration: InputDecoration(labelText: context.ventioText('native.ui.s072_route_$edge')),
          items: [for (final target in options) DropdownMenuItem(value: target.key, child: Text(target.value))],
          onChanged: (value) => setState(() => node[edge] = value),
        ),
    ];
  }
}

class ConditionActionFieldChoice {
  const ConditionActionFieldChoice({
    required this.recordAlias,
    required this.moduleId,
    required this.docTypeName,
    required this.field,
    required this.resourceLabel,
  });

  final String recordAlias;
  final String moduleId;
  final String docTypeName;
  final BusinessRuleFieldDefinition field;
  final String resourceLabel;

  String get key => '$recordAlias.${field.name}';
  bool get isWritable => field.writable;
  BusinessRuleFieldReference get reference => BusinessRuleFieldReference(
    recordAlias: recordAlias,
    moduleId: moduleId,
    docTypeName: docTypeName,
    fieldName: field.name,
  );
}

class _ConditionGroupDraft {
  String operator = 'and';
  final List<_ConditionClauseDraft> clauses = [];

  static _ConditionGroupDraft fromExpression(
    BusinessRuleExpression expression, {
    required int Function() nextClauseId,
  }) {
    final group = _ConditionGroupDraft();
    if (expression case BusinessRuleLiteralExpression(
      type: BusinessRuleValueType.boolean,
      value: true,
    )) {
      return group;
    }
    Iterable<BusinessRuleExpression> children = [expression];
    if (expression case BusinessRuleCallExpression(:final operator, :final arguments)
        when operator == BusinessRuleOperator.and || operator == BusinessRuleOperator.or) {
      group.operator = operator.wireName;
      children = arguments;
    }
    for (final child in children) {
      final clause = _ConditionClauseDraft.fromExpression(
        child,
        nextClauseId: nextClauseId,
      );
      if (clause != null) group.clauses.add(clause);
    }
    return group;
  }

  void addClause(ConditionActionFieldChoice field, int id) => clauses.add(
    _ConditionClauseDraft(
      id: id,
      fieldKey: field.key,
      operator: 'eq',
      value: switch (field.field.valueType) {
        BusinessRuleValueType.boolean => 'true',
        BusinessRuleValueType.integer || BusinessRuleValueType.decimal => '0',
        _ => '',
      },
    ),
  );

  BusinessRuleExpression toExpression(List<ConditionActionFieldChoice> fields) {
    if (clauses.isEmpty) {
      return const BusinessRuleLiteralExpression(BusinessRuleValueType.boolean, true);
    }
    final expressions = clauses.map((clause) => clause.toExpression(fields)).toList();
    if (expressions.length == 1) return expressions.single;
    return BusinessRuleCallExpression(
      operator == 'or' ? BusinessRuleOperator.or : BusinessRuleOperator.and,
      expressions,
    );
  }
}

class _ConditionClauseDraft {
  _ConditionClauseDraft({
    required this.id,
    required this.fieldKey,
    required this.operator,
    required this.value,
    this.negated = false,
    this.groupOperator,
    Iterable<_ConditionClauseDraft> children = const [],
    this.originalExpression,
  }) : children = List<_ConditionClauseDraft>.of(children);

  factory _ConditionClauseDraft.leaf(
    ConditionActionFieldChoice field,
    int id,
  ) => _ConditionClauseDraft(
    id: id,
    fieldKey: field.key,
    operator: 'eq',
    value: switch (field.field.valueType) {
      BusinessRuleValueType.boolean => 'true',
      BusinessRuleValueType.integer || BusinessRuleValueType.decimal => '0',
      _ => '',
    },
  );

  final int id;
  String fieldKey;
  String operator;
  String value;
  bool negated;
  String? groupOperator;
  final List<_ConditionClauseDraft> children;
  final BusinessRuleExpression? originalExpression;

  static _ConditionClauseDraft fromExpression(
    BusinessRuleExpression expression,
    {required int Function() nextClauseId},
  ) {
    final id = nextClauseId();
    var negated = false;
    if (expression case BusinessRuleCallExpression(
      operator: BusinessRuleOperator.not,
      arguments: final arguments,
    ) when arguments.length == 1) {
      expression = arguments.single;
      negated = true;
    }
    if (expression case BusinessRuleCallExpression(
      :final operator,
      :final arguments,
    ) when operator == BusinessRuleOperator.and || operator == BusinessRuleOperator.or) {
      return _ConditionClauseDraft(
        id: id,
        fieldKey: '',
        operator: 'eq',
        value: '',
        negated: negated,
        groupOperator: operator.wireName,
        children: [
          for (final child in arguments)
            fromExpression(child, nextClauseId: nextClauseId),
        ],
      );
    }
    if (expression case BusinessRuleCallExpression(
      operator: BusinessRuleOperator.isNull,
      arguments: final arguments,
    ) when arguments.length == 1 && arguments.single is BusinessRuleFieldExpression) {
      final field = (arguments.single as BusinessRuleFieldExpression).reference;
      return _ConditionClauseDraft(
        id: id,
        fieldKey: '${field.recordAlias}.${field.fieldName}',
        operator: 'isNull',
        value: '',
        negated: negated,
      );
    }
    if (expression case BusinessRuleCallExpression(
      :final operator,
      :final arguments,
    ) when arguments.length == 2 && arguments.first is BusinessRuleFieldExpression && arguments.last is BusinessRuleLiteralExpression) {
      final field = (arguments.first as BusinessRuleFieldExpression).reference;
      final literal = arguments.last as BusinessRuleLiteralExpression;
      return _ConditionClauseDraft(
        id: id,
        fieldKey: '${field.recordAlias}.${field.fieldName}',
        operator: operator.wireName,
        value: literal.value?.toString() ?? '',
        negated: negated,
      );
    }
    return _ConditionClauseDraft(
      id: id,
      fieldKey: '',
      operator: 'raw',
      value: '',
      negated: negated,
      originalExpression: expression,
    );
  }

  BusinessRuleExpression toExpression(List<ConditionActionFieldChoice> fields) {
    if (originalExpression != null) {
      if (negated) {
        return BusinessRuleCallExpression(
          BusinessRuleOperator.not,
          [originalExpression!],
        );
      }
      return originalExpression!;
    }
    if (groupOperator != null) {
      if (children.length < 2) {
        throw const FormatException('A nested condition group needs at least two clauses.');
      }
      final nested = BusinessRuleCallExpression(
        groupOperator == 'or' ? BusinessRuleOperator.or : BusinessRuleOperator.and,
        children.map((child) => child.toExpression(fields)),
      );
      return negated
          ? BusinessRuleCallExpression(BusinessRuleOperator.not, [nested])
          : nested;
    }
    final field = fields.firstWhereOrNull((candidate) => candidate.key == fieldKey);
    if (field == null) throw const FormatException('Choose a condition field.');
    final reference = BusinessRuleFieldExpression(field.reference);
    final op = switch (operator) {
      'neq' => BusinessRuleOperator.notEqual,
      'gt' => BusinessRuleOperator.greaterThan,
      'gte' => BusinessRuleOperator.greaterThanOrEqual,
      'lt' => BusinessRuleOperator.lessThan,
      'lte' => BusinessRuleOperator.lessThanOrEqual,
      'contains' => BusinessRuleOperator.contains,
      'isNull' => BusinessRuleOperator.isNull,
      _ => BusinessRuleOperator.equal,
    };
    BusinessRuleExpression expression = op == BusinessRuleOperator.isNull
        ? BusinessRuleCallExpression(op, [reference])
        : BusinessRuleCallExpression(op, [
            reference,
            BusinessRuleLiteralExpression(
              field.field.valueType,
              _parseConditionValue(field.field.valueType, value),
            ),
          ]);
    if (negated) {
      expression = BusinessRuleCallExpression(BusinessRuleOperator.not, [expression]);
    }
    return expression;
  }

  Object _parseConditionValue(BusinessRuleValueType type, String source) => switch (type) {
    BusinessRuleValueType.boolean => source == 'true',
    BusinessRuleValueType.integer => int.tryParse(source) ?? (throw const FormatException('Enter an integer value.')),
    BusinessRuleValueType.decimal => double.tryParse(source) ?? (throw const FormatException('Enter a number value.')),
    _ => source,
  };
}

extension _FirstOrNull<T> on Iterable<T> {
  T? get firstOrNull => isEmpty ? null : first;

  T? firstWhereOrNull(bool Function(T value) test) {
    for (final value in this) {
      if (test(value)) return value;
    }
    return null;
  }
}
