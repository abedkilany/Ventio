import 'package:flutter/material.dart';

import '../application_manager/local_extension_store.dart';
import '../jobs/stage079_local_schedule.dart';
import 'stage079_schedule_controls.dart';

/// Store-backed S079 management surface. Lists and actions are authorized by
/// the store on every call; the widget never sees queued job payloads.
class Stage079ScheduleManagementPage extends StatefulWidget {
  const Stage079ScheduleManagementPage({required this.store, super.key});

  final LocalExtensionStore store;

  @override
  State<Stage079ScheduleManagementPage> createState() =>
      _Stage079ScheduleManagementPageState();
}

class _Stage079ScheduleManagementPageState
    extends State<Stage079ScheduleManagementPage> {
  late Future<List<LocalScheduleSnapshot>> _schedules;

  @override
  void initState() {
    super.initState();
    _schedules = widget.store.schedules.listOwned();
  }

  void _reload() {
    if (!mounted) return;
    setState(() => _schedules = widget.store.schedules.listOwned());
  }

  @override
  Widget build(
    BuildContext context,
  ) => FutureBuilder<List<LocalScheduleSnapshot>>(
    future: _schedules,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const Center(child: CircularProgressIndicator());
      }
      if (snapshot.hasError) {
        return Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text('Schedules are unavailable under the current policy.'),
          ),
        );
      }
      return Stage079ScheduleControls(
        visibleSchedules: snapshot.data ?? const <LocalScheduleSnapshot>[],
        jobTypeOptions: widget.store.supportedLocalScheduleJobTypes.toList(),
        createSchedule: (draft) async {
          await widget.store.schedules.create(
            jobType: draft.jobType,
            payload: draft.payload,
            idempotencyPrefix: draft.idempotencyPrefix,
            timeZoneId: draft.timeZoneId,
            firstOccurrenceLocal: draft.firstOccurrenceLocal,
            missedRunPolicy: draft.missedPolicy,
            maxCatchUp: draft.maxCatchUp,
            recurrence: draft.recurrence,
          );
          _reload();
        },
        pauseSchedule: (id) async {
          await widget.store.schedules.pause(id);
          _reload();
        },
        resumeSchedule: (id) async {
          await widget.store.schedules.resume(id);
          _reload();
        },
        cancelSchedule: (id) async {
          await widget.store.schedules.cancel(id);
          _reload();
        },
      );
    },
  );
}
