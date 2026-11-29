import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common/sqlite_api.dart';

import '../../database/app_database.dart';

enum AttachmentAction { upload, read, export, remove, deleteRecord, cleanup }

enum AttachmentError {
  denied,
  invalidScope,
  invalidName,
  unsupportedType,
  invalidContent,
  quotaExceeded,
  notFound,
  missingBytes,
  corruptBytes,
  unsafeStorage,
  unsafeDestination,
  destinationExists,
  storageFailure,
  cleanupPending,
}

class AttachmentException implements Exception {
  const AttachmentException(this.code);

  final AttachmentError code;

  @override
  String toString() => 'AttachmentException: ${code.name}';
}

/// Trusted record context supplied by the authenticated application boundary.
class AttachmentScope {
  const AttachmentScope({
    required this.workspaceId,
    required this.applicationId,
    required this.docTypeId,
    required this.recordId,
    required this.ownerId,
  });

  final String workspaceId;
  final String applicationId;
  final String docTypeId;
  final String recordId;
  final String ownerId;

  List<String> get _values => [
    workspaceId,
    applicationId,
    docTypeId,
    recordId,
    ownerId,
  ];
}

typedef AttachmentAuthorizer =
    FutureOr<bool> Function(AttachmentAction action, AttachmentScope scope);

class AttachmentMetadata {
  const AttachmentMetadata({
    required this.id,
    required this.scope,
    required this.filename,
    required this.contentType,
    required this.byteCount,
    required this.sha256Hex,
  });

  final String id;
  final AttachmentScope scope;
  final String filename;
  final String contentType;
  final int byteCount;
  final String sha256Hex;

  factory AttachmentMetadata._fromRow(Map<String, Object?> row) =>
      AttachmentMetadata(
        id: row['id'] as String,
        scope: AttachmentScope(
          workspaceId: row['workspace_id'] as String,
          applicationId: row['application_id'] as String,
          docTypeId: row['doctype_id'] as String,
          recordId: row['record_id'] as String,
          ownerId: row['owner_id'] as String,
        ),
        filename: row['filename'] as String,
        contentType: row['content_type'] as String,
        byteCount: row['byte_count'] as int,
        sha256Hex: row['sha256_hex'] as String,
      );
}

class AttachmentContent {
  AttachmentContent(this.metadata, Uint8List bytes)
    : bytes = bytes.asUnmodifiableView();

  final AttachmentMetadata metadata;
  final Uint8List bytes;
}

enum AttachmentWritePoint { staged, published, metadataInserted }

Future<void> _createRecordCleanupTable(DatabaseExecutor database) =>
    database.execute('''
      CREATE TABLE attachment_record_cleanup (
        workspace_id TEXT NOT NULL,
        application_id TEXT NOT NULL,
        doctype_id TEXT NOT NULL,
        record_id TEXT NOT NULL,
        owner_id TEXT NOT NULL,
        PRIMARY KEY(workspace_id, application_id, doctype_id, record_id, owner_id)
      )
    ''');

/// Test fault injection; production composition leaves this unset.
typedef AttachmentWriteProbe = void Function(AttachmentWritePoint point);

final Map<String, Future<void>> _attachmentWriteQueues = {};

Future<T> _withAttachmentWriteQueue<T>(
  String key,
  Future<T> Function() action,
) async {
  final previous = _attachmentWriteQueues[key] ?? Future<void>.value();
  final release = Completer<void>();
  final queued = release.future;
  _attachmentWriteQueues[key] = queued;
  try {
    await previous;
    return await action();
  } finally {
    release.complete();
    if (identical(_attachmentWriteQueues[key], queued)) {
      _attachmentWriteQueues.remove(key);
    }
  }
}

const _scopeWhere =
    'workspace_id = ? AND application_id = ? AND doctype_id = ? '
    'AND record_id = ? AND owner_id = ?';

