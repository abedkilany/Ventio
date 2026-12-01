import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ventio_native_client/src/app/app_composition.dart';

void main() {
  group('WorkspaceLockDeniedException', () {
    test('matches only Windows lock violation error 33', () {
      final violation = FileSystemException(
        'locked',
        r'C:\private\workspace.lock',
        const OSError('locked', 33),
      );
      final unrelated = FileSystemException(
        'denied',
        r'C:\private\workspace.lock',
        const OSError('denied', 5),
      );

      expect(
        WorkspaceLockDeniedException.from(violation, isWindows: true),
        isA<WorkspaceLockDeniedException>(),
      );
      expect(
        WorkspaceLockDeniedException.from(unrelated, isWindows: true),
        isNull,
      );
      expect(
        WorkspaceLockDeniedException.from(violation, isWindows: false),
        isNull,
      );
      expect(
        const WorkspaceLockDeniedException().toString(),
        WorkspaceLockDeniedException.diagnostic,
      );
      expect(
        const WorkspaceLockDeniedException().toString(),
        isNot(contains(r'C:\private')),
      );
    });
  });

  group('parseLocalRestoreArgument', () {
    test('preserves equals and separate argument forms', () {
      expect(
        parseLocalRestoreArgument(const ['--restore-local-backup=/tmp/backup']),
        '/tmp/backup',
      );
      expect(
        parseLocalRestoreArgument(const [
          '--restore-local-backup',
          '/tmp/backup',
        ]),
        '/tmp/backup',
      );
    });

    test('returns null when restore was not requested', () {
      expect(parseLocalRestoreArgument(const ['--host-setup']), isNull);
    });

    test('rejects empty or missing backup paths', () {
      expect(
        () => parseLocalRestoreArgument(const ['--restore-local-backup=']),
        throwsArgumentError,
      );
      expect(
        () => parseLocalRestoreArgument(const ['--restore-local-backup']),
        throwsArgumentError,
      );
    });
  });
}
