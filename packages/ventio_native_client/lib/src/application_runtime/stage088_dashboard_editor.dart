import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:ventio_core/ventio_core.dart';
import 'stage087_report_kpi.dart';

import 'stage088_dashboard_layout.dart';

/// A component that the current caller has resolved and authorized for this
/// editor session. The editor accepts references only; it never queries data.
class Stage088DashboardEditorComponent {
  const Stage088DashboardEditorComponent({
    required this.id,
    required this.title,
    required this.kind,
    required this.componentId,
    this.parameters = const [],
  });

  final String id;
  final String title;
  final Stage088DashboardCardKind kind;
  final String componentId;
  final List<Stage088DashboardEditorParameter> parameters;

  bool get isValid =>
      RegExp(r'^[a-z][a-z0-9_-]{0,63}$').hasMatch(id) &&
      RegExp(r'^[a-z][a-z0-9_-]{0,63}$').hasMatch(componentId) &&
      title.trim().isNotEmpty &&
      title.length <= 120 &&
      parameters.map((parameter) => parameter.id).toSet().length ==
          parameters.length;
}

class Stage088DashboardEditorParameter {
  const Stage088DashboardEditorParameter({
    required this.id,
    required this.label,
    required this.field,
    this.required = false,
  });

  final String id;
  final String label;
  final FieldDefinition field;
  final bool required;

  bool get isValid =>
      RegExp(r'^[a-z][a-z0-9_-]{0,63}$').hasMatch(id) &&
      label.trim().isNotEmpty &&
      label.length <= 120 &&
      field.type != 'table' &&
      field.type != 'currency' &&
      field.type != 'reference';
}

typedef _Stage088ParameterTarget = ({
  Stage088DashboardCardLayout card,
  Stage088DashboardEditorComponent component,
  Stage088DashboardEditorParameter parameter,
});

class Stage088DashboardEditorCatalog {
  Stage088DashboardEditorCatalog({
    required List<Stage088DashboardEditorComponent> components,
    required Map<String, Stage087ReportKpiDefinition> kpis,
  }) : components = List.unmodifiable(components),
       kpis = Map.unmodifiable(kpis);

  final List<Stage088DashboardEditorComponent> components;
  final Map<String, Stage087ReportKpiDefinition> kpis;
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

