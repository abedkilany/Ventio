import 'dart:convert';
import 'package:flutter/material.dart';

import '../jobs/stage079_local_schedule.dart';

typedef Stage079ScheduleCreator =
    Future<void> Function(Stage079ScheduleDraft draft);
typedef Stage079ScheduleAction = Future<void> Function(String scheduleId);

/// A validated declarative request passed to the caller-owned scheduler.
final class Stage079ScheduleDraft {
  Stage079ScheduleDraft({
    required this.jobType,
    required Map<String, Object?> payload,
    required this.idempotencyPrefix,
    required this.timeZoneId,
    required this.firstOccurrenceLocal,
    required this.missedPolicy,
    required this.maxCatchUp,
    this.recurrence,
  }) : payload = Map<String, Object?>.unmodifiable(payload);

  final String jobType;
  final Map<String, Object?> payload;
  final String idempotencyPrefix;
  final String timeZoneId;
  final DateTime firstOccurrenceLocal;
  final LocalMissedRunPolicy missedPolicy;
  final int maxCatchUp;
  final LocalScheduleRecurrence? recurrence;
}

/// Callback-only S079 controls. The caller supplies current-actor-owned
/// schedules and performs every operation through its authorized service.
/// The widget never loads raw rows, runs jobs, or installs background work.
class Stage079ScheduleControls extends StatefulWidget {
  const Stage079ScheduleControls({
    required this.visibleSchedules,
    required this.jobTypeOptions,
    required this.createSchedule,
    required this.pauseSchedule,
    required this.resumeSchedule,
    required this.cancelSchedule,
    super.key,
  });

  /// Must already be filtered by the current authenticated actor/owner.
  final List<LocalScheduleSnapshot> visibleSchedules;
  final List<String> jobTypeOptions;
  final Stage079ScheduleCreator createSchedule;
  final Stage079ScheduleAction pauseSchedule;
  final Stage079ScheduleAction resumeSchedule;
  final Stage079ScheduleAction cancelSchedule;

  @override
  State<Stage079ScheduleControls> createState() =>
      _Stage079ScheduleControlsState();
}

class _Stage079ScheduleControlsState extends State<Stage079ScheduleControls> {
  final _dateTime = TextEditingController();
  final _timeZone = TextEditingController();
  final _payload = TextEditingController(text: '{}');
  final _idempotencyPrefix = TextEditingController();
  final _intervalDays = TextEditingController(text: '1');
  final _maximumOccurrences = TextEditingController(text: '10');
  final _maxCatchUp = TextEditingController(text: '1');
  String? _jobType;
  LocalMissedRunPolicy _missedPolicy = LocalMissedRunPolicy.skip;
  bool _recurring = false;
  bool _saving = false;
  String? _busyScheduleId;
  String? _message;
  bool _messageIsError = false;

  @override
  void dispose() {
    _dateTime.dispose();
    _timeZone.dispose();
    _payload.dispose();
    _idempotencyPrefix.dispose();
    _intervalDays.dispose();
    _maximumOccurrences.dispose();
    _maxCatchUp.dispose();
    super.dispose();
  }

  DateTime? _parseLocalDateTime(String value) {
    final match = RegExp(
      r'^(\d{4})-(\d{2})-(\d{2}) (\d{2}):(\d{2})$',
    ).firstMatch(value.trim());
    if (match == null) return null;
    final parts = [for (var i = 1; i <= 5; i++) int.parse(match[i]!)];
    final result = DateTime(parts[0], parts[1], parts[2], parts[3], parts[4]);
    if (result.year != parts[0] ||
        result.month != parts[1] ||
        result.day != parts[2] ||
        result.hour != parts[3] ||
        result.minute != parts[4]) {
      return null;
    }
    return result;
  }

