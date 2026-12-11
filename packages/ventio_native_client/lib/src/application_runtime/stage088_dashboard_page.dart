import 'package:flutter/material.dart';
import 'package:ventio_core/ventio_core.dart';

import '../application_manager/local_extension_store.dart';
import '../platform/applications/local_application_service.dart';
import 'stage088_dashboard_composition.dart';
import 'stage088_dashboard_layout.dart';
import 'stage086_report_chart.dart';
import 'stage087_report_kpi.dart';
import 'stage088_dashboard_editor.dart';
import 'runtime_presentation_support.dart';

/// Immutable async-result guard. A query result is only publishable while the
/// actor, module, scope, portable layout and request generation all match.
class Stage088DashboardRefreshTicket {
  const Stage088DashboardRefreshTicket({
    required this.session,
    required this.moduleId,
    required this.scope,
    required this.layoutSnapshot,
    required this.generation,
  });

  final Object session;
  final String moduleId;
  final RecordScope scope;
  final String layoutSnapshot;
  final int generation;

  bool matches({
    required Object? currentSession,
    required String currentModuleId,
    required RecordScope currentScope,
    required String currentLayoutSnapshot,
    required int currentGeneration,
  }) =>
      identical(session, currentSession) &&
      moduleId == currentModuleId &&
      scope.organizationId == currentScope.organizationId &&
      scope.companyId == currentScope.companyId &&
      scope.branchId == currentScope.branchId &&
      layoutSnapshot == currentLayoutSnapshot &&
      generation == currentGeneration;
}

class Stage088DashboardPage extends StatefulWidget {
  Stage088DashboardPage({
    required this.store,
    required this.moduleId,
    required this.scope,
    required this.layout,
    Map<String, Stage087ReportKpiDefinition> kpiDefinitions = const {},
    super.key,
  }) : kpiDefinitions = Map.unmodifiable(kpiDefinitions);

  final LocalExtensionStore store;
  final String moduleId;
  final RecordScope scope;
  final Stage088DashboardLayout layout;

  /// Caller supplies current, authorized S087 definitions. The page never
  /// builds a parallel KPI model or query engine.
  final Map<String, Stage087ReportKpiDefinition> kpiDefinitions;

  @override
  State<Stage088DashboardPage> createState() => _Stage088DashboardPageState();
}

