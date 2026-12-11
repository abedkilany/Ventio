import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_runtime/stage086_report_chart.dart';
import 'package:ventio_native_client/src/application_runtime/stage087_report_kpi.dart';
import 'package:ventio_native_client/src/application_runtime/stage088_dashboard_layout.dart';
import 'package:ventio_native_client/src/application_runtime/runtime_presentation_support.dart'
    show RuntimeReferenceKey, runtimeReferenceDisplayValue;
import 'package:ventio_native_client/src/platform/applications/local_sample_report_service.dart';

/// The already-authorized output of one S084 report execution.
///
/// The dashboard consumes report results; it does not query records or grant
/// access. Result identity and shape are checked before any values are shown.
class Stage088DashboardReportCard extends StatelessWidget {
  const Stage088DashboardReportCard({
    super.key,
    required this.resolvedPackage,
    required this.report,
    required this.result,
    this.referenceLabels = const {},
  });

  final ExtensionBundle resolvedPackage;
  final ReportDefinition report;
  final LocalSampleReportResult result;
  final Map<RuntimeReferenceKey, String> referenceLabels;

  bool get _valid =>
      result.moduleId == resolvedPackage.moduleId &&
      result.packageVersion == resolvedPackage.version &&
      result.reportId == report.id &&
      _matchesPackageReport &&
      result.rowCount >= 0 &&
      result.rowCount <= 1000 &&
      result.appliedFilters.length <= ReportDefinition.maxFilters &&
      result.appliedFilters.keys.every(report.filterFields.contains) &&
      (report.reportType == 'detail'
          ? report.detailFields.isNotEmpty &&
                report.detailFields.length <=
                    ReportDefinition.maxDetailFields &&
                report.aggregates.isEmpty &&
                report.groupBy == null &&
                _sourceFieldsValid &&
                result.groups.isEmpty &&
                result.rows.length == result.rowCount &&
                result.rows.length <= 1000 &&
                result.rows.every(
                  (row) =>
                      row.recordId.isNotEmpty &&
                      row.values.length == report.detailFields.length &&
                      row.values.keys.toSet().containsAll(report.detailFields),
                )
          : report.reportType == 'summary' &&
                report.aggregates.isNotEmpty &&
                report.aggregates.length <= ReportDefinition.maxAggregates &&
                report.aggregates
                        .map((aggregate) => aggregate.id)
                        .toSet()
                        .length ==
                    report.aggregates.length &&
                result.rows.isEmpty &&
                result.groups.length <= 1000 &&
                (result.rowCount != 0 || result.groups.isEmpty) &&
                result.groups.every(
                  (group) =>
                      group.aggregates.length == report.aggregates.length &&
                      group.aggregates.keys.toSet().containsAll(
                        report.aggregates.map((aggregate) => aggregate.id),
                      ),
                ) &&
                (report.groupBy != null || result.groups.length <= 1));

  bool get _sourceFieldsValid {
    final sourceTypes = resolvedPackage.docTypes
        .where((type) => type.name == report.docType)
        .toList(growable: false);
    if (sourceTypes.length != 1) return false;
    final fields = sourceTypes.single.fields.map((field) => field.name).toSet();
    return report.detailFields.every(fields.contains);
  }

  bool get _matchesPackageReport {
    final matches = resolvedPackage.reports
        .where((candidate) => candidate.id == report.id)
        .toList(growable: false);
    return matches.length == 1 &&
        jsonEncode(matches.single.toJson()) == jsonEncode(report.toJson());
  }

