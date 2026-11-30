part of '../local_extension_store.dart';

const _relationshipLinksTable = 'local_relationship_links';
const _relationshipIdPattern = r'^[A-Za-z][A-Za-z0-9_]{0,63}$';

class LocalRelationshipDefinition {
  const LocalRelationshipDefinition({
    required this.id,
    required this.name,
    required this.targetDocType,
    required this.cardinality,
    required this.onDelete,
  });

  final String id;
  final String name;
  final String targetDocType;
  final String cardinality;
  final String onDelete;

  factory LocalRelationshipDefinition.fromJson(Map<String, dynamic> json) {
    const keys = {'id', 'name', 'targetDocType', 'cardinality', 'onDelete'};
    if (json.keys.toSet().difference(keys).isNotEmpty ||
        !json.keys.toSet().containsAll(keys)) {
      throw const FormatException('Relationship declaration is malformed.');
    }
    final id = json['id'];
    final name = json['name'];
    final targetDocType = json['targetDocType'];
    final cardinality = json['cardinality'];
    final onDelete = json['onDelete'];
    if (id is! String ||
        !RegExp(_relationshipIdPattern).hasMatch(id) ||
        name is! String ||
        name.trim().isEmpty ||
        name.length > 100 ||
        targetDocType is! String ||
        !RegExp(r'^[A-Za-z][A-Za-z0-9_]{0,79}$').hasMatch(targetDocType) ||
        !const {'oneToOne', 'oneToMany', 'manyToMany'}.contains(cardinality) ||
        !const {'restrict', 'cascade'}.contains(onDelete)) {
      throw const FormatException('Relationship declaration is invalid.');
    }
    return LocalRelationshipDefinition(
      id: id,
      name: name.trim(),
      targetDocType: targetDocType,
      cardinality: cardinality as String,
      onDelete: onDelete as String,
    );
  }
}

Future<void> _createRelationshipLinksTable(DatabaseExecutor database) async {
  await database.execute('''
    CREATE TABLE IF NOT EXISTS $_relationshipLinksTable (
      module_id TEXT NOT NULL,
      relationship_id TEXT NOT NULL,
      source_doctype TEXT NOT NULL,
      source_record_id TEXT NOT NULL,
      target_record_id TEXT NOT NULL,
      organization_id TEXT NOT NULL,
      company_id TEXT NOT NULL,
      branch_id TEXT NOT NULL,
      created_at_utc TEXT NOT NULL,
      PRIMARY KEY (module_id, source_doctype, relationship_id, source_record_id, target_record_id),
      FOREIGN KEY (source_record_id) REFERENCES local_extension_records(record_id)
        ON DELETE RESTRICT,
      FOREIGN KEY (target_record_id) REFERENCES local_extension_records(record_id)
        ON DELETE RESTRICT
    )
  ''');
  await database.execute('''
    CREATE INDEX IF NOT EXISTS local_relationship_links_target
    ON $_relationshipLinksTable(module_id, source_doctype, relationship_id, target_record_id)
  ''');
}

Future<void> _migrateRelationshipLinkIdentity(Database database) async {
  final tables = await database.rawQuery(
    "SELECT name FROM sqlite_master WHERE type='table' AND name=?",
    [_relationshipLinksTable],
  );
  if (tables.isEmpty) {
    // S014's independent v17 database has numbering counters but predates
    // relationship storage. Create the final relationship shape directly.
    await _createRelationshipLinksTable(database);
    return;
  }

  final columns = await database.rawQuery(
    'PRAGMA table_info($_relationshipLinksTable)',
  );
  if (columns.any((column) => column['name'] == 'source_doctype')) return;

  final invalidLinks = await database.rawQuery('''
    SELECT COUNT(*) AS link_count
    FROM $_relationshipLinksTable AS links
    LEFT JOIN $_recordsTable AS source ON source.record_id = links.source_record_id
    LEFT JOIN $_recordsTable AS target ON target.record_id = links.target_record_id
    WHERE source.record_id IS NULL OR target.record_id IS NULL
  ''');
  if ((invalidLinks.single['link_count']! as int) != 0) {
    throw StateError(
      'Relationship identity migration found links without matching record identities.',
    );
  }

  await database.execute(
    'DROP INDEX IF EXISTS local_relationship_links_target',
  );
  await database.execute(
    'ALTER TABLE $_relationshipLinksTable RENAME TO local_relationship_links_v17',
  );
  await _createRelationshipLinksTable(database);
  await database.execute('''
    INSERT INTO $_relationshipLinksTable (
      module_id, relationship_id, source_doctype, source_record_id,
      target_record_id, organization_id, company_id, branch_id, created_at_utc
    )
    SELECT links.module_id, links.relationship_id, source.doctype_name,
      links.source_record_id, links.target_record_id, links.organization_id,
      links.company_id, links.branch_id, links.created_at_utc
    FROM local_relationship_links_v17 AS links
    JOIN $_recordsTable AS source ON source.record_id = links.source_record_id
  ''');
  await database.execute('DROP TABLE local_relationship_links_v17');
}

