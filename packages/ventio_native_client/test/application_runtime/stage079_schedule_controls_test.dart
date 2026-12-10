import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio_native_client/src/application_runtime/stage079_schedule_controls.dart';
import 'package:ventio_native_client/src/jobs/stage079_local_schedule.dart';

LocalScheduleSnapshot _snapshot({
  String scheduleId = 'schedule-1',
  LocalScheduleState state = LocalScheduleState.active,
}) => LocalScheduleSnapshot(
  scheduleId: scheduleId,
  jobType: 'report.generate',
  timeZoneId: 'America/New_York',
  firstOccurrenceLocal: DateTime(2026, 12, 6, 9, 30),
  nextRunUtc: DateTime.utc(2026, 12, 6, 14, 30),
  intervalDays: null,
  hour: null,
  minute: null,
  maximumOccurrences: 1,
  enqueuedOccurrences: 0,
  missedPolicy: LocalMissedRunPolicy.skip,
  maxCatchUp: 1,
  state: state,
);

Widget _app({
  List<LocalScheduleSnapshot> schedules = const [],
  Stage079ScheduleCreator? create,
  Stage079ScheduleAction? pause,
  Stage079ScheduleAction? resume,
  Stage079ScheduleAction? cancel,
}) => MaterialApp(
  home: Scaffold(
    body: Stage079ScheduleControls(
      visibleSchedules: schedules,
      jobTypeOptions: const ['report.generate'],
      createSchedule: create ?? (_) async {},
      pauseSchedule: pause ?? (_) async {},
      resumeSchedule: resume ?? (_) async {},
      cancelSchedule: cancel ?? (_) async {},
    ),
  ),
);

void main() {
  testWidgets('renders payload-free visible schedules and invokes controls', (
    tester,
  ) async {
    final actions = <String>[];
    await tester.pumpWidget(
      _app(
        schedules: [_snapshot()],
        pause: (id) async {
          actions.add('pause:$id');
        },
        cancel: (id) async {
          actions.add('cancel:$id');
        },
      ),
    );

    expect(
      find.descendant(
        of: find.byKey(const ValueKey('stage079-schedule-schedule-1')),
        matching: find.text('report.generate'),
      ),
      findsOneWidget,
    );
    expect(
      find.textContaining('UTC): 2026-12-06T14:30:00.000Z'),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('stage079-pause-schedule-1')),
      findsOneWidget,
    );
    expect(find.textContaining('payload_json'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('stage079-pause-schedule-1')));
    await tester.pumpAndSettle();
    expect(actions, ['pause:schedule-1']);

    await tester.tap(find.byKey(const ValueKey('stage079-cancel-schedule-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel schedule'));
    await tester.pumpAndSettle();
    expect(actions, ['pause:schedule-1', 'cancel:schedule-1']);
  });

  testWidgets('validates and sends a bounded recurring draft', (tester) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    Stage079ScheduleDraft? draft;
    await tester.pumpWidget(
      _app(
        create: (value) async {
          draft = value;
        },
      ),
    );
    await tester.enterText(
      find.byKey(const ValueKey('stage079-local-date-time')),
      '2026-12-06 09:30',
    );
    await tester.enterText(
      find.byKey(const ValueKey('stage079-time-zone')),
      'America/New_York',
    );
    await tester.enterText(
      find.byKey(const ValueKey('stage079-idempotency-prefix')),
      'daily-report',
    );
    await tester.enterText(
      find.byKey(const ValueKey('stage079-payload-json')),
      '{"record":"r1"}',
    );
    await tester.tap(find.byKey(const ValueKey('stage079-recurrence-enabled')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('stage079-recurrence-days')),
      '2',
    );
    await tester.enterText(
      find.byKey(const ValueKey('stage079-recurrence-maximum')),
      '8',
    );
    final missedPolicy = find.byKey(const ValueKey('stage079-missed-policy'));
    await tester.scrollUntilVisible(
      missedPolicy,
      100,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(missedPolicy);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Catch up bounded runs').last);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('stage079-max-catch-up')),
      '3',
    );

    final createButton = find.byKey(const ValueKey('stage079-create-button'));
    await tester.scrollUntilVisible(
      createButton,
      100,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(createButton);
    await tester.pumpAndSettle();
    expect(draft, isNotNull);
    expect(draft!.jobType, 'report.generate');
    expect(draft!.payload, {'record': 'r1'});
    expect(draft!.idempotencyPrefix, 'daily-report');
    expect(draft!.timeZoneId, 'America/New_York');
    expect(draft!.firstOccurrenceLocal.hour, 9);
    expect(draft!.firstOccurrenceLocal.minute, 30);
    expect(draft!.recurrence!.intervalDays, 2);
    expect(draft!.recurrence!.maximumOccurrences, 8);
    expect(draft!.missedPolicy, LocalMissedRunPolicy.catchUp);
    expect(draft!.maxCatchUp, 3);
  });

  testWidgets(
    'shows validation and safe action errors without exception detail',
    (tester) async {
      tester.view.physicalSize = const Size(800, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      var createCalls = 0;
      await tester.pumpWidget(
        _app(
          schedules: [_snapshot(state: LocalScheduleState.paused)],
          create: (_) async {
            createCalls++;
          },
          resume: (_) async => throw StateError('private database detail'),
        ),
      );

      final createButton = find.byKey(const ValueKey('stage079-create-button'));
      await tester.scrollUntilVisible(
        createButton,
        100,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(createButton);
      await tester.pumpAndSettle();
      expect(createCalls, 0);
      expect(find.textContaining('valid local date and time'), findsOneWidget);

      await tester.tap(
        find.byKey(const ValueKey('stage079-resume-schedule-1')),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('no longer be available'), findsOneWidget);
      expect(find.textContaining('private database detail'), findsNothing);
    },
  );
}
