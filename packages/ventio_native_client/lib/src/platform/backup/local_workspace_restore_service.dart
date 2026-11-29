import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:ffi/ffi.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common/sqlite_api.dart';
import 'package:win32/win32.dart';

import 'local_workspace_backup_service.dart';

typedef RestoreSpaceProbe =
    FutureOr<bool> Function(Directory target, int requiredBytes);
typedef RestoreStepProbe = FutureOr<void> Function(String step);

/// Test seam representing abrupt process loss. The restore journal is retained
/// so startup recovery can exercise the same path as a terminated process.
class RestoreInterruptionSimulation implements Exception {}

class LocalWorkspaceRestoreException implements Exception {
  const LocalWorkspaceRestoreException(this.code, this.message);
  final String code;
  final String message;
  @override
  String toString() => '$code: $message';
}

/// Applies a verified local backup before the workspace stores are opened.
/// A durable journal plus retained rollback copies recover an interrupted
/// replacement on the next startup; no Host queue is opened or replayed.
class LocalWorkspaceRestoreService {
  LocalWorkspaceRestoreService({
    required this.factory,
    this.spaceProbe,
    this.stepProbe,
    Random? random,
  }) : _random = random ?? Random.secure();

  final DatabaseFactory factory;
  final RestoreSpaceProbe? spaceProbe;
  final RestoreStepProbe? stepProbe;
  final Random _random;

  Future<Map<String, dynamic>> preflight({
    required Directory backup,
    required Directory supportDirectory,
  }) async {
    final backupPath = p.normalize(backup.absolute.path);
    final targetPath = p.normalize(supportDirectory.absolute.path);
    if (p.equals(backupPath, targetPath) ||
        p.isWithin(targetPath, backupPath) ||
        p.isWithin(backupPath, targetPath)) {
      throw const LocalWorkspaceRestoreException(
        'UNSAFE_BACKUP_PATH',
        'The backup cannot be inside the live application data folder.',
      );
    }
    final type = await FileSystemEntity.type(backupPath, followLinks: false);
    if (type != FileSystemEntityType.directory) {
      throw const LocalWorkspaceRestoreException(
        'BACKUP_UNAVAILABLE',
        'Choose an existing backup folder.',
      );
    }
    final manifest = await LocalWorkspaceBackupService(
      factory: factory,
    ).verify(backup);
    final schema = manifest['sqliteSchemaVersion'];
    if (schema is! int || schema < 22 || schema > 25) {
      throw const LocalWorkspaceRestoreException(
        'INCOMPATIBLE_WORKSPACE_SCHEMA',
        'This backup uses an unsupported local workspace schema version.',
      );
    }
    await _ensureSafeLivePaths(supportDirectory);
    final backupBytes = await _backupBytes(backup, manifest);
    final priorBytes = await _protectedWorkspaceBytes(supportDirectory);
    final safetyMargin = backupBytes ~/ 10 + 1024 * 1024;
    final requiredBytes = backupBytes + priorBytes + safetyMargin;
    final hasSpace = spaceProbe == null
        ? _hasAvailableSpace(supportDirectory, requiredBytes)
        : await spaceProbe!(supportDirectory, requiredBytes);
    if (!hasSpace) {
      throw const LocalWorkspaceRestoreException(
        'INSUFFICIENT_SPACE',
        'There is not enough free space to stage a safe restore.',
      );
    }
    return manifest;
  }

