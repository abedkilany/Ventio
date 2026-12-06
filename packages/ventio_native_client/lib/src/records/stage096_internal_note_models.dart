import 'local_record_comment_models.dart';

/// A note is bound to the full record scope and to an explicit audience key.
/// It is stored separately from ordinary comments and must never be rendered
/// by the comments surface.
class LocalInternalNote {
  const LocalInternalNote({
    required this.noteId,
    required this.target,
    required this.visibilityScopeId,
    required this.authorUserId,
    required this.body,
    required this.createdAtUtc,
    required this.updatedAtUtc,
    this.deletedAtUtc,
  });

  final String noteId;
  final LocalRecordCommentTarget target;
  final String visibilityScopeId;
  final String authorUserId;
  final String body;
  final DateTime createdAtUtc;
  final DateTime updatedAtUtc;
  final DateTime? deletedAtUtc;
}

/// Content-free audit data avoids creating an alternate path for reading
/// note text to actors who can audit but cannot view the note audience.
class LocalInternalNoteAuditEntry {
  const LocalInternalNoteAuditEntry({
    required this.eventId,
    required this.noteId,
    required this.actorUserId,
    required this.action,
    required this.occurredAtUtc,
  });

  final String eventId;
  final String noteId;
  final String actorUserId;
  final String action;
  final DateTime occurredAtUtc;
}
