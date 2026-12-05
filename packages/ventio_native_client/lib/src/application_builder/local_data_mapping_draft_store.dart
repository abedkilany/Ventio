import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:path/path.dart' as p;
import 'package:ventio_core/ventio_core.dart';

/// Identity-scoped local authoring drafts. Saving never activates or executes
/// a data mapping and never changes installed package metadata.
class LocalDataMappingDraftStore {
  LocalDataMappingDraftStore({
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

  Future<DataMappingDefinition?> load({
    required String moduleId,
    required String docTypeName,
  }) async {
    final targetPath = await _safeTargetPath(moduleId, docTypeName);
    final target = File(targetPath);
    final backup = File(_backupPath(targetPath));
    final targetType = await FileSystemEntity.type(
      target.path,
      followLinks: false,
    );
    final backupType = await FileSystemEntity.type(
      backup.path,
      followLinks: false,
    );
    if ((targetType != FileSystemEntityType.notFound &&
            targetType != FileSystemEntityType.file) ||
        (backupType != FileSystemEntityType.notFound &&
            backupType != FileSystemEntityType.file)) {
      throw _invalidDraft();
    }
    final file = backupType == FileSystemEntityType.file ? backup : target;
    final type = backupType == FileSystemEntityType.file
        ? backupType
        : targetType;
    if (type == FileSystemEntityType.notFound) return null;
    if (await file.length() > maxDraftBytes) throw _invalidDraft();
    try {
      final json = requireMap(jsonDecode(await file.readAsString()), 'draft');
      if (json.keys.toSet().difference(const {
            'version',
            'moduleId',
            'docType',
            'workspaceId',
            'userId',
            'mapping',
          }).isNotEmpty ||
          json['version'] != 1 ||
          json['moduleId'] != moduleId ||
          json['docType'] != docTypeName ||
          json['workspaceId'] != workspaceId ||
          json['userId'] != userId) {
        throw _invalidDraft();
      }
      return DataMappingDefinition.fromJson(
        requireMap(json['mapping'], 'mapping draft'),
      );
    } on ContractError {
      rethrow;
    } on Object {
      throw _invalidDraft();
    }
  }

  Future<void> save({
    required String moduleId,
    required String docTypeName,
    required DataMappingDefinition mapping,
  }) async {
    final canonicalMapping = DataMappingDefinition.fromJson(mapping.toJson());
    final encoded = canonicalJson({
      'version': 1,
      'moduleId': moduleId,
      'docType': docTypeName,
      'workspaceId': workspaceId,
      'userId': userId,
      'mapping': canonicalMapping.toJson(),
    });
    if (utf8.encode(encoded).length > maxDraftBytes) throw _invalidDraft();

    final targetPath = await _safeTargetPath(
      moduleId,
      docTypeName,
      create: true,
    );
    final target = File(targetPath);
    final backup = File(_backupPath(targetPath));
    final targetType = await FileSystemEntity.type(
      target.path,
      followLinks: false,
    );
    final backupType = await FileSystemEntity.type(
      backup.path,
      followLinks: false,
    );
    if ((targetType != FileSystemEntityType.notFound &&
            targetType != FileSystemEntityType.file) ||
        (backupType != FileSystemEntityType.notFound &&
            backupType != FileSystemEntityType.file)) {
      throw _invalidDraft();
    }
    if (backupType == FileSystemEntityType.file) {
      if (targetType == FileSystemEntityType.file) await target.delete();
      await _renameFile(backup, target.path);
    }

    File? temporary;
    RandomAccessFile? handle;
    final random = Random.secure();
    for (var attempt = 0; attempt < 8; attempt++) {
      final suffix = List<int>.generate(16, (_) => random.nextInt(256))
          .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
          .join();
      final candidate = File(
        p.join(p.dirname(target.path), '.${p.basename(target.path)}.$suffix.tmp'),
      );
      try {
        handle = await candidate.open(mode: FileMode.writeOnlyExclusive);
        temporary = candidate;
        break;
      } on FileSystemException {
        // Never reuse an existing temporary path.
      }
    }
    if (temporary == null || handle == null) throw _invalidDraft();

    var backedUp = false;
    try {
      await handle.writeString(encoded);
      await handle.flush();
      await handle.close();
      handle = null;
      if (await _safeTargetPath(moduleId, docTypeName) != target.path) {
        throw _invalidDraft();
      }
      final currentType = await FileSystemEntity.type(
        target.path,
        followLinks: false,
      );
      if (currentType == FileSystemEntityType.file) {
        if (await FileSystemEntity.type(backup.path, followLinks: false) !=
            FileSystemEntityType.notFound) {
          throw _invalidDraft();
        }
        await _renameFile(target, backup.path);
        backedUp = true;
      } else if (currentType != FileSystemEntityType.notFound) {
        throw _invalidDraft();
      }
      await _renameFile(temporary, target.path);
      temporary = null;
      if (backedUp &&
          await FileSystemEntity.type(backup.path, followLinks: false) ==
              FileSystemEntityType.file) {
        await backup.delete();
      }
    } on Object {
      if (backedUp &&
          await FileSystemEntity.type(backup.path, followLinks: false) ==
              FileSystemEntityType.file) {
        try {
          final currentType = await FileSystemEntity.type(
            target.path,
            followLinks: false,
          );
          if (currentType == FileSystemEntityType.file) await target.delete();
          if (currentType == FileSystemEntityType.file ||
              currentType == FileSystemEntityType.notFound) {
            await _renameFile(backup, target.path);
          }
        } on Object {
          // load() selects the retained recovery file when restoration fails.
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
    final targetPath = await _safeTargetPath(moduleId, docTypeName);
    for (final file in [File(targetPath), File(_backupPath(targetPath))]) {
      final type = await FileSystemEntity.type(file.path, followLinks: false);
      if (type == FileSystemEntityType.file) await file.delete();
      if (type != FileSystemEntityType.file &&
          type != FileSystemEntityType.notFound) {
        throw _invalidDraft();
      }
    }
  }

  String _path(String moduleId, String docTypeName) {
    if (!isValidModuleId(moduleId) ||
        !RegExp(r'^[A-Z][A-Za-z0-9_]{0,79}$').hasMatch(docTypeName) ||
        workspaceId.isEmpty ||
        userId.isEmpty) {
      throw _invalidDraft();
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
    final canonical = await _directory.absolute.resolveSymbolicLinks();
    if (p.normalize(canonical) != absoluteDirectory) throw _invalidDraft();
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
        throw _invalidDraft();
      }
    }
  }

  ContractError _invalidDraft() => const ContractError(
    'INVALID_DATA_MAPPING_DRAFT',
    'The local data mapping draft is unavailable or invalid.',
  );

  String _backupPath(String targetPath) => '$targetPath.previous';
}
