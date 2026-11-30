part of '../local_extension_store.dart';

extension _LocalStoreRecordOperations on LocalExtensionStore {
  Map<String, dynamic> defaultValuesForNewRecord(DocTypeDefinition definition) {
    _ensureOpen();
    _requireLocalPermission('platform.extensions.read');
    final now = _clock();
    return {
      for (final field in definition.fields)
        if (field.hasDefault) field.name: field.resolveDefault(now: now),
    };
  }

  /// Resolve declared defaults for a newly added child row without persistence.
  Map<String, dynamic> defaultValuesForNewChildRow(
    ChildDocTypeDefinition definition,
  ) {
    _ensureOpen();
    _requireLocalPermission('platform.extensions.read');
    final now = _clock();
    return {
      for (final field in definition.fields)
        if (field.hasDefault) field.name: field.resolveDefault(now: now),
    };
  }







  /// Used by the attachment cleanup journal after a record has been
  /// soft-deleted. Record IDs are globally unique in this database; the exact
  /// module and DocType must also match before any attachment scope is pruned.
) async {
    _ensureOpen();
    _requireLocalPermission('platform.records.read');
    final rows = await _database.query(
      _recordsTable,
      columns: const ['record_id'],
      where: '''record_id = ? AND module_id = ? AND doctype_name = ?
        AND host_revision IS NULL AND pending_command_id IS NULL
        AND authority_state = 'LOCAL_ONLY' AND is_deleted = 0''',
      whereArgs: [recordId, moduleId, docTypeName],
      limit: 1,
    );
    return rows.isNotEmpty;
  }





) async {
    _ensureOpen();
    _requireLocalPermission('platform.records.read');
    scope.validate();
    if (limit < 1 || limit > 1000) {
      throw ArgumentError.value(limit, 'limit', 'Must be between 1 and 1000');
    }
    final rows = await _database.query(
      _recordsTable,
      where: '''organization_id = ? AND company_id = ? AND branch_id = ?
        AND authority_state = 'LOCAL_ONLY' AND pending_command_id IS NULL
        AND is_deleted = 0''',
      whereArgs: [scope.organizationId, scope.companyId, scope.branchId],
      orderBy: 'updated_at_utc ASC, record_id ASC',
      limit: limit,
    );
    return List.unmodifiable(rows.map(_recordData.decodeRecordRow));
  }











  /// Returns stable, scope-local descendants in breadth-first order.


  /// Returns only parent choices whose resulting tree remains valid.



}
