import 'dart:math';

import 'package:flutter/material.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;
import 'package:ventio_core/ventio_core.dart';

import '../application_manager/local_extension_store.dart';
import '../jobs/stage079_local_schedule.dart';
import '../jobs/local_job_queue.dart' show LocalJobAuthorizationDenied;
import '../platform/applications/stage089_report_csv_export_service.dart';
import '../platform/localization/app_localization.dart';
import 'stage086_report_chart.dart';
import 'stage093_report_schedule_policy.dart';

/// Typed authoring surface for one already-selected local report.
///
/// Filters and scope are supplied by the current report run. They are shown as
/// read-only context and are never accepted as JSON or a filesystem path.
final class Stage093ReportScheduleAuthoring extends StatefulWidget {
  const Stage093ReportScheduleAuthoring({
    required this.store,
    required this.moduleId,
    required this.report,
    required this.packageVersion,
    required this.scope,
    required this.currentFilters,
    this.onCreated,
    super.key,
  });

  final LocalExtensionStore store;
  final String moduleId;
  final ReportDefinition report;
  final String packageVersion;
  final RecordScope scope;
  final Map<String, Object?> currentFilters;
  final ValueChanged<String>? onCreated;

  @override
  State<Stage093ReportScheduleAuthoring> createState() =>
      _Stage093ReportScheduleAuthoringState();
}

/// Read-only status panel that accepts only actor-filtered execution snapshots
/// from [LocalExtensionStore.listScheduledReportExecutions].
final class Stage093ReportExecutionStatusPanel extends StatelessWidget {
  const Stage093ReportExecutionStatusPanel({
    required this.snapshot,
    this.onOpenOutput,
    this.historyTruncated = false,
    super.key,
  });

  final AsyncSnapshot<List<Stage093ReportExecutionSnapshot>> snapshot;
  final Future<void> Function(
    Stage093ReportExecutionSnapshot execution, {
    required bool revealInFolder,
  })?
  onOpenOutput;
  final bool historyTruncated;

