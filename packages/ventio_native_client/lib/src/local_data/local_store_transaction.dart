import 'dart:async';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:sqflite_common/sqlite_api.dart';

import 'local_store_contracts.dart';

class LocalStoreTransactionCoordinator
    implements LocalStoreTransactionBoundary {
  LocalStoreTransactionCoordinator(Database database, String path)
    : _database = database,
      _writeQueueKey = _queueKey(path, database);

  static final Map<String, Future<void>> _writeQueues = {};

  final Database _database;
  final String _writeQueueKey;

  @override
  String get writeQueueKey => _writeQueueKey;
  @override
  String get databasePath => _database.path;

  @override
  Future<T> withDatabaseExecutor<T>(
    Future<T> Function(DatabaseExecutor executor) action,
  ) => action(_database);

  bool _closed = false;

  static String _queueKey(String path, Database database) {
    if (path == ':memory:') return '$path:${identityHashCode(database)}';
    final absolutePath = p.normalize(p.absolute(path));
    return Platform.isWindows ? absolutePath.toLowerCase() : absolutePath;
  }

  static Future<T> withDatabaseWriteQueue<T>(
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

  @override
  void ensureOpen() {
    if (_closed) throw StateError('Extension store is closed.');
  }

  @override
  Future<T> withWriteQueue<T>(
    String databaseKey,
    Future<T> Function() action,
  ) => withDatabaseWriteQueue(databaseKey, action);

  @override
  Future<T> runRetryingWrite<T>(
    Future<T> Function(Transaction transaction) action,
  ) async {
    // Serialize handles in this process before reserving SQLite's writer.
    // BEGIN IMMEDIATE still protects against other processes. Retry only
    // SQLite BUSY/LOCKED failures; rerunning the full transaction then reads
    // fresh state and lets declared constraints return their stable errors.
    return withDatabaseWriteQueue(_writeQueueKey, () async {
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

  @override
  Future<T> runReadTransaction<T>(
    Future<T> Function(Transaction transaction) action,
  ) => _database.transaction(action, exclusive: false);

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    await _database.close();
  }
}
