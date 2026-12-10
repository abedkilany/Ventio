import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:ventio_native_client/src/audit/local_audit_event_repository.dart';

void main() {
  setUpAll(sqfliteFfiInit);

  test(
    'share action migration preserves audit rows and sequence high water',
    () async {
      final database = await databaseFactoryFfi.openDatabase(
        inMemoryDatabasePath,
      );
      try {
        await database.execute('''
        CREATE TABLE local_audit_events (
          sequence INTEGER PRIMARY KEY AUTOINCREMENT,
          event_id TEXT NOT NULL UNIQUE,
          occurred_at_utc TEXT NOT NULL,
          actor_user_id TEXT,
          action TEXT NOT NULL CHECK (action IN ('record.create', 'record.update')),
          target_kind TEXT NOT NULL,
          target_id TEXT,
          outcome TEXT NOT NULL,
          reason_code TEXT,
          correlation_id TEXT NOT NULL
        )
      ''');
        await database.execute(
          'CREATE INDEX local_audit_events_occurred_at '
          'ON local_audit_events(occurred_at_utc)',
        );
        Map<String, Object?> event(String id, String action) => {
          'event_id': id,
          'occurred_at_utc': '2026-12-07T12:00:00.000Z',
          'actor_user_id': '00000000-0000-4000-8000-000000000001',
          'action': action,
          'target_kind': 'record',
          'target_id': '00000000-0000-4000-8000-000000000002',
          'outcome': 'success',
          'reason_code': null,
          'correlation_id': '00000000-0000-4000-8000-000000000003',
        };
        await database.insert(
          localAuditEventsTableName,
          event('old-1', 'record.create'),
        );
        await database.insert(
          localAuditEventsTableName,
          event('old-2', 'record.update'),
        );
        await database.delete(
          localAuditEventsTableName,
          where: 'sequence = ?',
          whereArgs: [2],
        );
        final original = (await database.query(
          localAuditEventsTableName,
        )).single;
        await database.transaction(LocalAuditEventRepository.createTable);
        expect(
          (await database.query(localAuditEventsTableName)).single,
          original,
        );
        final sequence = await database.insert(
          localAuditEventsTableName,
          event('grant', 'record.share.grant'),
        );
        expect(sequence, 3);
        await database.insert(
          localAuditEventsTableName,
          event('expiry', 'record.share.expire'),
        );
        await database.insert(
          localAuditEventsTableName,
          event('revoke', 'record.share.revoke'),
        );
        await database.transaction(LocalAuditEventRepository.createTable);
        expect(
          await database.query(localAuditEventsTableName, orderBy: 'sequence'),
          hasLength(4),
        );
        await expectLater(
          database.insert(
            localAuditEventsTableName,
            event('invalid', 'invalid.action'),
          ),
          throwsA(anything),
        );
      } finally {
        await database.close();
      }
    },
  );
}