extension LocalExtensionRelationships on LocalExtensionStore {
  Future<void> _validateRelationshipChanges(
    DatabaseExecutor executor, {
    required String moduleId,
    required String sourceDocType,
    required Map<String, dynamic> previousMetadata,
    required Map<String, dynamic> nextMetadata,
  }) async {
    final previous = _relationshipsFromMetadata(previousMetadata);
    final nextById = {
      for (final relationship in _relationshipsFromMetadata(nextMetadata))
        relationship.id: relationship,
    };
    for (final relationship in previous) {
      final replacement = nextById[relationship.id];
      if (replacement != null &&
          replacement.targetDocType == relationship.targetDocType &&
          replacement.cardinality == relationship.cardinality) {
        continue;
      }
      final links = await executor.query(
        _relationshipLinksTable,
        columns: const ['source_record_id'],
        where: 'module_id = ? AND source_doctype = ? AND relationship_id = ?',
        whereArgs: [moduleId, sourceDocType, relationship.id],
        limit: 1,
      );
      if (links.isNotEmpty) {
        throw const ExtensionStoreException(
          'RELATIONSHIP_SCHEMA_IN_USE',
          'A relationship with saved links cannot be removed or structurally changed.',
        );
      }
    }
  }

  void _validateRelationshipDeclarations(
    Map<String, dynamic> metadata,
    Set<String> knownDocTypes,
  ) {
    final definitions = _relationshipsFromMetadata(metadata);
    if (definitions.any(
      (relationship) => !knownDocTypes.contains(relationship.targetDocType),
    )) {
      throw const ExtensionStoreException(
        'UNKNOWN_RELATION_TARGET',
        'A relationship must target a DocType in the same extension.',
      );
    }
  }

  List<LocalRelationshipDefinition> _relationshipsFromMetadata(
    Map<String, dynamic> metadata,
  ) {
    final raw = metadata['relationships'];
    if (raw == null) return const [];
    if (raw is! List || raw.length > 100) {
      throw const FormatException(
        'Relationship declarations exceed the limit.',
      );
    }
    final definitions = raw
        .map(
          (item) => LocalRelationshipDefinition.fromJson(
            requireMap(item, 'relationships[]'),
          ),
        )
        .toList(growable: false);
    if (definitions.map((item) => item.id).toSet().length !=
        definitions.length) {
      throw const FormatException('Relationship IDs must be unique.');
    }
    return definitions;
  }

  Future<LocalRelationshipDefinition> _loadRelationship(
    DatabaseExecutor executor, {
    required String moduleId,
    required String sourceDocType,
    required String relationshipId,
  }) async {
    final metadata = await _schemaReads.loadActiveDocType(
      executor,
      moduleId,
      sourceDocType,
    );
    final relationships = _relationshipsFromMetadata(metadata);
    for (final relationship in relationships) {
      if (relationship.id == relationshipId) {
        final target = await executor.query(
          _docTypesTable,
          columns: const ['doctype_name'],
          where: 'module_id = ? AND doctype_name = ?',
          whereArgs: [moduleId, relationship.targetDocType],
          limit: 1,
        );
        if (target.isEmpty) {
          throw const ExtensionStoreException(
            'INVALID_RELATIONSHIP',
            'The relationship target is not available in this extension.',
          );
        }
        return relationship;
      }
    }
    throw const ExtensionStoreException(
      'UNKNOWN_RELATIONSHIP',
      'The declared relationship is not available.',
    );
  }

  Future<List<LocalRelationshipDefinition>> listLocalRelationships({
    required String moduleId,
    required String sourceDocType,
  }) async {
    _ensureOpen();
    _requireLocalPermission('platform.records.read');
    final metadata = await _schemaReads.loadActiveDocType(
      _database,
      moduleId,
      sourceDocType,
    );
    final definitions = _relationshipsFromMetadata(metadata);
    for (final relationship in definitions) {
      await _loadRelationship(
        _database,
        moduleId: moduleId,
        sourceDocType: sourceDocType,
        relationshipId: relationship.id,
      );
    }
    return List.unmodifiable(definitions);
  }

