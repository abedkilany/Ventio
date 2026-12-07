import 'package:ventio_core/ventio_core.dart';
import 'package:sqflite_common/sqlite_api.dart';

import 'local_record_comment_models.dart';

/// A syntactic mention candidate found in plain comment text.
///
/// This value is not proof that the username resolves to an active account or
/// that its user may read the referenced record. Callers must resolve the
/// username against the current local identity store and re-check record
/// access before creating an alert.
class LocalRecordMentionCandidate {
  const LocalRecordMentionCandidate({
    required this.username,
    required this.normalizedUsername,
    required this.start,
    required this.end,
  });

  /// The spelling supplied in the comment, without the `@{...}` delimiters.
  final String username;

  /// Case-folded lookup key compatible with local identity username keys.
  final String normalizedUsername;

  /// UTF-16 offsets of the complete mention token in the source text.
  final int start;
  final int end;
}

/// Extracts explicit `@{username}` tokens from untrusted plain text.
///
/// Braces distinguish account mentions from ordinary email addresses and
/// prose containing an at sign. Candidate order follows the text; repeated
/// usernames are returned once, case-insensitively. This function performs no
/// identity lookup, authorization, persistence, or notification delivery.
List<LocalRecordMentionCandidate> parseLocalRecordMentionCandidates(
  String text,
) {
  final pattern = RegExp(r'(?<![A-Za-z0-9_])@\{([^{}\r\n]{3,64})\}');
  final seen = <String>{};
  final candidates = <LocalRecordMentionCandidate>[];
  for (final match in pattern.allMatches(text)) {
    final username = match.group(1)!;
    if (!AccountPassword.validUsername(username)) continue;
    final normalized = username.toLowerCase();
    if (!seen.add(normalized)) continue;
    candidates.add(
      LocalRecordMentionCandidate(
        username: username,
        normalizedUsername: normalized,
        start: match.start,
        end: match.end,
      ),
    );
  }
  return List.unmodifiable(candidates);
}

enum Stage097MentionContentKind { comment, internalNote }

/// Resolves only currently active users in the target workspace who may read
/// the exact content audience. For internal notes this must also check the
/// note visibility scope. Caller-supplied usernames are never identities.
abstract interface class Stage097MentionRecipientPort {
  Future<String?> resolveEligibleRecipient(DatabaseExecutor executor, {
    required String workspaceId,
    required String normalizedUsername,
    required LocalRecordCommentTarget target,
    required Stage097MentionContentKind contentKind,
    required String contentId,
    required String? visibilityScopeId,
  });
}

/// The S081 adapter must prove [sourceEventId] against the actual comment
/// history or note audit row in this executor, require its authenticated
/// author/session, recheck recipient+target/content access, then call
/// Stage081LocalNotificationRepository's trusted mention producer API. The
/// notification is generic/redacted; this contract deliberately carries no
/// body or private-note text.
abstract interface class Stage097MentionNotificationPort {
  Future<void> notifyMentionWithin(DatabaseExecutor executor, {
    required String workspaceId,
    required String recipientUserId,
    required String sourceEventId,
    required String sourceContentId,
    required Stage097MentionContentKind contentKind,
    required LocalRecordCommentTarget target,
    required String producerUserId,
    required String? visibilityScopeId,
  });
}

/// Runs from the comment/note repository's existing write transaction after
/// the corresponding history/audit event is stored. Only newly added mention
/// candidates are resolved. Notification failures escape so event creation
/// and delivery intent cannot split across commits.
class Stage097LocalMentionDelivery {
  const Stage097LocalMentionDelivery({
    required Stage097MentionRecipientPort recipients,
    required Stage097MentionNotificationPort notifications,
  }) : _recipients = recipients,
       _notifications = notifications;

  final Stage097MentionRecipientPort _recipients;
  final Stage097MentionNotificationPort _notifications;

  Future<void> processEventWithin(DatabaseExecutor executor, {
    required String workspaceId,
    required LocalRecordCommentTarget target,
    required Stage097MentionContentKind contentKind,
    required String sourceContentId,
    required String sourceEventId,
    required String producerUserId,
    required String previousBody,
    required String nextBody,
    String? visibilityScopeId,
  }) async {
    target.validate();
    for (final value in [
      workspaceId,
      sourceContentId,
      sourceEventId,
      producerUserId,
    ]) {
      if (value.trim().isEmpty || value.length > 256) {
        throw ArgumentError('A complete mention event context is required.');
      }
    }
    if (workspaceId != target.workspaceId ||
        (contentKind == Stage097MentionContentKind.internalNote &&
            (visibilityScopeId == null || visibilityScopeId.trim().isEmpty)) ||
        (contentKind == Stage097MentionContentKind.comment &&
            visibilityScopeId != null)) {
      throw ArgumentError('The mention audience does not match its content.');
    }
    Future<Map<String, String>> resolveRecipients(String body) async {
      final byUserId = <String, String>{};
      for (final mention in parseLocalRecordMentionCandidates(body)) {
        final recipient = await _recipients.resolveEligibleRecipient(
          executor,
          workspaceId: workspaceId,
          normalizedUsername: mention.normalizedUsername,
          target: target,
          contentKind: contentKind,
          contentId: sourceContentId,
          visibilityScopeId: visibilityScopeId,
        );
        if (recipient == null ||
            recipient.trim().isEmpty ||
            recipient.length > 256 ||
            recipient == producerUserId) {
          continue;
        }
        byUserId.putIfAbsent(recipient, () => mention.normalizedUsername);
      }
      return byUserId;
    }

    final oldRecipients = await resolveRecipients(previousBody);
    final newRecipients = await resolveRecipients(nextBody);
    for (final recipient in newRecipients.keys) {
      if (oldRecipients.containsKey(recipient)) continue;
      await _notifications.notifyMentionWithin(
        executor,
        workspaceId: workspaceId,
        recipientUserId: recipient,
        sourceEventId: sourceEventId,
        sourceContentId: sourceContentId,
        contentKind: contentKind,
        target: target,
        producerUserId: producerUserId,
        visibilityScopeId: visibilityScopeId,
      );
    }
  }
}
