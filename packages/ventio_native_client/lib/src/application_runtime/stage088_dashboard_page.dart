import 'package:flutter/material.dart';
import 'package:ventio_core/ventio_core.dart';

import '../application_manager/local_extension_store.dart';
import '../platform/applications/local_application_service.dart';
import '../platform/applications/local_sample_report_service.dart';
import 'stage088_dashboard_composition.dart';
import 'stage088_dashboard_layout.dart';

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
  Map<String, Stage088DashboardDataSource> _sources = const {};
  bool _loading = true;
  String? _error;
  int _generation = 0;

  Future<void> _refresh() async {
    final generation = ++_generation;
    final session = widget.store.authenticatedLocalSession;
    if (session == null || !widget.layout.isValid) {
      if (mounted) setState(() { _cards = const {}; _sources = const {}; _loading = false; _error = 'Dashboard access is unavailable.'; });
      return;
    }
    if (mounted) setState(() { _loading = true; _cards = const {}; _sources = const {}; _error = null; });
    try {
      final bundle = await widget.store.readInstalledBundle(widget.moduleId);
      if (bundle.moduleId != widget.moduleId) throw const FormatException();
      final application = LocalApplicationService(widget.store);
      final cards = <String, Stage088DashboardReportCard>{};
      final sources = <String, Stage088DashboardDataSource>{};
      for (final card in widget.layout.cards) {
        if (card.kind != Stage088DashboardCardKind.report) {
          throw const FormatException('Unsupported dashboard component.');
        }
        final reportMatches = bundle.reports
            .where((report) => report.id == card.componentId)
            .toList(growable: false);
        if (reportMatches.length != 1) throw const FormatException();
        final report = reportMatches.single;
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
          filters: const {},
        );
        if (result.packageVersion != bundle.version ||
            result.moduleId != widget.moduleId ||
            result.reportId != report.id ||
            result.appliedFilters.isNotEmpty ||
            !identical(session, widget.store.authenticatedLocalSession)) {
          throw const FormatException('Dashboard report context changed.');
        }
        cards[card.id] = Stage088DashboardReportCard(
          resolvedPackage: bundle,
          report: report,
          result: result,
        );
        sources[card.id] = Stage088DashboardDataSource(
          moduleId: bundle.moduleId,
          packageVersion: bundle.version,
          report: report,
          sourceFields: docTypes.single.fields,
        );
      }
      if (!mounted || generation != _generation ||
          !identical(session, widget.store.authenticatedLocalSession)) return;
      setState(() { _cards = Map.unmodifiable(cards); _sources = Map.unmodifiable(sources); _loading = false; });
    } on Object {
      if (!mounted || generation != _generation) return;
      setState(() { _cards = const {}; _sources = const {}; _loading = false; _error = 'Dashboard data is unavailable under current access.'; });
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
                  charts: const {},
                  kpis: const {},
                ),
              ),
  );
}