  String? _validateAndCreateDraft() {
    final jobTypes = widget.jobTypeOptions.toSet().toList()..sort();
    final jobType = jobTypes.contains(_jobType)
        ? _jobType
        : (jobTypes.isEmpty ? null : jobTypes.first);
    if (jobType == null ||
        !RegExp(r'^[a-z][a-z0-9_.]{0,63}$').hasMatch(jobType)) {
      return 'Choose an available job type.';
    }
    final local = _parseLocalDateTime(_dateTime.text);
    if (local == null) {
      return 'Enter a valid local date and time as YYYY-MM-DD HH:MM.';
    }
    final zone = _timeZone.text.trim();
    if (zone.length > 100 ||
        !RegExp(r'^[A-Za-z0-9_+-]+(?:/[A-Za-z0-9_+.-]+)*$').hasMatch(zone)) {
      return 'Enter a named IANA time zone, such as America/New_York.';
    }
    final prefix = _idempotencyPrefix.text.trim();
    if (prefix.isEmpty ||
        prefix.length > 120 ||
        !RegExp(r'^[A-Za-z0-9][A-Za-z0-9._:-]*$').hasMatch(prefix)) {
      return 'Enter a valid idempotency prefix (up to 120 characters).';
    }
    Object? decoded;
    try {
      decoded = jsonDecode(_payload.text);
    } on FormatException {
      return 'Payload must be a JSON object.';
    }
    if (decoded is! Map || decoded.keys.any((key) => key is! String)) {
      return 'Payload must be a JSON object with string keys.';
    }
    final payload = Map<String, Object?>.from(decoded);
    if (utf8.encode(jsonEncode(payload)).length >
        localScheduleMaxPayloadBytes) {
      return 'Payload exceeds the local schedule size limit.';
    }

    LocalScheduleRecurrence? recurrence;
    if (_recurring) {
      final days = int.tryParse(_intervalDays.text.trim());
      final maximum = int.tryParse(_maximumOccurrences.text.trim());
      if (days == null || days < 1 || days > 365) {
        return 'Repeat interval must be between 1 and 365 days.';
      }
      if (maximum == null ||
          maximum < 1 ||
          maximum > localScheduleMaxOccurrences) {
        return 'Maximum occurrences must be between 1 and $localScheduleMaxOccurrences.';
      }
      recurrence = LocalScheduleRecurrence(
        intervalDays: days,
        hour: local.hour,
        minute: local.minute,
        maximumOccurrences: maximum,
      );
    }
    final catchUp = _missedPolicy == LocalMissedRunPolicy.catchUp
        ? int.tryParse(_maxCatchUp.text.trim())
        : 1;
    if (catchUp == null || catchUp < 1 || catchUp > localScheduleMaxCatchUp) {
      return 'Catch-up limit must be between 1 and $localScheduleMaxCatchUp.';
    }
    _pendingDraft = Stage079ScheduleDraft(
      jobType: jobType,
      payload: payload,
      idempotencyPrefix: prefix,
      timeZoneId: zone,
      firstOccurrenceLocal: local,
      missedPolicy: _missedPolicy,
      maxCatchUp: catchUp,
      recurrence: recurrence,
    );
    return null;
  }

  Stage079ScheduleDraft? _pendingDraft;

