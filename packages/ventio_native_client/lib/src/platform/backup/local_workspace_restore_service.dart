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
import 'local_workspace_restore_contracts.dart';
import 'local_workspace_restore_recovery.dart';

export 'local_workspace_restore_contracts.dart';

/// Applies a verified local backup before the workspace stores are opened.
/// A durable journal plus retained rollback copies recover an interrupted
/// replacement on the next startup; no Host queue is opened or replayed.
class LocalWorkspaceRestoreService {
  LocalWorkspaceRestoreService({
    required this.factory,
    this.spaceProbe,
    this.stepProbe,
    Random? random,
  }) : _random = random ?? Random.secure(),
       _recovery = LocalWorkspaceRestoreRecovery(stepProbe: stepProbe);

  final DatabaseFactory factory;
  final RestoreSpaceProbe? spaceProbe;
  final RestoreStepProbe? stepProbe;
  final Random _random;
  final LocalWorkspaceRestoreRecovery _recovery;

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
    final supportedSchema =
        schema is int && ((schema >= 22 && schema <= 25) || schema == 28);
    if (!supportedSchema) {
      throw const LocalWorkspaceRestoreException(
        'INCOMPATIBLE_WORKSPACE_SCHEMA',
        'This backup uses an unsupported local workspace schema version.',
      );
    }
    await _recovery.ensureSafeLivePaths(supportDirectory);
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
    await _recovery.ensureSafeLivePaths(target);
    RandomAccessFile? lock;
    if (!workspaceLockAlreadyHeld) {
      final lockFile = File(p.join(target.path, '.ventio-workspace.lock'));
      await _recovery.ensureControlFile(lockFile);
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
      await _recovery.ensureControlFile(journal);
      await _recovery.ensureControlFile(File('${journal.path}.tmp'));
      await _recovery.ensureControlFile(marker);
      await _recovery.recoverInterrupted(supportDirectory: target);
      final manifest = await preflight(
        backup: backup,
        supportDirectory: target,
      );
      await _recovery.step('preflight-complete');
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
          await _recovery.copyEntity(item.live, item.rollback);
          rollbackDigests[item.name] = await _recovery.digestEntity(
            item.rollback,
          );
        }
      }
      await _writeJournal(journal, token, 'prepared', existed, rollbackDigests);
      for (final item in targets) {
        if (await item.live.exists()) await item.live.delete(recursive: true);
        await _recovery.step('removed:${item.name}');
        if (await item.staged.exists()) {
          await item.staged.rename(item.live.path);
        }
        await _recovery.step('replaced:${item.name}');
      }
      await _verifyLive(target, manifestFiles);
      await _recovery.writeCommitMarker(target, token);
      await _recovery.cleanup(journal, stage, rollback, marker: marker);
    } on Object catch (error) {
      if (error is RestoreInterruptionSimulation) rethrow;
      try {
        if (await journal.exists()) {
          await _recovery.recoverJournal(target, journal);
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
  /// restore. Startup must call this before opening either workspace database.
  Future<void> recoverInterrupted({required Directory supportDirectory}) =>
      _recovery.recoverInterrupted(supportDirectory: supportDirectory);

  Future<void> _copyBackupData(Directory backup, Directory stage) async {
    final data = Directory(p.join(backup.path, 'data'));
    await File(
      p.join(data.path, 'ventio_extensions.sqlite3'),
    ).copy(p.join(stage.path, 'ventio_extensions.sqlite3'));
    await _recovery.copyEntity(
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
    await _recovery.ensureControlFile(temporary);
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
