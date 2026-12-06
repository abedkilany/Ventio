import 'package:flutter/material.dart';
import 'package:ventio_core/ventio_core.dart';

import '../application_manager/local_extension_store.dart';
import '../platform/applications/local_application_service.dart';
import '../platform/applications/local_sample_report_service.dart';
import 'stage088_dashboard_composition.dart';
import 'stage088_dashboard_layout.dart';
import 'stage086_report_chart.dart';

class Stage088DashboardPage extends StatefulWidget {
  const Stage088DashboardPage({
    required this.store,
    required this.moduleId,
    required this.scope,
    required this.layout,
    super.key,
  });

  final LocalExtensionStore store;
  final String moduleId;
  final RecordScope scope;
  final Stage088DashboardLayout layout;

  @override
  State<Stage088DashboardPage> createState() => _Stage088DashboardPageState();
}

class _Stage088DashboardPageState extends State<Stage088DashboardPage>
    with WidgetsBindingObserver {
  Map<String, Stage088DashboardReportCard> _cards = const {};
  Map<String, Stage086ReportChart> _chartCards = const {};
  Map<String, Stage088DashboardDataSource> _sources = const {};
  bool _loading = true;
  String? _error;
  int _generation = 0;
  Map<String, Map<String, Object>> _selectedFiltersByCard = const {};

  List<Stage088DashboardFilter> get _filters => [
    for (final raw in widget.layout.filters)
      Stage088DashboardFilter(
        id: raw['id']! as String,
        label: raw['label']! as String,
        initialValue: raw['initialValue']! as Object,
        allowedValues: (raw['allowedValues']! as List).cast<Object>(),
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

  Map<String, Map<String, Object>> get _initialFilterValues {
    final filtersById = {for (final filter in _filters) filter.id: filter};
    final mapped = <String, Map<String, Object>>{};
    for (final binding in _filterBindings) {
      final filter = filtersById[binding.filterId];
      if (filter != null) {
        mapped.putIfAbsent(binding.cardId, () => {})[binding.parameterId] =
            filter.initialValue;
      }
    }
    return {
      for (final entry in mapped.entries)
        entry.key: Map<String, Object>.unmodifiable(entry.value),
    };
  }

  Future<void> _refreshForFilters(
    Map<String, Map<String, Object>> filters,
  ) => _refresh(filters);

  Future<void> _refresh([
    Map<String, Map<String, Object>>? changedFilters,
  ]) async {
    if (changedFilters != null) {
      _selectedFiltersByCard = {
        for (final entry in changedFilters.entries)
          entry.key: Map<String, Object>.unmodifiable(entry.value),
      };
    } else if (_selectedFiltersByCard.isEmpty) {
      _selectedFiltersByCard = _initialFilterValues;
    }
    final generation = ++_generation;
    final session = widget.store.authenticatedLocalSession;
    if (session == null || !widget.layout.isValid) {
      if (mounted) setState(() { _cards = const {}; _chartCards = const {}; _sources = const {}; _loading = false; _error = 'Dashboard access is unavailable.'; });
      return;
    }
    if (mounted) setState(() { _loading = true; _cards = const {}; _chartCards = const {}; _sources = const {}; _error = null; });
    try {
      final bundle = await widget.store.readInstalledBundle(widget.moduleId);
      if (bundle.moduleId != widget.moduleId) throw const FormatException();
      final application = LocalApplicationService(widget.store);
      final cards = <String, Stage088DashboardReportCard>{};
      final charts = <String, Stage086ReportChart>{};
      final sources = <String, Stage088DashboardDataSource>{};
      for (final card in widget.layout.cards) {
        final reportMatches = card.kind == Stage088DashboardCardKind.report
            ? bundle.reports
                  .where((report) => report.id == card.componentId)
                  .toList(growable: false)
            : bundle.reports
                  .where((report) => report.charts.any(
                    (chart) =>
                        chart.id == card.componentId &&
                        card.kind == Stage088DashboardCardKind.chart,
                  ))
                  .toList(growable: false);
        if (reportMatches.length != 1) throw const FormatException();
        final report = reportMatches.single;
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
          moduleId: widget.moduleId,
          docTypeName: report.docType,
        );
        final fields = <String>{
          ...report.filterFields,
          ...report.detailFields,
          if (report.groupBy != null) report.groupBy!,
          for (final aggregate in report.aggregates)
            if (aggregate.field != null) aggregate.field!,
        };
        if (fields.any((field) => !readable.contains(field))) {
          throw const FormatException('Dashboard report fields are unavailable.');
        }
        final result = await application.runLocalReport(
          moduleId: widget.moduleId,
          reportId: report.id,
          scope: widget.scope,
          filters: _selectedFiltersByCard[card.id] ?? const {},
        );
        final submittedFilters =
            _selectedFiltersByCard[card.id] ?? const <String, Object>{};
        if (result.packageVersion != bundle.version ||
            result.moduleId != widget.moduleId ||
            result.reportId != report.id ||
            result.appliedFilters.length != submittedFilters.length ||
            submittedFilters.entries.any(
              (entry) => result.appliedFilters[entry.key] != entry.value,
            ) ||
            !identical(session, widget.store.authenticatedLocalSession)) {
          throw const FormatException('Dashboard report context changed.');
        }
        if (card.kind == Stage088DashboardCardKind.report) {
          cards[card.id] = Stage088DashboardReportCard(
            resolvedPackage: bundle,
            report: report,
            result: result,
          );
        } else if (chartDefinition != null) {
          charts[card.id] = Stage086ReportChart(
            bundle: bundle,
            definition: chartDefinition,
            result: result,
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
      if (!mounted || generation != _generation ||
          !identical(session, widget.store.authenticatedLocalSession)) return;
      setState(() { _cards = Map.unmodifiable(cards); _chartCards = Map.unmodifiable(charts); _sources = Map.unmodifiable(sources); _loading = false; });
    } on Object {
      if (!mounted || generation != _generation) return;
      setState(() { _cards = const {}; _chartCards = const {}; _sources = const {}; _loading = false; _error = 'Dashboard data is unavailable under current access.'; });
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refresh();
  }

  @override
  void didUpdateWidget(covariant Stage088DashboardPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.layout.encode() != widget.layout.encode() ||
        oldWidget.scope.organizationId != widget.scope.organizationId ||
        oldWidget.scope.companyId != widget.scope.companyId ||
        oldWidget.scope.branchId != widget.scope.branchId) {
      _refresh();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _generation++;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Analytics dashboard'),
      actions: [IconButton(tooltip: 'Refresh dashboard', onPressed: _loading ? null : _refresh, icon: const Icon(Icons.refresh))],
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
                  kpis: const {},
                  filters: _filters,
                  filterBindings: _filterBindings,
                  onFiltersChanged: _refreshForFilters,
                ),
              ),
  );
}
