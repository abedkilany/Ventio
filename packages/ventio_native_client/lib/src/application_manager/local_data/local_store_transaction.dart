part of '../local_extension_store.dart';

/// Sole owner of the LocalExtensionStore connection and its existing write
/// coordination mechanics. The containing library keeps the SQL connection
/// private from application services and UI.
class _LocalTransactionCoordinator {
  _LocalTransactionCoordinator(Database database, String path)
    : _database = database,
      _writeQueueKey = _queueKey(path, database);

  static final Map<String, Future<void>> _writeQueues = {};

  final Database _database;
  final String _writeQueueKey;
  bool _closed = false;

  static String _queueKey(String path, Database database) {
    if (path == ':memory:') return '$path:${identityHashCode(database)}';
    final absolutePath = p.normalize(p.absolute(path));
    return Platform.isWindows ? absolutePath.toLowerCase() : absolutePath;
  }

  static Future<T> _withWriteQueue<T>(
    String databaseKey,
    Future<T> Function() action,
  ) async {
    final previous = _writeQueues[databaseKey] ?? Future<void>.value();
    final release = Completer<void>();
    final queued = release.future;
    _writeQueues[databaseKey] = queued;
    try {
      await previous;
      return await action();
    } finally {
      release.complete();
      if (identical(_writeQueues[databaseKey], queued)) {
        _writeQueues.remove(databaseKey);
      }
    }
  }

  void ensureOpen() {
    if (_closed) throw StateError('Extension store is closed.');
  }

  Future<T> runRetryingWrite<T>(
    Future<T> Function(Transaction transaction) action,
  ) async {
    // Serialize handles in this process before reserving SQLite's writer.
    // BEGIN IMMEDIATE still protects against other processes. Retry only
    // SQLite BUSY/LOCKED failures; rerunning the full transaction then reads
    // fresh state and lets declared constraints return their stable errors.
    return _withWriteQueue(_writeQueueKey, () async {
      for (var attempt = 0; ; attempt++) {
        try {
          return await _database.transaction(action, exclusive: false);
        } on DatabaseException catch (error) {
          final resultCode = error.getResultCode();
          final primaryResultCode = resultCode == null
              ? null
              : resultCode & 0xff;
          if ((primaryResultCode != 5 && primaryResultCode != 6) ||
              attempt >= 8) {
            rethrow;
          }
          await Future<void>.delayed(Duration(milliseconds: 20 << attempt));
        }
      }
    });
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    await _database.close();
  }
}

// Keep the existing facade-only queue entrypoint for release snapshots and
// backup locks. These operations intentionally do not gain a transaction or
// the retry policy used by ordinary local writes.
Future<T> _withLocalDatabaseWriteQueue<T>(
  String databaseKey,
  Future<T> Function() action,
) =>
    _LocalTransactionCoordinator._withWriteQueue(databaseKey, action);