  @override
  Widget build(BuildContext context) {
    if (!_valid) {
      return const Card(
        child: Padding(
          padding: EdgeInsets.all(16),
          child: Text('Report data is unavailable.'),
        ),
      );
    }
    final sourceType = resolvedPackage.docTypes.where(
      (type) => type.name == report.docType,
    );
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                report.label,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              Text('${result.rowCount} rows'),
              const SizedBox(height: 8),
              if (result.groups.isEmpty && result.rows.isEmpty)
                const Text('No report data is available.'),
              if (result.groups.isNotEmpty)
                for (final group in result.groups.take(20))
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      sourceType.length == 1
                          ? _groupValue(context, sourceType.single, group.key)
                          : '—',
                    ),
                    subtitle: Text(
                      report.aggregates
                          .map(
                            (aggregate) =>
                                '${aggregate.label}: ${_display(group.aggregates[aggregate.id])}',
                          )
                          .join(' · '),
                    ),
                  ),
              if (report.reportType == 'detail' && sourceType.length == 1)
                for (final row in result.rows.take(20))
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      '${report.detailFields.first}: ${_detailValue(context, sourceType.single, row, report.detailFields.first)}',
                    ),
                    subtitle: Text(
                      report.detailFields
                          .skip(1)
                          .map(
                            (fieldName) =>
                                '$fieldName: ${_detailValue(context, sourceType.single, row, fieldName)}',
                          )
                          .join(' · '),
                    ),
                  ),
              if (result.groups.length > 20 || result.rows.length > 20)
                const Text('Showing the first 20 report rows.'),
            ],
          ),
        ),
      ),
    );
  }

  String _display(Object? value) => value?.toString() ?? '—';

  String _detailValue(
    BuildContext context,
    DocTypeDefinition source,
    LocalSampleReportRow row,
    String fieldName,
  ) {
    final matches = source.fields.where((field) => field.name == fieldName);
    if (matches.length != 1) return '—';
    final field = matches.single;
    final value = row.values[fieldName];
    return runtimeReferenceDisplayValue(
      context,
      field,
      value,
      moduleId: resolvedPackage.moduleId,
      labels: referenceLabels,
    );
  }

  String _groupValue(
    BuildContext context,
    DocTypeDefinition source,
    Object? value,
  ) {
    final groupBy = report.groupBy;
    if (groupBy == null) return _display(value);
    final matches = source.fields.where((field) => field.name == groupBy);
    if (matches.length != 1) return '—';
    return runtimeReferenceDisplayValue(
      context,
      matches.single,
      value,
      moduleId: resolvedPackage.moduleId,
      labels: referenceLabels,
    );
  }
}

/// One bounded dashboard filter control. Its values are data; the caller maps
/// changes to S084 parameter IDs and reruns the authorized report service.
class Stage088DashboardFilter {
  Stage088DashboardFilter({
    required this.id,
    required this.label,
    required this.initialValue,
    required List<Object> allowedValues,
    this.valueType,
  }) : allowedValues = List.unmodifiable(allowedValues);

  final String id;
  final String label;
  final Object initialValue;
  final List<Object> allowedValues;

  /// Canonical FieldDefinition type carried by the portable layout.
  final String? valueType;

  bool get isValid =>
      RegExp(r'^[a-z][a-z0-9_-]{0,63}$').hasMatch(id) &&
      label.trim().isNotEmpty &&
      label.length <= 120 &&
      allowedValues.isNotEmpty &&
      allowedValues.length <= 64 &&
      allowedValues.toSet().length == allowedValues.length &&
      allowedValues.contains(initialValue) &&
      allowedValues.every(_isScalar) &&
      (valueType == null ||
          {
            'text',
            'long_text',
            'enum',
            'integer',
            'decimal',
            'boolean',
            'date',
            'datetime',
          }.contains(valueType));
}

/// Maps a dashboard filter to a declared S084 report parameter on one card.
class Stage088DashboardFilterBinding {
  const Stage088DashboardFilterBinding({
    required this.filterId,
    required this.cardId,
    required this.parameterId,
  });

  final String filterId;
  final String cardId;
  final String parameterId;
}

/// The S084 report and its metadata identity used to validate dashboard
/// bindings. Runtime query execution still belongs to S084.
class Stage088DashboardDataSource {
  Stage088DashboardDataSource({
    required this.moduleId,
    required this.packageVersion,
    required this.report,
    required List<FieldDefinition> sourceFields,
  }) : sourceFields = List.unmodifiable(sourceFields);

  final String moduleId;
  final String packageVersion;
  final ReportDefinition report;
  final List<FieldDefinition> sourceFields;

  bool get isValid =>
      RegExp(r'^[a-z][a-z0-9_.-]{0,127}$').hasMatch(moduleId) &&
      packageVersion.trim().isNotEmpty &&
      packageVersion.length <= 64 &&
      (report.moduleId == null || report.moduleId == moduleId) &&
      sourceFields.map((field) => field.name).toSet().length ==
          sourceFields.length &&
      report.filterFields.every(
        (name) => sourceFields.any((field) => field.name == name),
      );
}

/// Responsive composition for previously resolved S084 reports, S086 charts,
/// and S087 KPI cards. Report execution and current authorization stay with
/// their producer services; filter changes are handed back to that caller.
class Stage088DashboardComposition extends StatefulWidget {
  Stage088DashboardComposition({
    super.key,
    required this.layout,
    required Map<String, Stage088DashboardDataSource> dataSources,
    required Map<String, Stage088DashboardReportCard> reports,
    required Map<String, Stage086ReportChart> charts,
    required Map<String, Stage087ReportKpiCard> kpis,
    this.filters = const [],
    this.filterBindings = const [],
    this.onFiltersChanged,
  }) : dataSources = Map.unmodifiable(dataSources),
       reports = Map.unmodifiable(reports),
       charts = Map.unmodifiable(charts),
       kpis = Map.unmodifiable(kpis);

