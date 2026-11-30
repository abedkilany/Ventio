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
