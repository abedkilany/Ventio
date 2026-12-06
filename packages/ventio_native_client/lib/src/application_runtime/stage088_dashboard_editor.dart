import 'package:flutter/material.dart';

import 'stage088_dashboard_layout.dart';

/// A component that the current caller has resolved and authorized for this
/// editor session. The editor accepts references only; it never queries data.
class Stage088DashboardEditorComponent {
  const Stage088DashboardEditorComponent({
    required this.id,
    required this.title,
    required this.kind,
    required this.componentId,
  });

  final String id;
  final String title;
  final Stage088DashboardCardKind kind;
  final String componentId;

  bool get isValid =>
      RegExp(r'^[a-z][a-z0-9_-]{0,63}$').hasMatch(id) &&
      RegExp(r'^[a-z][a-z0-9_-]{0,63}$').hasMatch(componentId) &&
      title.trim().isNotEmpty &&
      title.length <= 120;
}

/// Edits a bounded dashboard layout using only references supplied by the
/// authorized application-builder caller. Persistence, package export/import,
/// and reauthorization remain the caller's responsibility.
class Stage088DashboardEditor extends StatefulWidget {
  Stage088DashboardEditor({
    super.key,
    required this.initial,
    required List<Stage088DashboardEditorComponent> components,
    required this.onSave,
  }) : components = List.unmodifiable(components);

  final Stage088DashboardLayout initial;
  final List<Stage088DashboardEditorComponent> components;
  final Future<void> Function(Stage088DashboardLayout layout) onSave;

  @override
  State<Stage088DashboardEditor> createState() =>
      _Stage088DashboardEditorState();
}