  final Stage088DashboardLayout layout;

  /// Exact S084 report definitions backing each report/chart/KPI card ID.
  final Map<String, Stage088DashboardDataSource> dataSources;

  /// Keys are dashboard card IDs, not untrusted component expressions.
  final Map<String, Stage088DashboardReportCard> reports;
  final Map<String, Stage086ReportChart> charts;
  final Map<String, Stage087ReportKpiCard> kpis;
  final List<Stage088DashboardFilter> filters;
  final List<Stage088DashboardFilterBinding> filterBindings;

  /// Caller reruns each bound report through S084 and rebuilds the composition
  /// with fresh S086/S087 views. This widget never substitutes its own query.
  final Future<void> Function(Map<String, Map<String, Object>>)?
  onFiltersChanged;

  @override
  State<Stage088DashboardComposition> createState() =>
      _Stage088DashboardCompositionState();
}

class _Stage088DashboardCompositionState
    extends State<Stage088DashboardComposition> {
  late Map<String, Object> _filterValues;
  bool _refreshing = false;
  bool _refreshFailed = false;
  int _refreshGeneration = 0;

  @override
  void initState() {
    super.initState();
    _filterValues = {
      for (final filter in widget.filters) filter.id: filter.initialValue,
    };
  }

  @override
  void didUpdateWidget(covariant Stage088DashboardComposition oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Keep the selected shared filters when a caller rebuilds the dashboard
    // with newly authorized report results. Drop only removed or no-longer
    // permitted values.
    final filtersById = {
      for (final filter in widget.filters) filter.id: filter,
    };
    _filterValues = {
      for (final filter in widget.filters)
        filter.id: filter.allowedValues.contains(_filterValues[filter.id])
            ? _filterValues[filter.id]!
            : filter.initialValue,
    };
    if (oldWidget.filters
        .map((filter) => filter.id)
        .toSet()
        .difference(filtersById.keys.toSet())
        .isNotEmpty) {
      _refreshGeneration++;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_isConfigurationValid) {
      return const Center(child: Text('Dashboard is unavailable.'));
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final cards = widget.layout.cards;
        final narrow = constraints.maxWidth < 640;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(
                widget.layout.title,
                style: Theme.of(context).textTheme.headlineSmall,
              ),
            ),
            if (widget.filters.isNotEmpty)
              Wrap(
                spacing: 12,
                runSpacing: 8,
                children: [
                  for (final filter in widget.filters)
                    SizedBox(
                      width: narrow ? constraints.maxWidth : 240,
                      child: DropdownButtonFormField<Object>(
                        key: ValueKey('s088-filter-${filter.id}'),
                        initialValue: _filterValues[filter.id],
                        decoration: InputDecoration(labelText: filter.label),
                        items: [
                          for (final value in filter.allowedValues)
                            DropdownMenuItem<Object>(
                              value: value,
                              child: Text(value.toString()),
                            ),
                        ],
                        onChanged: (value) {
                          if (value == null) return;
                          setState(() => _filterValues[filter.id] = value);
                          _refreshForFilters();
                        },
                      ),
                    ),
                ],
              ),
            if (widget.filters.isNotEmpty) const SizedBox(height: 12),
            if (_refreshing) const LinearProgressIndicator(),
            if (_refreshFailed)
              const Padding(
                padding: EdgeInsets.only(bottom: 12),
                child: Text('Dashboard data could not be refreshed.'),
              ),
            // Never leave last-scope or stale card values visible while the
            // S084 caller refreshes/rechecks access, or after that refresh
            // fails. The next authorized parent rebuild supplies new cards.
            if (_refreshing || _refreshFailed)
              const SizedBox.shrink()
            else if (narrow)
              Column(
                children: [
                  for (final card in cards)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: SizedBox(
                        width: double.infinity,
                        child: _card(card),
                      ),
                    ),
                ],
              )
            else
              CustomMultiChildLayout(
                delegate: _Stage088DashboardGridDelegate(cards),
                children: [
                  for (final card in cards)
                    LayoutId(id: card.id, child: _card(card)),
                ],
              ),
          ],
        );
      },
    );
  }

  bool get _isConfigurationValid {
    if (!widget.layout.isValid ||
        widget.filters.length > 10 ||
        widget.filters.any((filter) => !filter.isValid) ||
        widget.filters.map((filter) => filter.id).toSet().length !=
            widget.filters.length ||
        widget.filterBindings.length > 64) {
      return false;
    }
    if (widget.filters.isNotEmpty && widget.onFiltersChanged == null) {
      return false;
    }
    final cardsById = {for (final card in widget.layout.cards) card.id: card};
    final filtersById = {
      for (final filter in widget.filters) filter.id: filter,
    };
    final bindingKeys = <String>{};
    final parameterTargets = <String>{};
    for (final binding in widget.filterBindings) {
      final filter = filtersById[binding.filterId];
      final card = cardsById[binding.cardId];
      if (filter == null ||
          card == null ||
          !RegExp(r'^[a-z][a-z0-9_-]{0,63}$').hasMatch(binding.parameterId) ||
          !bindingKeys.add('${binding.filterId}:${binding.cardId}') ||
          !parameterTargets.add('${binding.cardId}:${binding.parameterId}')) {
        return false;
      }
      final source = widget.dataSources[card.id];
      final component = switch (card.kind) {
        Stage088DashboardCardKind.report => widget.reports[card.id]?.report,
        Stage088DashboardCardKind.chart => widget.charts[card.id]?.definition,
        Stage088DashboardCardKind.kpi => widget.kpis[card.id]?.definition,
      };
      if (source == null ||
          !source.isValid ||
          component == null ||
          !_componentUsesSource(card.kind, component, source) ||
          !_sourceDeclaresParameter(source, binding.parameterId) ||
          !_filterMatchesParameterType(filter, source, binding.parameterId) ||
          (!(_refreshing || _refreshFailed) &&
              !_componentReportsFilterValue(
                card,
                binding.parameterId,
                _filterValues[filter.id],
              ))) {
        return false;
      }
    }
    return widget.filters.every(
      (filter) =>
          widget.filterBindings.any((binding) => binding.filterId == filter.id),
    );
  }

  /// A completed S084 result is usable only when it reflects the dashboard's
  /// currently selected value. This prevents a successful callback that races
  /// a parent rebuild from briefly making prior-filter values visible again.
  bool _componentReportsFilterValue(
    Stage088DashboardCardLayout card,
    String parameterId,
    Object? selectedValue,
  ) {
    final source = widget.dataSources[card.id];
    if (source == null || !source.isValid) return false;
    final parameters = source.report.parameters.where(
      (parameter) => parameter.id == parameterId,
    );
    final fieldName = source.report.parameters.isEmpty
        ? parameterId
        : parameters.length == 1
        ? parameters.single.field
        : null;
    if (fieldName == null) return false;
    final result = switch (card.kind) {
      Stage088DashboardCardKind.report => widget.reports[card.id]?.result,
      Stage088DashboardCardKind.chart => widget.charts[card.id]?.result,
      Stage088DashboardCardKind.kpi => widget.kpis[card.id]?.run.result,
    };
    return result != null &&
        selectedValue != null &&
        result.appliedFilters[fieldName] == selectedValue;
  }

  Future<void> _refreshForFilters() async {
    final refresh = widget.onFiltersChanged;
    if (refresh == null) return;
    final generation = ++_refreshGeneration;
    setState(() {
      _refreshing = true;
      _refreshFailed = false;
    });
    try {
      await refresh(_boundFilterValues);
      if (!mounted || generation != _refreshGeneration) return;
      setState(() => _refreshing = false);
    } catch (_) {
      if (!mounted || generation != _refreshGeneration) return;
      setState(() {
        _refreshing = false;
        _refreshFailed = true;
      });
    }
  }

  bool _sourceDeclaresParameter(
    Stage088DashboardDataSource source,
    String parameterId,
  ) {
    if (source.report.parameters.isEmpty) {
      return source.report.filterFields.contains(parameterId);
    }
    return source.report.parameters.any(
      (parameter) => parameter.id == parameterId,
    );
  }

  bool _filterMatchesParameterType(
    Stage088DashboardFilter filter,
    Stage088DashboardDataSource source,
    String parameterId,
  ) {
    final report = source.report;
    final parameters = report.parameters.where(
      (parameter) => parameter.id == parameterId,
    );
    final fieldName = report.parameters.isEmpty
        ? parameterId
        : parameters.length == 1
        ? parameters.single.field
        : null;
    if (fieldName == null) return false;
    final fields = source.sourceFields
        .where((field) => field.name == fieldName)
        .toList(growable: false);
    return fields.length == 1 &&
        (filter.valueType == null || fields.single.type == filter.valueType) &&
        filter.allowedValues.every(
          (value) => fields.single.validate(value) == null,
        );
  }

  bool _componentUsesSource(
    Stage088DashboardCardKind kind,
    Object component,
    Stage088DashboardDataSource dataSource,
  ) => switch ((kind, component)) {
    (Stage088DashboardCardKind.report, ReportDefinition report) =>
      report.id == dataSource.report.id &&
          jsonEncode(report.toJson()) == jsonEncode(dataSource.report.toJson()),
    (Stage088DashboardCardKind.chart, Stage086ReportChartDefinition chart) =>
      chart.reportId == dataSource.report.id &&
          chart.moduleId == dataSource.moduleId &&
          chart.packageVersion == dataSource.packageVersion &&
          dataSource.report.reportType == 'summary' &&
          dataSource.report.groupBy != null &&
          dataSource.report.aggregates.any(
            (aggregate) => aggregate.id == chart.aggregateId,
          ),
    (Stage088DashboardCardKind.kpi, Stage087ReportKpiDefinition kpi) =>
      kpi.reportId == dataSource.report.id &&
          kpi.moduleId == dataSource.moduleId &&
          kpi.packageVersion == dataSource.packageVersion &&
          kpi.isValid &&
          dataSource.report.reportType == 'summary' &&
          dataSource.report.groupBy == null &&
          dataSource.report.aggregates
              .map((aggregate) => aggregate.id)
              .toSet()
              .containsAll({
                kpi.aggregateId,
                if (kpi.denominatorAggregateId != null)
                  kpi.denominatorAggregateId!,
                if (kpi.comparisonAggregateId != null)
                  kpi.comparisonAggregateId!,
              }),
    _ => false,
  };

  Map<String, Map<String, Object>> get _boundFilterValues {
    final mapped = <String, Map<String, Object>>{};
    for (final binding in widget.filterBindings) {
      final value = _filterValues[binding.filterId];
      if (value == null) continue;
      mapped.putIfAbsent(binding.cardId, () => {})[binding.parameterId] = value;
    }
    return Map.unmodifiable({
      for (final entry in mapped.entries)
        entry.key: Map<String, Object>.unmodifiable(entry.value),
    });
  }

  Widget _card(Stage088DashboardCardLayout layout) {
    final component = switch (layout.kind) {
      Stage088DashboardCardKind.report => widget.reports[layout.id],
      Stage088DashboardCardKind.chart => widget.charts[layout.id],
      Stage088DashboardCardKind.kpi => widget.kpis[layout.id],
    };
    final componentId = switch (component) {
      Stage088DashboardReportCard value => value.report.id,
      Stage086ReportChart value => value.definition.id,
      Stage087ReportKpiCard value => value.definition.id,
      _ => null,
    };
    if (component == null || componentId != layout.componentId) {
      return const Card(
        child: Padding(
          padding: EdgeInsets.all(16),
          child: Text('Dashboard card is unavailable.'),
        ),
      );
    }
    return component;
  }
}

