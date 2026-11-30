import 'dart:convert';

import 'package:ventio_core/ventio_core.dart';

const localSchemaMigrationHistoryTableName =
    'local_schema_migration_history';
const localDocTypesTableName = 'local_extension_doctypes';
const localCustomizationsTableName = 'local_extension_customizations';
const localCustomFieldsJsonColumn = 'custom_fields_json';

Map<String, dynamic> decodeStoredMap(Object? value) {
  if (value is! String) {
    throw const FormatException('Stored metadata is invalid.');
  }
  final decoded = jsonDecode(value);
  if (decoded is! Map) {
    throw const FormatException('Stored metadata is invalid.');
  }
  return Map<String, dynamic>.from(decoded);
}

bool isValidLocalDocTypeName(String value) =>
    RegExp(r'^[A-Z][A-Za-z0-9_]*$').hasMatch(value);
bool isValidLocalFieldName(String value) =>
    RegExp(r'^[a-z][A-Za-z0-9_]*$').hasMatch(value);
String localPermissionPrefix(String moduleId) =>
    'extension.${moduleId.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '_')}';

class LocalSchemaChangePreview {
  const LocalSchemaChangePreview({
    required this.currentVersion,
    required this.nextVersion,
    required this.recordCount,
    required this.changedRecordCount,
    required this.addedFields,
    required this.renamedFields,
    required this.removedFields,
    required this.typeChanges,
    required this.constraintChanges,
    required this.blockingReasons,
  });

  final int? currentVersion;
  final int nextVersion;
  final int recordCount;
  final int changedRecordCount;
  final List<String> addedFields;
  final List<String> renamedFields;
  final List<String> removedFields;
  final List<String> typeChanges;
  final List<String> constraintChanges;
  final List<String> blockingReasons;

  bool get hasChanges =>
      addedFields.isNotEmpty ||
      renamedFields.isNotEmpty ||
      removedFields.isNotEmpty ||
      typeChanges.isNotEmpty ||
      constraintChanges.isNotEmpty ||
      changedRecordCount > 0;

  bool get canApply => blockingReasons.isEmpty;
}

class LocalSchemaMigrationHistoryEntry {
  const LocalSchemaMigrationHistoryEntry({
    required this.moduleId,
    required this.docTypeName,
    required this.fromVersion,
    required this.toVersion,
    required this.checksum,
    required this.recordCount,
    required this.appliedAtUtc,
  });

  final String moduleId;
  final String docTypeName;
  final int fromVersion;
  final int toVersion;
  final String checksum;
  final int recordCount;
  final DateTime appliedAtUtc;

  factory LocalSchemaMigrationHistoryEntry.fromRow(Map<String, Object?> row) =>
      LocalSchemaMigrationHistoryEntry(
        moduleId: row['module_id']! as String,
        docTypeName: row['doctype_name']! as String,
        fromVersion: row['from_version']! as int,
        toVersion: row['to_version']! as int,
        checksum: row['checksum']! as String,
        recordCount: row['record_count']! as int,
        appliedAtUtc: DateTime.parse(row['applied_at_utc']! as String),
      );
}