  Future<void> restore({
    required Directory backup,
    required Directory supportDirectory,
    bool workspaceLockAlreadyHeld = false,
  }) async {
    final target = Directory(p.normalize(supportDirectory.absolute.path));
    if (!await target.exists()) {
      throw const LocalWorkspaceRestoreException(
        'TARGET_UNAVAILABLE',
        'The Ventio application data folder is unavailable.',
      );
    }
    await _ensureNoLinks(target);
    await _ensureSafeLivePaths(target);
    RandomAccessFile? lock;
    if (!workspaceLockAlreadyHeld) {
      final lockFile = File(p.join(target.path, '.ventio-workspace.lock'));
      await _ensureControlFile(lockFile);
      lock = await lockFile.open(mode: FileMode.append);
      try {
        await lock.lock(FileLock.exclusive);
      } on Object {
        await lock.close();
        throw const LocalWorkspaceRestoreException(
          'WORKSPACE_IN_USE',
          'Close every Ventio window before restoring this workspace.',
        );
      }
    }
    final token = List.generate(
      12,
      (_) => _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    final stage = Directory(p.join(target.path, '.restore-stage-$token'));
    final rollback = Directory(p.join(target.path, '.restore-rollback-$token'));
    final journal = File(p.join(target.path, '.ventio-restore-journal.json'));
    final marker = File(p.join(target.path, '.restore-committed-$token'));
    try {
      await _ensureControlFile(journal);
      await _ensureControlFile(File('${journal.path}.tmp'));
      await _ensureControlFile(marker);
      await recoverInterrupted(supportDirectory: target);
      final manifest = await preflight(
        backup: backup,
        supportDirectory: target,
      );
      await _step('preflight-complete');
      final manifestFiles = manifest['files'];
      if (manifestFiles is! List) {
        throw const LocalWorkspaceRestoreException(
          'INVALID_BACKUP_MANIFEST',
          'The backup manifest does not list its validated files.',
        );
      }
      await stage.create();
      await rollback.create();
      await _copyBackupData(backup, stage);
      await _verifyStaged(stage, manifestFiles);
      final targets = <_RestoreTarget>[
        for (final suffix in ['', '-wal', '-shm', '-journal'])
          _RestoreTarget(
            live: File(p.join(target.path, 'ventio_extensions.sqlite3$suffix')),
            staged: File(
              p.join(stage.path, 'ventio_extensions.sqlite3$suffix'),
            ),
            rollback: File(
              p.join(rollback.path, 'ventio_extensions.sqlite3$suffix'),
            ),
          ),
        _RestoreTarget(
          live: Directory(p.join(target.path, 'ventio_attachments')),
          staged: Directory(p.join(stage.path, 'ventio_attachments')),
          rollback: Directory(p.join(rollback.path, 'ventio_attachments')),
        ),
      ];
      final existed = <String, bool>{};
      final rollbackDigests = <String, String>{};
      for (final item in targets) {
        existed[item.name] = await item.live.exists();
        if (existed[item.name]!) {
          await _copyEntity(item.live, item.rollback);
          rollbackDigests[item.name] = await _digestEntity(item.rollback);
        }
      }
      await _writeJournal(journal, token, 'prepared', existed, rollbackDigests);
      for (final item in targets) {
        if (await item.live.exists()) await item.live.delete(recursive: true);
        await _step('removed:${item.name}');
        if (await item.staged.exists()) {
          await item.staged.rename(item.live.path);
        }
        await _step('replaced:${item.name}');
      }
      await _verifyLive(target, manifestFiles);
      await _writeCommitMarker(target, token);
      await _cleanup(journal, stage, rollback, marker: marker);
    } on Object catch (error) {
      if (error is RestoreInterruptionSimulation) rethrow;
      try {
        if (await journal.exists()) {
          await _recoverFromJournal(target, journal);
        } else {
          if (await stage.exists()) await stage.delete(recursive: true);
          if (await rollback.exists()) await rollback.delete(recursive: true);
        }
      } on Object catch (recoveryError) {
        throw LocalWorkspaceRestoreException(
          'RECOVERY_REQUIRED',
          'Restore failed and recovery is incomplete: $recoveryError',
        );
      }
      rethrow;
    } finally {
      if (lock != null) {
        try {
          await lock.unlock();
        } finally {
          await lock.close();
        }
      }
    }
  }

  /// Rolls back an unfinished restore or finishes cleanup after a committed
  /// restore. Call this at startup before opening either local database.
  Future<void> recoverInterrupted({required Directory supportDirectory}) async {
    final target = Directory(p.normalize(supportDirectory.absolute.path));
    final journal = File(p.join(target.path, '.ventio-restore-journal.json'));
    await _ensureControlFile(journal);
    await _ensureControlFile(File('${journal.path}.tmp'));
    if (await journal.exists()) await _recoverFromJournal(target, journal);
    for (final entity in target.listSync(followLinks: false)) {
      final name = p.basename(entity.path);
      final stageMatch = RegExp(
        r'^\.restore-stage-[0-9a-f]{24}$',
      ).hasMatch(name);
      final rollbackMatch = RegExp(
        r'^\.restore-rollback-[0-9a-f]{24}$',
      ).hasMatch(name);
      final markerMatch = RegExp(
        r'^\.restore-committed-[0-9a-f]{24}$',
      ).hasMatch(name);
      if (!stageMatch && !rollbackMatch && !markerMatch) continue;
      final expectedType = markerMatch
          ? FileSystemEntityType.file
          : FileSystemEntityType.directory;
      if (await FileSystemEntity.type(entity.path, followLinks: false) !=
          expectedType) {
        throw const LocalWorkspaceRestoreException(
          'UNSAFE_RESTORE_CONTROL_PATH',
          'An interrupted restore control path has an unexpected type.',
        );
      }
      if (markerMatch &&
          await File(entity.path).readAsString() != 'committed\n') {
        throw const LocalWorkspaceRestoreException(
          'RESTORE_JOURNAL_CORRUPT',
          'An orphaned restore marker is invalid.',
        );
      }
      await entity.delete(recursive: true);
    }
  }

  Future<void> _recoverFromJournal(Directory target, File journal) async {
    final decoded = jsonDecode(await journal.readAsString());
    if (decoded is! Map<String, dynamic> ||
        decoded['formatVersion'] != 1 ||
        decoded['token'] is! String ||
        decoded['phase'] != 'prepared' ||
        decoded['existed'] is! Map<String, dynamic>) {
      throw const LocalWorkspaceRestoreException(
        'RESTORE_JOURNAL_CORRUPT',
        'The interrupted restore journal is invalid; live files were left untouched.',
      );
    }
    final token = decoded['token']! as String;
    if (!RegExp(r'^[0-9a-f]{24}$').hasMatch(token)) {
      throw const LocalWorkspaceRestoreException(
        'RESTORE_JOURNAL_CORRUPT',
        'The interrupted restore journal contains an unsafe path.',
      );
    }
    final marker = File(p.join(target.path, '.restore-committed-$token'));
    await _ensureControlFile(marker);
    final committed = await marker.exists();
    if (committed && await marker.readAsString() != 'committed\n') {
      throw const LocalWorkspaceRestoreException(
        'RESTORE_JOURNAL_CORRUPT',
        'The restore commit marker is invalid; live files were left untouched.',
      );
    }
    final stage = Directory(p.join(target.path, '.restore-stage-$token'));
    final rollback = Directory(p.join(target.path, '.restore-rollback-$token'));
    const names = [
      'ventio_extensions.sqlite3',
      'ventio_extensions.sqlite3-wal',
      'ventio_extensions.sqlite3-shm',
      'ventio_extensions.sqlite3-journal',
      'ventio_attachments',
    ];
    final existed = Map<String, dynamic>.from(decoded['existed']! as Map);
    if (existed.keys.toSet().difference(names.toSet()).isNotEmpty ||
        names.toSet().difference(existed.keys.toSet()).isNotEmpty ||
        existed.values.any((value) => value is! bool)) {
      throw const LocalWorkspaceRestoreException(
        'RESTORE_JOURNAL_CORRUPT',
        'The restore journal has incomplete prior-state metadata.',
      );
    }
    final rawDigests = decoded['rollbackDigests'];
    final rollbackDigests = rawDigests == null
        ? null
        : rawDigests is Map<String, dynamic>
        ? Map<String, dynamic>.from(rawDigests)
        : throw const LocalWorkspaceRestoreException(
            'RESTORE_JOURNAL_CORRUPT',
            'The restore journal has invalid rollback checksums.',
          );
    final stageType = await FileSystemEntity.type(
      stage.path,
      followLinks: false,
    );
    if (stageType != FileSystemEntityType.notFound &&
        stageType != FileSystemEntityType.directory) {
      throw const LocalWorkspaceRestoreException(
        'UNSAFE_RESTORE_CONTROL_PATH',
        'The interrupted restore stage is not a regular folder.',
      );
    }
    final rollbackType = await FileSystemEntity.type(
      rollback.path,
      followLinks: false,
    );
    if (rollbackType != FileSystemEntityType.notFound &&
        rollbackType != FileSystemEntityType.directory) {
      throw const LocalWorkspaceRestoreException(
        'UNSAFE_RESTORE_CONTROL_PATH',
        'The interrupted restore rollback is not a regular folder.',
      );
    }
    if (rollbackType == FileSystemEntityType.directory) {
      await _digestEntity(rollback);
    }

    // Validate every rollback entity before deleting or replacing any live
    // file. A missing/corrupt later entry must not leave an earlier entry
    // partially rolled back.
    if (!committed) {
      final digestNames = <String>{};
      for (final name in names) {
        final isDirectory = name == 'ventio_attachments';
        final savedPath = p.join(rollback.path, name);
        final savedType = await FileSystemEntity.type(
          savedPath,
          followLinks: false,
        );
        if (existed[name] == true) {
          final expectedType = isDirectory
              ? FileSystemEntityType.directory
              : FileSystemEntityType.file;
          if (savedType != expectedType) {
            throw const LocalWorkspaceRestoreException(
              'ROLLBACK_DATA_MISSING',
              'A prior workspace file needed for recovery is missing or unsafe.',
            );
          }
          if (rollbackDigests != null) {
            final digest = rollbackDigests[name];
            if (digest is! String ||
                !RegExp(r'^[0-9a-f]{64}$').hasMatch(digest) ||
                await _digestEntity(
                      isDirectory ? Directory(savedPath) : File(savedPath),
                    ) !=
                    digest) {
              throw const LocalWorkspaceRestoreException(
                'ROLLBACK_CHECKSUM_MISMATCH',
                'A rollback copy failed integrity validation; live files were left untouched.',
              );
            }
            digestNames.add(name);
          }
        } else if (savedType != FileSystemEntityType.notFound) {
          throw const LocalWorkspaceRestoreException(
            'RESTORE_JOURNAL_CORRUPT',
            'The rollback folder contains a file absent from the recorded prior workspace.',
          );
        }
      }
      if (rollbackDigests != null &&
          (rollbackDigests.keys.toSet().difference(digestNames).isNotEmpty ||
              digestNames
                  .difference(rollbackDigests.keys.toSet())
                  .isNotEmpty)) {
        throw const LocalWorkspaceRestoreException(
          'RESTORE_JOURNAL_CORRUPT',
          'The restore journal rollback checksums do not match its prior-state metadata.',
        );
      }
      await _ensureSafeLivePaths(target);
    }
    if (!committed) {
      for (final name in names) {
        final live = name == 'ventio_attachments'
            ? Directory(p.join(target.path, name))
            : File(p.join(target.path, name));
        final saved = name == 'ventio_attachments'
            ? Directory(p.join(rollback.path, name))
            : File(p.join(rollback.path, name));
        if (await live.exists()) await live.delete(recursive: true);
        if (existed[name] == true) {
          await _copyEntity(saved, live);
        }
      }
      if (rollbackDigests != null) {
        for (final name in names) {
          if (existed[name] != true) continue;
          final livePath = p.join(target.path, name);
          final digest = await _digestEntity(
            name == 'ventio_attachments' ? Directory(livePath) : File(livePath),
          );
          if (digest != rollbackDigests[name]) {
            throw const LocalWorkspaceRestoreException(
              'ROLLBACK_CHECKSUM_MISMATCH',
              'A restored prior workspace file failed integrity validation.',
            );
          }
        }
      }
      await _writeCommitMarker(target, token);
    }
    await _cleanup(journal, stage, rollback, marker: marker);
  }

  Future<void> _copyBackupData(Directory backup, Directory stage) async {
    final data = Directory(p.join(backup.path, 'data'));
    await File(
      p.join(data.path, 'ventio_extensions.sqlite3'),
    ).copy(p.join(stage.path, 'ventio_extensions.sqlite3'));
    await _copyEntity(
      Directory(p.join(data.path, 'ventio_attachments')),
      Directory(p.join(stage.path, 'ventio_attachments')),
    );
  }

  Future<void> _verifyStaged(
    Directory stage, [
    List<dynamic>? manifestFiles,
  ]) async {
    if (manifestFiles != null) {
      await _verifyManifestFiles(stage, manifestFiles, strict: true);
    }
    await _verifyDatabase(
      File(p.join(stage.path, 'ventio_extensions.sqlite3')),
    );
    final attachments = Directory(p.join(stage.path, 'ventio_attachments'));
    await _verifyDatabase(
      File(p.join(attachments.path, 'attachments.sqlite3')),
    );
    final ids = await _attachmentIds(
      File(p.join(attachments.path, 'attachments.sqlite3')),
    );
    final files = Directory(p.join(attachments.path, 'files'));
    final actual = files
        .listSync(followLinks: false)
        .whereType<File>()
        .map((file) => p.basenameWithoutExtension(file.path))
        .toSet();
    if (actual.length != ids.length || !actual.containsAll(ids)) {
      throw const LocalWorkspaceRestoreException(
        'ATTACHMENT_SET_MISMATCH',
        'The staged attachment files do not match their database.',
      );
    }
  }

  Future<void> _verifyLive(
    Directory target,
    List<dynamic> manifestFiles,
  ) async {
    await _verifyManifestFiles(target, manifestFiles, strict: false);
    await _verifyStaged(Directory(target.path));
  }

  Future<void> _verifyManifestFiles(
    Directory root,
    List<dynamic> manifestFiles, {
    required bool strict,
  }) async {
    final expected = <String, (int, String)>{};
    for (final raw in manifestFiles) {
      if (raw is! Map<String, dynamic> ||
          raw['path'] is! String ||
          raw['size'] is! int ||
          raw['sha256'] is! String) {
        throw const LocalWorkspaceRestoreException(
          'INVALID_BACKUP_MANIFEST',
          'A backup file entry is malformed.',
        );
      }
      final manifestPath = raw['path']! as String;
      if (!manifestPath.startsWith('data/')) {
        throw const LocalWorkspaceRestoreException(
          'INVALID_BACKUP_MANIFEST',
          'A workspace file has an unexpected manifest path.',
        );
      }
      final relative = manifestPath.substring('data/'.length);
      final resolved = p.normalize(
        p.joinAll([root.path, ...p.posix.split(relative)]),
      );
      if (!p.isWithin(root.path, resolved) ||
          p.isAbsolute(relative) ||
          expected.containsKey(relative)) {
        throw const LocalWorkspaceRestoreException(
          'INVALID_BACKUP_MANIFEST',
          'A workspace file has an unsafe or duplicate manifest path.',
        );
      }
      final digest = raw['sha256']! as String;
      if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(digest)) {
        throw const LocalWorkspaceRestoreException(
          'INVALID_BACKUP_MANIFEST',
          'A workspace file checksum is invalid.',
        );
      }
      expected[relative] = (raw['size']! as int, digest);
      if (await FileSystemEntity.type(resolved, followLinks: false) !=
          FileSystemEntityType.file) {
        throw const LocalWorkspaceRestoreException(
          'STAGED_CONTENT_MISMATCH',
          'A required staged workspace file is missing or unsafe.',
        );
      }
      final file = File(resolved);
      final actualDigest = await sha256.bind(file.openRead()).first;
      if (await file.length() != raw['size'] ||
          actualDigest.toString() != digest) {
        throw const LocalWorkspaceRestoreException(
          'STAGED_CONTENT_MISMATCH',
          'Staged workspace content does not match the validated backup manifest.',
        );
      }
    }
    if (strict) {
      final actual = <String>{};
      await for (final entity in root.list(
        recursive: true,
        followLinks: false,
      )) {
        if (entity is File) {
          actual.add(
            p.relative(entity.path, from: root.path).replaceAll('\\', '/'),
          );
        } else if (entity is Link) {
          throw const LocalWorkspaceRestoreException(
            'UNSAFE_RESTORE_PATH',
            'The staged workspace contains a symbolic link.',
          );
        }
      }
      if (actual.length != expected.length ||
          !actual.containsAll(expected.keys)) {
        throw const LocalWorkspaceRestoreException(
          'STAGED_CONTENT_MISMATCH',
          'Staged workspace files do not match the validated backup manifest.',
        );
      }
    }
  }

