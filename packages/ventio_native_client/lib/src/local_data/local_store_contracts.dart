import 'package:sqflite_common/sqlite_api.dart';
import 'package:ventio_core/ventio_core.dart';

import '../records/local_record_models.dart';

/// Internal transaction boundary shared by local persistence collaborators.
/// Executor and transaction values are valid only for the duration of the
/// callback; repositories must not retain them or open another connection.
abstract interface class LocalStoreTransactionBoundary {
  void ensureOpen();

  Future<T> withDatabaseExecutor<T>(
    Future<T> Function(DatabaseExecutor executor) action,
  );

  Future<T> runRetryingWrite<T>(
    Future<T> Function(Transaction transaction) action,
  );

  Future<T> withWriteQueue<T>(
    String databaseKey,
    Future<T> Function() action,
  );

  String get databasePath;
  String get writeQueueKey;
  Future<void> close();
}

/// Resolves the effective active DocType metadata using the caller's executor.
/// Implementations must not retain the executor or open another transaction.
abstract interface class LocalSchemaReadPort {
  Future<Map<String, dynamic>> loadActiveDocType(
    DatabaseExecutor executor,
    String moduleId,
    String docTypeName,
  );

  void validatePayload(
    DocTypeDefinition definition,
    Map<String, dynamic> values, {
    bool partial = false,
  });

  List<DocTypeMigration> migrationPath(
    DocTypeDefinition definition, {
    required int fromVersion,
    required int toVersion,
  });
}

/// Executor-scoped raw and typed record-data operations used by lifecycle
/// transactions. No method opens, commits or retains a transaction.
abstract interface class LocalRecordDataPort {
  Future<bool> hasActiveLocalRecordForAttachments({
    required String moduleId,
    required String docTypeName,
    required String recordId,
  });

  Future<List<LocalExtensionRecord>> listUnqueuedRecords({
    required RecordScope scope,
    int limit = 1000,
  });

  Future<int> countRecords(String moduleId);

  LocalExtensionRecord decodeRecordRow(Map<String, Object?> row);

  Map<String, dynamic> assignChildRowIdentities(
    DocTypeDefinition definition,
    Map<String, dynamic> values, {
    Map<String, dynamic>? existingValues,
  });

  Future<Map<int, int>> migrateLocalRecords(
    DatabaseExecutor executor, {
    required DocTypeDefinition previousDefinition,
    required DocTypeDefinition nextDefinition,
    required String now,
  });
}

class ExtensionStoreException implements Exception {
  const ExtensionStoreException(this.code, this.message);

  final String code;
  final String message;

  @override
  String toString() => '$code: $message';
}
