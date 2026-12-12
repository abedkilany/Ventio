// S093 report execution status UI source cases. NOT_RUN under D-FINAL16-011.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/application_runtime/stage093_report_schedule_authoring.dart';

void main() {
  const panelKey = ValueKey('stage093-status-panel-test');
  Widget host(AsyncSnapshot<List<Stage093ReportExecutionSnapshot>> snapshot) =>
      MaterialApp(
        home: Scaffold(
          body: Stage093ReportExecutionStatusPanel(
            key: panelKey,
            snapshot: snapshot,
          ),
        ),
      );

  testWidgets('execution panel exposes loading, error, and empty states', (
    tester,
  ) async {
    await tester.pumpWidget(host(const AsyncSnapshot.waiting()));
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    await tester.pumpWidget(
      host(
        AsyncSnapshot.withError(
          ConnectionState.done,
          StateError('private exception details'),
        ),
      ),
    );
    expect(find.textContaining('private exception details'), findsNothing);
    expect(
      find.byKey(const ValueKey('stage093-executions-error')),
      findsOneWidget,
    );

    await tester.pumpWidget(
      host(
        const AsyncSnapshot.withData(
          ConnectionState.done,
          <Stage093ReportExecutionSnapshot>[],
        ),
      ),
    );
    expect(
      find.byKey(const ValueKey('stage093-executions-empty')),
      findsOneWidget,
    );
  });

  testWidgets(
    'status displays retry timing and only redacted safe error codes',
    (tester) async {
      final now = DateTime.utc(2026, 12, 7, 9);
      final execution = Stage093ReportExecutionSnapshot(
        eventId: 'event-1',
        scheduleId: 'schedule-1',
        state: Stage093ReportExecutionState.retry,
        attemptCount: 2,
        createdAtUtc: now,
        updatedAtUtc: now,
        nextAttemptAtUtc: now.add(const Duration(minutes: 5)),
        outputFormat: 'csv',
        lastErrorCode: 'SCHEDULE_REPORT_RETRY',
      );
      await tester.pumpWidget(
        host(AsyncSnapshot.withData(ConnectionState.done, [execution])),
      );

      expect(find.textContaining('Retry scheduled · CSV'), findsOneWidget);
      expect(find.textContaining('attempt 2'), findsOneWidget);
      expect(find.textContaining('Retry at'), findsOneWidget);
      final retryAt = now.add(const Duration(minutes: 5)).toLocal();
      final localizations = MaterialLocalizations.of(
        tester.element(find.byType(ListTile)),
      );
      final expectedRetryTime =
          '${localizations.formatMediumDate(retryAt)} · '
          '${localizations.formatTimeOfDay(TimeOfDay.fromDateTime(retryAt))}';
      expect(
        find.textContaining('Retry at $expectedRetryTime'),
        findsOneWidget,
      );
      expect(
        find.textContaining(
          'Needs attention. Check access and output availability.',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('SCHEDULE_REPORT_RETRY'), findsNothing);
      expect(find.textContaining('private details / path'), findsNothing);

      final otherStates = [
        Stage093ReportExecutionState.pending,
        Stage093ReportExecutionState.running,
        Stage093ReportExecutionState.completed,
        Stage093ReportExecutionState.failed,
      ];
      await tester.pumpWidget(
        host(
          AsyncSnapshot.withData(ConnectionState.done, [
            for (var index = 0; index < otherStates.length; index++)
              Stage093ReportExecutionSnapshot(
                eventId: 'state-$index',
                scheduleId: 'schedule-1',
                state: otherStates[index],
                attemptCount: index,
                createdAtUtc: now,
                updatedAtUtc: now,
                nextAttemptAtUtc: null,
                outputFormat: 'csv',
                lastErrorCode: null,
              ),
          ]),
        ),
      );
      for (final label in const [
        'Pending · CSV',
        'Running · CSV',
        'Completed · CSV',
        'Failed · CSV',
      ]) {
        expect(find.textContaining(label), findsOneWidget);
      }

      await tester.pumpWidget(
        host(
          AsyncSnapshot.withData(ConnectionState.done, [
            Stage093ReportExecutionSnapshot(
              eventId: 'event-2',
              scheduleId: 'schedule-1',
              state: Stage093ReportExecutionState.failed,
              attemptCount: 3,
              createdAtUtc: now,
              updatedAtUtc: now,
              nextAttemptAtUtc: null,
              outputFormat: 'pdf',
              lastErrorCode: 'private details / path',
            ),
          ]),
        ),
      );
      expect(find.textContaining('private details / path'), findsNothing);
      expect(
        find.textContaining(
          'Needs attention. Check access and output availability.',
        ),
        findsOneWidget,
      );
    },
  );
}
