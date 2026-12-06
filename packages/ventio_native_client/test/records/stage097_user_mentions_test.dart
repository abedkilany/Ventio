import 'package:flutter_test/flutter_test.dart';
import 'package:ventio_native_client/src/records/stage097_user_mentions.dart';

void main() {
  test('extracts explicit account mentions in source order', () {
    const text = 'Please ask @{Morgan-7}, then @{sam.reader}.';

    final mentions = parseLocalRecordMentionCandidates(text);

    expect(mentions.map((mention) => mention.username), [
      'Morgan-7',
      'sam.reader',
    ]);
    expect(
      text.substring(mentions.first.start, mentions.first.end),
      '@{Morgan-7}',
    );
  });

  test('deduplicates usernames without case sensitivity', () {
    final mentions = parseLocalRecordMentionCandidates(
      '@{Morgan} replied; @{morgan} added detail.',
    );

    expect(mentions, hasLength(1));
    expect(mentions.single.username, 'Morgan');
    expect(mentions.single.normalizedUsername, 'morgan');
  });

  test('ignores email addresses, malformed names and multiline tokens', () {
    final mentions = parseLocalRecordMentionCandidates(
      'mail morgan@example.test; @{ab}; @{bad name}; @{multi\nline}',
    );

    expect(mentions, isEmpty);
  });

  test('does not treat an embedded at sign as a mention boundary', () {
    final mentions = parseLocalRecordMentionCandidates('x@{Morgan} @{Sasha}');

    expect(mentions.map((mention) => mention.username), ['Sasha']);
  });
}