final _idPattern = RegExp(r'^[0-9a-f]{32}$');
final _hashPattern = RegExp(r'^[0-9a-f]{64}$');
final _managedPattern = RegExp(r'^[0-9a-f]{32}\.(blob|part)$');
final _filenamePattern = RegExp(r'^[A-Za-z0-9][A-Za-z0-9 ._-]{0,127}$');
final _reservedName = RegExp(
  r'^(CON|PRN|AUX|NUL|COM[0-9]|LPT[0-9])$',
  caseSensitive: false,
);

const _allowedTypes = {
  '.pdf': 'application/pdf',
  '.png': 'image/png',
  '.jpg': 'image/jpeg',
  '.jpeg': 'image/jpeg',
  '.txt': 'text/plain',
};

bool _wholeMatch(RegExp pattern, String value) =>
    pattern.matchAsPrefix(value)?.end == value.length;

void _validateScope(AttachmentScope scope) {
  for (final value in scope._values) {
    if (value.trim().isEmpty ||
        value.length > 256 ||
        value.codeUnits.any((unit) => unit < 32 || unit == 127)) {
      throw const AttachmentException(AttachmentError.invalidScope);
    }
  }
}

void _validateName(String filename) {
  if (!_wholeMatch(_filenamePattern, filename) ||
      filename.contains('..') ||
      filename.endsWith('.') ||
      filename.endsWith(' ') ||
      _reservedName.hasMatch(filename.split('.').first.trimRight())) {
    throw const AttachmentException(AttachmentError.invalidName);
  }
}

bool _startsWith(List<int> bytes, List<int> signature) {
  if (bytes.length < signature.length) return false;
  for (var i = 0; i < signature.length; i++) {
    if (bytes[i] != signature[i]) return false;
  }
  return true;
}

bool _endsWith(List<int> bytes, List<int> signature) {
  if (bytes.length < signature.length) return false;
  for (var i = 0; i < signature.length; i++) {
    if (bytes[bytes.length - signature.length + i] != signature[i]) {
      return false;
    }
  }
  return true;
}

/// Bounded recognition, not a full parser or malware scanner.
bool _recognizesContent(String type, Uint8List bytes) {
  switch (type) {
    case 'image/png':
      return bytes.length >= 45 &&
          _startsWith(bytes, const [137, 80, 78, 71, 13, 10, 26, 10]) &&
          _startsWith(Uint8List.sublistView(bytes, 8), const [
            0,
            0,
            0,
            13,
            73,
            72,
            68,
            82,
          ]) &&
          _endsWith(bytes, const [
            0,
            0,
            0,
            0,
            73,
            69,
            78,
            68,
            174,
            66,
            96,
            130,
          ]);
    case 'image/jpeg':
      return bytes.length >= 4 &&
          _startsWith(bytes, const [255, 216, 255]) &&
          _endsWith(bytes, const [255, 217]);
    case 'application/pdf':
      if (!_startsWith(bytes, ascii.encode('%PDF-'))) return false;
      // Permit only ASCII whitespace following the final EOF marker.
      var end = bytes.length;
      while (end > 0 && const [9, 10, 12, 13, 32].contains(bytes[end - 1])) {
        end--;
      }
      return _endsWith(
        Uint8List.sublistView(bytes, 0, end),
        ascii.encode('%%EOF'),
      );
    case 'text/plain':
      // Reject binary executables (including an otherwise ASCII MZ header),
      // script shebangs, NULs and other binary control characters.
      if (_startsWith(bytes, const [77, 90]) ||
          _startsWith(bytes, const [127, 69, 76, 70])) {
        return false;
      }
      try {
        final value = utf8.decode(bytes);
        final first = value.trimLeft();
        return !first.startsWith('#!') &&
            !first.toLowerCase().startsWith('@echo ') &&
            !value.runes.any(
              (rune) =>
                  (rune < 32 && rune != 9 && rune != 10 && rune != 13) ||
                  (rune >= 127 && rune <= 159),
            );
      } on FormatException {
        return false;
      }
    default:
      return false;
  }
}

Future<T> _storage<T>(Future<T> Function() operation) async {
  try {
    return await operation();
  } on AttachmentException {
    rethrow;
  } on Exception {
    throw const AttachmentException(AttachmentError.storageFailure);
  }
}