  Future<void> _verifyDatabase(File file) async {
    final db = await factory.openDatabase(
      file.path,
      options: OpenDatabaseOptions(singleInstance: false),
    );
    try {
      final integrity = await db.rawQuery('PRAGMA integrity_check');
      final foreignKeys = await db.rawQuery('PRAGMA foreign_key_check');
      if (integrity.length != 1 ||
          integrity.single.values.single != 'ok' ||
          foreignKeys.isNotEmpty) {
        throw const LocalWorkspaceRestoreException(
          'DATABASE_INTEGRITY_FAILURE',
          'A staged workspace database failed integrity validation.',
        );
      }
    } finally {
      await db.close();
    }
  }

  Future<Set<String>> _attachmentIds(File database) async {
    final db = await factory.openDatabase(
      database.path,
      options: OpenDatabaseOptions(singleInstance: false),
    );
    try {
      final rows = await db.query('attachments', columns: const ['id']);
      return rows.map((row) => row['id']! as String).toSet();
    } finally {
      await db.close();
    }
  }

  bool _hasAvailableSpace(Directory target, int requiredBytes) {
    if (!Platform.isWindows) return true;
    final path = target.absolute.path.toNativeUtf16();
    final available = calloc<Uint64>();
    try {
      final result = GetDiskFreeSpaceEx(
        PCWSTR(path),
        available,
        nullptr,
        nullptr,
      );
      if (!result.value) {
        throw const LocalWorkspaceRestoreException(
          'SPACE_CHECK_UNAVAILABLE',
          'Free space on the restore volume could not be checked.',
        );
      }
      return available.value >= requiredBytes;
    } finally {
      calloc.free(path);
      calloc.free(available);
    }
  }

