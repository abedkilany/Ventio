import 'dart:convert';

import 'package:sqflite_common/sqlite_api.dart';
import 'package:ventio_core/ventio_core.dart';

import '../identity/local_identity_repository.dart';
import '../local_data/local_store_contracts.dart';
import '../local_data/local_store_transaction.dart';
import '../schema/local_schema_repository.dart';
import 'local_record_field_permissions_repository.dart';

const localGridPreferencesTableName = 'local_grid_preferences';

final class LocalGridColumnPreference {
  const LocalGridColumnPreference({
    required this.fieldName,
    required this.widthLogicalPixels,
  });

  final String fieldName;
  final int widthLogicalPixels;
}

final class LocalGridPreferences {
  LocalGridPreferences(Iterable<LocalGridColumnPreference> columns)
    : columns = List.unmodifiable(columns);

  final List<LocalGridColumnPreference> columns;
}

/// Store-owned local grid layout persistence. Identity and field projection are
/// resolved from the active session and live S043 policy on every operation.
final class LocalGridPreferencesRepository {
  LocalGridPreferencesRepository({
    required this._transactions,
    required this._identity,
    required this._schema,
    required this._fieldPermissions,
    required this._enforceLocalIdentity,
  });

  static final Expando<LocalGridPreferencesRepository> _byStore =
      Expando<LocalGridPreferencesRepository>('local-grid-preferences');

  static void registerForStore(
    Object store,
    LocalGridPreferencesRepository repository,
  ) => _byStore[store] = repository;

  static LocalGridPreferencesRepository forStore(Object store) {
    final repository = _byStore[store];
    if (repository == null) {
      throw StateError('Local grid preferences unavailable.');
    }
    return repository;
  }

  final LocalStoreTransactionCoordinator _transactions;
  final LocalIdentityRepository _identity;
  final LocalSchemaRepository _schema;
  final LocalRecordFieldTransactionPermissionPort _fieldPermissions;
  final bool _enforceLocalIdentity;

  static Future<void> createTable(DatabaseExecutor executor) async {
    await executor.execute('''
      CREATE TABLE IF NOT EXISTS $localGridPreferencesTableName (
        user_id TEXT NOT NULL,
        module_id TEXT NOT NULL,
        doctype_name TEXT NOT NULL,
        child_table_field_name TEXT NOT NULL DEFAULT '',
        columns_json TEXT NOT NULL,
        PRIMARY KEY (user_id, module_id, doctype_name, child_table_field_name)
      )
    ''');
  }

  Future<LocalGridPreferences> read({
    required String moduleId,
    required String docTypeName,
    String? childTableFieldName,
  }) => _run(
    moduleId: moduleId,
    docTypeName: docTypeName,
    childTableFieldName: childTableFieldName,
    savedColumns: null,
    persist: false,
  );

  Future<LocalGridPreferences> save({
    required String moduleId,
    required String docTypeName,
    String? childTableFieldName,
    required List<String> orderedFieldNames,
    required Map<String, int> widthsByFieldName,
  }) async {
    final normalized = <Map<String, Object?>>[];
    final seen = <String>{};
    for (final name in orderedFieldNames) {
      if (name.isEmpty || !seen.add(name)) continue;
      normalized.add({
        'fieldName': name,
        'widthLogicalPixels': _clamp(widthsByFieldName[name] ?? 180),
      });
    }
    return _run(
      moduleId: moduleId,
      docTypeName: docTypeName,
      childTableFieldName: childTableFieldName,
      savedColumns: normalized,
      persist: true,
    );
  }

