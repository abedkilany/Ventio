import 'dart:convert';

import 'package:sqflite_common/sqlite_api.dart';
import 'package:ventio_core/ventio_core.dart';

import '../identity/local_identity_repository.dart';
import '../local_data/local_store_contracts.dart';
import 'local_data_mapping_executor.dart';
import 'local_data_mapping_live_source_refresh.dart';
import 'local_record_models.dart';

const localDataMappingActivationsTableName = 'local_data_mapping_activations';
const localDataMappingReferenceBindingsTableName =
    'local_data_mapping_reference_bindings';
const maxLocalDataMappingReferenceBindings = 100;
const maxLocalDataMappingDefinitionBytes = 128 * 1024;

final _bindingDocType = RegExp(r'^[A-Z][A-Za-z0-9_]{0,79}$');
final _bindingRecordId = RegExp(r'^[A-Za-z0-9][A-Za-z0-9_.:-]{0,127}$');
final _bindingIdentity = RegExp(r'^[A-Za-z0-9][A-Za-z0-9_.:-]{0,127}$');

/// Persists explicit active S074 definitions and the reference selections that
/// opt target records into live source-change refresh. Draft storage has no
/// path to these methods. Every read/write receives the caller's transaction.
final class LocalDataMappingReferenceBindingRepository
    implements
        LocalDataMappingLiveSourceResolverPort,
        LocalDataMappingLiveBindingRevisionPort,
        LocalDataMappingSourceChangeAuthorizationPort {
  LocalDataMappingReferenceBindingRepository({
    required this._transactions,
    required this._identity,
    required this._adapter,
  });

  final LocalStoreTransactionBoundary _transactions;
  final LocalOperationAuthorizationPort _identity;
  final LocalDataMappingTransactionPort _adapter;

  /// Re-establishes the trusted source-change actor in the same mutation
  /// transaction before the resolver reads bindings or the executor reads
  /// records. The event actor is metadata only and must match current identity.
  @override
  Future<void> reauthorizeWithin(
    Transaction transaction,
    LocalDataMappingSourceChangeEvent event,
  ) async {
    _transactions.ensureOpen();
    event.scope.validate();
    final before = _identity.authenticatedLocalSession;
    if (before == null || before.userId != event.event.actorUserId) {
      throw _invalid('DATA_MAPPING_EVENT_UNAUTHORIZED');
    }
    try {
      await _identity.requireLocalPermissionWithin(
        transaction,
        'platform.records.read',
      );
      _assertCurrentSession(before);
      await _identity.requireLocalPermissionWithin(
        transaction,
        'platform.records.update',
      );
    } on LocalDataMappingBindingException catch (error) {
      if (error.code == 'DATA_MAPPING_UNAUTHORIZED') {
        throw _invalid('DATA_MAPPING_EVENT_UNAUTHORIZED');
      }
      rethrow;
    } on Object {
      throw _invalid('DATA_MAPPING_EVENT_UNAUTHORIZED');
    }
    if (!identical(before, _identity.authenticatedLocalSession) ||
        _identity.authenticatedLocalSession?.userId !=
            event.event.actorUserId) {
      throw _invalid('DATA_MAPPING_EVENT_UNAUTHORIZED');
    }
  }

  /// Additive S074-owned tables. Store composition calls this from its
  /// existing initialization transaction; this repository never opens a DB.
  static Future<void> createTables(DatabaseExecutor executor) async {
    await executor.execute('''
      CREATE TABLE IF NOT EXISTS $localDataMappingActivationsTableName (
        workspace_id TEXT NOT NULL CHECK(length(workspace_id) BETWEEN 1 AND 128),
        organization_id TEXT NOT NULL CHECK(length(organization_id) BETWEEN 1 AND 128),
        company_id TEXT NOT NULL CHECK(length(company_id) BETWEEN 1 AND 128),
        branch_id TEXT NOT NULL CHECK(length(branch_id) BETWEEN 1 AND 128),
        target_module_id TEXT NOT NULL CHECK(length(target_module_id) BETWEEN 3 AND 128),
        target_doc_type TEXT NOT NULL CHECK(length(target_doc_type) BETWEEN 1 AND 80),
        mapping_id TEXT NOT NULL CHECK(length(mapping_id) BETWEEN 1 AND 64),
        mapping_version INTEGER NOT NULL CHECK(mapping_version = 1),
        mapping_json TEXT NOT NULL,
        PRIMARY KEY (
          workspace_id, organization_id, company_id, branch_id,
          target_module_id, target_doc_type, mapping_id, mapping_version
        ),
        UNIQUE (
          workspace_id, organization_id, company_id, branch_id,
          target_module_id, target_doc_type, mapping_id
        )
      )
    ''');
    await executor.execute('''
      CREATE TABLE IF NOT EXISTS $localDataMappingReferenceBindingsTableName (
        workspace_id TEXT NOT NULL CHECK(length(workspace_id) BETWEEN 1 AND 128),
        organization_id TEXT NOT NULL CHECK(length(organization_id) BETWEEN 1 AND 128),
        company_id TEXT NOT NULL CHECK(length(company_id) BETWEEN 1 AND 128),
        branch_id TEXT NOT NULL CHECK(length(branch_id) BETWEEN 1 AND 128),
        target_module_id TEXT NOT NULL CHECK(length(target_module_id) BETWEEN 3 AND 128),
        target_doc_type TEXT NOT NULL CHECK(length(target_doc_type) BETWEEN 1 AND 80),
        target_record_id TEXT NOT NULL CHECK(length(target_record_id) BETWEEN 1 AND 128),
        mapping_id TEXT NOT NULL CHECK(length(mapping_id) BETWEEN 1 AND 64),
        mapping_version INTEGER NOT NULL CHECK(mapping_version = 1),
        source_module_id TEXT NOT NULL CHECK(length(source_module_id) BETWEEN 3 AND 128),
        source_doc_type TEXT NOT NULL CHECK(length(source_doc_type) BETWEEN 1 AND 80),
        source_record_id TEXT NOT NULL CHECK(length(source_record_id) BETWEEN 1 AND 128),
        source_schema_version INTEGER NOT NULL CHECK(source_schema_version >= 1),
        expected_target_revision INTEGER NOT NULL CHECK(expected_target_revision >= 1),
        PRIMARY KEY (
          workspace_id, organization_id, company_id, branch_id,
          target_module_id, target_doc_type, target_record_id,
          mapping_id, mapping_version
        )
      )
    ''');
    await executor.execute('''
      CREATE INDEX IF NOT EXISTS local_data_mapping_live_source_lookup
      ON $localDataMappingReferenceBindingsTableName (
        workspace_id, organization_id, company_id, branch_id,
        source_module_id, source_doc_type, source_record_id
      )
    ''');
  }

  /// Explicitly activates a validated live/onSourceChange mapping for one
  /// exact target tenant scope. Activating a replacement definition removes
  /// its previous reference bindings atomically.
  Future<void> activateWithin(
    Transaction transaction, {
    required DataMappingDefinition mapping,
    required RecordScope scope,
  }) async {
    _transactions.ensureOpen();
    scope.validate();
    final session = await _sessionWithin(
      transaction,
      'platform.extensions.manage',
    );
    await _identity.requireLocalPermissionWithin(
      transaction,
      'platform.records.read',
    );
    await _identity.requireLocalPermissionWithin(
      transaction,
      'platform.records.update',
    );
    final catalog = await _loadValidatedCatalog(transaction, mapping);
    _assertCurrentSession(session);
    final identities = _requireMappingIdentity(mapping);
    final definitionJson = canonicalJson(mapping.toJson());
    if (utf8.encode(definitionJson).length >
        maxLocalDataMappingDefinitionBytes) {
      throw _invalid('DATA_MAPPING_INVALID');
    }

    await transaction.delete(
      localDataMappingActivationsTableName,
      where:
          'workspace_id = ? AND organization_id = ? AND company_id = ? '
          'AND branch_id = ? AND target_module_id = ? AND target_doc_type = ? '
          'AND mapping_id = ?',
      whereArgs: [
        session.workspaceId,
        scope.organizationId,
        scope.companyId,
        scope.branchId,
        identities.targetModuleId,
        identities.targetDocTypeName,
        mapping.id,
      ],
    );
    await transaction.delete(
      localDataMappingReferenceBindingsTableName,
      where:
          'workspace_id = ? AND organization_id = ? AND company_id = ? '
          'AND branch_id = ? AND target_module_id = ? AND target_doc_type = ? '
          'AND mapping_id = ?',
      whereArgs: [
        session.workspaceId,
        scope.organizationId,
        scope.companyId,
        scope.branchId,
        identities.targetModuleId,
        identities.targetDocTypeName,
        mapping.id,
      ],
    );
    await transaction.insert(localDataMappingActivationsTableName, {
      'workspace_id': session.workspaceId,
      'organization_id': scope.organizationId,
      'company_id': scope.companyId,
      'branch_id': scope.branchId,
      'target_module_id': identities.targetModuleId,
      'target_doc_type': identities.targetDocTypeName,
      'mapping_id': mapping.id,
      'mapping_version': _mappingVersion(mapping),
      'mapping_json': definitionJson,
    });
    _assertCurrentSession(session);
    // Keep analysis used for validation in this transaction and make it clear
    // that schema version was checked before activation persisted.
    if (catalog.resources.isEmpty) throw _invalid('DATA_MAPPING_INVALID');
  }

  /// Deactivates one exact workspace/scope/target/mapping-version record and
  /// removes its source-selection bindings in the same transaction.
  Future<bool> deactivateWithin(
    Transaction transaction, {
    required String moduleId,
    required String docTypeName,
    required String mappingId,
    required RecordScope scope,
  }) async {
    _transactions.ensureOpen();
    scope.validate();
    final session = await _sessionWithin(
      transaction,
      'platform.extensions.manage',
    );
    if (!isValidModuleId(moduleId) ||
        !_bindingDocType.hasMatch(docTypeName) ||
        !_mappingIdValid(mappingId)) {
      throw _invalid('DATA_MAPPING_INVALID');
    }
    await transaction.delete(
      localDataMappingReferenceBindingsTableName,
      where:
          'workspace_id = ? AND organization_id = ? AND company_id = ? '
          'AND branch_id = ? AND target_module_id = ? AND target_doc_type = ? '
          'AND mapping_id = ? AND mapping_version = 1',
      whereArgs: [
        session.workspaceId,
        scope.organizationId,
        scope.companyId,
        scope.branchId,
        moduleId,
        docTypeName,
        mappingId,
      ],
    );
    final removed = await transaction.delete(
      localDataMappingActivationsTableName,
      where:
          'workspace_id = ? AND organization_id = ? AND company_id = ? '
          'AND branch_id = ? AND target_module_id = ? AND target_doc_type = ? '
          'AND mapping_id = ? AND mapping_version = 1',
      whereArgs: [
        session.workspaceId,
        scope.organizationId,
        scope.companyId,
        scope.branchId,
        moduleId,
        docTypeName,
        mappingId,
      ],
    );
    _assertCurrentSession(session);
    return removed == 1;
  }

  /// Returns the currently active definition only after current permissions,
  /// exact target identity/scope and current schema validation succeed.
  Future<DataMappingDefinition> activeMappingWithin(
    Transaction transaction, {
    required String moduleId,
    required String docTypeName,
    required String mappingId,
    required RecordScope scope,
  }) async {
    _transactions.ensureOpen();
    scope.validate();
    final session = await _sessionWithin(
      transaction,
      'platform.records.update',
    );
    final mapping = await _readActiveMappingWithin(
      transaction,
      workspaceId: session.workspaceId,
      moduleId: moduleId,
      docTypeName: docTypeName,
      mappingId: mappingId,
      scope: scope,
    );
    _assertCurrentSession(session);
    return mapping;
  }

  /// Bounded current active mappings for a form's exact target type and scope.
  /// Drafts are stored separately and can never appear here.
  Future<List<DataMappingDefinition>> listActiveWithin(
    Transaction transaction, {
    required String moduleId,
    required String docTypeName,
    required RecordScope scope,
  }) async {
    _transactions.ensureOpen();
    scope.validate();
    final session = await _sessionWithin(
      transaction,
      'platform.extensions.read',
    );
    if (!isValidModuleId(moduleId) || !_bindingDocType.hasMatch(docTypeName)) {
      throw _invalid('DATA_MAPPING_UNAVAILABLE');
    }
    final rows = await transaction.query(
      localDataMappingActivationsTableName,
      columns: const ['mapping_version', 'mapping_id', 'mapping_json'],
      where:
          'workspace_id = ? AND organization_id = ? AND company_id = ? '
          'AND branch_id = ? AND target_module_id = ? AND target_doc_type = ?',
      whereArgs: [
        session.workspaceId,
        scope.organizationId,
        scope.companyId,
        scope.branchId,
        moduleId,
        docTypeName,
      ],
      orderBy: 'mapping_id ASC, mapping_version ASC',
      limit: maxLocalDataMappingReferenceBindings + 1,
    );
    if (rows.length > maxLocalDataMappingReferenceBindings) {
      throw _invalid('DATA_MAPPING_TARGET_LIMIT');
    }
    final mappings = <DataMappingDefinition>[];
    final seen = <String>{};
    for (final row in rows) {
      if (row['mapping_version'] != 1 || row['mapping_id'] is! String) {
        throw _invalid('DATA_MAPPING_BINDING_INVALID');
      }
      final mapping = _parseMappingJson(row['mapping_json']);
      if (mapping.id != row['mapping_id'] || !seen.add(mapping.id)) {
        throw _invalid('DATA_MAPPING_BINDING_INVALID');
      }
      final current = await _loadValidatedCatalog(transaction, mapping);
      final identity = _requireMappingIdentity(mapping);
      if (identity.targetModuleId != moduleId ||
          identity.targetDocTypeName != docTypeName ||
          current.schemaVersionsByAlias[identity.targetAlias] == null) {
        throw _invalid('DATA_MAPPING_STALE_MAPPING');
      }
      mappings.add(mapping);
    }
    _assertCurrentSession(session);
    return List.unmodifiable(mappings);
  }

  /// Records a binding only from a completed standard executor selection
  /// result. The caller must propagate any failure so selection and binding
  /// commit or roll back together.
  Future<void> recordReferenceSelectionWithin(
    Transaction transaction, {
    required RecordScope scope,
    required LocalDataMappingExecutionResult selection,
    required int sourceSchemaVersion,
  }) async {
    _transactions.ensureOpen();
    scope.validate();
    final session = await _sessionWithin(
      transaction,
      'platform.records.update',
    );
    if (selection.trigger !=
            LocalDataMappingRefreshTrigger.referenceSelection ||
        !_bindingRecordId.hasMatch(selection.targetRecordId) ||
        !_bindingRecordId.hasMatch(selection.referenceRecordId) ||
        selection.targetRevision < 1 ||
        sourceSchemaVersion < 1) {
      throw _invalid('DATA_MAPPING_SELECTION_INVALID');
    }
    final mapping = await _readActiveMappingWithin(
      transaction,
      workspaceId: session.workspaceId,
      moduleId: selection.targetModuleId,
      docTypeName: selection.targetDocTypeName,
      mappingId: selection.mappingId,
      scope: scope,
    );
    final catalog = await _loadValidatedCatalog(transaction, mapping);
    final identity = _requireMappingIdentity(mapping);
    _assertCurrentSession(session);
    if (!_isSourceChangeMapping(mapping)) {
      await transaction.delete(
        localDataMappingReferenceBindingsTableName,
        where:
            'workspace_id = ? AND organization_id = ? AND company_id = ? '
            'AND branch_id = ? AND target_module_id = ? AND target_doc_type = ? '
            'AND target_record_id = ? AND mapping_id = ? AND mapping_version = 1',
        whereArgs: [
          session.workspaceId,
          scope.organizationId,
          scope.companyId,
          scope.branchId,
          identity.targetModuleId,
          identity.targetDocTypeName,
          selection.targetRecordId,
          mapping.id,
        ],
      );
      return;
    }
    final expectedSourceSchema =
        catalog.schemaVersionsByAlias[identity.sourceAlias];
    if (expectedSourceSchema != sourceSchemaVersion ||
        identity.sourceModuleId != _sourceModule(mapping) ||
        identity.sourceDocTypeName != _sourceDocType(mapping)) {
      throw _invalid('DATA_MAPPING_STALE_SOURCE');
    }
    await transaction.delete(
      localDataMappingReferenceBindingsTableName,
      where:
          'workspace_id = ? AND organization_id = ? AND company_id = ? '
          'AND branch_id = ? AND target_module_id = ? AND target_doc_type = ? '
          'AND target_record_id = ? AND mapping_id = ? AND mapping_version = 1',
      whereArgs: [
        session.workspaceId,
        scope.organizationId,
        scope.companyId,
        scope.branchId,
        identity.targetModuleId,
        identity.targetDocTypeName,
        selection.targetRecordId,
        mapping.id,
      ],
    );
    await transaction.insert(localDataMappingReferenceBindingsTableName, {
      'workspace_id': session.workspaceId,
      'organization_id': scope.organizationId,
      'company_id': scope.companyId,
      'branch_id': scope.branchId,
      'target_module_id': identity.targetModuleId,
      'target_doc_type': identity.targetDocTypeName,
      'target_record_id': selection.targetRecordId,
      'mapping_id': mapping.id,
      'mapping_version': _mappingVersion(mapping),
      'source_module_id': identity.sourceModuleId,
      'source_doc_type': identity.sourceDocTypeName,
      'source_record_id': selection.referenceRecordId,
      'source_schema_version': sourceSchemaVersion,
      'expected_target_revision': selection.targetRevision,
    });
    _assertCurrentSession(session);
  }

  /// Removes a binding after the caller's explicit reference-clear update.
  /// The ordinary authorized projection must show the cleared reference at
  /// exactly [expectedTargetRevision] before this delete is allowed.
  Future<bool> removeReferenceBindingWithin(
    Transaction transaction, {
    required String moduleId,
    required String docTypeName,
    required String mappingId,
    required String targetRecordId,
    required RecordScope scope,
    required int expectedTargetRevision,
  }) async {
    _transactions.ensureOpen();
    scope.validate();
    final session = await _sessionWithin(
      transaction,
      'platform.records.update',
    );
    if (!_bindingRecordId.hasMatch(targetRecordId) ||
        expectedTargetRevision < 1) {
      throw _invalid('DATA_MAPPING_SELECTION_INVALID');
    }
    final mapping = await _readActiveMappingWithin(
      transaction,
      workspaceId: session.workspaceId,
      moduleId: moduleId,
      docTypeName: docTypeName,
      mappingId: mappingId,
      scope: scope,
    );
    final catalog = await _loadValidatedCatalog(transaction, mapping);
    final identity = _requireMappingIdentity(mapping);
    if (!_isSourceChangeMapping(mapping)) return false;
    final schemaVersion = catalog.schemaVersionsByAlias[identity.targetAlias];
    if (schemaVersion == null) throw _invalid('DATA_MAPPING_STALE_TARGET');
    final projection = await _adapter.readAuthorizedProjection(
      transaction,
      moduleId: moduleId,
      docTypeName: docTypeName,
      recordId: targetRecordId,
      scope: scope,
      fieldNames: {identity.referenceFieldName},
    );
    if (!_matchesProjection(
          projection,
          moduleId: moduleId,
          docTypeName: docTypeName,
          recordId: targetRecordId,
          scope: scope,
          schemaVersion: schemaVersion,
          revision: expectedTargetRevision,
        ) ||
        !projection!.values.containsKey(identity.referenceFieldName) ||
        projection.values[identity.referenceFieldName] != null) {
      throw _invalid('DATA_MAPPING_STALE_TARGET');
    }
    _assertCurrentSession(session);
    final removed = await transaction.delete(
      localDataMappingReferenceBindingsTableName,
      where:
          'workspace_id = ? AND organization_id = ? AND company_id = ? '
          'AND branch_id = ? AND target_module_id = ? AND target_doc_type = ? '
          'AND target_record_id = ? AND mapping_id = ? AND mapping_version = 1',
      whereArgs: [
        session.workspaceId,
        scope.organizationId,
        scope.companyId,
        scope.branchId,
        moduleId,
        docTypeName,
        targetRecordId,
        mappingId,
      ],
    );
    _assertCurrentSession(session);
    return removed == 1;
  }

  /// Advances a source-change binding's target revision after a successful
  /// refresh. The caller runs this in the same transaction as the update.
  @override
  Future<void> recordMappingRefreshWithin(
    Transaction transaction, {
    required RecordScope scope,
    required LocalDataMappingExecutionResult result,
    required int sourceSchemaVersion,
  }) async {
    _transactions.ensureOpen();
    scope.validate();
    final session = await _sessionWithin(
      transaction,
      'platform.records.update',
    );
    if (result.trigger != LocalDataMappingRefreshTrigger.sourceChange ||
        !_bindingRecordId.hasMatch(result.targetRecordId) ||
        !_bindingRecordId.hasMatch(result.referenceRecordId) ||
        result.targetRevision < 1 ||
        sourceSchemaVersion < 1) {
      throw _invalid('DATA_MAPPING_SELECTION_INVALID');
    }
    final mapping = await _readActiveMappingWithin(
      transaction,
      workspaceId: session.workspaceId,
      moduleId: result.targetModuleId,
      docTypeName: result.targetDocTypeName,
      mappingId: result.mappingId,
      scope: scope,
    );
    final catalog = await _loadValidatedCatalog(transaction, mapping);
    final identity = _requireRefreshableMapping(mapping);
    if (catalog.schemaVersionsByAlias[identity.sourceAlias] !=
        sourceSchemaVersion) {
      throw _invalid('DATA_MAPPING_STALE_SOURCE');
    }
    final existing = await transaction.query(
      localDataMappingReferenceBindingsTableName,
      columns: const ['expected_target_revision'],
      where:
          'workspace_id = ? AND organization_id = ? AND company_id = ? '
          'AND branch_id = ? AND target_module_id = ? AND target_doc_type = ? '
          'AND target_record_id = ? AND mapping_id = ? AND mapping_version = 1 '
          'AND source_module_id = ? AND source_doc_type = ? '
          'AND source_record_id = ?',
      whereArgs: [
        session.workspaceId,
        scope.organizationId,
        scope.companyId,
        scope.branchId,
        result.targetModuleId,
        result.targetDocTypeName,
        result.targetRecordId,
        result.mappingId,
        identity.sourceModuleId,
        identity.sourceDocTypeName,
        result.referenceRecordId,
      ],
      limit: 2,
    );
    if (existing.length != 1 ||
        existing.single['expected_target_revision'] is! int ||
        result.targetRevision <
            (existing.single['expected_target_revision']! as int)) {
      throw _invalid('DATA_MAPPING_STALE_TARGET');
    }
    _assertCurrentSession(session);
    if (result.targetRevision ==
        (existing.single['expected_target_revision']! as int)) {
      return;
    }
    final changed = await transaction.update(
      localDataMappingReferenceBindingsTableName,
      {
        'expected_target_revision': result.targetRevision,
        'source_schema_version': sourceSchemaVersion,
      },
      where:
          'workspace_id = ? AND organization_id = ? AND company_id = ? '
          'AND branch_id = ? AND target_module_id = ? AND target_doc_type = ? '
          'AND target_record_id = ? AND mapping_id = ? AND mapping_version = 1 '
          'AND source_module_id = ? AND source_doc_type = ? '
          'AND source_record_id = ?',
      whereArgs: [
        session.workspaceId,
        scope.organizationId,
        scope.companyId,
        scope.branchId,
        result.targetModuleId,
        result.targetDocTypeName,
        result.targetRecordId,
        result.mappingId,
        identity.sourceModuleId,
        identity.sourceDocTypeName,
        result.referenceRecordId,
      ],
    );
    if (changed != 1) throw _invalid('DATA_MAPPING_STALE_TARGET');
    _assertCurrentSession(session);
  }

  @override
  Future<List<LocalDataMappingLiveSourceTarget>> resolveActiveTargetsWithin(
    Transaction transaction,
    LocalDataMappingSourceChangeEvent event,
  ) async {
    _transactions.ensureOpen();
    event.scope.validate();
    final session = await _sessionWithin(transaction, 'platform.records.read');
    final rows = await transaction.rawQuery(
      '''
      SELECT b.workspace_id, b.organization_id, b.company_id, b.branch_id,
             b.target_module_id, b.target_doc_type, b.target_record_id,
             b.mapping_id, b.mapping_version, b.source_module_id,
             b.source_doc_type, b.source_record_id, b.source_schema_version,
             b.expected_target_revision, a.mapping_json
      FROM $localDataMappingReferenceBindingsTableName AS b
      INNER JOIN $localDataMappingActivationsTableName AS a
        ON a.workspace_id = b.workspace_id
       AND a.organization_id = b.organization_id
       AND a.company_id = b.company_id
       AND a.branch_id = b.branch_id
       AND a.target_module_id = b.target_module_id
       AND a.target_doc_type = b.target_doc_type
       AND a.mapping_id = b.mapping_id
       AND a.mapping_version = b.mapping_version
      WHERE b.workspace_id = ? AND b.organization_id = ?
        AND b.company_id = ? AND b.branch_id = ?
        AND b.source_module_id = ? AND b.source_doc_type = ?
        AND b.source_record_id = ?
      ORDER BY b.target_module_id, b.target_doc_type, b.mapping_id,
               b.mapping_version, b.target_record_id
      LIMIT ?
      ''',
      [
        session.workspaceId,
        event.scope.organizationId,
        event.scope.companyId,
        event.scope.branchId,
        event.source.moduleId,
        event.source.docTypeName,
        event.source.recordId,
        maxLocalDataMappingReferenceBindings + 1,
      ],
    );
    if (rows.length > maxLocalDataMappingReferenceBindings) {
      throw _invalid('DATA_MAPPING_TARGET_LIMIT');
    }

    final result = <LocalDataMappingLiveSourceTarget>[];
    final seenTargets = <String>{};
    final catalogByMapping = <String, LocalDataMappingAuthorizedCatalog>{};
    for (final row in rows) {
      final parsed = _parseBindingRow(row);
      if (parsed.workspaceId != session.workspaceId ||
          parsed.scope.organizationId != event.scope.organizationId ||
          parsed.scope.companyId != event.scope.companyId ||
          parsed.scope.branchId != event.scope.branchId ||
          parsed.sourceModuleId != event.source.moduleId ||
          parsed.sourceDocTypeName != event.source.docTypeName ||
          parsed.sourceRecordId != event.source.recordId ||
          parsed.mappingVersion != 1 ||
          parsed.sourceSchemaVersion != event.sourceSchemaVersion) {
        throw _invalid('DATA_MAPPING_STALE_SOURCE');
      }
      final targetKey =
          '${parsed.targetModuleId}/${parsed.targetDocTypeName}/${parsed.targetRecordId}';
      if (!seenTargets.add(targetKey)) {
        throw _invalid('DATA_MAPPING_TARGET_AMBIGUOUS');
      }
      final mapping = _parseMappingJson(row['mapping_json']);
      if (mapping.id != parsed.mappingId ||
          _mappingVersion(mapping) != parsed.mappingVersion) {
        throw _invalid('DATA_MAPPING_STALE_MAPPING');
      }
      final identity = _requireMappingIdentity(mapping);
      if (identity.sourceModuleId != parsed.sourceModuleId ||
          identity.sourceDocTypeName != parsed.sourceDocTypeName ||
          identity.targetModuleId != parsed.targetModuleId ||
          identity.targetDocTypeName != parsed.targetDocTypeName) {
        throw _invalid('DATA_MAPPING_STALE_MAPPING');
      }
      final catalogKey = '${mapping.id}/${parsed.mappingVersion}';
      var currentCatalog = catalogByMapping[catalogKey];
      if (currentCatalog == null) {
        currentCatalog = await _loadValidatedCatalog(transaction, mapping);
        catalogByMapping[catalogKey] = currentCatalog;
      }
      final currentSourceSchema =
          currentCatalog.schemaVersionsByAlias[identity.sourceAlias];
      final currentTargetSchema =
          currentCatalog.schemaVersionsByAlias[identity.targetAlias];
      if (currentSourceSchema == null ||
          currentSourceSchema != event.sourceSchemaVersion ||
          currentSourceSchema != parsed.sourceSchemaVersion ||
          currentTargetSchema == null) {
        throw _invalid('DATA_MAPPING_STALE_SOURCE');
      }
      final projection = await _adapter.readAuthorizedProjection(
        transaction,
        moduleId: parsed.targetModuleId,
        docTypeName: parsed.targetDocTypeName,
        recordId: parsed.targetRecordId,
        scope: parsed.scope,
        fieldNames: {identity.referenceFieldName},
      );
      if (!_matchesProjection(
            projection,
            moduleId: parsed.targetModuleId,
            docTypeName: parsed.targetDocTypeName,
            recordId: parsed.targetRecordId,
            scope: parsed.scope,
            schemaVersion: currentTargetSchema,
            revision: parsed.expectedTargetRevision,
          ) ||
          !projection!.values.containsKey(identity.referenceFieldName) ||
          projection.values[identity.referenceFieldName] !=
              event.source.recordId) {
        throw _invalid('DATA_MAPPING_STALE_TARGET');
      }
      result.add(
        LocalDataMappingLiveSourceTarget(
          mapping: mapping,
          targetRecordId: parsed.targetRecordId,
          expectedTargetRevision: parsed.expectedTargetRevision,
          scope: parsed.scope,
          sourceSchemaVersion: currentSourceSchema,
        ),
      );
    }
    _assertCurrentSession(session);
    return List.unmodifiable(result);
  }

  Future<DataMappingDefinition> _readActiveMappingWithin(
    Transaction transaction, {
    required String workspaceId,
    required String moduleId,
    required String docTypeName,
    required String mappingId,
    required RecordScope scope,
  }) async {
    if (!_bindingIdentity.hasMatch(workspaceId) ||
        !isValidModuleId(moduleId) ||
        !_bindingDocType.hasMatch(docTypeName) ||
        !_mappingIdValid(mappingId)) {
      throw _invalid('DATA_MAPPING_INACTIVE');
    }
    final rows = await transaction.query(
      localDataMappingActivationsTableName,
      columns: const ['mapping_version', 'mapping_json'],
      where:
          'workspace_id = ? AND organization_id = ? AND company_id = ? '
          'AND branch_id = ? AND target_module_id = ? AND target_doc_type = ? '
          'AND mapping_id = ?',
      whereArgs: [
        workspaceId,
        scope.organizationId,
        scope.companyId,
        scope.branchId,
        moduleId,
        docTypeName,
        mappingId,
      ],
      limit: 2,
    );
    if (rows.length != 1 || rows.single['mapping_version'] != 1) {
      throw _invalid('DATA_MAPPING_INACTIVE');
    }
    final mapping = _parseMappingJson(rows.single['mapping_json']);
    if (mapping.id != mappingId) throw _invalid('DATA_MAPPING_INACTIVE');
    await _loadValidatedCatalog(transaction, mapping);
    final identity = _requireMappingIdentity(mapping);
    if (identity.targetModuleId != moduleId ||
        identity.targetDocTypeName != docTypeName) {
      throw _invalid('DATA_MAPPING_INACTIVE');
    }
    return mapping;
  }

  Future<LocalDataMappingAuthorizedCatalog> _loadValidatedCatalog(
    Transaction transaction,
    DataMappingDefinition mapping,
  ) async {
    try {
      final catalog = await _adapter.loadCurrentCatalog(transaction, mapping);
      DataMappingValidator(catalog.resources).validate(mapping);
      _requireMappingIdentity(mapping);
      return catalog;
    } on LocalDataMappingBindingException {
      rethrow;
    } on Object {
      throw _invalid('DATA_MAPPING_UNAVAILABLE');
    }
  }

  _MappingIdentity _requireMappingIdentity(DataMappingDefinition mapping) {
    if (mapping.rules.isEmpty ||
        mapping.rules.length > maxLocalDataMappingCopyFields) {
      throw _invalid('DATA_MAPPING_INVALID');
    }
    final first = mapping.rules.first;
    for (final rule in mapping.rules) {
      if (rule.cardinality != DataMappingCardinality.one ||
          !_sameFieldReference(rule.reference, first.reference) ||
          rule.source.moduleId != first.source.moduleId ||
          rule.source.docTypeName != first.source.docTypeName ||
          rule.target.moduleId != first.target.moduleId ||
          rule.target.docTypeName != first.target.docTypeName ||
          rule.target.recordAlias != first.target.recordAlias) {
        throw _invalid('DATA_MAPPING_INVALID');
      }
    }
    if (first.reference.moduleId != first.target.moduleId ||
        first.reference.docTypeName != first.target.docTypeName ||
        first.reference.recordAlias != first.target.recordAlias ||
        first.target.recordAlias != first.reference.recordAlias) {
      throw _invalid('DATA_MAPPING_INVALID');
    }
    return _MappingIdentity(
      targetAlias: first.target.recordAlias,
      targetModuleId: first.target.moduleId,
      targetDocTypeName: first.target.docTypeName,
      referenceFieldName: first.reference.fieldName,
      sourceAlias: first.source.recordAlias,
      sourceModuleId: first.source.moduleId,
      sourceDocTypeName: first.source.docTypeName,
    );
  }

  _MappingIdentity _requireRefreshableMapping(DataMappingDefinition mapping) {
    final identity = _requireMappingIdentity(mapping);
    if (!_isSourceChangeMapping(mapping)) {
      throw _invalid('DATA_MAPPING_INVALID');
    }
    return identity;
  }

  bool _isSourceChangeMapping(DataMappingDefinition mapping) =>
      mapping.rules.isNotEmpty &&
      mapping.rules.every(
        (rule) =>
            rule.semantics == DataMappingSemantics.live &&
            rule.refresh == DataMappingRefresh.onSourceChange,
      );

  _StoredBinding _parseBindingRow(Map<String, Object?> row) {
    try {
      final workspaceId = _string(row, 'workspace_id');
      final scope = RecordScope(
        organizationId: _string(row, 'organization_id'),
        companyId: _string(row, 'company_id'),
        branchId: _string(row, 'branch_id'),
      )..validate();
      final targetModuleId = _string(row, 'target_module_id');
      final targetDocTypeName = _string(row, 'target_doc_type');
      final targetRecordId = _string(row, 'target_record_id');
      final mappingId = _string(row, 'mapping_id');
      final mappingVersion = _int(row, 'mapping_version');
      final sourceModuleId = _string(row, 'source_module_id');
      final sourceDocTypeName = _string(row, 'source_doc_type');
      final sourceRecordId = _string(row, 'source_record_id');
      final sourceSchemaVersion = _int(row, 'source_schema_version');
      final expectedTargetRevision = _int(row, 'expected_target_revision');
      if (!_bindingIdentity.hasMatch(workspaceId) ||
          !isValidModuleId(targetModuleId) ||
          !_bindingDocType.hasMatch(targetDocTypeName) ||
          !_bindingRecordId.hasMatch(targetRecordId) ||
          !_mappingIdValid(mappingId) ||
          mappingVersion != 1 ||
          !isValidModuleId(sourceModuleId) ||
          !_bindingDocType.hasMatch(sourceDocTypeName) ||
          !_bindingRecordId.hasMatch(sourceRecordId) ||
          sourceSchemaVersion < 1 ||
          expectedTargetRevision < 1) {
        throw _invalid('DATA_MAPPING_BINDING_INVALID');
      }
      return _StoredBinding(
        workspaceId: workspaceId,
        scope: scope,
        targetModuleId: targetModuleId,
        targetDocTypeName: targetDocTypeName,
        targetRecordId: targetRecordId,
        mappingId: mappingId,
        mappingVersion: mappingVersion,
        sourceModuleId: sourceModuleId,
        sourceDocTypeName: sourceDocTypeName,
        sourceRecordId: sourceRecordId,
        sourceSchemaVersion: sourceSchemaVersion,
        expectedTargetRevision: expectedTargetRevision,
      );
    } on LocalDataMappingBindingException {
      rethrow;
    } on Object {
      throw _invalid('DATA_MAPPING_BINDING_INVALID');
    }
  }

  DataMappingDefinition _parseMappingJson(Object? value) {
    if (value is! String ||
        utf8.encode(value).length > maxLocalDataMappingDefinitionBytes) {
      throw _invalid('DATA_MAPPING_BINDING_INVALID');
    }
    try {
      final parsed = requireMap(jsonDecode(value), 'active data mapping');
      final mapping = DataMappingDefinition.fromJson(parsed);
      if (canonicalJson(mapping.toJson()) != value) {
        throw _invalid('DATA_MAPPING_BINDING_INVALID');
      }
      return mapping;
    } on LocalDataMappingBindingException {
      rethrow;
    } on Object {
      throw _invalid('DATA_MAPPING_BINDING_INVALID');
    }
  }

  Future<LocalWorkspaceSession> _sessionWithin(
    Transaction transaction,
    String permission,
  ) async {
    final before = _identity.authenticatedLocalSession;
    if (before == null) throw _invalid('DATA_MAPPING_UNAUTHORIZED');
    try {
      await _identity.requireLocalPermissionWithin(transaction, permission);
    } on Object {
      throw _invalid('DATA_MAPPING_UNAUTHORIZED');
    }
    final after = _identity.authenticatedLocalSession;
    if (after == null || !identical(before, after)) {
      throw _invalid('DATA_MAPPING_UNAUTHORIZED');
    }
    return after;
  }

  void _assertCurrentSession(LocalWorkspaceSession session) {
    if (!identical(session, _identity.authenticatedLocalSession)) {
      throw _invalid('DATA_MAPPING_UNAUTHORIZED');
    }
  }

  bool _matchesProjection(
    LocalDataMappingProjection? projection, {
    required String moduleId,
    required String docTypeName,
    required String recordId,
    required RecordScope scope,
    required int schemaVersion,
    required int revision,
  }) =>
      projection != null &&
      projection.moduleId == moduleId &&
      projection.docTypeName == docTypeName &&
      projection.recordId == recordId &&
      _sameScope(projection.scope, scope) &&
      projection.schemaVersion == schemaVersion &&
      projection.revision == revision;

  bool _sameScope(RecordScope left, RecordScope right) =>
      left.organizationId == right.organizationId &&
      left.companyId == right.companyId &&
      left.branchId == right.branchId;

  bool _sameFieldReference(
    BusinessRuleFieldReference left,
    BusinessRuleFieldReference right,
  ) =>
      left.recordAlias == right.recordAlias &&
      left.moduleId == right.moduleId &&
      left.docTypeName == right.docTypeName &&
      left.fieldName == right.fieldName;

  int _mappingVersion(DataMappingDefinition mapping) =>
      requireInt(mapping.toJson(), 'version', min: 1, max: 1);

  String _sourceModule(DataMappingDefinition mapping) =>
      mapping.rules.first.source.moduleId;
  String _sourceDocType(DataMappingDefinition mapping) =>
      mapping.rules.first.source.docTypeName;

  bool _mappingIdValid(String value) =>
      RegExp(r'^[a-z][a-z0-9_-]{0,63}$').hasMatch(value);

  String _string(Map<String, Object?> row, String key) {
    final value = row[key];
    if (value is! String) throw _invalid('DATA_MAPPING_BINDING_INVALID');
    return value;
  }

  int _int(Map<String, Object?> row, String key) {
    final value = row[key];
    if (value is! int) throw _invalid('DATA_MAPPING_BINDING_INVALID');
    return value;
  }

  LocalDataMappingBindingException _invalid(String code) =>
      LocalDataMappingBindingException(code);
}