class _Stage088DashboardEditorState extends State<Stage088DashboardEditor> {
  late final TextEditingController _title;
  late List<Stage088DashboardCardLayout> _cards;
  String? _selectedComponentId;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _title = TextEditingController(text: widget.initial.title);
    _cards = List.of(widget.initial.cards);
    if (widget.components.isNotEmpty) {
      _selectedComponentId = widget.components.first.id;
    }
  }

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  List<Stage088DashboardEditorComponent> get _available =>
      widget.components.where((component) => component.isValid).toList();

  Stage088DashboardEditorComponent? _componentFor(
    Stage088DashboardCardLayout card,
  ) {
    final matches = _available.where((component) =>
        component.componentId == card.componentId &&
        component.kind == card.kind);
    return matches.length == 1 ? matches.single : null;
  }

  bool get _allCurrentCardsAvailable =>
      _cards.every((card) => _componentFor(card) != null);

  Stage088DashboardLayout? get _draft {
    final value = Stage088DashboardLayout(
      id: widget.initial.id,
      title: _title.text.trim(),
      cards: _cards,
      filters: widget.initial.filters,
      filterBindings: widget.initial.filterBindings,
    );
    return value.isValid ? value : null;
  }

  void _addSelected() {
    if (_cards.length >= stage088DashboardMaxCards) return;
    final available = _available
        .where((component) => !_cards.any((card) =>
            card.kind == component.kind &&
            card.componentId == component.componentId))
        .toList(growable: false);
    final selected = available.where(
      (component) => component.id == _selectedComponentId,
    );
    final component = selected.length == 1
        ? selected.single
        : available.isEmpty
            ? null
            : available.first;
    if (component == null ||
        _cards.any((card) =>
            card.kind == component.kind &&
            card.componentId == component.componentId)) return;
    setState(() {
      var suffix = 1;
      while (_cards.any((card) => card.id == 'dashboard_card_$suffix')) {
        suffix++;
      }
      _cards = _reflow([
        ..._cards,
        Stage088DashboardCardLayout(
          id: 'dashboard_card_$suffix',
          kind: component.kind,
          componentId: component.componentId,
          column: 0,
          row: 0,
          columnSpan: 6,
          rowSpan: 2,
        ),
      ]);
      _error = null;
    });
  }

  void _remove(int index) => setState(() {
        _cards = _reflow([
          for (var i = 0; i < _cards.length; i++)
            if (i != index) _cards[i],
        ]);
        _error = null;
      });

  void _move(int index, int offset) {
    final target = index + offset;
    if (target < 0 || target >= _cards.length) return;
    setState(() {
      final cards = List<Stage088DashboardCardLayout>.of(_cards);
      final moved = cards.removeAt(index);
      cards.insert(target, moved);
      _cards = _reflow(cards);
      _error = null;
    });
  }

  List<Stage088DashboardCardLayout> _reflow(
    List<Stage088DashboardCardLayout> cards,
  ) => [
        for (var index = 0; index < cards.length; index++)
          Stage088DashboardCardLayout(
            id: cards[index].id,
            kind: cards[index].kind,
            componentId: cards[index].componentId,
            column: index.isEven ? 0 : 6,
            row: index ~/ 2 * 2,
            columnSpan: 6,
            rowSpan: 2,
          ),
      ];

  Future<void> _save() async {
    final draft = _draft;
    if (draft == null || !_allCurrentCardsAvailable || _saving) {
      setState(() => _error = 'The dashboard layout is unavailable.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      // The owning page must reauthorize installed components and current
      // user/scope before it persists or exports this portable layout.
      await widget.onSave(draft);
    } on Object {
      if (mounted) setState(() => _error = 'The dashboard could not be saved.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final available = _available
        .where((component) => !_cards.any((card) =>
            card.kind == component.kind &&
            card.componentId == component.componentId))
        .toList(growable: false);
    if (!widget.initial.isValid ||
        widget.components.length > stage088DashboardMaxCards * 4 ||
        widget.components.any((component) => !component.isValid) ||
        _available.length != widget.components.length ||
        _available.map((item) => item.id).toSet().length != _available.length) {
      return const Center(child: Text('Dashboard editor is unavailable.'));
    }
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        TextField(
          controller: _title,
          maxLength: 120,
          decoration: const InputDecoration(labelText: 'Dashboard title'),
          onChanged: (_) => setState(() => _error = null),
        ),
        if (!_allCurrentCardsAvailable)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: Text(
              'A saved card is no longer available under current access.',
            ),
          ),
        if (available.isNotEmpty && _cards.length < stage088DashboardMaxCards)
          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<String>(
                  value: available.any((item) => item.id == _selectedComponentId)
                      ? _selectedComponentId
                      : available.first.id,
                  decoration: const InputDecoration(labelText: 'Add a card'),
                  items: [
                    for (final component in available)
                      DropdownMenuItem(
                        value: component.id,
                        child: Text(component.title),
                      ),
                  ],
                  onChanged: (value) =>
                      setState(() => _selectedComponentId = value),
                ),
              ),
              IconButton(
                tooltip: 'Add card',
                onPressed: _addSelected,
                icon: const Icon(Icons.add),
              ),
            ],
          ),
        for (var index = 0; index < _cards.length; index++)
          Card(
            key: ValueKey('s088-editor-card-${_cards[index].id}'),
            child: ListTile(
              title: Text(_componentFor(_cards[index])?.title ?? 'Unavailable card'),
              subtitle: Text(_cards[index].kind.name),
              leading: const Icon(Icons.drag_indicator),
              trailing: Wrap(
                children: [
                  IconButton(
                    tooltip: 'Move up',
                    onPressed: index == 0 ? null : () => _move(index, -1),
                    icon: const Icon(Icons.arrow_upward),
                  ),
                  IconButton(
                    tooltip: 'Move down',
                    onPressed: index == _cards.length - 1
                        ? null
                        : () => _move(index, 1),
                    icon: const Icon(Icons.arrow_downward),
                  ),
                  IconButton(
                    tooltip: 'Remove card',
                    onPressed: () => _remove(index),
                    icon: const Icon(Icons.delete_outline),
                  ),
                ],
              ),
            ),
          ),
        if (_cards.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 16),
            child: Text('Add an authorized report, chart, or KPI card.'),
          ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(_error!),
          ),
        Align(
          alignment: Alignment.centerRight,
          child: FilledButton.icon(
            onPressed: _saving || _draft == null || !_allCurrentCardsAvailable
                ? null
                : _save,
            icon: _saving
                ? const SizedBox.square(
                    dimension: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.save_outlined),
            label: const Text('Save dashboard'),
          ),
        ),
      ],
    );
  }
}
