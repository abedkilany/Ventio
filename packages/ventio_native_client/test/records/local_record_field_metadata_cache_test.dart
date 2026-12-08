import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common/sqlite_api.dart';
import 'package:ventio_native_client/src/records/local_record_field_permissions_repository.dart';

Future<void> _withTransaction(
  Future<void> Function(Transaction transaction) action,
) async {
  final database = await databaseFactoryFfi.openDatabase(
    ':memory:',
    options: OpenDatabaseOptions(singleInstance: false),
  );
  try {
    await database.transaction(action);
  } finally {
    await database.close();
  }
}

void main() {
  setUpAll(sqfliteFfiInit);

  test('metadata cache evicts FIFO at its entry cap', () async {
    await _withTransaction((transaction) async {
      final cache = LocalRecordFieldMetadataCache(transaction);
      for (var index = 0; index < 129; index++) {
        cache.cacheWorkspaceOwner('owner-$index', 'user-$index');
      }

      expect(cache.stats.admissions, 129);
      expect(cache.stats.evictions, 1);
      expect(cache.hasWorkspaceOwner('owner-0'), isFalse);
      expect(cache.hasWorkspaceOwner('owner-1'), isTrue);
      cache.dispose();
    });
  });

  test('metadata cache bypasses oversized entries and releases on dispose', () async {
    await _withTransaction((transaction) async {
      final cache = LocalRecordFieldMetadataCache(transaction);
      cache.cacheWorkspaceOwner('oversized', 'x' * (256 * 1024));

      expect(cache.hasWorkspaceOwner('oversized'), isFalse);
      expect(cache.stats.admissionBypasses, 1);
      expect(cache.stats.peakEstimatedBytes, 0);

      cache.cacheWorkspaceOwner('retained', 'owner');
      expect(cache.hasWorkspaceOwner('retained'), isTrue);
      cache.dispose();
      expect(cache.disposed, isTrue);
      expect(cache.stats.disposals, 1);
      expect(cache.hasWorkspaceOwner('retained'), isFalse);
      expect(cache.workspaceOwner('retained'), isNull);
      cache.cacheWorkspaceOwner('after-dispose', 'owner');
      expect(cache.stats.admissionBypasses, 2);
      expect(cache.isBoundTo(transaction), isFalse);
    });
  });

  test('transaction cache rejects a different executor', () async {
    final firstDatabase = await databaseFactoryFfi.openDatabase(
      ':memory:',
      options: OpenDatabaseOptions(singleInstance: false),
    );
    final secondDatabase = await databaseFactoryFfi.openDatabase(
      ':memory:',
      options: OpenDatabaseOptions(singleInstance: false),
    );
    try {
      await firstDatabase.transaction((firstTransaction) async {
        final cache = LocalRecordFieldMetadataCache(firstTransaction);
        expect(cache.isBoundTo(firstTransaction), isTrue);
        await secondDatabase.transaction((secondTransaction) async {
          expect(cache.isBoundTo(secondTransaction), isFalse);
        });
        cache.dispose();
        expect(cache.isBoundTo(firstTransaction), isFalse);
      });
    } finally {
      await firstDatabase.close();
      await secondDatabase.close();
    }
  });
}