final class LocalDataMappingBindingException implements Exception {
  const LocalDataMappingBindingException(this.code);

  final String code;

  @override
  String toString() => 'LocalDataMappingBindingException($code)';
}

final class _MappingIdentity {
  const _MappingIdentity({
    required this.targetAlias,
    required this.targetModuleId,
    required this.targetDocTypeName,
    required this.referenceFieldName,
    required this.sourceAlias,
    required this.sourceModuleId,
    required this.sourceDocTypeName,
  });

  final String targetAlias;
  final String targetModuleId;
  final String targetDocTypeName;
  final String referenceFieldName;
  final String sourceAlias;
  final String sourceModuleId;
  final String sourceDocTypeName;
}

final class _StoredBinding {
  const _StoredBinding({
    required this.workspaceId,
    required this.scope,
    required this.targetModuleId,
    required this.targetDocTypeName,
    required this.targetRecordId,
    required this.mappingId,
    required this.mappingVersion,
    required this.sourceModuleId,
    required this.sourceDocTypeName,
    required this.sourceRecordId,
    required this.sourceSchemaVersion,
    required this.expectedTargetRevision,
  });

  final String workspaceId;
  final RecordScope scope;
  final String targetModuleId;
  final String targetDocTypeName;
  final String targetRecordId;
  final String mappingId;
  final int mappingVersion;
  final String sourceModuleId;
  final String sourceDocTypeName;
  final String sourceRecordId;
  final int sourceSchemaVersion;
  final int expectedTargetRevision;
}
