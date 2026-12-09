import '../jobs/stage079_local_schedule.dart';
import '../records/local_record_models.dart';

/// Deterministic, bounded cadence and missed-run policy for local report
/// schedules. Persistence, report authorization, export and lifecycle wiring
/// remain owned by their respective application boundaries.
enum LocalReportMissedRunPolicy { skip, runOnce }

const stage093ReportScheduleJobType = 'report.scheduled';
const stage093DocumentsReportsProfile = 'documents_ventio_reports';

/// Validated, data-only input for one scheduled report. The owner identity is
/// deliberately absent: S079 binds it to the authenticated schedule owner and
/// rechecks that identity when the occurrence is enqueued and executed.
final class Stage093ReportScheduleRequest {
  Stage093ReportScheduleRequest({
    required this.moduleId,
    required this.reportId,
    required this.reportVersion,
    required this.outputFormat,
    required this.destinationProfileId,
    required this.scope,
    required Map<String, Object?> filters,
    required this.retentionDays,
  }) : filters = Map<String, Object?>.unmodifiable(filters) {
    if (!_identifier.hasMatch(moduleId) ||
        !_identifier.hasMatch(reportId) ||
        !_version.hasMatch(reportVersion) ||
        !{'csv', 'pdf'}.contains(outputFormat) ||
        destinationProfileId != stage093DocumentsReportsProfile ||
        filters.length > maximumFilters ||
        filters.keys.any((key) => !_identifier.hasMatch(key)) ||
        filters.values.any((value) => !_supportedFilterValue(value)) ||
        retentionDays < 0 || retentionDays > maximumRetentionDays) {
      throw const FormatException('Invalid scheduled report request.');
    }
    try {
      scope.validate();
    } on ArgumentError {
      throw const FormatException('Invalid scheduled report scope.');
    }
  }