  Future<int> _backupBytes(
    Directory backup,
    Map<String, dynamic> manifest,
  ) async {
    var total = 0;
    for (final file in manifest['files'] as List) {
      total += (file as Map<String, dynamic>)['size'] as int;
    }
    return total;
  }

  Future<int> _protectedWorkspaceBytes(Directory target) async {
    var total = 0;
    final files = <FileSystemEntity>[
      for (final name in [
        'ventio_extensions.sqlite3',
        'ventio_extensions.sqlite3-wal',
        'ventio_extensions.sqlite3-shm',
        'ventio_extensions.sqlite3-journal',
      ])
        File(p.join(target.path, name)),
    ];
    final attachments = Directory(p.join(target.path, 'ventio_attachments'));
    if (await attachments.exists()) {
      await for (final entity in attachments.list(
        recursive: true,
        followLinks: false,
      )) {
        files.add(entity);
      }
    }
    for (final entity in files) {
      final type = await FileSystemEntity.type(entity.path, followLinks: false);
      if (type == FileSystemEntityType.notFound ||
          type == FileSystemEntityType.directory) {
        continue;
      }
      if (type != FileSystemEntityType.file) {
        throw const LocalWorkspaceRestoreException(
          'UNSAFE_TARGET',
          'The current workspace contains a symbolic link or special file.',
        );
      }
      total += await (entity as File).length();
    }
    return total;
  }

