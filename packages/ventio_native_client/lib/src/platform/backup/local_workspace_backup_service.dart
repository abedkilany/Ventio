import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common/sqlite_api.dart';
import 'package:ventio_core/ventio_core.dart';

import '../../application_manager/local_extension_store.dart';
import '../attachments/local_attachment_record_access.dart';
import '../attachments/local_record_attachment_service.dart';

typedef BackupWriteProbe = FutureOr<void> Function(String relativePath);

class LocalWorkspaceBackupException implements Exception {
  const LocalWorkspaceBackupException(this.code, this.message);

  final String code;
  final String message;

  @override
  String toString() => '$code: $message';
}

class LocalWorkspaceBackupResult {
  const LocalWorkspaceBackupResult({
    required this.directory,
    required this.fileCount,
    required this.packageCount,
    required this.manifestSha256,
  });

  final Directory directory;
  final int fileCount;
  final int packageCount;
  final String manifestSha256;
}

/// Writes complete local workspace backups into a new staged directory.
/// Both SQLite stores and attachment mutations are held behind their existing
/// per-store write queues until all snapshots and hashes have been verified.
class LocalWorkspaceBackupService {
  LocalWorkspaceBackupService({
    required this.factory,
    this.writeProbe,
    Random? random,
  }) : _random = random ?? Random.secure();

  final DatabaseFactory factory;
  final BackupWriteProbe? writeProbe;
  final Random _random;

  Future<LocalWorkspaceBackupResult> create({
    required LocalExtensionStore records,
    required LocalRecordAttachmentService attachments,
    required Directory destinationParent,
    bool Function()? isCancelled,
    DateTime Function()? clock,
  }) => LocalStoreAttachmentRecordAccess(records).withWorkspaceSnapshotLock(
    (databaseFile) => attachments.withBackupSnapshotLock(
      (attachmentRoot) => _createLocked(
        databaseFile: databaseFile,
        attachmentRoot: attachmentRoot,
        destinationParent: destinationParent,
        isCancelled: isCancelled,
        clock: clock ?? DateTime.now,
      ),
    ),
  );

