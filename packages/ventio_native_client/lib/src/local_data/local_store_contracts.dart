import 'package:sqflite_common/sqlite_api.dart';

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
}

class ExtensionStoreException implements Exception {
  const ExtensionStoreException(this.code, this.message);

  final String code;
  final String message;

  @override
  String toString() => '$code: $message';
}