/// Isolated metadata + managed-byte repository. No Host or business DB access.
/// Only a trusted application service should hold this instance and construct
/// scopes from authenticated identities/records.
class LocalAttachmentStore {
  LocalAttachmentStore._(
    this._database,
    this._root,
    this._files,
    this._authorize,
    this.maxFileBytes,
    this.maxTotalBytes,
    this._writeProbe,
  );

  static const defaultMaxFileBytes = 16 * 1024 * 1024;
  static const defaultMaxTotalBytes = 256 * 1024 * 1024;

  final Database _database;
  final Directory _root;
  final Directory _files;
  final AttachmentAuthorizer _authorize;
  final AttachmentWriteProbe? _writeProbe;
  final int maxFileBytes;
  final int maxTotalBytes;

  static Future<LocalAttachmentStore> openDefault({
    required AttachmentAuthorizer authorize,
    int maxFileBytes = defaultMaxFileBytes,
    int maxTotalBytes = defaultMaxTotalBytes,
  }) async {
    final support = await ventioApplicationSupportDirectory();
    return open(
      factory: databaseFactoryForCurrentPlatform(),
      root: Directory(p.join(support.path, 'ventio_attachments')),
      authorize: authorize,
      maxFileBytes: maxFileBytes,
      maxTotalBytes: maxTotalBytes,
    );
  }

  static Future<LocalAttachmentStore> open({
    required DatabaseFactory factory,
    required Directory root,
    required AttachmentAuthorizer authorize,
    int maxFileBytes = defaultMaxFileBytes,
    int maxTotalBytes = defaultMaxTotalBytes,
    AttachmentWriteProbe? writeProbe,
  }) => _storage(() async {
    if (maxFileBytes <= 0 ||
        maxFileBytes > defaultMaxFileBytes ||
        maxTotalBytes < maxFileBytes ||
        maxTotalBytes > defaultMaxTotalBytes) {
      throw ArgumentError('Invalid attachment quota.');
    }
    final absolute = Directory(p.normalize(root.absolute.path));
    await _createDirectory(absolute);
    final files = Directory(p.join(absolute.path, 'files'));
    await _createDirectory(files);
    final databasePath = p.join(absolute.path, 'attachments.sqlite3');
    for (final suffix in ['', '-journal', '-wal', '-shm']) {
      final type = await FileSystemEntity.type(
        '$databasePath$suffix',
        followLinks: false,
      );
      if (type != FileSystemEntityType.notFound &&
          type != FileSystemEntityType.file) {
        throw const AttachmentException(AttachmentError.unsafeStorage);
      }
    }
    final database = await factory.openDatabase(
      databasePath,
      options: OpenDatabaseOptions(
        version: 2,
        singleInstance: false,
        onConfigure: (db) async {
          await db.execute('PRAGMA synchronous = FULL');
          await db.execute('PRAGMA busy_timeout = 5000');
        },
        onCreate: (db, version) async {
          await db.execute('''
            CREATE TABLE attachments (
              id TEXT PRIMARY KEY NOT NULL CHECK(length(id) = 32),
              workspace_id TEXT NOT NULL,
              application_id TEXT NOT NULL,
              doctype_id TEXT NOT NULL,
              record_id TEXT NOT NULL,
              owner_id TEXT NOT NULL,
              filename TEXT NOT NULL,
              content_type TEXT NOT NULL,
              byte_count INTEGER NOT NULL CHECK(byte_count > 0),
              sha256_hex TEXT NOT NULL CHECK(length(sha256_hex) = 64)
            )
          ''');
          await db.execute('''
            CREATE INDEX attachment_scope ON attachments(
              workspace_id, application_id, doctype_id, record_id, owner_id
            )
          ''');
          await _createRecordCleanupTable(db);
        },
        onUpgrade: (db, oldVersion, newVersion) async {
          if (oldVersion < 2) await _createRecordCleanupTable(db);
        },
        onDowngrade: (db, oldVersion, newVersion) async {
          throw const AttachmentException(AttachmentError.unsafeStorage);
        },
      ),
    );
    final store = LocalAttachmentStore._(
      database,
      absolute,
      files,
      authorize,
      maxFileBytes,
      maxTotalBytes,
      writeProbe,
    );
    try {
      await store.reconcile();
      return store;
    } on Object {
      await database.close();
      rethrow;
    }
  });

