import 'package:flutter_test/flutter_test.dart';
import 'package:ventio_native_client/src/application_runtime/stage093_report_schedule_policy.dart';
import 'package:ventio_native_client/src/records/local_record_models.dart';

void main() {
  final start = DateTime.utc(2026, 12, 6, 9);

  group('Stage093ReportScheduleRequest', () {
    test('round trips only bounded report and destination data', () {
      final request = Stage093ReportScheduleRequest(
        moduleId: 'inventory',
        reportId: 'stock_summary',
        reportVersion: '1.2.0',
        outputFormat: 'csv',
        destinationProfileId: stage093DocumentsReportsProfile,
        scope: const RecordScope(
          organizationId: 'org-1',
          companyId: 'co-1',
          branchId: 'br-1',
        ),
        filters: const {'warehouse': 'north', 'includeInactive': false},
        retentionDays: 90,
      );

      expect(
        Stage093ReportScheduleRequest.fromPayload(
          request.toPayload(),
        ).toPayload(),
        request.toPayload(),
      );
      expect(request.toPayload(), isNot(contains('userId')));
      expect(request.toPayload(), isNot(contains('destinationPath')));
      final scheduledAt = DateTime.utc(2026, 12, 7, 9);
      final occurrence = Stage093ReportScheduleRequest.fromJobPayload({
        ...request.toPayload(),
        'scheduleId': 'schedule-1',
        'eventId': 'schedule-1:${scheduledAt.toIso8601String()}',
        'occurredAtUtc': scheduledAt.toIso8601String(),
      });
      expect(occurrence.request.toPayload(), request.toPayload());
      expect(occurrence.eventId, 'schedule-1:${scheduledAt.toIso8601String()}');
    });

    test(
      'S093-REG01 accepts a digit-leading schedule UUID only in occurrence identity',
      () {
        final request = Stage093ReportScheduleRequest(
          moduleId: 'inventory',
          reportId: 'stock_summary',
          reportVersion: '1.2.0',
          outputFormat: 'csv',
          destinationProfileId: stage093DocumentsReportsProfile,
          scope: const RecordScope(
            organizationId: 'org-1',
            companyId: 'co-1',
            branchId: 'br-1',
          ),
          filters: const {},
          retentionDays: 90,
        ).toPayload();
        const id = '12345678-1234-4abc-8def-123456789abc';
        final occurredAt = start.toIso8601String();
        Map<String, Object?> occurrence(String scheduleId) => {
          ...request,
          'scheduleId': scheduleId,
          'eventId': '$scheduleId:$occurredAt',
          'occurredAtUtc': occurredAt,
        };
        expect(
          Stage093ReportScheduleRequest.fromJobPayload(
            occurrence(id),
          ).scheduleId,
          id,
        );
        expect(
          () => Stage093ReportScheduleRequest.fromJobPayload(
            occurrence('1-invalid'),
          ),
          throwsFormatException,
        );
        expect(
          () => Stage093ReportScheduleRequest.fromJobPayload({
            ...occurrence(id),
            'eventId': 'different:$occurredAt',
          }),
          throwsFormatException,
        );
        expect(
          () => Stage093ReportScheduleRequest.fromPayload({
            ...request,
            'moduleId': id,
          }),
          throwsFormatException,
        );
      },
    );

    test('rejects unknown fields, raw paths and structured filter values', () {
      final valid = Stage093ReportScheduleRequest(
        moduleId: 'inventory',
        reportId: 'stock_summary',
        reportVersion: '1.2.0',
        outputFormat: 'pdf',
        destinationProfileId: stage093DocumentsReportsProfile,
        scope: const RecordScope(
          organizationId: 'org-1',
          companyId: 'co-1',
          branchId: 'br-1',
        ),
        filters: const {},
        retentionDays: 90,
      ).toPayload();

      expect(
        () => Stage093ReportScheduleRequest.fromPayload({
          ...valid,
          'userId': 'other',
        }),
        throwsFormatException,
      );
      expect(
        () => Stage093ReportScheduleRequest(
          moduleId: 'inventory',
          reportId: 'stock_summary',
          reportVersion: '1.2.0',
          outputFormat: 'pdf',
          destinationProfileId: '../outside',
          scope: const RecordScope(
            organizationId: 'org-1',
            companyId: 'co-1',
            branchId: 'br-1',
          ),
          filters: const {},
          retentionDays: 90,
        ),
        throwsFormatException,
      );
      expect(
        () => Stage093ReportScheduleRequest(
          moduleId: 'inventory',
          reportId: 'stock_summary',
          reportVersion: '1.2.0',
          outputFormat: 'pdf',
          destinationProfileId: stage093DocumentsReportsProfile,
          scope: const RecordScope(
            organizationId: 'org-1',
            companyId: 'co-1',
            branchId: 'br-1',
          ),
          filters: const {
            'warehouse': ['north'],
          },
          retentionDays: 90,
        ),
        throwsFormatException,
      );
    });
  });

  group('LocalReportScheduleTiming', () {
    test('does not consume a due run while the app is inactive', () {
      final timing = LocalReportScheduleTiming(
        interval: const Duration(hours: 1),
        nextOccurrence: start,
        missedRunPolicy: LocalReportMissedRunPolicy.runOnce,
      );

      final decision = timing.plan(
        now: start.add(const Duration(hours: 5)),
        applicationActive: false,
      );

      expect(decision.occurrence, isNull);
      expect(decision.nextOccurrence, start);
    });

    test('run once catches up one occurrence and skips the backlog', () {
      final timing = LocalReportScheduleTiming(
        interval: const Duration(hours: 1),
        nextOccurrence: start,
        missedRunPolicy: LocalReportMissedRunPolicy.runOnce,
      );

      final decision = timing.plan(
        now: start.add(const Duration(hours: 4, minutes: 30)),
        applicationActive: true,
      );

      expect(decision.occurrence, start);
      expect(decision.nextOccurrence, start.add(const Duration(hours: 5)));
    });

    test('skip policy advances past overdue occurrences without replay', () {
      final timing = LocalReportScheduleTiming(
        interval: const Duration(minutes: 30),
        nextOccurrence: start,
        missedRunPolicy: LocalReportMissedRunPolicy.skip,
      );

      final decision = timing.plan(
        now: start.add(const Duration(minutes: 95)),
        applicationActive: true,
      );

      expect(decision.occurrence, isNull);
      expect(decision.nextOccurrence, start.add(const Duration(minutes: 120)));
    });

    test('leaves a future occurrence unchanged', () {
      final due = start.add(const Duration(minutes: 20));
      final timing = LocalReportScheduleTiming(
        interval: const Duration(hours: 1),
        nextOccurrence: due,
        missedRunPolicy: LocalReportMissedRunPolicy.runOnce,
      );

      final decision = timing.plan(now: start, applicationActive: true);

      expect(decision.occurrence, isNull);
      expect(decision.nextOccurrence, due);
    });

    test('normalizes times to UTC and creates a stable occurrence key', () {
      final timing = LocalReportScheduleTiming(
        interval: const Duration(hours: 1),
        nextOccurrence: start,
        missedRunPolicy: LocalReportMissedRunPolicy.runOnce,
      );
      final first = timing.plan(now: start, applicationActive: true);
      final repeated = timing.plan(now: start, applicationActive: true);

      expect(
        first.occurrenceKey('schedule-1'),
        'schedule-1:${start.toIso8601String()}',
      );
      expect(
        repeated.occurrenceKey('schedule-1'),
        first.occurrenceKey('schedule-1'),
      );
    });

    test('rejects unbounded or excessively frequent cadence', () {
      expect(
        () => LocalReportScheduleTiming(
          interval: const Duration(minutes: 4),
          nextOccurrence: start,
          missedRunPolicy: LocalReportMissedRunPolicy.skip,
        ),
        throwsArgumentError,
      );
      expect(
        () => LocalReportScheduleTiming(
          interval: const Duration(days: 366),
          nextOccurrence: start,
          missedRunPolicy: LocalReportMissedRunPolicy.skip,
        ),
        throwsArgumentError,
      );
    });
  });
}