  Future<void> _writeJournal(
    File journal,
    String token,
    String phase,
    Map<String, bool> existed,
    Map<String, String> rollbackDigests,
  ) async {
    final temporary = File('${journal.path}.tmp');
    await _ensureControlFile(temporary);
    await temporary.writeAsString(
      jsonEncode({
        'formatVersion': 1,
        'token': token,
        'phase': phase,
        'existed': existed,
        'rollbackDigests': rollbackDigests,
      }),
      flush: true,
    );
    if (await journal.exists()) await journal.delete();
    await temporary.rename(journal.path);
  }

  Future<void> _writeCommitMarker(Directory target, String token) async {
    final marker = File(p.join(target.path, '.restore-committed-$token'));
    final temporary = File('${marker.path}.tmp');
    await _ensureControlFile(marker);
    await _ensureControlFile(temporary);
    await temporary.writeAsString('committed\n', flush: true);
    await temporary.rename(marker.path);
  }

  Future<String> _digestEntity(FileSystemEntity entity) async {
    if (entity is File) {
      return (await sha256.bind(entity.openRead()).first).toString();
    }
    if (entity is! Directory) {
      throw const LocalWorkspaceRestoreException(
        'UNSAFE_RESTORE_CONTROL_PATH',
        'A restore recovery path is not a regular file or folder.',
      );
    }
    final entries = <Map<String, String>>[];
    await for (final child in entity.list(
      recursive: true,
      followLinks: false,
    )) {
      if (child is Directory) continue;
      if (child is! File) {
        throw const LocalWorkspaceRestoreException(
          'UNSAFE_RESTORE_CONTROL_PATH',
          'Rollback folders cannot contain symbolic links or special files.',
        );
      }
      entries.add({
        'path': p.relative(child.path, from: entity.path).replaceAll('\\', '/'),
        'sha256': (await sha256.bind(child.openRead()).first).toString(),
      });
    }
    entries.sort((a, b) => a['path']!.compareTo(b['path']!));
    return sha256.convert(utf8.encode(jsonEncode(entries))).toString();
  }

