import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:ventio_core/ventio_core.dart';

/// Device-local authoring drafts. These files are not package metadata and are
/// never activated or dispatched by this store.
class LocalConditionActionGraphDraftStore {
  LocalConditionActionGraphDraftStore({required Directory directory})
    : _directory = directory;

  static const maxDraftBytes = 256 * 1024;

  final Directory _directory;

  Future<ConditionActionGraph?> load({
    required String moduleId,
    required String docTypeName,
  }) async {
    final file = File(_path(moduleId, docTypeName));
    final type = await FileSystemEntity.type(file.path, followLinks: false);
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
            'graph',
          }).isNotEmpty ||
          json['version'] != 1 ||
          json['moduleId'] != moduleId ||
          json['docType'] != docTypeName) {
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
      'graph': canonicalGraph.toJson(),
    });
    if (utf8.encode(encoded).length > maxDraftBytes) {
      throw const ContractError(
        'INVALID_CONDITION_ACTION_DRAFT',
        'The local graph draft exceeds its storage bound.',
      );
    }
    await _directory.create(recursive: true);
    final target = File(_path(moduleId, docTypeName));
    final targetType = await FileSystemEntity.type(
      target.path,
      followLinks: false,
    );
    if (targetType != FileSystemEntityType.notFound &&
        targetType != FileSystemEntityType.file) {
      throw const ContractError(
        'INVALID_CONDITION_ACTION_DRAFT',
        'The local graph draft path is not a regular file.',
      );
    }
    final temporary = File('${target.path}.tmp');
    final temporaryType = await FileSystemEntity.type(
      temporary.path,
      followLinks: false,
    );
    if (temporaryType != FileSystemEntityType.notFound &&
        temporaryType != FileSystemEntityType.file) {
      throw const ContractError(
        'INVALID_CONDITION_ACTION_DRAFT',
        'The temporary graph draft path is not a regular file.',
      );
    }
    if (temporaryType == FileSystemEntityType.file) await temporary.delete();
    await temporary.writeAsString(encoded, flush: true);
    if (targetType == FileSystemEntityType.file) await target.delete();
    await temporary.rename(target.path);
  }

  Future<void> delete({
    required String moduleId,
    required String docTypeName,
  }) async {
    final file = File(_path(moduleId, docTypeName));
    if (await FileSystemEntity.type(file.path, followLinks: false) ==
        FileSystemEntityType.file) {
      await file.delete();
    }
  }

  String _path(String moduleId, String docTypeName) {
    if (!isValidModuleId(moduleId) ||
        !RegExp(r'^[A-Z][A-Za-z0-9_]{0,79}$').hasMatch(docTypeName)) {
      throw const ContractError(
        'INVALID_CONDITION_ACTION_DRAFT',
        'The local graph draft identity is invalid.',
      );
    }
    final key = sha256.convert(utf8.encode('$moduleId\n$docTypeName'));
    return p.join(_directory.path, '$key.json');
  }
}
