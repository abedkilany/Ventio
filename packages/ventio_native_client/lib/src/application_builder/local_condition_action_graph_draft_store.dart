import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:path/path.dart' as p;
import 'package:ventio_core/ventio_core.dart';

/// Device-local authoring drafts. These files are not package metadata and are
/// never activated or dispatched by this store.
class LocalConditionActionGraphDraftStore {
  LocalConditionActionGraphDraftStore({
    required Directory directory,
    required this.workspaceId,
    required this.userId,
    @visibleForTesting
    Future<File> Function(File source, String destination)? renameFile,
  }) : _directory = directory,
       _renameFile =
           renameFile ?? ((source, destination) => source.rename(destination));

  static const maxDraftBytes = 256 * 1024;

  final Directory _directory;
  final String workspaceId;
  final String userId;
  final Future<File> Function(File source, String destination) _renameFile;

  Future<ConditionActionGraph?> load({
    required String moduleId,
    required String docTypeName,
  }) async {
    final targetPath = await _safeTargetPath(moduleId, docTypeName);
    final target = File(targetPath);
    var file = target;
    var type = await FileSystemEntity.type(file.path, followLinks: false);
    final backup = File(_backupPath(targetPath));
    final backupType = await FileSystemEntity.type(
      backup.path,
      followLinks: false,
    );
    if (backupType == FileSystemEntityType.file) {
      // The backup remains authoritative until a replacement has completed
      // and its recovery copy has been removed.
      file = backup;
      type = backupType;
    } else if (type == FileSystemEntityType.notFound) {
      type = backupType;
    }
    if (type == FileSystemEntityType.notFound) return null;
    if (type != FileSystemEntityType.file ||
        await file.length() > maxDraftBytes) {
      throw const ContractError(
        'INVALID_CONDITION_ACTION_DRAFT',
        'The local graph draft is unavailable or exceeds its bound.',
      );
    }
    try {
      final decoded = jsonDecode(await file.readAsString());
      final json = requireMap(decoded, 'condition action draft');
      if (json.keys.toSet().difference(const {
            'version',
            'moduleId',
            'docType',
            'workspaceId',
            'userId',
            'graph',
          }).isNotEmpty ||
          json['version'] != 1 ||
          json['moduleId'] != moduleId ||
          json['docType'] != docTypeName ||
          json['workspaceId'] != workspaceId ||
          json['userId'] != userId) {
        throw const ContractError(
          'INVALID_CONDITION_ACTION_DRAFT',
          'The local graph draft identity is invalid.',
        );
      }
      return ConditionActionGraph.fromJson(
        requireMap(json['graph'], 'condition action draft graph'),
      );
    } on ContractError {
      rethrow;
    } on Object {
      throw const ContractError(
        'INVALID_CONDITION_ACTION_DRAFT',
        'The local graph draft could not be read.',
      );
    }
  }

