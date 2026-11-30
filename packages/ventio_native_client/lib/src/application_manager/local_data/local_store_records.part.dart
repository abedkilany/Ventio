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

  Future<LocalExtensionRecord> createRecord({
    required String moduleId,
    required String docTypeName,
    required RecordScope scope,
    required Map<String, dynamic> values,
    required String recordId,
    Iterable<String>? readableFields,
    Iterable<String>? writableFields,
    Iterable<String>? creatableFields,
  }) async {
    _ensureOpen();
    _requireLocalPermission('platform.records.create');
    scope.validate();
    return _runLocalWriteTransaction((transaction) async {
      final metadata = await _loadActiveDocType(
        transaction,
        moduleId,
        docTypeName,
      );
      final definition = DocTypeDefinition.fromJson(metadata);
      _requireOperation(definition, 'create');
      final creationTime = _clock();
      var storedValues = definition.applyDefaults(values, now: creationTime);
      if (enforceLocalIdentity) {
        storedValues = _assignChildRowIdentities(definition, storedValues);
      }
      if (definition.fields.any(
        (field) =>
            field.readOnly &&
            field.calculation == null &&
            values.containsKey(field.name) &&
            values[field.name] != field.resolveDefault(now: creationTime),
      )) {
        throw const ExtensionStoreException(
          'READ_ONLY_FIELD',
          'A read-only field cannot be set by a record creator.',
        );
      }
      final namingSeries = definition.namingSeries;
      if (namingSeries != null) {
        storedValues[namingSeries.field] = enforceLocalIdentity
            ? await _allocateNumber(
                transaction,
                series: namingSeries,
                moduleId: moduleId,
                docTypeName: docTypeName,
                scope: scope,
                at: creationTime,
              )
            : namingSeries.provisionalName(recordId);
      }
      _validatePayload(definition, storedValues);
      await _validateReferences(transaction, definition, storedValues, scope);
      await _validateHierarchyCandidate(
        transaction,
        definition,
        recordId: recordId,
        scope: scope,
        values: storedValues,
      );
      await _validateUniqueConstraints(
        transaction,
        definition,
        storedValues,
        scope,
      );
      final knownFields = definition.fields.map((field) => field.name).toSet();
      final readMask = readableFields == null
          ? null
          : Set<String>.of(readableFields);
      final writeMask = writableFields == null
          ? null
          : Set<String>.of(writableFields);
      final createMask = creatableFields == null
          ? null
          : Set<String>.of(creatableFields);
      if ((readMask != null && !knownFields.containsAll(readMask)) ||
          (writeMask != null && !knownFields.containsAll(writeMask)) ||
          (createMask != null && !knownFields.containsAll(createMask))) {
        throw const FormatException('Host field permission mask is invalid.');
      }
      if (readMask != null) {
        storedValues.removeWhere(
          (field, _) =>
              !readMask.contains(field) &&
              !(enforceLocalIdentity && field == namingSeries?.field),
        );
      }
      final now = _now();
      await transaction.insert(_recordsTable, {
        'record_id': recordId,
        'module_id': moduleId,
        'doctype_name': docTypeName,
        'organization_id': scope.organizationId,
        'company_id': scope.companyId,
        'branch_id': scope.branchId,
        'data_json': canonicalJson(storedValues),
        'schema_version': definition.schemaVersion,
        'revision': 1,
        'document_status': 0,
        'is_deleted': 0,
        'sync_state': 'LOCAL_ONLY',
        'readable_fields_json': readMask == null
            ? null
            : canonicalJson(readMask.toList()..sort()),
        'writable_fields_json': writeMask == null
            ? null
            : canonicalJson(writeMask.toList()..sort()),
        'creatable_fields_json': createMask == null
            ? null
            : canonicalJson(createMask.toList()..sort()),
        'created_at_utc': now,
        'updated_at_utc': now,
      }, conflictAlgorithm: ConflictAlgorithm.abort);
      return LocalExtensionRecord(
        recordId: recordId,
        moduleId: moduleId,
        docTypeName: docTypeName,
        scope: scope,
        schemaVersion: definition.schemaVersion,
        revision: 1,
        values: Map.unmodifiable(
          jsonDecode(canonicalJson(storedValues)) as Map<String, dynamic>,
        ),
        updatedAtUtc: DateTime.parse(now),
        readableFields: readMask,
        writableFields: writeMask,
        creatableFields: createMask,
      );
    });
  }

  Future<LocalExtensionRecord> updateRecord({
    required String moduleId,
    required String docTypeName,
    required String recordId,
    required RecordScope scope,
    required int expectedRevision,
    required Map<String, dynamic> values,
    Iterable<String>? readableFields,
    Iterable<String>? writableFields,
    Iterable<String>? creatableFields,
  }) async {
    _ensureOpen();
    _requireLocalPermission('platform.records.update');
    scope.validate();
    if (expectedRevision < 1) throw ArgumentError.value(expectedRevision);
    return _runLocalWriteTransaction((transaction) async {
      final definition = DocTypeDefinition.fromJson(
        await _loadActiveDocType(transaction, moduleId, docTypeName),
      );
      _requireOperation(definition, 'update');
      final rows = await transaction.query(
        _recordsTable,
        where: '''record_id = ? AND module_id = ? AND doctype_name = ?
          AND organization_id = ? AND company_id = ?
          AND branch_id = ? AND is_deleted = 0''',
        whereArgs: [
          recordId,
          moduleId,
          docTypeName,
          scope.organizationId,
          scope.companyId,
          scope.branchId,
        ],
        limit: 1,
      );
      if (rows.isEmpty) {
        throw StateError('Record is not available in this scope.');
      }
      final current = LocalExtensionRecord.fromRow(rows.single);
      if (current.pendingCommandId != null) {
        throw const ExtensionStoreException(
          'RECORD_COMMAND_PENDING',
          'Wait for the current Host command to resolve before editing this record again.',
        );
      }
      if (current.documentStatus != 0) {
        throw const ExtensionStoreException(
          'DOCUMENT_NOT_DRAFT',
          'Only draft documents can be edited.',
        );
      }
      if (current.authorityState == 'CONFLICT' &&
          (current.conflictValues == null ||
              current.conflictRevision == null ||
              current.conflictRevision != current.hostRevision)) {
        throw const ExtensionStoreException(
          'CONFLICT_SNAPSHOT_REQUIRED',
          'Fetch the latest Host version before editing a conflicted record.',
        );
      }
      if (current.revision != expectedRevision) {
        throw ExtensionStoreException(
          'REVISION_CONFLICT',
          'The record is at revision ${current.revision}; reload before saving.',
        );
      }
      if (enforceLocalIdentity) {
        values = _assignChildRowIdentities(
          definition,
          values,
          existingValues: current.values,
        );
      }
      if (definition.fields.any(
        (field) =>
            field.readOnly &&
            field.calculation == null &&
            values.containsKey(field.name) &&
            values[field.name] != current.values[field.name],
      )) {
        throw const ExtensionStoreException(
          'READ_ONLY_FIELD',
          'A read-only field cannot be changed after record creation.',
        );
      }
      final effectiveReadMask = readableFields == null
          ? current.readableFields
          : Set<String>.of(readableFields);
      final effectiveWriteMask = writableFields == null
          ? current.writableFields
          : Set<String>.of(writableFields);
      final effectiveCreateMask = creatableFields == null
          ? current.creatableFields
          : Set<String>.of(creatableFields);
      if (effectiveWriteMask != null) {
        if (values.keys.any((field) => !effectiveWriteMask.contains(field))) {
          throw const ExtensionStoreException(
            'PERMISSION_DENIED',
            'This record contains fields that the current Host policy does not allow you to change.',
          );
        }
      }
      _validatePayload(definition, values, partial: true);
      final mergedValues = Map<String, dynamic>.of(current.values)
        ..addAll(values);
      final completeCandidate = definition.calculateValues(
        mergedValues,
        applyDefaults: false,
      );
      // Cross-field rules must see the full persisted record before a read
      // mask removes values the caller is not allowed to inspect.
      _validatePayload(definition, completeCandidate, partial: true);
      await _validateHierarchyCandidate(
        transaction,
        definition,
        recordId: recordId,
        scope: scope,
        values: completeCandidate,
      );
      if (effectiveReadMask case final readMask?) {
        mergedValues.removeWhere((field, _) => !readMask.contains(field));
      }
      final calculatedValues = definition.calculateValues(
        mergedValues,
        applyDefaults: false,
      );
      _validatePayload(definition, calculatedValues, partial: true);
      await _validateReferences(transaction, definition, values, scope);
      await _validateUniqueConstraints(
        transaction,
        definition,
        calculatedValues,
        scope,
        excludingRecordId: recordId,
      );
      final nextRevision = current.revision + 1;
      final now = _now();
      final changed = await transaction.update(
        _recordsTable,
        {
          'data_json': canonicalJson(calculatedValues),
          'schema_version': definition.schemaVersion,
          'revision': nextRevision,
          'pending_command_id': null,
          'authority_state': 'LOCAL_ONLY',
          'conflict_revision': null,
          'conflict_data_json': null,
          if (effectiveReadMask != null)
            'readable_fields_json': canonicalJson(
              effectiveReadMask.toList()..sort(),
            ),
          if (effectiveWriteMask != null)
            'writable_fields_json': canonicalJson(
              effectiveWriteMask.toList()..sort(),
            ),
          if (effectiveCreateMask != null)
            'creatable_fields_json': canonicalJson(
              effectiveCreateMask.toList()..sort(),
            ),
          'updated_at_utc': now,
        },
        where: '''record_id = ? AND organization_id = ? AND company_id = ?
          AND branch_id = ? AND revision = ?''',
        whereArgs: [
          recordId,
          scope.organizationId,
          scope.companyId,
          scope.branchId,
          expectedRevision,
        ],
      );
      if (changed != 1) {
        throw const ExtensionStoreException(
          'REVISION_CONFLICT',
          'The record changed while it was being saved.',
        );
      }
      return LocalExtensionRecord(
        recordId: recordId,
        moduleId: current.moduleId,
        docTypeName: current.docTypeName,
        scope: scope,
        schemaVersion: definition.schemaVersion,
        revision: nextRevision,
        values: Map.unmodifiable(
          jsonDecode(canonicalJson(calculatedValues)) as Map<String, dynamic>,
        ),
        updatedAtUtc: DateTime.parse(now),
        hostRevision: current.hostRevision,
        authorityState: 'LOCAL_ONLY',
        readableFields: effectiveReadMask,
        writableFields: effectiveWriteMask,
        creatableFields: effectiveCreateMask,
      );
    });
  }



  Future<LocalExtensionRecord?> getRecord({
    required String moduleId,
    required String docTypeName,
    required String recordId,
    required RecordScope scope,
  }) async {
    _ensureOpen();
    _requireLocalPermission('platform.records.read');
    scope.validate();
    final definition = DocTypeDefinition.fromJson(
      await _loadActiveDocType(_database, moduleId, docTypeName),
    );
    _requireOperation(definition, 'read');
    final rows = await _database.query(
      _recordsTable,
      where: '''record_id = ? AND module_id = ? AND doctype_name = ?
        AND organization_id = ? AND company_id = ?
        AND branch_id = ? AND is_deleted = 0
        ${enforceLocalIdentity ? "AND authority_state = 'LOCAL_ONLY' AND pending_command_id IS NULL" : ''}''',
      whereArgs: [
        recordId,
        moduleId,
        docTypeName,
        scope.organizationId,
        scope.companyId,
        scope.branchId,
      ],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return LocalExtensionRecord.fromRow(rows.single);
  }

  /// Used by the attachment cleanup journal after a record has been
  /// soft-deleted. Record IDs are globally unique in this database; the exact
  /// module and DocType must also match before any attachment scope is pruned.
  Future<bool> hasActiveLocalRecordForAttachments({
    required String moduleId,
    required String docTypeName,
    required String recordId,
  }) async {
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



  Future<List<LocalExtensionRecord>> listRecords({
    required String moduleId,
    required String docTypeName,
    required RecordScope scope,
    String search = '',
    String? filterField,
    String filterContains = '',
    String? sortField,
    bool ascending = true,
    int limit = 200,
    Set<String>? readableFields,
  }) async {
    _ensureOpen();
    _requireLocalPermission('platform.records.read');
    scope.validate();
    if (limit < 1 || limit > 1000) {
      throw ArgumentError.value(limit, 'limit', 'Must be between 1 and 1000');
    }
    if (search.length > 256 || filterContains.length > 256) {
      throw ArgumentError('Record search input exceeds the supported bound.');
    }
    final definition = DocTypeDefinition.fromJson(
      await _loadActiveDocType(_database, moduleId, docTypeName),
    );
    _requireOperation(definition, 'read');
    final fieldNames = definition.fields.map((field) => field.name).toSet();
    final accessibleFields =
        readableFields ??
        definition.fields
            .where((field) => field.readPermission == null)
            .map((field) => field.name)
            .toSet();
    if ((filterField != null && !fieldNames.contains(filterField)) ||
        (sortField != null && !fieldNames.contains(sortField))) {
      throw ArgumentError(
        'Filter and sort fields must belong to this DocType.',
      );
    }
    if ((filterField != null && !accessibleFields.contains(filterField)) ||
        (sortField != null && !accessibleFields.contains(sortField))) {
      throw const ExtensionStoreException(
        'PERMISSION_DENIED',
        'The current Host field policy does not allow filtering or sorting by this field.',
      );
    }

    final conditions = <String>[
      'module_id = ? AND doctype_name = ? AND organization_id = ? '
          'AND company_id = ? AND branch_id = ? AND is_deleted = 0',
    ];
    if (enforceLocalIdentity) {
      conditions.add(
        "authority_state = 'LOCAL_ONLY' AND pending_command_id IS NULL",
      );
    }
    final parameters = <Object?>[
      moduleId,
      docTypeName,
      scope.organizationId,
      scope.companyId,
      scope.branchId,
    ];
    String jsonPath(String fieldName) => r'$."' + fieldName + r'"';
    String likePattern(String value) =>
        '%${value.replaceAll('\\', '\\\\').replaceAll('%', '\\%').replaceAll('_', '\\_')}%';

    final query = search.trim().toLowerCase();
    if (query.isNotEmpty) {
      final searchableFields = definition.fields
          .where((field) => accessibleFields.contains(field.name))
          .toList(growable: false);
      if (searchableFields.isEmpty) {
        conditions.add('0');
      } else {
        conditions.add(
          '(${searchableFields.map((_) => "lower(CAST(json_extract(data_json, ?) AS TEXT)) LIKE ? ESCAPE '\\'").join(' OR ')})',
        );
        for (final field in searchableFields) {
          parameters
            ..add(jsonPath(field.name))
            ..add(likePattern(query));
        }
      }
    }
    final filterValue = filterContains.trim().toLowerCase();
    if (filterField != null && filterValue.isNotEmpty) {
      conditions.add(
        "lower(CAST(json_extract(data_json, ?) AS TEXT)) LIKE ? ESCAPE '\\'",
      );
      parameters
        ..add(jsonPath(filterField))
        ..add(likePattern(filterValue));
    }

    final orderExpression = sortField == null
        ? 'updated_at_utc'
        : 'json_extract(data_json, ?)';
    if (sortField != null) parameters.add(jsonPath(sortField));
    parameters.add(limit);
    final rows = await _database.rawQuery('''SELECT * FROM $_recordsTable
        WHERE ${conditions.join(' AND ')}
        ORDER BY $orderExpression ${ascending ? 'ASC' : 'DESC'}, record_id ASC
        LIMIT ?''', parameters);
    final records = rows
        .map((row) {
          final record = LocalExtensionRecord.fromRow(row);
          final recordReadableFields = readableFields ?? accessibleFields;
          final visibleValues = Map<String, dynamic>.of(record.values)
            ..removeWhere((field, _) => !recordReadableFields.contains(field));
          return LocalExtensionRecord(
            recordId: record.recordId,
            moduleId: record.moduleId,
            docTypeName: record.docTypeName,
            scope: record.scope,
            schemaVersion: record.schemaVersion,
            revision: record.revision,
            values: Map.unmodifiable(visibleValues),
            updatedAtUtc: record.updatedAtUtc,
            hostRevision: record.hostRevision,
            pendingCommandId: record.pendingCommandId,
            authorityState: record.authorityState,
            conflictRevision: record.conflictRevision,
            conflictValues: record.conflictValues == null
                ? null
                : Map.unmodifiable(
                    Map<String, dynamic>.of(record.conflictValues!)
                      ..removeWhere(
                        (field, _) => !recordReadableFields.contains(field),
                      ),
                  ),
            readableFields: recordReadableFields,
            writableFields: record.writableFields,
          );
        })
        .toList(growable: false);
    return List.unmodifiable(records);
  }

  Future<List<LocalExtensionRecord>> listUnqueuedRecords({
    required RecordScope scope,
    int limit = 1000,
  }) async {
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
    return List.unmodifiable(rows.map(LocalExtensionRecord.fromRow));
  }

  Future<int> countRecords(String moduleId) async {
    _ensureOpen();
    _requireLocalPermission('platform.records.read');
    return _countRecords(_database, moduleId);
  }



  Future<Map<String, dynamic>> _loadActiveDocType(
    DatabaseExecutor transaction,
    String moduleId,
    String docTypeName,
  ) async {
    final modules = await transaction.query(
      _extensionsTable,
      columns: const ['state'],
      where: 'module_id = ?',
      whereArgs: [moduleId],
      limit: 1,
    );
    if (modules.isEmpty) throw StateError('Unknown extension: $moduleId');
    if (modules.single['state'] != ExtensionState.active.databaseValue) {
      throw StateError('Only active local extensions can change records.');
    }
    final rows = await transaction.query(
      _docTypesTable,
      columns: const ['metadata_json', _customFieldsJsonColumn],
      where: 'module_id = ? AND doctype_name = ?',
      whereArgs: [moduleId, docTypeName],
      limit: 1,
    );
    if (rows.isEmpty) throw StateError('Unknown DocType: $docTypeName');
    final customFields = _customFieldsFromStorage(
      rows.single[_customFieldsJsonColumn],
      moduleId: moduleId,
      docTypeName: docTypeName,
    );
    final customizationRows = await transaction.query(
      _customizationsTable,
      where: 'module_id = ?',
      whereArgs: [moduleId],
      orderBy: 'customization_id ASC',
    );
    final activeCustomizations = customizationRows.any(
      (row) => row['enabled'] == 1,
    );
    final overlaidMetadata = activeCustomizations
        ? (await _composeCustomizationRows(
                await _storedBaseBundle(transaction, moduleId),
                customizationRows,
              )).docTypeJson
              .where((item) => item['name'] == docTypeName)
              .firstOrNull
        : null;
    return _effectiveDocTypeMetadata(
      overlaidMetadata ?? _decodeMap(rows.single['metadata_json']),
      customFields,
    );
  }

  void _requireOperation(DocTypeDefinition definition, String operation) {
    if (!definition.operations.contains(operation)) {
      throw ExtensionStoreException(
        'OPERATION_NOT_DECLARED',
        'The ${definition.name} DocType does not declare the $operation operation.',
      );
    }
  }

  Future<void> _validateReferences(
    Transaction transaction,
    DocTypeDefinition definition,
    Map<String, dynamic> values,
    RecordScope scope,
  ) async {
    for (final reference in definition.referencesIn(values)) {
      final targets = await transaction.query(
        _recordsTable,
        columns: const ['record_id'],
        where: '''record_id = ? AND module_id = ? AND doctype_name = ?
          AND organization_id = ? AND company_id = ? AND branch_id = ?
          AND is_deleted = 0''',
        whereArgs: [
          reference.recordId,
          definition.moduleId,
          reference.targetDocType,
          scope.organizationId,
          scope.companyId,
          scope.branchId,
        ],
        limit: 1,
      );
      if (targets.isEmpty) {
        throw ExtensionStoreException(
          'INVALID_REFERENCE',
          '${reference.fieldPath} must reference a record of ${reference.targetDocType} in the same organization, company and branch.',
        );
      }
    }
  }

  Future<Map<String, String?>> _loadHierarchyParents(
    DatabaseExecutor executor,
    DocTypeDefinition definition,
    RecordScope scope,
  ) async {
    final conditions = <String>[
      '''module_id = ? AND doctype_name = ? AND organization_id = ?
        AND company_id = ? AND branch_id = ? AND is_deleted = 0''',
    ];
    if (enforceLocalIdentity) {
      conditions.add(
        "authority_state = 'LOCAL_ONLY' AND pending_command_id IS NULL",
      );
    }
    final rows = await executor.query(
      _recordsTable,
      columns: const ['record_id', 'data_json'],
      where: conditions.join(' AND '),
      whereArgs: [
        definition.moduleId,
        definition.name,
        scope.organizationId,
        scope.companyId,
        scope.branchId,
      ],
      limit: _maxHierarchyNodes + 1,
    );
    if (rows.length > _maxHierarchyNodes) {
      throw const ExtensionStoreException(
        'HIERARCHY_NODE_LIMIT',
        'This hierarchy exceeds the supported traversal limit.',
      );
    }
    final hierarchy = definition.hierarchy!;
    final parents = <String, String?>{};
    for (final row in rows) {
      final recordId = row['record_id']! as String;
      final values = _decodeMap(row['data_json']);
      final parent = values[hierarchy.parentField];
      if (parent != null && parent is! String) {
        throw const ExtensionStoreException(
          'INVALID_HIERARCHY',
          'A stored hierarchy parent value is invalid.',
        );
      }
      parents[recordId] = parent as String?;
    }
    return parents;
  }

  void _validateHierarchyGraph(
    Map<String, String?> parents,
    HierarchyDefinition hierarchy,
  ) {
    for (final recordId in parents.keys) {
      final visited = <String>{};
      var current = recordId;
      var depth = 0;
      while (true) {
        if (!visited.add(current)) {
          throw const ExtensionStoreException(
            'HIERARCHY_CYCLE',
            'The proposed hierarchy contains a cycle.',
          );
        }
        depth++;
        if (depth > hierarchy.maxDepth) {
          throw const ExtensionStoreException(
            'HIERARCHY_DEPTH_EXCEEDED',
            'The proposed hierarchy exceeds its declared maximum depth.',
          );
        }
        final parent = parents[current];
        if (parent == null) break;
        if (!parents.containsKey(parent)) {
          throw const ExtensionStoreException(
            'INVALID_HIERARCHY_PARENT',
            'A hierarchy parent is missing or outside this scope.',
          );
        }
        current = parent;
      }
    }
  }

  Future<void> _validateHierarchyCandidate(
    DatabaseExecutor executor,
    DocTypeDefinition definition, {
    required String recordId,
    required RecordScope scope,
    required Map<String, dynamic> values,
  }) async {
    final hierarchy = definition.hierarchy;
    if (hierarchy == null) return;
    final parents = await _loadHierarchyParents(executor, definition, scope);
    if (!parents.containsKey(recordId)) parents[recordId] = null;
    final parent = values[hierarchy.parentField];
    if (parent != null && parent is! String) {
      throw const ExtensionStoreException(
        'INVALID_HIERARCHY_PARENT',
        'Choose a valid parent record or leave the record at the root.',
      );
    }
    parents[recordId] = parent as String?;
    _validateHierarchyGraph(parents, hierarchy);
  }

  Future<void> _validateStoredHierarchyGraph(
    DatabaseExecutor executor,
    DocTypeDefinition definition,
  ) async {
    final hierarchy = definition.hierarchy;
    if (hierarchy == null) return;
    final scopes = await executor.rawQuery(
      '''SELECT DISTINCT organization_id, company_id, branch_id
        FROM $_recordsTable WHERE module_id = ? AND doctype_name = ?
        AND is_deleted = 0 LIMIT ?''',
      [definition.moduleId, definition.name, _maxHierarchyNodes + 1],
    );
    if (scopes.length > _maxHierarchyNodes) {
      throw const ExtensionStoreException(
        'HIERARCHY_SCOPE_LIMIT',
        'This DocType has too many scopes for hierarchy validation.',
      );
    }
    for (final row in scopes) {
      final scope = RecordScope(
        organizationId: row['organization_id']! as String,
        companyId: row['company_id']! as String,
        branchId: row['branch_id']! as String,
      );
      final parents = await _loadHierarchyParents(executor, definition, scope);
      _validateHierarchyGraph(parents, hierarchy);
    }
  }

  /// Returns stable, scope-local descendants in breadth-first order.
  Future<List<LocalExtensionRecord>> getHierarchyDescendants({
    required String moduleId,
    required String docTypeName,
    required String recordId,
    required RecordScope scope,
    Set<String>? readableFields,
  }) async {
    _ensureOpen();
    _requireLocalPermission('platform.records.read');
    scope.validate();
    final definition = DocTypeDefinition.fromJson(
      await _loadActiveDocType(_database, moduleId, docTypeName),
    );
    _requireOperation(definition, 'read');
    final hierarchy = definition.hierarchy;
    if (hierarchy == null) {
      throw const ExtensionStoreException(
        'HIERARCHY_NOT_CONFIGURED',
        'This DocType has no declared hierarchy.',
      );
    }
    final parents = await _loadHierarchyParents(_database, definition, scope);
    _validateHierarchyGraph(parents, hierarchy);
    if (!parents.containsKey(recordId)) {
      throw const ExtensionStoreException(
        'RECORD_NOT_FOUND',
        'The hierarchy root is not available in this scope.',
      );
    }
    final children = <String, List<String>>{};
    for (final entry in parents.entries) {
      final parent = entry.value;
      if (parent != null) (children[parent] ??= []).add(entry.key);
    }
    for (final items in children.values) {
      items.sort();
    }
    final descendants = <String>[];
    final queue = <String>[recordId];
    for (var index = 0; index < queue.length; index++) {
      final current = queue[index];
      for (final child in children[current] ?? const <String>[]) {
        descendants.add(child);
        queue.add(child);
      }
      if (queue.length > _maxHierarchyNodes) {
        throw const ExtensionStoreException(
          'HIERARCHY_NODE_LIMIT',
          'This hierarchy exceeds the supported traversal limit.',
        );
      }
    }
    if (descendants.isEmpty) return const [];
    final recordConditions = <String>[
      'module_id = ? AND doctype_name = ? AND organization_id = ? '
          'AND company_id = ? AND branch_id = ? AND is_deleted = 0',
    ];
    if (enforceLocalIdentity) {
      recordConditions.add(
        "authority_state = 'LOCAL_ONLY' AND pending_command_id IS NULL",
      );
    }
    final rows = await _database.query(
      _recordsTable,
      where: recordConditions.join(' AND '),
      whereArgs: [
        moduleId,
        docTypeName,
        scope.organizationId,
        scope.companyId,
        scope.branchId,
      ],
      limit: _maxHierarchyNodes + 1,
    );
    if (rows.length > _maxHierarchyNodes) {
      throw const ExtensionStoreException(
        'HIERARCHY_NODE_LIMIT',
        'This hierarchy exceeds the supported traversal limit.',
      );
    }
    final scopedRows = {
      for (final row in rows) row['record_id'] as String: row,
    };
    final byId = {
      for (final id in descendants)
        if (scopedRows[id] != null) id: scopedRows[id]!,
    };
    final visibleFields =
        readableFields ??
        definition.fields
            .where((field) => field.readPermission == null)
            .map((field) => field.name)
            .toSet();
    return List.unmodifiable([
      for (final id in descendants)
        if (byId[id] case final row?)
          _projectHierarchyRecord(
            LocalExtensionRecord.fromRow(row),
            visibleFields,
          ),
    ]);
  }

  /// Returns only parent choices whose resulting tree remains valid.
  Future<List<LocalExtensionRecord>> listHierarchyParentCandidates({
    required String moduleId,
    required String docTypeName,
    required RecordScope scope,
    String? currentRecordId,
  }) async {
    _ensureOpen();
    _requireLocalPermission('platform.records.read');
    scope.validate();
    final definition = DocTypeDefinition.fromJson(
      await _loadActiveDocType(_database, moduleId, docTypeName),
    );
    _requireOperation(definition, 'read');
    final hierarchy = definition.hierarchy;
    if (hierarchy == null) {
      throw const ExtensionStoreException(
        'HIERARCHY_NOT_CONFIGURED',
        'This DocType has no declared hierarchy.',
      );
    }
    final parents = await _loadHierarchyParents(_database, definition, scope);
    _validateHierarchyGraph(parents, hierarchy);
    var candidateId = currentRecordId ?? _newLocalIdentityId();
    while (currentRecordId == null && parents.containsKey(candidateId)) {
      candidateId = _newLocalIdentityId();
    }
    final records = await listRecords(
      moduleId: moduleId,
      docTypeName: docTypeName,
      scope: scope,
      limit: 1000,
    );
    final result = <LocalExtensionRecord>[];
    for (final record in records) {
      if (record.recordId == currentRecordId) continue;
      final proposed = Map<String, String?>.of(parents)
        ..[candidateId] = record.recordId;
      try {
        _validateHierarchyGraph(proposed, hierarchy);
        result.add(record);
      } on ExtensionStoreException catch (error) {
        if (!{
          'HIERARCHY_CYCLE',
          'HIERARCHY_DEPTH_EXCEEDED',
          'INVALID_HIERARCHY_PARENT',
        }.contains(error.code)) {
          rethrow;
        }
      }
    }
    return List.unmodifiable(result);
  }

  LocalExtensionRecord _projectHierarchyRecord(
    LocalExtensionRecord record,
    Set<String> readableFields,
  ) {
    final values = Map<String, dynamic>.of(record.values)
      ..removeWhere((field, _) => !readableFields.contains(field));
    return LocalExtensionRecord(
      recordId: record.recordId,
      moduleId: record.moduleId,
      docTypeName: record.docTypeName,
      scope: record.scope,
      schemaVersion: record.schemaVersion,
      revision: record.revision,
      values: Map.unmodifiable(values),
      updatedAtUtc: record.updatedAtUtc,
      hostRevision: record.hostRevision,
      pendingCommandId: record.pendingCommandId,
      authorityState: record.authorityState,
      conflictRevision: record.conflictRevision,
      conflictValues: record.conflictValues == null
          ? null
          : Map.unmodifiable(
              Map<String, dynamic>.of(record.conflictValues!)
                ..removeWhere((field, _) => !readableFields.contains(field)),
            ),
      readableFields: readableFields,
      writableFields: record.writableFields,
    );
  }
}