  static const maximumFilters = 10;
  static const maximumRetentionDays = 3650;
  static final _identifier = RegExp(r'^[A-Za-z][A-Za-z0-9_.-]{0,79}
  static final _version = RegExp(r'^[0-9]+\.[0-9]+\.[0-9]+(?:[-+][A-Za-z0-9.-]+)?$');

  final String moduleId;
  final String reportId;
  final String reportVersion;
  final String outputFormat;

  /// A trusted, user-owned destination profile key. Raw paths never enter the
  /// durable job payload; the file publisher resolves it under an approved
  /// local root and rejects links/path traversal.
  final String destinationProfileId;
  final RecordScope scope;
  final Map<String, Object?> filters;
  final int retentionDays;

  Map<String, Object?> toPayload() => Map.unmodifiable({
    'moduleId': moduleId,
    'reportId': reportId,
    'reportVersion': reportVersion,
    'outputFormat': outputFormat,
    'destinationProfileId': destinationProfileId,
    'scope': {
      'organizationId': scope.organizationId,
      'companyId': scope.companyId,
      'branchId': scope.branchId,
    },
    'filters': filters,
    'retentionDays': retentionDays,
  });

  static Stage093ReportScheduleRequest fromPayload(Map<String, Object?> payload) {
    const expected = {
      'moduleId', 'reportId', 'reportVersion', 'outputFormat',
      'destinationProfileId', 'filters', 'retentionDays', 'scope',
    };
    if (payload.length != expected.length ||
        !payload.keys.toSet().containsAll(expected)) {
      throw const FormatException('Invalid scheduled report payload.');
    }
    final rawFilters = payload['filters'];
    final rawScope = payload['scope'];
    if (rawFilters is! Map || rawFilters.keys.any((key) => key is! String)) {
      throw const FormatException('Invalid scheduled report filters.');
    }
    if (rawScope is! Map || rawScope.keys.any((key) => key is! String) ||
        rawScope.keys.toSet().length != 3 ||
        !rawScope.keys.toSet().containsAll(const {
          'organizationId', 'companyId', 'branchId',
        }) ||
        rawScope.values.any((value) => value is! String)) {
      throw const FormatException('Invalid scheduled report scope.');
    }
    final values = <String, Object?>{};
    for (final entry in rawFilters.entries) {
      values[entry.key as String] = entry.value;
    }
    final retention = payload['retentionDays'];
    if (payload['moduleId'] is! String || payload['reportId'] is! String ||
        payload['reportVersion'] is! String || payload['outputFormat'] is! String ||
        payload['destinationProfileId'] is! String || retention is! int) {
      throw const FormatException('Invalid scheduled report payload.');
    }
    return Stage093ReportScheduleRequest(
      moduleId: payload['moduleId']! as String,
      reportId: payload['reportId']! as String,
      reportVersion: payload['reportVersion']! as String,
      outputFormat: payload['outputFormat']! as String,
      destinationProfileId: payload['destinationProfileId']! as String,
      scope: RecordScope(
        organizationId: rawScope['organizationId']! as String,
        companyId: rawScope['companyId']! as String,
        branchId: rawScope['branchId']! as String,
      ),
      filters: values,
      retentionDays: retention,
    );
  }

  static Stage093ScheduledReportOccurrence fromJobPayload(
    Map<String, Object?> payload,
  ) {
    final scheduleId = payload['scheduleId'];
    final eventId = payload['eventId'];
    final occurredAtRaw = payload['occurredAtUtc'];
    if (scheduleId is! String || (!_identifier.hasMatch(scheduleId) &&
            !_scheduleUuid.hasMatch(scheduleId)) ||
        eventId is! String || occurredAtRaw is! String) {
      throw const FormatException('Scheduled report occurrence is invalid.');
    }
    final occurredAt = DateTime.tryParse(occurredAtRaw);
    if (occurredAt == null || !occurredAt.isUtc ||
        eventId != '$scheduleId:${occurredAt.toIso8601String()}') {
      throw const FormatException('Scheduled report occurrence is invalid.');
    }
    final definition = Map<String, Object?>.from(payload)
      ..remove('scheduleId')
      ..remove('eventId')
      ..remove('occurredAtUtc');
    return Stage093ScheduledReportOccurrence(
      scheduleId: scheduleId,
      eventId: eventId,
      occurredAtUtc: occurredAt,
      request: fromPayload(definition),
    );
  }

  static bool _supportedFilterValue(Object? value) => switch (value) {
    null || bool() || int() => true,
    double() => value.isFinite,
    String() => value.length <= 4096 && !value.contains('\u0000'),
    _ => false,
  };
}

final class Stage093ScheduledReportOccurrence {
  const Stage093ScheduledReportOccurrence({
    required this.scheduleId,
    required this.eventId,
    required this.occurredAtUtc,
    required this.request,
  });

  final String scheduleId;
  final String eventId;
  final DateTime occurredAtUtc;
  final Stage093ReportScheduleRequest request;
}

/// A fixed-interval report schedule snapshot. Times are normalized to UTC so
/// repeated evaluation around daylight-saving transitions cannot duplicate
/// or omit an occurrence. Calendar schedules can be added by a later contract.
class LocalReportScheduleTiming {
  LocalReportScheduleTiming({
    required this.interval,
    required DateTime nextOccurrence,
    required this.missedRunPolicy,
  }) : nextOccurrence = nextOccurrence.toUtc() {
    if (interval < minimumInterval || interval > maximumInterval) {
      throw ArgumentError.value(
        interval,
        'interval',
        'Report cadence must be between five minutes and 365 days.',
      );
    }
  }

  static const minimumInterval = Duration(minutes: 5);
  static const maximumInterval = Duration(days: 365);

  final Duration interval;
  final DateTime nextOccurrence;
  final LocalReportMissedRunPolicy missedRunPolicy;

