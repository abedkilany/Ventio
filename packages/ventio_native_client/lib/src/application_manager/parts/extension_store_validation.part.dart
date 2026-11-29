part of '../local_extension_store.dart';

final RegExp _moduleId = RegExp(r'^[a-z][a-z0-9]*(?:[._-][a-z0-9]+)*$');
final RegExp _docTypeName = RegExp(r'^[A-Z][A-Za-z0-9_]*$');
final RegExp _fieldName = RegExp(r'^[a-z][A-Za-z0-9_]*$');

Map<String, String> _normalizeDependencies(
  String moduleId,
  Map<String, String> dependencies,
) {
  if (dependencies.length > 32) {
    throw const ExtensionStoreException(
      'TOO_MANY_DEPENDENCIES',
      'An extension may declare at most 32 dependencies.',
    );
  }
  final normalized = <String, String>{};
  for (final entry in dependencies.entries) {
    if (!_moduleId.hasMatch(entry.key) ||
        entry.key.length > 128 ||
        isReservedModuleId(entry.key)) {
      throw ExtensionStoreException(
        'INVALID_DEPENDENCY_ID',
        'Invalid dependency module ID: ${entry.key}',
      );
    }
    if (entry.key == moduleId) {
      throw const ExtensionStoreException(
        'INVALID_DEPENDENCY',
        'An extension cannot depend on itself.',
      );
    }
    semverParts(entry.value);
    normalized[entry.key] = entry.value;
  }
  return Map.unmodifiable(normalized);
}

Map<String, String> _decodeDependencies(String source) {
  final decoded = jsonDecode(source);
  if (decoded is! Map ||
      decoded.keys.any((key) => key is! String) ||
      decoded.values.any((value) => value is! String)) {
    throw const FormatException('Stored extension dependencies are invalid.');
  }
  final dependencies = decoded.cast<String, String>();
  if (dependencies.keys.any(
    (id) => !_moduleId.hasMatch(id) || isReservedModuleId(id),
  )) {
    throw const FormatException('Stored extension dependencies are invalid.');
  }
  return dependencies;
}

bool _versionSatisfies(String version, String minimumCompatibleVersion) {
  final current = semverParts(version);
  final minimum = semverParts(minimumCompatibleVersion);
  if (compareSemver(version, minimumCompatibleVersion) < 0) return false;
  if (minimum[0] == 0) {
    return current[0] == 0 && current[1] == minimum[1];
  }
  return current[0] == minimum[0];
}

bool _sameDependencies(Map<String, String> left, Map<String, String> right) =>
    left.length == right.length &&
    left.entries.every((entry) => right[entry.key] == entry.value);

String permissionKey(String moduleId, String docTypeName, String operation) =>
    '${_permissionPrefix(moduleId)}.${docTypeName.toLowerCase()}.$operation';

String _permissionPrefix(String moduleId) =>
    'extension.${moduleId.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '_')}';

String _nextPatch(String version) {
  final parts = semverParts(version);
  return '${parts[0]}.${parts[1]}.${parts[2] + 1}';
}

Map<String, dynamic> _decodeMap(Object? value) {
  if (value is! String) {
    throw const FormatException('Stored metadata is invalid.');
  }
  final decoded = jsonDecode(value);
  if (decoded is! Map) {
    throw const FormatException('Stored metadata is invalid.');
  }
  return Map<String, dynamic>.from(decoded);
}

Future<int> _countRecords(DatabaseExecutor executor, String moduleId) async {
  final rows = await executor.rawQuery(
    'SELECT COUNT(*) AS count FROM $_recordsTable WHERE module_id = ?',
    [moduleId],
  );
  return rows.single['count']! as int;
}
