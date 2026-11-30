import 'package:sqflite_common/sqlite_api.dart';
import 'package:ventio_core/ventio_core.dart';

import '../identity/local_identity_repository.dart';
import '../local_data/local_store_contracts.dart';
import 'local_record_models.dart';

const _recordsTable = localRecordsTableName;

/// Owns executor-scoped record reads, child identity transforms, and schema
/// migration writes. The facade still owns the public CRUD use cases and
/// supplies their existing executor and authorization boundaries.
class LocalRecordRepository implements LocalRecordDataPort {
  const LocalRecordRepository({
    required LocalStoreTransactionBoundary transactions,
    required LocalIdentityStorePort identity,
    required LocalIdentityGenerationPort identityIds,
    required LocalSchemaReadPort schema,
    required bool enforceLocalIdentity,
  }) : _transactions = transactions,
       _identity = identity,
       _identityIds = identityIds,
       _schema = schema,
       _enforceLocalIdentity = enforceLocalIdentity;

  final LocalStoreTransactionBoundary _transactions;
  final LocalIdentityStorePort _identity;
  final LocalIdentityGenerationPort _identityIds;
  final LocalSchemaReadPort _schema;
  final bool _enforceLocalIdentity;

  @override
  LocalExtensionRecord decodeRecordRow(Map<String, Object?> row) =>
      LocalExtensionRecord.fromRow(row);

