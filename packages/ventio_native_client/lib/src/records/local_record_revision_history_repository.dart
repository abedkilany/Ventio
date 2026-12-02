import 'dart:convert';

import 'package:sqflite_common/sqlite_api.dart';
import 'package:ventio_core/ventio_core.dart';

import '../identity/local_identity_repository.dart';
import '../local_data/local_store_contracts.dart';
import '../schema/schema_models.dart';
import 'local_record_field_permissions_repository.dart';
import 'local_record_models.dart';
import 'local_record_permissions_repository.dart';

const localRecordRevisionHistoryTableName =
    'local_record_revision_history';

final class LocalRecordRevisionChange {
  LocalRecordRevisionChange({
    required this.fieldPath,
    required this.beforeValue,
    required this.afterValue,
  });

  final String fieldPath;
  final Object? beforeValue;
  final Object? afterValue;

  Map<String, Object?> toJson() => {
    'fieldPath': fieldPath,
    'beforeValue': beforeValue,
    'afterValue': afterValue,
  };

  factory LocalRecordRevisionChange.fromJson(Map<String, dynamic> json) =>
      LocalRecordRevisionChange(
        fieldPath: json['fieldPath'] as String,
        beforeValue: json['beforeValue'],
        afterValue: json['afterValue'],
      );
}

final class LocalRecordRevisionHistoryEntry {
  LocalRecordRevisionHistoryEntry({
    required this.sequence,
    required this.revisionId,
    required this.occurredAtUtc,
    required this.actorUserId,
    required this.reason,
    required this.previousRevision,
    required this.currentRevision,
    required Iterable<LocalRecordRevisionChange> changes,
  }) : changes = List.unmodifiable(changes);

  final int sequence;
  final String revisionId;
  final DateTime occurredAtUtc;
  final String? actorUserId;
  final String reason;
  final int? previousRevision;
  final int? currentRevision;
  final List<LocalRecordRevisionChange> changes;
}

abstract interface class LocalRecordRevisionHistoryPort {
  Future<void> appendRevision(
    Transaction transaction, {
    required String moduleId,
    required String docTypeName,
    required String recordId,
    required String reason,
    required int? previousRevision,
    required int? currentRevision,
    required Map<String, dynamic>? beforeValues,
    required Map<String, dynamic>? afterValues,
    required DocTypeDefinition definition,
    required String revisionId,
    required DateTime occurredAtUtc,
  });
}