  Future<LocalWorkspaceBackupResult> _createLocked({
    required File databaseFile,
    required Directory attachmentRoot,
    required Directory destinationParent,
    required bool Function()? isCancelled,
    required DateTime Function() clock,
  }) async {
    final parentType = await FileSystemEntity.type(
      destinationParent.absolute.path,
      followLinks: false,
    );
    if (parentType != FileSystemEntityType.directory) {
      throw const LocalWorkspaceBackupException(
        'UNSAFE_DESTINATION',
        'Choose an existing local folder that is not a symbolic link.',
      );
    }
    await _rejectLinkedPath(destinationParent.absolute);
    final normalizedParent = p.normalize(destinationParent.absolute.path);
    for (final protectedRoot in [databaseFile.parent, attachmentRoot]) {
      final normalizedSource = p.normalize(protectedRoot.absolute.path);
      if (p.equals(normalizedParent, normalizedSource) ||
          p.isWithin(normalizedSource, normalizedParent)) {
        throw const LocalWorkspaceBackupException(
          'UNSAFE_DESTINATION',
          'The backup destination cannot be inside Ventio application data.',
        );
      }
    }
    if (await FileSystemEntity.type(databaseFile.path, followLinks: false) !=
            FileSystemEntityType.file ||
        await FileSystemEntity.type(
              p.join(attachmentRoot.path, 'attachments.sqlite3'),
              followLinks: false,
            ) !=
            FileSystemEntityType.file) {
      throw const LocalWorkspaceBackupException(
        'SOURCE_UNAVAILABLE',
        'A required local workspace database is unavailable.',
      );
    }
    _checkCancelled(isCancelled);

    final timestamp = clock().toUtc().toIso8601String().replaceAll(':', '-');
    final nonce = List.generate(
      6,
      (_) => _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    final name = 'VentioBackup_${timestamp}_$nonce';
    final staging = Directory(p.join(normalizedParent, '.$name.partial'));
    final destination = Directory(p.join(normalizedParent, name));
    if (await FileSystemEntity.type(destination.path, followLinks: false) !=
        FileSystemEntityType.notFound) {
      throw const LocalWorkspaceBackupException(
        'DESTINATION_EXISTS',
        'The generated backup destination already exists.',
      );
    }
    final files = <Map<String, Object>>[];
    final packages = <Map<String, Object?>>[];
    try {
      await staging.create();
      final data = Directory(p.join(staging.path, 'data'));
      await data.create();
      final extensionSnapshot = File(
        p.join(data.path, 'ventio_extensions.sqlite3'),
      );
      await _snapshotDatabase(databaseFile, extensionSnapshot);
      await _validateDatabaseSnapshot(extensionSnapshot);
      final excludedOwnerCredentials = await _removeOwnerCredentials(
        extensionSnapshot,
      );
      await _validateDatabaseSnapshot(extensionSnapshot);
      await _recordFile(staging, extensionSnapshot, files, isCancelled);

      final attachmentData = Directory(p.join(data.path, 'ventio_attachments'));
      final attachmentFiles = Directory(p.join(attachmentData.path, 'files'));
      await attachmentFiles.create(recursive: true);
      final attachmentSnapshot = File(
        p.join(attachmentData.path, 'attachments.sqlite3'),
      );
      await _snapshotDatabase(
        File(p.join(attachmentRoot.path, 'attachments.sqlite3')),
        attachmentSnapshot,
      );
      await _validateDatabaseSnapshot(attachmentSnapshot);
      await _recordFile(staging, attachmentSnapshot, files, isCancelled);
      final attachmentCount = await _copyReferencedAttachments(
        attachmentSnapshot: attachmentSnapshot,
        attachmentRoot: attachmentRoot,
        destinationFiles: attachmentFiles,
        staging: staging,
        files: files,
        isCancelled: isCancelled,
      );
      await _readAndValidatePackages(extensionSnapshot, packages);
      _checkCancelled(isCancelled);

      files.sort(
        (a, b) => (a['path']! as String).compareTo(b['path']! as String),
      );
      packages.sort(
        (a, b) =>
            (a['moduleId']! as String).compareTo(b['moduleId']! as String),
      );
      final manifest = <String, Object?>{
        'formatVersion': 1,
        'createdAtUtc': clock().toUtc().toIso8601String(),
        'checksumAlgorithm': 'SHA-256',
        'sqliteSchemaVersion': await _schemaVersion(extensionSnapshot),
        'files': files,
        'packages': packages,
        'attachmentCount': attachmentCount,
        'configuration': {
          'localDatabaseSettingsIncluded': true,
          'secretCredentialsIncluded': false,
          'ownerReauthenticationRequired': excludedOwnerCredentials,
        },
      };
      final manifestBytes = utf8.encode(canonicalJson(manifest));
      final manifestFile = File(p.join(staging.path, 'manifest.json'));
      await writeProbe?.call('manifest.json');
      await manifestFile.writeAsBytes(manifestBytes, flush: true);
      final manifestDigest = sha256.convert(manifestBytes).toString();
      final checksumFile = File(p.join(staging.path, 'manifest.sha256'));
      await writeProbe?.call('manifest.sha256');
      await checksumFile.writeAsString('$manifestDigest\n', flush: true);
      await verify(staging);
      _checkCancelled(isCancelled);
      final completed = await staging.rename(destination.path);
      return LocalWorkspaceBackupResult(
        directory: completed,
        fileCount: files.length,
        packageCount: packages.length,
        manifestSha256: manifestDigest,
      );
    } on Object {
      try {
        if (await staging.exists()) await staging.delete(recursive: true);
      } on Object {
        // The incomplete directory is never reported as a successful backup.
      }
      rethrow;
    }
  }

  Future<Map<String, dynamic>> verify(Directory backup) async {
    if (await FileSystemEntity.type(backup.path, followLinks: false) !=
        FileSystemEntityType.directory) {
      throw const LocalWorkspaceBackupException(
        'INVALID_BACKUP',
        'The backup folder is unavailable.',
      );
    }
    await _rejectLinkedPath(backup);
    final manifestFile = File(p.join(backup.path, 'manifest.json'));
    final checksumFile = File(p.join(backup.path, 'manifest.sha256'));
    final bytes = await manifestFile.readAsBytes();
    final expectedManifest = (await checksumFile.readAsString()).trim();
    if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(expectedManifest) ||
        sha256.convert(bytes).toString() != expectedManifest) {
      throw const LocalWorkspaceBackupException(
        'MANIFEST_CHECKSUM_MISMATCH',
        'The backup manifest checksum is invalid.',
      );
    }
    final decoded = jsonDecode(utf8.decode(bytes));
    if (decoded is! Map<String, dynamic> ||
        decoded['formatVersion'] != 1 ||
        decoded['checksumAlgorithm'] != 'SHA-256' ||
        decoded['files'] is! List) {
      throw const LocalWorkspaceBackupException(
        'UNSUPPORTED_BACKUP_FORMAT',
        'The backup manifest format is unsupported or malformed.',
      );
    }
    final seen = <String>{};
    for (final raw in decoded['files']! as List) {
      if (raw is! Map<String, dynamic>) {
        throw const LocalWorkspaceBackupException(
          'INVALID_BACKUP_MANIFEST',
          'The backup file manifest is malformed.',
        );
      }
      final relative = raw['path'];
      final size = raw['size'];
      final digest = raw['sha256'];
      if (relative is! String ||
          relative.isEmpty ||
          p.isAbsolute(relative) ||
          p.posix.normalize(relative) != relative ||
          relative.split('/').any((part) => part == '..' || part == '.') ||
          !seen.add(relative) ||
          size is! int ||
          size < 0 ||
          digest is! String ||
          !RegExp(r'^[0-9a-f]{64}$').hasMatch(digest)) {
        throw const LocalWorkspaceBackupException(
          'INVALID_BACKUP_MANIFEST',
          'The backup contains an unsafe or invalid file entry.',
        );
      }
      final file = File(p.joinAll([backup.path, ...relative.split('/')]));
      var parent = Directory(backup.path);
      final pathSegments = relative.split('/');
      for (final segment in pathSegments.take(pathSegments.length - 1)) {
        parent = Directory(p.join(parent.path, segment));
        if (await FileSystemEntity.type(parent.path, followLinks: false) !=
            FileSystemEntityType.directory) {
          throw const LocalWorkspaceBackupException(
            'UNSAFE_BACKUP_PATH',
            'A backup path contains a missing or symbolic-link directory.',
          );
        }
      }
      if (await FileSystemEntity.type(file.path, followLinks: false) !=
          FileSystemEntityType.file) {
        throw const LocalWorkspaceBackupException(
          'BACKUP_FILE_MISSING',
          'A file listed in the backup is unavailable.',
        );
      }
      if (await file.length() != size || await _digestFile(file) != digest) {
        throw const LocalWorkspaceBackupException(
          'BACKUP_FILE_TAMPERED',
          'A backed-up file does not match its manifest checksum.',
        );
      }
    }
    if (!seen.contains('data/ventio_extensions.sqlite3') ||
        !seen.contains('data/ventio_attachments/attachments.sqlite3')) {
      throw const LocalWorkspaceBackupException(
        'INCOMPLETE_BACKUP',
        'The backup does not contain both workspace databases.',
      );
    }
    final packages = <Map<String, Object?>>[];
    await _readAndValidatePackages(
      File(p.join(backup.path, 'data', 'ventio_extensions.sqlite3')),
      packages,
    );
    if (canonicalJson(decoded['packages']) != canonicalJson(packages)) {
      throw const LocalWorkspaceBackupException(
        'PACKAGE_MANIFEST_MISMATCH',
        'The package manifest does not match the backed-up applications.',
      );
    }
    final attachmentCount = await _verifyAttachmentSnapshot(
      File(
        p.join(
          backup.path,
          'data',
          'ventio_attachments',
          'attachments.sqlite3',
        ),
      ),
      Directory(p.join(backup.path, 'data', 'ventio_attachments', 'files')),
      seen,
    );
    if (decoded['attachmentCount'] != attachmentCount) {
      throw const LocalWorkspaceBackupException(
        'ATTACHMENT_MANIFEST_MISMATCH',
        'The attachment count does not match the backup manifest.',
      );
    }
    await _verifyOwnerCredentialsExcluded(
      File(p.join(backup.path, 'data', 'ventio_extensions.sqlite3')),
    );
    return decoded;
  }

