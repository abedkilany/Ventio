import 'dart:convert';

import 'package:sqflite_common/sqlite_api.dart';
import 'package:ventio_core/ventio_core.dart';

import '../identity/local_identity_repository.dart';
import '../local_data/local_store_contracts.dart';
import 'local_record_models.dart';
import 'local_record_permissions_repository.dart';
import '../schema/schema_models.dart';

const _recordsTable = localRecordsTableName;
const _maxHierarchyNodes = 10000;

/// Owns local record persistence use cases and executor-scoped record data.
/// Transaction and authorization boundaries remain those of the original
/// public operations.
class LocalRecordRepository
    implements LocalRecordDataPort, LocalRecordOperationsPort {
  const LocalRecordRepository({
    required this._transactions,
    required this._identity,
    required this._identityIds,
    required this._schema,
    this._permissions,
    required this._enforceLocalIdentity,
    required this._numbering,
    required this._clock,
  });

  final LocalStoreTransactionBoundary _transactions;
  final LocalOperationAuthorizationPort _identity;
  final LocalIdentityGenerationPort _identityIds;
  final LocalSchemaReadPort _schema;
  /// Direct repository fixtures used by earlier S041 operation-boundary tests
  /// may omit this collaborator. Production composition always supplies it.
  final LocalRecordPermissionsRepository? _permissions;
  final LocalNumberingPort _numbering;
  final DateTime Function() _clock;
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
    await _identity.requireLocalPermission('platform.records.read');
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
      final record = decodeRecordRow(rows.single);
      try {
        await _requireRowAccess(
          database,
          moduleId: moduleId,
          docTypeName: docTypeName,
          operation: 'read',
          values: record.values,
        );
      } on ExtensionStoreException catch (error) {
        if (error.code == 'LOCAL_RECORD_PERMISSION_DENIED') return null;
        rethrow;
      }
      return record;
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
      // Persist the authoritative derived values for the next schema, rather
      // than validating a recomputed copy while retaining stale saved values.
      final normalized = nextDefinition.calculateValues(
        values,
        applyDefaults: false,
      );
      _schema.validatePayload(nextDefinition, normalized);
      values = normalized;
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
    await _identity.requireLocalPermission('platform.records.read');
    return _transactions.withDatabaseExecutor((database) async {
      final rows = await database.query(
        _recordsTable,
        where: '''record_id = ? AND module_id = ? AND doctype_name = ?
          AND host_revision IS NULL AND pending_command_id IS NULL
          AND authority_state = 'LOCAL_ONLY' AND is_deleted = 0''',
        whereArgs: [recordId, moduleId, docTypeName],
        limit: 1,
      );
      if (rows.isEmpty) return false;
      final record = decodeRecordRow(rows.single);
      try {
        await _requireRowAccess(
          database,
          moduleId: moduleId,
          docTypeName: docTypeName,
          operation: 'read',
          values: record.values,
        );
      } on ExtensionStoreException catch (error) {
        // Match the false result for an absent or otherwise unavailable row.
        // Attachment callers must not learn whether this ID exists outside
        // their row policy.
        if (error.code == 'LOCAL_RECORD_PERMISSION_DENIED') return false;
        rethrow;
      }
      return true;
    });
  }

  @override
  Future<List<LocalExtensionRecord>> listUnqueuedRecords({
    required RecordScope scope,
    int limit = 1000,
  }) async {
    _transactions.ensureOpen();
    await _identity.requireLocalPermission('platform.records.read');
    scope.validate();
    if (limit < 1 || limit > 1000) {
      throw ArgumentError.value(limit, 'limit', 'Must be between 1 and 1000');
    }
    final rows = await _transactions.withDatabaseExecutor((database) async {
      final candidates = await database.query(
        _recordsTable,
        where: '''organization_id = ? AND company_id = ? AND branch_id = ?
          AND authority_state = 'LOCAL_ONLY' AND pending_command_id IS NULL
          AND is_deleted = 0''',
        whereArgs: [scope.organizationId, scope.companyId, scope.branchId],
        orderBy: 'updated_at_utc ASC, record_id ASC',
      );
      final visible = <LocalExtensionRecord>[];
      for (final row in candidates) {
        final record = decodeRecordRow(row);
        try {
          await _requireRowAccess(
            database,
            moduleId: record.moduleId,
            docTypeName: record.docTypeName,
            operation: 'read',
            values: record.values,
          );
          visible.add(record);
        } on ExtensionStoreException catch (error) {
          if (error.code != 'LOCAL_RECORD_PERMISSION_DENIED') rethrow;
        }
      }
      return visible;
    });
    return List.unmodifiable(rows.take(limit));
  }

  @override
  Future<int> countRecords(String moduleId) async {
    _transactions.ensureOpen();
    await _identity.requireLocalPermission('platform.records.read');
    return _transactions.withDatabaseExecutor((executor) async {
      final rows = await executor.query(
        _recordsTable,
        columns: const ['module_id', 'doctype_name', 'data_json'],
        where: 'module_id = ?',
        whereArgs: [moduleId],
      );
      var count = 0;
      for (final row in rows) {
        final values = decodeStoredMap(row['data_json']);
        try {
          await _requireRowAccess(
            executor,
            moduleId: moduleId,
            docTypeName: row['doctype_name']! as String,
            operation: 'read',
            values: values,
          );
          count++;
        } on ExtensionStoreException catch (error) {
          if (error.code != 'LOCAL_RECORD_PERMISSION_DENIED') rethrow;
        }
      }
      return count;
    });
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
    await _identity.requireLocalPermission('platform.records.read');
    scope.validate();
    if (limit < 1 || limit > 1000) {
      throw ArgumentError.value(limit, 'limit', 'Must be between 1 and 1000');
    }
    if (search.length > 256 || filterContains.length > 256) {
      throw ArgumentError('Record search input exceeds the supported bound.');
    }
    final definition = DocTypeDefinition.fromJson(
      await _transactions.withDatabaseExecutor(
        (executor) =>
            _schema.loadActiveDocType(executor, moduleId, docTypeName),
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
    final query = search.trim().toLowerCase();
    final filterValue = filterContains.trim().toLowerCase();

    final rows = await _transactions.withDatabaseExecutor((executor) async {
      final candidates = await executor.rawQuery('''SELECT * FROM $localRecordsTableName
        WHERE ${conditions.join(' AND ')}''', parameters);
      final visible = <Map<String, Object?>>[];
      for (final row in candidates) {
        final record = decodeRecordRow(row);
        try {
          await _requireRowAccess(
            executor,
            moduleId: moduleId,
            docTypeName: docTypeName,
            operation: 'read',
            values: record.values,
          );
          visible.add(row);
        } on ExtensionStoreException catch (error) {
          if (error.code != 'LOCAL_RECORD_PERMISSION_DENIED') rethrow;
        }
      }
      bool matches(Map<String, Object?> row) {
        final values = decodeStoredMap(row['data_json']);
        if (query.isNotEmpty && !definition.fields
            .where((field) => accessibleFields.contains(field.name))
            .any((field) => (values[field.name]?.toString().toLowerCase() ?? '').contains(query))) {
          return false;
        }
        if (filterField != null && filterValue.isNotEmpty &&
            !(values[filterField]?.toString().toLowerCase() ?? '').contains(filterValue)) {
          return false;
        }
        return true;
      }
      visible.removeWhere((row) => !matches(row));
      int compareValues(Object? left, Object? right) {
        if (left == null) return right == null ? 0 : -1;
        if (right == null) return 1;
        if (left is num && right is num) return left.compareTo(right);
        return left.toString().compareTo(right.toString());
      }
      visible.sort((left, right) {
        final leftValue = sortField == null
            ? left['updated_at_utc']
            : decodeStoredMap(left['data_json'])[sortField];
        final rightValue = sortField == null
            ? right['updated_at_utc']
            : decodeStoredMap(right['data_json'])[sortField];
        final comparison = compareValues(leftValue, rightValue);
        final directed = ascending ? comparison : -comparison;
        return directed != 0 ? directed : (left['record_id'] as String).compareTo(right['record_id'] as String);
      });
      return visible.take(limit).toList(growable: false);
    });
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

  @override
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
    _transactions.ensureOpen();
    await _identity.requireLocalPermission('platform.records.create');
    scope.validate();
    return _transactions.runRetryingWrite((transaction) async {
      await _identity.requireLocalPermissionWithin(
        transaction,
        'platform.records.create',
      );
      final metadata = await _schema.loadActiveDocType(
        transaction,
        moduleId,
        docTypeName,
      );
      final definition = DocTypeDefinition.fromJson(metadata);
      _schema.requireOperation(definition, 'create');
      final creationTime = _clock();
      var storedValues = definition.applyDefaults(values, now: creationTime);
      if (_enforceLocalIdentity) {
        storedValues = assignChildRowIdentities(definition, storedValues);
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
        storedValues[namingSeries.field] = _enforceLocalIdentity
            ? await _numbering.allocateNumber(
                transaction,
                series: namingSeries,
                moduleId: moduleId,
                docTypeName: docTypeName,
                scope: scope,
                at: creationTime,
              )
            : namingSeries.provisionalName(recordId);
      }
      _schema.validatePayload(definition, storedValues);
      await validateReferences(transaction, definition, storedValues, scope);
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
      await _requireRowAccess(
        transaction,
        moduleId: moduleId,
        docTypeName: docTypeName,
        operation: 'create',
        values: storedValues,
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
      _requireCalculatedReadDependencies(definition, readMask);
      if (readMask != null) {
        storedValues.removeWhere(
          (field, _) =>
              !readMask.contains(field) &&
              !(_enforceLocalIdentity && field == namingSeries?.field),
        );
      }
      final now = _clock().toUtc().toIso8601String();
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

  @override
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
    _transactions.ensureOpen();
    await _identity.requireLocalPermission('platform.records.update');
    scope.validate();
    if (expectedRevision < 1) throw ArgumentError.value(expectedRevision);
    return _transactions.runRetryingWrite((transaction) async {
      await _identity.requireLocalPermissionWithin(
        transaction,
        'platform.records.update',
      );
      final definition = DocTypeDefinition.fromJson(
        await _schema.loadActiveDocType(transaction, moduleId, docTypeName),
      );
      _schema.requireOperation(definition, 'update');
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
        if (_permissions != null) {
          throw const ExtensionStoreException(
            'LOCAL_RECORD_PERMISSION_DENIED',
            'The record is not available.',
          );
        }
        throw StateError('Record is not available in this scope.');
      }
      final current = decodeRecordRow(rows.single);
      await _requireRowAccess(
        transaction,
        moduleId: moduleId,
        docTypeName: docTypeName,
        operation: 'update',
        values: current.values,
      );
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
      if (_enforceLocalIdentity) {
        values = assignChildRowIdentities(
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
      _requireCalculatedReadDependencies(definition, effectiveReadMask);
      if (effectiveWriteMask != null) {
        if (values.keys.any((field) => !effectiveWriteMask.contains(field))) {
          throw const ExtensionStoreException(
            'PERMISSION_DENIED',
            'This record contains fields that the current Host policy does not allow you to change.',
          );
        }
      }
      _schema.validatePayload(definition, values, partial: true);
      final mergedValues = Map<String, dynamic>.of(current.values)
        ..addAll(values);
      final completeCandidate = definition.calculateValues(
        mergedValues,
        applyDefaults: false,
      );
      // Cross-field rules must see the full persisted record before a read
      // mask removes values the caller is not allowed to inspect.
      _schema.validatePayload(definition, completeCandidate, partial: true);
      await _requireRowAccess(
        transaction,
        moduleId: moduleId,
        docTypeName: docTypeName,
        operation: 'update',
        values: completeCandidate,
      );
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
      final calculatedValues = Map<String, dynamic>.of(
        definition.calculateValues(mergedValues, applyDefaults: false),
      );
      if (effectiveReadMask case final readMask?) {
        calculatedValues.removeWhere((field, _) => !readMask.contains(field));
      }
      _schema.validatePayload(definition, calculatedValues, partial: true);
      await validateReferences(transaction, definition, values, scope);
      await _validateUniqueConstraints(
        transaction,
        definition,
        calculatedValues,
        scope,
        excludingRecordId: recordId,
      );
      final nextRevision = current.revision + 1;
      final now = _clock().toUtc().toIso8601String();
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

  @override
  Future<void> validateReferences(
    DatabaseExecutor transaction,
    DocTypeDefinition definition,
    Map<String, dynamic> values,
    RecordScope scope,
  ) async {
    for (final reference in definition.referencesIn(values)) {
      final targets = await transaction.query(
        _recordsTable,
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
      try {
        await _requireRowAccess(
          transaction,
          moduleId: definition.moduleId,
          docTypeName: reference.targetDocType,
          operation: 'read',
          values: decodeRecordRow(targets.single).values,
        );
      } on ExtensionStoreException catch (error) {
        if (error.code == 'LOCAL_RECORD_PERMISSION_DENIED') {
          throw ExtensionStoreException(
            'INVALID_REFERENCE',
            '${reference.fieldPath} must reference an available record of ${reference.targetDocType}.',
          );
        }
        rethrow;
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
    if (_enforceLocalIdentity) {
      conditions.add(
        "authority_state = 'LOCAL_ONLY' AND pending_command_id IS NULL",
      );
    }
    final rows = await executor.query(
      _recordsTable,
      columns: const ['record_id', 'data_json', 'module_id', 'doctype_name'],
      where: conditions.join(' AND '),
      whereArgs: [
        definition.moduleId,
        definition.name,
        scope.organizationId,
        scope.companyId,
        scope.branchId,
      ],
    );
    final hierarchy = definition.hierarchy!;
    final parents = <String, String?>{};
    for (final row in rows) {
      try {
        await _requireRowAccess(
          executor,
          moduleId: row['module_id']! as String,
          docTypeName: row['doctype_name']! as String,
          operation: 'read',
          values: decodeStoredMap(row['data_json']),
        );
      } on ExtensionStoreException catch (error) {
        if (error.code == 'LOCAL_RECORD_PERMISSION_DENIED') continue;
        rethrow;
      }
      final recordId = row['record_id']! as String;
      if (parents.length >= _maxHierarchyNodes) {
        throw const ExtensionStoreException(
          'HIERARCHY_NODE_LIMIT',
          'This hierarchy exceeds the supported traversal limit.',
        );
      }
      final values = decodeStoredMap(row['data_json']);
      final parent = values[hierarchy.parentField];
      if (parent != null && parent is! String) {
        throw const ExtensionStoreException(
          'INVALID_HIERARCHY',
          'A stored hierarchy parent value is invalid.',
        );
      }
      parents[recordId] = parent as String?;
    }
    if (_permissions != null) {
      // A hierarchy edge to an excluded row is treated as an opaque root for
      // this view; never reveal the excluded parent through a traversal error.
      for (final id in parents.keys.toList(growable: false)) {
        final parent = parents[id];
        if (parent != null && !parents.containsKey(parent)) parents[id] = null;
      }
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
      components.add({
        'type': value.runtimeType.toString(),
        'value': normalized,
      });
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

  @override
  Future<List<LocalExtensionRecord>> getHierarchyDescendants({
    required String moduleId,
    required String docTypeName,
    required String recordId,
    required RecordScope scope,
    Set<String>? readableFields,
  }) async {
    _transactions.ensureOpen();
    await _identity.requireLocalPermission('platform.records.read');
    scope.validate();
    final definition = DocTypeDefinition.fromJson(
      await _transactions.withDatabaseExecutor(
        (executor) =>
            _schema.loadActiveDocType(executor, moduleId, docTypeName),
      ),
    );
    _schema.requireOperation(definition, 'read');
    final hierarchy = definition.hierarchy;
    if (hierarchy == null) {
      throw const ExtensionStoreException(
        'HIERARCHY_NOT_CONFIGURED',
        'This DocType has no declared hierarchy.',
      );
    }
    final parents = await _transactions.withDatabaseExecutor(
      (executor) => _loadHierarchyParents(executor, definition, scope),
    );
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
    if (_enforceLocalIdentity) {
      recordConditions.add(
        "authority_state = 'LOCAL_ONLY' AND pending_command_id IS NULL",
      );
    }
    final rows = await _transactions.withDatabaseExecutor(
      (executor) => executor.query(
        _recordsTable,
        where: recordConditions.join(' AND '),
        whereArgs: [
          moduleId,
          docTypeName,
          scope.organizationId,
          scope.companyId,
          scope.branchId,
        ],
      ),
    );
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
          _projectHierarchyRecord(decodeRecordRow(row), visibleFields),
    ]);
  }

  @override
  Future<List<LocalExtensionRecord>> listHierarchyParentCandidates({
    required String moduleId,
    required String docTypeName,
    required RecordScope scope,
    String? currentRecordId,
  }) async {
    _transactions.ensureOpen();
    await _identity.requireLocalPermission('platform.records.read');
    scope.validate();
    final definition = DocTypeDefinition.fromJson(
      await _transactions.withDatabaseExecutor(
        (executor) =>
            _schema.loadActiveDocType(executor, moduleId, docTypeName),
      ),
    );
    _schema.requireOperation(definition, 'read');
    final hierarchy = definition.hierarchy;
    if (hierarchy == null) {
      throw const ExtensionStoreException(
        'HIERARCHY_NOT_CONFIGURED',
        'This DocType has no declared hierarchy.',
      );
    }
    final parents = await _transactions.withDatabaseExecutor(
      (executor) => _loadHierarchyParents(executor, definition, scope),
    );
    _validateHierarchyGraph(parents, hierarchy);
    var candidateId = currentRecordId ?? _identityIds.newLocalIdentityId();
    while (currentRecordId == null && parents.containsKey(candidateId)) {
      candidateId = _identityIds.newLocalIdentityId();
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

  Future<void> _requireRowAccess(
    DatabaseExecutor executor, {
    required String moduleId,
    required String docTypeName,
    required String operation,
    required Map<String, dynamic> values,
  }) => _permissions?.requireRowAccess(
    executor,
    moduleId: moduleId,
    docTypeName: docTypeName,
    operation: operation,
    values: values,
  ) ?? Future<void>.value();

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

  @override
  Future<void> validateStoredHierarchyGraph(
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

  @override
  Future<void> validateExistingUniqueConstraints(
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
}

/// A calculated value is only observable when every ordinary input it may
/// reveal is readable under the effective per-record Host mask. Child row
/// bindings are covered by their containing table's mask.
void _requireCalculatedReadDependencies(
  DocTypeDefinition definition,
  Set<String>? readableFields,
) {
  if (readableFields == null) return;
  final byName = {for (final field in definition.fields) field.name: field};

  Set<String> directSources(FieldCalculationDefinition calculation) {
    if (calculation.type == 'multiply') {
      return {calculation.leftField!, calculation.rightField!};
    }
    if (calculation.type == 'sum') return {calculation.rowsField!};
    final result = <String>{};
    void collect(CalculationExpression node) {
      if (node.op == 'field') {
        result.add(node.name!);
      } else if (node.op == 'sum') {
        result.add(node.rowsField!);
      } else {
        if (node.left != null) collect(node.left!);
        if (node.right != null) collect(node.right!);
        for (final value in node.values) {
          collect(value);
        }
        if (node.condition != null) collect(node.condition!);
        if (node.thenExpression != null) collect(node.thenExpression!);
        if (node.elseExpression != null) collect(node.elseExpression!);
      }
    }

    collect(calculation.expression!);
    return result;
  }

  Set<String> exposedInputs(String name, Set<String> visiting) {
    if (!visiting.add(name)) return const {};
    final source = byName[name];
    final calculation = source?.calculation;
    if (calculation == null) return {name};
    final result = <String>{};
    for (final dependency in directSources(calculation)) {
      final dependencyField = byName[dependency];
      if (dependencyField?.calculation == null) {
        result.add(dependency);
      } else {
        result.addAll(exposedInputs(dependency, visiting));
      }
    }
    visiting.remove(name);
    return result;
  }

  for (final target in definition.fields.where(
    (field) => field.calculation != null && readableFields.contains(field.name),
  )) {
    final missing = exposedInputs(
      target.name,
      <String>{},
    ).where((name) => !readableFields.contains(name));
    if (missing.isNotEmpty) {
      throw const ExtensionStoreException(
        'PERMISSION_DENIED',
        'A calculated field cannot be returned unless its inputs are readable.',
      );
    }
  }
}