/// Persists one typed value-diff revision inside the record mutation
/// transaction and projects history using the current S041/S042/S043 session.
final class LocalRecordRevisionHistoryRepository
    implements LocalRecordRevisionHistoryPort {
  LocalRecordRevisionHistoryRepository({
    required LocalStoreTransactionBoundary transactions,
    required LocalOperationAuthorizationPort identity,
    required LocalSchemaReadPort schema,
    required LocalRecordPermissionsRepository rowPermissions,
    required LocalRecordFieldTransactionPermissionPort fieldPermissions,
  }) : _transactions = transactions,
       _identity = identity,
       _schema = schema,
       _rowPermissions = rowPermissions,
       _fieldPermissions = fieldPermissions;

  static final Expando<LocalRecordRevisionHistoryRepository> _byStore =
      Expando<LocalRecordRevisionHistoryRepository>(
        'local-record-revision-history-repository',
      );

  static void registerForStore(
    Object store,
    LocalRecordRevisionHistoryRepository repository,
  ) => _byStore[store] = repository;

  static LocalRecordRevisionHistoryRepository forStore(Object store) {
    final repository = _byStore[store];
    if (repository == null) throw StateError('Local history is unavailable.');
    return repository;
  }

  final LocalStoreTransactionBoundary _transactions;
  final LocalOperationAuthorizationPort _identity;
  final LocalSchemaReadPort _schema;
  final LocalRecordPermissionsRepository _rowPermissions;
  final LocalRecordFieldTransactionPermissionPort _fieldPermissions;

  static Future<void> createTable(DatabaseExecutor executor) async {
    await executor.execute('''
      CREATE TABLE IF NOT EXISTS $localRecordRevisionHistoryTableName (
        sequence INTEGER PRIMARY KEY AUTOINCREMENT,
        revision_id TEXT NOT NULL UNIQUE,
        record_id TEXT NOT NULL,
        module_id TEXT NOT NULL,
        doctype_name TEXT NOT NULL,
        occurred_at_utc TEXT NOT NULL,
        actor_user_id TEXT,
        reason TEXT NOT NULL CHECK (reason IN
          ('record.create', 'record.update', 'record.delete')),
        previous_revision INTEGER,
        current_revision INTEGER,
        changes_json TEXT NOT NULL
      )
    ''');
    await executor.execute('''
      CREATE INDEX IF NOT EXISTS local_record_revision_history_record
      ON $localRecordRevisionHistoryTableName
        (module_id, doctype_name, record_id, sequence DESC)
    ''');
    await executor.execute('''
      CREATE INDEX IF NOT EXISTS local_record_revision_history_age
      ON $localRecordRevisionHistoryTableName (occurred_at_utc, sequence)
    ''');
  }

  @override
  Future<void> appendRevision(
    Transaction transaction, {
    required String moduleId,
    required String docTypeName,
    required String recordId,
    required String reason,
    required int? previousRevision,
    required int? currentRevision,
    required Map<String, dynamic>? beforeValues,
    required Map<String, dynamic>? afterValues,
    required DocTypeDefinition definition,
    required String revisionId,
    required DateTime occurredAtUtc,
  }) async {
    if (!const {'record.create', 'record.update', 'record.delete'}
        .contains(reason)) {
      throw ArgumentError.value(reason, 'reason');
    }
    final changes = <LocalRecordRevisionChange>[];
    _diffFields(
      definition.fields,
      beforeValues ?? const {},
      afterValues ?? const {},
      '',
      changes,
    );
    await transaction.insert(
      localRecordRevisionHistoryTableName,
      {
        'revision_id': revisionId,
        'record_id': recordId,
        'module_id': moduleId,
        'doctype_name': docTypeName,
        'occurred_at_utc': occurredAtUtc.toUtc().toIso8601String(),
        'actor_user_id': _identity.authenticatedLocalSession?.userId,
        'reason': reason,
        'previous_revision': previousRevision,
        'current_revision': currentRevision,
        'changes_json': jsonEncode(
          changes.map((change) => change.toJson()).toList(),
        ),
      },
      conflictAlgorithm: ConflictAlgorithm.abort,
    );
    await _prune(
      transaction,
      moduleId: moduleId,
      docTypeName: docTypeName,
      recordId: recordId,
      now: occurredAtUtc.toUtc(),
    );
  }

  Future<List<LocalRecordRevisionHistoryEntry>> readHistory({
    required String moduleId,
    required String docTypeName,
    required String recordId,
    int limit = 100,
  }) async {
    try {
      _transactions.ensureOpen();
    } on Object {
      throw _unavailable();
    }
    final boundedLimit = limit.clamp(1, 100).toInt();
    try {
      await _identity.requireLocalPermission('platform.records.read');
    } on Object {
      throw _unavailable();
    }
    try {
      return await _transactions.withDatabaseExecutor((executor) async {
        try {
          await _identity.requireLocalPermissionWithin(
            executor,
            'platform.records.read',
          );
        } on Object {
          throw _unavailable();
        }
        final DocTypeDefinition definition;
        try {
          definition = DocTypeDefinition.fromJson(
            await _schema.loadActiveDocType(executor, moduleId, docTypeName),
          );
          _schema.requireOperation(definition, 'read');
        } on Object {
          throw _unavailable();
        }
        final recordRows = await executor.query(
          localRecordsTableName,
          columns: const [
            'data_json',
            'authority_state',
            'pending_command_id',
          ],
          where: 'record_id=? AND module_id=? AND doctype_name=?',
          whereArgs: [recordId, moduleId, docTypeName],
          limit: 1,
        );
        if (recordRows.isEmpty) throw _unavailable();
        if (recordRows.single['authority_state'] != 'LOCAL_ONLY' ||
            recordRows.single['pending_command_id'] != null) {
          throw _unavailable();
        }
        final recordValues = _decodeMap(recordRows.single['data_json']);
        try {
          await _rowPermissions.requireRowAccess(
            executor,
            moduleId: moduleId,
            docTypeName: docTypeName,
            operation: 'read',
            values: recordValues,
          );
        } on Object {
          throw _unavailable();
        }
        final rows = await executor.query(
          localRecordRevisionHistoryTableName,
          where: 'module_id=? AND doctype_name=? AND record_id=?',
          whereArgs: [moduleId, docTypeName, recordId],
          orderBy: 'occurred_at_utc DESC, sequence DESC',
          limit: boundedLimit,
        );
        final result = <LocalRecordRevisionHistoryEntry>[];
        for (final row in rows) {
          final storedChanges = jsonDecode(row['changes_json']! as String);
          if (storedChanges is! List) throw _unavailable();
          final visibleChanges = <LocalRecordRevisionChange>[];
          for (final rawChange in storedChanges) {
            if (rawChange is! Map) throw _unavailable();
            final change = LocalRecordRevisionChange.fromJson(
              Map<String, dynamic>.from(rawChange),
            );
            bool allowed;
            try {
              allowed = await _isFieldPathReadable(
                executor,
                moduleId: moduleId,
                docTypeName: docTypeName,
                fieldPath: change.fieldPath,
              );
            } on Object {
              allowed = false;
            }
            if (allowed) visibleChanges.add(change);
          }
          result.add(
            LocalRecordRevisionHistoryEntry(
              sequence: row['sequence']! as int,
              revisionId: row['revision_id']! as String,
              occurredAtUtc: DateTime.parse(
                row['occurred_at_utc']! as String,
              ).toUtc(),
              actorUserId: row['actor_user_id'] as String?,
              reason: row['reason']! as String,
              previousRevision: row['previous_revision'] as int?,
              currentRevision: row['current_revision'] as int?,
              changes: visibleChanges,
            ),
          );
        }
        return List.unmodifiable(result);
      });
    } on Object {
      throw _unavailable();
    }
  }

  Future<bool> _isFieldPathReadable(
    DatabaseExecutor executor, {
    required String moduleId,
    required String docTypeName,
    required String fieldPath,
  }) async {
    final segments = fieldPath.split('.');
    for (var index = 0; index < segments.length; index++) {
      final prefix = segments.take(index + 1).join('.');
      if (!await _fieldPermissions.allowsFieldWithin(
        executor,
        moduleId: moduleId,
        docTypeName: docTypeName,
        fieldPath: prefix,
        operation: 'read',
      )) {
        return false;
      }
    }
    return true;
  }

  Future<void> _prune(
    DatabaseExecutor executor, {
    required String moduleId,
    required String docTypeName,
    required String recordId,
    required DateTime now,
  }) async {
    final cutoff = now.subtract(const Duration(days: 365)).toIso8601String();
    await executor.delete(
      localRecordRevisionHistoryTableName,
      where: 'occurred_at_utc < ?',
      whereArgs: [cutoff],
    );
    await executor.execute('''
      DELETE FROM $localRecordRevisionHistoryTableName
      WHERE module_id = ? AND doctype_name = ? AND record_id = ?
        AND sequence NOT IN (
          SELECT sequence FROM $localRecordRevisionHistoryTableName
          WHERE module_id = ? AND doctype_name = ? AND record_id = ?
          ORDER BY occurred_at_utc DESC, sequence DESC LIMIT 100
        )
    ''', [moduleId, docTypeName, recordId, moduleId, docTypeName, recordId]);
    await executor.execute('''
      DELETE FROM $localRecordRevisionHistoryTableName
      WHERE sequence NOT IN (
        SELECT sequence FROM $localRecordRevisionHistoryTableName
        ORDER BY occurred_at_utc DESC, sequence DESC LIMIT 10000
      )
    ''');
  }

  static void _diffFields(
    List<FieldDefinition> fields,
    Map<String, dynamic> before,
    Map<String, dynamic> after,
    String prefix,
    List<LocalRecordRevisionChange> output, [
    List<String> rowIds = const [],
  ]) {
    for (final field in fields) {
      if (field.name == childRowIdentityKey) continue;
      final path = prefix.isEmpty ? field.name : '$prefix.${field.name}';
      final oldValue = before[field.name];
      final newValue = after[field.name];
      if (field.childDocType == null) {
        if (canonicalJson(oldValue) != canonicalJson(newValue)) {
          output.add(LocalRecordRevisionChange(
            fieldPath: path,
            beforeValue: _withRowIds(oldValue, rowIds),
            afterValue: _withRowIds(newValue, rowIds),
          ));
        }
        continue;
      }
      final priorRows = oldValue is List ? oldValue : const [];
      final nextRows = newValue is List ? newValue : const [];
      final priorById = <String, Map<String, dynamic>>{};
      final nextById = <String, Map<String, dynamic>>{};
      for (final raw in priorRows) {
        if (raw is Map && raw[childRowIdentityKey] is String) {
          priorById[raw[childRowIdentityKey] as String] =
              Map<String, dynamic>.from(raw);
        }
      }
      for (final raw in nextRows) {
        if (raw is Map && raw[childRowIdentityKey] is String) {
          nextById[raw[childRowIdentityKey] as String] =
              Map<String, dynamic>.from(raw);
        }
      }
      final priorOrder = priorRows
          .map((raw) => raw is Map ? raw[childRowIdentityKey] : null)
          .whereType<String>()
          .toList(growable: false);
      final nextOrder = nextRows
          .map((raw) => raw is Map ? raw[childRowIdentityKey] : null)
          .whereType<String>()
          .toList(growable: false);
      if (canonicalJson(priorOrder) != canonicalJson(nextOrder)) {
        output.add(
          LocalRecordRevisionChange(
            fieldPath: path,
            beforeValue: {'rowIds': priorOrder},
            afterValue: {'rowIds': nextOrder},
          ),
        );
      }
      final identities = {...priorById.keys, ...nextById.keys}.toList()..sort();
      for (final identity in identities) {
        final prior = priorById[identity];
        final next = nextById[identity];
        if (prior == null || next == null) {
          output.add(LocalRecordRevisionChange(
            fieldPath: path,
            beforeValue: prior == null
                ? null
                : {'rowIds': [...rowIds, identity]},
            afterValue: next == null
                ? null
                : {'rowIds': [...rowIds, identity]},
          ));
        }
        _diffFields(
          field.childDocType!.fields,
          prior ?? const {},
          next ?? const {},
          path,
          output,
          [...rowIds, identity],
        );
      }
      if (priorById.isEmpty && nextById.isEmpty &&
          canonicalJson(priorRows) != canonicalJson(nextRows)) {
        output.add(LocalRecordRevisionChange(
          fieldPath: path,
          beforeValue: {'rowCount': priorRows.length},
          afterValue: {'rowCount': nextRows.length},
        ));
      }
    }
  }

  static Object? _withRowIds(Object? value, List<String> rowIds) =>
      rowIds.isEmpty ? value : {'rowIds': rowIds, 'value': value};

  static Map<String, dynamic> _decodeMap(Object? raw) {
    final decoded = jsonDecode(raw! as String);
    if (decoded is! Map) throw _unavailable();
    return Map<String, dynamic>.from(decoded);
  }

  static ExtensionStoreException _unavailable() =>
      const ExtensionStoreException(
        'LOCAL_RECORD_PERMISSION_DENIED',
        'The record is not available.',
      );
}