  Future<int> _verifyAttachmentSnapshot(
    File snapshot,
    Directory files,
    Set<String> manifestPaths,
  ) async {
    final db = await factory.openDatabase(
      snapshot.path,
      options: OpenDatabaseOptions(singleInstance: false),
    );
    try {
      final rows = await db.query(
        'attachments',
        columns: const ['id', 'byte_count', 'sha256_hex'],
        orderBy: 'id',
      );
      for (final row in rows) {
        final id = row['id'];
        final byteCount = row['byte_count'];
        final digest = row['sha256_hex'];
        final relative = 'data/ventio_attachments/files/$id.blob';
        if (id is! String ||
            !RegExp(r'^[0-9a-f]{32}$').hasMatch(id) ||
            byteCount is! int ||
            byteCount <= 0 ||
            digest is! String ||
            !RegExp(r'^[0-9a-f]{64}$').hasMatch(digest) ||
            !manifestPaths.contains(relative)) {
          throw const LocalWorkspaceBackupException(
            'INVALID_ATTACHMENT_METADATA',
            'The attachment database does not match its backup manifest.',
          );
        }
        final file = File(p.join(files.path, '$id.blob'));
        if (await file.length() != byteCount ||
            await _digestFile(file) != digest) {
          throw const LocalWorkspaceBackupException(
            'ATTACHMENT_CHECKSUM_MISMATCH',
            'An attachment failed its stored checksum.',
          );
        }
      }
      return rows.length;
    } finally {
      await db.close();
    }
  }