  /// Computes one bounded scheduling decision at [now]. Inactive applications
  /// do not consume occurrences. When active, catch-up never replays a backlog:
  /// `runOnce` returns the oldest due occurrence and both policies advance to
  /// the first cadence boundary strictly after now.
  LocalReportScheduleDecision plan({
    required DateTime now,
    required bool applicationActive,
  }) {
    final nowUtc = now.toUtc();
    if (!applicationActive || nowUtc.isBefore(nextOccurrence)) {
      return LocalReportScheduleDecision(
        occurrence: null,
        nextOccurrence: nextOccurrence,
      );
    }

    final elapsed = nowUtc.difference(nextOccurrence);
    final elapsedIntervals = elapsed.inMicroseconds ~/ interval.inMicroseconds;
    final next = nextOccurrence.add(interval * (elapsedIntervals + 1));
    return LocalReportScheduleDecision(
      occurrence: missedRunPolicy == LocalReportMissedRunPolicy.runOnce
          ? nextOccurrence
          : null,
      nextOccurrence: next,
    );
  }
}

/// A single schedule tick. `occurrence` is null when the app is inactive, no
/// run is due, or an overdue run is intentionally skipped. Callers must persist
/// `nextOccurrence` and deduplicate work by [occurrenceKey] atomically with
/// their occurrence ledger before generating output.
class LocalReportScheduleDecision {
  const LocalReportScheduleDecision({
    required this.occurrence,
    required this.nextOccurrence,
  });

  final DateTime? occurrence;
  final DateTime nextOccurrence;

  String occurrenceKey(String scheduleId) {
    if (scheduleId.trim().isEmpty || scheduleId.contains('\u0000')) {
      throw ArgumentError.value(scheduleId, 'scheduleId');
    }
    final scheduled = occurrence;
    if (scheduled == null) {
      throw StateError('A skipped or inactive tick has no occurrence key.');
    }
    return '$scheduleId:${scheduled.toUtc().toIso8601String()}';
  }
}

/// Binds the typed S093 payload to the existing authenticated, durable S079
/// schedule store. It does not create a timer or a second queue. The supplied
/// output formats must come from handlers actually registered with S078.
final class Stage093ScheduledReportService {
  Stage093ScheduledReportService({
    required LocalScheduleService schedules,
    required Set<String> registeredJobTypes,
    required Set<String> registeredOutputFormats,
  }) : _schedules = schedules,
       _registeredOutputFormats = Set.unmodifiable(registeredOutputFormats) {
    if (!registeredJobTypes.contains(stage093ReportScheduleJobType)) {
      throw ArgumentError.value(
        registeredJobTypes,
        'registeredJobTypes',
        'The scheduled report handler must be registered first.',
      );
    }
  }

  final LocalScheduleService _schedules;
  final Set<String> _registeredOutputFormats;