  static Future<void> _createDirectory(Directory directory) async {
    final type = await FileSystemEntity.type(
      directory.path,
      followLinks: false,
    );
    if (type == FileSystemEntityType.notFound) {
      await directory.create(recursive: true);
    } else if (type != FileSystemEntityType.directory) {
      throw const AttachmentException(AttachmentError.unsafeStorage);
    }
  }

  Future<void> close() => _database.close();

  /// Holds the same per-root lock used by mutations for a consistent backup.
  Future<T> withBackupSnapshotLock<T>(
    Future<T> Function(Directory root) action,
  ) => _withAttachmentWriteQueue(_root.path, () => action(_root));

  Future<void> _checkDirectories() async {
    for (final directory in [_root, _files]) {
      if (await FileSystemEntity.type(directory.path, followLinks: false) !=
          FileSystemEntityType.directory) {
        throw const AttachmentException(AttachmentError.unsafeStorage);
      }
    }
  }

  Future<void> _checkPolicy(
    AttachmentAction action,
    AttachmentScope scope,
  ) async {
    _validateScope(scope);
    bool allowed;
    try {
      allowed = await _authorize(action, scope);
    } on Object {
      throw const AttachmentException(AttachmentError.denied);
    }
    if (!allowed) {
      throw const AttachmentException(AttachmentError.denied);
    }
  }

  File _managedFile(String id, String suffix) {
    if (!_wholeMatch(_idPattern, id)) {
      throw const AttachmentException(AttachmentError.corruptBytes);
    }
    return File(p.join(_files.path, '$id.$suffix'));
  }