class _Stage088DashboardGridDelegate extends MultiChildLayoutDelegate {
  _Stage088DashboardGridDelegate(this.cards);

  final List<Stage088DashboardCardLayout> cards;
  static const double _rowHeight = 264;

  @override
  void performLayout(Size size) {
    final columnWidth = size.width / stage088DashboardMaxColumns;
    for (final card in cards) {
      final width = columnWidth * card.columnSpan;
      final height = _rowHeight * card.rowSpan;
      layoutChild(
        card.id,
        BoxConstraints.tightFor(width: width, height: height),
      );
      positionChild(
        card.id,
        Offset(columnWidth * card.column, _rowHeight * card.row),
      );
    }
  }

  @override
  Size getSize(BoxConstraints constraints) {
    final width = constraints.maxWidth.isFinite ? constraints.maxWidth : 0.0;
    final endRow = cards.fold<int>(
      0,
      (maxRow, card) =>
          (card.row + card.rowSpan > maxRow) ? card.row + card.rowSpan : maxRow,
    );
    return constraints.constrain(Size(width, _rowHeight * endRow));
  }

  @override
  bool shouldRelayout(covariant _Stage088DashboardGridDelegate oldDelegate) =>
      oldDelegate.cards != cards;
}

bool _isScalar(Object value) =>
    value is String ||
    value is bool ||
    value is int ||
    value is double && value.isFinite;