  Future<String> create({
    required Stage093ReportScheduleRequest request,
    required String idempotencyPrefix,
    required String timeZoneId,
    required DateTime firstOccurrenceLocal,
    required LocalReportMissedRunPolicy missedRunPolicy,
    int? intervalDays,
    int maximumOccurrences = 1,
  }) {
    if (!_registeredOutputFormats.contains(request.outputFormat)) {
      throw const LocalScheduleException('SCHEDULE_REPORT_FORMAT_UNAVAILABLE');
    }
    final recurrence = intervalDays == null
        ? null
        : LocalScheduleRecurrence(
            intervalDays: intervalDays,
            hour: firstOccurrenceLocal.hour,
            minute: firstOccurrenceLocal.minute,
            maximumOccurrences: maximumOccurrences,
          );
    return _schedules.create(
      jobType: stage093ReportScheduleJobType,
      payload: request.toPayload(),
      idempotencyPrefix: idempotencyPrefix,
      timeZoneId: timeZoneId,
      firstOccurrenceLocal: firstOccurrenceLocal,
      missedRunPolicy: switch (missedRunPolicy) {
        LocalReportMissedRunPolicy.skip => LocalMissedRunPolicy.skip,
        LocalReportMissedRunPolicy.runOnce => LocalMissedRunPolicy.runOnce,
      },
      recurrence: recurrence,
    );
  }
}
);
  // Schedule IDs are generated UUIDs; keep metadata identifiers stricter.
  static final _scheduleUuid = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}
  static final _version = RegExp(r'^[0-9]+\.[0-9]+\.[0-9]+(?:[-+][A-Za-z0-9.-]+)?$');

  final String moduleId;
  final String reportId;
  final String reportVersion;
  final String outputFormat;

  /// A trusted, user-owned destination profile key. Raw paths never enter the
  /// durable job payload; the file publisher resolves it under an approved
  /// local root and rejects links/path traversal.
  final String destinationProfileId;
  final RecordScope scope;
  final Map<String, Object?> filters;
  final int retentionDays;

  Map<String, Object?> toPayload() => Map.unmodifiable({
    'moduleId': moduleId,
    'reportId': reportId,
    'reportVersion': reportVersion,
    'outputFormat': outputFormat,
    'destinationProfileId': destinationProfileId,
    'scope': {
      'organizationId': scope.organizationId,
      'companyId': scope.companyId,
      'branchId': scope.branchId,
    },
    'filters': filters,
    'retentionDays': retentionDays,
  });

  static Stage093ReportScheduleRequest fromPayload(Map<String, Object?> payload) {
    const expected = {
      'moduleId', 'reportId', 'reportVersion', 'outputFormat',
      'destinationProfileId', 'filters', 'retentionDays', 'scope',
    };
    if (payload.length != expected.length ||
        !payload.keys.toSet().containsAll(expected)) {
      throw const FormatException('Invalid scheduled report payload.');
    }
    final rawFilters = payload['filters'];
    final rawScope = payload['scope'];
    if (rawFilters is! Map || rawFilters.keys.any((key) => key is! String)) {
      throw const FormatException('Invalid scheduled report filters.');
    }
    if (rawScope is! Map || rawScope.keys.any((key) => key is! String) ||
        rawScope.keys.toSet().length != 3 ||
        !rawScope.keys.toSet().containsAll(const {
          'organizationId', 'companyId', 'branchId',
        }) ||
        rawScope.values.any((value) => value is! String)) {
      throw const FormatException('Invalid scheduled report scope.');
    }
    final values = <String, Object?>{};
    for (final entry in rawFilters.entries) {
      values[entry.key as String] = entry.value;
    }
    final retention = payload['retentionDays'];
    if (payload['moduleId'] is! String || payload['reportId'] is! String ||
        payload['reportVersion'] is! String || payload['outputFormat'] is! String ||
        payload['destinationProfileId'] is! String || retention is! int) {
      throw const FormatException('Invalid scheduled report payload.');
    }
    return Stage093ReportScheduleRequest(
      moduleId: payload['moduleId']! as String,
      reportId: payload['reportId']! as String,
      reportVersion: payload['reportVersion']! as String,
      outputFormat: payload['outputFormat']! as String,
      destinationProfileId: payload['destinationProfileId']! as String,
      scope: RecordScope(
        organizationId: rawScope['organizationId']! as String,
        companyId: rawScope['companyId']! as String,
        branchId: rawScope['branchId']! as String,
      ),
      filters: values,
      retentionDays: retention,
    );
  }

  static Stage093ScheduledReportOccurrence fromJobPayload(
    Map<String, Object?> payload,
  ) {
    final scheduleId = payload['scheduleId'];
    final eventId = payload['eventId'];
    final occurredAtRaw = payload['occurredAtUtc'];
    if (scheduleId is! String || !_identifier.hasMatch(scheduleId) ||
        eventId is! String || occurredAtRaw is! String) {
      throw const FormatException('Scheduled report occurrence is invalid.');
    }
    final occurredAt = DateTime.tryParse(occurredAtRaw);
    if (occurredAt == null || !occurredAt.isUtc ||
        eventId != '$scheduleId:${occurredAt.toIso8601String()}') {
      throw const FormatException('Scheduled report occurrence is invalid.');
    }
    final definition = Map<String, Object?>.from(payload)
      ..remove('scheduleId')
      ..remove('eventId')
      ..remove('occurredAtUtc');
    return Stage093ScheduledReportOccurrence(
      scheduleId: scheduleId,
      eventId: eventId,
      occurredAtUtc: occurredAt,
      request: fromPayload(definition),
    );
  }

  static bool _supportedFilterValue(Object? value) => switch (value) {
    null || bool() || int() => true,
    double() => value.isFinite,
    String() => value.length <= 4096 && !value.contains('\u0000'),
    _ => false,
  };
}

