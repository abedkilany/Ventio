part of '../local_extension_store.dart';


String permissionKey(String moduleId, String docTypeName, String operation) =>
    '${localPermissionPrefix(moduleId)}.${docTypeName.toLowerCase()}.$operation';


String _nextPatch(String version) {
  final parts = semverParts(version);
  return '${parts[0]}.${parts[1]}.${parts[2] + 1}';
}

Map<String, dynamic> _decodeMap(Object? value) => decodeStoredMap(value);

Future<int> _countRecords(DatabaseExecutor executor, String moduleId) =>
    LocalRecordRepository.countUsingExecutor(executor, moduleId);
