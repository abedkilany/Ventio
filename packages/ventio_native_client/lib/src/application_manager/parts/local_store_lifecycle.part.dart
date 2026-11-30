part of '../local_extension_store.dart';

extension _LocalStoreLifecycleOperations on LocalExtensionStore {
  Future<void> installLocalPackage(
    Map<String, dynamic> source, {
    bool allowLegacyWithoutChecksum = false,
  }) async {
    final bundle = parseLocalPackage(
      source,
      allowLegacyWithoutChecksum: allowLegacyWithoutChecksum,
    );
    await _lifecycle.installBundle(bundle);
  }

  Future<void> installBundle(ExtensionBundle bundle, {
    bool requireNewApplication = false,
  }) => _lifecycle.installBundle(
    bundle,
    requireNewApplication: requireNewApplication,
  );

  Future<void> rollbackLocalExtensionUpdate(
    String moduleId, {required String recoveryId},
  ) => _lifecycle.rollbackLocalExtensionUpdate(
    moduleId, recoveryId: recoveryId,
  );

  Future<List<Map<String, dynamic>>> listDocTypes(String moduleId) async {
    _ensureOpen();
    _requireLocalPermission('platform.extensions.read');
    final rows = await _database.query(
      _docTypesTable,
      columns: const ['doctype_name', 'metadata_json', _customFieldsJsonColumn],
      where: 'module_id = ?',
      whereArgs: [moduleId],
      orderBy: 'doctype_name COLLATE NOCASE',
    );
    final customizationRows = await _database.query(
      _customizationsTable,
      where: 'module_id = ?',
      whereArgs: [moduleId],
      orderBy: 'customization_id ASC',
    );
    final effectiveByName = <String, Map<String, dynamic>>{};
    if (customizationRows.any((row) => row['enabled'] == 1)) {
      final effective = await _composeCustomizationRows(
        await readInstalledBundle(moduleId),
        customizationRows,
      );
      effectiveByName.addEntries(
        effective.docTypeJson.map(
          (item) => MapEntry(item['name'] as String, item),
        ),
      );
    }
    return List.unmodifiable(
      rows.map((row) {
        final name = row['doctype_name']! as String;
        final customFields = _customFieldsFromStorage(
          row[_customFieldsJsonColumn],
          moduleId: moduleId,
          docTypeName: name,
        );
        return _effectiveDocTypeMetadata(
          effectiveByName[name] ?? _decodeMap(row['metadata_json']),
          customFields,
        );
      }),
    );
  }