final class Stage093ScheduledReportOccurrence {
  const Stage093ScheduledReportOccurrence({
    required this.scheduleId,
    required this.eventId,
    required this.occurredAtUtc,
    required this.request,
  });

  final String scheduleId;
  final String eventId;
  final DateTime occurredAtUtc;
  final Stage093ReportScheduleRequest request;
}

/// A fixed-interval report schedule snapshot. Times are normalized to UTC so
/// repeated evaluation around daylight-saving transitions cannot duplicate
/// or omit an occurrence. Calendar schedules can be added by a later contract.
class LocalReportScheduleTiming {
  LocalReportScheduleTiming({
    required this.interval,
    required DateTime nextOccurrence,
    required this.missedRunPolicy,
  }) : nextOccurrence = nextOccurrence.toUtc() {
    if (interval < minimumInterval || interval > maximumInterval) {
      throw ArgumentError.value(
        interval,
        'interval',
        'Report cadence must be between five minutes and 365 days.',
      );
    }
  }

  static const minimumInterval = Duration(minutes: 5);
  static const maximumInterval = Duration(days: 365);

  final Duration interval;
  final DateTime nextOccurrence;
  final LocalReportMissedRunPolicy missedRunPolicy;

  /// Computes one bounded scheduling decision at [now]. Inactive applications
  /// do not consume occurrences. When active, catch-up never replays a backlog:
  /// `runOnce` returns the oldest due occurrence and both policies advance to
  /// the first cadence boundary strictly after now.
  LocalReportScheduleDecision plan({
    required DateTime now,
    required bool applicationActive,
  }) {
    final nowUtc = now.toUtc();
    if (!applicationActive || nowUtc.isBefore(nextOccurrence)) {
      return LocalReportScheduleDecision(
        occurrence: null,
        nextOccurrence: nextOccurrence,
      );
    }

    final elapsed = nowUtc.difference(nextOccurrence);
    final elapsedIntervals = elapsed.inMicroseconds ~/ interval.inMicroseconds;
    final next = nextOccurrence.add(interval * (elapsedIntervals + 1));
    return LocalReportScheduleDecision(
      occurrence: missedRunPolicy == LocalReportMissedRunPolicy.runOnce
          ? nextOccurrence
          : null,
      nextOccurrence: next,
    );
  }
}

/// A single schedule tick. `occurrence` is null when the app is inactive, no
/// run is due, or an overdue run is intentionally skipped. Callers must persist
/// `nextOccurrence` and deduplicate work by [occurrenceKey] atomically with
/// their occurrence ledger before generating output.
class LocalReportScheduleDecision {
  const LocalReportScheduleDecision({
    required this.occurrence,
    required this.nextOccurrence,
  });

  final DateTime? occurrence;
  final DateTime nextOccurrence;

  String occurrenceKey(String scheduleId) {
    if (scheduleId.trim().isEmpty || scheduleId.contains('\u0000')) {
      throw ArgumentError.value(scheduleId, 'scheduleId');
    }
    final scheduled = occurrence;
    if (scheduled == null) {
      throw StateError('A skipped or inactive tick has no occurrence key.');
    }
    return '$scheduleId:${scheduled.toUtc().toIso8601String()}';
  }
}

