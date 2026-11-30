import 'package:sqflite_common/sqlite_api.dart';

import '../identity/local_identity_repository.dart';
import '../local_data/local_store_contracts.dart';
import 'local_record_models.dart';

const _recordsTable = 'local_extension_records';

/// Owns local record read projections that have no schema/cross-domain join.
/// Rich schema-aware CRUD and relationship operations use typed ports and are
/// transferred in their mapped transaction units.
class LocalRecordRepository {
  const LocalRecordRepository({
    required LocalStoreTransactionBoundary transactions,
    required LocalIdentityStorePort identity,
  }) : _transactions = transactions,
       _identity = identity;

  final LocalStoreTransactionBoundary _transactions;
  final LocalIdentityStorePort _identity;

  Future<bool> hasActiveLocalRecordForAttachments({
    required String moduleId,
    required String docTypeName,
    required String recordId,
  }) async {
    _transactions.ensureOpen();
    _identity.requireLocalPermission('platform.records.read');
    final rows = await _transactions.withDatabaseExecutor(
      (database) => database.query(
        _recordsTable,
        columns: const ['record_id'],
        where: '''record_id = ? AND module_id = ? AND doctype_name = ?
          AND host_revision IS NULL AND pending_command_id IS NULL
          AND authority_state = 'LOCAL_ONLY' AND is_deleted = 0''',
        whereArgs: [recordId, moduleId, docTypeName],
        limit: 1,
      ),
    );
    return rows.isNotEmpty;
  }

  Future<List<LocalExtensionRecord>> listUnqueuedRecords({
    required RecordScope scope,
    int limit = 1000,
  }) async {
    _transactions.ensureOpen();
    _identity.requireLocalPermission('platform.records.read');
    scope.validate();
    if (limit < 1 || limit > 1000) {
      throw ArgumentError.value(limit, 'limit', 'Must be between 1 and 1000');
    }
    final rows = await _transactions.withDatabaseExecutor(
      (database) => database.query(
        _recordsTable,
        where: '''organization_id = ? AND company_id = ? AND branch_id = ?
          AND authority_state = 'LOCAL_ONLY' AND pending_command_id IS NULL
          AND is_deleted = 0''',
        whereArgs: [scope.organizationId, scope.companyId, scope.branchId],
        orderBy: 'updated_at_utc ASC, record_id ASC',
        limit: limit,
      ),
    );
    return List.unmodifiable(rows.map(LocalExtensionRecord.fromRow));
  }

  Future<int> countRecords(String moduleId) async {
    _transactions.ensureOpen();
    _identity.requireLocalPermission('platform.records.read');
    return _transactions.withDatabaseExecutor(
      (executor) => countUsingExecutor(executor, moduleId),
    );
  }

  static Future<int> countUsingExecutor(
    DatabaseExecutor executor,
    String moduleId,
  ) async {
    final rows = await executor.rawQuery(
      'SELECT COUNT(*) AS count FROM $_recordsTable WHERE module_id = ?',
      [moduleId],
    );
    return rows.single['count']! as int;
  }
}