  Future<void> _cleanup(
    File journal,
    Directory stage,
    Directory rollback, {
    File? marker,
  }) async {
    if (await stage.exists()) await stage.delete(recursive: true);
    await _step('cleanup:stage');
    if (await rollback.exists()) await rollback.delete(recursive: true);
    await _step('cleanup:rollback');
    if (await journal.exists()) await journal.delete();
    await _step('cleanup:journal');
    if (marker != null && await marker.exists()) await marker.delete();
    await _step('cleanup:marker');
  }

  Future<void> _copyEntity(
    FileSystemEntity source,
    FileSystemEntity target,
  ) async {
    if (source is File && target is File) {
      await target.parent.create(recursive: true);
      await source.copy(target.path);
      return;
    }
    if (source is! Directory || target is! Directory) {
      throw const LocalWorkspaceRestoreException(
        'RESTORE_PATH_TYPE',
        'A workspace path has an unexpected type.',
      );
    }
    await target.create(recursive: true);
    await for (final entity in source.list(followLinks: false)) {
      final name = p.basename(entity.path);
      final childTarget = p.join(target.path, name);
      if (entity is File) {
        await entity.copy(childTarget);
      } else if (entity is Directory) {
        await _copyEntity(entity, Directory(childTarget));
      } else {
        throw const LocalWorkspaceRestoreException(
          'UNSAFE_RESTORE_PATH',
          'A workspace directory contains a symbolic link or special file.',
        );
      }
    }
  }

