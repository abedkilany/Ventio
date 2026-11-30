part of '../local_extension_store.dart';


String permissionKey(String moduleId, String docTypeName, String operation) =>
    '${localPermissionPrefix(moduleId)}.${docTypeName.toLowerCase()}.$operation';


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