  @override
  Widget build(BuildContext context) {
    if (snapshot.connectionState != ConnectionState.done) {
      return const Padding(
        padding: EdgeInsets.all(16),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (snapshot.hasError) {
      return Text(
        context.ventioText(
          'native.ui.report_schedule_execution_status_unavailable',
        ),
        key: ValueKey('stage093-executions-error'),
      );
    }
    final executions =
        snapshot.data ?? const <Stage093ReportExecutionSnapshot>[];
    if (executions.isEmpty) {
      return Column(
        children: [
          Text(
            context.ventioText('native.ui.report_schedule_no_executions'),
            key: ValueKey('stage093-executions-empty'),
          ),
          if (historyTruncated) _historyScanLimitNotice(context),
        ],
      );
    }
    return Column(
      children: [
        for (final execution in executions)
          Card(
            color: Theme.of(context).colorScheme.surfaceContainerLow,
            child: ListTile(
              key: ValueKey('stage093-execution-${execution.eventId}'),
              title: Text(
                '${_executionStateLabel(context, execution.state)} · ${execution.outputFormat.toUpperCase()}',
              ),
              subtitle: Text(
                '${execution.state == Stage093ReportExecutionState.completed ? context.ventioText('native.ui.report_schedule_last_run', params: {'time': _localScheduleTime(context, execution.updatedAtUtc)}) : context.ventioText('native.ui.report_schedule_updated', params: {'time': _localScheduleTime(context, execution.updatedAtUtc)})}'
                '${execution.state == Stage093ReportExecutionState.retry && execution.attemptCount > 0 ? ' · ${context.ventioText('native.ui.report_schedule_attempt_count', params: {'count': execution.attemptCount})}' : ''}'
                '${execution.state == Stage093ReportExecutionState.retry && execution.nextAttemptAtUtc != null ? ' · ${context.ventioText('native.ui.report_schedule_retry_at', params: {'time': _localScheduleTime(context, execution.nextAttemptAtUtc!)})}' : ''}'
                '${execution.lastErrorCode == null ? '' : ' · ${_safeExecutionError(context)}'}',
              ),
              trailing:
                  execution.state == Stage093ReportExecutionState.completed &&
                      onOpenOutput != null
                  ? Wrap(
                      children: [
                        IconButton(
                          tooltip: context.ventioText(
                            'native.ui.report_schedule_open_output',
                          ),
                          onPressed: () =>
                              onOpenOutput!(execution, revealInFolder: false),
                          icon: const Icon(Icons.open_in_new),
                        ),
                        IconButton(
                          tooltip: context.ventioText(
                            'native.ui.report_schedule_open_folder',
                          ),
                          onPressed: () =>
                              onOpenOutput!(execution, revealInFolder: true),
                          icon: const Icon(Icons.folder_open_outlined),
                        ),
                      ],
                    )
                  : null,
            ),
          ),
        if (historyTruncated) _historyScanLimitNotice(context),
      ],
    );
  }
}

Widget _historyScanLimitNotice(BuildContext context) => Padding(
  padding: const EdgeInsets.all(8),
  child: Text(
    context.ventioText('native.ui.report_schedule_history_scan_limit'),
  ),
);

String _localScheduleTime(BuildContext context, DateTime utc) {
  final local = utc.toLocal();
  final locale = MaterialLocalizations.of(context);
  return '${locale.formatMediumDate(local)} · ${locale.formatTimeOfDay(TimeOfDay.fromDateTime(local))}';
}

String _scheduleTimeInZone(
  BuildContext context,
  DateTime utc,
  String timeZoneId,
) {
  try {
    final local = const IanaLocalScheduleTimeZoneRules().toLocal(
      timeZoneId: timeZoneId,
      utc: utc,
    );
    final locale = MaterialLocalizations.of(context);
    return '${locale.formatMediumDate(local)} · '
        '${locale.formatTimeOfDay(TimeOfDay.fromDateTime(local))}';
  } on LocalScheduleException {
    return context.ventioText('native.ui.report_schedule_time_zone_invalid');
  }
}

String _scheduledWallTime(BuildContext context, DateTime local) {
  final locale = MaterialLocalizations.of(context);
  return '${locale.formatMediumDate(local)} · '
      '${locale.formatTimeOfDay(TimeOfDay.fromDateTime(local))}';
}

String _executionStateLabel(
  BuildContext context,
  Stage093ReportExecutionState state,
) => context.ventioText(switch (state) {
  Stage093ReportExecutionState.pending =>
    'native.ui.report_schedule_execution_pending',
  Stage093ReportExecutionState.running =>
    'native.ui.report_schedule_execution_running',
  Stage093ReportExecutionState.retry =>
    'native.ui.report_schedule_execution_retry',
  Stage093ReportExecutionState.completed =>
    'native.ui.report_schedule_execution_completed',
  Stage093ReportExecutionState.failed =>
    'native.ui.report_schedule_execution_failed',
});

String _scheduleStateLabel(
  BuildContext context,
  LocalScheduleState state,
) => context.ventioText(switch (state) {
  LocalScheduleState.active => 'native.ui.report_schedule_state_active',
  LocalScheduleState.paused => 'native.ui.report_schedule_state_paused',
  LocalScheduleState.cancelled => 'native.ui.report_schedule_state_cancelled',
  LocalScheduleState.completed => 'native.ui.report_schedule_state_completed',
});

String _safeExecutionError(BuildContext context) =>
    context.ventioText('native.ui.report_schedule_attention');

class _Stage093ReportScheduleAuthoringState
    extends State<Stage093ReportScheduleAuthoring>
    with WidgetsBindingObserver {
  final _firstOccurrence = TextEditingController();
  final _timeZone = TextEditingController();
  final _retentionDays = TextEditingController(text: '30');
  final _maximumOccurrences = TextEditingController(text: '30');
  String _outputFormat = 'csv';
  String _pdfContentSelection = 'data';
  LocalReportMissedRunPolicy _missedRunPolicy = LocalReportMissedRunPolicy.skip;
  bool _daily = false;
  bool _defaultZoneWasAmbiguous = false;
  bool _saving = false;
  String? _message;
  bool _messageIsError = false;
  late Future<Stage093ReportScheduleListing> _ownedSchedules;
  late Future<Stage093ReportExecutionListing> _ownedExecutions;
  late Future<({Map<String, String> labels, Set<String> references})>
  _filterPresentation;
  Object? _observedSession;
  int _sessionGeneration = 0;
  late final LocalAuthenticatedSessionListener _sessionListener =
      _onAuthenticatedSessionChanged;

  @override
  void initState() {
    super.initState();
    _timeZone.text = _initialTimeZoneId();
    WidgetsBinding.instance.addObserver(this);
    _observedSession = widget.store.authenticatedLocalSession;
    widget.store.addAuthenticatedLocalSessionListener(_sessionListener);
    _filterPresentation = _loadFilterPresentation();
    if (_observedSession == null) {
      _ownedSchedules = Future.value(
        Stage093ReportScheduleListing(schedules: const [], truncated: false),
      );
      _ownedExecutions = Future.value(
        Stage093ReportExecutionListing(executions: const [], truncated: false),
      );
    } else {
      _ownedSchedules = _loadOwnedSchedules();
      _ownedExecutions = _loadExecutionStatus();
    }
  }

  Future<Stage093ReportExecutionListing> _loadExecutionStatus() async {
    final session = widget.store.authenticatedLocalSession;
    if (session == null) throw const LocalJobAuthorizationDenied();
    final executions = await widget.store.listScheduledReportExecutionsPage(
      limit: 100,
      moduleId: widget.moduleId,
      reportId: widget.report.id,
    );
    if (!identical(session, widget.store.authenticatedLocalSession)) {
      throw const LocalJobAuthorizationDenied();
    }
    return executions;
  }

  Future<({Map<String, String> labels, Set<String> references})>
  _loadFilterPresentation() async {
    final session = widget.store.authenticatedLocalSession;
    if (session == null) throw const LocalJobAuthorizationDenied();
    final bundle = await widget.store.readInstalledBundle(widget.moduleId);
    if (!identical(session, widget.store.authenticatedLocalSession) ||
        bundle.moduleId != widget.moduleId ||
        bundle.version != widget.packageVersion) {
      throw const LocalJobAuthorizationDenied();
    }
    final reports = bundle.reports.where(
      (report) => report.id == widget.report.id,
    );
    final docTypes = bundle.docTypes.where(
      (type) => type.name == widget.report.docType,
    );
    if (reports.length != 1 ||
        docTypes.length != 1 ||
        canonicalJson(reports.single.toJson()) !=
            canonicalJson(widget.report.toJson())) {
      throw const LocalJobAuthorizationDenied();
    }
    final filterFields = widget.report.filterFields.toSet();
    return (
      labels: {
        for (final field in docTypes.single.fields)
          if (filterFields.contains(field.name)) field.name: field.label,
      },
      references: {
        for (final field in docTypes.single.fields)
          if (filterFields.contains(field.name) && field.type == 'reference')
            field.name,
      },
    );
  }

  Future<Stage093ReportScheduleListing> _loadOwnedSchedules() async {
    final session = widget.store.authenticatedLocalSession;
    if (session == null) {
      return Stage093ReportScheduleListing(
        schedules: const [],
        truncated: false,
      );
    }
    final schedules = await widget.store.listScheduledReportSchedules(
      moduleId: widget.moduleId,
      reportId: widget.report.id,
    );
    if (!identical(session, widget.store.authenticatedLocalSession)) {
      throw const LocalJobAuthorizationDenied();
    }
    return schedules;
  }

  void _onAuthenticatedSessionChanged(LocalWorkspaceSession? session) {
    if (!mounted || identical(session, _observedSession)) return;
    _observedSession = session;
    _reloadSchedules();
  }

  void _reloadSchedules() {
    if (mounted) {
      final session = widget.store.authenticatedLocalSession;
      setState(() {
        _observedSession = session;
        _sessionGeneration++;
        _message = null;
        _messageIsError = false;
        if (session == null) {
          _filterPresentation = Future.error(
            const LocalJobAuthorizationDenied(),
          );
          _ownedSchedules = Future.value(
            Stage093ReportScheduleListing(
              schedules: const [],
              truncated: false,
            ),
          );
          _ownedExecutions = Future.value(
            Stage093ReportExecutionListing(
              executions: const [],
              truncated: false,
            ),
          );
        } else {
          _filterPresentation = _loadFilterPresentation();
          _ownedSchedules = _loadOwnedSchedules();
          _ownedExecutions = _loadExecutionStatus();
        }
      });
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final session = widget.store.authenticatedLocalSession;
    if (!identical(session, _observedSession)) {
      _observedSession = session;
      _reloadSchedules();
    }
  }

  @override
  void didUpdateWidget(covariant Stage093ReportScheduleAuthoring oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.store, widget.store)) {
      oldWidget.store.removeAuthenticatedLocalSessionListener(_sessionListener);
      widget.store.addAuthenticatedLocalSessionListener(_sessionListener);
    }
    if (!identical(oldWidget.store, widget.store) ||
        oldWidget.moduleId != widget.moduleId ||
        oldWidget.report.id != widget.report.id ||
        oldWidget.packageVersion != widget.packageVersion ||
        oldWidget.scope.organizationId != widget.scope.organizationId ||
        oldWidget.scope.companyId != widget.scope.companyId ||
        oldWidget.scope.branchId != widget.scope.branchId) {
      _observedSession = widget.store.authenticatedLocalSession;
      _filterPresentation = _loadFilterPresentation();
      _reloadSchedules();
    }
  }

  Future<void> _changeSchedule(
    String scheduleId,
    LocalScheduleState state, {
    bool cancel = false,
  }) async {
    try {
      if (cancel) {
        if (state == LocalScheduleState.cancelled ||
            state == LocalScheduleState.completed) {
          return;
        }
        await widget.store.schedules.cancel(scheduleId);
      } else {
        switch (state) {
          case LocalScheduleState.active:
            await widget.store.schedules.pause(scheduleId);
          case LocalScheduleState.paused:
            await widget.store.schedules.resume(scheduleId);
          case LocalScheduleState.cancelled || LocalScheduleState.completed:
            return;
        }
      }
      _reloadSchedules();
    } catch (_) {
      _reloadSchedules();
      if (mounted) {
        setState(() {
          _message = context.ventioText(
            'native.ui.report_schedule_change_failed',
          );
          _messageIsError = true;
        });
      }
    }
  }

  Future<void> _openExecutionOutput(
    Stage093ReportExecutionSnapshot execution, {
    required bool revealInFolder,
  }) async {
    try {
      await widget.store.openScheduledReportOutput(
        execution.eventId,
        revealInFolder: revealInFolder,
      );
    } on ExtensionStoreException catch (error) {
      if (!mounted) return;
      final key = error.code == 'SCHEDULE_REPORT_OUTPUT_MISSING'
          ? 'native.ui.report_schedule_output_missing'
          : 'native.ui.report_schedule_output_open_failed';
      setState(() {
        _message = context.ventioText(key);
        _messageIsError = true;
      });
    } on Object {
      if (!mounted) return;
      setState(() {
        _message = context.ventioText(
          'native.ui.report_schedule_output_open_failed',
        );
        _messageIsError = true;
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.store.removeAuthenticatedLocalSessionListener(_sessionListener);
    _firstOccurrence.dispose();
    _timeZone.dispose();
    _retentionDays.dispose();
    _maximumOccurrences.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _reloadSchedules();
    } else if (mounted) {
      setState(() {
        _ownedSchedules = Future.error(const LocalJobAuthorizationDenied());
        _ownedExecutions = Future.error(const LocalJobAuthorizationDenied());
      });
    }
  }

  Future<void> _pickFirstOccurrence() async {
    final now = DateTime.now();
    final initial =
        _parseLocalDateTime(_firstOccurrence.text) ??
        now.add(const Duration(minutes: 5));
    final date = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100, 12, 31),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(initial),
    );
    if (time == null || !mounted) return;
    String two(int n) => n.toString().padLeft(2, '0');
    setState(
      () => _firstOccurrence.text =
          '${date.year}-${two(date.month)}-${two(date.day)} ${two(time.hour)}:${two(time.minute)}',
    );
  }

  Future<void> _chooseTimeZone() async {
    tzdata.initializeTimeZones();
    final zones = tz.timeZoneDatabase.locations.keys.toList()..sort();
    final picked = await showDialog<String>(
      context: context,
      builder: (context) {
        var query = '';
        return StatefulBuilder(
          builder: (context, update) {
            final matches = zones
                .where(
                  (zone) => zone.toLowerCase().contains(query.toLowerCase()),
                )
                .toList();
            return AlertDialog(
              title: Text(
                context.ventioText('native.ui.report_schedule_time_zone'),
              ),
              content: SizedBox(
                width: 400,
                height: 360,
                child: Column(
                  children: [
                    TextField(
                      autofocus: true,
                      decoration: InputDecoration(
                        labelText: context.ventioText(
                          'native.ui.report_schedule_time_zone_search',
                        ),
                      ),
                      onChanged: (value) => update(() => query = value),
                    ),
                    Expanded(
                      child: ListView.builder(
                        itemCount: matches.length,
                        itemBuilder: (context, index) => ListTile(
                          title: Text(matches[index].replaceAll('_', ' ')),
                          onTap: () => Navigator.pop(context, matches[index]),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: Text(context.ventioText('native.ui.cancel')),
                ),
              ],
            );
          },
        );
      },
    );
    if (mounted && picked != null) {
      setState(() {
        _timeZone.text = picked;
        _defaultZoneWasAmbiguous = false;
      });
    }
  }

  String _initialTimeZoneId() {
    tzdata.initializeTimeZones();
    final now = DateTime.now().toUtc();
    final samples = [
      for (final day in const [0, 90, 180, 270, 365])
        now.add(Duration(days: day)),
    ];
    final matches = tz.timeZoneDatabase.locations.entries
        .where((entry) {
          return samples.every((sample) {
            final candidate = tz.TZDateTime.from(sample, entry.value);
            final deviceLocal = sample.toLocal();
            return candidate.timeZoneName == deviceLocal.timeZoneName &&
                candidate.timeZoneOffset == deviceLocal.timeZoneOffset;
          });
        })
        .map((entry) => entry.key)
        .toSet();
    // Windows zone names and abbreviations are not a unique IANA mapping.
    // Use a device default only when the bundled rules identify one exact zone.
    _defaultZoneWasAmbiguous = matches.length != 1;
    return matches.length == 1 ? matches.single : 'UTC';
  }

  String? _localTimePreview(BuildContext context) {
    final local = _parseLocalDateTime(_firstOccurrence.text);
    if (local == null) return null;
    final localizations = MaterialLocalizations.of(context);
    final zone = _timeZone.text.trim();
    try {
      final rules = const IanaLocalScheduleTimeZoneRules();
      final resolvedUtc = rules.resolveLocal(timeZoneId: zone, local: local);
      final resolvedLocal = rules.toLocal(timeZoneId: zone, utc: resolvedUtc);
      final formatted =
          '${localizations.formatMediumDate(resolvedLocal)} · '
          '${localizations.formatTimeOfDay(TimeOfDay.fromDateTime(resolvedLocal))}';
      final adjusted =
          resolvedLocal.year != local.year ||
          resolvedLocal.month != local.month ||
          resolvedLocal.day != local.day ||
          resolvedLocal.hour != local.hour ||
          resolvedLocal.minute != local.minute;
      return context.ventioText(
        adjusted
            ? 'native.ui.report_schedule_time_adjusted'
            : 'native.ui.report_schedule_local_time_preview',
        params: {'time': formatted, 'zone': zone.replaceAll('_', ' ')},
      );
    } on LocalScheduleException {
      return context.ventioText('native.ui.report_schedule_time_zone_invalid');
    }
  }

  DateTime? _parseLocalDateTime(String value) {
    final match = RegExp(
      r'^(\d{4})-(\d{2})-(\d{2}) (\d{2}):(\d{2})$',
    ).firstMatch(value.trim());
    if (match == null) return null;
    final parts = [
      for (var index = 1; index <= 5; index++) int.parse(match[index]!),
    ];
    final valueLocal = DateTime(
      parts[0],
      parts[1],
      parts[2],
      parts[3],
      parts[4],
    );
    if (valueLocal.year != parts[0] ||
        valueLocal.month != parts[1] ||
        valueLocal.day != parts[2] ||
        valueLocal.hour != parts[3] ||
        valueLocal.minute != parts[4]) {
      return null;
    }
    return valueLocal;
  }

  String? get _selectedPdfChartId =>
      _outputFormat == 'pdf' && _pdfContentSelection.startsWith('chart:')
      ? _pdfContentSelection.substring('chart:'.length)
      : null;

  String? _validateInputs() {
    if (_parseLocalDateTime(_firstOccurrence.text) == null) {
      return context.ventioText('native.ui.report_schedule_invalid_date_time');
    }
    final zone = _timeZone.text.trim();
    if (zone.length > 100 ||
        !RegExp(r'^[A-Za-z0-9_+-]+(?:/[A-Za-z0-9_+.-]+)*$').hasMatch(zone)) {
      return context.ventioText('native.ui.report_schedule_time_zone_invalid');
    }
    try {
      const IanaLocalScheduleTimeZoneRules().resolveLocal(
        timeZoneId: zone,
        local: _parseLocalDateTime(_firstOccurrence.text)!,
      );
    } on LocalScheduleException {
      return context.ventioText('native.ui.report_schedule_time_zone_invalid');
    }
    final chartId = _selectedPdfChartId;
    if (chartId != null &&
        !widget.report.charts.any((chart) => chart.id == chartId)) {
      return context.ventioText('native.ui.report_schedule_chart_unavailable');
    }
    final retention = int.tryParse(_retentionDays.text.trim());
    if (retention == null ||
        retention < 0 ||
        retention > Stage093ReportScheduleRequest.maximumRetentionDays) {
      return context.ventioText(
        'native.ui.report_schedule_retention_bounds',
        params: {'maximum': Stage093ReportScheduleRequest.maximumRetentionDays},
      );
    }
    if (_daily) {
      final maximum = int.tryParse(_maximumOccurrences.text.trim());
      if (maximum == null ||
          maximum < 1 ||
          maximum > localScheduleMaxOccurrences) {
        return context.ventioText(
          'native.ui.report_schedule_daily_occurrence_bounds',
          params: {'maximum': localScheduleMaxOccurrences},
        );
      }
    }
    return null;
  }

  Future<void> _createSchedule() async {
    if (_saving) return;
    final validationError = _validateInputs();
    if (validationError != null) {
      setState(() {
        _message = validationError;
        _messageIsError = true;
      });
      return;
    }
    final session = widget.store.authenticatedLocalSession;
    if (session == null) {
      setState(() {
        _message = context.ventioText(
          'native.ui.report_schedule_sign_in_required',
        );
        _messageIsError = true;
      });
      return;
    }
    final moduleId = widget.moduleId;
    final report = widget.report;
    final packageVersion = widget.packageVersion;
    final scope = widget.scope;
    final filters = Map<String, Object?>.unmodifiable(widget.currentFilters);
    final firstOccurrence = _parseLocalDateTime(_firstOccurrence.text)!;
    final timezoneId = _timeZone.text.trim();
    final retention = int.parse(_retentionDays.text.trim());
    final maximumOccurrences = _daily
        ? int.parse(_maximumOccurrences.text.trim())
        : 1;
    setState(() {
      _saving = true;
      _message = null;
    });
    try {
      bool currentAuthoringContext() =>
          identical(session, widget.store.authenticatedLocalSession) &&
          widget.moduleId == moduleId &&
          widget.report.id == report.id &&
          widget.packageVersion == packageVersion &&
          widget.scope.organizationId == scope.organizationId &&
          widget.scope.companyId == scope.companyId &&
          widget.scope.branchId == scope.branchId &&
          canonicalJson(widget.currentFilters) == canonicalJson(filters);
      if (!currentAuthoringContext()) {
        throw const FormatException('The report schedule context changed.');
      }
      final bundle = await widget.store.readInstalledBundle(moduleId);
      if (!currentAuthoringContext() ||
          bundle.moduleId != moduleId ||
          bundle.version != packageVersion) {
        throw const FormatException('The installed report changed.');
      }
      final currentReports = bundle.reports
          .where((candidate) => candidate.id == report.id)
          .toList(growable: false);
      final sourceTypes = bundle.docTypes
          .where((type) => type.name == report.docType)
          .toList(growable: false);
      if (currentReports.length != 1 ||
          sourceTypes.length != 1 ||
          canonicalJson(currentReports.single.toJson()) !=
              canonicalJson(report.toJson())) {
        throw const FormatException('The installed report definition changed.');
      }
      final pdfChartId = _selectedPdfChartId;
      if (pdfChartId != null) {
        final chart = Stage086ReportChartDefinition.fromInstalledMetadata(
          bundle: bundle,
          reportId: report.id,
          chartId: pdfChartId,
        );
        if (chart == null || !chart.isValid) {
          throw const FormatException(
            'The configured PDF chart is no longer available.',
          );
        }
      }
      final validatedFilters = report.resolveParameterFilters(
        suppliedValues: filters,
        sourceDocType: sourceTypes.single,
      );
      if (validatedFilters.length > ReportDefinition.maxFilters) {
        throw const FormatException('The report filters are no longer valid.');
      }
      final readableFields = await widget.store.readableLocalPrintFieldPaths(
        moduleId: moduleId,
        docTypeName: report.docType,
      );
      if (!currentAuthoringContext() ||
          requiredReportCsvSourceFields(
            report,
          ).any((field) => !readableFields.contains(field))) {
        throw const FormatException('A report field is unavailable.');
      }
      final request = Stage093ReportScheduleRequest(
        moduleId: moduleId,
        reportId: report.id,
        reportVersion: packageVersion,
        outputFormat: _outputFormat,
        pdfContentMode: pdfChartId == null ? 'data' : 'chart',
        pdfChartId: pdfChartId,
        destinationProfileId: stage093DocumentsReportsProfile,
        scope: scope,
        filters: filters,
        retentionDays: retention,
      );
      if (!currentAuthoringContext()) {
        throw const FormatException('The report schedule context changed.');
      }
      final scheduleId = await widget.store.reportSchedules.create(
        request: request,
        idempotencyPrefix: _newIdempotencyPrefix(),
        timeZoneId: timezoneId,
        firstOccurrenceLocal: firstOccurrence,
        missedRunPolicy: _missedRunPolicy,
        intervalDays: _daily ? 1 : null,
        maximumOccurrences: maximumOccurrences,
      );
      if (!mounted) return;
      _reloadSchedules();
      widget.onCreated?.call(scheduleId);
      setState(() {
        _message = context.ventioText('native.ui.report_schedule_saved');
        _messageIsError = false;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _message = context.ventioText(
            'native.ui.report_schedule_save_failed',
          );
          _messageIsError = true;
        });
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  String _newIdempotencyPrefix() {
    final nonce = Random.secure().nextInt(1 << 32).toRadixString(16);
    return 'report-${DateTime.now().toUtc().microsecondsSinceEpoch}-$nonce';
  }

  String _displayValue(BuildContext context, Object? value) => switch (value) {
    null => context.ventioText('native.ui.report_schedule_filter_any'),
    bool() || num() => value.toString(),
    String() =>
      value.length <= 120
          ? value
          : context.ventioText('native.ui.report_value_unavailable'),
    _ => context.ventioText('native.ui.report_value_unavailable'),
  };

  @override
  Widget build(BuildContext context) {
    final filterFields = widget.report.filterFields.toSet();
    final filterLines =
        widget.currentFilters.entries
            .where((entry) => filterFields.contains(entry.key))
            .toList(growable: false)
          ..sort((left, right) => left.key.compareTo(right.key));
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          context.ventioText('native.ui.report_schedule_title'),
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 8),
        Text(widget.report.label),
        Text(context.ventioText('native.ui.report_schedule_current_access')),
        if (filterLines.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(context.ventioText('native.ui.report_schedule_current_filters')),
          FutureBuilder<({Map<String, String> labels, Set<String> references})>(
            future: _filterPresentation,
            builder: (context, snapshot) {
              final presentation = snapshot.data;
              if (snapshot.connectionState != ConnectionState.done) {
                return const Padding(
                  padding: EdgeInsets.symmetric(vertical: 8),
                  child: LinearProgressIndicator(),
                );
              }
              if (snapshot.hasError || presentation == null) {
                return Text(
                  context.ventioText('native.ui.report_value_unavailable'),
                );
              }
              return Column(
                children: [
                  for (final entry in filterLines)
                    ListTile(
                      dense: true,
                      title: Text(
                        presentation.labels[entry.key] ??
                            context.ventioText('native.ui.report_filter_field'),
                      ),
                      subtitle: Text(
                        presentation.references.contains(entry.key)
                            ? context.ventioText(
                                'native.ui.report_value_unavailable',
                              )
                            : _displayValue(context, entry.value),
                      ),
                    ),
                ],
              );
            },
          ),
        ],
        const SizedBox(height: 8),
        DropdownButtonFormField<String>(
          key: const ValueKey('stage093-output-format'),
          initialValue: _outputFormat,
          items: const [
            DropdownMenuItem(value: 'csv', child: Text('CSV')),
            DropdownMenuItem(value: 'pdf', child: Text('PDF')),
          ],
          onChanged: _saving
              ? null
              : (value) {
                  if (value != null) setState(() => _outputFormat = value);
                },
          decoration: InputDecoration(
            labelText: context.ventioText(
              'native.ui.report_schedule_output_format',
            ),
          ),
        ),
        if (_outputFormat == 'pdf' &&
            widget.report.charts.any(
              (chart) => const {'bar', 'line', 'pie'}.contains(chart.type),
            ))
          DropdownButtonFormField<String>(
            key: const ValueKey('stage093-pdf-content'),
            initialValue:
                widget.report.charts.any(
                  (chart) => 'chart:${chart.id}' == _pdfContentSelection,
                )
                ? _pdfContentSelection
                : 'data',
            items: [
              DropdownMenuItem(
                value: 'data',
                child: Text(
                  context.ventioText('native.ui.report_schedule_pdf_data_only'),
                ),
              ),
              for (final chart in widget.report.charts.where(
                (chart) => const {'bar', 'line', 'pie'}.contains(chart.type),
              ))
                DropdownMenuItem(
                  value: 'chart:${chart.id}',
                  child: Text(
                    context.ventioText(
                      'native.ui.report_schedule_pdf_chart',
                      params: {
                        'type': context.ventioText(switch (chart.type) {
                          'bar' => 'native.ui.report_chart_bar',
                          'line' => 'native.ui.report_chart_line',
                          'pie' => 'native.ui.report_chart_pie',
                          _ => 'native.ui.report_schedule_chart_unavailable',
                        }),
                        'chart': chart.title,
                      },
                    ),
                  ),
                ),
            ],
            onChanged: _saving
                ? null
                : (value) {
                    if (value != null) {
                      setState(() => _pdfContentSelection = value);
                    }
                  },
            decoration: InputDecoration(
              labelText: context.ventioText(
                'native.ui.report_schedule_pdf_content',
              ),
            ),
          ),
        TextField(
          key: const ValueKey('stage093-first-occurrence'),
          controller: _firstOccurrence,
          readOnly: true,
          onTap: _saving ? null : _pickFirstOccurrence,
          decoration: InputDecoration(
            labelText: context.ventioText(
              'native.ui.report_schedule_first_local_time',
            ),
            hintText: context.ventioText(
              'native.ui.report_schedule_choose_date_time',
            ),
            suffixIcon: Icon(Icons.calendar_month_outlined),
          ),
        ),
        TextField(
          key: const ValueKey('stage093-time-zone'),
          controller: _timeZone,
          readOnly: true,
          onTap: _saving ? null : _chooseTimeZone,
          decoration: InputDecoration(
            labelText: context.ventioText(
              'native.ui.report_schedule_time_zone',
            ),
            suffixIcon: Icon(Icons.public),
          ),
        ),
        if (_defaultZoneWasAmbiguous)
          Padding(
            padding: const EdgeInsets.only(top: 4, bottom: 8),
            child: Text(
              context.ventioText(
                'native.ui.report_schedule_device_zone_fallback',
              ),
            ),
          ),
        if (_localTimePreview(context) case final preview?)
          Padding(
            padding: const EdgeInsets.only(top: 4, bottom: 8),
            child: Text(preview),
          ),
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(
            context.ventioText(
              'native.ui.report_schedule_dst_repeated_earlier',
            ),
          ),
        ),
        SwitchListTile(
          key: const ValueKey('stage093-daily-toggle'),
          contentPadding: EdgeInsets.zero,
          title: Text(
            context.ventioText('native.ui.report_schedule_repeat_daily'),
          ),
          subtitle: Text(
            context.ventioText('native.ui.report_schedule_daily_bounded'),
          ),
          value: _daily,
          onChanged: _saving ? null : (value) => setState(() => _daily = value),
        ),
        if (_daily)
          TextField(
            key: const ValueKey('stage093-maximum-occurrences'),
            controller: _maximumOccurrences,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
              labelText: context.ventioText(
                'native.ui.report_schedule_maximum_daily_occurrences',
              ),
              helperText: context.ventioText(
                'native.ui.report_schedule_daily_occurrences_range',
                params: {'maximum': localScheduleMaxOccurrences},
              ),
            ),
          ),
        DropdownButtonFormField<LocalReportMissedRunPolicy>(
          key: const ValueKey('stage093-missed-policy'),
          initialValue: _missedRunPolicy,
          items: [
            DropdownMenuItem(
              value: LocalReportMissedRunPolicy.skip,
              child: Text(
                context.ventioText(
                  'native.ui.report_schedule_skip_missed_runs',
                ),
              ),
            ),
            DropdownMenuItem(
              value: LocalReportMissedRunPolicy.runOnce,
              child: Text(
                context.ventioText(
                  'native.ui.report_schedule_run_once_after_missed',
                ),
              ),
            ),
          ],
          onChanged: _saving
              ? null
              : (value) {
                  if (value != null) setState(() => _missedRunPolicy = value);
                },
          decoration: InputDecoration(
            labelText: context.ventioText(
              'native.ui.report_schedule_missed_run_policy',
            ),
          ),
        ),
        TextField(
          key: const ValueKey('stage093-retention-days'),
          controller: _retentionDays,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(
            labelText: context.ventioText(
              'native.ui.report_schedule_output_retention_days',
            ),
            helperText: context.ventioText(
              'native.ui.report_schedule_output_retention_helper',
              params: {
                'maximum': Stage093ReportScheduleRequest.maximumRetentionDays,
              },
            ),
          ),
        ),
        if (_message case final message?)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Semantics(
              liveRegion: true,
              child: Text(
                message,
                key: const ValueKey('stage093-authoring-status'),
                style: TextStyle(
                  color: _messageIsError
                      ? Theme.of(context).colorScheme.error
                      : null,
                ),
              ),
            ),
          ),
        const SizedBox(height: 12),
        FilledButton.icon(
          key: const ValueKey('stage093-create-schedule'),
          onPressed: _saving ? null : _createSchedule,
          icon: _saving
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.schedule),
          label: Text(
            _saving
                ? context.ventioText('native.ui.saving')
                : context.ventioText('native.ui.report_schedule_save'),
          ),
        ),
        const SizedBox(height: 24),
        Text(
          context.ventioText('native.ui.report_schedule_your_schedules'),
          style: Theme.of(context).textTheme.titleMedium,
        ),
        FutureBuilder<Stage093ReportScheduleListing>(
          key: ValueKey('stage093-schedules-$_sessionGeneration'),
          future: _ownedSchedules,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const Padding(
                padding: EdgeInsets.all(16),
                child: Center(child: CircularProgressIndicator()),
              );
            }
            if (snapshot.hasError) {
              return Text(
                context.ventioText('native.ui.report_schedule_unavailable'),
              );
            }
            final listing = snapshot.data;
            final schedules =
                listing?.schedules
                    .where(
                      (item) => item.jobType == stage093ReportScheduleJobType,
                    )
                    .toList(growable: false) ??
                const <LocalScheduleSnapshot>[];
            if (schedules.isEmpty) {
              return Column(
                children: [
                  Text(
                    context.ventioText(
                      'native.ui.report_schedule_no_schedules',
                    ),
                  ),
                  if (listing?.truncated ?? false)
                    Padding(
                      padding: const EdgeInsets.all(8),
                      child: Text(
                        context.ventioText(
                          'native.ui.report_schedule_list_scan_limit',
                        ),
                      ),
                    ),
                ],
              );
            }
            return Column(
              children: [
                for (final schedule in schedules)
                  Card(
                    color: Theme.of(context).colorScheme.surfaceContainerLow,
                    child: ListTile(
                      key: ValueKey('stage093-schedule-${schedule.scheduleId}'),
                      title: Text(
                        context.ventioText(
                          'native.ui.report_schedule_runs',
                          params: {
                            'enqueued': schedule.enqueuedOccurrences,
                            'maximum': schedule.maximumOccurrences,
                          },
                        ),
                      ),
                      subtitle: Text(
                        [
                          if (schedule.state == LocalScheduleState.active)
                            context.ventioText(
                              'native.ui.report_schedule_next',
                              params: {
                                'time': _scheduleTimeInZone(
                                  context,
                                  schedule.nextRunUtc,
                                  schedule.timeZoneId,
                                ),
                                'zone': schedule.timeZoneId.replaceAll(
                                  '_',
                                  ' ',
                                ),
                              },
                            )
                          else
                            _scheduleStateLabel(context, schedule.state),
                          if (schedule.state != LocalScheduleState.active ||
                              schedule.intervalDays != null)
                            context.ventioText(
                              'native.ui.report_schedule_first_run_at',
                              params: {
                                'time': _scheduledWallTime(
                                  context,
                                  schedule.firstOccurrenceLocal,
                                ),
                                'zone': schedule.timeZoneId.replaceAll(
                                  '_',
                                  ' ',
                                ),
                              },
                            ),
                          if (schedule.intervalDays == null)
                            context.ventioText('native.ui.report_schedule_once')
                          else
                            context.ventioText(
                              'native.ui.report_schedule_every_days',
                              params: {'count': schedule.intervalDays},
                            ),
                          switch (schedule.missedPolicy) {
                            LocalMissedRunPolicy.skip => context.ventioText(
                              'native.ui.report_schedule_missed_skip',
                            ),
                            LocalMissedRunPolicy.runOnce => context.ventioText(
                              'native.ui.report_schedule_missed_run_once',
                            ),
                            LocalMissedRunPolicy.catchUp => context.ventioText(
                              'native.ui.report_schedule_missed_catch_up',
                            ),
                          },
                          if (schedule.lastErrorCode != null)
                            _safeExecutionError(context),
                        ].join(' · '),
                      ),
                      trailing:
                          schedule.state == LocalScheduleState.active ||
                              schedule.state == LocalScheduleState.paused
                          ? Wrap(
                              children: [
                                if (schedule.state == LocalScheduleState.active)
                                  IconButton(
                                    key: ValueKey(
                                      'stage093-pause-${schedule.scheduleId}',
                                    ),
                                    tooltip: context.ventioText(
                                      'native.ui.report_schedule_pause',
                                    ),
                                    onPressed: () => _changeSchedule(
                                      schedule.scheduleId,
                                      schedule.state,
                                    ),
                                    icon: const Icon(Icons.pause),
                                  )
                                else
                                  IconButton(
                                    key: ValueKey(
                                      'stage093-resume-${schedule.scheduleId}',
                                    ),
                                    tooltip: context.ventioText(
                                      'native.ui.report_schedule_resume',
                                    ),
                                    onPressed: () => _changeSchedule(
                                      schedule.scheduleId,
                                      schedule.state,
                                    ),
                                    icon: const Icon(Icons.play_arrow),
                                  ),
                                IconButton(
                                  key: ValueKey(
                                    'stage093-cancel-${schedule.scheduleId}',
                                  ),
                                  tooltip: context.ventioText(
                                    'native.ui.report_schedule_cancel',
                                  ),
                                  onPressed: () => _changeSchedule(
                                    schedule.scheduleId,
                                    schedule.state,
                                    cancel: true,
                                  ),
                                  icon: const Icon(Icons.cancel_outlined),
                                ),
                              ],
                            )
                          : null,
                    ),
                  ),
                if (listing?.truncated ?? false)
                  Padding(
                    padding: const EdgeInsets.all(8),
                    child: Text(
                      context.ventioText(
                        'native.ui.report_schedule_list_scan_limit',
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: 20),
        Text(
          context.ventioText('native.ui.report_schedule_recent_executions'),
          style: Theme.of(context).textTheme.titleMedium,
        ),
        FutureBuilder<Stage093ReportExecutionListing>(
          key: ValueKey('stage093-executions-$_sessionGeneration'),
          future: _ownedExecutions,
          builder: (context, snapshot) {
            final executionSnapshot = snapshot.hasError
                ? AsyncSnapshot<
                    List<Stage093ReportExecutionSnapshot>
                  >.withError(
                    snapshot.connectionState,
                    snapshot.error!,
                    snapshot.stackTrace ?? StackTrace.empty,
                  )
                : snapshot.hasData
                ? AsyncSnapshot<List<Stage093ReportExecutionSnapshot>>.withData(
                    snapshot.connectionState,
                    snapshot.data!.executions,
                  )
                : AsyncSnapshot<List<Stage093ReportExecutionSnapshot>>.nothing()
                      .inState(snapshot.connectionState);
            return Stage093ReportExecutionStatusPanel(
              snapshot: executionSnapshot,
              onOpenOutput: _openExecutionOutput,
              historyTruncated: snapshot.data?.truncated ?? false,
            );
          },
        ),
      ],
    );
  }
}