/// Binds the typed S093 payload to the existing authenticated, durable S079
/// schedule store. It does not create a timer or a second queue. The supplied
/// output formats must come from handlers actually registered with S078.
final class Stage093ScheduledReportService {
  Stage093ScheduledReportService({
    required LocalScheduleService schedules,
    required Set<String> registeredJobTypes,
    required Set<String> registeredOutputFormats,
  }) : _schedules = schedules,
       _registeredOutputFormats = Set.unmodifiable(registeredOutputFormats) {
    if (!registeredJobTypes.contains(stage093ReportScheduleJobType)) {
      throw ArgumentError.value(
        registeredJobTypes,
        'registeredJobTypes',
        'The scheduled report handler must be registered first.',
      );
    }
  }

  final LocalScheduleService _schedules;
  final Set<String> _registeredOutputFormats;

  Future<String> create({
    required Stage093ReportScheduleRequest request,
    required String idempotencyPrefix,
    required String timeZoneId,
    required DateTime firstOccurrenceLocal,
    required LocalReportMissedRunPolicy missedRunPolicy,
    int? intervalDays,
    int maximumOccurrences = 1,
  }) {
    if (!_registeredOutputFormats.contains(request.outputFormat)) {
      throw const LocalScheduleException('SCHEDULE_REPORT_FORMAT_UNAVAILABLE');
    }
    final recurrence = intervalDays == null
        ? null
        : LocalScheduleRecurrence(
            intervalDays: intervalDays,
            hour: firstOccurrenceLocal.hour,
            minute: firstOccurrenceLocal.minute,
            maximumOccurrences: maximumOccurrences,
          );
    return _schedules.create(
      jobType: stage093ReportScheduleJobType,
      payload: request.toPayload(),
      idempotencyPrefix: idempotencyPrefix,
      timeZoneId: timeZoneId,
      firstOccurrenceLocal: firstOccurrenceLocal,
      missedRunPolicy: switch (missedRunPolicy) {
        LocalReportMissedRunPolicy.skip => LocalMissedRunPolicy.skip,
        LocalReportMissedRunPolicy.runOnce => LocalMissedRunPolicy.runOnce,
      },
      recurrence: recurrence,
    );
  }
}
,
  );
  static final _version = RegExp(r'^[0-9]+\.[0-9]+\.[0-9]+(?:[-+][A-Za-z0-9.-]+)?$');

  final String moduleId;
  final String reportId;
  final String reportVersion;
  final String outputFormat;

  /// A trusted, user-owned destination profile key. Raw paths never enter the
  /// durable job payload; the file publisher resolves it under an approved
  /// local root and rejects links/path traversal.
  final String destinationProfileId;
  final RecordScope scope;
  final Map<String, Object?> filters;
  final int retentionDays;

  Map<String, Object?> toPayload() => Map.unmodifiable({
    'moduleId': moduleId,
    'reportId': reportId,
    'reportVersion': reportVersion,
    'outputFormat': outputFormat,
    'destinationProfileId': destinationProfileId,
    'scope': {
      'organizationId': scope.organizationId,
      'companyId': scope.companyId,
      'branchId': scope.branchId,
    },
    'filters': filters,
    'retentionDays': retentionDays,
  });

  static Stage093ReportScheduleRequest fromPayload(Map<String, Object?> payload) {
    const expected = {
      'moduleId', 'reportId', 'reportVersion', 'outputFormat',
      'destinationProfileId', 'filters', 'retentionDays', 'scope',
    };
    if (payload.length != expected.length ||
        !payload.keys.toSet().containsAll(expected)) {
      throw const FormatException('Invalid scheduled report payload.');
    }
    final rawFilters = payload['filters'];
    final rawScope = payload['scope'];
    if (rawFilters is! Map || rawFilters.keys.any((key) => key is! String)) {
      throw const FormatException('Invalid scheduled report filters.');
    }
    if (rawScope is! Map || rawScope.keys.any((key) => key is! String) ||
        rawScope.keys.toSet().length != 3 ||
        !rawScope.keys.toSet().containsAll(const {
          'organizationId', 'companyId', 'branchId',
        }) ||
        rawScope.values.any((value) => value is! String)) {
      throw const FormatException('Invalid scheduled report scope.');
    }
    final values = <String, Object?>{};
    for (final entry in rawFilters.entries) {
      values[entry.key as String] = entry.value;
    }
    final retention = payload['retentionDays'];
    if (payload['moduleId'] is! String || payload['reportId'] is! String ||
        payload['reportVersion'] is! String || payload['outputFormat'] is! String ||
        payload['destinationProfileId'] is! String || retention is! int) {
      throw const FormatException('Invalid scheduled report payload.');
    }
    return Stage093ReportScheduleRequest(
      moduleId: payload['moduleId']! as String,
      reportId: payload['reportId']! as String,
      reportVersion: payload['reportVersion']! as String,
      outputFormat: payload['outputFormat']! as String,
      destinationProfileId: payload['destinationProfileId']! as String,
      scope: RecordScope(
        organizationId: rawScope['organizationId']! as String,
        companyId: rawScope['companyId']! as String,
        branchId: rawScope['branchId']! as String,
      ),
      filters: values,
      retentionDays: retention,
    );
  }

  static Stage093ScheduledReportOccurrence fromJobPayload(
    Map<String, Object?> payload,
  ) {
    final scheduleId = payload['scheduleId'];
    final eventId = payload['eventId'];
    final occurredAtRaw = payload['occurredAtUtc'];
    if (scheduleId is! String || !_identifier.hasMatch(scheduleId) ||
        eventId is! String || occurredAtRaw is! String) {
      throw const FormatException('Scheduled report occurrence is invalid.');
    }
    final occurredAt = DateTime.tryParse(occurredAtRaw);
    if (occurredAt == null || !occurredAt.isUtc ||
        eventId != '$scheduleId:${occurredAt.toIso8601String()}') {
      throw const FormatException('Scheduled report occurrence is invalid.');
    }
    final definition = Map<String, Object?>.from(payload)
      ..remove('scheduleId')
      ..remove('eventId')
      ..remove('occurredAtUtc');
    return Stage093ScheduledReportOccurrence(
      scheduleId: scheduleId,
      eventId: eventId,
      occurredAtUtc: occurredAt,
      request: fromPayload(definition),
    );
  }

  static bool _supportedFilterValue(Object? value) => switch (value) {
    null || bool() || int() => true,
    double() => value.isFinite,
    String() => value.length <= 4096 && !value.contains('\u0000'),
    _ => false,
  };
}

