import 'package:ventio_core/ventio_core.dart';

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