  /// Resolves all package-backed card choices from the current bundle. KPI
  /// choices are built with the existing S087 model and remain portable as
  /// stable references in the layout.
  static Stage088DashboardEditorCatalog catalogForPackage(
    ExtensionBundle bundle,
  ) {
    final components = <Stage088DashboardEditorComponent>[];
    final kpis = <String, Stage087ReportKpiDefinition>{};
    final allChartIds = bundle.reports
        .expand((report) => report.charts)
        .map((chart) => chart.id)
        .toList(growable: false);
    var reportOrdinal = 0;
    var chartOrdinal = 0;
    for (final report in bundle.reports) {
      final sourceTypes = bundle.docTypes
          .where((type) => type.name == report.docType)
          .toList(growable: false);
      if (sourceTypes.length != 1) continue;
      final source = sourceTypes.single;
      final parameters = <Stage088DashboardEditorParameter>[];
      if (report.parameters.isNotEmpty) {
        for (final parameter in report.parameters) {
          final matches = source.fields
              .where((field) => field.name == parameter.field)
              .toList(growable: false);
          if (matches.length == 1) {
            parameters.add(
              Stage088DashboardEditorParameter(
                id: parameter.id,
                label: matches.single.label,
                field: matches.single,
                required: parameter.required,
              ),
            );
          }
        }
      } else {
        for (final name in report.filterFields) {
          final matches = source.fields
              .where((field) => field.name == name)
              .toList(growable: false);
          if (matches.length == 1) {
            parameters.add(
              Stage088DashboardEditorParameter(
                id: name,
                label: matches.single.label,
                field: matches.single,
              ),
            );
          }
        }
      }
      components.add(
        Stage088DashboardEditorComponent(
          id: 'report_${reportOrdinal++}',
          title: report.label,
          kind: Stage088DashboardCardKind.report,
          componentId: report.id,
          parameters: parameters,
        ),
      );
      for (final chart in report.charts) {
        if (allChartIds.where((id) => id == chart.id).length != 1) continue;
        components.add(
          Stage088DashboardEditorComponent(
            id: 'chart_${chartOrdinal++}',
            title: chart.title,
            kind: Stage088DashboardCardKind.chart,
            componentId: chart.id,
            parameters: parameters,
          ),
        );
      }
      // S087 requires one ungrouped result and exactly the declared
      // base aggregates. Do not offer unsupported report shapes.
      if (report.reportType != 'summary' ||
          report.groupBy != null ||
          report.calculatedColumns.isNotEmpty) {
        continue;
      }
      final supported = report.aggregates.where(
        (aggregate) => const {'count', 'sum'}.contains(aggregate.operation),
      );
      for (final numerator in supported) {
        final numberId = _stableKpiId(bundle, report, source, numerator.id);
        final number = Stage087ReportKpiDefinition(
          id: numberId,
          moduleId: bundle.moduleId,
          packageVersion: bundle.version,
          reportId: report.id,
          title: '${report.label} · ${numerator.label}'.substring(
            0,
            ('${report.label} · ${numerator.label}').length > 120
                ? 120
                : ('${report.label} · ${numerator.label}').length,
          ),
          aggregateId: numerator.id,
          format: Stage087MetricFormat.number,
        );
        if (number.isValid) {
          kpis[numberId] = number;
          components.add(
            Stage088DashboardEditorComponent(
              id: numberId,
              title: number.title,
              kind: Stage088DashboardCardKind.kpi,
              componentId: number.id,
              parameters: parameters,
            ),
          );
        }
        for (final denominator in supported) {
          if (denominator.id == numerator.id) continue;
          final percentId = _stableKpiId(
            bundle,
            report,
            source,
            numerator.id,
            denominator.id,
          );
          final label =
              '${report.label} · ${numerator.label} / ${denominator.label}';
          final percent = Stage087ReportKpiDefinition(
            id: percentId,
            moduleId: bundle.moduleId,
            packageVersion: bundle.version,
            reportId: report.id,
            title: label.substring(0, label.length > 120 ? 120 : label.length),
            aggregateId: numerator.id,
            denominatorAggregateId: denominator.id,
            format: Stage087MetricFormat.percent,
          );
          if (!percent.isValid) continue;
          kpis[percentId] = percent;
          components.add(
            Stage088DashboardEditorComponent(
              id: percentId,
              title: percent.title,
              kind: Stage088DashboardCardKind.kpi,
              componentId: percentId,
              parameters: parameters,
            ),
          );
        }
      }
    }
    return Stage088DashboardEditorCatalog(components: components, kpis: kpis);
  }

  // A saved KPI is bound to its exact semantic definition, never its ordinal.
  // Reordering reports preserves identity; incompatible definitions and
  // historical ordinal IDs fail closed rather than silently rebind.
  static String _stableKpiId(
    ExtensionBundle bundle,
    ReportDefinition report,
    DocTypeDefinition source,
    String numeratorId, [
    String? denominatorId,
  ]) {
    final schema = bundle.docTypeJson.singleWhere(
      (definition) => definition['name'] == source.name,
    );
    final digest = sha256
        .convert(
          utf8.encode(
            canonicalJson({
              'moduleId': bundle.moduleId,
              'report': report.toJson(),
              'source': schema,
              'dependencyVersions': bundle.dependencyVersions,
              'numerator': numeratorId,
              'denominator': denominatorId,
            }),
          ),
        )
        .toString();
    return 'kpi_${digest.substring(0, 60)}';
  }

  /// Shared by the UI and trusted package save/import boundaries. All
  /// component identities are resolved by kind, and parameter bindings are
  /// checked against the current typed parameter catalog.
  static bool validateLayout(
    Stage088DashboardLayout layout,
    List<Stage088DashboardEditorComponent> components,
  ) {
    if (!layout.isValid ||
        components.any(
          (component) =>
              !component.isValid ||
              component.parameters.any((parameter) => !parameter.isValid),
        ) ||
        components.map((component) => component.id).toSet().length !=
            components.length) {
      return false;
    }
    try {
      layout.encode();
    } on Object {
      return false;
    }
    final componentFor = <String, Stage088DashboardEditorComponent>{};
    for (final card in layout.cards) {
      final matches = components.where(
        (component) =>
            component.kind == card.kind &&
            component.componentId == card.componentId,
      );
      if (matches.length != 1) return false;
      componentFor[card.id] = matches.single;
    }
    final filters = {
      for (final filter in layout.filters)
        if (filter['id'] is String) filter['id']! as String: filter,
    };
    final used = <String>{};
    for (final binding in layout.filterBindings) {
      final filterId = binding['filterId'];
      final cardId = binding['cardId'];
      final parameterId = binding['parameterId'];
      if (filterId is! String || cardId is! String || parameterId is! String) {
        return false;
      }
      final filter = filters[filterId];
      final component = componentFor[cardId];
      final parameters = component?.parameters
          .where((parameter) => parameter.id == parameterId)
          .toList(growable: false);
      if (filter == null || component == null || parameters?.length != 1) {
        return false;
      }
      final parameter = parameters!.single;
      final values = filter['allowedValues'];
      if (filter['valueType'] != parameter.field.type ||
          values is! List ||
          values.any((value) => parameter.field.validate(value) != null) ||
          parameter.field.validate(filter['initialValue']) != null) {
        return false;
      }
      used.add(filterId);
    }
    if (!used.containsAll(filters.keys)) return false;
    for (final card in layout.cards) {
      final component = componentFor[card.id]!;
      final boundIds = layout.filterBindings
          .where((binding) => binding['cardId'] == card.id)
          .map((binding) => binding['parameterId'])
          .whereType<String>()
          .toSet();
      if (component.parameters.any(
        (parameter) => parameter.required && !boundIds.contains(parameter.id),
      )) {
        return false;
      }
    }
    return true;
  }

