import 'package:sqflite_common/sqlite_api.dart';
import 'package:ventio_core/ventio_core.dart';

import '../identity/local_identity_repository.dart';
import '../local_data/local_store_contracts.dart';
import 'local_record_models.dart';
import 'local_record_permissions_repository.dart';
import 'local_relationship_models.dart';
import '../schema/schema_models.dart';

const localRelationshipLinksTableName = 'local_relationship_links';

class LocalRelationshipRepository implements LocalRelationshipPort {
  const LocalRelationshipRepository({
    required this._transactions,
    required this._identity,
    required this._schema,
    required this._records,
    this._permissions,
    required this._clock,
  });

  final LocalStoreTransactionBoundary _transactions;
  final LocalOperationAuthorizationPort _identity;
  final LocalSchemaReadPort _schema;
  final LocalRecordDataPort _records;
  /// Null is reserved for the focused S041 repository-only test harness;
  /// LocalExtensionStore production composition always provides this gate.
  final LocalRecordPermissionsRepository? _permissions;
  final DateTime Function() _clock;

  @override
  Future<void> validateRelationshipChanges(
    DatabaseExecutor executor, {
    required String moduleId,
    required String sourceDocType,
    required Map<String, dynamic> previousMetadata,
    required Map<String, dynamic> nextMetadata,
  }) async {
    final previous = relationshipsFromMetadata(previousMetadata);
    final nextById = {
      for (final relationship in relationshipsFromMetadata(nextMetadata))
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
        localRelationshipLinksTableName,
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

  @override
  void validateRelationshipDeclarations(
    Map<String, dynamic> metadata,
    Set<String> knownDocTypes,
  ) {
    final definitions = relationshipsFromMetadata(metadata);
    if (definitions.any(
      (relationship) => !knownDocTypes.contains(relationship.targetDocType),
    )) {
      throw const ExtensionStoreException(
        'UNKNOWN_RELATION_TARGET',
        'A relationship must target a DocType in the same extension.',
      );
    }
  }

  @override
  List<LocalRelationshipDefinition> relationshipsFromMetadata(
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

  @override
  Future<List<LocalRelationshipDefinition>> listLocalRelationships({
    required String moduleId,
    required String sourceDocType,
  }) async {
    _transactions.ensureOpen();
    await _identity.requireLocalPermission('platform.records.read');
    return _transactions.withDatabaseExecutor((executor) async {
      final metadata = await _schema.loadActiveDocType(
        executor,
        moduleId,
        sourceDocType,
      );
      final definitions = relationshipsFromMetadata(metadata);
      for (final relationship in definitions) {
        await _loadRelationship(
          executor,
          moduleId: moduleId,
          sourceDocType: sourceDocType,
          relationshipId: relationship.id,
        );
      }
      return List.unmodifiable(definitions);
    });
  }

  @override
  Future<List<LocalExtensionRecord>> getRelationshipTargets({
    required String moduleId,
    required String sourceDocType,
    required String relationshipId,
    required String sourceRecordId,
    required RecordScope scope,
  }) async {
    _transactions.ensureOpen();
    await _identity.requireLocalPermission('platform.records.read');
    scope.validate();
    final result = await _transactions.withDatabaseExecutor((executor) async {
      final source = await _relationshipEndpoint(
        executor,
        moduleId: moduleId,
        docType: sourceDocType,
        recordId: sourceRecordId,
        scope: scope,
        operation: 'read',
      );
      if (source == null) {
        throw const ExtensionStoreException(
          'INVALID_RELATIONSHIP_TARGET',
          'The source record is not available in this local scope.',
        );
      }
      final rows = await executor.query(
        localRelationshipLinksTableName,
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
      final confirmed = await _loadRelationship(
        executor,
        moduleId: moduleId,
        sourceDocType: sourceDocType,
        relationshipId: relationshipId,
      );
      return (
        confirmed.targetDocType,
        rows.map((row) => row['target_record_id']! as String).toList(),
      );
    });
    final targets = <LocalExtensionRecord>[];
    for (final targetId in result.$2) {
      final target = await _records.getRecord(
        moduleId: moduleId,
        docTypeName: result.$1,
        recordId: targetId,
        scope: scope,
      );
      if (target != null) targets.add(target);
    }
    return targets;
  }

  Future<LocalRelationshipDefinition> _loadRelationship(
    DatabaseExecutor executor, {
    required String moduleId,
    required String sourceDocType,
    required String relationshipId,
  }) async {
    final metadata = await _schema.loadActiveDocType(
      executor,
      moduleId,
      sourceDocType,
    );
    final relationships = relationshipsFromMetadata(metadata);
    for (final relationship in relationships) {
      if (relationship.id == relationshipId) {
        final target = await executor.query(
          localDocTypesTableName,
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

  @override
  Future<void> addRelationshipLink({
    required String moduleId,
    required String sourceDocType,
    required String relationshipId,
    required String sourceRecordId,
    required String targetRecordId,
    required RecordScope scope,
  }) async {
    _transactions.ensureOpen();
    await _identity.requireLocalPermission('platform.records.update');
    scope.validate();
    await _transactions.runRetryingWrite((transaction) async {
      await _identity.requireLocalPermissionWithin(
        transaction,
        'platform.records.update',
      );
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
        operation: 'update',
      );
      final target = await _relationshipEndpoint(
        transaction,
        moduleId: moduleId,
        docType: relationship.targetDocType,
        recordId: targetRecordId,
        scope: scope,
        operation: 'update',
      );
      if (source == null || target == null) {
        throw const ExtensionStoreException(
          'INVALID_RELATIONSHIP_TARGET',
          'Both relationship records must be live, authorized records in the same local scope.',
        );
      }
      final current = await transaction.query(
        localRelationshipLinksTableName,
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
      await transaction.insert(
        localRelationshipLinksTableName,
        {
          'module_id': moduleId,
          'source_doctype': sourceDocType,
          'relationship_id': relationshipId,
          'source_record_id': sourceRecordId,
          'target_record_id': targetRecordId,
          'organization_id': scope.organizationId,
          'company_id': scope.companyId,
          'branch_id': scope.branchId,
          'created_at_utc': _clock().toUtc().toIso8601String(),
        },
        conflictAlgorithm: ConflictAlgorithm.abort,
      );
    });
  }

  @override
  Future<void> removeRelationshipLink({
    required String moduleId,
    required String sourceDocType,
    required String relationshipId,
    required String sourceRecordId,
    required String targetRecordId,
    required RecordScope scope,
  }) async {
    _transactions.ensureOpen();
    await _identity.requireLocalPermission('platform.records.update');
    scope.validate();
    await _transactions.runRetryingWrite((transaction) async {
      await _identity.requireLocalPermissionWithin(
        transaction,
        'platform.records.update',
      );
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
        operation: 'update',
      );
      final target = await _relationshipEndpoint(
        transaction,
        moduleId: moduleId,
        docType: relationship.targetDocType,
        recordId: targetRecordId,
        scope: scope,
        operation: 'update',
      );
      if (source == null || target == null) {
        throw const ExtensionStoreException(
          'INVALID_RELATIONSHIP_TARGET',
          'Both relationship records must be live, authorized records in the same local scope.',
        );
      }
      await transaction.delete(
        localRelationshipLinksTableName,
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
    required String operation,
  }) async {
    final rows = await executor.query(
      localRecordsTableName,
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
    if (rows.isEmpty) return null;
    final record = LocalExtensionRecord.fromRow(rows.single);
    try {
      await _permissions?.requireRowAccess(
            executor,
            moduleId: moduleId,
            docTypeName: docType,
            operation: operation,
            values: record.values,
          );
    } on ExtensionStoreException catch (error) {
      if (error.code == 'LOCAL_RECORD_PERMISSION_DENIED') return null;
      rethrow;
    }
    return rows.single;
  }

  @override
  Future<void> applyRelationshipDeletePolicies(
    Transaction transaction, {
    required String moduleId,
    required String docTypeName,
    required String recordId,
    required RecordScope scope,
  }) async {
    // `cascade` removes edges only. Business records require their own explicit
    // deletion so attachment cleanup and other record lifecycle services run.
    final docTypes = await transaction.query(
      localDocTypesTableName,
      columns: const ['doctype_name', 'metadata_json'],
      where: 'module_id = ?',
      whereArgs: [moduleId],
    );
    for (final row in docTypes) {
      final sourceType = row['doctype_name']! as String;
      for (final relationship in relationshipsFromMetadata(
        decodeStoredMap(row['metadata_json']),
      )) {
        final sourceEnd = sourceType == docTypeName;
        final targetEnd = relationship.targetDocType == docTypeName;
        if (!sourceEnd && !targetEnd) continue;
        final rows = await transaction.query(
          localRelationshipLinksTableName,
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
        for (final link in rows) {
          final sourceRecordId = link['source_record_id']! as String;
          final targetRecordId = link['target_record_id']! as String;
          final authorizedSource = await _relationshipEndpoint(
            transaction,
            moduleId: moduleId,
            docType: sourceType,
            recordId: sourceRecordId,
            scope: scope,
            operation: 'update',
          );
          final authorizedTarget = await _relationshipEndpoint(
            transaction,
            moduleId: moduleId,
            docType: relationship.targetDocType,
            recordId: targetRecordId,
            scope: scope,
            operation: 'update',
          );
          if (authorizedSource == null || authorizedTarget == null) {
            throw const ExtensionStoreException(
              'LOCAL_RECORD_PERMISSION_DENIED',
              'The relationship is not available.',
            );
          }
        }
        if (relationship.onDelete == 'restrict') {
          throw const ExtensionStoreException(
            'RELATIONSHIP_IN_USE',
            'The record is used by a declared relationship and cannot be deleted.',
          );
        }
        await transaction.delete(
          localRelationshipLinksTableName,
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
