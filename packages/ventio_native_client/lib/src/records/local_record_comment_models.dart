import 'package:ventio_core/ventio_core.dart';

import 'local_record_models.dart';

/// Stable local context for a commentable record. A record id alone is never
/// sufficient to authorize or locate comments.
class LocalRecordCommentTarget {
  const LocalRecordCommentTarget({
    required this.workspaceId,
    required this.moduleId,
    required this.docTypeName,
    required this.recordId,
    required this.scope,
  });

  final String workspaceId;
  final String moduleId;
  final String docTypeName;
  final String recordId;
  final RecordScope scope;

  void validate() {
    for (final value in [workspaceId, moduleId, docTypeName, recordId]) {
      if (value.trim().isEmpty || value.length > 256) {
        throw ArgumentError('A complete local record context is required.');
      }
    }
    scope.validate();
  }

  List<Object?> get databaseKey => [
    workspaceId,
    moduleId,
    docTypeName,
    recordId,
    scope.organizationId,
    scope.companyId,
    scope.branchId,
  ];
}

class LocalRecordComment {
  const LocalRecordComment({
    required this.commentId,
    required this.target,
    required this.authorUserId,
    required this.body,
    required this.createdAtUtc,
    required this.updatedAtUtc,
    this.deletedAtUtc,
    this.parentCommentId,
  });

  final String commentId;
  final LocalRecordCommentTarget target;
  final String authorUserId;
  final String body;
  final DateTime createdAtUtc;
  final DateTime updatedAtUtc;
  final DateTime? deletedAtUtc;
  final String? parentCommentId;
}

class LocalRecordCommentHistoryEntry {
  const LocalRecordCommentHistoryEntry({
    required this.eventId,
    required this.commentId,
    required this.actorUserId,
    required this.action,
    required this.occurredAtUtc,
    this.previousBody,
    this.nextBody,
  });

  final String eventId;
  final String commentId;
  final String actorUserId;
  final String action;
  final DateTime occurredAtUtc;
  final String? previousBody;
  final String? nextBody;
}
