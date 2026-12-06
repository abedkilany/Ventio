/// A notification target is a stable local record identity. It intentionally
/// carries no record payload; presentation must reload the record after access
/// is checked again.
class Stage081NotificationTarget {
  const Stage081NotificationTarget({
    required this.workspaceId,
    required this.moduleId,
    required this.docTypeName,
    required this.recordId,
    required this.organizationId,
    required this.companyId,
    required this.branchId,
  });

  final String workspaceId;
  final String moduleId;
  final String docTypeName;
  final String recordId;
  final String organizationId;
  final String companyId;
  final String branchId;

  void validate() {
    for (final value in [
      workspaceId,
      moduleId,
      docTypeName,
      recordId,
      organizationId,
      companyId,
      branchId,
    ]) {
      if (value.trim().isEmpty || value.length > 256) {
        throw ArgumentError('A complete local notification target is required.');
      }
    }
  }

  List<Object?> get databaseKey => [
    workspaceId,
    moduleId,
    docTypeName,
    recordId,
    organizationId,
    companyId,
    branchId,
  ];

  factory Stage081NotificationTarget.fromRow(Map<String, Object?> row) =>
      Stage081NotificationTarget(
        workspaceId: row['workspace_id']! as String,
        moduleId: row['module_id']! as String,
        docTypeName: row['doctype_name']! as String,
        recordId: row['record_id']! as String,
        organizationId: row['organization_id']! as String,
        companyId: row['company_id']! as String,
        branchId: row['branch_id']! as String,
      );
}

class Stage081Notification {
  const Stage081Notification({
    required this.notificationId,
    required this.workspaceId,
    required this.recipientUserId,
    required this.deduplicationKey,
    required this.kind,
    required this.title,
    required this.message,
    required this.createdAtUtc,
    required this.isRead,
    required this.isDismissed,
    this.target,
  });

  final String notificationId;
  final String workspaceId;
  final String recipientUserId;
  final String deduplicationKey;
  final String kind;
  final String title;
  final String message;
  final DateTime createdAtUtc;
  final bool isRead;
  final bool isDismissed;
  final Stage081NotificationTarget? target;
}

/// Schedules are local and durable. [alert] is only materialized once due;
/// the caller must supply a stable deduplication key across retries.
class Stage081ScheduledAlert {
  const Stage081ScheduledAlert({
    required this.alertId,
    required this.workspaceId,
    required this.recipientUserId,
    required this.deduplicationKey,
    required this.kind,
    required this.dueAtUtc,
    this.target,
  });

  final String alertId;
  final String workspaceId;
  final String recipientUserId;
  final String deduplicationKey;
  final String kind;
  final DateTime dueAtUtc;
  final Stage081NotificationTarget? target;
}

/// A stable key was reused for a semantically different notification request.
class Stage081NotificationConflictException implements Exception {
  const Stage081NotificationConflictException(this.deduplicationKey);

  final String deduplicationKey;

  @override
  String toString() =>
      'Stage081NotificationConflictException: deduplication key is already '
      'bound to a different request.';
}