  Future<Map<String, dynamic>?> getDocType(
    String moduleId,
    String docTypeName,
  ) async {
    _ensureOpen();
    _requireLocalPermission('platform.extensions.read');
    final rows = await _database.query(
      _docTypesTable,
      columns: const ['metadata_json', _customFieldsJsonColumn],
      where: 'module_id = ? AND doctype_name = ?',
      whereArgs: [moduleId, docTypeName],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    final customizationRows = await _database.query(
      _customizationsTable,
      where: 'module_id = ?',
      whereArgs: [moduleId],
      orderBy: 'customization_id ASC',
    );
    final overlaid = customizationRows.any((row) => row['enabled'] == 1)
        ? (await _composeCustomizationRows(
                await readInstalledBundle(moduleId),
                customizationRows,
              )).docTypeJson
              .where((item) => item['name'] == docTypeName)
              .firstOrNull
        : null;
    final customFields = _customFieldsFromStorage(
      rows.single[_customFieldsJsonColumn],
      moduleId: moduleId,
      docTypeName: docTypeName,
    );
    return _effectiveDocTypeMetadata(
      overlaid ?? _decodeMap(rows.single['metadata_json']),
      customFields,
    );
  }

  Future<LocalSchemaChangePreview> previewDocTypeUpgrade(
    Map<String, dynamic> metadata,
  ) async {
    _ensureOpen();
    _requireLocalPermission('platform.extensions.manage');
    final input = jsonDecode(jsonEncode(metadata)) as Map<String, dynamic>;
    final next = DocTypeDefinition.fromJson(input);
    _validateDefinition(next);
    final oldRows = await _database.query(
      _docTypesTable,
      columns: const ['metadata_json', _customFieldsJsonColumn],
      where: 'module_id = ? AND doctype_name = ?',
      whereArgs: [next.moduleId, next.name],
      limit: 1,
    );
    if (oldRows.isEmpty) {
      return LocalSchemaChangePreview(
        currentVersion: null,
        nextVersion: next.schemaVersion,
        recordCount: 0,
        changedRecordCount: 0,
        addedFields: next.fields.map((field) => field.name).toList(),
        renamedFields: const [],
        removedFields: const [],
        typeChanges: const [],
        constraintChanges: const [],
        blockingReasons: const [],
      );
    }

    final previousBase = _decodeMap(oldRows.single['metadata_json']);
    final previousCustomFields = _customFieldsFromStorage(
      oldRows.single[_customFieldsJsonColumn],
      moduleId: next.moduleId,
      docTypeName: next.name,
    );
    final previous = DocTypeDefinition.fromJson(
      _effectiveDocTypeMetadata(previousBase, previousCustomFields),
    );
    final renamed = <String, String>{
      for (final migration in next.migrations)
        if (migration.fromVersion >= previous.schemaVersion &&
            migration.toVersion <= next.schemaVersion)
          for (final step in migration.steps)
            if (step.operation == 'renameField') step.from!: step.to!,
    };
    final previousByName = {
      for (final field in previous.fields) field.name: field,
    };
    final nextByName = {for (final field in next.fields) field.name: field};
    final added = next.fields
        .map((field) => field.name)
        .where(
          (name) =>
              !previousByName.containsKey(name) && !renamed.containsValue(name),
        )
        .toList(growable: false);
    final removed = previous.fields
        .map((field) => field.name)
        .where(
          (name) => !nextByName.containsKey(name) && !renamed.containsKey(name),
        )
        .toList(growable: false);
    final renameChanges = renamed.entries
        .map((entry) => '${entry.key} → ${entry.value}')
        .toList(growable: false);
    final typeChanges = <String>[];
    final constraintChanges = <String>[];
    for (final old in previous.fields) {
      final targetName = renamed[old.name] ?? old.name;
      final updated = nextByName[targetName];
      if (updated == null) continue;
      if (old.type != updated.type || old.referenceTo != updated.referenceTo) {
        final priorType = old.referenceTo == null
            ? old.type
            : '${old.type}(${old.referenceTo})';
        final nextType = updated.referenceTo == null
            ? updated.type
            : '${updated.type}(${updated.referenceTo})';
        typeChanges.add('$targetName: $priorType → $nextType');
      } else if (canonicalJson(_fieldSchemaShape(old)) !=
          canonicalJson(_fieldSchemaShape(updated))) {
        constraintChanges.add(
          '$targetName: field constraints or defaults changed',
        );
      }
    }

    final blockers = <String>[];
    final structuralChanges =
        added.isNotEmpty ||
        renamed.isNotEmpty ||
        removed.isNotEmpty ||
        typeChanges.isNotEmpty ||
        constraintChanges.isNotEmpty;
    if (structuralChanges && next.schemaVersion <= previous.schemaVersion) {
      blockers.add(
        'SCHEMA_VERSION_REQUIRED: a saved schema change must increase its version.',
      );
    }
    try {
      _validateNonDestructiveUpgrade(previous, next);
      _migrationPath(
        next,
        fromVersion: previous.schemaVersion,
        toVersion: next.schemaVersion,
      );
      await _validateMigrationHistory(
        _database,
        definition: next,
        installedVersion: previous.schemaVersion,
        targetVersion: next.schemaVersion,
      );
    } on ExtensionStoreException catch (error) {
      blockers.add('${error.code}: ${error.message}');
    }
    final recordRows = await _database.query(
      _recordsTable,
      columns: const ['data_json', 'schema_version'],
      where: 'module_id = ? AND doctype_name = ?',
      whereArgs: [next.moduleId, next.name],
    );
    var changedRecords = 0;
    var invalidRecords = 0;
    for (final record in recordRows) {
      try {
        final values = applyDocTypeMigrations(
          _decodeMap(record['data_json']),
          next.migrations,
          fromVersion: record['schema_version']! as int,
          toVersion: next.schemaVersion,
        );
        _validatePayload(next, values);
        if (canonicalJson(values) != record['data_json']) changedRecords++;
      } on Object catch (error) {
        invalidRecords++;
        if (blockers.length < 3) blockers.add(error.toString());
      }
    }
    if (invalidRecords > 0) {
      blockers.insert(
        0,
        '$invalidRecords existing record(s) would fail validation.',
      );
    }
    return LocalSchemaChangePreview(
      currentVersion: previous.schemaVersion,
      nextVersion: next.schemaVersion,
      recordCount: recordRows.length,
      changedRecordCount: changedRecords,
      addedFields: added,
      renamedFields: renameChanges,
      removedFields: removed,
      typeChanges: typeChanges,
      constraintChanges: constraintChanges,
      blockingReasons: List.unmodifiable(blockers),
    );
  }

  Map<String, Object?> _fieldSchemaShape(FieldDefinition field) => {
    'type': field.type,
    'required': field.required,
    'minLength': field.minLength,
    'maxLength': field.maxLength,
    'minValue': field.minValue,
    'maxValue': field.maxValue,
    'precision': field.precision,
    'pattern': field.pattern,
    'default': field.defaultValue,
    'defaultContext': field.defaultContext,
    'readOnly': field.readOnly,
    'referenceTo': field.referenceTo,
    'childName': field.childDocType?.name,
    'calculation': field.calculation?.type,
  };




}
