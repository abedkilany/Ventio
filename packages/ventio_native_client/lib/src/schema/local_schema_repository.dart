import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:sqflite_common/sqlite_api.dart';
import 'package:ventio_core/ventio_core.dart';

import '../local_data/local_store_contracts.dart';
import '../identity/local_identity_repository.dart';
import 'schema_models.dart';


/// Owns declarative schema validation and migration-history persistence.
/// Record payload migration remains in the record-data owner and shares the
/// same caller-supplied executor/transaction.
class LocalSchemaRepository {
  const LocalSchemaRepository({
    required LocalStoreTransactionBoundary transactions,
    required LocalIdentityStorePort identity,
  }) : _transactions = transactions,
       _identity = identity;

  final LocalStoreTransactionBoundary _transactions;
  final LocalIdentityStorePort _identity;

  Future<List<LocalSchemaMigrationHistoryEntry>> listSchemaMigrationHistory(
    String moduleId,
    String docTypeName,
  ) async {
    _transactions.ensureOpen();
    _identity.requireLocalPermission('platform.extensions.read');
    final rows = await _transactions.withDatabaseExecutor(
      (database) => database.query(
        localSchemaMigrationHistoryTableName,
        where: 'module_id = ? AND doctype_name = ?',
        whereArgs: [moduleId, docTypeName],
        orderBy: 'from_version ASC',
      ),
    );
    return List.unmodifiable(rows.map(LocalSchemaMigrationHistoryEntry.fromRow));
  }

  void validateDefinition(DocTypeDefinition definition) {
    if (!isValidLocalDocTypeName(definition.name) ||
        definition.name.length > 80) {
      throw const ExtensionStoreException(
        'INVALID_DOCTYPE_NAME',
        'Use a DocType name beginning with a letter and containing letters, numbers or underscores.',
      );
    }
    if (definition.fields.length > 100) {
      throw const ExtensionStoreException(
        'TOO_MANY_FIELDS',
        'A DocType may contain at most 100 fields.',
      );
    }
    final permissionPrefix = localPermissionPrefix(definition.moduleId);
    if (definition.permissions.values.any(
      (permission) => !permission.startsWith('$permissionPrefix.'),
    )) {
      throw const ExtensionStoreException(
        'PERMISSION_NAMESPACE',
        'An extension can declare only permission names in its own namespace. A Host administrator grants permissions separately.',
      );
    }
    if (definition.fields.any(
      (field) => [field.readPermission, field.writePermission]
          .whereType<String>()
          .any((permission) => !permission.startsWith('$permissionPrefix.')),
    )) {
      throw const ExtensionStoreException(
        'PERMISSION_NAMESPACE',
        'An extension can declare field permissions only in its own namespace. A Host administrator grants them separately.',
      );
    }
    for (final field in definition.allFields) {
      if (!isValidLocalFieldName(field.name) || field.name.length > 80) {
        throw ExtensionStoreException(
          'INVALID_FIELD_NAME',
          'Invalid field name: ${field.name}',
        );
      }
      if (field.type == 'reference' &&
          !isValidLocalDocTypeName(field.referenceTo ?? '')) {
        throw ExtensionStoreException(
          'INVALID_RELATION',
          'Invalid referenced DocType for ${field.name}.',
        );
      }
    }
  }

  void validatePayload(
    DocTypeDefinition definition,
    Map<String, dynamic> values, {
    bool partial = false,
  }) {
    final normalized = definition.calculateValues(values, applyDefaults: false);
    final issues = definition.validatePayload(normalized, partial: partial);
    if (issues.isNotEmpty) {
      throw ExtensionStoreException('INVALID_RECORD', issues.join(', '));
    }
  }

  void validateNonDestructiveUpgrade(
    DocTypeDefinition previous,
    DocTypeDefinition next,
  ) {
    try {
      validateDocTypeUpgrade(previous, next);
    } on ContractError catch (error) {
      throw ExtensionStoreException(error.code, error.details);
    }
  }

  List<DocTypeMigration> migrationPath(
    DocTypeDefinition definition, {
    required int fromVersion,
    required int toVersion,
  }) {
    final path =
        definition.migrations
            .where(
              (migration) =>
                  migration.fromVersion >= fromVersion &&
                  migration.toVersion <= toVersion,
            )
            .toList()
          ..sort(
            (left, right) => left.fromVersion.compareTo(right.fromVersion),
          );
    var cursor = fromVersion;
    for (final migration in path) {
      if (migration.fromVersion != cursor) {
        throw const ExtensionStoreException(
          'INVALID_MIGRATION_CHAIN',
          'Migration path has a gap.',
        );
      }
      cursor = migration.toVersion;
    }
    if (cursor != toVersion) {
      if (path.isEmpty && toVersion == fromVersion + 1) {
        return [
          DocTypeMigration(
            fromVersion: fromVersion,
            toVersion: toVersion,
            steps: const [],
          ),
        ];
      }
      throw const ExtensionStoreException(
        'INVALID_MIGRATION_CHAIN',
        'Migration path does not reach the target schema version.',
      );
    }
    return path;
  }

  String migrationChecksum(DocTypeMigration migration) =>
      sha256.convert(utf8.encode(canonicalJson(migration.toJson()))).toString();

  Future<void> validateMigrationHistory(
    DatabaseExecutor executor, {
    required DocTypeDefinition definition,
    required int installedVersion,
    required int targetVersion,
  }) async {
    final rows = await executor.query(
      localSchemaMigrationHistoryTableName,
      where: 'module_id = ? AND doctype_name = ?',
      whereArgs: [definition.moduleId, definition.name],
      orderBy: 'from_version ASC',
    );
    for (final row in rows) {
      final from = row['from_version']! as int;
      final to = row['to_version']! as int;
      DocTypeMigration? declaration;
      for (final migration in definition.migrations) {
        if (migration.fromVersion == from && migration.toVersion == to) {
          declaration = migration;
          break;
        }
      }
      declaration ??= DocTypeMigration(
        fromVersion: from,
        toVersion: to,
        steps: const [],
      );
      if (migrationChecksum(declaration) != row['checksum']) {
        throw ExtensionStoreException(
          'MIGRATION_CHECKSUM_MISMATCH',
          'The declared migration $from → $to does not match the applied migration history.',
        );
      }
      if (from >= installedVersion && to <= targetVersion) {
        throw ExtensionStoreException(
          'MIGRATION_ALREADY_APPLIED',
          'Migration $from → $to already exists in history and cannot be applied again.',
        );
      }
    }
  }

  Future<void> recordSchemaMigrations(
    DatabaseExecutor executor, {
    required String moduleId,
    required String docTypeName,
    required List<DocTypeMigration> path,
    required Map<int, int> migratedCounts,
    required String appliedAtUtc,
  }) async {
    for (final migration in path) {
      await executor.insert(localSchemaMigrationHistoryTableName, {
        'module_id': moduleId,
        'doctype_name': docTypeName,
        'from_version': migration.fromVersion,
        'to_version': migration.toVersion,
        'checksum': migrationChecksum(migration),
        'record_count': migratedCounts[migration.fromVersion] ?? 0,
        'applied_at_utc': appliedAtUtc,
      });
    }
  }

}
