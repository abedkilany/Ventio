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
    super.key,
  });

  final AsyncSnapshot<List<Stage093ReportExecutionSnapshot>> snapshot;
  final Future<void> Function(
    Stage093ReportExecutionSnapshot execution, {
    required bool revealInFolder,
  })? onOpenOutput;

  @override
  Widget build(BuildContext context) {
    if (snapshot.connectionState != ConnectionState.done) {
      return const Padding(
        padding: EdgeInsets.all(16),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (snapshot.hasError) {
      return const Text(
        'Execution status is unavailable under the current sign-in or access policy.',
        key: ValueKey('stage093-executions-error'),
      );
    }
    final executions =
        snapshot.data ?? const <Stage093ReportExecutionSnapshot>[];
    if (executions.isEmpty) {
      return const Text(
        'No report executions yet.',
        key: ValueKey('stage093-executions-empty'),
      );
    }
    return Column(
      children: [
        for (final execution in executions)
          Card(
            child: ListTile(
              key: ValueKey('stage093-execution-${execution.eventId}'),
              title: Text(
                '${_executionStateLabel(execution.state)} · ${execution.outputFormat.toUpperCase()}',
              ),
              subtitle: Text(
                '${execution.state == Stage093ReportExecutionState.completed ? context.ventioText('native.ui.report_schedule_last_run', params: {'time': _localScheduleTime(context, execution.updatedAtUtc)}) : 'Updated ${_localScheduleTime(context, execution.updatedAtUtc)}'}'
                '${execution.state == Stage093ReportExecutionState.retry && execution.nextAttemptAtUtc != null ? ' · retry at ${_localScheduleTime(context, execution.nextAttemptAtUtc!)}' : ''}'
                '${execution.lastErrorCode == null ? '' : ' · ${_safeExecutionError(execution.lastErrorCode)}'}',
              ),
              trailing: execution.state == Stage093ReportExecutionState.completed &&
                      onOpenOutput != null
                  ? Wrap(
                      children: [
                        IconButton(
                          tooltip: context.ventioText(
                            'native.ui.report_schedule_open_output',
                          ),
                          onPressed: () => onOpenOutput!(
                            execution,
                            revealInFolder: false,
                          ),
                          icon: const Icon(Icons.open_in_new),
                        ),
                        IconButton(
                          tooltip: context.ventioText(
                            'native.ui.report_schedule_open_folder',
                          ),
                          onPressed: () => onOpenOutput!(
                            execution,
                            revealInFolder: true,
                          ),
                          icon: const Icon(Icons.folder_open_outlined),
                        ),
                      ],
                    )
                  : null,
            ),
          ),
      ],
    );
  }
}

String _localScheduleTime(BuildContext context, DateTime utc) {
  final local = utc.toLocal();
  final locale = MaterialLocalizations.of(context);
  return '${locale.formatMediumDate(local)} · ${locale.formatTimeOfDay(TimeOfDay.fromDateTime(local))}';
}

String _executionStateLabel(Stage093ReportExecutionState state) =>
    switch (state) {
      Stage093ReportExecutionState.pending => 'Pending',
      Stage093ReportExecutionState.running => 'Running',
      Stage093ReportExecutionState.retry => 'Retry scheduled',
      Stage093ReportExecutionState.completed => 'Completed',
      Stage093ReportExecutionState.failed => 'Failed',
    };

String _scheduleStateLabel(
  BuildContext context,
  LocalScheduleState state,
) => context.ventioText(switch (state) {
  LocalScheduleState.active => 'native.ui.report_schedule_state_active',
  LocalScheduleState.paused => 'native.ui.report_schedule_state_paused',
  LocalScheduleState.cancelled => 'native.ui.report_schedule_state_cancelled',
  LocalScheduleState.completed => 'native.ui.report_schedule_state_completed',
});

String _safeExecutionError(String? code) =>
    code != null && RegExp(r'^[A-Z0-9_]{1,80}$').hasMatch(code)
    ? code
    : 'Execution details unavailable';

class _Stage093ReportScheduleAuthoringState
    extends State<Stage093ReportScheduleAuthoring>
    with WidgetsBindingObserver {
  final _firstOccurrence = TextEditingController();
  final _timeZone = TextEditingController(text: 'UTC');
  final _retentionDays = TextEditingController(text: '30');
  final _maximumOccurrences = TextEditingController(text: '30');
  String _outputFormat = 'csv';
  LocalReportMissedRunPolicy _missedRunPolicy = LocalReportMissedRunPolicy.skip;
  bool _daily = false;
  bool _saving = false;
  String? _message;
  bool _messageIsError = false;
  late Future<List<LocalScheduleSnapshot>> _ownedSchedules;
  late Future<List<Stage093ReportExecutionSnapshot>> _ownedExecutions;
  Object? _observedSession;
  int _sessionGeneration = 0;
  late final LocalAuthenticatedSessionListener _sessionListener =
      _onAuthenticatedSessionChanged;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _observedSession = widget.store.authenticatedLocalSession;
    widget.store.addAuthenticatedLocalSessionListener(_sessionListener);
    if (_observedSession == null) {
      _ownedSchedules = Future.value(const <LocalScheduleSnapshot>[]);
      _ownedExecutions = Future.value(
        const <Stage093ReportExecutionSnapshot>[],
      );
    } else {
      _ownedSchedules = _loadOwnedSchedules();
      _ownedExecutions = _loadExecutionStatus();
    }
  }

  Future<List<Stage093ReportExecutionSnapshot>> _loadExecutionStatus() async {
    final session = widget.store.authenticatedLocalSession;
    if (session == null) throw const LocalJobAuthorizationDenied();
    final executions = await widget.store.listScheduledReportExecutions(
      limit: 100,
    );
    if (!identical(session, widget.store.authenticatedLocalSession)) {
      throw const LocalJobAuthorizationDenied();
    }
    return executions;
  }

  Future<List<LocalScheduleSnapshot>> _loadOwnedSchedules() async {
    final session = widget.store.authenticatedLocalSession;
    if (session == null) return const <LocalScheduleSnapshot>[];
    final schedules = await widget.store.schedules.listOwned();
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
          _ownedSchedules = Future.value(const <LocalScheduleSnapshot>[]);
          _ownedExecutions = Future.value(
            const <Stage093ReportExecutionSnapshot>[],
          );
        } else {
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
          _message =
              'The schedule could not be changed under the current policy.';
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
    final initial = _parseLocalDateTime(_firstOccurrence.text) ?? now.add(const Duration(minutes: 5));
    final date = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100, 12, 31),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context, initialTime: TimeOfDay.fromDateTime(initial),
    );
    if (time == null || !mounted) return;
    String two(int n) => n.toString().padLeft(2, '0');
    setState(() => _firstOccurrence.text =
      '${date.year}-${two(date.month)}-${two(date.day)} ${two(time.hour)}:${two(time.minute)}');
  }

  Future<void> _chooseTimeZone() async {
    tzdata.initializeTimeZones();
    final zones = tz.timeZoneDatabase.locations.keys.toList()..sort();
    final picked = await showDialog<String>(
      context: context,
      builder: (context) {
        var query = '';
        return StatefulBuilder(builder: (context, update) {
          final matches = zones.where((zone) =>
              zone.toLowerCase().contains(query.toLowerCase())).toList();
          return AlertDialog(
            title: const Text('Choose time zone'),
            content: SizedBox(
              width: 400, height: 360,
              child: Column(children: [
                TextField(
                  autofocus: true,
                  decoration: const InputDecoration(labelText: 'Search city or region'),
                  onChanged: (value) => update(() => query = value),
                ),
                Expanded(child: ListView.builder(
                  itemCount: matches.length,
                  itemBuilder: (context, index) => ListTile(
                    title: Text(matches[index].replaceAll('_', ' ')),
                    onTap: () => Navigator.pop(context, matches[index]),
                  ),
                )),
              ]),
            ),
            actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel'))],
          );
        });
      },
    );
    if (mounted && picked != null) setState(() => _timeZone.text = picked);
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

  String? _validateInputs() {
    if (_parseLocalDateTime(_firstOccurrence.text) == null) {
      return 'Enter a valid local date and time as YYYY-MM-DD HH:MM.';
    }
    final zone = _timeZone.text.trim();
    if (zone.length > 100 ||
        !RegExp(r'^[A-Za-z0-9_+-]+(?:/[A-Za-z0-9_+.-]+)*$').hasMatch(zone)) {
      return 'Enter a valid IANA time zone, such as Asia/Beirut.';
    }
    final retention = int.tryParse(_retentionDays.text.trim());
    if (retention == null ||
        retention < 0 ||
        retention > Stage093ReportScheduleRequest.maximumRetentionDays) {
      return 'Retention must be between 0 and '
          '${Stage093ReportScheduleRequest.maximumRetentionDays} days.';
    }
    if (_daily) {
      final maximum = int.tryParse(_maximumOccurrences.text.trim());
      if (maximum == null ||
          maximum < 1 ||
          maximum > localScheduleMaxOccurrences) {
        return 'Daily runs must be bounded to 1–$localScheduleMaxOccurrences occurrences.';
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
        _message = 'Sign in to the local workspace to create a schedule.';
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
        _message = 'Report schedule saved.';
        _messageIsError = false;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _message =
              'The report schedule could not be saved. Check access, time zone, and report details.';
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

  String _displayValue(Object? value) => switch (value) {
    null => 'Any',
    bool() || num() || String() => value.toString(),
    _ => 'Unavailable',
  };

  @override
  Widget build(BuildContext context) {
    final filterLines = widget.currentFilters.entries.toList(growable: false)
      ..sort((left, right) => left.key.compareTo(right.key));
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text('Schedule report', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 8),
        Text(widget.report.label),
        const Text('Runs using the current report and workspace access.'),
        if (filterLines.isNotEmpty) ...[
          const SizedBox(height: 8),
          const Text('Current report filters'),
          for (final entry in filterLines)
            ListTile(
              dense: true,
              title: Text(entry.key),
              subtitle: Text(_displayValue(entry.value)),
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
          decoration: const InputDecoration(labelText: 'Output format'),
        ),
        TextField(
          key: const ValueKey('stage093-first-occurrence'),
          controller: _firstOccurrence,
          readOnly: true,
          onTap: _saving ? null : _pickFirstOccurrence,
          decoration: const InputDecoration(
            labelText: 'First local date and time',
            hintText: 'Choose date and time',
            suffixIcon: Icon(Icons.calendar_month_outlined),
          ),
        ),
        TextField(
          key: const ValueKey('stage093-time-zone'),
          controller: _timeZone,
          readOnly: true,
          onTap: _saving ? null : _chooseTimeZone,
          decoration: const InputDecoration(
            labelText: 'Time zone',
            suffixIcon: Icon(Icons.public),
          ),
        ),
        SwitchListTile(
          key: const ValueKey('stage093-daily-toggle'),
          contentPadding: EdgeInsets.zero,
          title: const Text('Repeat daily'),
          subtitle: const Text(
            'Daily schedules stop after a fixed number of runs.',
          ),
          value: _daily,
          onChanged: _saving ? null : (value) => setState(() => _daily = value),
        ),
        if (_daily)
          TextField(
            key: const ValueKey('stage093-maximum-occurrences'),
            controller: _maximumOccurrences,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: 'Maximum daily occurrences',
              helperText: 'Between 1 and $localScheduleMaxOccurrences',
            ),
          ),
        DropdownButtonFormField<LocalReportMissedRunPolicy>(
          key: const ValueKey('stage093-missed-policy'),
          initialValue: _missedRunPolicy,
          items: const [
            DropdownMenuItem(
              value: LocalReportMissedRunPolicy.skip,
              child: Text('Skip missed runs'),
            ),
            DropdownMenuItem(
              value: LocalReportMissedRunPolicy.runOnce,
              child: Text('Run once after a missed time'),
            ),
          ],
          onChanged: _saving
              ? null
              : (value) {
                  if (value != null) setState(() => _missedRunPolicy = value);
                },
          decoration: const InputDecoration(labelText: 'Missed-run policy'),
        ),
        TextField(
          key: const ValueKey('stage093-retention-days'),
          controller: _retentionDays,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(
            labelText: 'Output retention in days',
            helperText:
                'Saved under the approved Ventio reports folder; 0–'
                '${Stage093ReportScheduleRequest.maximumRetentionDays} days.',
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
          label: Text(_saving ? 'Saving…' : 'Save report schedule'),
        ),
        const SizedBox(height: 24),
        Text(
          'Your report schedules',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        FutureBuilder<List<LocalScheduleSnapshot>>(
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
              return const Text(
                'Schedules are unavailable under the current policy.',
              );
            }
            final schedules = (snapshot.data ?? const <LocalScheduleSnapshot>[])
                .where((item) => item.jobType == stage093ReportScheduleJobType)
                .toList(growable: false);
            if (schedules.isEmpty) {
              return const Text('No report schedules yet.');
            }
            return Column(
              children: [
                for (final schedule in schedules)
                  Card(
                    child: ListTile(
                      key: ValueKey('stage093-schedule-${schedule.scheduleId}'),
                      title: Text(context.ventioText(
                        'native.ui.report_schedule_runs',
                        params: {
                          'enqueued': schedule.enqueuedOccurrences,
                          'maximum': schedule.maximumOccurrences,
                        },
                      )),
                      subtitle: Text([
                        if (schedule.state == LocalScheduleState.active)
                          context.ventioText(
                            'native.ui.report_schedule_next',
                            params: {
                              'time': _localScheduleTime(
                                context,
                                schedule.nextRunUtc,
                              ),
                              'zone': schedule.timeZoneId,
                            },
                          )
                        else
                          _scheduleStateLabel(context, schedule.state),
                        if (schedule.lastErrorCode != null)
                          _safeExecutionError(schedule.lastErrorCode),
                      ].join(' · ')),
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
                                    tooltip: 'Pause schedule',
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
                                    tooltip: 'Resume schedule',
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
                                  tooltip: 'Cancel schedule',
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
              ],
            );
          },
        ),
        const SizedBox(height: 20),
        Text(
          'Recent report executions',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        FutureBuilder<List<Stage093ReportExecutionSnapshot>>(
          key: ValueKey('stage093-executions-$_sessionGeneration'),
          future: _ownedExecutions,
          builder: (context, snapshot) =>
              Stage093ReportExecutionStatusPanel(
                snapshot: snapshot,
                onOpenOutput: _openExecutionOutput,
              ),
        ),
      ],
    );
  }
}