  String _newId() {
    final random = Random.secure();
    return List.generate(
      16,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
  }

  Future<AttachmentMetadata> upload({
    required AttachmentScope scope,
    required String filename,
    required String contentType,
    required Uint8List bytes,
  }) async {
    await _checkPolicy(AttachmentAction.upload, scope);
    _validateName(filename);
    if (_allowedTypes[p.extension(filename).toLowerCase()] != contentType) {
      throw const AttachmentException(AttachmentError.unsupportedType);
    }
    if (bytes.isEmpty || bytes.length > maxFileBytes) {
      throw const AttachmentException(AttachmentError.quotaExceeded);
    }
    final snapshot = Uint8List.fromList(bytes);
    if (!_recognizesContent(contentType, snapshot)) {
      throw const AttachmentException(AttachmentError.invalidContent);
    }

    return _storage(
      () => _withAttachmentWriteQueue(_root.path, () async {
        try {
          return await _database.transaction((txn) async {
            await _checkDirectories();
            // Refuse new writes if previous orphan cleanup cannot complete.
            await _reconcileLocked(txn);
            final rows = await txn.rawQuery(
              'SELECT COALESCE(SUM(byte_count), 0) AS used FROM attachments',
            );
            final used = rows.single['used'] as int;
            if (used > maxTotalBytes - snapshot.length) {
              throw const AttachmentException(AttachmentError.quotaExceeded);
            }

            final id = _newId();
            final staged = _managedFile(id, 'part');
            final published = _managedFile(id, 'blob');
            if (await FileSystemEntity.type(staged.path, followLinks: false) !=
                    FileSystemEntityType.notFound ||
                await FileSystemEntity.type(
                      published.path,
                      followLinks: false,
                    ) !=
                    FileSystemEntityType.notFound ||
                (await txn.query(
                  'attachments',
                  where: 'id = ?',
                  whereArgs: [id],
                )).isNotEmpty) {
              throw const AttachmentException(AttachmentError.storageFailure);
            }

            await staged.create(exclusive: true);
            await staged.writeAsBytes(snapshot, flush: true);
            _writeProbe?.call(AttachmentWritePoint.staged);
            await staged.rename(published.path);
            _writeProbe?.call(AttachmentWritePoint.published);

            final digest = sha256.convert(snapshot).toString();
            await txn.insert('attachments', {
              'id': id,
              'workspace_id': scope.workspaceId,
              'application_id': scope.applicationId,
              'doctype_id': scope.docTypeId,
              'record_id': scope.recordId,
              'owner_id': scope.ownerId,
              'filename': filename,
              'content_type': contentType,
              'byte_count': snapshot.length,
              'sha256_hex': digest,
            });
            _writeProbe?.call(AttachmentWritePoint.metadataInserted);
            return AttachmentMetadata(
              id: id,
              scope: scope,
              filename: filename,
              contentType: contentType,
              byteCount: snapshot.length,
              sha256Hex: digest,
            );
          }, exclusive: true);
        } on Object {
          // A failed commit may have an ambiguous outcome. Consult committed
          // metadata under a new transaction; never blindly delete final bytes.
          try {
            await _database.transaction(_reconcileLocked, exclusive: true);
          } on Object {
            // Recovery can be retried at the next open. Preserve the failure.
          }
          rethrow;
        }
      }),
    );
  }

  Future<AttachmentMetadata> _find(
    DatabaseExecutor db,
    AttachmentScope scope,
    String id,
  ) async {
    if (!_wholeMatch(_idPattern, id)) {
      throw const AttachmentException(AttachmentError.notFound);
    }
    final rows = await db.query(
      'attachments',
      where: '$_scopeWhere AND id = ?',
      whereArgs: [...scope._values, id],
    );
    if (rows.isEmpty) {
      throw const AttachmentException(AttachmentError.notFound);
    }
    return AttachmentMetadata._fromRow(rows.single);
  }

  Future<List<AttachmentMetadata>> list(AttachmentScope scope) async {
    await _checkPolicy(AttachmentAction.read, scope);
    return _storage(() async {
      final rows = await _database.query(
        'attachments',
        where: _scopeWhere,
        whereArgs: scope._values,
        orderBy: 'id',
      );
      return rows.map(AttachmentMetadata._fromRow).toList(growable: false);
    });
  }

  Future<int> countForApplication({
    required String workspaceId,
    required String applicationId,
    required String ownerId,
  }) async {
    final probe = AttachmentScope(
      workspaceId: workspaceId,
      applicationId: applicationId,
      docTypeId: 'removal-preview',
      recordId: 'removal-preview',
      ownerId: ownerId,
    );
    await _checkPolicy(AttachmentAction.cleanup, probe);
    return _storage(() async {
      final rows = await _database.rawQuery(
        'SELECT COUNT(*) AS count FROM attachments '
        'WHERE workspace_id = ? AND application_id = ? AND owner_id = ?',
        [workspaceId, applicationId, ownerId],
      );
      return rows.single['count']! as int;
    });
  }

  Future<AttachmentContent> read(AttachmentScope scope, String id) async {
    await _checkPolicy(AttachmentAction.read, scope);
    return _storage(
      () => _database.transaction((txn) async {
        await _checkDirectories();
        final metadata = await _find(txn, scope, id);
        final bytes = await _readVerified(metadata);
        return AttachmentContent(metadata, bytes);
      }, exclusive: true),
    );
  }

  Future<Uint8List> _readVerified(AttachmentMetadata metadata) async {
    if (metadata.byteCount <= 0 ||
        metadata.byteCount > defaultMaxFileBytes ||
        !_wholeMatch(_hashPattern, metadata.sha256Hex)) {
      throw const AttachmentException(AttachmentError.corruptBytes);
    }
    final file = _managedFile(metadata.id, 'blob');
    final type = await FileSystemEntity.type(file.path, followLinks: false);
    if (type == FileSystemEntityType.notFound) {
      throw const AttachmentException(AttachmentError.missingBytes);
    }
    if (type != FileSystemEntityType.file ||
        await file.length() != metadata.byteCount) {
      throw const AttachmentException(AttachmentError.corruptBytes);
    }
    final buffer = BytesBuilder(copy: false);
    await for (final chunk in file.openRead(0, metadata.byteCount + 1)) {
      buffer.add(chunk);
      if (buffer.length > metadata.byteCount) {
        throw const AttachmentException(AttachmentError.corruptBytes);
      }
    }
    final bytes = buffer.takeBytes();
    if (bytes.length != metadata.byteCount ||
        sha256.convert(bytes).toString() != metadata.sha256Hex ||
        await file.length() != metadata.byteCount) {
      throw const AttachmentException(AttachmentError.corruptBytes);
    }
    return bytes;
  }

  Future<void> remove(AttachmentScope scope, String id) async {
    await _checkPolicy(AttachmentAction.remove, scope);
    await _storage(
      () => _withAttachmentWriteQueue(_root.path, () async {
        await _database.transaction((txn) async {
          await _find(txn, scope, id);
          await txn.delete(
            'attachments',
            where: '$_scopeWhere AND id = ?',
            whereArgs: [...scope._values, id],
          );
        }, exclusive: true);
        await _cleanupAfterRemoval();
      }),
    );
  }

  /// Record deletion integration must call this for each authorized owner scope.
  /// Idempotent metadata deletion allows safe retry after interrupted cleanup.
  Future<int> removeForRecord(AttachmentScope scope) async {
    await _checkPolicy(AttachmentAction.deleteRecord, scope);
    return _storage(
      () => _withAttachmentWriteQueue(_root.path, () async {
        final count = await _database.transaction(
          (txn) => txn.delete(
            'attachments',
            where: _scopeWhere,
            whereArgs: scope._values,
          ),
          exclusive: true,
        );
        await _cleanupAfterRemoval();
        return count;
      }),
    );
  }

  /// Persists intent before the business record is soft-deleted. The separate
  /// databases cannot share a transaction, so this journal makes cleanup
  /// recoverable if the process stops between the two commits.
  Future<void> prepareRecordDeletion(AttachmentScope scope) async {
    await _checkPolicy(AttachmentAction.deleteRecord, scope);
    await _storage(
      () => _withAttachmentWriteQueue(
        _root.path,
        () => _database
            .insert(
              'attachment_record_cleanup',
              {
                'workspace_id': scope.workspaceId,
                'application_id': scope.applicationId,
                'doctype_id': scope.docTypeId,
                'record_id': scope.recordId,
                'owner_id': scope.ownerId,
              },
              conflictAlgorithm: ConflictAlgorithm.ignore,
            )
            .then((_) {}),
      ),
    );
  }

  Future<void> cancelRecordDeletion(AttachmentScope scope) async {
    await _checkPolicy(AttachmentAction.deleteRecord, scope);
    await _storage(
      () => _withAttachmentWriteQueue(
        _root.path,
        () => _database
            .delete(
              'attachment_record_cleanup',
              where: _scopeWhere,
              whereArgs: scope._values,
            )
            .then((_) {}),
      ),
    );
  }

  Future<void> completeRecordDeletion(AttachmentScope scope) =>
      cancelRecordDeletion(scope);

  /// Returns only cleanup intents owned by the authenticated local workspace.
  /// The caller must verify each parent record before pruning attachments.
  Future<List<AttachmentScope>> pendingRecordDeletions({
    required String workspaceId,
    required String ownerId,
  }) async {
    final probe = AttachmentScope(
      workspaceId: workspaceId,
      applicationId: 'cleanup',
      docTypeId: 'cleanup',
      recordId: 'cleanup',
      ownerId: ownerId,
    );
    await _checkPolicy(AttachmentAction.cleanup, probe);
    return _storage(() async {
      final rows = await _database.query(
        'attachment_record_cleanup',
        where: 'workspace_id = ? AND owner_id = ?',
        whereArgs: [workspaceId, ownerId],
        orderBy: 'application_id, doctype_id, record_id',
        limit: 10000,
      );
      return [
        for (final row in rows)
          AttachmentScope(
            workspaceId: row['workspace_id']! as String,
            applicationId: row['application_id']! as String,
            docTypeId: row['doctype_id']! as String,
            recordId: row['record_id']! as String,
            ownerId: row['owner_id']! as String,
          ),
      ];
    });
  }

  Future<void> _cleanupAfterRemoval() async {
    try {
      await _database.transaction(_reconcileLocked, exclusive: true);
    } on Object {
      // Metadata removal is already committed. Bytes cannot be read via the
      // repository; the caller may retry maintenance without restoring metadata.
      throw const AttachmentException(AttachmentError.cleanupPending);
    }
  }

  /// Trusted maintenance API. Deletes only unreferenced managed files, never
  /// valid attachment data, unknown files or directories. No metadata removed.
  Future<int> reconcile() => _storage(
    () => _withAttachmentWriteQueue(
      _root.path,
      () => _database.transaction(_reconcileLocked, exclusive: true),
    ),
  );

  Future<int> _reconcileLocked(Transaction txn) async {
    await _checkDirectories();
    final rows = await txn.query('attachments', columns: ['id']);
    final committed = rows.map((row) => row['id'] as String).toSet();
    var removed = 0;
    await for (final entity in _files.list(followLinks: false)) {
      final name = p.basename(entity.path);
      if (!_wholeMatch(_managedPattern, name)) continue;
      if (name.endsWith('.blob') && committed.contains(name.substring(0, 32))) {
        continue;
      }
      final type = await FileSystemEntity.type(entity.path, followLinks: false);
      if (type == FileSystemEntityType.file) {
        await File(entity.path).delete();
        removed++;
      } else if (type == FileSystemEntityType.link) {
        await Link(entity.path).delete();
        removed++;
      } else if (type != FileSystemEntityType.notFound) {
        // Do not descend into unexpected managed-name directories.
        throw const AttachmentException(AttachmentError.unsafeStorage);
      }
    }
    return removed;
  }

  /// Explicit export into an existing caller-selected directory, no overwrite
  /// and no execution. An interrupted OS/process write may leave a partial
  /// external export; it is not reported as a successful export.
  Future<File> export({
    required AttachmentScope scope,
    required String id,
    required Directory destination,
  }) async {
    await _checkPolicy(AttachmentAction.export, scope);
    // Reject relative paths, UNC shares and Windows device namespace paths
    // before making any filesystem call against the selected destination.
    if (!destination.isAbsolute ||
        destination.path.startsWith(r'\\') ||
        destination.path.startsWith('//') ||
        (Platform.isWindows &&
            !RegExp(r'^[A-Za-z]:[\\/]').hasMatch(destination.path))) {
      throw const AttachmentException(AttachmentError.unsafeDestination);
    }
    final content = await read(scope, id);
    return _storage(() async {
      _validateName(content.metadata.filename);
      if (_allowedTypes[p.extension(content.metadata.filename).toLowerCase()] !=
          content.metadata.contentType) {
        throw const AttachmentException(AttachmentError.corruptBytes);
      }
      if (await FileSystemEntity.type(destination.path, followLinks: false) !=
          FileSystemEntityType.directory) {
        throw const AttachmentException(AttachmentError.unsafeDestination);
      }
      final selected = await destination.resolveSymbolicLinks();
      final root = await _root.resolveSymbolicLinks();
      if (p.equals(selected, root) || p.isWithin(root, selected)) {
        throw const AttachmentException(AttachmentError.unsafeDestination);
      }
      final target = File(p.join(selected, content.metadata.filename));
      if (!p.isWithin(selected, target.path)) {
        throw const AttachmentException(AttachmentError.unsafeDestination);
      }
      if (await FileSystemEntity.type(target.path, followLinks: false) !=
          FileSystemEntityType.notFound) {
        throw const AttachmentException(AttachmentError.destinationExists);
      }
      var created = false;
      try {
        await target.create(exclusive: true);
        created = true;
        await target.writeAsBytes(content.bytes, flush: true);
        return target;
      } on Object {
        if (created) {
          try {
            await target.delete();
          } on Object {
            // Preserve the original export error; no success is reported.
          }
        }
        rethrow;
      }
    });
  }
}