  Future<void> _create() async {
    if (_saving) return;
    final error = _validateAndCreateDraft();
    if (error != null) {
      setState(() {
        _message = error;
        _messageIsError = true;
      });
      return;
    }
    setState(() {
      _saving = true;
      _message = null;
    });
    try {
      await widget.createSchedule(_pendingDraft!);
      if (!mounted) return;
      _dateTime.clear();
      _idempotencyPrefix.clear();
      setState(() {
        _message = 'Schedule saved.';
        _messageIsError = false;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _message =
              'Schedule could not be saved. Check permissions and schedule details.';
          _messageIsError = true;
        });
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _runAction(
    String scheduleId,
    Stage079ScheduleAction action,
    String successMessage,
  ) async {
    if (_busyScheduleId != null || _saving) return;
    setState(() {
      _busyScheduleId = scheduleId;
      _message = null;
    });
    try {
      await action(scheduleId);
      if (mounted) {
        setState(() {
          _message = successMessage;
          _messageIsError = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _message =
              'Schedule could not be updated. It may no longer be available.';
          _messageIsError = true;
        });
      }
    } finally {
      if (mounted) setState(() => _busyScheduleId = null);
    }
  }

  Future<void> _confirmCancel(LocalScheduleSnapshot schedule) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Cancel schedule?'),
        content: const Text('No future occurrences will be enqueued.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep schedule'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Cancel schedule'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      await _runAction(
        schedule.scheduleId,
        widget.cancelSchedule,
        'Schedule cancelled.',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final jobTypes = widget.jobTypeOptions.toSet().toList()..sort();
    final selectedJobType = jobTypes.contains(_jobType)
        ? _jobType
        : (jobTypes.isEmpty ? null : jobTypes.first);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text('Schedules', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 12),
        if (_message case final message?)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Semantics(
              liveRegion: true,
              child: Text(
                message,
                key: const ValueKey('stage079-schedule-status'),
                style: TextStyle(
                  color: _messageIsError
                      ? Theme.of(context).colorScheme.error
                      : null,
                ),
              ),
            ),
          ),
        if (widget.visibleSchedules.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: Text('No schedules are visible for this account.'),
          ),
        for (final schedule in widget.visibleSchedules) _scheduleCard(schedule),
        const Divider(height: 32),
        Text('Create schedule', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        DropdownButtonFormField<String>(
          key: const ValueKey('stage079-job-type'),
          initialValue: selectedJobType,
          items: [
            for (final value in jobTypes)
              DropdownMenuItem(value: value, child: Text(value)),
          ],
          onChanged: _saving || jobTypes.isEmpty
              ? null
              : (value) => setState(() => _jobType = value),
          decoration: const InputDecoration(labelText: 'Job type'),
        ),
        TextField(
          key: const ValueKey('stage079-local-date-time'),
          controller: _dateTime,
          decoration: const InputDecoration(
            labelText: 'First local date and time',
            hintText: '2026-12-06 09:30',
          ),
          keyboardType: TextInputType.datetime,
        ),
        TextField(
          key: const ValueKey('stage079-time-zone'),
          controller: _timeZone,
          decoration: const InputDecoration(
            labelText: 'IANA time zone',
            hintText: 'America/New_York',
          ),
        ),
        TextField(
          key: const ValueKey('stage079-idempotency-prefix'),
          controller: _idempotencyPrefix,
          decoration: const InputDecoration(labelText: 'Idempotency prefix'),
        ),
        TextField(
          key: const ValueKey('stage079-payload-json'),
          controller: _payload,
          maxLines: 3,
          decoration: const InputDecoration(labelText: 'Payload JSON'),
        ),
        SwitchListTile(
          key: const ValueKey('stage079-recurrence-enabled'),
          contentPadding: EdgeInsets.zero,
          title: const Text('Repeat on a bounded schedule'),
          value: _recurring,
          onChanged: _saving
              ? null
              : (value) => setState(() => _recurring = value),
        ),
        if (_recurring) ...[
          TextField(
            key: const ValueKey('stage079-recurrence-days'),
            controller: _intervalDays,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Repeat every (days)'),
          ),
          TextField(
            key: const ValueKey('stage079-recurrence-maximum'),
            controller: _maximumOccurrences,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Maximum occurrences'),
          ),
        ],
        DropdownButtonFormField<LocalMissedRunPolicy>(
          key: const ValueKey('stage079-missed-policy'),
          initialValue: _missedPolicy,
          items: const [
            DropdownMenuItem(
              value: LocalMissedRunPolicy.skip,
              child: Text('Skip missed runs'),
            ),
            DropdownMenuItem(
              value: LocalMissedRunPolicy.runOnce,
              child: Text('Run once after a miss'),
            ),
            DropdownMenuItem(
              value: LocalMissedRunPolicy.catchUp,
              child: Text('Catch up bounded runs'),
            ),
          ],
          onChanged: _saving
              ? null
              : (value) {
                  if (value != null) setState(() => _missedPolicy = value);
                },
          decoration: const InputDecoration(labelText: 'Missed-run policy'),
        ),
        if (_missedPolicy == LocalMissedRunPolicy.catchUp)
          TextField(
            key: const ValueKey('stage079-max-catch-up'),
            controller: _maxCatchUp,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: 'Maximum catch-up per pass',
            ),
          ),
        const SizedBox(height: 12),
        FilledButton.icon(
          key: const ValueKey('stage079-create-button'),
          onPressed: _saving ? null : _create,
          icon: _saving
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.schedule),
          label: Text(_saving ? 'Saving…' : 'Save schedule'),
        ),
      ],
    );
  }

  Widget _scheduleCard(LocalScheduleSnapshot schedule) {
    final busy = _busyScheduleId == schedule.scheduleId;
    final isTerminal =
        schedule.state == LocalScheduleState.cancelled ||
        schedule.state == LocalScheduleState.completed;
    final isPaused = schedule.state == LocalScheduleState.paused;
    return Card(
      key: ValueKey('stage079-schedule-${schedule.scheduleId}'),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              schedule.jobType,
              style: Theme.of(context).textTheme.titleSmall,
            ),
            Text('Status: ${schedule.state.name}'),
            if (schedule.lastErrorCode != null)
              Text('Paused reason: ${schedule.lastErrorCode}'),
            Text('Time zone: ${schedule.timeZoneId}'),
            Text('Next run (UTC): ${schedule.nextRunUtc.toIso8601String()}'),
            Text(
              schedule.intervalDays == null
                  ? 'One-time'
                  : 'Every ${schedule.intervalDays} day(s), up to ${schedule.maximumOccurrences} occurrences',
            ),
            Text('Missed-run policy: ${schedule.missedPolicy.name}'),
            if (!isTerminal)
              Wrap(
                spacing: 8,
                children: [
                  OutlinedButton(
                    key: ValueKey(
                      'stage079-${isPaused ? 'resume' : 'pause'}-${schedule.scheduleId}',
                    ),
                    onPressed: _saving || busy || _busyScheduleId != null
                        ? null
                        : () => _runAction(
                            schedule.scheduleId,
                            isPaused
                                ? widget.resumeSchedule
                                : widget.pauseSchedule,
                            isPaused ? 'Schedule resumed.' : 'Schedule paused.',
                          ),
                    child: Text(isPaused ? 'Resume' : 'Pause'),
                  ),
                  TextButton(
                    key: ValueKey('stage079-cancel-${schedule.scheduleId}'),
                    onPressed: _saving || busy || _busyScheduleId != null
                        ? null
                        : () => _confirmCancel(schedule),
                    child: const Text('Cancel'),
                  ),
                ],
              ),
            if (busy) const LinearProgressIndicator(),
          ],
        ),
      ),
    );
  }
}