  Future<void> _ensureControlFile(File file) async {
    final type = await FileSystemEntity.type(file.path, followLinks: false);
    if (type != FileSystemEntityType.notFound &&
        type != FileSystemEntityType.file) {
      throw const LocalWorkspaceRestoreException(
        'UNSAFE_RESTORE_CONTROL_PATH',
        'A restore control path is not a regular file.',
      );
    }
  }

  Future<void> _ensureSafeLivePaths(Directory target) async {
    for (final name in [
      'ventio_extensions.sqlite3',
      'ventio_extensions.sqlite3-wal',
      'ventio_extensions.sqlite3-shm',
      'ventio_extensions.sqlite3-journal',
    ]) {
      final path = p.join(target.path, name);
      final type = await FileSystemEntity.type(path, followLinks: false);
      if (type != FileSystemEntityType.notFound &&
          type != FileSystemEntityType.file) {
        throw const LocalWorkspaceRestoreException(
          'UNSAFE_TARGET',
          'The local workspace database path is not a regular file.',
        );
      }
    }
    final attachmentPath = p.join(target.path, 'ventio_attachments');
    final attachmentType = await FileSystemEntity.type(
      attachmentPath,
      followLinks: false,
    );
    if (attachmentType != FileSystemEntityType.notFound &&
        attachmentType != FileSystemEntityType.directory) {
      throw const LocalWorkspaceRestoreException(
        'UNSAFE_TARGET',
        'The local attachment path is not a regular folder.',
      );
    }
  }

  Future<void> _ensureNoLinks(Directory directory) async {
    var current = Directory(directory.absolute.path);
    while (true) {
      if (await FileSystemEntity.type(current.path, followLinks: false) ==
          FileSystemEntityType.link) {
        throw const LocalWorkspaceRestoreException(
          'UNSAFE_TARGET',
          'The live workspace path cannot contain symbolic links.',
        );
      }
      final parent = current.parent;
      if (parent.path == current.path) break;
      current = parent;
    }
  }

  Future<void> _step(String step) async {
    try {
      await stepProbe?.call(step);
    } on Object {
      rethrow;
    }
  }
}

class _RestoreTarget {
  const _RestoreTarget({
    required this.live,
    required this.staged,
    required this.rollback,
  });
  final FileSystemEntity live;
  final FileSystemEntity staged;
  final FileSystemEntity rollback;
  String get name => p.basename(live.path);
}