  @override
  State<Stage088DashboardEditor> createState() =>
      _Stage088DashboardEditorState();
}

class _Stage088DashboardEditorState extends State<Stage088DashboardEditor> {
  late final TextEditingController _title;
  late List<Stage088DashboardCardLayout> _cards;
  late List<Map<String, Object?>> _filters;
  late List<Map<String, Object?>> _filterBindings;
  String? _selectedComponentId;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _title = TextEditingController(text: widget.initial.title);
    _cards = List.of(widget.initial.cards);
    _filters = _upgradeLegacyFilterTypes(widget.initial);
    _filterBindings = [
      for (final item in widget.initial.filterBindings) Map.of(item),
    ];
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
    final matches = _available.where(
      (component) =>
          component.componentId == card.componentId &&
          component.kind == card.kind,
    );
    return matches.length == 1 ? matches.single : null;
  }

  bool get _allCurrentCardsAvailable =>
      _cards.every((card) => _componentFor(card) != null);

  List<_Stage088ParameterTarget> get _parameterTargets => [
    for (final card in _cards)
      if (_componentFor(card) case final component?)
        for (final parameter in component.parameters)
          if (parameter.isValid)
            (card: card, component: component, parameter: parameter),
  ];

  List<Map<String, Object?>> _upgradeLegacyFilterTypes(
    Stage088DashboardLayout layout,
  ) => [for (final source in layout.filters) _legacyFilterType(source, layout)];

  Map<String, Object?> _legacyFilterType(
    Map<String, Object?> source,
    Stage088DashboardLayout layout,
  ) {
    final filter = Map<String, Object?>.of(source);
    if (filter['valueType'] is String) return filter;
    final filterId = filter['id'];
    final types = <String>{};
    for (final binding in layout.filterBindings.where(
      (item) => item['filterId'] == filterId,
    )) {
      final card = layout.cards.where((item) => item.id == binding['cardId']);
      if (card.length != 1) continue;
      final component = _componentFor(card.single);
      final parameters = component?.parameters.where(
        (item) => item.id == binding['parameterId'],
      );
      if (parameters != null && parameters.length == 1) {
        types.add(parameters.single.field.type);
      }
    }
    if (types.length == 1) filter['valueType'] = types.single;
    return filter;
  }

  String _targetKey(_Stage088ParameterTarget target) =>
      '${target.card.id}:${target.parameter.id}';

  Object? _parseFilterValue(String type, String raw) {
    final value = raw.trim();
    if (value.isEmpty) return null;
    return switch (type) {
      'integer' => int.tryParse(value),
      'decimal' => double.tryParse(value),
      'boolean' =>
        value == 'true'
            ? true
            : value == 'false'
            ? false
            : null,
      'text' || 'long_text' || 'enum' || 'date' || 'datetime' => value,
      _ => null,
    };
  }

  String _newFilterId() {
    var suffix = 1;
    while (_filters.any(
      (filter) => filter['id'] == 'dashboard_filter_$suffix',
    )) {
      suffix++;
    }
    return 'dashboard_filter_$suffix';
  }

  Future<void> _authorFilter() async {
    if (_filters.length >= 10 || _parameterTargets.isEmpty) return;
    final targets = _parameterTargets;
    final draft = await showDialog<Map<String, String>>(
      context: context,
      builder: (_) => _Stage088AddFilterDialog(targets: targets),
    );
    if (draft == null || !mounted) return;
    final matches = targets.where(
      (target) => _targetKey(target) == draft['targetKey'],
    );
    if (matches.length != 1) return;
    final target = matches.single;
    final field = target.parameter.field;
    final parsed = draft['allowed']!
        .split(',')
        .map((raw) => _parseFilterValue(field.type, raw))
        .toList(growable: false);
    final initial = _parseFilterValue(field.type, draft['default']!);
    if (draft['label']!.trim().isEmpty ||
        parsed.isEmpty ||
        parsed.length > 64 ||
        parsed.any((value) => value == null || field.validate(value) != null) ||
        parsed.toSet().length != parsed.length ||
        initial == null ||
        field.validate(initial) != null ||
        !parsed.contains(initial)) {
      setState(
        () => _error = 'Filter values do not match the declared report field.',
      );
      return;
    }
    setState(() {
      final id = _newFilterId();
      _filters.add({
        'id': id,
        'label': draft['label']!.trim(),
        'valueType': field.type,
        'initialValue': initial,
        'allowedValues': parsed,
      });
      _filterBindings.add({
        'filterId': id,
        'cardId': target.card.id,
        'parameterId': target.parameter.id,
      });
      _error = null;
    });
  }

  Future<void> _bindExistingFilter() async {
    if (_filters.isEmpty || _filterBindings.length >= 64) return;
    final targets = _parameterTargets
        .where(
          (target) => !_filterBindings.any(
            (binding) =>
                binding['cardId'] == target.card.id &&
                binding['parameterId'] == target.parameter.id,
          ),
        )
        .toList(growable: false);
    if (targets.isEmpty) return;
    String filterId = _filters.first['id']! as String;
    String targetKey = _targetKey(targets.first);
    final selected = await showDialog<({String filterId, String targetKey})>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, refresh) => AlertDialog(
          title: const Text('Link a shared filter'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                initialValue: filterId,
                decoration: const InputDecoration(labelText: 'Filter'),
                items: [
                  for (final filter in _filters)
                    DropdownMenuItem(
                      value: filter['id']! as String,
                      child: Text(filter['label']! as String),
                    ),
                ],
                onChanged: (value) =>
                    refresh(() => filterId = value ?? filterId),
              ),
              DropdownButtonFormField<String>(
                initialValue: targetKey,
                decoration: const InputDecoration(
                  labelText: 'Report parameter',
                ),
                items: [
                  for (final target in targets)
                    DropdownMenuItem(
                      value: _targetKey(target),
                      child: Text(
                        '${target.component.title}: ${target.parameter.label}',
                      ),
                    ),
                ],
                onChanged: (value) =>
                    refresh(() => targetKey = value ?? targetKey),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, (
                filterId: filterId,
                targetKey: targetKey,
              )),
              child: const Text('Link filter'),
            ),
          ],
        ),
      ),
    );
    if (selected == null || !mounted) return;
    final filterMatches = _filters.where(
      (filter) => filter['id'] == selected.filterId,
    );
    final targetMatches = targets.where(
      (target) => _targetKey(target) == selected.targetKey,
    );
    if (filterMatches.length != 1 || targetMatches.length != 1) return;
    final filter = filterMatches.single;
    final target = targetMatches.single;
    final field = target.parameter.field;
    final filterValues = filter['allowedValues'];
    if (filter['valueType'] != field.type ||
        filterValues is! List ||
        filterValues.any((value) => field.validate(value) != null) ||
        field.validate(filter['initialValue']) != null) {
      setState(
        () =>
            _error = 'The shared filter type does not match this report field.',
      );
      return;
    }
    setState(() {
      _filterBindings.add({
        'filterId': selected.filterId,
        'cardId': target.card.id,
        'parameterId': target.parameter.id,
      });
      _error = null;
    });
  }

  void _removeFilter(String id) => setState(() {
    _filters.removeWhere((filter) => filter['id'] == id);
    _filterBindings.removeWhere((binding) => binding['filterId'] == id);
  });

  Stage088DashboardLayout? get _draft {
    final value = Stage088DashboardLayout(
      id: widget.initial.id,
      title: _title.text.trim(),
      cards: _cards,
      filters: _filters,
      filterBindings: _filterBindings,
    );
    if (!value.isValid) return null;
    try {
      value.encode();
      return value;
    } on Object {
      return null;
    }
  }

  void _addSelected() {
    if (_cards.length >= stage088DashboardMaxCards) return;
    final available = _available
        .where(
          (component) => !_cards.any(
            (card) =>
                card.kind == component.kind &&
                card.componentId == component.componentId,
          ),
        )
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
        _cards.any(
          (card) =>
              card.kind == component.kind &&
              card.componentId == component.componentId,
        )) {
      return;
      }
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
    if (draft == null ||
        !_allCurrentCardsAvailable ||
        _saving ||
        !Stage088DashboardEditor.validateLayout(draft, widget.components)) {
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
        .where(
          (component) => !_cards.any(
            (card) =>
                card.kind == component.kind &&
                card.componentId == component.componentId,
          ),
        )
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
                  initialValue:
                      available.any((item) => item.id == _selectedComponentId)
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
              title: Text(
                _componentFor(_cards[index])?.title ?? 'Unavailable card',
              ),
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
        if (_parameterTargets.isNotEmpty && _filters.length < 10)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: _authorFilter,
              icon: const Icon(Icons.filter_alt_outlined),
              label: const Text('Add shared filter'),
            ),
          ),
        if (_filters.isNotEmpty && _filterBindings.length < 64)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: _bindExistingFilter,
              icon: const Icon(Icons.link),
              label: const Text('Link filter to another card'),
            ),
          ),
        for (final filter in _filters)
          ListTile(
            leading: const Icon(Icons.filter_alt),
            title: Text(filter['label']! as String),
            subtitle: Text(
              '${filter['valueType']} · Default ${filter['initialValue']} · ${(_filterBindings.where((binding) => binding['filterId'] == filter['id'])).length} card(s)',
            ),
            trailing: IconButton(
              tooltip: 'Remove filter',
              onPressed: () => _removeFilter(filter['id']! as String),
              icon: const Icon(Icons.delete_outline),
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
            onPressed:
                _saving ||
                    _draft == null ||
                    !_allCurrentCardsAvailable ||
                    !Stage088DashboardEditor.validateLayout(
                      _draft!,
                      widget.components,
                    )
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

class _Stage088AddFilterDialog extends StatefulWidget {
  const _Stage088AddFilterDialog({required this.targets});

  final List<_Stage088ParameterTarget> targets;

  @override
  State<_Stage088AddFilterDialog> createState() =>
      _Stage088AddFilterDialogState();
}

class _Stage088AddFilterDialogState extends State<_Stage088AddFilterDialog> {
  late String _selectedTarget;
  late final TextEditingController _label;
  late final TextEditingController _allowed;
  late final TextEditingController _defaultValue;

  @override
  void initState() {
    super.initState();
    final first = widget.targets.first;
    _selectedTarget = _targetKey(first);
    _label = TextEditingController(text: first.parameter.label);
    _allowed = TextEditingController(
      text: first.parameter.field.enumValues.join(', '),
    );
    _defaultValue = TextEditingController(text: _defaultFor(first));
  }

  @override
  void dispose() {
    _label.dispose();
    _allowed.dispose();
    _defaultValue.dispose();
    super.dispose();
  }

  static String _defaultFor(_Stage088ParameterTarget target) =>
      target.parameter.field.defaultValue?.toString() ??
      (target.parameter.field.enumValues.isEmpty
          ? ''
          : target.parameter.field.enumValues.first);

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Add a shared filter'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          DropdownButtonFormField<String>(
            initialValue: _selectedTarget,
            decoration: const InputDecoration(labelText: 'Report parameter'),
            items: [
              for (final target in widget.targets)
                DropdownMenuItem(
                  value: _targetKey(target),
                  child: Text(
                    '${target.component.title}: ${target.parameter.label}',
                  ),
                ),
            ],
            onChanged: (value) {
              if (value == null) return;
              final target = widget.targets.firstWhere(
                (item) => _targetKey(item) == value,
              );
              setState(() {
                _selectedTarget = value;
                _label.text = target.parameter.label;
                _allowed.text = target.parameter.field.enumValues.join(', ');
                _defaultValue.text = _defaultFor(target);
              });
            },
          ),
          TextField(
            controller: _label,
            maxLength: 120,
            decoration: const InputDecoration(labelText: 'Filter label'),
          ),
          TextField(
            controller: _allowed,
            decoration: const InputDecoration(
              labelText: 'Allowed values (comma separated)',
            ),
          ),
          TextField(
            controller: _defaultValue,
            decoration: const InputDecoration(labelText: 'Default value'),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, {
          'targetKey': _selectedTarget,
          'label': _label.text,
          'allowed': _allowed.text,
          'default': _defaultValue.text,
        }),
        child: const Text('Add filter'),
      ),
    ],
  );
}

String _targetKey(_Stage088ParameterTarget target) =>
    '${target.card.id}:${target.parameter.id}';
