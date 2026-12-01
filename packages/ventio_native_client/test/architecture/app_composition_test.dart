import 'package:flutter_test/flutter_test.dart';
import 'package:ventio_native_client/src/app/app_composition.dart';

void main() {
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