final class Stage093ScheduledReportOccurrence {
  const Stage093ScheduledReportOccurrence({
    required this.scheduleId,
    required this.eventId,
    required this.occurredAtUtc,
    required this.request,
  });

  final String scheduleId;
  final String eventId;
  final DateTime occurredAtUtc;
  final Stage093ReportScheduleRequest request;
}

/// A fixed-interval report schedule snapshot. Times are normalized to UTC so
/// repeated evaluation around daylight-saving transitions cannot duplicate
/// or omit an occurrence. Calendar schedules can be added by a later contract.
class LocalReportScheduleTiming {
  LocalReportScheduleTiming({
    required this.interval,
    required DateTime nextOccurrence,
    required this.missedRunPolicy,
  }) : nextOccurrence = nextOccurrence.toUtc() {
    if (interval < minimumInterval || interval > maximumInterval) {
      throw ArgumentError.value(
        interval,
        'interval',
        'Report cadence must be between five minutes and 365 days.',
      );
    }
  }

  static const minimumInterval = Duration(minutes: 5);
  static const maximumInterval = Duration(days: 365);

  final Duration interval;
  final DateTime nextOccurrence;
  final LocalReportMissedRunPolicy missedRunPolicy;

  /// Computes one bounded scheduling decision at [now]. Inactive applications
  /// do not consume occurrences. When active, catch-up never replays a backlog:
  /// `runOnce` returns the oldest due occurrence and both policies advance to
  /// the first cadence boundary strictly after now.
  LocalReportScheduleDecision plan({
    required DateTime now,
    required bool applicationActive,
  }) {
    final nowUtc = now.toUtc();
    if (!applicationActive || nowUtc.isBefore(nextOccurrence)) {
      return LocalReportScheduleDecision(
        occurrence: null,
        nextOccurrence: nextOccurrence,
      );
    }

    final elapsed = nowUtc.difference(nextOccurrence);
    final elapsedIntervals = elapsed.inMicroseconds ~/ interval.inMicroseconds;
    final next = nextOccurrence.add(interval * (elapsedIntervals + 1));
    return LocalReportScheduleDecision(
      occurrence: missedRunPolicy == LocalReportMissedRunPolicy.runOnce
          ? nextOccurrence
          : null,
      nextOccurrence: next,
    );
  }
}