  Future<void> save({
    required String moduleId,
    required String docTypeName,
    required ConditionActionGraph graph,
  }) async {
    final canonicalGraph = ConditionActionGraph.fromJson(graph.toJson());
    final encoded = canonicalJson({
      'version': 1,
      'moduleId': moduleId,
      'docType': docTypeName,
      'workspaceId': workspaceId,
      'userId': userId,
      'graph': canonicalGraph.toJson(),
    });
    if (utf8.encode(encoded).length > maxDraftBytes) {
      throw const ContractError(
        'INVALID_CONDITION_ACTION_DRAFT',
        'The local graph draft exceeds its storage bound.',
      );
    }
    final targetPath = await _safeTargetPath(
      moduleId,
      docTypeName,
      create: true,
    );
    final target = File(targetPath);
    final targetType = await FileSystemEntity.type(
      target.path,
      followLinks: false,
    );
    if (targetType != FileSystemEntityType.notFound &&
        targetType != FileSystemEntityType.file) {
      throw _invalidPath();
    }
    final backup = File(_backupPath(target.path));
    var backupType = await FileSystemEntity.type(
      backup.path,
      followLinks: false,
    );
    if (backupType != FileSystemEntityType.notFound &&
        backupType != FileSystemEntityType.file) {
      throw _invalidPath();
    }
    if (backupType == FileSystemEntityType.file) {
      if (targetType == FileSystemEntityType.file) {
        // The backup is authoritative after an interrupted/failed install.
        // Keep it until it has been moved back to the target path.
        await target.delete();
      } else if (targetType != FileSystemEntityType.notFound) {
        throw _invalidPath();
      }
      await _renameFile(backup, target.path);
    }

    File? temporary;
    RandomAccessFile? handle;
    final random = Random.secure();
    for (var attempt = 0; attempt < 8; attempt++) {
      final nonce = List<int>.generate(16, (_) => random.nextInt(256));
      final suffix = nonce
          .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
          .join();
      final candidate = File(
        p.join(
          p.dirname(target.path),
          '.${p.basename(target.path)}.$suffix.tmp',
        ),
      );
      try {
        handle = await candidate.open(mode: FileMode.writeOnlyExclusive);
        temporary = candidate;
        break;
      } on FileSystemException {
        // An existing name is never removed or reused; choose a fresh one.
      }
    }
    if (temporary == null || handle == null) {
      throw const ContractError(
        'INVALID_CONDITION_ACTION_DRAFT',
        'A unique temporary graph draft could not be created.',
      );
    }
    var hasBackup = false;
    try {
      await handle.writeString(encoded);
      await handle.flush();
      await handle.close();
      handle = null;
      // Recheck parents and target immediately before same-directory rename.
      final checkedTarget = await _safeTargetPath(moduleId, docTypeName);
      if (checkedTarget != target.path) throw _invalidPath();
      final checkedType = await FileSystemEntity.type(
        target.path,
        followLinks: false,
      );
      if (checkedType != FileSystemEntityType.notFound &&
          checkedType != FileSystemEntityType.file) {
        throw _invalidPath();
      }
      if (checkedType == FileSystemEntityType.file) {
        final checkedBackupType = await FileSystemEntity.type(
          backup.path,
          followLinks: false,
        );
        if (checkedBackupType != FileSystemEntityType.notFound) {
          throw _invalidPath();
        }
        // Move the last good draft aside before installing the new file.
        // Dart's rename API removes an existing destination first, so never
        // rename the new temp directly over the only copy of the old draft.
        await _renameFile(target, backup.path);
        hasBackup = true;
      }
      await _renameFile(temporary, target.path);
      temporary = null;
      if (hasBackup &&
          await FileSystemEntity.type(backup.path, followLinks: false) ==
              FileSystemEntityType.file) {
        await backup.delete();
      }
    } on Object {
      if (hasBackup &&
          await FileSystemEntity.type(backup.path, followLinks: false) ==
              FileSystemEntityType.file) {
        // Best-effort restoration; if it fails, load() recovers from the
        // retained backup path rather than losing the last good draft.
        try {
          final currentTargetType = await FileSystemEntity.type(
            target.path,
            followLinks: false,
          );
          if (currentTargetType == FileSystemEntityType.file) {
            await target.delete();
          } else if (currentTargetType != FileSystemEntityType.notFound) {
            throw _invalidPath();
          }
          await _renameFile(backup, target.path);
        } on Object {
          // Keep the backup in place for load() recovery.
        }
      }
      rethrow;
    } finally {
      await handle?.close();
      if (temporary != null &&
          await FileSystemEntity.type(temporary.path, followLinks: false) ==
              FileSystemEntityType.file) {
        await temporary.delete();
      }
    }
  }

  Future<void> delete({
    required String moduleId,
    required String docTypeName,
  }) async {
    final file = File(await _safeTargetPath(moduleId, docTypeName));
    if (await FileSystemEntity.type(file.path, followLinks: false) ==
        FileSystemEntityType.file) {
      await file.delete();
    }
    final backup = File(_backupPath(file.path));
    if (await FileSystemEntity.type(backup.path, followLinks: false) ==
        FileSystemEntityType.file) {
      await backup.delete();
    }
  }

  String _path(String moduleId, String docTypeName) {
    if (!isValidModuleId(moduleId) ||
        !RegExp(r'^[A-Z][A-Za-z0-9_]{0,79}$').hasMatch(docTypeName) ||
        workspaceId.isEmpty ||
        userId.isEmpty) {
      throw const ContractError(
        'INVALID_CONDITION_ACTION_DRAFT',
        'The local graph draft identity is invalid.',
      );
    }
    final key = sha256.convert(
      utf8.encode(canonicalJson([workspaceId, userId, moduleId, docTypeName])),
    );
    return p.join(_directory.path, '$key.json');
  }

  Future<String> _safeTargetPath(
    String moduleId,
    String docTypeName, {
    bool create = false,
  }) async {
    final target = _path(moduleId, docTypeName);
    final absoluteDirectory = p.normalize(p.absolute(_directory.path));
    await _ensureNoSymlinkParents(absoluteDirectory, create: create);
    if (!await Directory(absoluteDirectory).exists()) {
      return p.join(absoluteDirectory, p.basename(target));
    }
    final canonicalDirectory = await _directory.absolute.resolveSymbolicLinks();
    if (p.normalize(canonicalDirectory) != absoluteDirectory) throw _invalidPath();
    return p.join(absoluteDirectory, p.basename(target));
  }

  Future<void> _ensureNoSymlinkParents(
    String absolutePath, {
    required bool create,
  }) async {
    final root = p.rootPrefix(absolutePath);
    var current = root;
    for (final part in p.split(p.relative(absolutePath, from: root))) {
      if (part.isEmpty || part == '.') continue;
      current = p.join(current, part);
      var type = await FileSystemEntity.type(current, followLinks: false);
      if (type == FileSystemEntityType.notFound && create) {
        await Directory(current).create();
        type = await FileSystemEntity.type(current, followLinks: false);
      }
      if (type == FileSystemEntityType.link ||
          (type != FileSystemEntityType.notFound &&
              type != FileSystemEntityType.directory)) {
        throw _invalidPath();
      }
    }
  }

  ContractError _invalidPath() => const ContractError(
    'INVALID_CONDITION_ACTION_DRAFT',
    'The local graph draft path is unavailable or unsafe.',
  );

  String _backupPath(String targetPath) => '$targetPath.previous';
}
