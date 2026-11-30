import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

import 'local_workspace_restore_contracts.dart';

/// Owns interrupted workspace-restore journal recovery and its filesystem
/// integrity helpers. The service preserves the existing lock lifecycle.
final class LocalWorkspaceRestoreRecovery {
  const LocalWorkspaceRestoreRecovery({this.stepProbe});

  final RestoreStepProbe? stepProbe;

  /// Rolls back an unfinished restore or finishes cleanup after a committed
  /// restore. Call this at startup before opening either local database.
  Future<void> recoverInterrupted({required Directory supportDirectory}) async {
    final target = Directory(p.normalize(supportDirectory.absolute.path));
    final journal = File(p.join(target.path, '.ventio-restore-journal.json'));
    await ensureControlFile(journal);
    await ensureControlFile(File('${journal.path}.tmp'));
    if (await journal.exists()) await recoverJournal(target, journal);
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

  Future<void> recoverJournal(Directory target, File journal) async {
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
    await ensureControlFile(marker);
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
      await digestEntity(rollback);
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
                await digestEntity(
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
      await ensureSafeLivePaths(target);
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
          await copyEntity(saved, live);
        }
      }
      if (rollbackDigests != null) {
        for (final name in names) {
          if (existed[name] != true) continue;
          final livePath = p.join(target.path, name);
          final digest = await digestEntity(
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
      await writeCommitMarker(target, token);
    }
    await cleanup(journal, stage, rollback, marker: marker);
  }

  Future<void> writeCommitMarker(Directory target, String token) async {
    final marker = File(p.join(target.path, '.restore-committed-$token'));
    final temporary = File('${marker.path}.tmp');
    await ensureControlFile(marker);
    await ensureControlFile(temporary);
    await temporary.writeAsString('committed\n', flush: true);
    await temporary.rename(marker.path);
  }

  Future<String> digestEntity(FileSystemEntity entity) async {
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

  Future<void> cleanup(
    File journal,
    Directory stage,
    Directory rollback, {
    File? marker,
  }) async {
    if (await stage.exists()) await stage.delete(recursive: true);
    await step('cleanup:stage');
    if (await rollback.exists()) await rollback.delete(recursive: true);
    await step('cleanup:rollback');
    if (await journal.exists()) await journal.delete();
    await step('cleanup:journal');
    if (marker != null && await marker.exists()) await marker.delete();
    await step('cleanup:marker');
  }

  Future<void> copyEntity(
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
        await copyEntity(entity, Directory(childTarget));
      } else {
        throw const LocalWorkspaceRestoreException(
          'UNSAFE_RESTORE_PATH',
          'A workspace directory contains a symbolic link or special file.',
        );
      }
    }
  }

  Future<void> ensureControlFile(File file) async {
    final type = await FileSystemEntity.type(file.path, followLinks: false);
    if (type != FileSystemEntityType.notFound &&
        type != FileSystemEntityType.file) {
      throw const LocalWorkspaceRestoreException(
        'UNSAFE_RESTORE_CONTROL_PATH',
        'A restore control path is not a regular file.',
      );
    }
  }

  Future<void> step(String step) async {
    try {
      await stepProbe?.call(step);
    } on Object {
      rethrow;
    }
  }

  Future<void> ensureSafeLivePaths(Directory target) async {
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
}