  Future<void> _verifyOwnerCredentialsExcluded(File snapshot) async {
    await _validateDatabaseSnapshot(snapshot);
    final db = await factory.openDatabase(
      snapshot.path,
      options: OpenDatabaseOptions(singleInstance: false),
    );
    try {
      final usersTable = await db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'local_users'",
      );
      if (usersTable.isNotEmpty &&
          (await db.query(
            'local_users',
            columns: const ['user_id'],
          )).isNotEmpty) {
        throw const LocalWorkspaceBackupException(
          'CREDENTIALS_INCLUDED',
          'The backup workspace still contains owner credential verifiers.',
        );
      }
      for (final tableName in const [
        'local_owner_recovery',
        'local_auth_attempts',
      ]) {
        final table = await db.rawQuery(
          'SELECT name FROM sqlite_master WHERE type = ? AND name = ?',
          ['table', tableName],
        );
        if (table.isNotEmpty &&
            (await db.query(
              tableName,
              columns: const ['workspace_id'],
            )).isNotEmpty) {
          throw const LocalWorkspaceBackupException(
            'CREDENTIALS_INCLUDED',
            'The backup workspace still contains excluded local security data.',
          );
        }
      }
    } finally {
      await db.close();
    }
  }

  Future<int> _copyReferencedAttachments({
    required File attachmentSnapshot,
    required Directory attachmentRoot,
    required Directory destinationFiles,
    required Directory staging,
    required List<Map<String, Object>> files,
    required bool Function()? isCancelled,
  }) async {
    final snapshotDb = await factory.openDatabase(
      attachmentSnapshot.path,
      options: OpenDatabaseOptions(singleInstance: false),
    );
    try {
      final rows = await snapshotDb.query(
        'attachments',
        columns: const ['id', 'byte_count', 'sha256_hex'],
        orderBy: 'id',
      );
      for (final row in rows) {
        _checkCancelled(isCancelled);
        final id = row['id'];
        final byteCount = row['byte_count'];
        final digest = row['sha256_hex'];
        if (id is! String ||
            !RegExp(r'^[0-9a-f]{32}$').hasMatch(id) ||
            byteCount is! int ||
            byteCount <= 0 ||
            digest is! String ||
            !RegExp(r'^[0-9a-f]{64}$').hasMatch(digest)) {
          throw const LocalWorkspaceBackupException(
            'INVALID_ATTACHMENT_METADATA',
            'Attachment metadata failed backup validation.',
          );
        }
        final source = File(p.join(attachmentRoot.path, 'files', '$id.blob'));
        final target = File(p.join(destinationFiles.path, '$id.blob'));
        if (await FileSystemEntity.type(source.path, followLinks: false) !=
            FileSystemEntityType.file) {
          throw const LocalWorkspaceBackupException(
            'ATTACHMENT_BYTES_MISSING',
            'An attachment referenced by the workspace is unavailable.',
          );
        }
        if (await source.length() != byteCount ||
            await _digestFile(source) != digest) {
          throw const LocalWorkspaceBackupException(
            'ATTACHMENT_CHECKSUM_MISMATCH',
            'An attachment failed its stored checksum.',
          );
        }
        await writeProbe?.call(
          p.posix.join('data/ventio_attachments/files', '$id.blob'),
        );
        await source.copy(target.path);
        await _recordFile(staging, target, files, isCancelled);
      }
      return rows.length;
    } finally {
      await snapshotDb.close();
    }
  }

  Future<void> _readAndValidatePackages(
    File snapshot,
    List<Map<String, Object?>> result,
  ) async {
    final db = await factory.openDatabase(
      snapshot.path,
      options: OpenDatabaseOptions(singleInstance: false),
    );
    try {
      final rows = await db.query(
        'local_extensions',
        columns: const [
          'module_id',
          'version',
          'state',
          'installed_bundle_json',
        ],
        orderBy: 'module_id',
      );
      for (final row in rows) {
        final moduleId = row['module_id'];
        final version = row['version'];
        final state = row['state'];
        final raw = row['installed_bundle_json'];
        if (moduleId is! String || version is! String || state is! String) {
          throw const LocalWorkspaceBackupException(
            'INVALID_PACKAGE_STATE',
            'An installed application has invalid package metadata.',
          );
        }
        if (!const {
          'DRAFT',
          'ACTIVE_LOCAL',
          'DISABLED_LOCAL',
        }.contains(state)) {
          throw const LocalWorkspaceBackupException(
            'INVALID_PACKAGE_STATE',
            'An installed application has an unsupported local state.',
          );
        }
        try {
          semverParts(version);
        } on Object {
          throw const LocalWorkspaceBackupException(
            'INVALID_PACKAGE_VERSION',
            'An installed application has an invalid semantic version.',
          );
        }
        if (raw == null) {
          result.add({
            'moduleId': moduleId,
            'version': version,
            'state': state,
            'packageSha256': null,
          });
          continue;
        }
        final decoded = jsonDecode(raw as String);
        if (decoded is! Map<String, dynamic>) {
          throw const LocalWorkspaceBackupException(
            'INVALID_PACKAGE_STATE',
            'An installed package snapshot is malformed.',
          );
        }
        final bundle = ExtensionBundle.fromJson(
          decoded,
          allowSensitiveDocTypes: true,
        );
        if (bundle.moduleId != moduleId || bundle.version != version) {
          throw const LocalWorkspaceBackupException(
            'PACKAGE_IDENTITY_MISMATCH',
            'An installed package does not match its local application identity.',
          );
        }
        result.add({
          'moduleId': moduleId,
          'version': version,
          'state': state,
          'packageSha256': sha256
              .convert(utf8.encode(canonicalJson(bundle.toJson())))
              .toString(),
        });
      }
    } finally {
      await db.close();
    }
  }

  Future<bool> _removeOwnerCredentials(File snapshot) async {
    final db = await factory.openDatabase(
      snapshot.path,
      options: OpenDatabaseOptions(singleInstance: false),
    );
    try {
      await db.execute('PRAGMA foreign_keys = ON');
      final table = await db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'local_users'",
      );
      if (table.isEmpty) return false;
      final users = await db.query('local_users', columns: const ['user_id']);
      await db.execute('PRAGMA secure_delete = ON');
      final assignmentsTable = await db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'local_role_assignments'",
      );
      if (assignmentsTable.isNotEmpty) {
        await db.delete(
          'local_role_assignments',
          where: 'user_id IN (SELECT user_id FROM local_users)',
        );
      }
      final recoveryTable = await db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'local_owner_recovery'",
      );
      if (recoveryTable.isNotEmpty) {
        await db.delete('local_owner_recovery');
      }
      final rememberedTable = await db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'local_remembered_owner'",
      );
      if (rememberedTable.isNotEmpty) {
        await db.delete('local_remembered_owner');
      }
      await db.delete('local_users');
      final attemptsTable = await db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'local_auth_attempts'",
      );
      if (attemptsTable.isNotEmpty) {
        await db.delete('local_auth_attempts');
      }
      // VACUUM INTO produced a compact snapshot before deletion. Compact it
      // again after sanitization so freed database pages cannot retain the
      // excluded credential verifiers.
      await db.execute('VACUUM');
      return users.isNotEmpty;
    } finally {
      await db.close();
    }
  }

  Future<int> _schemaVersion(File snapshot) async {
    final db = await factory.openDatabase(
      snapshot.path,
      options: OpenDatabaseOptions(singleInstance: false),
    );
    try {
      final rows = await db.rawQuery('PRAGMA user_version');
      final version = rows.single.values.single;
      if (version is! int || version <= 0) {
        throw const LocalWorkspaceBackupException(
          'INVALID_DATABASE_VERSION',
          'The workspace database version is unsupported.',
        );
      }
      return version;
    } finally {
      await db.close();
    }
  }

  Future<void> _snapshotDatabase(File source, File destination) async {
    await destination.parent.create(recursive: true);
    final db = await factory.openDatabase(
      source.path,
      options: OpenDatabaseOptions(singleInstance: false),
    );
    try {
      final escaped = destination.path.replaceAll("'", "''");
      await db.execute("VACUUM INTO '$escaped'");
    } finally {
      await db.close();
    }
  }

  Future<void> _validateDatabaseSnapshot(File snapshot) async {
    final db = await factory.openDatabase(
      snapshot.path,
      options: OpenDatabaseOptions(singleInstance: false),
    );
    try {
      final integrity = await db.rawQuery('PRAGMA integrity_check');
      if (integrity.length != 1 || integrity.single.values.single != 'ok') {
        throw const LocalWorkspaceBackupException(
          'DATABASE_INTEGRITY_FAILED',
          'A workspace database snapshot failed SQLite integrity validation.',
        );
      }
      if ((await db.rawQuery('PRAGMA foreign_key_check')).isNotEmpty) {
        throw const LocalWorkspaceBackupException(
          'DATABASE_FOREIGN_KEY_FAILED',
          'A workspace database snapshot contains invalid relationships.',
        );
      }
    } finally {
      await db.close();
    }
  }

  Future<void> _recordFile(
    Directory staging,
    File file,
    List<Map<String, Object>> files,
    bool Function()? isCancelled,
  ) async {
    _checkCancelled(isCancelled);
    final relative = p.posix.joinAll(
      p.relative(file.path, from: staging.path).split(p.separator),
    );
    await writeProbe?.call(relative);
    files.add({
      'path': relative,
      'size': await file.length(),
      'sha256': await _digestFile(file),
    });
  }

  Future<String> _digestFile(File file) async =>
      sha256.convert(await file.readAsBytes()).toString();

  Future<void> _rejectLinkedPath(Directory directory) async {
    var current = p.normalize(directory.absolute.path);
    while (true) {
      if (await FileSystemEntity.type(current, followLinks: false) ==
          FileSystemEntityType.link) {
        throw const LocalWorkspaceBackupException(
          'UNSAFE_DESTINATION',
          'The backup destination cannot contain symbolic links.',
        );
      }
      final parent = p.dirname(current);
      if (parent == current) break;
      current = parent;
    }
  }

  void _checkCancelled(bool Function()? isCancelled) {
    if (isCancelled?.call() == true) {
      throw const LocalWorkspaceBackupException(
        'BACKUP_CANCELLED',
        'The backup was cancelled before completion.',
      );
    }
  }
}