class _Stage088DashboardPageState extends State<Stage088DashboardPage>
    with WidgetsBindingObserver {
  Map<String, Stage088DashboardReportCard> _cards = const {};
  Map<String, Stage086ReportChart> _chartCards = const {};
  Map<String, Stage088DashboardDataSource> _sources = const {};
  Map<String, Stage087ReportKpiCard> _kpiCards = const {};
  bool _loading = true;
  String? _error;
  int _generation = 0;
  Map<String, Map<String, Object>> _selectedFiltersByCard = const {};
  Object? _observedSession;
  bool _refreshScheduled = false;

  List<Stage088DashboardFilter> get _filters => [
    for (final raw in widget.layout.filters)
      Stage088DashboardFilter(
        id: raw['id']! as String,
        label: raw['label']! as String,
        initialValue: raw['initialValue']!,
        allowedValues: (raw['allowedValues']! as List).cast<Object>(),
        valueType: raw['valueType'] as String?,
      ),
  ];

  List<Stage088DashboardFilterBinding> get _filterBindings => [
    for (final raw in widget.layout.filterBindings)
      Stage088DashboardFilterBinding(
        filterId: raw['filterId']! as String,
        cardId: raw['cardId']! as String,
        parameterId: raw['parameterId']! as String,
      ),
  ];

  Map<String, Map<String, Object>> _normalizeFilterValues(
    Map<String, Map<String, Object>> preferred,
  ) {
    final filtersById = {for (final filter in _filters) filter.id: filter};
    final mapped = <String, Map<String, Object>>{};
    for (final binding in _filterBindings) {
      final filter = filtersById[binding.filterId];
      if (filter != null) {
        final current = preferred[binding.cardId]?[binding.parameterId];
        mapped.putIfAbsent(
          binding.cardId,
          () => {},
        )[binding.parameterId] = filter.allowedValues.contains(current)
            ? current!
            : filter.initialValue;
      }
    }
    return {
      for (final entry in mapped.entries)
        entry.key: Map<String, Object>.unmodifiable(entry.value),
    };
  }

  Map<String, Object?> _resolveReportFilters(
    ReportDefinition report,
    DocTypeDefinition docType,
    Map<String, Object?> supplied,
  ) => report.resolveParameterFilters(
    suppliedValues: supplied,
    sourceDocType: docType,
  );

  Map<String, Object?> _toParameterFilters(
    ReportDefinition report,
    Map<String, Object?> fieldFilters,
  ) {
    final mapped = <String, Object?>{};
    for (final entry in fieldFilters.entries) {
      final matches = report.parameters
          .where((parameter) => parameter.field == entry.key)
          .toList(growable: false);
      final key = report.parameters.isEmpty
          ? entry.key
          : matches.length == 1
          ? matches.single.id
          : report.parameters.any((parameter) => parameter.id == entry.key)
          ? entry.key
          : null;
      if (key == null) {
        throw const FormatException('Invalid KPI filter binding.');
      }
      mapped[key] = entry.value;
    }
    return Map.unmodifiable(mapped);
  }

  bool _sameFilters(
    Map<String, Object?> actual,
    Map<String, Object?> expected,
  ) =>
      actual.length == expected.length &&
      expected.entries.every((entry) => actual[entry.key] == entry.value);

  Map<String, Object?> _comparisonParameters(
    Stage087ReportKpiDefinition definition,
    ReportDefinition report,
    Map<String, Object> dashboardParameters,
  ) {
    final parameters = _toParameterFilters(
      report,
      definition.comparisonFilters,
    );
    final byId = {
      for (final parameter in report.parameters) parameter.id: parameter,
    };
    final comparison = <String, Object?>{...parameters};
    for (final entry in dashboardParameters.entries) {
      final parameter = byId[entry.key];
      final field = parameter?.field ?? entry.key;
      if (!definition.periodFilterFields.contains(field)) {
        comparison[entry.key] = entry.value;
      }
    }
    return Map.unmodifiable(comparison);
  }

  bool _kpiUsesReport(
    Stage087ReportKpiDefinition definition,
    ReportDefinition report,
  ) {
    final aggregates = report.aggregates.map((item) => item.id).toSet();
    return report.reportType == 'summary' &&
        report.groupBy == null &&
        report.id == definition.reportId &&
        aggregates.contains(definition.aggregateId) &&
        (definition.denominatorAggregateId == null ||
            aggregates.contains(definition.denominatorAggregateId)) &&
        (definition.comparisonAggregateId == null ||
            aggregates.contains(definition.comparisonAggregateId));
  }

  Stage087ReportKpiDefinition _effectiveKpi(
    Stage087ReportKpiDefinition source,
    Map<String, Object?> currentFilters, {
    Map<String, Object?>? comparisonFilters,
  }) => Stage087ReportKpiDefinition(
    id: source.id,
    moduleId: source.moduleId,
    packageVersion: source.packageVersion,
    reportId: source.reportId,
    title: source.title,
    aggregateId: source.aggregateId,
    format: source.format,
    denominatorAggregateId: source.denominatorAggregateId,
    currencyCode: source.currencyCode,
    unit: source.unit,
    periodLabel: source.periodLabel,
    filters: currentFilters,
    periodFilterFields: source.periodFilterFields,
    periodStartInclusive: source.periodStartInclusive,
    periodEndExclusive: source.periodEndExclusive,
    comparisonAggregateId: source.comparisonAggregateId,
    comparisonLabel: source.comparisonLabel,
    comparisonFilters: comparisonFilters ?? const {},
    comparisonPeriodStartInclusive: source.comparisonPeriodStartInclusive,
    comparisonPeriodEndExclusive: source.comparisonPeriodEndExclusive,
    targetValue: source.targetValue,
    fractionDigits: source.fractionDigits,
  );

  Future<void> _refreshForFilters(Map<String, Map<String, Object>> filters) =>
      _refresh(filters);

  Future<void> _refresh([
    Map<String, Map<String, Object>>? changedFilters,
  ]) async {
    _selectedFiltersByCard = _normalizeFilterValues(
      changedFilters ?? _selectedFiltersByCard,
    );
    final generation = ++_generation;
    final session = widget.store.authenticatedLocalSession;
    _observedSession = session;
    final moduleId = widget.moduleId;
    final scope = widget.scope;
    if (!widget.layout.isValid || session == null) {
      if (mounted) {
        setState(() {
          _cards = const {};
          _chartCards = const {};
          _kpiCards = const {};
          _sources = const {};
          _loading = false;
          _error = 'Dashboard access is unavailable.';
        });
      }
      return;
    }
    late final String layoutSnapshot;
    try {
      layoutSnapshot = widget.layout.encode();
    } on Object {
      if (mounted) {
        setState(() {
          _cards = const {};
          _chartCards = const {};
          _kpiCards = const {};
          _sources = const {};
          _loading = false;
          _error = 'Dashboard layout is unavailable.';
        });
      }
      return;
    }
    final ticket = Stage088DashboardRefreshTicket(
      session: session,
      moduleId: moduleId,
      scope: scope,
      layoutSnapshot: layoutSnapshot,
      generation: generation,
    );
    final filterSnapshot = <String, Map<String, Object>>{
      for (final entry in _selectedFiltersByCard.entries)
        entry.key: Map<String, Object>.unmodifiable(entry.value),
    };
    bool requestIsCurrent() =>
        mounted &&
        generation == _generation &&
        ticket.matches(
          currentSession: widget.store.authenticatedLocalSession,
          currentModuleId: widget.moduleId,
          currentScope: widget.scope,
          currentLayoutSnapshot: widget.layout.encode(),
          currentGeneration: _generation,
        );
    bool continueRequest() {
      if (requestIsCurrent()) return true;
      if (mounted && generation == _generation) {
        setState(() {
          _cards = const {};
          _chartCards = const {};
          _kpiCards = const {};
          _sources = const {};
          _loading = false;
          _error = 'Dashboard context changed. Refresh to continue.';
        });
      }
      return false;
    }

    if (mounted) {
      setState(() {
        _loading = true;
        _cards = const {};
        _chartCards = const {};
        _kpiCards = const {};
        _sources = const {};
        _error = null;
      });
    }
    try {
      final bundle = await widget.store.readInstalledBundle(moduleId);
      if (!continueRequest() || bundle.moduleId != moduleId) return;
      final catalog = Stage088DashboardEditor.catalogForPackage(bundle);
      if (!Stage088DashboardEditor.validateLayout(
        widget.layout,
        catalog.components,
      )) {
        throw const FormatException('Dashboard components are unavailable.');
      }
      final application = LocalApplicationService(widget.store);
      final cards = <String, Stage088DashboardReportCard>{};
      final charts = <String, Stage086ReportChart>{};
      final kpis = <String, Stage087ReportKpiCard>{};
      final sources = <String, Stage088DashboardDataSource>{};
      for (final card in widget.layout.cards) {
        final kpi = card.kind == Stage088DashboardCardKind.kpi
            ? catalog.kpis[card.componentId]
            : null;
        if (card.kind == Stage088DashboardCardKind.kpi &&
            (kpi == null ||
                !kpi.isValid ||
                kpi.id != card.componentId ||
                kpi.moduleId != bundle.moduleId ||
                kpi.packageVersion != bundle.version)) {
          throw const FormatException('Dashboard KPI is unavailable.');
        }
        final reportMatches = card.kind == Stage088DashboardCardKind.report
            ? bundle.reports
                  .where((report) => report.id == card.componentId)
                  .toList(growable: false)
            : card.kind == Stage088DashboardCardKind.kpi
            ? bundle.reports
                  .where((report) => report.id == kpi!.reportId)
                  .toList(growable: false)
            : bundle.reports
                  .where(
                    (report) => report.charts.any(
                      (chart) =>
                          chart.id == card.componentId &&
                          card.kind == Stage088DashboardCardKind.chart,
                    ),
                  )
                  .toList(growable: false);
        if (reportMatches.length != 1) throw const FormatException();
        final report = reportMatches.single;
        if (kpi != null && !_kpiUsesReport(kpi, report)) {
          throw const FormatException('Dashboard KPI report binding changed.');
        }
        final chartDefinition = card.kind == Stage088DashboardCardKind.chart
            ? Stage086ReportChartDefinition.fromInstalledMetadata(
                bundle: bundle,
                reportId: report.id,
                chartId: card.componentId,
              )
            : null;
        if (card.kind == Stage088DashboardCardKind.chart &&
            chartDefinition == null) {
          throw const FormatException('Dashboard chart is unavailable.');
        }
        final docTypes = bundle.docTypes
            .where((type) => type.name == report.docType)
            .toList(growable: false);
        if (docTypes.length != 1) throw const FormatException();
        final readable = await application.listReadableLocalFields(
          moduleId: moduleId,
          docTypeName: report.docType,
        );
        if (!continueRequest()) return;
        final fields = <String>{
          ...report.filterFields,
          ...report.detailFields,
          if (report.groupBy != null) report.groupBy!,
          for (final aggregate in report.aggregates)
            if (aggregate.field != null) aggregate.field!,
        };
        if (fields.any((field) => !readable.contains(field))) {
          throw const FormatException(
            'Dashboard report fields are unavailable.',
          );
        }
        final dashboardFilters =
            filterSnapshot[card.id] ?? const <String, Object>{};
        Map<String, Object?> submittedFilters;
        Map<String, Object?> canonicalFilters;
        Stage087ReportKpiDefinition? effectiveKpi;
        if (kpi == null) {
          submittedFilters = dashboardFilters;
          canonicalFilters = _resolveReportFilters(
            report,
            docTypes.single,
            submittedFilters,
          );
        } else {
          final base = _toParameterFilters(report, kpi.filters);
          submittedFilters = {...base, ...dashboardFilters};
          canonicalFilters = _resolveReportFilters(
            report,
            docTypes.single,
            submittedFilters,
          );
          effectiveKpi = _effectiveKpi(
            kpi,
            canonicalFilters,
            comparisonFilters: kpi.comparisonAggregateId == null
                ? null
                : _resolveReportFilters(
                    report,
                    docTypes.single,
                    _comparisonParameters(kpi, report, dashboardFilters),
                  ),
          );
        }
        final result = await application.runLocalReport(
          moduleId: moduleId,
          reportId: report.id,
          scope: scope,
          filters: submittedFilters,
        );
        if (!continueRequest()) return;
        if (result.packageVersion != bundle.version ||
            result.moduleId != moduleId ||
            result.reportId != report.id ||
            !_sameFilters(result.appliedFilters, canonicalFilters)) {
          throw const FormatException('Dashboard report context changed.');
        }
        if (card.kind == Stage088DashboardCardKind.report) {
          final displayedReferenceFields = docTypes.single.fields.where(
            (field) =>
                field.type == 'reference' &&
                readable.contains(field.name) &&
                (report.detailFields.contains(field.name) ||
                    report.groupBy == field.name),
          );
          final references = <RuntimeReferenceKey>{};
          for (final field in displayedReferenceFields) {
            final targetDocType = field.referenceTo;
            if (targetDocType == null) continue;
            for (final row in result.rows.take(20)) {
              final value = row.values[field.name];
              if (value is String && value.isNotEmpty) {
                references.add((
                  field.referenceModuleId ?? moduleId,
                  targetDocType,
                  value,
                ));
              }
            }
            if (report.groupBy == field.name) {
              for (final group in result.groups.take(20)) {
                final value = group.key;
                if (value is String && value.isNotEmpty) {
                  references.add((
                    field.referenceModuleId ?? moduleId,
                    targetDocType,
                    value,
                  ));
                }
              }
            }
          }
          final referenceLabels = await loadRuntimeReferenceLabels(
            applications: application,
            moduleId: moduleId,
            scope: scope,
            fields: const [],
            records: const [],
            isCurrent: requestIsCurrent,
            additionalReferences: references,
          );
          if (!continueRequest()) return;
          cards[card.id] = Stage088DashboardReportCard(
            resolvedPackage: bundle,
            report: report,
            result: result,
            referenceLabels: referenceLabels,
          );
        } else if (chartDefinition != null) {
          final chartReferenceLabels = await Stage086ReferenceLabels.load(
            applications: application,
            bundle: bundle,
            result: result,
            scope: scope,
            isCurrent: requestIsCurrent,
          );
          if (!continueRequest()) return;
          charts[card.id] = Stage086ReportChart(
            bundle: bundle,
            definition: chartDefinition,
            result: result,
            referenceLabels: chartReferenceLabels,
          );
        } else if (kpi != null && effectiveKpi != null) {
          Stage087ReportRunContext? comparisonRun;
          if (effectiveKpi.comparisonAggregateId != null) {
            final comparisonParameterFilters = _comparisonParameters(
              kpi,
              report,
              dashboardFilters,
            );
            final comparisonResult = await application.runLocalReport(
              moduleId: moduleId,
              reportId: report.id,
              scope: scope,
              filters: comparisonParameterFilters,
            );
            if (!continueRequest()) return;
            final comparisonExpected = _resolveReportFilters(
              report,
              docTypes.single,
              comparisonParameterFilters,
            );
            if (comparisonResult.moduleId != moduleId ||
                comparisonResult.packageVersion != bundle.version ||
                comparisonResult.reportId != report.id ||
                !_sameFilters(
                  comparisonResult.appliedFilters,
                  comparisonExpected,
                )) {
              throw const FormatException('Dashboard KPI comparison is stale.');
            }
            comparisonRun = Stage087ReportRunContext(
              moduleId: moduleId,
              packageVersion: bundle.version,
              reportId: report.id,
              result: comparisonResult,
              executedAt: DateTime.now().toUtc(),
              periodStartInclusive: effectiveKpi.comparisonPeriodStartInclusive,
              periodEndExclusive: effectiveKpi.comparisonPeriodEndExclusive,
            );
          }
          kpis[card.id] = Stage087ReportKpiCard(
            run: Stage087ReportRunContext(
              moduleId: moduleId,
              packageVersion: bundle.version,
              reportId: report.id,
              result: result,
              executedAt: DateTime.now().toUtc(),
              periodStartInclusive: effectiveKpi.periodStartInclusive,
              periodEndExclusive: effectiveKpi.periodEndExclusive,
            ),
            comparisonRun: comparisonRun,
            definition: effectiveKpi,
            resolvedPackage: bundle,
            report: report,
          );
        } else {
          throw const FormatException('Dashboard component is unavailable.');
        }
        sources[card.id] = Stage088DashboardDataSource(
          moduleId: bundle.moduleId,
          packageVersion: bundle.version,
          report: report,
          sourceFields: docTypes.single.fields,
        );
      }
      if (!continueRequest()) return;
      setState(() {
        _cards = Map.unmodifiable(cards);
        _chartCards = Map.unmodifiable(charts);
        _kpiCards = Map.unmodifiable(kpis);
        _sources = Map.unmodifiable(sources);
        _loading = false;
      });
    } on Object {
      if (!mounted || generation != _generation) return;
      setState(() {
        _cards = const {};
        _chartCards = const {};
        _kpiCards = const {};
        _sources = const {};
        _loading = false;
        _error = 'Dashboard data is unavailable under current access.';
      });
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _observedSession = widget.store.authenticatedLocalSession;
    _refresh();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final session = widget.store.authenticatedLocalSession;
    if (!identical(session, _observedSession)) _refresh();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refresh();
    } else {
      _generation++;
      if (mounted) {
        setState(() {
          _cards = const {};
          _chartCards = const {};
          _kpiCards = const {};
          _sources = const {};
          _loading = false;
          _error =
              'Dashboard data is hidden while the application is inactive.';
        });
      }
    }
  }

  @override
  void didUpdateWidget(covariant Stage088DashboardPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.store, widget.store) ||
        !identical(widget.store.authenticatedLocalSession, _observedSession) ||
        oldWidget.moduleId != widget.moduleId ||
        !identical(oldWidget.kpiDefinitions, widget.kpiDefinitions) ||
        _layoutChanged(oldWidget.layout, widget.layout) ||
        oldWidget.scope.organizationId != widget.scope.organizationId ||
        oldWidget.scope.companyId != widget.scope.companyId ||
        oldWidget.scope.branchId != widget.scope.branchId) {
      _refresh();
    }
  }

  void _scheduleRefreshAfterSessionChange() {
    if (_refreshScheduled) return;
    _refreshScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _refreshScheduled = false;
      if (mounted) _refresh();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _generation++;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!identical(widget.store.authenticatedLocalSession, _observedSession)) {
      _scheduleRefreshAfterSessionChange();
      return const Scaffold(
        body: Center(child: Text('Dashboard access is being refreshed.')),
      );
    }
    return Scaffold(
      appBar: AppBar(
        title: const Text('Analytics dashboard'),
        actions: [
          IconButton(
            tooltip: 'Refresh dashboard',
            onPressed: _loading ? null : _refresh,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? Center(child: Text(_error!))
          : SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Stage088DashboardComposition(
                layout: widget.layout,
                dataSources: _sources,
                reports: _cards,
                charts: _chartCards,
                kpis: _kpiCards,
                filters: _filters,
                filterBindings: _filterBindings,
                onFiltersChanged: _refreshForFilters,
              ),
            ),
    );
  }
}

bool _layoutChanged(
  Stage088DashboardLayout previous,
  Stage088DashboardLayout current,
) {
  try {
    return previous.encode() != current.encode();
  } on Object {
    return true;
  }
}