/// A single schedule tick. `occurrence` is null when the app is inactive, no
/// run is due, or an overdue run is intentionally skipped. Callers must persist
/// `nextOccurrence` and deduplicate work by [occurrenceKey] atomically with
/// their occurrence ledger before generating output.
class LocalReportScheduleDecision {
  const LocalReportScheduleDecision({
    required this.occurrence,
    required this.nextOccurrence,
  });

  final DateTime? occurrence;
  final DateTime nextOccurrence;

  String occurrenceKey(String scheduleId) {
    if (scheduleId.trim().isEmpty || scheduleId.contains('\u0000')) {
      throw ArgumentError.value(scheduleId, 'scheduleId');
    }
    final scheduled = occurrence;
    if (scheduled == null) {
      throw StateError('A skipped or inactive tick has no occurrence key.');
    }
    return '$scheduleId:${scheduled.toUtc().toIso8601String()}';
  }
}

/// Binds the typed S093 payload to the existing authenticated, durable S079
/// schedule store. It does not create a timer or a second queue. The supplied
/// output formats must come from handlers actually registered with S078.
final class Stage093ScheduledReportService {
  Stage093ScheduledReportService({
    required LocalScheduleService schedules,
    required Set<String> registeredJobTypes,
    required Set<String> registeredOutputFormats,
  }) : _schedules = schedules,
       _registeredOutputFormats = Set.unmodifiable(registeredOutputFormats) {
    if (!registeredJobTypes.contains(stage093ReportScheduleJobType)) {
      throw ArgumentError.value(
        registeredJobTypes,
        'registeredJobTypes',
        'The scheduled report handler must be registered first.',
      );
    }
  }

  final LocalScheduleService _schedules;
  final Set<String> _registeredOutputFormats;

  Future<String> create({
    required Stage093ReportScheduleRequest request,
    required String idempotencyPrefix,
    required String timeZoneId,
    required DateTime firstOccurrenceLocal,
    required LocalReportMissedRunPolicy missedRunPolicy,
    int? intervalDays,
    int maximumOccurrences = 1,
  }) {
    if (!_registeredOutputFormats.contains(request.outputFormat)) {
      throw const LocalScheduleException('SCHEDULE_REPORT_FORMAT_UNAVAILABLE');
    }
    final recurrence = intervalDays == null
        ? null
        : LocalScheduleRecurrence(
            intervalDays: intervalDays,
            hour: firstOccurrenceLocal.hour,
            minute: firstOccurrenceLocal.minute,
            maximumOccurrences: maximumOccurrences,
          );
    return _schedules.create(
      jobType: stage093ReportScheduleJobType,
      payload: request.toPayload(),
      idempotencyPrefix: idempotencyPrefix,
      timeZoneId: timeZoneId,
      firstOccurrenceLocal: firstOccurrenceLocal,
      missedRunPolicy: switch (missedRunPolicy) {
        LocalReportMissedRunPolicy.skip => LocalMissedRunPolicy.skip,
        LocalReportMissedRunPolicy.runOnce => LocalMissedRunPolicy.runOnce,
      },
      recurrence: recurrence,
    );
  }
}