  @override
  Future<LocalExtensionRecord?> getRecord({
    required String moduleId,
    required String docTypeName,
    required String recordId,
    required RecordScope scope,
  }) async {
    _transactions.ensureOpen();
    _identity.requireLocalPermission('platform.records.read');
    scope.validate();
    return _transactions.withDatabaseExecutor((database) async {
      final definition = DocTypeDefinition.fromJson(
        await _schema.loadActiveDocType(database, moduleId, docTypeName),
      );
      _schema.requireOperation(definition, 'read');
      final rows = await database.query(
        _recordsTable,
        where: '''record_id = ? AND module_id = ? AND doctype_name = ?
          AND organization_id = ? AND company_id = ?
          AND branch_id = ? AND is_deleted = 0
          ${_enforceLocalIdentity ? "AND authority_state = 'LOCAL_ONLY' AND pending_command_id IS NULL" : ''}''',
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
      return decodeRecordRow(rows.single);
    });
  }

  @override
  Map<String, dynamic> assignChildRowIdentities(
    DocTypeDefinition definition,
    Map<String, dynamic> values, {
    Map<String, dynamic>? existingValues,
  }) {
    final result = Map<String, dynamic>.of(values);
    for (final field in definition.fields) {
      if (field.childDocType == null || result[field.name] is! List) continue;
      final rows = (result[field.name] as List)
          .map((raw) => Map<String, dynamic>.from(raw as Map))
          .toList(growable: false);
      final priorRows = existingValues?[field.name] is List
          ? (existingValues![field.name] as List)
                .map((raw) => raw is Map ? raw[childRowIdentityKey] : null)
                .toList(growable: false)
          : const <Object?>[];
      final existingRows = priorRows.whereType<String>().toSet();
      final explicitIdentities = rows
          .map((row) => row[childRowIdentityKey])
          .whereType<String>()
          .toSet();
      final contentMatches = <int, int>{};
      final matchedPriorIndexes = <int>{};
      String contentKey(Map<String, dynamic> row) => canonicalJson({
        for (final childField in field.childDocType!.fields)
          if (childField.calculation == null &&
              row.containsKey(childField.name))
            childField.name: row[childField.name],
      });

      if (existingValues != null) {
        for (var index = 0; index < rows.length; index++) {
          if (rows[index][childRowIdentityKey] != null) continue;
          final incomingKey = contentKey(rows[index]);
          final candidates = <int>[];
          for (
            var priorIndex = 0;
            priorIndex < priorRows.length;
            priorIndex++
          ) {
            final rawPrior = (existingValues[field.name] as List)[priorIndex];
            if (rawPrior is! Map) continue;
            final prior = Map<String, dynamic>.from(rawPrior);
            if (contentKey(prior) == incomingKey) candidates.add(priorIndex);
          }
          if (candidates.length > 1 ||
              (candidates.length == 1 &&
                  (matchedPriorIndexes.contains(candidates.single) ||
                      explicitIdentities.contains(
                        priorRows[candidates.single],
                      )))) {
            throw const ExtensionStoreException(
              'AMBIGUOUS_CHILD_ROW_IDENTITY',
              'Supply child row identities when an update cannot identify retained rows safely.',
            );
          }
          if (candidates.length == 1) {
            contentMatches[index] = candidates.single;
            matchedPriorIndexes.add(candidates.single);
          }
        }
      }
      final seen = <String>{};
      for (var index = 0; index < rows.length; index++) {
        final row = rows[index];
        final supplied = row[childRowIdentityKey];
        if (existingValues == null) {
          if (supplied != null) {
            throw const ExtensionStoreException(
              'INVALID_CHILD_ROW_IDENTITY',
              'Child row identities are assigned by the local store.',
            );
          }
          row[childRowIdentityKey] = _identityIds.newLocalIdentityId();
        } else if (supplied == null) {
          final matchedIndex = contentMatches[index];
          final positionalIndex =
              rows.length == priorRows.length &&
                  index < priorRows.length &&
                  !matchedPriorIndexes.contains(index)
              ? index
              : null;
          final priorIndex = matchedIndex ?? positionalIndex;
          final prior = priorIndex == null ? null : priorRows[priorIndex];
          if (prior is String &&
              !explicitIdentities.contains(prior) &&
              seen.add(prior)) {
            row[childRowIdentityKey] = prior;
          } else {
            row[childRowIdentityKey] = _identityIds.newLocalIdentityId();
          }
        } else if (supplied is! String ||
            !existingRows.contains(supplied) ||
            !seen.add(supplied)) {
          throw const ExtensionStoreException(
            'INVALID_CHILD_ROW_IDENTITY',
            'A child row identity is invalid for this parent and table.',
          );
        }
        if (row[childRowIdentityKey] case final String identity) {
          if (!seen.add(identity) && existingValues == null) {
            throw const ExtensionStoreException(
              'INVALID_CHILD_ROW_IDENTITY',
              'Child row identities must be unique.',
            );
          }
        }
      }
      result[field.name] = rows;
    }
    return result;
  }

  @override
  Future<Map<int, int>> migrateLocalRecords(
    DatabaseExecutor executor, {
    required DocTypeDefinition previousDefinition,
    required DocTypeDefinition nextDefinition,
    required String now,
  }) async {
    final rows = await executor.query(
      _recordsTable,
      columns: const [
        'record_id',
        'data_json',
        'schema_version',
        'revision',
        'pending_command_id',
        'authority_state',
      ],
      where: 'module_id = ? AND doctype_name = ?',
      whereArgs: [previousDefinition.moduleId, previousDefinition.name],
    );
    final migratedCounts = <int, int>{};
    final migrationPath = _schema.migrationPath(
      nextDefinition,
      fromVersion: previousDefinition.schemaVersion,
      toVersion: nextDefinition.schemaVersion,
    );
    final hasTransformations = nextDefinition.migrations.any(
      (migration) => migration.steps.isNotEmpty,
    );
    if (hasTransformations &&
        rows.any(
          (row) =>
              row['pending_command_id'] != null ||
              const {
                'PENDING',
                'CONFLICT',
                'REJECTED',
              }.contains(row['authority_state']),
        )) {
      throw const ExtensionStoreException(
        'MIGRATION_PENDING_COMMANDS',
        'Resolve pending, conflicted, or rejected Host commands before applying a data migration.',
      );
    }

    for (final row in rows) {
      final fromVersion = row['schema_version']! as int;
      for (final migration in migrationPath) {
        if (fromVersion <= migration.fromVersion) {
          migratedCounts.update(
            migration.fromVersion,
            (count) => count + 1,
            ifAbsent: () => 1,
          );
        }
      }
      Map<String, dynamic> values;
      try {
        values = applyDocTypeMigrations(
          decodeStoredMap(row['data_json']),
          nextDefinition.migrations,
          fromVersion: fromVersion,
          toVersion: nextDefinition.schemaVersion,
        );
      } on ContractError catch (error) {
        throw ExtensionStoreException(error.code, error.details);
      }
      _schema.validatePayload(nextDefinition, values);
      final transformed = canonicalJson(values) != row['data_json'];
      await executor.update(
        _recordsTable,
        {
          'data_json': canonicalJson(values),
          'schema_version': nextDefinition.schemaVersion,
          if (transformed) 'revision': (row['revision']! as int) + 1,
          if (transformed && row['authority_state'] == 'HOST_ACCEPTED')
            'authority_state': 'CONFLICT',
          if (transformed && row['authority_state'] == 'HOST_ACCEPTED')
            'conflict_revision': null,
          if (transformed && row['authority_state'] == 'HOST_ACCEPTED')
            'conflict_data_json': null,
          'updated_at_utc': now,
        },
        where: 'record_id = ?',
        whereArgs: [row['record_id']],
      );
    }
    return migratedCounts;
  }

  @override
  Future<bool> hasActiveLocalRecordForAttachments({
    required String moduleId,
    required String docTypeName,
    required String recordId,
  }) async {
    _transactions.ensureOpen();
    _identity.requireLocalPermission('platform.records.read');
    final rows = await _transactions.withDatabaseExecutor(
      (database) => database.query(
        _recordsTable,
        columns: const ['record_id'],
        where: '''record_id = ? AND module_id = ? AND doctype_name = ?
          AND host_revision IS NULL AND pending_command_id IS NULL
          AND authority_state = 'LOCAL_ONLY' AND is_deleted = 0''',
        whereArgs: [recordId, moduleId, docTypeName],
        limit: 1,
      ),
    );
    return rows.isNotEmpty;
  }

  @override
  Future<List<LocalExtensionRecord>> listUnqueuedRecords({
    required RecordScope scope,
    int limit = 1000,
  }) async {
    _transactions.ensureOpen();
    _identity.requireLocalPermission('platform.records.read');
    scope.validate();
    if (limit < 1 || limit > 1000) {
      throw ArgumentError.value(limit, 'limit', 'Must be between 1 and 1000');
    }
    final rows = await _transactions.withDatabaseExecutor(
      (database) => database.query(
        _recordsTable,
        where: '''organization_id = ? AND company_id = ? AND branch_id = ?
          AND authority_state = 'LOCAL_ONLY' AND pending_command_id IS NULL
          AND is_deleted = 0''',
        whereArgs: [scope.organizationId, scope.companyId, scope.branchId],
        orderBy: 'updated_at_utc ASC, record_id ASC',
        limit: limit,
      ),
    );
    return List.unmodifiable(rows.map(decodeRecordRow));
  }

  @override
  Future<int> countRecords(String moduleId) async {
    _transactions.ensureOpen();
    _identity.requireLocalPermission('platform.records.read');
    return _transactions.withDatabaseExecutor(
      (executor) => countUsingExecutor(executor, moduleId),
    );
  }

  static Future<int> countUsingExecutor(
    DatabaseExecutor executor,
    String moduleId,
  ) async {
    final rows = await executor.rawQuery(
      'SELECT COUNT(*) AS count FROM $_recordsTable WHERE module_id = ?',
      [moduleId],
    );
    return rows.single['count']! as int;
  }

  @override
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
    _transactions.ensureOpen();
    _identity.requireLocalPermission('platform.records.read');
    scope.validate();
    if (limit < 1 || limit > 1000) {
      throw ArgumentError.value(limit, 'limit', 'Must be between 1 and 1000');
    }
    if (search.length > 256 || filterContains.length > 256) {
      throw ArgumentError('Record search input exceeds the supported bound.');
    }
    final definition = DocTypeDefinition.fromJson(
      await _transactions.withDatabaseExecutor(
        (executor) => _schema.loadActiveDocType(executor, moduleId, docTypeName),
      ),
    );
    _schema.requireOperation(definition, 'read');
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
    if (_enforceLocalIdentity) {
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
    final rows = await _transactions.withDatabaseExecutor((executor) => executor.rawQuery('''SELECT * FROM $localRecordsTableName
        WHERE ${conditions.join(' AND ')}
        ORDER BY $orderExpression ${ascending ? 'ASC' : 'DESC'}, record_id ASC
        LIMIT ?''', parameters));
    final records = rows
        .map((row) {
          final record = decodeRecordRow(row);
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
}