  Future<LocalGridPreferences> _run({
    required String moduleId,
    required String docTypeName,
    required String? childTableFieldName,
    required List<Map<String, Object?>>? savedColumns,
    required bool persist,
  }) async {
    _transactions.ensureOpen();
    if (!_enforceLocalIdentity) throw _unavailable();
    try {
      await _identity.requireLocalPermission('platform.records.read');
      return await _transactions.runRetryingWrite((transaction) async {
        await _identity.requireLocalPermissionWithin(
          transaction,
          'platform.records.read',
        );
        final session = _identity.authenticatedLocalSession;
        if (session == null) throw _unavailable();
        final definition = DocTypeDefinition.fromJson(
          await _schema.loadActiveDocType(transaction, moduleId, docTypeName),
        );
        if (!definition.operations.contains('read')) throw _unavailable();
        final List<FieldDefinition> schemaFields;
        if (childTableFieldName == null) {
          schemaFields = definition.fields;
        } else {
          FieldDefinition? tableField;
          for (final field in definition.fields) {
            if (field.name == childTableFieldName) tableField = field;
          }
          if (tableField?.type != 'table' || tableField?.childDocType == null) {
            throw _unavailable();
          }
          schemaFields = tableField!.childDocType!.fields;
        }
        final schemaFieldNames = <String>{
          for (final field in schemaFields)
            if (field.type != 'table' && field.childDocType == null) field.name,
        };
        final permissions = _fieldPermissions;
        final cache = permissions is LocalRecordFieldPermissionsRepository &&
                permissions.enableTransactionMetadataCache
            ? LocalRecordFieldMetadataCache(transaction)
            : null;
        late final List<FieldDefinition> fields;
        try {
          fields = await _effectiveFields(
            transaction,
            moduleId: moduleId,
            docTypeName: docTypeName,
            definition: definition,
            childTableFieldName: childTableFieldName,
            metadataCache: cache,
          );
        } finally {
          cache?.dispose();
        }
        if (!identical(session, _identity.authenticatedLocalSession)) {
          throw _unavailable();
        }
        final byName = {for (final field in fields) field.name: field};
        final storedRows = await transaction.query(
          localGridPreferencesTableName,
          columns: const ['columns_json'],
          where: '''user_id = ? AND module_id = ? AND doctype_name = ?
            AND child_table_field_name = ?''',
          whereArgs: [
            session.userId,
            moduleId,
            docTypeName,
            childTableFieldName ?? '',
          ],
          limit: 1,
        );
        final excludedFieldNames = <String>{
          if (storedRows.isNotEmpty)
            for (final row in _decodeRows(
              storedRows.single['columns_json'] as String,
            ))
              if (row['excluded'] == true && row['fieldName'] is String)
                row['fieldName']! as String,
        }..retainAll(schemaFieldNames);
        List<Map<String, Object?>> candidateRows;
        if (persist) {
          candidateRows = savedColumns ?? const [];
        } else if (storedRows.isNotEmpty) {
          candidateRows = _decodeRows(
            storedRows.single['columns_json'] as String,
          );
        } else {
          candidateRows = [
            for (final field in fields)
              {'fieldName': field.name, 'widthLogicalPixels': 180},
          ];
        }

        final projected = <LocalGridColumnPreference>[];
        final seen = <String>{};
        for (final row in candidateRows) {
          final name = row['fieldName'];
          if (name is String && row['excluded'] == true) {
            if (schemaFieldNames.contains(name)) excludedFieldNames.add(name);
            continue;
          }
          if (name is String &&
              schemaFieldNames.contains(name) &&
              !byName.containsKey(name)) {
            excludedFieldNames.add(name);
            continue;
          }
          if (name is! String || !byName.containsKey(name) || !seen.add(name)) {
            continue;
          }
          if (persist) excludedFieldNames.remove(name);
          final width = row['widthLogicalPixels'];
          projected.add(
            LocalGridColumnPreference(
              fieldName: name,
              widthLogicalPixels: _clamp(width is int ? width : 180),
            ),
          );
        }
        // New authorized fields enter a saved layout at the end in schema order.
        for (final field in fields) {
          if (!excludedFieldNames.contains(field.name) &&
              seen.add(field.name)) {
            projected.add(
              LocalGridColumnPreference(
                fieldName: field.name,
                widthLogicalPixels: 180,
              ),
            );
          }
        }
        if (persist) {
          final included = projected.map((column) => column.fieldName).toSet();
          excludedFieldNames.addAll(schemaFieldNames.difference(included));
        }
        final encoded = jsonEncode([
          for (final column in projected)
            {
              'fieldName': column.fieldName,
              'widthLogicalPixels': column.widthLogicalPixels,
            },
          for (final name in excludedFieldNames)
            {'fieldName': name, 'excluded': true},
        ]);
        // Preserve normalization writes, but do not replace an unchanged
        // preference row merely because a grid was opened.
        if (persist || (storedRows.isNotEmpty &&
            storedRows.single['columns_json'] != encoded)) {
          await transaction.insert(
            localGridPreferencesTableName,
            {
              'user_id': session.userId,
              'module_id': moduleId,
              'doctype_name': docTypeName,
              'child_table_field_name': childTableFieldName ?? '',
              'columns_json': encoded,
            },
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
        }
        if (!identical(session, _identity.authenticatedLocalSession)) {
          throw _unavailable();
        }
        return LocalGridPreferences(projected);
      });
    } on Object {
      throw _unavailable();
    }
  }

  Future<List<FieldDefinition>> _effectiveFields(
    DatabaseExecutor executor, {
    required String moduleId,
    required String docTypeName,
    required DocTypeDefinition definition,
    required String? childTableFieldName,
    LocalRecordFieldMetadataCache? metadataCache,
  }) async {
    final List<FieldDefinition> fields;
    final prefix = childTableFieldName;
    final permissions = _fieldPermissions;
    if (prefix == null && executor is Transaction &&
        permissions is LocalRecordFieldPermissionsRepository &&
        permissions.enableTransactionMetadataCache) {
      final scalarFields = definition.fields
          .where((field) => field.type != 'table' && field.childDocType == null)
          .toList(growable: false);
      try {
        final readable = await permissions.allowedFieldPathsWithin(
          executor,
          moduleId: moduleId,
          docTypeName: docTypeName,
          fieldPaths: scalarFields.map((field) => field.name),
          operation: 'read',
        );
        return scalarFields.where((field) => readable.contains(field.name))
            .toList(growable: false);
      } on Object {
        return const [];
      }
    }
    if (prefix == null) {
      fields = definition.fields
          .where((field) => field.type != 'table' && field.childDocType == null)
          .toList(growable: false);
    } else {
      FieldDefinition? tableField;
      for (final field in definition.fields) {
        if (field.name == prefix) tableField = field;
      }
      if (tableField?.type != 'table' || tableField?.childDocType == null) {
        throw _unavailable();
      }
      if (!await _fieldPermissions.allowsFieldWithin(
        executor,
        moduleId: moduleId,
        docTypeName: docTypeName,
        fieldPath: prefix,
        operation: 'read',
        metadataCache: metadataCache,
      )) {
        throw _unavailable();
      }
      fields = tableField!.childDocType!.fields;
    }
    final readable = <FieldDefinition>[];
    for (final field in fields) {
      final path = prefix == null ? field.name : '$prefix.${field.name}';
      try {
        if (await _fieldPermissions.allowsFieldWithin(
          executor,
          moduleId: moduleId,
          docTypeName: docTypeName,
          fieldPath: path,
          operation: 'read',
          metadataCache: metadataCache,
        )) {
          readable.add(field);
        }
      } on Object {
        // A policy/session failure is fail closed for this entire projection.
        return const [];
      }
    }
    return readable;
  }

  List<Map<String, Object?>> _decodeRows(String raw) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return [
        for (final item in decoded)
          if (item is Map) Map<String, Object?>.from(item),
      ];
    } on Object {
      return const [];
    }
  }

  static int _clamp(int value) => value.clamp(80, 600).toInt();

  ExtensionStoreException _unavailable() => const ExtensionStoreException(
    'LOCAL_GRID_PREFERENCES_UNAVAILABLE',
    'Local grid preferences are unavailable for the current session.',
  );
}
