import 'package:flutter_test/flutter_test.dart';
import 'package:ventio_native_client/src/records/stage097_user_mentions.dart';

// S097 parser size/candidate bound source regressions. NOT_RUN.
void main() {
  test('mention parser rejects text beyond the persisted body envelope', () {
    final oversized = List.filled(12001, 'x').join();

    expect(
      () => parseLocalRecordMentionCandidates(oversized),
      throwsArgumentError,
    );
  });

  test('mention parser accepts input at its 12,000 code-unit boundary', () {
    final boundary = List.filled(12000, 'x').join();

    expect(parseLocalRecordMentionCandidates(boundary), isEmpty);
  });

  test('mention parser rejects more than 32 unique candidates', () {
    final text = List.generate(
      33,
      (index) {
        final suffix = index.toString().padLeft(2, '0');
        return '@{user$suffix}';
      },
    ).join(' ');

    expect(
      () => parseLocalRecordMentionCandidates(text),
      throwsArgumentError,
    );
  });

  test('mention parser keeps exactly 32 unique candidates bounded', () {
    final text = List.generate(
      32,
      (index) {
        final suffix = index.toString().padLeft(2, '0');
        return '@{user$suffix}';
      },
    ).join(' ');

    final candidates = parseLocalRecordMentionCandidates(text);

    expect(candidates, hasLength(32));
    expect(candidates.map((candidate) => candidate.normalizedUsername).toSet(),
        hasLength(32));
  });
}