  Future<void> addRelationshipLink({
    required String moduleId,
    required String sourceDocType,
    required String relationshipId,
    required String sourceRecordId,
    required String targetRecordId,
    required RecordScope scope,
  }) async {
    _ensureOpen();
    _requireLocalPermission('platform.records.update');
    scope.validate();
    await _runLocalWriteTransaction((transaction) async {
      final relationship = await _loadRelationship(
        transaction,
        moduleId: moduleId,
        sourceDocType: sourceDocType,
        relationshipId: relationshipId,
      );
      final source = await _relationshipEndpoint(
        transaction,
        moduleId: moduleId,
        docType: sourceDocType,
        recordId: sourceRecordId,
        scope: scope,
      );
      final target = await _relationshipEndpoint(
        transaction,
        moduleId: moduleId,
        docType: relationship.targetDocType,
        recordId: targetRecordId,
        scope: scope,
      );
      if (source == null || target == null) {
        throw const ExtensionStoreException(
          'INVALID_RELATIONSHIP_TARGET',
          'Both relationship records must be live, authorized records in the same local scope.',
        );
      }
      final current = await transaction.query(
        _relationshipLinksTable,
        where: '''module_id = ? AND source_doctype = ? AND relationship_id = ?
          AND organization_id = ? AND company_id = ? AND branch_id = ?
          AND (source_record_id = ? OR target_record_id = ?)''',
        whereArgs: [
          moduleId,
          sourceDocType,
          relationshipId,
          scope.organizationId,
          scope.companyId,
          scope.branchId,
          sourceRecordId,
          targetRecordId,
        ],
      );
      if (current.any(
        (row) =>
            row['source_record_id'] == sourceRecordId &&
            row['target_record_id'] == targetRecordId,
      )) {
        throw const ExtensionStoreException(
          'DUPLICATE_RELATIONSHIP',
          'The relationship already exists.',
        );
      }
      final oneToOne = relationship.cardinality == 'oneToOne';
      final oneToMany = relationship.cardinality == 'oneToMany';
      if ((oneToOne &&
              current.any(
                (row) =>
                    row['source_record_id'] == sourceRecordId ||
                    row['target_record_id'] == targetRecordId,
              )) ||
          (oneToMany &&
              current.any(
                (row) => row['target_record_id'] == targetRecordId,
              ))) {
        throw const ExtensionStoreException(
          'RELATIONSHIP_CARDINALITY',
          'The relationship cardinality limit has been reached.',
        );
      }
      await transaction.insert(_relationshipLinksTable, {
        'module_id': moduleId,
        'source_doctype': sourceDocType,
        'relationship_id': relationshipId,
        'source_record_id': sourceRecordId,
        'target_record_id': targetRecordId,
        'organization_id': scope.organizationId,
        'company_id': scope.companyId,
        'branch_id': scope.branchId,
        'created_at_utc': _now(),
      }, conflictAlgorithm: ConflictAlgorithm.abort);
    });
  }

  Future<List<LocalExtensionRecord>> getRelationshipTargets({
    required String moduleId,
    required String sourceDocType,
    required String relationshipId,
    required String sourceRecordId,
    required RecordScope scope,
  }) async {
    _ensureOpen();
    _requireLocalPermission('platform.records.read');
    scope.validate();
    await _loadRelationship(
      _database,
      moduleId: moduleId,
      sourceDocType: sourceDocType,
      relationshipId: relationshipId,
    );
    final source = await _relationshipEndpoint(
      _database,
      moduleId: moduleId,
      docType: sourceDocType,
      recordId: sourceRecordId,
      scope: scope,
    );
    if (source == null) {
      throw const ExtensionStoreException(
        'INVALID_RELATIONSHIP_TARGET',
        'The source record is not available in this local scope.',
      );
    }
    final rows = await _database.query(
      _relationshipLinksTable,
      columns: const ['target_record_id'],
      where:
          '''module_id = ? AND source_doctype = ? AND relationship_id = ? AND source_record_id = ?
        AND organization_id = ? AND company_id = ? AND branch_id = ?''',
      whereArgs: [
        moduleId,
        sourceDocType,
        relationshipId,
        sourceRecordId,
        scope.organizationId,
        scope.companyId,
        scope.branchId,
      ],
    );
    final result = <LocalExtensionRecord>[];
    final relationship = await _loadRelationship(
      _database,
      moduleId: moduleId,
      sourceDocType: sourceDocType,
      relationshipId: relationshipId,
    );
    for (final row in rows) {
      final targetId = row['target_record_id']! as String;
      final target = await getRecord(
        moduleId: moduleId,
        docTypeName: relationship.targetDocType,
        recordId: targetId,
        scope: scope,
      );
      if (target != null) result.add(target);
    }
    return result;
  }

