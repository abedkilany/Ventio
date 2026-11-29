part of '../local_extension_store.dart';

String? _uniqueConstraintKey(
  UniqueConstraintDefinition constraint,
  Map<String, dynamic> values,
) {
  final components = <Map<String, Object?>>[];
  for (final name in constraint.fields) {
    if (!values.containsKey(name) || values[name] == null) {
      // S009 uses NULLS DISTINCT: any null component opts out.
      return null;
    }
    final value = values[name];
    final normalized = value is String && constraint.collation == 'unicode_ci'
        ? value.trim().toLowerCase()
        : value;
    components.add({'type': value.runtimeType.toString(), 'value': normalized});
  }
  return canonicalJson(components);
}

Map<String, dynamic> _decodeConstraintRecord(Object? raw) {
  try {
    final decoded = jsonDecode(raw! as String);
    if (decoded is! Map) throw const FormatException();
    return Map<String, dynamic>.from(decoded);
  } catch (_) {
    throw const ExtensionStoreException(
      'INVALID_STORED_RECORD',
      'A stored record cannot be evaluated against the declared constraints.',
    );
  }
}

extension _LocalExtensionConstraintEnforcement on LocalExtensionStore {
  Future<void> _validateUniqueConstraints(
    Transaction transaction,
    DocTypeDefinition definition,
    Map<String, dynamic> values,
    RecordScope scope, {
    String? excludingRecordId,
  }) async {
    if (definition.uniqueConstraints.isEmpty) return;
    final rows = await transaction.query(
      _recordsTable,
      columns: const ['record_id', 'data_json'],
      where: '''module_id=? AND doctype_name=? AND organization_id=?
        AND company_id=? AND branch_id=? AND is_deleted=0''',
      whereArgs: [
        definition.moduleId,
        definition.name,
        scope.organizationId,
        scope.companyId,
        scope.branchId,
      ],
    );
    for (final constraint in definition.uniqueConstraints) {
      final candidate = _uniqueConstraintKey(constraint, values);
      if (candidate == null) continue;
      for (final row in rows) {
        if (row['record_id'] == excludingRecordId) continue;
        final existing = _decodeConstraintRecord(row['data_json']);
        if (_uniqueConstraintKey(constraint, existing) == candidate) {
          throw const ExtensionStoreException(
            'UNIQUE_CONSTRAINT_VIOLATION',
            'A record with the same value already exists for a declared unique constraint.',
          );
        }
      }
    }
  }

  Future<void> _validateExistingUniqueConstraints(
    Transaction transaction,
    DocTypeDefinition definition,
  ) async {
    if (definition.uniqueConstraints.isEmpty) return;
    final rows = await transaction.query(
      _recordsTable,
      columns: const [
        'record_id',
        'organization_id',
        'company_id',
        'branch_id',
        'data_json',
      ],
      where: 'module_id=? AND doctype_name=? AND is_deleted=0',
      whereArgs: [definition.moduleId, definition.name],
    );
    final seen = <String>{};
    for (final row in rows) {
      final values = _decodeConstraintRecord(row['data_json']);
      for (final constraint in definition.uniqueConstraints) {
        final key = _uniqueConstraintKey(constraint, values);
        if (key == null) continue;
        final identity = canonicalJson([
          row['organization_id'],
          row['company_id'],
          row['branch_id'],
          constraint.id,
          key,
        ]);
        if (!seen.add(identity)) {
          throw const ExtensionStoreException(
            'UNIQUE_CONSTRAINT_COLLISION',
            'Existing records conflict with the requested schema constraints.',
          );
        }
      }
    }
  }

  Future<void> _ensureNoReferencingRecords(
    Transaction transaction, {
    required String moduleId,
    required String docTypeName,
    required String recordId,
    required RecordScope scope,
  }) async {
    final definitions = await transaction.query(
      _docTypesTable,
      columns: const ['doctype_name', 'metadata_json'],
      where: 'module_id=?',
      whereArgs: [moduleId],
    );
    for (final row in definitions) {
      final definition = DocTypeDefinition.fromJson(
        _decodeMap(row['metadata_json']),
      );
      if (!definition.allFields.any(
        (field) =>
            field.type == 'reference' && field.referenceTo == docTypeName,
      )) {
        continue;
      }
      final records = await transaction.query(
        _recordsTable,
        columns: const ['data_json'],
        where: '''module_id=? AND doctype_name=? AND organization_id=?
          AND company_id=? AND branch_id=? AND is_deleted=0''',
        whereArgs: [
          moduleId,
          definition.name,
          scope.organizationId,
          scope.companyId,
          scope.branchId,
        ],
      );
      if (records.any((candidate) {
        final data = _decodeConstraintRecord(candidate['data_json']);
        return definition
            .referencesIn(data)
            .any(
              (reference) =>
                  reference.targetDocType == docTypeName &&
                  reference.recordId == recordId,
            );
      })) {
        throw const ExtensionStoreException(
          'REFERENCE_IN_USE',
          'The record is referenced by another local record and cannot be deleted.',
        );
      }
    }
  }
}