  Future<void> removeRelationshipLink({
    required String moduleId,
    required String sourceDocType,
    required String relationshipId,
    required String sourceRecordId,
    required String targetRecordId,
    required RecordScope scope,
  }) async {
    _ensureOpen();
    _requireLocalPermission('platform.records.update');
    scope.validate();
    await _runLocalWriteTransaction((transaction) async {
      final relationship = await _loadRelationship(
        transaction,
        moduleId: moduleId,
        sourceDocType: sourceDocType,
        relationshipId: relationshipId,
      );
      final source = await _relationshipEndpoint(
        transaction,
        moduleId: moduleId,
        docType: sourceDocType,
        recordId: sourceRecordId,
        scope: scope,
      );
      final target = await _relationshipEndpoint(
        transaction,
        moduleId: moduleId,
        docType: relationship.targetDocType,
        recordId: targetRecordId,
        scope: scope,
      );
      if (source == null || target == null) {
        throw const ExtensionStoreException(
          'INVALID_RELATIONSHIP_TARGET',
          'Both relationship records must be live, authorized records in the same local scope.',
        );
      }
      await transaction.delete(
        _relationshipLinksTable,
        where:
            '''module_id = ? AND source_doctype = ? AND relationship_id = ? AND source_record_id = ?
          AND target_record_id = ? AND organization_id = ? AND company_id = ?
          AND branch_id = ?''',
        whereArgs: [
          moduleId,
          sourceDocType,
          relationshipId,
          sourceRecordId,
          targetRecordId,
          scope.organizationId,
          scope.companyId,
          scope.branchId,
        ],
      );
    });
  }

  Future<Map<String, Object?>?> _relationshipEndpoint(
    DatabaseExecutor executor, {
    required String moduleId,
    required String docType,
    required String recordId,
    required RecordScope scope,
  }) async {
    final rows = await executor.query(
      _recordsTable,
      columns: const ['record_id'],
      where: '''record_id = ? AND module_id = ? AND doctype_name = ?
        AND organization_id = ? AND company_id = ? AND branch_id = ?
        AND is_deleted = 0 AND authority_state = 'LOCAL_ONLY'
        AND pending_command_id IS NULL''',
      whereArgs: [
        recordId,
        moduleId,
        docType,
        scope.organizationId,
        scope.companyId,
        scope.branchId,
      ],
      limit: 1,
    );
    return rows.isEmpty ? null : rows.single;
  }

  Future<void> _applyRelationshipDeletePolicies(
    Transaction transaction, {
    required String moduleId,
    required String docTypeName,
    required String recordId,
    required RecordScope scope,
  }) async {
    // `cascade` removes edges only. Business records require their own explicit
    // deletion so attachment cleanup and other record lifecycle services run.
    final docTypes = await transaction.query(
      _docTypesTable,
      columns: const ['doctype_name', 'metadata_json'],
      where: 'module_id = ?',
      whereArgs: [moduleId],
    );
    for (final row in docTypes) {
      final sourceType = row['doctype_name']! as String;
      for (final relationship in _relationshipsFromMetadata(
        _decodeMap(row['metadata_json']),
      )) {
        final sourceEnd = sourceType == docTypeName;
        final targetEnd = relationship.targetDocType == docTypeName;
        if (!sourceEnd && !targetEnd) continue;
        final rows = await transaction.query(
          _relationshipLinksTable,
          where:
              '''module_id = ? AND source_doctype = ? AND relationship_id = ?
            AND organization_id = ? AND company_id = ? AND branch_id = ?
            AND ${sourceEnd && targetEnd
                  ? '(source_record_id = ? OR target_record_id = ?)'
                  : sourceEnd
                  ? 'source_record_id = ?'
                  : 'target_record_id = ?'}''',
          whereArgs: [
            moduleId,
            sourceType,
            relationship.id,
            scope.organizationId,
            scope.companyId,
            scope.branchId,
            if (sourceEnd && targetEnd) ...[recordId, recordId] else recordId,
          ],
        );
        if (rows.isEmpty) continue;
        if (relationship.onDelete == 'restrict') {
          throw const ExtensionStoreException(
            'RELATIONSHIP_IN_USE',
            'The record is used by a declared relationship and cannot be deleted.',
          );
        }
        await transaction.delete(
          _relationshipLinksTable,
          where:
              '''module_id = ? AND source_doctype = ? AND relationship_id = ?
            AND organization_id = ? AND company_id = ? AND branch_id = ?
            AND ${sourceEnd && targetEnd
                  ? '(source_record_id = ? OR target_record_id = ?)'
                  : sourceEnd
                  ? 'source_record_id = ?'
                  : 'target_record_id = ?'}''',
          whereArgs: [
            moduleId,
            sourceType,
            relationship.id,
            scope.organizationId,
            scope.companyId,
            scope.branchId,
            if (sourceEnd && targetEnd) ...[recordId, recordId] else recordId,
          ],
        );
      }
    }
  }
}
