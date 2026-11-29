import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common/sqlite_api.dart';
import 'package:ventio_core/ventio_core.dart';

import 'local_customization_package.dart';
import '../platform/backup/local_workspace_backup_service.dart';

part 'parts/extension_store_models.part.dart';
part 'parts/extension_store_validation.part.dart';
part 'parts/extension_store_constraints.part.dart';
part 'parts/extension_store_relationships.part.dart';
part 'parts/local_numbering.part.dart';

const _extensionsTable = 'local_extensions';
const _docTypesTable = 'local_extension_doctypes';
const _customFieldsJsonColumn = 'custom_fields_json';
const _recordsTable = 'local_extension_records';
const _hostProfileTable = 'local_host_profile';
const _hostRecordDenialsTable = 'local_host_record_read_denials';
const _hostFieldPermissionsTable = 'local_host_field_permissions';
const _localWorkspaceTable = 'local_workspace';
const _localUsersTable = 'local_users';
const _localNumberingTable = 'local_numbering_counters';
const _schemaMigrationHistoryTable = 'local_schema_migration_history';
const _extensionVersionsTable = 'local_extension_versions';
const _updateRecoveryTable = 'local_extension_update_recovery_points';
const _customizationsTable = 'local_extension_customizations';
const _maxHierarchyNodes = 10000;

class LocalWorkspaceInfo {
  const LocalWorkspaceInfo({
    required this.workspaceId,
    required this.workspaceName,
    required this.ownerUserId,
    required this.ownerUsername,
    required this.ownerDisplayName,
    required this.createdAtUtc,
  });

  final String workspaceId;
  final String workspaceName;
  final String ownerUserId;
  final String ownerUsername;
  final String ownerDisplayName;
  final DateTime createdAtUtc;
}

/// Read-only preview of a DocType schema change and its local data impact.
class LocalSchemaChangePreview {
  const LocalSchemaChangePreview({
    required this.currentVersion,
    required this.nextVersion,
    required this.recordCount,
    required this.changedRecordCount,
    required this.addedFields,
    required this.renamedFields,
    required this.removedFields,
    required this.typeChanges,
    required this.constraintChanges,
    required this.blockingReasons,
  });

  final int? currentVersion;
  final int nextVersion;
  final int recordCount;
  final int changedRecordCount;
  final List<String> addedFields;
  final List<String> renamedFields;
  final List<String> removedFields;
  final List<String> typeChanges;
  final List<String> constraintChanges;
  final List<String> blockingReasons;

  bool get hasChanges =>
      addedFields.isNotEmpty ||
      renamedFields.isNotEmpty ||
      removedFields.isNotEmpty ||
      typeChanges.isNotEmpty ||
      constraintChanges.isNotEmpty ||
      changedRecordCount > 0;

  bool get canApply => blockingReasons.isEmpty;
}

class LocalPackageUpdatePreview {
  const LocalPackageUpdatePreview({
    required this.moduleId,
    required this.installedVersion,
    required this.packageVersion,
    required this.dependencies,
    required this.schemaChanges,
    required this.blockingReasons,
  });

  final String moduleId;
  final String? installedVersion;
  final String packageVersion;
  final LocalDependencyPreview dependencies;
  final Map<String, LocalSchemaChangePreview> schemaChanges;
  final List<String> blockingReasons;

  bool get canInstall => blockingReasons.isEmpty && dependencies.canActivate;
  bool get isUpdate => installedVersion != null;
}

class LocalExtensionUpdateRecoveryPoint {
  const LocalExtensionUpdateRecoveryPoint({
    required this.recoveryId,
    required this.moduleId,
    required this.fromVersion,
    required this.toVersion,
    required this.contentSha256,
    required this.snapshot,
    required this.createdAtUtc,
  });

  final String recoveryId;
  final String moduleId;
  final String fromVersion;
  final String toVersion;
  final String contentSha256;
  final Map<String, dynamic> snapshot;
  final DateTime createdAtUtc;
}

/// Read-only decision for rolling back one committed local application update.
class LocalExtensionRollbackPreview {
  const LocalExtensionRollbackPreview({
    required this.recoveryPoint,
    required this.canRollback,
    required this.hasWritesSinceUpdate,
    required this.blockingReasons,
  });

  final LocalExtensionUpdateRecoveryPoint recoveryPoint;
  final bool canRollback;
  final bool hasWritesSinceUpdate;
  final List<String> blockingReasons;
}

/// Impact summary shared by disable, uninstall and explicit purge flows.
class LocalExtensionRemovalImpact {
  const LocalExtensionRemovalImpact({
    required this.moduleId,
    required this.version,
    required this.state,
    required this.recordCount,
    required this.schemaHistoryCount,
    required this.recoveryPointCount,
    required this.releasedVersionCount,
    required this.dependentModuleIds,
  });

  final String moduleId;
  final String version;
  final ExtensionState state;
  final int recordCount;
  final int schemaHistoryCount;
  final int recoveryPointCount;
  final int releasedVersionCount;
  final List<String> dependentModuleIds;

  bool get hasDependents => dependentModuleIds.isNotEmpty;
}

class LocalSchemaMigrationHistoryEntry {
  const LocalSchemaMigrationHistoryEntry({
    required this.moduleId,
    required this.docTypeName,
    required this.fromVersion,
    required this.toVersion,
    required this.checksum,
    required this.recordCount,
    required this.appliedAtUtc,
  });

  final String moduleId;
  final String docTypeName;
  final int fromVersion;
  final int toVersion;
  final String checksum;
  final int recordCount;
  final DateTime appliedAtUtc;

  factory LocalSchemaMigrationHistoryEntry.fromRow(Map<String, Object?> row) =>
      LocalSchemaMigrationHistoryEntry(
        moduleId: row['module_id']! as String,
        docTypeName: row['doctype_name']! as String,
        fromVersion: row['from_version']! as int,
        toVersion: row['to_version']! as int,
        checksum: row['checksum']! as String,
        recordCount: row['record_count']! as int,
        appliedAtUtc: DateTime.parse(row['applied_at_utc']! as String),
      );
}

/// Immutable, locally released declarative extension snapshot.
class LocalExtensionRelease {
  const LocalExtensionRelease({
    required this.moduleId,
    required this.version,
    required this.contentSha256,
    required this.snapshotJson,
    required this.releasedAtUtc,
  });

  final String moduleId;
  final String version;
  final String contentSha256;
  final Map<String, dynamic> snapshotJson;
  final DateTime releasedAtUtc;

  String get releaseId => '$moduleId@$version';
}

/// One actionable problem found while resolving a local dependency graph.
class LocalDependencyIssue {
  const LocalDependencyIssue({
    required this.code,
    required this.moduleId,
    required this.message,
    required this.path,
  });

  final String code;
  final String moduleId;
  final String message;
  final List<String> path;
}

/// Read-only resolution of dependencies needed to activate one extension.
class LocalDependencyPreview {
  const LocalDependencyPreview({
    required this.rootModuleId,
    required this.activationOrder,
    required this.issues,
  });

  final String rootModuleId;
  final List<String> activationOrder;
  final List<LocalDependencyIssue> issues;

  bool get canActivate => issues.isEmpty;
}

/// In-memory owner session. The private store token prevents a session from
/// one open database handle authorizing another handle.
class LocalWorkspaceSession {
  const LocalWorkspaceSession._({
    required this.workspaceId,
    required this.userId,
    required this.displayName,
    required this.permissions,
    required this._token,
  });

  final String workspaceId;
  final String userId;
  final String displayName;
  final Set<String> permissions;
  final Object _token;
}

String _newLocalIdentityId() {
  final random = Random.secure();
  final bytes = List<int>.generate(16, (_) => random.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  final hex = bytes
      .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
      .join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
      '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
}

LocalExtensionRelease _localExtensionReleaseFromRow(Map<String, Object?> row) {
  try {
    final moduleId = row['module_id']! as String;
    final version = row['version']! as String;
    semverParts(version);
    final source = jsonDecode(row['snapshot_json']! as String);
    if (source is! Map) {
      throw const FormatException('Release snapshot must be an object.');
    }
    final snapshot = Map<String, dynamic>.from(source);
    final digest = sha256
        .convert(utf8.encode(canonicalJson(snapshot)))
        .toString();
    if (digest != row['content_sha256']! as String) {
      throw const FormatException('Release snapshot digest is invalid.');
    }
    final bundle = ExtensionBundle.fromJson(snapshot);
    if (bundle.moduleId != moduleId || bundle.version != version) {
      throw const FormatException('Release identity does not match snapshot.');
    }
    return LocalExtensionRelease(
      moduleId: moduleId,
      version: version,
      contentSha256: digest,
      snapshotJson: immutableJson(snapshot) as Map<String, dynamic>,
      releasedAtUtc: DateTime.parse(row['released_at_utc']! as String),
    );
  } on Object {
    throw const ExtensionStoreException(
      'RELEASE_INTEGRITY_FAILURE',
      'A stored extension release failed its integrity checks.',
    );
  }
}

final Map<String, Future<void>> _localDatabaseWriteQueues = {};

String _localDatabaseWriteQueueKey(String path, Database database) {
  if (path == ':memory:') return '$path:${identityHashCode(database)}';
  final absolutePath = p.normalize(p.absolute(path));
  return Platform.isWindows ? absolutePath.toLowerCase() : absolutePath;
}

Future<T> _withLocalDatabaseWriteQueue<T>(
  String databaseKey,
  Future<T> Function() action,
) async {
  final previous =
      _localDatabaseWriteQueues[databaseKey] ?? Future<void>.value();
  final release = Completer<void>();
  final queued = release.future;
  _localDatabaseWriteQueues[databaseKey] = queued;
  try {
    await previous;
    return await action();
  } finally {
    release.complete();
    if (identical(_localDatabaseWriteQueues[databaseKey], queued)) {
      _localDatabaseWriteQueues.remove(databaseKey);
    }
  }
}

/// Durable device-local extension drafts, schemas and provisional records.
/// This store deliberately has no Host transport or approval authority.
class LocalExtensionStore {
  LocalExtensionStore._(
    this._database,
    this._factory,
    this._clock,
    this.platformApiVersion,
    this.enforceLocalIdentity,
    this._writeQueueKey,
  );

  final Database _database;
  final DatabaseFactory _factory;
  final String _writeQueueKey;
  final DateTime Function() _clock;
  final String platformApiVersion;
  final bool enforceLocalIdentity;
  final Object _sessionToken = Object();
  LocalWorkspaceSession? _localSession;
  bool _closed = false;

  static Future<LocalExtensionStore> open({
    required DatabaseFactory factory,
    required String path,
    DateTime Function()? clock,
    String platformApiVersion = currentPlatformApiVersion,
    bool enforceLocalIdentity = false,
    bool singleInstance = true,
  }) async {
    semverParts(platformApiVersion);
    final database = await factory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 25,
        singleInstance: singleInstance,
        onConfigure: (database) async {
          await database.execute('PRAGMA foreign_keys = ON');
          await database.rawQuery('PRAGMA journal_mode = WAL');
          await database.execute('PRAGMA synchronous = FULL');
          await database.execute('PRAGMA busy_timeout = 5000');
        },
        onCreate: (database, version) async {
          await _createHostSetupDraftTable(database);
          await _createLocalIdentityTables(database);
          await _createLocalNumberingTable(database);
          await _createSchemaMigrationHistoryTable(database);
          await database.execute('''
            CREATE TABLE $_extensionsTable (
              module_id TEXT PRIMARY KEY NOT NULL,
              display_name TEXT NOT NULL,
              description TEXT NOT NULL,
              version TEXT NOT NULL,
              dependencies_json TEXT NOT NULL DEFAULT '{}',
              reports_json TEXT NOT NULL DEFAULT '[]',
              print_formats_json TEXT NOT NULL DEFAULT '[]',
              installed_bundle_json TEXT,
              installation_state TEXT NOT NULL DEFAULT 'INSTALLED'
                CHECK (installation_state IN ('INSTALLED', 'UNINSTALLED')),
              state TEXT NOT NULL CHECK (state IN ('DRAFT', 'ACTIVE_LOCAL', 'DISABLED_LOCAL')),
              created_at_utc TEXT NOT NULL,
              updated_at_utc TEXT NOT NULL
            )
          ''');
          await _createExtensionVersionsTable(database);
          await _createUpdateRecoveryTable(database);
          await _createCustomizationsTable(database);
          await database.execute('''
            CREATE TABLE $_docTypesTable (
              module_id TEXT NOT NULL,
              doctype_name TEXT NOT NULL,
              schema_version INTEGER NOT NULL CHECK (schema_version > 0),
              metadata_json TEXT NOT NULL,
              custom_fields_json TEXT NOT NULL DEFAULT '[]',
              PRIMARY KEY (module_id, doctype_name),
              FOREIGN KEY (module_id) REFERENCES $_extensionsTable(module_id)
                ON DELETE CASCADE
            )
          ''');
          await database.execute('''
            CREATE TABLE $_recordsTable (
              record_id TEXT PRIMARY KEY NOT NULL,
              module_id TEXT NOT NULL,
              doctype_name TEXT NOT NULL,
              organization_id TEXT NOT NULL,
              company_id TEXT NOT NULL,
              branch_id TEXT NOT NULL,
              data_json TEXT NOT NULL,
              schema_version INTEGER NOT NULL CHECK (schema_version > 0),
              revision INTEGER NOT NULL CHECK (revision > 0),
              sync_state TEXT NOT NULL DEFAULT 'LOCAL_ONLY'
                CHECK (sync_state = 'LOCAL_ONLY'),
              host_revision INTEGER CHECK (host_revision IS NULL OR host_revision > 0),
              pending_command_id TEXT,
              authority_state TEXT NOT NULL DEFAULT 'LOCAL_ONLY'
                CHECK (authority_state IN ('LOCAL_ONLY', 'PENDING', 'HOST_ACCEPTED', 'CONFLICT', 'REJECTED')),
              document_status INTEGER NOT NULL DEFAULT 0
                CHECK (document_status IN (0, 1, 2)),
              is_deleted INTEGER NOT NULL DEFAULT 0 CHECK (is_deleted IN (0, 1)),
              conflict_revision INTEGER
                CHECK (conflict_revision IS NULL OR conflict_revision > 0),
              conflict_data_json TEXT,
              readable_fields_json TEXT,
              writable_fields_json TEXT,
              creatable_fields_json TEXT,
              created_at_utc TEXT NOT NULL,
              updated_at_utc TEXT NOT NULL,
              FOREIGN KEY (module_id, doctype_name)
                REFERENCES $_docTypesTable(module_id, doctype_name)
                ON DELETE RESTRICT
            )
          ''');
          await database.execute('''
            CREATE INDEX local_extension_records_scope
            ON $_recordsTable(module_id, doctype_name, organization_id, company_id,
              branch_id, updated_at_utc DESC)
          ''');
          await _createRelationshipLinksTable(database);
          await database.execute('''
            CREATE TABLE $_hostProfileTable (
              singleton INTEGER PRIMARY KEY CHECK (singleton = 1),
              endpoint TEXT NOT NULL,
              tenant_id TEXT NOT NULL,
              company_id TEXT NOT NULL,
              branch_id TEXT NOT NULL,
              actor_id TEXT,
              device_id TEXT,
              updated_at_utc TEXT NOT NULL
            )
          ''');
          await database.execute('''
            CREATE TABLE $_hostRecordDenialsTable (
              endpoint TEXT NOT NULL,
              tenant_id TEXT NOT NULL,
              company_id TEXT NOT NULL,
              branch_id TEXT NOT NULL,
              actor_id TEXT NOT NULL,
              device_id TEXT NOT NULL,
              module_id TEXT NOT NULL,
              reason_code TEXT NOT NULL,
              updated_at_utc TEXT NOT NULL,
              PRIMARY KEY (
                endpoint, tenant_id, company_id, branch_id, actor_id,
                device_id, module_id
              ),
              FOREIGN KEY (module_id) REFERENCES $_extensionsTable(module_id)
                ON DELETE CASCADE
            )
          ''');
          await database.execute('''
            CREATE TABLE $_hostFieldPermissionsTable (
              endpoint TEXT NOT NULL,
              tenant_id TEXT NOT NULL,
              company_id TEXT NOT NULL,
              branch_id TEXT NOT NULL,
              actor_id TEXT NOT NULL,
              device_id TEXT NOT NULL,
              module_id TEXT NOT NULL,
              doctype_name TEXT NOT NULL,
              readable_fields_json TEXT NOT NULL,
              writable_fields_json TEXT NOT NULL,
              creatable_fields_json TEXT NOT NULL,
              updated_at_utc TEXT NOT NULL,
              PRIMARY KEY (
                endpoint, tenant_id, company_id, branch_id, actor_id,
                device_id, module_id, doctype_name
              ),
              FOREIGN KEY (module_id) REFERENCES $_extensionsTable(module_id)
                ON DELETE CASCADE
            )
          ''');
        },
        onUpgrade: (database, oldVersion, newVersion) async {
          if (oldVersion < 14) {
            await _createHostSetupDraftTable(database);
          }
          if (oldVersion < 2) {
            await database.execute('''
              ALTER TABLE $_extensionsTable
              ADD COLUMN dependencies_json TEXT NOT NULL DEFAULT '{}'
            ''');
          }
          if (oldVersion < 3) {
            await database.execute('''
              CREATE TABLE $_hostProfileTable (
                singleton INTEGER PRIMARY KEY CHECK (singleton = 1),
                endpoint TEXT NOT NULL,
                tenant_id TEXT NOT NULL,
                company_id TEXT NOT NULL,
                branch_id TEXT NOT NULL,
                actor_id TEXT,
                device_id TEXT,
                updated_at_utc TEXT NOT NULL
              )
            ''');
          }
          if (oldVersion < 4) {
            final recordTable = await database.rawQuery(
              "SELECT name FROM sqlite_master WHERE type='table' AND name=?",
              [_recordsTable],
            );
            if (recordTable.isNotEmpty) {
              await database.execute('''
                ALTER TABLE $_recordsTable ADD COLUMN host_revision INTEGER
                  CHECK (host_revision IS NULL OR host_revision > 0)
              ''');
              await database.execute('''
                ALTER TABLE $_recordsTable ADD COLUMN pending_command_id TEXT
              ''');
              await database.execute('''
                ALTER TABLE $_recordsTable ADD COLUMN authority_state TEXT NOT NULL
                  DEFAULT 'LOCAL_ONLY'
                  CHECK (authority_state IN ('LOCAL_ONLY', 'PENDING', 'HOST_ACCEPTED', 'CONFLICT', 'REJECTED'))
              ''');
            }
            if (oldVersion >= 3) {
              final profileTable = await database.rawQuery(
                "SELECT name FROM sqlite_master WHERE type='table' AND name=?",
                [_hostProfileTable],
              );
              if (profileTable.isNotEmpty) {
                await database.execute('''
                  ALTER TABLE $_hostProfileTable ADD COLUMN actor_id TEXT
                ''');
                await database.execute('''
                  ALTER TABLE $_hostProfileTable ADD COLUMN device_id TEXT
                ''');
              }
            }
          }
          if (oldVersion < 5) {
            final recordTable = await database.rawQuery(
              "SELECT name FROM sqlite_master WHERE type='table' AND name=?",
              [_recordsTable],
            );
            if (recordTable.isNotEmpty) {
              await database.execute('''
                ALTER TABLE $_recordsTable ADD COLUMN conflict_revision INTEGER
                  CHECK (conflict_revision IS NULL OR conflict_revision > 0)
              ''');
              await database.execute('''
                ALTER TABLE $_recordsTable ADD COLUMN conflict_data_json TEXT
              ''');
            }
          }
          if (oldVersion < 6) {
            await database.execute('''
              CREATE TABLE $_hostRecordDenialsTable (
                endpoint TEXT NOT NULL,
                tenant_id TEXT NOT NULL,
                company_id TEXT NOT NULL,
                branch_id TEXT NOT NULL,
                actor_id TEXT NOT NULL,
                device_id TEXT NOT NULL,
                module_id TEXT NOT NULL,
                reason_code TEXT NOT NULL,
                updated_at_utc TEXT NOT NULL,
                PRIMARY KEY (
                  endpoint, tenant_id, company_id, branch_id, actor_id,
                  device_id, module_id
                ),
                FOREIGN KEY (module_id) REFERENCES $_extensionsTable(module_id)
                  ON DELETE CASCADE
              )
            ''');
          }
          if (oldVersion < 7) {
            final recordTable = await database.rawQuery(
              "SELECT name FROM sqlite_master WHERE type='table' AND name=?",
              [_recordsTable],
            );
            if (recordTable.isNotEmpty) {
              await database.execute('''
                ALTER TABLE $_recordsTable ADD COLUMN readable_fields_json TEXT
              ''');
              await database.execute('''
                ALTER TABLE $_recordsTable ADD COLUMN writable_fields_json TEXT
              ''');
            }
          }
          if (oldVersion < 8) {
            final recordTable = await database.rawQuery(
              "SELECT name FROM sqlite_master WHERE type='table' AND name=?",
              [_recordsTable],
            );
            if (recordTable.isNotEmpty) {
              await database.execute('''
                ALTER TABLE $_recordsTable ADD COLUMN creatable_fields_json TEXT
              ''');
            }
          }
          if (oldVersion < 9) {
            await database.execute('''
              CREATE TABLE $_hostFieldPermissionsTable (
                endpoint TEXT NOT NULL,
                tenant_id TEXT NOT NULL,
                company_id TEXT NOT NULL,
                branch_id TEXT NOT NULL,
                actor_id TEXT NOT NULL,
                device_id TEXT NOT NULL,
                module_id TEXT NOT NULL,
                doctype_name TEXT NOT NULL,
                readable_fields_json TEXT NOT NULL,
                writable_fields_json TEXT NOT NULL,
                creatable_fields_json TEXT NOT NULL,
                updated_at_utc TEXT NOT NULL,
                PRIMARY KEY (
                  endpoint, tenant_id, company_id, branch_id, actor_id,
                  device_id, module_id, doctype_name
                ),
                FOREIGN KEY (module_id) REFERENCES $_extensionsTable(module_id)
                  ON DELETE CASCADE
              )
            ''');
          }
          if (oldVersion < 10) {
            final recordTable = await database.rawQuery(
              "SELECT name FROM sqlite_master WHERE type='table' AND name=?",
              [_recordsTable],
            );
            if (recordTable.isNotEmpty) {
              await database.execute('''
                ALTER TABLE $_recordsTable ADD COLUMN document_status INTEGER
                  NOT NULL DEFAULT 0 CHECK (document_status IN (0, 1, 2))
              ''');
              await database.execute('''
                ALTER TABLE $_recordsTable ADD COLUMN is_deleted INTEGER
                  NOT NULL DEFAULT 0 CHECK (is_deleted IN (0, 1))
              ''');
            }
          }
          if (oldVersion < 11) {
            final extensionTable = await database.rawQuery(
              "SELECT name FROM sqlite_master WHERE type='table' AND name=?",
              [_extensionsTable],
            );
            if (extensionTable.isNotEmpty) {
              await database.execute('''
                ALTER TABLE $_extensionsTable ADD COLUMN reports_json TEXT
                  NOT NULL DEFAULT '[]'
              ''');
            }
          }
          if (oldVersion < 13) {
            final table = await database.rawQuery(
              "SELECT name FROM sqlite_master WHERE type='table' AND name=?",
              [_extensionsTable],
            );
            if (table.isNotEmpty) {
              await database.execute(
                'ALTER TABLE $_extensionsTable ADD COLUMN installed_bundle_json TEXT',
              );
            }
          }
          if (oldVersion < 12) {
            final extensionTable = await database.rawQuery(
              "SELECT name FROM sqlite_master WHERE type='table' AND name=?",
              [_extensionsTable],
            );
            if (extensionTable.isNotEmpty) {
              await database.execute('''
                ALTER TABLE $_extensionsTable ADD COLUMN print_formats_json TEXT
                  NOT NULL DEFAULT '[]'
              ''');
            }
          }
          if (oldVersion < 15) {
            await _createLocalIdentityTables(database);
          }
          if (oldVersion < 16) {
            final table = await database.rawQuery(
              "SELECT name FROM sqlite_master WHERE type='table' AND name=?",
              [_docTypesTable],
            );
            if (table.isNotEmpty) {
              await database.execute('''
                ALTER TABLE $_docTypesTable
                ADD COLUMN $_customFieldsJsonColumn TEXT NOT NULL DEFAULT '[]'
              ''');
            }
          }
          if (oldVersion < 17) {
            await _createRelationshipLinksTable(database);
          }
          if (oldVersion < 18) {
            await _migrateRelationshipLinkIdentity(database);
          }
          if (oldVersion < 19) {
            await _createLocalNumberingTable(database);
          }
          if (oldVersion < 20) {
            await _migrateLocalChildRowIdentities(database);
          }
          if (oldVersion < 21) {
            await _createSchemaMigrationHistoryTable(database);
          }
          if (oldVersion < 22) {
            await _createExtensionVersionsTable(database);
          }
          if (oldVersion < 23) {
            await _createUpdateRecoveryTable(database);
          }
          if (oldVersion < 24) {
            await database.execute('''
              ALTER TABLE $_extensionsTable ADD COLUMN installation_state TEXT
                NOT NULL DEFAULT 'INSTALLED'
                CHECK (installation_state IN ('INSTALLED', 'UNINSTALLED'))
            ''');
          }
          if (oldVersion < 25) await _createCustomizationsTable(database);
        },
      ),
    );
    return LocalExtensionStore._(
      database,
      factory,
      clock ?? DateTime.now,
      platformApiVersion,
      enforceLocalIdentity,
      _localDatabaseWriteQueueKey(path, database),
    );
  }

  static Future<void> _createCustomizationsTable(
    DatabaseExecutor executor,
  ) async {
    await executor.execute('''
      CREATE TABLE IF NOT EXISTS $_customizationsTable (
        module_id TEXT NOT NULL,
        customization_id TEXT NOT NULL,
        package_json TEXT NOT NULL,
        enabled INTEGER NOT NULL DEFAULT 1 CHECK (enabled IN (0, 1)),
        created_at_utc TEXT NOT NULL,
        PRIMARY KEY (module_id, customization_id),
        FOREIGN KEY (module_id) REFERENCES $_extensionsTable(module_id)
          ON DELETE CASCADE
      )
    ''');
  }

  static Future<void> _createLocalIdentityTables(Database database) async {
    await database.execute('''
      CREATE TABLE $_localWorkspaceTable (
        singleton INTEGER PRIMARY KEY CHECK (singleton = 1),
        workspace_id TEXT NOT NULL UNIQUE,
        display_name TEXT NOT NULL,
        owner_user_id TEXT NOT NULL,
        created_at_utc TEXT NOT NULL
      )
    ''');
    await database.execute('''
      CREATE TABLE $_localUsersTable (
        user_id TEXT PRIMARY KEY NOT NULL,
        workspace_id TEXT NOT NULL,
        username TEXT NOT NULL,
        username_key TEXT NOT NULL UNIQUE,
        display_name TEXT NOT NULL,
        password_verifier TEXT NOT NULL,
        role TEXT NOT NULL CHECK (role = 'OWNER'),
        state TEXT NOT NULL CHECK (state IN ('ACTIVE', 'DISABLED')),
        created_at_utc TEXT NOT NULL,
        updated_at_utc TEXT NOT NULL,
        FOREIGN KEY (workspace_id) REFERENCES $_localWorkspaceTable(workspace_id)
          ON DELETE CASCADE
      )
    ''');
  }

  static Future<void> _createLocalNumberingTable(DatabaseExecutor database) =>
      database.execute('''
        CREATE TABLE IF NOT EXISTS $_localNumberingTable (
          workspace_id TEXT NOT NULL,
          module_id TEXT NOT NULL,
          doctype_name TEXT NOT NULL,
          series_id TEXT NOT NULL,
          scope_key TEXT NOT NULL,
          period_key TEXT NOT NULL,
          next_value INTEGER NOT NULL CHECK (next_value > 0),
          config_fingerprint TEXT NOT NULL,
          PRIMARY KEY (workspace_id, module_id, doctype_name, series_id,
            scope_key, period_key)
        )
      ''');

  static Future<void> _createSchemaMigrationHistoryTable(
    DatabaseExecutor database,
  ) => database.execute('''
    CREATE TABLE IF NOT EXISTS $_schemaMigrationHistoryTable (
      module_id TEXT NOT NULL,
      doctype_name TEXT NOT NULL,
      from_version INTEGER NOT NULL CHECK (from_version > 0),
      to_version INTEGER NOT NULL CHECK (to_version = from_version + 1),
      checksum TEXT NOT NULL CHECK (length(checksum) = 64),
      record_count INTEGER NOT NULL CHECK (record_count >= 0),
      applied_at_utc TEXT NOT NULL,
      PRIMARY KEY (module_id, doctype_name, from_version, to_version),
      FOREIGN KEY (module_id, doctype_name)
        REFERENCES $_docTypesTable(module_id, doctype_name)
        ON DELETE RESTRICT
    )
  ''');

  static Future<void> _createExtensionVersionsTable(
    DatabaseExecutor database,
  ) async {
    await database.execute('''
      CREATE TABLE IF NOT EXISTS $_extensionVersionsTable (
        module_id TEXT NOT NULL,
        version TEXT NOT NULL,
        content_sha256 TEXT NOT NULL CHECK (length(content_sha256) = 64),
        snapshot_json TEXT NOT NULL,
        released_at_utc TEXT NOT NULL,
        PRIMARY KEY (module_id, version),
        FOREIGN KEY (module_id) REFERENCES $_extensionsTable(module_id)
          ON DELETE CASCADE
      )
    ''');
    await database.execute('''
      CREATE TRIGGER IF NOT EXISTS local_extension_versions_immutable
      BEFORE UPDATE ON $_extensionVersionsTable
      BEGIN
        SELECT RAISE(ABORT, 'Released extension versions are immutable.');
      END
    ''');
  }

  static Future<void> _createUpdateRecoveryTable(DatabaseExecutor database) =>
      database.execute('''
    CREATE TABLE IF NOT EXISTS $_updateRecoveryTable (
      recovery_id TEXT PRIMARY KEY NOT NULL,
      module_id TEXT NOT NULL,
      from_version TEXT NOT NULL,
      to_version TEXT NOT NULL,
      snapshot_json TEXT NOT NULL,
      content_sha256 TEXT NOT NULL CHECK (length(content_sha256) = 64),
      created_at_utc TEXT NOT NULL,
      FOREIGN KEY (module_id) REFERENCES $_extensionsTable(module_id)
        ON DELETE CASCADE
    )
  ''');

  static Future<void> _migrateLocalChildRowIdentities(
    DatabaseExecutor database,
  ) async {
    final workspace = await database.rawQuery(
      "SELECT 1 FROM sqlite_master WHERE type='table' AND name=?",
      [_localWorkspaceTable],
    );
    if (workspace.isEmpty ||
        (await database.query(_localWorkspaceTable, limit: 1)).isEmpty) {
      return;
    }
    final records = await database.query(
      _recordsTable,
      where: "authority_state = 'LOCAL_ONLY' AND pending_command_id IS NULL",
    );
    for (final record in records) {
      final metadata = await database.query(
        _docTypesTable,
        columns: ['metadata_json'],
        where: 'module_id = ? AND doctype_name = ?',
        whereArgs: [record['module_id'], record['doctype_name']],
        limit: 1,
      );
      if (metadata.isEmpty) continue;
      final definition = DocTypeDefinition.fromJson(
        jsonDecode(metadata.single['metadata_json']! as String)
            as Map<String, dynamic>,
      );
      final values =
          jsonDecode(record['data_json']! as String) as Map<String, dynamic>;
      var changed = false;
      for (final field in definition.fields) {
        if (field.childDocType == null || values[field.name] is! List) {
          continue;
        }
        final rows = (values[field.name] as List)
            .map((raw) => Map<String, dynamic>.from(raw as Map))
            .toList(growable: false);
        final seen = <String>{};
        for (final row in rows) {
          final identity = row[childRowIdentityKey];
          if (identity is! String ||
              identity.isEmpty ||
              identity.length > 64 ||
              !seen.add(identity)) {
            row[childRowIdentityKey] = _newLocalIdentityId();
            seen.add(row[childRowIdentityKey]! as String);
            changed = true;
          }
        }
        values[field.name] = rows;
      }
      if (changed) {
        await database.update(
          _recordsTable,
          {'data_json': canonicalJson(values)},
          where: 'record_id = ?',
          whereArgs: [record['record_id']],
        );
      }
    }
  }

  Map<String, dynamic> _assignChildRowIdentities(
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
          row[childRowIdentityKey] = _newLocalIdentityId();
        } else if (supplied == null) {
          // Match unchanged rows by their declared data fields so a reorder
          // does not transfer identity by position. A positional fallback is
          // safe only when no other row was matched into that slot.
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
            row[childRowIdentityKey] = _newLocalIdentityId();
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

  /// Returns the one local workspace and its owner, if initial setup finished.
  /// The password verifier is intentionally never exposed by this projection.
  Future<LocalWorkspaceInfo?> getLocalWorkspaceInfo() async {
    _ensureOpen();
    final rows = await _database.rawQuery('''
      SELECT w.workspace_id, w.display_name AS workspace_name,
        w.created_at_utc, u.user_id, u.username, u.display_name AS owner_name
      FROM $_localWorkspaceTable w
      JOIN $_localUsersTable u ON u.user_id = w.owner_user_id
      WHERE w.singleton = 1 AND u.role = 'OWNER' AND u.state = 'ACTIVE'
    ''');
    if (rows.isEmpty) return null;
    final row = rows.single;
    return LocalWorkspaceInfo(
      workspaceId: row['workspace_id']! as String,
      workspaceName: row['workspace_name']! as String,
      ownerUserId: row['user_id']! as String,
      ownerUsername: row['username']! as String,
      ownerDisplayName: row['owner_name']! as String,
      createdAtUtc: DateTime.parse(row['created_at_utc']! as String).toUtc(),
    );
  }

  /// Atomically creates the local workspace and its first (owner) identity.
  /// Password hashing uses Core's versioned PBKDF2 verifier and never stores
  /// the supplied password.
  Future<LocalWorkspaceSession> createLocalWorkspace({
    required String workspaceName,
    required String ownerDisplayName,
    required String username,
    required String password,
  }) async {
    _ensureOpen();
    final normalizedWorkspace = workspaceName.trim();
    final normalizedDisplayName = ownerDisplayName.trim();
    final normalizedUsername = username.trim();
    final usernameKey = normalizedUsername.toLowerCase();
    if (normalizedWorkspace.isEmpty || normalizedWorkspace.length > 120) {
      throw ArgumentError('Workspace name must contain 1 to 120 characters.');
    }
    if (normalizedDisplayName.isEmpty || normalizedDisplayName.length > 120) {
      throw ArgumentError('Owner name must contain 1 to 120 characters.');
    }
    if (!AccountPassword.validUsername(normalizedUsername)) {
      throw ArgumentError(
        'Username must contain 3 to 64 supported letters, numbers or symbols.',
      );
    }
    if (!AccountPassword.validPassword(password)) {
      throw ArgumentError(
        'Password must contain at least 15 characters and no more than 1,024 UTF-8 bytes.',
      );
    }
    if ((await _database.query(_localWorkspaceTable, limit: 1)).isNotEmpty) {
      throw StateError('A local workspace has already been created.');
    }

    final verifier = await AccountPassword.hash(password);
    final workspaceId = _newLocalIdentityId();
    final ownerId = _newLocalIdentityId();
    final now = _now();
    try {
      await _runLocalWriteTransaction((transaction) async {
        if ((await transaction.query(
          _localWorkspaceTable,
          limit: 1,
        )).isNotEmpty) {
          throw StateError('A local workspace has already been created.');
        }
        await transaction.insert(_localWorkspaceTable, {
          'singleton': 1,
          'workspace_id': workspaceId,
          'display_name': normalizedWorkspace,
          'owner_user_id': ownerId,
          'created_at_utc': now,
        });
        await transaction.insert(_localUsersTable, {
          'user_id': ownerId,
          'workspace_id': workspaceId,
          'username': normalizedUsername,
          'username_key': usernameKey,
          'display_name': normalizedDisplayName,
          'password_verifier': verifier,
          'role': 'OWNER',
          'state': 'ACTIVE',
          'created_at_utc': now,
          'updated_at_utc': now,
        });
      });
    } on DatabaseException catch (error) {
      if (error.isUniqueConstraintError()) {
        throw StateError('A local workspace or owner already exists.');
      }
      rethrow;
    }
    return _establishLocalSession(
      workspaceId: workspaceId,
      userId: ownerId,
      displayName: normalizedDisplayName,
    );
  }

  Future<bool> requiresLocalOwnerReauthentication() async {
    _ensureOpen();
    final workspace = await _database.query(_localWorkspaceTable, limit: 1);
    if (workspace.isEmpty) return false;
    final owners = await _database.query(
      _localUsersTable,
      where: "role = 'OWNER' AND state = 'ACTIVE'",
      limit: 1,
    );
    return owners.isEmpty;
  }

  /// Recreates only the local owner credential row after a backup restore.
  /// Existing workspace identity and data remain intact; this cannot replace
  /// credentials for a workspace that still has an active owner.
  Future<LocalWorkspaceSession> reconfigureRestoredLocalOwner({
    required String ownerDisplayName,
    required String username,
    required String password,
  }) async {
    _ensureOpen();
    final displayName = ownerDisplayName.trim();
    final normalizedUsername = username.trim();
    if (displayName.isEmpty || displayName.length > 120) {
      throw ArgumentError('Owner name must contain 1 to 120 characters.');
    }
    if (!AccountPassword.validUsername(normalizedUsername)) {
      throw ArgumentError(
        'Username must contain 3 to 64 supported letters, numbers or symbols.',
      );
    }
    if (!AccountPassword.validPassword(password)) {
      throw ArgumentError(
        'Password must contain at least 15 characters and no more than 1,024 UTF-8 bytes.',
      );
    }
    final workspaces = await _database.query(
      _localWorkspaceTable,
      where: 'singleton = 1',
      limit: 1,
    );
    if (workspaces.isEmpty ||
        (await _database.query(_localUsersTable, limit: 1)).isNotEmpty) {
      throw StateError('The restored workspace is not awaiting owner setup.');
    }
    final workspace = workspaces.single;
    final workspaceId = workspace['workspace_id']! as String;
    final userId = workspace['owner_user_id']! as String;
    final verifier = await AccountPassword.hash(password);
    final now = _now();
    await _runLocalWriteTransaction((transaction) async {
      await transaction.insert(_localUsersTable, {
        'user_id': userId,
        'workspace_id': workspaceId,
        'username': normalizedUsername,
        'username_key': normalizedUsername.toLowerCase(),
        'display_name': displayName,
        'password_verifier': verifier,
        'role': 'OWNER',
        'state': 'ACTIVE',
        'created_at_utc': now,
        'updated_at_utc': now,
      }, conflictAlgorithm: ConflictAlgorithm.abort);
    });
    return _establishLocalSession(
      workspaceId: workspaceId,
      userId: userId,
      displayName: displayName,
    );
  }

  /// Authenticates the single local owner. Returns null for an invalid login.
  Future<LocalWorkspaceSession?> authenticateLocalOwner({
    required String username,
    required String password,
  }) async {
    _ensureOpen();
    final key = username.trim().toLowerCase();
    final rows = await _database.query(
      _localUsersTable,
      where: "username_key = ? AND role = 'OWNER' AND state = 'ACTIVE'",
      whereArgs: [key],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    final row = rows.single;
    final verifier = row['password_verifier']! as String;
    if (!await AccountPassword.verify(password, verifier)) return null;
    final workspaceId = row['workspace_id']! as String;
    final workspace = await _database.query(
      _localWorkspaceTable,
      where: 'workspace_id = ? AND singleton = 1',
      whereArgs: [workspaceId],
      limit: 1,
    );
    if (workspace.isEmpty ||
        workspace.single['owner_user_id'] != row['user_id']) {
      throw const FormatException('The local owner/workspace link is invalid.');
    }
    return _establishLocalSession(
      workspaceId: workspaceId,
      userId: row['user_id']! as String,
      displayName: row['display_name']! as String,
    );
  }

  LocalWorkspaceSession _establishLocalSession({
    required String workspaceId,
    required String userId,
    required String displayName,
  }) {
    final session = LocalWorkspaceSession._(
      workspaceId: workspaceId,
      userId: userId,
      displayName: displayName,
      permissions: const {'*'},
      token: _sessionToken,
    );
    _localSession = session;
    return session;
  }

  void signOutLocalOwner() {
    _localSession = null;
  }

  /// The current session is an in-memory capability bound to this exact store
  /// handle. Consumers must not construct a session from persisted identity
  /// rows or retain it after sign-out.
  LocalWorkspaceSession? get authenticatedLocalSession {
    _ensureOpen();
    final session = _localSession;
    if (session == null || !identical(session._token, _sessionToken)) {
      return null;
    }
    return session;
  }

  LocalWorkspaceSession requireAuthenticatedLocalOwner() {
    final session = authenticatedLocalSession;
    if (session == null) {
      throw const ExtensionStoreException(
        'LOCAL_AUTH_REQUIRED',
        'Sign in to the local workspace before using local data.',
      );
    }
    return session;
  }

  /// Public service-boundary check for capabilities that live outside this
  /// repository, such as local attachment storage.
  void requireLocalPermission(String permission) {
    _ensureOpen();
    _requireLocalPermission(permission);
  }

  void _requireLocalPermission(String permission) {
    if (!enforceLocalIdentity) return;
    final session = _localSession;
    if (session == null || !identical(session._token, _sessionToken)) {
      throw const ExtensionStoreException(
        'LOCAL_AUTH_REQUIRED',
        'Sign in to the local workspace before using local data.',
      );
    }
    if (!session.permissions.contains('*') &&
        !session.permissions.contains(permission)) {
      throw ExtensionStoreException(
        'LOCAL_PERMISSION_DENIED',
        'The local identity cannot perform $permission.',
      );
    }
  }

  void _requireHostOperationsEnabled() {
    if (enforceLocalIdentity) {
      throw const ExtensionStoreException(
        'HOST_OPERATION_DISABLED',
        'Host operations are disabled in standalone workspace mode.',
      );
    }
  }

  Future<void> createExtension({
    required String moduleId,
    required String displayName,
    required String description,
    String version = '0.1.0',
    Map<String, String> dependencies = const {},
  }) async {
    _ensureOpen();
    _requireLocalPermission('platform.extensions.manage');
    final id = moduleId.trim();
    final name = displayName.trim();
    final summary = description.trim();
    if (!_moduleId.hasMatch(id) || id.length > 128 || isReservedModuleId(id)) {
      throw const ExtensionStoreException(
        'INVALID_MODULE_ID',
        'Use a non-reserved lowercase namespaced ID such as com.example.asset_register.',
      );
    }
    if (name.isEmpty || name.length > 120) {
      throw const ExtensionStoreException(
        'INVALID_DISPLAY_NAME',
        'The extension name must contain 1 to 120 characters.',
      );
    }
    if (summary.length > 2000) {
      throw const ExtensionStoreException(
        'INVALID_DESCRIPTION',
        'The description cannot exceed 2,000 characters.',
      );
    }
    semverParts(version);
    final normalizedDependencies = _normalizeDependencies(id, dependencies);
    final now = _now();
    try {
      await _runLocalWriteTransaction((transaction) async {
        await _validateDependencyGraph(
          transaction,
          moduleId: id,
          dependencies: normalizedDependencies,
        );
        await _validateDependencyTargets(transaction, normalizedDependencies);
        await transaction.insert(_extensionsTable, {
          'module_id': id,
          'display_name': name,
          'description': summary,
          'version': version,
          'dependencies_json': canonicalJson(normalizedDependencies),
          'reports_json': '[]',
          'print_formats_json': '[]',
          'state': ExtensionState.draft.databaseValue,
          'created_at_utc': now,
          'updated_at_utc': now,
        }, conflictAlgorithm: ConflictAlgorithm.abort);
      });
    } on DatabaseException catch (error) {
      if (error.isUniqueConstraintError()) {
        throw const ExtensionStoreException(
          'DUPLICATE_MODULE',
          'An extension with this ID already exists on this device.',
        );
      }
      rethrow;
    }
  }

  Future<List<LocalExtension>> listExtensions() async {
    _ensureOpen();
    _requireLocalPermission('platform.extensions.read');
    final rows = await _database.query(
      _extensionsTable,
      where: "installation_state = 'INSTALLED'",
      orderBy: 'display_name COLLATE NOCASE, module_id',
    );
    return List.unmodifiable(rows.map(LocalExtension.fromRow));
  }

  Future<List<LocalExtension>> listUninstalledExtensions() async {
    _ensureOpen();
    _requireLocalPermission('platform.extensions.read');
    final rows = await _database.query(
      _extensionsTable,
      where: "installation_state = 'UNINSTALLED'",
      orderBy: 'display_name COLLATE NOCASE, module_id',
    );
    return List.unmodifiable(rows.map(LocalExtension.fromRow));
  }

  /// Serializes a workspace backup against every local application write.
  /// The callback must be short-lived, read-only with respect to the live
  /// database, and must not call another LocalExtensionStore write method.
  Future<T> withBackupSnapshotLock<T>(
    Future<T> Function(File databaseFile) action,
  ) {
    _ensureOpen();
    _requireLocalPermission('platform.extensions.read');
    return _withLocalDatabaseWriteQueue(
      _writeQueueKey,
      () => action(File(_database.path)),
    );
  }

  Future<LocalExtension?> getExtension(String moduleId) async {
    _ensureOpen();
    _requireLocalPermission('platform.extensions.read');
    final rows = await _database.query(
      _extensionsTable,
      where: 'module_id = ?',
      whereArgs: [moduleId],
      limit: 1,
    );
    return rows.isEmpty ? null : LocalExtension.fromRow(rows.single);
  }

  static Future<void> _createHostSetupDraftTable(Database database) async {
    await database.execute('''
      CREATE TABLE IF NOT EXISTS local_host_setup_draft (
        singleton INTEGER PRIMARY KEY CHECK (singleton = 1),
        requester_sid TEXT NOT NULL,
        tenant_id TEXT NOT NULL,
        company_id TEXT NOT NULL,
        branch_id TEXT NOT NULL,
        organization_name TEXT NOT NULL,
        company_name TEXT NOT NULL,
        branch_name TEXT NOT NULL,
        created_at_utc TEXT NOT NULL
      )
    ''');
  }

  Future<Map<String, Object?>?> getHostSetupDraft() async {
    _ensureOpen();

    final rows = await _database.query(
      'local_host_setup_draft',
      where: 'singleton = 1',
      limit: 1,
    );

    return rows.isEmpty ? null : Map<String, Object?>.unmodifiable(rows.single);
  }

  Future<void> saveHostSetupDraft({
    required String requesterSid,
    required String tenantId,
    required String companyId,
    required String branchId,
    required String organizationName,
    required String companyName,
    required String branchName,
  }) async {
    _ensureOpen();

    final identifier = RegExp(r'^[A-Za-z0-9][A-Za-z0-9_.:-]{0,255}$');

    for (final value in [tenantId, companyId, branchId]) {
      if (!identifier.hasMatch(value)) {
        throw ArgumentError('Invalid Host setup identifier.');
      }
    }

    for (final value in [organizationName, companyName, branchName]) {
      if (value.trim().isEmpty || value.trim().length > 120) {
        throw ArgumentError('Invalid Host setup display name.');
      }
    }

    if (requesterSid.trim().isEmpty) {
      throw ArgumentError('Missing Host setup requester identity.');
    }

    await _database.insert('local_host_setup_draft', {
      'singleton': 1,
      'requester_sid': requesterSid,
      'tenant_id': tenantId,
      'company_id': companyId,
      'branch_id': branchId,
      'organization_name': organizationName.trim(),
      'company_name': companyName.trim(),
      'branch_name': branchName.trim(),
      'created_at_utc': _now(),
    }, conflictAlgorithm: ConflictAlgorithm.abort);
  }

  Future<void> clearHostSetupDraft({
    required String requesterSid,
    required String tenantId,
    required String companyId,
    required String branchId,
  }) async {
    _ensureOpen();

    final deleted = await _database.delete(
      'local_host_setup_draft',
      where: '''
        singleton = 1 AND requester_sid = ?
        AND tenant_id = ? AND company_id = ? AND branch_id = ?
      ''',
      whereArgs: [requesterSid, tenantId, companyId, branchId],
    );

    if (deleted != 1) {
      throw StateError('Host setup draft identity mismatch.');
    }
  }

  Future<HostConnectionProfile?> getHostProfile() async {
    _ensureOpen();
    final rows = await _database.query(_hostProfileTable, limit: 1);
    return rows.isEmpty ? null : HostConnectionProfile.fromRow(rows.single);
  }

  Future<void> saveHostProfile(HostConnectionProfile profile) async {
    _ensureOpen();
    if (profile.endpoint.trim().isEmpty || profile.endpoint.length > 2048) {
      throw ArgumentError('A valid Host endpoint is required.');
    }
    for (final value in [
      profile.tenantId,
      profile.companyId,
      profile.branchId,
    ]) {
      if (value.trim().isEmpty || value.length > 256) {
        throw ArgumentError('The selected Host scope is invalid.');
      }
    }
    await _database.insert(_hostProfileTable, {
      'singleton': 1,
      'endpoint': profile.endpoint,
      'tenant_id': profile.tenantId,
      'company_id': profile.companyId,
      'branch_id': profile.branchId,
      'actor_id': profile.actorId,
      'device_id': profile.deviceId,
      'updated_at_utc': _now(),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> clearHostProfile() async {
    _ensureOpen();
    await _database.delete(_hostProfileTable);
  }

  Future<bool> hasHostRecordReadDenial({
    required HostConnectionProfile profile,
    required String moduleId,
  }) async =>
      await hostRecordReadDenialCode(profile: profile, moduleId: moduleId) !=
      null;

  Future<String?> hostRecordReadDenialCode({
    required HostConnectionProfile profile,
    required String moduleId,
  }) async {
    _ensureOpen();
    final key = _hostRecordDenialKey(profile, moduleId);
    final rows = await _database.query(
      _hostRecordDenialsTable,
      columns: const ['reason_code'],
      where: '''endpoint = ? AND tenant_id = ? AND company_id = ?
        AND branch_id = ? AND actor_id = ? AND device_id = ? AND module_id = ?''',
      whereArgs: key,
      limit: 1,
    );
    if (rows.isEmpty) return null;
    final code = rows.single['reason_code'];
    if (code is! String || !RegExp(r'^[A-Z0-9_]{1,80}$').hasMatch(code)) {
      return 'HOST_ACCESS_DENIED';
    }
    return code;
  }

  Future<void> markHostRecordReadDenied({
    required HostConnectionProfile profile,
    required String moduleId,
    required String reasonCode,
  }) async {
    _ensureOpen();
    _hostRecordDenialKey(profile, moduleId);
    if (!RegExp(r'^[A-Z0-9_]{1,80}$').hasMatch(reasonCode)) {
      throw ArgumentError('A Host denial code is invalid.');
    }
    await _database.insert(_hostRecordDenialsTable, {
      'endpoint': profile.endpoint,
      'tenant_id': profile.tenantId,
      'company_id': profile.companyId,
      'branch_id': profile.branchId,
      'actor_id': profile.actorId!,
      'device_id': profile.deviceId!,
      'module_id': moduleId,
      'reason_code': reasonCode,
      'updated_at_utc': _now(),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> clearHostRecordReadDenial({
    required HostConnectionProfile profile,
    required String moduleId,
  }) async {
    _ensureOpen();
    final key = _hostRecordDenialKey(profile, moduleId);
    await _database.delete(
      _hostRecordDenialsTable,
      where: '''endpoint = ? AND tenant_id = ? AND company_id = ?
        AND branch_id = ? AND actor_id = ? AND device_id = ? AND module_id = ?''',
      whereArgs: key,
    );
  }

  List<String> _hostRecordDenialKey(
    HostConnectionProfile profile,
    String moduleId,
  ) {
    final actorId = profile.actorId;
    final deviceId = profile.deviceId;
    final identityIds = [
      profile.tenantId,
      profile.companyId,
      profile.branchId,
      actorId,
      deviceId,
    ];
    if (actorId == null ||
        deviceId == null ||
        profile.endpoint.trim().isEmpty ||
        profile.endpoint.length > 2048 ||
        identityIds.any(
          (value) =>
              value == null || value.trim().isEmpty || value.length > 256,
        ) ||
        !_moduleId.hasMatch(moduleId)) {
      throw ArgumentError('A complete Host identity and module are required.');
    }
    return [
      profile.endpoint,
      profile.tenantId,
      profile.companyId,
      profile.branchId,
      actorId,
      deviceId,
      moduleId,
    ];
  }

  /// Retains an imported package's complete declarative identity. Draft export
  /// deliberately generates a new catalog/manifest and is not a byte identity.
  /// This local snapshot grants no authority: callers must still compare its
  /// digest with the current authenticated Host-approved package.
  Future<ExtensionBundle> readInstalledBundle(String moduleId) async {
    _ensureOpen();
    _requireLocalPermission('platform.extensions.read');
    final stored = await _database.transaction((tx) async {
      final rows = await tx.query(
        _extensionsTable,
        where: 'module_id = ?',
        whereArgs: [moduleId],
        limit: 1,
      );
      if (rows.isEmpty) {
        throw const ExtensionStoreException(
          'UNKNOWN_MODULE',
          'The local module is unavailable.',
        );
      }
      final raw = rows.single['installed_bundle_json'] as String?;
      if (raw == null) {
        return null; // Legacy/draft: current Host digest still required.
      }
      final bundle = ExtensionBundle.fromJson(_decodeMap(raw));
      final local = LocalExtension.fromRow(rows.single);
      final types = await tx.query(
        _docTypesTable,
        where: 'module_id = ?',
        whereArgs: [moduleId],
      );
      final expected = {
        for (final type in bundle.docTypeJson) type['name'] as String: type,
      };
      final valid =
          bundle.moduleId == moduleId &&
          bundle.version == local.version &&
          bundle.manifest.displayName == local.displayName &&
          (bundle.manifestJson['description'] as String? ?? '') ==
              local.description &&
          canonicalJson(bundle.dependencyVersions) ==
              canonicalJson(local.dependencies) &&
          canonicalJson(bundle.reportJson) ==
              canonicalJson(local.reportDefinitions) &&
          canonicalJson(bundle.printFormatJson) ==
              canonicalJson(local.printFormatDefinitions) &&
          types.length == expected.length &&
          types.every((row) {
            final type = expected[row['doctype_name']];
            return type != null &&
                row['schema_version'] == type['schemaVersion'] &&
                canonicalJson(_decodeMap(row['metadata_json'])) ==
                    canonicalJson(type);
          });
      if (!valid) {
        throw const ExtensionStoreException(
          'LOCAL_PACKAGE_INTEGRITY_FAILED',
          'Installed metadata differs from its package.',
        );
      }
      return bundle;
    });
    return stored ?? await exportBundle(moduleId);
  }

  Future<List<LocalCustomizationEntry>> listCustomizations(
    String moduleId,
  ) async {
    _ensureOpen();
    _requireLocalPermission('platform.extensions.read');
    final rows = await _database.query(
      _customizationsTable,
      where: 'module_id = ?',
      whereArgs: [moduleId],
      orderBy: 'customization_id ASC',
    );
    return List.unmodifiable(rows.map(_customizationEntryFromRow));
  }

  /// Validates and atomically imports a customization overlay. The original
  /// installed bundle remains byte-for-byte unchanged.
  Future<LocalCustomizationEntry> importCustomization(
    Map<String, dynamic> source,
  ) async {
    _ensureOpen();
    _requireLocalPermission('platform.extensions.manage');
    final package = LocalCustomizationPackage.fromJson(source);
    final moduleId = package.overlay.moduleId;
    final base = await readInstalledBundle(moduleId);
    package.previewApply(base);
    final id = package.json['packageSha256']! as String;
    return _runLocalWriteTransaction((transaction) async {
      final storedBase = await _storedBaseBundle(transaction, moduleId);
      final baseDigest = sha256
          .convert(utf8.encode(canonicalJson(storedBase.toJson())))
          .toString();
      if (baseDigest != package.overlay.baseSha256) {
        throw const ExtensionStoreException(
          'CUSTOMIZATION_BASE_INCOMPATIBLE',
          'The installed base changed while the customization was being imported.',
        );
      }
      final rows = await transaction.query(
        _customizationsTable,
        where: 'module_id = ?',
        whereArgs: [moduleId],
        orderBy: 'customization_id ASC',
      );
      if (rows.any((row) => row['customization_id'] == id)) {
        throw const ExtensionStoreException(
          'CUSTOMIZATION_ALREADY_IMPORTED',
          'This customization is already present.',
        );
      }
      await _composeCustomizationRows(storedBase, [
        ...rows,
        {'package_json': canonicalJson(package.toJson()), 'enabled': 1},
      ]);
      final now = _now();
      await transaction.insert(_customizationsTable, {
        'module_id': moduleId,
        'customization_id': id,
        'package_json': canonicalJson(package.toJson()),
        'enabled': 1,
        'created_at_utc': now,
      });
      return LocalCustomizationEntry(
        moduleId: moduleId,
        customizationId: id,
        package: package,
        enabled: true,
        createdAtUtc: DateTime.parse(now).toUtc(),
      );
    });
  }

  Future<void> setCustomizationEnabled({
    required String moduleId,
    required String customizationId,
    required bool enabled,
  }) async {
    _ensureOpen();
    _requireLocalPermission('platform.extensions.manage');
    await _runLocalWriteTransaction((transaction) async {
      final base = await _storedBaseBundle(transaction, moduleId);
      final rows = await transaction.query(
        _customizationsTable,
        where: 'module_id = ?',
        whereArgs: [moduleId],
        orderBy: 'customization_id ASC',
      );
      if (!rows.any((row) => row['customization_id'] == customizationId)) {
        throw const ExtensionStoreException(
          'CUSTOMIZATION_NOT_FOUND',
          'The customization is not installed.',
        );
      }
      final prospective = rows
          .map(
            (row) => {
              ...row,
              if (row['customization_id'] == customizationId)
                'enabled': enabled ? 1 : 0,
            },
          )
          .toList();
      await _composeCustomizationRows(base, prospective);
      await transaction.update(
        _customizationsTable,
        {'enabled': enabled ? 1 : 0},
        where: 'module_id = ? AND customization_id = ?',
        whereArgs: [moduleId, customizationId],
      );
    });
  }

  /// Rebases every retained overlay together against the currently installed
  /// package. A failed mapping or competing override leaves all prior rows.
  Future<void> rebaseCustomizations(String moduleId) async {
    _ensureOpen();
    _requireLocalPermission('platform.extensions.manage');
    await _runLocalWriteTransaction((transaction) async {
      final base = await _storedBaseBundle(transaction, moduleId);
      final rows = await transaction.query(
        _customizationsTable,
        where: 'module_id = ?',
        whereArgs: [moduleId],
        orderBy: 'customization_id ASC',
      );
      if (rows.isEmpty) return;
      final now = _now();
      final rebasedRows = <Map<String, Object?>>[];
      for (final row in rows) {
        final package = LocalCustomizationPackage.fromJson(
          _decodeMap(row['package_json']),
        );
        final updated = package.overlay.moduleVersion == base.version
            ? package
            : package.rebaseOnto(base, createdAtUtc: DateTime.parse(now));
        rebasedRows.add({
          'module_id': moduleId,
          'customization_id': updated.json['packageSha256']! as String,
          'package_json': canonicalJson(updated.toJson()),
          'enabled': row['enabled'],
          'created_at_utc': row['enabled'] == 1 ? now : row['created_at_utc'],
        });
      }
      await _composeCustomizationRows(base, rebasedRows);
      await transaction.delete(
        _customizationsTable,
        where: 'module_id = ?',
        whereArgs: [moduleId],
      );
      for (final row in rebasedRows) {
        await transaction.insert(_customizationsTable, row);
      }
    });
  }

  LocalCustomizationEntry _customizationEntryFromRow(Map<String, Object?> row) {
    final package = LocalCustomizationPackage.fromJson(
      _decodeMap(row['package_json']),
    );
    return LocalCustomizationEntry(
      moduleId: row['module_id']! as String,
      customizationId: row['customization_id']! as String,
      package: package,
      enabled: row['enabled'] == 1,
      createdAtUtc: DateTime.parse(row['created_at_utc']! as String).toUtc(),
    );
  }

  Future<ExtensionBundle> _storedBaseBundle(
    DatabaseExecutor executor,
    String moduleId,
  ) async {
    final rows = await executor.query(
      _extensionsTable,
      columns: const ['installed_bundle_json'],
      where: 'module_id = ?',
      whereArgs: [moduleId],
      limit: 1,
    );
    if (rows.isEmpty || rows.single['installed_bundle_json'] == null) {
      throw const ExtensionStoreException(
        'CUSTOMIZATION_BASE_UNAVAILABLE',
        'Install the base declarative package before importing customizations.',
      );
    }
    return ExtensionBundle.fromJson(
      _decodeMap(rows.single['installed_bundle_json']),
    );
  }

  Future<ExtensionBundle> _composeCustomizationRows(
    ExtensionBundle base,
    List<Map<String, Object?>> rows,
  ) async {
    final digest = sha256
        .convert(utf8.encode(canonicalJson(base.toJson())))
        .toString();
    var effective = base;
    for (final row in rows.where((row) => row['enabled'] == 1)) {
      final package = LocalCustomizationPackage.fromJson(
        _decodeMap(row['package_json']),
      );
      if (package.overlay.moduleId != base.moduleId ||
          package.overlay.moduleVersion != base.version ||
          package.overlay.baseSha256 != digest) {
        throw const ExtensionStoreException(
          'CUSTOMIZATION_REBASE_REQUIRED',
          'This customization is pinned to a different base package. Rebase it before enabling.',
        );
      }
      try {
        final baseDoc = base.docTypeJson
            .where((item) => item['name'] == package.overlay.docType)
            .single;
        final currentDoc = effective.docTypeJson
            .where((item) => item['name'] == package.overlay.docType)
            .single;
        final overlayJson = package.overlay.json;
        final baseProperties = baseDoc['properties'] is Map
            ? baseDoc['properties'] as Map
            : const <Object?, Object?>{};
        final currentProperties = currentDoc['properties'] is Map
            ? currentDoc['properties'] as Map
            : const <Object?, Object?>{};
        for (final entry in (overlayJson['properties'] as Map).entries) {
          if (currentProperties[entry.key] != baseProperties[entry.key] &&
              currentProperties[entry.key] != entry.value) {
            throw const ContractError(
              'CUSTOMIZATION_PRESENTATION_CONFLICT',
              'Two overlays set different values for the same DocType label.',
            );
          }
        }
        final baseUi = baseDoc['ui'] as Map;
        final currentUi = currentDoc['ui'] as Map;
        for (final entry in (overlayJson['ui'] as Map).entries) {
          if (currentUi[entry.key] != baseUi[entry.key] &&
              canonicalJson(currentUi[entry.key]) !=
                  canonicalJson(entry.value)) {
            throw const ContractError(
              'CUSTOMIZATION_PRESENTATION_CONFLICT',
              'Two overlays configure the same layout or page property differently.',
            );
          }
        }
        effective = package.overlay.merge(effective);
      } on ContractError catch (error) {
        throw ExtensionStoreException(
          'CUSTOMIZATION_CONFLICT',
          'Customization ${row['customization_id']} conflicts: ${error.details}',
        );
      }
    }
    return effective;
  }

  /// Produces a bounded declarative package from the persisted local draft.
  /// The result is metadata only; exporting it does not grant Host approval.
  Future<ExtensionBundle> exportBundle(String moduleId) async {
    _ensureOpen();
    _requireLocalPermission('platform.extensions.read');
    final extension = await getExtension(moduleId);
    if (extension == null) {
      throw const ExtensionStoreException(
        'UNKNOWN_MODULE',
        'Create the extension before exporting it.',
      );
    }
    final baseRows = await _database.query(
      _docTypesTable,
      columns: const ['doctype_name', 'metadata_json', _customFieldsJsonColumn],
      where: 'module_id = ?',
      whereArgs: [moduleId],
      orderBy: 'doctype_name COLLATE NOCASE',
    );
    final docTypes = baseRows
        .map((row) {
          final name = row['doctype_name']! as String;
          return _effectiveDocTypeMetadata(
            _decodeMap(row['metadata_json']),
            _customFieldsFromStorage(
              row[_customFieldsJsonColumn],
              moduleId: moduleId,
              docTypeName: name,
            ),
          );
        })
        .toList(growable: false);
    if (docTypes.isEmpty) {
      throw const ExtensionStoreException(
        'EMPTY_EXTENSION',
        'Add at least one DocType before exporting the extension.',
      );
    }

    final namespace =
        'extension.${moduleId.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '_')}';
    final exportDocTypes = docTypes
        .map((type) {
          final exported = jsonDecode(jsonEncode(type)) as Map<String, dynamic>;
          // Custom-field ownership is local persistence metadata. The bundle
          // schema receives the effective field list, not this local overlay.
          exported.remove('customFields');
          return exported;
        })
        .toList(growable: false);
    final exportReports = extension.reportDefinitions
        .map((report) => jsonDecode(jsonEncode(report)) as Map<String, dynamic>)
        .toList(growable: false);
    final catalog = <String, String>{};
    void addLabel(Object? rawKey, Object? rawLabel) {
      if (rawKey is! String || rawLabel is! String) {
        throw const ExtensionStoreException(
          'INVALID_BUNDLE_METADATA',
          'Every exported message needs a nonempty key and English label.',
        );
      }
      final existing = catalog[rawKey];
      if (existing != null && existing != rawLabel) {
        throw const ExtensionStoreException(
          'DUPLICATE_MESSAGE_KEY',
          'Different labels use the same localization key.',
        );
      }
      catalog[rawKey] = rawLabel;
    }

    String collisionSafeLabelKey({
      required Object? key,
      required Object? label,
      required String fallbackKey,
    }) {
      if (key is! String || label is! String) {
        throw const ExtensionStoreException(
          'INVALID_BUNDLE_METADATA',
          'Every exported message needs a nonempty key and English label.',
        );
      }
      final existing = catalog[key];
      return existing != null && existing != label ||
              !key.startsWith('$namespace.')
          ? fallbackKey
          : key;
    }

    final displayNameKey = '$namespace.module.name';
    final descriptionKey = '$namespace.module.description';
    addLabel(displayNameKey, extension.displayName);
    addLabel(descriptionKey, extension.description);
    for (final docType in exportDocTypes) {
      final rawName = docType['name'];
      if (rawName is! String) {
        throw const ExtensionStoreException(
          'INVALID_BUNDLE_METADATA',
          'A DocType needs a stable name before it can be exported.',
        );
      }
      final typeNamespace = '$namespace.${rawName.toLowerCase()}';
      docType['labelKey'] = collisionSafeLabelKey(
        key: docType['labelKey'],
        label: docType['label'],
        fallbackKey: '$namespace.doctype.${rawName.toLowerCase()}.label',
      );
      addLabel(docType['labelKey'], docType['label']);
      final ui = docType['ui'];
      if (ui is Map && ui['pageTitleKey'] is String) {
        ui['pageTitleKey'] = collisionSafeLabelKey(
          key: ui['pageTitleKey'],
          label: ui['pageTitle'],
          fallbackKey: '$namespace.doctype.${rawName.toLowerCase()}.page_title',
        );
        addLabel(ui['pageTitleKey'], ui['pageTitle']);
      }
      if (docType.containsKey('descriptionKey')) {
        docType['descriptionKey'] = collisionSafeLabelKey(
          key: docType['descriptionKey'],
          label: docType['description'],
          fallbackKey:
              '$namespace.doctype.${rawName.toLowerCase()}.description',
        );
        addLabel(docType['descriptionKey'], docType['description']);
      }
      final fields = docType['fields'];
      if (fields is! List) {
        throw const ExtensionStoreException(
          'INVALID_BUNDLE_METADATA',
          'A DocType has an invalid fields definition.',
        );
      }
      for (final rawField in fields) {
        if (rawField is! Map<String, dynamic>) {
          throw const ExtensionStoreException(
            'INVALID_BUNDLE_METADATA',
            'A field has an invalid metadata definition.',
          );
        }
        final rawFieldName = rawField['name'];
        if (rawFieldName is! String) {
          throw const ExtensionStoreException(
            'INVALID_BUNDLE_METADATA',
            'A field needs a stable name before it can be exported.',
          );
        }
        final fieldNamespace =
            '$typeNamespace.field.${rawFieldName.toLowerCase()}';
        rawField['labelKey'] = collisionSafeLabelKey(
          key: rawField['labelKey'],
          label: rawField['label'],
          fallbackKey: '$fieldNamespace.label',
        );
        addLabel(rawField['labelKey'], rawField['label']);
        if (rawField.containsKey('descriptionKey')) {
          rawField['descriptionKey'] = collisionSafeLabelKey(
            key: rawField['descriptionKey'],
            label: rawField['description'],
            fallbackKey: '$fieldNamespace.description',
          );
          addLabel(rawField['descriptionKey'], rawField['description']);
        }
        final enumLabels = rawField['enumLabels'];
        if (enumLabels is Map) {
          for (final entry in enumLabels.entries) {
            final rawLabel = entry.value;
            if (rawLabel is! Map) {
              throw const ExtensionStoreException(
                'INVALID_BUNDLE_METADATA',
                'An enum option has an invalid label definition.',
              );
            }
            final option = entry.key.toString().toLowerCase();
            rawLabel['labelKey'] = collisionSafeLabelKey(
              key: rawLabel['labelKey'],
              label: rawLabel['label'],
              fallbackKey: '$fieldNamespace.enum.$option',
            );
            addLabel(rawLabel['labelKey'], rawLabel['label']);
          }
        }
        if (rawField['childDocType'] case final Map<String, dynamic> child) {
          final childName = child['name'];
          final childLabel = child['label'];
          if (childName is! String || childLabel is! String) {
            throw const ExtensionStoreException(
              'INVALID_BUNDLE_METADATA',
              'A child DocType needs a stable name and label before export.',
            );
          }
          final childNamespace =
              '$fieldNamespace.child.${childName.toLowerCase()}';
          child['labelKey'] = collisionSafeLabelKey(
            key: child['labelKey'],
            label: childLabel,
            fallbackKey: '$childNamespace.label',
          );
          addLabel(child['labelKey'], childLabel);
          final childFields = child['fields'];
          if (childFields is! List) {
            throw const ExtensionStoreException(
              'INVALID_BUNDLE_METADATA',
              'A child DocType has an invalid fields definition.',
            );
          }
          for (final rawChildField in childFields) {
            if (rawChildField is! Map<String, dynamic> ||
                rawChildField['name'] is! String) {
              throw const ExtensionStoreException(
                'INVALID_BUNDLE_METADATA',
                'A child field needs a stable name before it can be exported.',
              );
            }
            final childFieldNamespace =
                '$childNamespace.field.${(rawChildField['name'] as String).toLowerCase()}';
            rawChildField['labelKey'] = collisionSafeLabelKey(
              key: rawChildField['labelKey'],
              label: rawChildField['label'],
              fallbackKey: '$childFieldNamespace.label',
            );
            addLabel(rawChildField['labelKey'], rawChildField['label']);
            if (rawChildField.containsKey('descriptionKey')) {
              rawChildField['descriptionKey'] = collisionSafeLabelKey(
                key: rawChildField['descriptionKey'],
                label: rawChildField['description'],
                fallbackKey: '$childFieldNamespace.description',
              );
              addLabel(
                rawChildField['descriptionKey'],
                rawChildField['description'],
              );
            }
            final childEnumLabels = rawChildField['enumLabels'];
            if (childEnumLabels is Map) {
              for (final entry in childEnumLabels.entries) {
                final rawLabel = entry.value;
                if (rawLabel is! Map) {
                  throw const ExtensionStoreException(
                    'INVALID_BUNDLE_METADATA',
                    'A child enum option has an invalid label definition.',
                  );
                }
                final option = entry.key.toString().toLowerCase();
                rawLabel['labelKey'] = collisionSafeLabelKey(
                  key: rawLabel['labelKey'],
                  label: rawLabel['label'],
                  fallbackKey: '$childFieldNamespace.enum.$option',
                );
                addLabel(rawLabel['labelKey'], rawLabel['label']);
              }
            }
          }
        }
      }
    }
    for (final report in exportReports) {
      addLabel(report['labelKey'], report['label']);
      final aggregates = report['aggregates'];
      if (aggregates is! List) {
        throw const ExtensionStoreException(
          'INVALID_BUNDLE_METADATA',
          'A report needs an aggregate definition.',
        );
      }
      for (final aggregate in aggregates) {
        if (aggregate is! Map<String, dynamic>) {
          throw const ExtensionStoreException(
            'INVALID_BUNDLE_METADATA',
            'A report aggregate has an invalid definition.',
          );
        }
        addLabel(aggregate['labelKey'], aggregate['label']);
      }
    }
    final exportPrintFormats = extension.printFormatDefinitions
        .map((format) => jsonDecode(jsonEncode(format)) as Map<String, dynamic>)
        .toList(growable: false);
    for (final format in exportPrintFormats) {
      addLabel(format['labelKey'], format['label']);
    }

    return ExtensionBundle.fromJson({
      'manifest': {
        'manifestVersion': 0,
        'moduleId': moduleId,
        'version': extension.version,
        'minPlatformApi': platformApiVersion,
        'displayName': extension.displayName,
        'displayNameKey': displayNameKey,
        'description': extension.description,
        'descriptionKey': descriptionKey,
        'englishCatalog':
            'localization/en.${namespace.substring('extension.'.length)}.json',
        'dependencies': extension.dependencies.keys.toList()..sort(),
        'docTypes': exportDocTypes
            .map((type) => type['name'] as String)
            .toList(),
        'entryPoints': exportDocTypes
            .map((type) => type['name'] as String)
            .toList(),
        'commands': <Object>[],
        'requiredCapabilities': <String>[],
        'offline': {'enabled': false, 'allowedCommands': <String>[]},
      },
      'docTypes': exportDocTypes,
      if (exportReports.isNotEmpty) 'reports': exportReports,
      if (exportPrintFormats.isNotEmpty) 'printFormats': exportPrintFormats,
      'dependencyVersions': extension.dependencies,
      'englishCatalog': catalog,
    });
  }

  /// Creates a portable local JSON package with a canonical SHA-256 integrity
  /// checksum. The checksum detects accidental or uncoordinated content edits;
  /// it does not authenticate the package author or replace Host approval.
  Future<Map<String, dynamic>> exportLocalPackage(String moduleId) async {
    final payload = (await exportBundle(moduleId)).toJson();
    final digest = sha256
        .convert(utf8.encode(canonicalJson(payload)))
        .toString();
    return Map.unmodifiable({...payload, 'packageSha256': digest});
  }

  /// Validates an imported local package before preview or persistence.
  /// Current packages require a checksum. The explicit compatibility option
  /// accepts only a legacy manifest-v0 package without one; the UI must obtain
  /// informed confirmation before passing this option.
  ExtensionBundle parseLocalPackage(
    Map<String, dynamic> source, {
    bool allowLegacyWithoutChecksum = false,
  }) {
    final payload = Map<String, dynamic>.from(source)..remove('packageSha256');
    if (source.containsKey('packageSha256')) {
      final supplied = source['packageSha256'];
      final actual = sha256
          .convert(utf8.encode(canonicalJson(payload)))
          .toString();
      if (supplied is! String ||
          !RegExp(r'^[0-9a-f]{64}$').hasMatch(supplied) ||
          supplied != actual) {
        throw const ExtensionStoreException(
          'PACKAGE_DIGEST_MISMATCH',
          'The package checksum does not match its content.',
        );
      }
    } else {
      final manifest = payload['manifest'];
      if (!allowLegacyWithoutChecksum ||
          manifest is! Map ||
          manifest['manifestVersion'] != 0) {
        throw const ExtensionStoreException(
          'PACKAGE_CHECKSUM_REQUIRED',
          'This package has no checksum. Use the explicit legacy compatibility flow only for a trusted source.',
        );
      }
    }
    return ExtensionBundle.fromJson(payload);
  }

  /// Read-only package preflight for an install or update. This check repeats
  /// at install time inside the authoritative transaction.
  Future<LocalPackageUpdatePreview> previewLocalPackageUpdate(
    Map<String, dynamic> source, {
    bool allowLegacyWithoutChecksum = false,
  }) async {
    _ensureOpen();
    _requireLocalPermission('platform.extensions.manage');
    final bundle = parseLocalPackage(
      source,
      allowLegacyWithoutChecksum: allowLegacyWithoutChecksum,
    );
    final extension = await getExtension(bundle.moduleId);
    final dependencies = await previewDependencyActivation(
      bundle.moduleId,
      dependencies: bundle.dependencyVersions,
    );
    final blockers = <String>[];
    final schemaChanges = <String, LocalSchemaChangePreview>{};
    if (extension != null) {
      final versionOrder = compareSemver(bundle.version, extension.version);
      if (versionOrder < 0) {
        blockers.add(
          'VERSION_DOWNGRADE: Installed version cannot move backwards.',
        );
      }
      if (versionOrder == 0) {
        try {
          final installed = await readInstalledBundle(bundle.moduleId);
          if (canonicalJson(installed.toJson()) !=
              canonicalJson(bundle.toJson())) {
            blockers.add(
              'VERSION_CONFLICT: Same-version package content differs.',
            );
          }
        } on Object catch (error) {
          blockers.add('PACKAGE_INTEGRITY: $error');
        }
      }
      if (versionOrder > 0) {
        final customizations = await _database.query(
          _customizationsTable,
          where: 'module_id = ? AND enabled = 1',
          whereArgs: [bundle.moduleId],
          limit: 1,
        );
        if (customizations.isNotEmpty) {
          blockers.add(
            'CUSTOMIZATION_REBASE_REQUIRED: Disable or explicitly rebase application overlays before updating the base release.',
          );
        }
        if (extension.state == ExtensionState.active) {
          blockers.add(
            'DISABLE_BEFORE_UPDATE: Disable the application before updating.',
          );
        }
        final currentTypes = await listDocTypes(bundle.moduleId);
        final currentNames = currentTypes.map((type) => type['name']).toSet();
        final incomingNames = bundle.docTypeJson
            .map((type) => type['name'])
            .toSet();
        if (!incomingNames.containsAll(currentNames)) {
          blockers.add(
            'DESTRUCTIVE_PACKAGE_UPDATE: A package cannot remove an installed DocType or its saved data.',
          );
        }
        try {
          await _database.transaction(
            (transaction) => _validateDependentsForVersion(
              transaction,
              bundle.moduleId,
              bundle.version,
            ),
          );
        } on Object catch (error) {
          blockers.add(error.toString());
        }
        for (final metadata in bundle.docTypeJson) {
          try {
            final preview = await previewDocTypeUpgrade(metadata);
            schemaChanges[metadata['name'] as String] = preview;
            blockers.addAll(preview.blockingReasons);
            if (preview.currentVersion case final currentVersion?
                when preview.nextVersion > currentVersion) {
              final definition = DocTypeDefinition.fromJson(metadata);
              _migrationPath(
                definition,
                fromVersion: currentVersion,
                toVersion: preview.nextVersion,
              );
              await _validateMigrationHistory(
                _database,
                definition: definition,
                installedVersion: currentVersion,
                targetVersion: preview.nextVersion,
              );
            }
          } on Object catch (error) {
            blockers.add(error.toString());
          }
        }
        final inactiveDependencies = dependencies.activationOrder
            .where((id) => id != bundle.moduleId)
            .toList(growable: false);
        if (inactiveDependencies.isNotEmpty) {
          blockers.add(
            'DEPENDENCY_NOT_ACTIVE: Activate dependencies first: ${inactiveDependencies.join(', ')}.',
          );
        }
      }
    }
    blockers.addAll(
      dependencies.issues.map((issue) => '${issue.code}: ${issue.message}'),
    );
    return LocalPackageUpdatePreview(
      moduleId: bundle.moduleId,
      installedVersion: extension?.version,
      packageVersion: bundle.version,
      dependencies: dependencies,
      schemaChanges: Map.unmodifiable(schemaChanges),
      blockingReasons: List.unmodifiable(blockers),
    );
  }

  /// Revalidates package integrity at the persistence boundary, then installs
  /// atomically as a draft. Activation remains an explicit separate action.
  Future<void> installLocalPackage(
    Map<String, dynamic> source, {
    bool allowLegacyWithoutChecksum = false,
  }) async {
    final bundle = parseLocalPackage(
      source,
      allowLegacyWithoutChecksum: allowLegacyWithoutChecksum,
    );
    await installBundle(bundle);
  }

  /// Captures the current draft as an immutable local semantic-version release.
  /// Releasing only records declarative metadata; it never activates the app.
  Future<LocalExtensionRelease> releaseExtensionVersion(String moduleId) async {
    _ensureOpen();
    _requireLocalPermission('platform.extensions.manage');
    return _withLocalDatabaseWriteQueue(_writeQueueKey, () async {
      final extension = await getExtension(moduleId);
      if (extension == null) {
        throw const ExtensionStoreException(
          'UNKNOWN_MODULE',
          'Create the extension before releasing a version.',
        );
      }
      if (extension.state != ExtensionState.draft) {
        throw const ExtensionStoreException(
          'RELEASE_REQUIRES_DRAFT',
          'Disable the extension before capturing an editable draft release.',
        );
      }
      final bundle = await exportBundle(moduleId);
      final snapshot = bundle.toJson();
      final snapshotJson = canonicalJson(snapshot);
      final digest = sha256.convert(utf8.encode(snapshotJson)).toString();
      final now = _now();
      return _database.transaction((transaction) async {
        final sameVersionRows = await transaction.query(
          _extensionVersionsTable,
          where: 'module_id = ? AND version = ?',
          whereArgs: [moduleId, bundle.version],
          limit: 1,
        );
        if (sameVersionRows.isNotEmpty) {
          final previous = _localExtensionReleaseFromRow(
            sameVersionRows.single,
          );
          if (previous.contentSha256 == digest) return previous;
          throw const ExtensionStoreException(
            'RELEASE_VERSION_IMMUTABLE',
            'This semantic version already identifies different content.',
          );
        }
        final historyRows = await transaction.query(
          _extensionVersionsTable,
          columns: ['version'],
          where: 'module_id = ?',
          whereArgs: [moduleId],
        );
        for (final row in historyRows) {
          if (compareSemver(bundle.version, row['version']! as String) <= 0) {
            throw const ExtensionStoreException(
              'VERSION_DOWNGRADE',
              'A new local release must have a higher semantic version.',
            );
          }
        }
        await transaction.insert(_extensionVersionsTable, {
          'module_id': moduleId,
          'version': bundle.version,
          'content_sha256': digest,
          'snapshot_json': snapshotJson,
          'released_at_utc': now,
        });
        return LocalExtensionRelease(
          moduleId: moduleId,
          version: bundle.version,
          contentSha256: digest,
          snapshotJson: immutableJson(snapshot) as Map<String, dynamic>,
          releasedAtUtc: DateTime.parse(now),
        );
      });
    });
  }

  /// Returns validated local releases in semantic version order.
  Future<List<LocalExtensionRelease>> listExtensionVersions(
    String moduleId,
  ) async {
    _ensureOpen();
    _requireLocalPermission('platform.extensions.read');
    final rows = await _database.query(
      _extensionVersionsTable,
      where: 'module_id = ?',
      whereArgs: [moduleId],
    );
    final releases = rows.map(_localExtensionReleaseFromRow).toList()
      ..sort((left, right) => compareSemver(left.version, right.version));
    return List.unmodifiable(releases);
  }

  /// Looks up one release by its stable module ID and semantic version.
  Future<LocalExtensionRelease?> getExtensionVersion(
    String moduleId,
    String version,
  ) async {
    _ensureOpen();
    _requireLocalPermission('platform.extensions.read');
    semverParts(version);
    final rows = await _database.query(
      _extensionVersionsTable,
      where: 'module_id = ? AND version = ?',
      whereArgs: [moduleId, version],
      limit: 1,
    );
    return rows.isEmpty ? null : _localExtensionReleaseFromRow(rows.single);
  }

  Future<LocalExtensionUpdateRecoveryPoint?> getLatestUpdateRecoveryPoint(
    String moduleId,
  ) async {
    _ensureOpen();
    _requireLocalPermission('platform.extensions.read');
    final rows = await _database.query(
      _updateRecoveryTable,
      where: 'module_id = ?',
      whereArgs: [moduleId],
      orderBy: 'created_at_utc DESC, recovery_id DESC',
      limit: 1,
    );
    if (rows.isEmpty) return null;
    try {
      final row = rows.single;
      final decoded = jsonDecode(row['snapshot_json']! as String);
      if (decoded is! Map) {
        throw const FormatException('snapshot is not an object');
      }
      final snapshot = Map<String, dynamic>.from(decoded);
      final digest = sha256
          .convert(utf8.encode(canonicalJson(snapshot)))
          .toString();
      if (digest != row['content_sha256']! as String ||
          snapshot['moduleId'] != moduleId ||
          snapshot['fromVersion'] != row['from_version'] ||
          snapshot['toVersion'] != row['to_version']) {
        throw const FormatException('snapshot identity or checksum mismatch');
      }
      return LocalExtensionUpdateRecoveryPoint(
        recoveryId: row['recovery_id']! as String,
        moduleId: moduleId,
        fromVersion: row['from_version']! as String,
        toVersion: row['to_version']! as String,
        contentSha256: digest,
        snapshot: immutableJson(snapshot) as Map<String, dynamic>,
        createdAtUtc: DateTime.parse(row['created_at_utc']! as String).toUtc(),
      );
    } on Object {
      throw const ExtensionStoreException(
        'UPDATE_RECOVERY_INTEGRITY_FAILED',
        'The latest local update recovery point failed its integrity check.',
      );
    }
  }

  /// Checks whether the installed state still matches the exact post-update
  /// baseline retained with the recovery point. Any subsequent writes make
  /// destructive rollback unsafe until the current data is separately backed
  /// up and reconciled.
  Future<LocalExtensionRollbackPreview> previewLocalExtensionRollback(
    String moduleId, {
    String? recoveryId,
  }) async {
    _ensureOpen();
    _requireLocalPermission('platform.extensions.manage');
    final point = recoveryId == null
        ? await getLatestUpdateRecoveryPoint(moduleId)
        : await _getUpdateRecoveryPoint(moduleId, recoveryId: recoveryId);
    if (point == null) {
      throw const ExtensionStoreException(
        'UPDATE_RECOVERY_POINT_MISSING',
        'No local recovery point exists for this application update.',
      );
    }
    final current = await _currentUpdateState(_database, moduleId);
    final expected = point.snapshot['updatedState'];
    if (expected is! Map) {
      return LocalExtensionRollbackPreview(
        recoveryPoint: point,
        canRollback: false,
        hasWritesSinceUpdate: true,
        blockingReasons: const ['UPDATE_RECOVERY_BASELINE_MISSING'],
      );
    }
    final hasWrites =
        canonicalJson(_rollbackComparableState(current)) !=
        canonicalJson(
          _rollbackComparableState(Map<String, dynamic>.from(expected)),
        );
    final blockers = <String>[];
    if (current['extension'] == null ||
        (current['extension'] as Map)['version'] != point.toVersion) {
      blockers.add('INSTALLED_VERSION_CHANGED');
    }
    if (hasWrites) blockers.add('POST_UPDATE_CHANGES_REQUIRE_BACKUP');
    return LocalExtensionRollbackPreview(
      recoveryPoint: point,
      canRollback: blockers.isEmpty,
      hasWritesSinceUpdate: hasWrites,
      blockingReasons: List.unmodifiable(blockers),
    );
  }

  /// Restores the exact pre-update package, schemas and local records in one
  /// transaction. The recovery point is revalidated and post-update writes
  /// cause a fail-closed refusal; metadata replacement alone is never used.
  Future<void> rollbackLocalExtensionUpdate(
    String moduleId, {
    required String recoveryId,
  }) async {
    _ensureOpen();
    _requireLocalPermission('platform.extensions.manage');
    await _runLocalWriteTransaction((transaction) async {
      final point = await _getUpdateRecoveryPoint(
        moduleId,
        recoveryId: recoveryId,
        executor: transaction,
      );
      if (point == null) {
        throw const ExtensionStoreException(
          'UPDATE_RECOVERY_POINT_MISSING',
          'No local recovery point exists for this application update.',
        );
      }
      final snapshot = point.snapshot;
      final expectedState = snapshot['updatedState'];
      if (expectedState is! Map) {
        throw const ExtensionStoreException(
          'UPDATE_RECOVERY_BASELINE_MISSING',
          'The recovery point has no verified post-update baseline.',
        );
      }
      final current = await _currentUpdateState(transaction, moduleId);
      if (canonicalJson(_rollbackComparableState(current)) !=
          canonicalJson(
            _rollbackComparableState(Map<String, dynamic>.from(expectedState)),
          )) {
        throw const ExtensionStoreException(
          'POST_UPDATE_CHANGES_REQUIRE_BACKUP',
          'Application data changed after this update. Create and verify a local backup before choosing a recovery path.',
        );
      }
      if (current['extension'] == null ||
          (current['extension'] as Map)['version'] != point.toVersion) {
        throw const ExtensionStoreException(
          'INSTALLED_VERSION_CHANGED',
          'The installed application no longer matches this update recovery point.',
        );
      }
      final priorExtension = snapshot['extension'];
      final docTypes = snapshot['docTypes'];
      final records = snapshot['records'];
      final history = snapshot['migrationHistory'];
      final counters = snapshot['numberingCounters'];
      if (priorExtension is! Map ||
          docTypes is! List ||
          records is! List ||
          history is! List ||
          counters is! List) {
        throw const ExtensionStoreException(
          'UPDATE_RECOVERY_SNAPSHOT_INVALID',
          'The update recovery point is incomplete.',
        );
      }
      await _validateDependentsForVersion(
        transaction,
        moduleId,
        point.fromVersion,
      );
      await _validateDependenciesActive(
        transaction,
        _decodeDependencies(priorExtension['dependencies_json']! as String),
      );

      await transaction.delete(
        _recordsTable,
        where: 'module_id = ?',
        whereArgs: [moduleId],
      );
      await transaction.delete(
        _schemaMigrationHistoryTable,
        where: 'module_id = ?',
        whereArgs: [moduleId],
      );
      await transaction.delete(
        _localNumberingTable,
        where: 'module_id = ?',
        whereArgs: [moduleId],
      );
      await transaction.delete(
        _docTypesTable,
        where: 'module_id = ?',
        whereArgs: [moduleId],
      );
      await transaction.update(
        _extensionsTable,
        Map<String, Object?>.from(priorExtension),
        where: 'module_id = ?',
        whereArgs: [moduleId],
      );
      for (final row in docTypes) {
        await transaction.insert(
          _docTypesTable,
          Map<String, Object?>.from(row as Map),
        );
      }
      for (final row in records) {
        await transaction.insert(
          _recordsTable,
          Map<String, Object?>.from(row as Map),
        );
      }
      for (final row in history) {
        await transaction.insert(
          _schemaMigrationHistoryTable,
          Map<String, Object?>.from(row as Map),
        );
      }
      for (final row in counters) {
        await transaction.insert(
          _localNumberingTable,
          Map<String, Object?>.from(row as Map),
        );
      }
      await transaction.delete(
        _updateRecoveryTable,
        where: 'recovery_id = ?',
        whereArgs: [recoveryId],
      );
    });
  }

  Future<LocalExtensionUpdateRecoveryPoint?> _getUpdateRecoveryPoint(
    String moduleId, {
    required String recoveryId,
    DatabaseExecutor? executor,
  }) async {
    final rows = await (executor ?? _database).query(
      _updateRecoveryTable,
      where: 'module_id = ? AND recovery_id = ?',
      whereArgs: [moduleId, recoveryId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    final row = rows.single;
    try {
      final decoded = jsonDecode(row['snapshot_json']! as String);
      if (decoded is! Map) throw const FormatException();
      final snapshot = Map<String, dynamic>.from(decoded);
      final digest = sha256
          .convert(utf8.encode(canonicalJson(snapshot)))
          .toString();
      if (digest != row['content_sha256']! as String ||
          snapshot['moduleId'] != moduleId ||
          snapshot['fromVersion'] != row['from_version'] ||
          snapshot['toVersion'] != row['to_version']) {
        throw const FormatException();
      }
      return LocalExtensionUpdateRecoveryPoint(
        recoveryId: recoveryId,
        moduleId: moduleId,
        fromVersion: row['from_version']! as String,
        toVersion: row['to_version']! as String,
        contentSha256: digest,
        snapshot: immutableJson(snapshot) as Map<String, dynamic>,
        createdAtUtc: DateTime.parse(row['created_at_utc']! as String).toUtc(),
      );
    } on Object {
      throw const ExtensionStoreException(
        'UPDATE_RECOVERY_INTEGRITY_FAILED',
        'The local update recovery point failed its integrity check.',
      );
    }
  }

  Future<Map<String, dynamic>> _currentUpdateState(
    DatabaseExecutor executor,
    String moduleId,
  ) async => {
    'extension': (await executor.query(
      _extensionsTable,
      where: 'module_id = ?',
      whereArgs: [moduleId],
      limit: 1,
    )).map(Map<String, Object?>.from).firstOrNull,
    'docTypes': (await executor.query(
      _docTypesTable,
      where: 'module_id = ?',
      whereArgs: [moduleId],
    )).map(Map<String, Object?>.from).toList(growable: false),
    'records': (await executor.query(
      _recordsTable,
      where: 'module_id = ?',
      whereArgs: [moduleId],
    )).map(Map<String, Object?>.from).toList(growable: false),
    'migrationHistory': (await executor.query(
      _schemaMigrationHistoryTable,
      where: 'module_id = ?',
      whereArgs: [moduleId],
    )).map(Map<String, Object?>.from).toList(growable: false),
    'numberingCounters': (await executor.query(
      _localNumberingTable,
      where: 'module_id = ?',
      whereArgs: [moduleId],
    )).map(Map<String, Object?>.from).toList(growable: false),
  };

  Map<String, dynamic> _rollbackComparableState(Map<String, dynamic> state) {
    final extension = state['extension'];
    if (extension is Map) {
      state['extension'] = Map<String, dynamic>.from(extension)
        ..remove('state')
        ..remove('updated_at_utc');
    }
    return state;
  }

  /// Preflights a stored extension or a package's candidate dependency list.
  /// This is a local-only read; it never fetches dependencies from a network.
  Future<LocalDependencyPreview> previewDependencyActivation(
    String moduleId, {
    Map<String, String>? dependencies,
  }) async {
    _ensureOpen();
    _requireLocalPermission('platform.extensions.read');
    final rows = await _database.query(
      _extensionsTable,
      columns: const [
        'module_id',
        'version',
        'state',
        'installation_state',
        'dependencies_json',
      ],
      orderBy: 'module_id ASC',
    );
    final installed = <String, Map<String, Object?>>{
      for (final row in rows) row['module_id']! as String: row,
    };
    if (dependencies == null && !installed.containsKey(moduleId)) {
      throw const ExtensionStoreException(
        'UNKNOWN_MODULE',
        'Create or import the application before previewing its dependencies.',
      );
    }

    final issues = <LocalDependencyIssue>[];
    void addIssue(
      String code,
      String dependencyId,
      String message,
      List<String> path,
    ) {
      if (issues.any(
        (issue) =>
            issue.code == code &&
            issue.moduleId == dependencyId &&
            issue.path.join('\u0000') == path.join('\u0000'),
      )) {
        return;
      }
      issues.add(
        LocalDependencyIssue(
          code: code,
          moduleId: dependencyId,
          message: message,
          path: List.unmodifiable(path),
        ),
      );
    }

    Map<String, String> candidateDependencies = {};
    if (dependencies != null) {
      if (dependencies.length > 32) {
        addIssue(
          'TOO_MANY_DEPENDENCIES',
          moduleId,
          'An application may declare at most 32 dependencies.',
          [moduleId],
        );
      }
      final orderedDependencies = dependencies.entries.toList()
        ..sort((left, right) => left.key.compareTo(right.key));
      for (final entry in orderedDependencies) {
        if (!isValidModuleId(entry.key) || isReservedModuleId(entry.key)) {
          addIssue(
            'INVALID_DEPENDENCY_ID',
            entry.key,
            'Dependency IDs must use a non-reserved lowercase namespace.',
            [moduleId, entry.key],
          );
          continue;
        }
        if (entry.key == moduleId) {
          addIssue(
            'INVALID_DEPENDENCY',
            entry.key,
            'An application cannot depend on itself.',
            [moduleId, entry.key],
          );
          continue;
        }
        try {
          semverParts(entry.value);
        } on ContractError {
          addIssue(
            'INVALID_DEPENDENCY_VERSION',
            entry.key,
            'Use a compatible minimum version in major.minor.patch form.',
            [moduleId, entry.key],
          );
          continue;
        }
        candidateDependencies[entry.key] = entry.value;
      }
    } else {
      try {
        candidateDependencies = _decodeDependencies(
          installed[moduleId]!['dependencies_json']! as String,
        );
      } on Object {
        addIssue(
          'INVALID_DEPENDENCY_METADATA',
          moduleId,
          'Stored dependency metadata is invalid and needs repair.',
          [moduleId],
        );
      }
    }

    final graph = <String, Map<String, String>>{};
    for (final row in rows) {
      final id = row['module_id']! as String;
      try {
        graph[id] = _decodeDependencies(row['dependencies_json']! as String);
      } on Object {
        addIssue(
          'INVALID_DEPENDENCY_METADATA',
          id,
          'Stored dependency metadata is invalid and needs repair.',
          [moduleId, id],
        );
        graph[id] = const {};
      }
    }
    graph[moduleId] = candidateDependencies;

    final visiting = <String>[];
    final visited = <String>{};
    final activationOrder = <String>[];
    void visit(String current) {
      if (visiting.contains(current)) {
        final cycleStart = visiting.indexOf(current);
        final cycle = [...visiting.skip(cycleStart), current];
        addIssue(
          'DEPENDENCY_CYCLE',
          current,
          'Dependency cycle: ${cycle.join(' → ')}.',
          cycle,
        );
        return;
      }
      if (!visited.add(current)) return;
      visiting.add(current);
      final dependencies = graph[current] ?? const <String, String>{};
      final orderedDependencies = dependencies.entries.toList()
        ..sort((left, right) => left.key.compareTo(right.key));
      for (final entry in orderedDependencies) {
        final dependency = installed[entry.key];
        if (dependency == null) {
          addIssue(
            'MISSING_DEPENDENCY',
            entry.key,
            'Install ${entry.key} on this device before activating $moduleId.',
            [...visiting, entry.key],
          );
          continue;
        }
        if (dependency['installation_state'] == 'UNINSTALLED') {
          addIssue(
            'DEPENDENCY_NOT_INSTALLED',
            entry.key,
            'Reinstall ${entry.key} on this device before activating $moduleId.',
            [...visiting, entry.key],
          );
          continue;
        }
        var compatible = false;
        try {
          compatible = _versionSatisfies(
            dependency['version']! as String,
            entry.value,
          );
        } on Object {
          addIssue(
            'INVALID_DEPENDENCY_VERSION',
            entry.key,
            'The version requirement for ${entry.key} is invalid.',
            [...visiting, entry.key],
          );
        }
        if (!compatible) {
          addIssue(
            'INCOMPATIBLE_DEPENDENCY',
            entry.key,
            '${entry.key} ${dependency['version']} does not satisfy the compatible minimum ${entry.value}.',
            [...visiting, entry.key],
          );
        }
        visit(entry.key);
      }
      visiting.removeLast();
      final currentRow = installed[current];
      if (current != moduleId &&
          currentRow?['state'] != ExtensionState.active.databaseValue) {
        activationOrder.add(current);
      }
    }

    if (!isValidModuleId(moduleId) || isReservedModuleId(moduleId)) {
      addIssue(
        'INVALID_MODULE_ID',
        moduleId,
        'Application IDs must use a non-reserved lowercase namespace.',
        [moduleId],
      );
    }
    visit(moduleId);
    final root = installed[moduleId];
    if (root == null || root['state'] != ExtensionState.active.databaseValue) {
      activationOrder.add(moduleId);
    }
    return LocalDependencyPreview(
      rootModuleId: moduleId,
      activationOrder: issues.isEmpty
          ? List.unmodifiable(activationOrder)
          : const [],
      issues: List.unmodifiable(issues),
    );
  }

  /// Installs or upgrades a metadata-only package atomically.
  /// Executable content is rejected by ExtensionBundle before this method can
  /// be called. A new package remains a local draft; an existing disabled
  /// package is migrated and reactivated in the same transaction.
  Future<void> installBundle(
    ExtensionBundle bundle, {
    bool requireNewApplication = false,
  }) async {
    _ensureOpen();
    _requireLocalPermission('platform.extensions.manage');
    if (compareSemver(platformApiVersion, bundle.manifest.minPlatformApi) < 0) {
      throw const ExtensionStoreException(
        'INCOMPATIBLE_PLATFORM',
        'This Ventio version does not satisfy the package platform requirement.',
      );
    }
    final moduleId = bundle.moduleId;
    final displayName = bundle.manifest.displayName;
    final description = bundle.manifestJson['description'] as String? ?? '';
    final dependencies = bundle.dependencyVersions;
    final incomingByName = <String, Map<String, dynamic>>{
      for (final json in bundle.docTypeJson) json['name'] as String: json,
    };
    final incomingReports = canonicalJson(bundle.reportJson);
    final incomingPrintFormats = canonicalJson(bundle.printFormatJson);
    final now = _now();
    String? updateRecoveryId;

    await _runLocalWriteTransaction((transaction) async {
      final modules = await transaction.query(
        _extensionsTable,
        where: 'module_id = ?',
        whereArgs: [moduleId],
        limit: 1,
      );
      if (requireNewApplication && modules.isNotEmpty) {
        throw const ExtensionStoreException(
          'APPLICATION_ID_COLLISION',
          'An application with this ID already exists on this device.',
        );
      }
      await _validateDependencyGraph(
        transaction,
        moduleId: moduleId,
        dependencies: dependencies,
      );
      await _validateDependencyTargets(transaction, dependencies);

      final existingByName = <String, Map<String, dynamic>>{};
      if (modules.isNotEmpty) {
        final current = LocalExtension.fromRow(modules.single);
        final currentRows = await transaction.query(
          _docTypesTable,
          columns: const ['doctype_name', 'metadata_json'],
          where: 'module_id = ?',
          whereArgs: [moduleId],
        );
        for (final row in currentRows) {
          existingByName[row['doctype_name']! as String] = _decodeMap(
            row['metadata_json'],
          );
        }
        if (incomingByName.keys.toSet().containsAll(existingByName.keys) ==
            false) {
          throw const ExtensionStoreException(
            'DESTRUCTIVE_PACKAGE_UPDATE',
            'A package cannot remove an installed DocType or its saved data.',
          );
        }
        final versionOrder = compareSemver(bundle.version, current.version);
        if (versionOrder < 0) {
          throw const ExtensionStoreException(
            'VERSION_DOWNGRADE',
            'Installed extension versions cannot move backwards.',
          );
        }
        if (versionOrder > 0) {
          final customizations = await transaction.query(
            _customizationsTable,
            where: 'module_id = ? AND enabled = 1',
            whereArgs: [moduleId],
            limit: 1,
          );
          if (customizations.isNotEmpty) {
            throw const ExtensionStoreException(
              'CUSTOMIZATION_REBASE_REQUIRED',
              'Disable or rebase active application customizations before updating the base package.',
            );
          }
        }
        for (final entry in existingByName.entries) {
          final next = incomingByName[entry.key]!;
          final overlayRows = await transaction.query(
            _docTypesTable,
            columns: const [_customFieldsJsonColumn],
            where: 'module_id = ? AND doctype_name = ?',
            whereArgs: [moduleId, entry.key],
            limit: 1,
          );
          final customFields = overlayRows.isEmpty
              ? const <Map<String, dynamic>>[]
              : _customFieldsFromStorage(
                  overlayRows.single[_customFieldsJsonColumn],
                  moduleId: moduleId,
                  docTypeName: entry.key,
                );
          final previousDefinition = DocTypeDefinition.fromJson(
            _effectiveDocTypeMetadata(entry.value, customFields),
          );
          final nextDefinition = DocTypeDefinition.fromJson(
            _effectiveDocTypeMetadata(next, customFields),
          );
          _validateDefinition(nextDefinition);
          if (nextDefinition.schemaVersion < previousDefinition.schemaVersion) {
            throw const ExtensionStoreException(
              'SCHEMA_VERSION_DOWNGRADE',
              'DocType schema versions cannot move backwards.',
            );
          }
          if (nextDefinition.schemaVersion ==
                  previousDefinition.schemaVersion &&
              canonicalJson(next) != canonicalJson(entry.value)) {
            throw const ExtensionStoreException(
              'SCHEMA_VERSION_REQUIRED',
              'Changed DocType metadata requires a higher schema version.',
            );
          }
          if (nextDefinition.schemaVersion > previousDefinition.schemaVersion) {
            _validateNonDestructiveUpgrade(previousDefinition, nextDefinition);
          }
        }

        if (versionOrder == 0) {
          final unchanged =
              current.displayName == displayName &&
              current.description == description &&
              canonicalJson(current.reportDefinitions) == incomingReports &&
              canonicalJson(current.printFormatDefinitions) ==
                  incomingPrintFormats &&
              _sameDependencies(current.dependencies, dependencies) &&
              incomingByName.length == existingByName.length &&
              incomingByName.entries.every(
                (entry) =>
                    existingByName.containsKey(entry.key) &&
                    canonicalJson(entry.value) ==
                        canonicalJson(existingByName[entry.key]),
              );
          if (unchanged) {
            final original = modules.single['installed_bundle_json'] as String?;
            if (original != null &&
                canonicalJson(_decodeMap(original)) !=
                    canonicalJson(bundle.toJson())) {
              throw const ExtensionStoreException(
                'VERSION_CONFLICT',
                'Package contents changed without increasing the extension version.',
              );
            }
            if (original == null) {
              await transaction.update(
                _extensionsTable,
                {
                  'installed_bundle_json': canonicalJson(bundle.toJson()),
                  if (modules.single['installation_state'] == 'UNINSTALLED')
                    'installation_state': 'INSTALLED',
                  if (modules.single['installation_state'] == 'UNINSTALLED')
                    'state': ExtensionState.draft.databaseValue,
                  'updated_at_utc': _now(),
                },
                where: 'module_id = ?',
                whereArgs: [moduleId],
              );
            } else if (modules.single['installation_state'] == 'UNINSTALLED') {
              await transaction.update(
                _extensionsTable,
                {
                  'installation_state': 'INSTALLED',
                  'state': ExtensionState.draft.databaseValue,
                  'updated_at_utc': _now(),
                },
                where: 'module_id = ?',
                whereArgs: [moduleId],
              );
            }
            return;
          }
          throw const ExtensionStoreException(
            'VERSION_CONFLICT',
            'Package contents changed without increasing the extension version.',
          );
        }
        if (current.state == ExtensionState.active) {
          throw const ExtensionStoreException(
            'DISABLE_BEFORE_UPDATE',
            'Disable the local extension before installing an update.',
          );
        }
        await _validateDependentsForVersion(
          transaction,
          moduleId,
          bundle.version,
        );
        await _validateDependenciesActive(transaction, dependencies);
        final recoverySnapshot = <String, dynamic>{
          'formatVersion': 1,
          'moduleId': moduleId,
          'fromVersion': current.version,
          'toVersion': bundle.version,
          'extension': Map<String, Object?>.from(modules.single),
          'docTypes': (await transaction.query(
            _docTypesTable,
            where: 'module_id = ?',
            whereArgs: [moduleId],
          )).map(Map<String, Object?>.from).toList(growable: false),
          'records': (await transaction.query(
            _recordsTable,
            where: 'module_id = ?',
            whereArgs: [moduleId],
          )).map(Map<String, Object?>.from).toList(growable: false),
          'migrationHistory': (await transaction.query(
            _schemaMigrationHistoryTable,
            where: 'module_id = ?',
            whereArgs: [moduleId],
          )).map(Map<String, Object?>.from).toList(growable: false),
          'numberingCounters': (await transaction.query(
            _localNumberingTable,
            where: 'module_id = ?',
            whereArgs: [moduleId],
          )).map(Map<String, Object?>.from).toList(growable: false),
        };
        final recoveryJson = canonicalJson(recoverySnapshot);
        updateRecoveryId = _newLocalIdentityId();
        await transaction.insert(_updateRecoveryTable, {
          'recovery_id': updateRecoveryId,
          'module_id': moduleId,
          'from_version': current.version,
          'to_version': bundle.version,
          'snapshot_json': recoveryJson,
          'content_sha256': sha256
              .convert(utf8.encode(recoveryJson))
              .toString(),
          'created_at_utc': now,
        });
        await transaction.update(
          _extensionsTable,
          {
            'display_name': displayName,
            'description': description,
            'version': bundle.version,
            'state': ExtensionState.active.databaseValue,
            'dependencies_json': canonicalJson(dependencies),
            'reports_json': incomingReports,
            'print_formats_json': incomingPrintFormats,
            'installed_bundle_json': canonicalJson(bundle.toJson()),
            'installation_state': 'INSTALLED',
            'updated_at_utc': now,
          },
          where: 'module_id = ?',
          whereArgs: [moduleId],
        );
      } else {
        await transaction.insert(_extensionsTable, {
          'module_id': moduleId,
          'display_name': displayName,
          'description': description,
          'version': bundle.version,
          'dependencies_json': canonicalJson(dependencies),
          'reports_json': incomingReports,
          'print_formats_json': incomingPrintFormats,
          'installed_bundle_json': canonicalJson(bundle.toJson()),
          'state': ExtensionState.draft.databaseValue,
          'created_at_utc': now,
          'updated_at_utc': now,
        });
      }

      final knownNames = <String>{
        ...existingByName.keys,
        ...incomingByName.keys,
      };
      for (final entry in incomingByName.entries) {
        final definition = DocTypeDefinition.fromJson(entry.value);
        _validateDefinition(definition);
        _validateRelationshipDeclarations(entry.value, knownNames);
        if (definition.allFields.any(
          (field) =>
              field.type == 'reference' &&
              !knownNames.contains(field.referenceTo),
        )) {
          throw ExtensionStoreException(
            'UNKNOWN_RELATION_TARGET',
            '${definition.name} refers to a DocType outside the installed package.',
          );
        }
        final previous = existingByName[entry.key];
        if (previous != null) {
          await _validateRelationshipChanges(
            transaction,
            moduleId: moduleId,
            sourceDocType: entry.key,
            previousMetadata: previous,
            nextMetadata: entry.value,
          );
        }
        if (previous == null) {
          await transaction.insert(_docTypesTable, {
            'module_id': moduleId,
            'doctype_name': entry.key,
            'schema_version': definition.schemaVersion,
            'metadata_json': canonicalJson(entry.value),
          });
        } else if (canonicalJson(previous) != canonicalJson(entry.value)) {
          final overlayRows = await transaction.query(
            _docTypesTable,
            columns: const [_customFieldsJsonColumn],
            where: 'module_id = ? AND doctype_name = ?',
            whereArgs: [moduleId, entry.key],
            limit: 1,
          );
          final customFields = overlayRows.isEmpty
              ? const <Map<String, dynamic>>[]
              : _customFieldsFromStorage(
                  overlayRows.single[_customFieldsJsonColumn],
                  moduleId: moduleId,
                  docTypeName: entry.key,
                );
          final previousDefinition = DocTypeDefinition.fromJson(
            _effectiveDocTypeMetadata(previous, customFields),
          );
          final nextDefinition = DocTypeDefinition.fromJson(
            _effectiveDocTypeMetadata(entry.value, customFields),
          );
          final migrationPath = _migrationPath(
            nextDefinition,
            fromVersion: previousDefinition.schemaVersion,
            toVersion: nextDefinition.schemaVersion,
          );
          await _validateMigrationHistory(
            transaction,
            definition: nextDefinition,
            installedVersion: previousDefinition.schemaVersion,
            targetVersion: nextDefinition.schemaVersion,
          );
          final migratedCounts = await _migrateLocalRecords(
            transaction,
            previousDefinition: previousDefinition,
            nextDefinition: nextDefinition,
            now: now,
          );
          await _recordSchemaMigrations(
            transaction,
            moduleId: moduleId,
            docTypeName: entry.key,
            path: migrationPath,
            migratedCounts: migratedCounts,
            appliedAtUtc: now,
          );
          await transaction.update(
            _docTypesTable,
            {
              'schema_version': definition.schemaVersion,
              'metadata_json': canonicalJson(entry.value),
            },
            where: 'module_id = ? AND doctype_name = ?',
            whereArgs: [moduleId, entry.key],
          );
        }
      }
      if (updateRecoveryId != null) {
        final rows = await transaction.query(
          _updateRecoveryTable,
          columns: const ['snapshot_json'],
          where: 'recovery_id = ?',
          whereArgs: [updateRecoveryId],
          limit: 1,
        );
        if (rows.length != 1) {
          throw const ExtensionStoreException(
            'UPDATE_RECOVERY_POINT_MISSING',
            'The update recovery point could not be finalized.',
          );
        }
        final recoverySnapshot = Map<String, dynamic>.from(
          _decodeMap(rows.single['snapshot_json']),
        )..['updatedState'] = await _currentUpdateState(transaction, moduleId);
        final recoveryJson = canonicalJson(recoverySnapshot);
        await transaction.update(
          _updateRecoveryTable,
          {
            'snapshot_json': recoveryJson,
            'content_sha256': sha256
                .convert(utf8.encode(recoveryJson))
                .toString(),
          },
          where: 'recovery_id = ?',
          whereArgs: [updateRecoveryId],
        );
      }
    });
  }

  Future<void> updateExtensionDetails({
    required String moduleId,
    required String displayName,
    required String description,
    required String version,
    Map<String, String>? dependencies,
  }) async {
    _ensureOpen();
    _requireLocalPermission('platform.extensions.manage');
    final name = displayName.trim();
    final summary = description.trim();
    semverParts(version);
    if (name.isEmpty || name.length > 120 || summary.length > 2000) {
      throw const ExtensionStoreException(
        'INVALID_EXTENSION_DETAILS',
        'Enter a name up to 120 characters and a description up to 2,000 characters.',
      );
    }
    await _runLocalWriteTransaction((transaction) async {
      final rows = await transaction.query(
        _extensionsTable,
        where: 'module_id = ?',
        whereArgs: [moduleId],
        limit: 1,
      );
      if (rows.isEmpty) throw StateError('Unknown extension: $moduleId');
      final existing = LocalExtension.fromRow(rows.single);
      if (compareSemver(version, existing.version) < 0) {
        throw const ExtensionStoreException(
          'VERSION_DOWNGRADE',
          'Extension versions cannot move backwards.',
        );
      }
      final nextDependencies = _normalizeDependencies(
        moduleId,
        dependencies ?? existing.dependencies,
      );
      if (existing.state == ExtensionState.active &&
          !_sameDependencies(existing.dependencies, nextDependencies)) {
        throw const ExtensionStoreException(
          'DISABLE_BEFORE_DEPENDENCY_CHANGE',
          'Disable the extension before changing its dependencies.',
        );
      }
      await _validateDependencyGraph(
        transaction,
        moduleId: moduleId,
        dependencies: nextDependencies,
      );
      await _validateDependencyTargets(transaction, nextDependencies);
      await _validateDependentsForVersion(transaction, moduleId, version);
      await transaction.update(
        _extensionsTable,
        {
          'display_name': name,
          'description': summary,
          'version': version,
          'dependencies_json': canonicalJson(nextDependencies),
          'updated_at_utc': _now(),
        },
        where: 'module_id = ?',
        whereArgs: [moduleId],
      );
    });
  }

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

  Future<List<LocalSchemaMigrationHistoryEntry>> listSchemaMigrationHistory(
    String moduleId,
    String docTypeName,
  ) async {
    _ensureOpen();
    _requireLocalPermission('platform.extensions.read');
    final rows = await _database.query(
      _schemaMigrationHistoryTable,
      where: 'module_id = ? AND doctype_name = ?',
      whereArgs: [moduleId, docTypeName],
      orderBy: 'from_version ASC',
    );
    return List.unmodifiable(
      rows.map(LocalSchemaMigrationHistoryEntry.fromRow),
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

  Future<void> saveDocType(Map<String, dynamic> metadata) async {
    _ensureOpen();
    _requireLocalPermission('platform.extensions.manage');
    final input = jsonDecode(jsonEncode(metadata)) as Map<String, dynamic>;
    if (input.containsKey('customFields') && input['customFields'] is! List) {
      throw const ExtensionStoreException(
        'INVALID_CUSTOM_FIELD_OVERLAY',
        'Custom fields must be a declarative field list.',
      );
    }
    if (input['customFields'] is List &&
        input['moduleId'] is String &&
        input['name'] is String) {
      final rows = await _database.query(
        _docTypesTable,
        columns: const [_customFieldsJsonColumn],
        where: 'module_id = ? AND doctype_name = ?',
        whereArgs: [input['moduleId'], input['name']],
        limit: 1,
      );
      if (rows.isNotEmpty) {
        final previousFields = _customFieldsFromStorage(
          rows.single[_customFieldsJsonColumn],
          moduleId: input['moduleId']! as String,
          docTypeName: input['name']! as String,
        );
        final nextNames = (input['customFields'] as List)
            .whereType<Map>()
            .map((field) => field['name'])
            .whereType<String>()
            .toSet();
        final removedNames = previousFields
            .map((field) => field['name'] as String)
            .where((name) => !nextNames.contains(name))
            .toSet();
        _removeCustomFieldsFromLayout(input, removedNames);
      }
    }
    if (input['customFields'] is List && input['fields'] is List) {
      final customNames = (input['customFields'] as List)
          .whereType<Map>()
          .map((field) => field['name'])
          .whereType<String>()
          .toSet();
      final counts = <String, int>{};
      for (final field in (input['fields'] as List).whereType<Map>()) {
        final name = field['name'];
        if (name is String && customNames.contains(name)) {
          counts.update(name, (count) => count + 1, ifAbsent: () => 1);
        }
      }
      if (counts.values.any((count) => count > 1)) {
        throw const ExtensionStoreException(
          'CUSTOM_FIELD_ID_COLLISION',
          'A custom field ID cannot occur more than once in the effective schema.',
        );
      }
    }
    final definition = DocTypeDefinition.fromJson(input);
    if (definition.kind != 'operational') {
      throw const ExtensionStoreException(
        'UNSUPPORTED_DOCTYPE_KIND',
        'Only operational DocTypes are supported by the local data engine.',
      );
    }
    _validateDefinition(definition);
    final now = _now();
    await _runLocalWriteTransaction(
      (transaction) => _saveDocTypeInTransaction(
        transaction,
        input: input,
        definition: definition,
        now: now,
      ),
    );
  }

  Future<void> _saveDocTypeInTransaction(
    Transaction transaction, {
    required Map<String, dynamic> input,
    required DocTypeDefinition definition,
    required String now,
  }) async {
    final moduleId = definition.moduleId;
    final activeOverlays = await transaction.query(
      _customizationsTable,
      where: 'module_id = ? AND enabled = 1',
      whereArgs: [moduleId],
      limit: 1,
    );
    if (activeOverlays.isNotEmpty) {
      throw const ExtensionStoreException(
        'CUSTOMIZATION_REBASE_REQUIRED',
        'Disable active customization overlays before changing base metadata.',
      );
    }
    await _validateStoredHierarchyGraph(transaction, definition);
    final extensions = await transaction.query(
      _extensionsTable,
      where: 'module_id = ?',
      whereArgs: [moduleId],
      limit: 1,
    );
    if (extensions.isEmpty) {
      throw const ExtensionStoreException(
        'UNKNOWN_MODULE',
        'Create the extension before adding DocTypes.',
      );
    }
    final oldRows = await transaction.query(
      _docTypesTable,
      columns: const ['metadata_json', _customFieldsJsonColumn],
      where: 'module_id = ? AND doctype_name = ?',
      whereArgs: [moduleId, definition.name],
      limit: 1,
    );
    final knownRows = await transaction.query(
      _docTypesTable,
      columns: const ['doctype_name'],
      where: 'module_id = ?',
      whereArgs: [moduleId],
    );
    final knownNames =
        knownRows.map((row) => row['doctype_name']! as String).toSet()
          ..add(definition.name);
    _validateRelationshipDeclarations(input, knownNames);
    for (final field in definition.allFields.where(
      (item) => item.type == 'reference',
    )) {
      if (!knownNames.contains(field.referenceTo)) {
        throw ExtensionStoreException(
          'UNKNOWN_RELATION_TARGET',
          '${field.name} refers to an unknown DocType: ${field.referenceTo}',
        );
      }
    }

    final previousBaseJson = oldRows.isEmpty
        ? null
        : _decodeMap(oldRows.single['metadata_json']);
    if (previousBaseJson != null) {
      await _validateRelationshipChanges(
        transaction,
        moduleId: moduleId,
        sourceDocType: definition.name,
        previousMetadata: previousBaseJson,
        nextMetadata: input,
      );
    }
    final previousCustomFields = oldRows.isEmpty
        ? const <Map<String, dynamic>>[]
        : _customFieldsFromStorage(
            oldRows.single[_customFieldsJsonColumn],
            moduleId: moduleId,
            docTypeName: definition.name,
          );
    final customFields = input.containsKey('customFields')
        ? (input['customFields'] as List)
              .map((item) {
                if (item is! Map) {
                  throw const ExtensionStoreException(
                    'INVALID_CUSTOM_FIELD_OVERLAY',
                    'Custom fields must be metadata objects.',
                  );
                }
                return Map<String, dynamic>.from(item);
              })
              .toList(growable: false)
        : previousCustomFields;
    final customNames = customFields
        .map((field) => field['name'] as String?)
        .whereType<String>()
        .toSet();
    if (previousBaseJson == null && customFields.isNotEmpty) {
      throw const ExtensionStoreException(
        'CUSTOMIZATION_BASE_REQUIRED',
        'Add custom fields to an existing DocType base definition.',
      );
    }
    if (previousBaseJson != null) {
      final previousBaseNames = (previousBaseJson['fields'] as List)
          .whereType<Map>()
          .map((field) => field['name'])
          .whereType<String>()
          .toSet();
      if (customNames.intersection(previousBaseNames).isNotEmpty) {
        throw const ExtensionStoreException(
          'CUSTOM_FIELD_ID_COLLISION',
          'A base field cannot be reassigned to the custom-field overlay.',
        );
      }
    }
    final incomingFields = (input['fields'] as List)
        .map((item) => Map<String, dynamic>.from(item as Map))
        .toList(growable: false);
    for (final custom in customFields) {
      final matches = incomingFields
          .where((field) => field['name'] == custom['name'])
          .toList(growable: false);
      if (matches.length != 1 ||
          canonicalJson(matches.single) != canonicalJson(custom)) {
        throw const ExtensionStoreException(
          'INVALID_CUSTOM_FIELD_OVERLAY',
          'The effective field list must match its custom-field overlay.',
        );
      }
    }
    final baseMetadata = Map<String, dynamic>.from(input)
      ..remove('customFields')
      ..['fields'] = incomingFields
          .where((field) => !customNames.contains(field['name']))
          .toList(growable: false);
    final customLayoutNames = {
      ...previousCustomFields.map((field) => field['name'] as String),
      ...customNames,
    };
    _removeCustomFieldsFromLayout(baseMetadata, customLayoutNames);
    final candidateBase = DocTypeDefinition.fromJson(baseMetadata);
    _validateDefinition(candidateBase);
    _validateCustomFieldOverlay(candidateBase, customFields);
    await _validateCustomFieldTransition(
      transaction,
      moduleId: moduleId,
      docTypeName: definition.name,
      previousFields: previousCustomFields,
      nextFields: customFields,
    );

    final sameBase =
        previousBaseJson != null &&
        _sameBaseExceptGeneratedVersion(previousBaseJson, baseMetadata);
    final nextBaseJson = sameBase ? previousBaseJson : baseMetadata;
    final nextBase = DocTypeDefinition.fromJson(nextBaseJson);
    final baseChanged =
        previousBaseJson != null &&
        canonicalJson(previousBaseJson) != canonicalJson(nextBaseJson);
    final nextDefinition = DocTypeDefinition.fromJson(
      _effectiveDocTypeMetadata(nextBaseJson, customFields),
    );
    _validateDefinition(nextDefinition);

    if (nextDefinition.namingSeries != null) {
      await _validateNumberingHistory(
        transaction,
        series: nextDefinition.namingSeries!,
        moduleId: moduleId,
        docTypeName: definition.name,
      );
      await _validateExistingNumberingRecords(transaction, nextDefinition);
      if (previousBaseJson != null) {
        final previousSeries = DocTypeDefinition.fromJson(
          previousBaseJson,
        ).namingSeries;
        if (previousSeries != null &&
            canonicalJson(previousSeries.toJson()) !=
                canonicalJson(nextDefinition.namingSeries!.toJson())) {
          final records = await transaction.query(
            _recordsTable,
            columns: const ['record_id'],
            where: 'module_id = ? AND doctype_name = ?',
            whereArgs: [moduleId, definition.name],
            limit: 1,
          );
          if (records.isNotEmpty) {
            throw const ExtensionStoreException(
              'NUMBERING_CONFIGURATION_CONFLICT',
              'A numbering series cannot be changed after records have been created.',
            );
          }
        }
      }
    }

    if (oldRows.isNotEmpty) {
      final previousBase = DocTypeDefinition.fromJson(previousBaseJson!);
      if (baseChanged) {
        if (nextBase.schemaVersion <= previousBase.schemaVersion) {
          throw const ExtensionStoreException(
            'SCHEMA_VERSION_REQUIRED',
            'A saved DocType update must increase its schema version.',
          );
        }
        final retainedPrevious = _effectiveDocTypeMetadata(
          previousBaseJson,
          previousCustomFields
              .where((field) => customNames.contains(field['name']))
              .toList(growable: false),
        );
        final previousForUpgrade = DocTypeDefinition.fromJson(retainedPrevious);
        _validateNonDestructiveUpgrade(previousForUpgrade, nextDefinition);
        final migrationPath = _migrationPath(
          nextDefinition,
          fromVersion: previousForUpgrade.schemaVersion,
          toVersion: nextDefinition.schemaVersion,
        );
        await _validateMigrationHistory(
          transaction,
          definition: nextDefinition,
          installedVersion: previousForUpgrade.schemaVersion,
          targetVersion: nextDefinition.schemaVersion,
        );
        final migratedCounts = await _migrateLocalRecords(
          transaction,
          previousDefinition: previousForUpgrade,
          nextDefinition: nextDefinition,
          now: now,
        );
        await _recordSchemaMigrations(
          transaction,
          moduleId: moduleId,
          docTypeName: definition.name,
          path: migrationPath,
          migratedCounts: migratedCounts,
          appliedAtUtc: now,
        );
        await _validateStoredHierarchyGraph(transaction, nextDefinition);
        await _validateExistingUniqueConstraints(transaction, nextDefinition);
        final module = LocalExtension.fromRow(extensions.single);
        await transaction.update(
          _extensionsTable,
          {'version': _nextPatch(module.version), 'updated_at_utc': now},
          where: 'module_id = ?',
          whereArgs: [moduleId],
        );
        await transaction.update(
          _docTypesTable,
          {
            'schema_version': nextBase.schemaVersion,
            'metadata_json': canonicalJson(nextBaseJson),
          },
          where: 'module_id = ? AND doctype_name = ?',
          whereArgs: [moduleId, definition.name],
        );
      }
      final previousCustomJson = _encodeCustomFields(
        moduleId: moduleId,
        docTypeName: definition.name,
        fields: previousCustomFields,
      );
      final nextCustomJson = _encodeCustomFields(
        moduleId: moduleId,
        docTypeName: definition.name,
        fields: customFields,
      );
      if (previousCustomJson != nextCustomJson) {
        await transaction.update(
          _docTypesTable,
          {_customFieldsJsonColumn: nextCustomJson},
          where: 'module_id = ? AND doctype_name = ?',
          whereArgs: [moduleId, definition.name],
        );
      }
      return;
    }

    await transaction.insert(_docTypesTable, {
      'module_id': moduleId,
      'doctype_name': definition.name,
      'schema_version': nextBase.schemaVersion,
      'metadata_json': canonicalJson(nextBaseJson),
      _customFieldsJsonColumn: _encodeCustomFields(
        moduleId: moduleId,
        docTypeName: definition.name,
        fields: customFields,
      ),
    });
    if (knownRows.isNotEmpty) {
      final module = LocalExtension.fromRow(extensions.single);
      await transaction.update(
        _extensionsTable,
        {'version': _nextPatch(module.version), 'updated_at_utc': now},
        where: 'module_id = ?',
        whereArgs: [moduleId],
      );
    }
  }

  List<Map<String, dynamic>> _customFieldsFromStorage(
    Object? value, {
    required String moduleId,
    required String docTypeName,
  }) {
    if (value == null || value == '[]') return const [];
    if (value is! String) {
      throw const ExtensionStoreException(
        'INVALID_CUSTOM_FIELD_OVERLAY',
        'Stored custom-field metadata is invalid.',
      );
    }
    final decoded = jsonDecode(value);
    if (decoded is List && decoded.isEmpty) return const [];
    if (decoded is! Map ||
        decoded['contractVersion'] != 1 ||
        decoded['moduleId'] != moduleId ||
        decoded['docType'] != docTypeName ||
        decoded['fields'] is! List) {
      throw const ExtensionStoreException(
        'INVALID_CUSTOM_FIELD_OVERLAY',
        'Stored custom-field ownership or contract version is invalid.',
      );
    }
    final rawFields = decoded['fields'] as List;
    if (rawFields.length > 20 || rawFields.any((field) => field is! Map)) {
      throw const ExtensionStoreException(
        'INVALID_CUSTOM_FIELD_OVERLAY',
        'Stored custom fields exceed the limit or contain invalid metadata.',
      );
    }
    return List.unmodifiable(
      rawFields.map((field) => Map<String, dynamic>.from(field as Map)),
    );
  }

  String _encodeCustomFields({
    required String moduleId,
    required String docTypeName,
    required List<Map<String, dynamic>> fields,
  }) => fields.isEmpty
      ? '[]'
      : canonicalJson({
          'contractVersion': 1,
          'moduleId': moduleId,
          'docType': docTypeName,
          'fields': fields,
        });

  Map<String, dynamic> _effectiveDocTypeMetadata(
    Map<String, dynamic> baseMetadata,
    List<Map<String, dynamic>> customFields,
  ) {
    final result = Map<String, dynamic>.from(baseMetadata);
    result.remove('customFields');
    if (customFields.isEmpty) return result;
    final fields = (baseMetadata['fields'] as List)
        .map((field) => Map<String, dynamic>.from(field as Map))
        .toList();
    final names = fields.map((field) => field['name'] as String).toSet();
    for (final custom in customFields) {
      final name = custom['name'];
      if (name is! String || !names.add(name)) {
        throw const ExtensionStoreException(
          'CUSTOM_FIELD_ID_COLLISION',
          'A custom field ID conflicts with a base or custom field.',
        );
      }
      fields.add(Map<String, dynamic>.from(custom));
    }
    result['fields'] = fields;
    result['customFields'] = customFields
        .map((field) => Map<String, dynamic>.from(field))
        .toList(growable: false);
    final baseNames = fields
        .take(fields.length - customFields.length)
        .map((field) => field['name'] as String)
        .toList(growable: false);
    final ui = baseMetadata['ui'] is Map
        ? Map<String, dynamic>.from(baseMetadata['ui'] as Map)
        : <String, dynamic>{
            'listColumns': baseNames.take(4).toList(),
            'formFields': baseNames,
            'detailFields': baseNames,
          };
    final customNames = customFields
        .map((field) => field['name'] as String)
        .toList(growable: false);
    for (final key in const ['listColumns', 'formFields', 'detailFields']) {
      final configured = ui[key] is List
          ? (ui[key] as List).whereType<String>().toList()
          : <String>[];
      for (final name in customNames) {
        if (!configured.contains(name)) configured.add(name);
      }
      ui[key] = configured;
    }
    result['ui'] = ui;
    DocTypeDefinition.fromJson(result);
    return result;
  }

  void _removeCustomFieldsFromLayout(
    Map<String, dynamic> metadata,
    Set<String> customNames,
  ) {
    final uiRaw = metadata['ui'];
    if (uiRaw is! Map) return;
    final ui = Map<String, dynamic>.from(uiRaw);
    final baseNames = (metadata['fields'] as List)
        .cast<Map>()
        .map((field) => field['name'] as String)
        .toList(growable: false);
    for (final key in const ['listColumns', 'formFields', 'detailFields']) {
      final value = ui[key];
      if (value is! List) continue;
      final retained = value
          .whereType<String>()
          .where((name) => !customNames.contains(name))
          .toList(growable: false);
      ui[key] = retained.isNotEmpty
          ? retained
          : key == 'listColumns'
          ? baseNames.take(4).toList(growable: false)
          : baseNames;
    }
    metadata['ui'] = ui;
  }

  bool _sameBaseExceptGeneratedVersion(
    Map<String, dynamic> previous,
    Map<String, dynamic> next,
  ) {
    Map<String, dynamic> body(Map<String, dynamic> source) {
      final result = Map<String, dynamic>.from(source)
        ..remove('schemaVersion')
        ..remove('migrations')
        ..remove('customFields');
      final fields = (source['fields'] as List)
          .cast<Map>()
          .map((field) => Map<String, dynamic>.from(field))
          .toList(growable: false);
      final names = fields.map((field) => field['name'] as String).toList();
      final rawUi = source['ui'];
      final ui = rawUi is Map
          ? Map<String, dynamic>.from(rawUi)
          : <String, dynamic>{};
      ui.putIfAbsent('listColumns', () => names.take(4).toList());
      ui.putIfAbsent('formFields', () => names);
      ui.putIfAbsent('detailFields', () => names);
      ui.putIfAbsent('pageTitle', () => source['label']);
      ui.putIfAbsent('pageTitleKey', () => source['labelKey']);
      ui.putIfAbsent('pageIcon', () => 'list');
      ui.putIfAbsent('pageOrder', () => 0);
      result['ui'] = ui;
      result.putIfAbsent('description', () => '');
      if (result['description'] == '') result.remove('descriptionKey');
      return result;
    }

    final oldBody = body(previous);
    final nextBody = body(next);
    if (canonicalJson(oldBody) != canonicalJson(nextBody)) return false;
    final oldMigrations = previous['migrations'] as List? ?? const [];
    final nextMigrations = next['migrations'] as List? ?? const [];
    if (canonicalJson(oldMigrations) == canonicalJson(nextMigrations)) {
      return true;
    }
    if (nextMigrations.length != oldMigrations.length + 1 ||
        canonicalJson(nextMigrations.take(oldMigrations.length).toList()) !=
            canonicalJson(oldMigrations)) {
      return false;
    }
    final generated = nextMigrations.last;
    return generated is Map &&
        generated['fromVersion'] == previous['schemaVersion'] &&
        generated['toVersion'] == next['schemaVersion'] &&
        generated['steps'] is List &&
        (generated['steps'] as List).isEmpty;
  }

  void _validateCustomFieldOverlay(
    DocTypeDefinition base,
    List<Map<String, dynamic>> customFields,
  ) {
    if (customFields.isEmpty) return;
    if (customFields.length > 20 ||
        base.fields.length + customFields.length > 100) {
      throw const ExtensionStoreException(
        'TOO_MANY_CUSTOM_FIELDS',
        'A DocType may contain at most 20 custom fields and 100 fields total.',
      );
    }
    final baseNames = base.fields.map((field) => field.name).toSet();
    final names = <String>{};
    final labelKeys = base.fields.map((field) => field.labelKey).toSet();
    final namespace = '${_permissionPrefix(base.moduleId)}.custom.';
    for (final metadata in customFields) {
      late final FieldDefinition field;
      try {
        field = FieldDefinition.fromJson(metadata);
      } on ContractError catch (error) {
        throw ExtensionStoreException('INVALID_CUSTOM_FIELD', error.details);
      }
      if (!RegExp(r'^custom_[a-z][A-Za-z0-9_]{0,72}$').hasMatch(field.name) ||
          !names.add(field.name) ||
          baseNames.contains(field.name)) {
        throw const ExtensionStoreException(
          'CUSTOM_FIELD_ID_COLLISION',
          'Custom field IDs must be unique and cannot replace base field IDs.',
        );
      }
      if (!const {
            'text',
            'long_text',
            'integer',
            'decimal',
            'boolean',
            'date',
            'datetime',
          }.contains(field.type) ||
          field.required ||
          metadata.containsKey('default') ||
          field.readOnly ||
          field.calculation != null ||
          field.childDocType != null ||
          field.referenceTo != null ||
          field.readPermission != null ||
          field.writePermission != null ||
          !field.labelKey.startsWith(namespace) ||
          !labelKeys.add(field.labelKey)) {
        throw const ExtensionStoreException(
          'INVALID_CUSTOM_FIELD',
          'Custom fields must be optional scalar metadata owned by the extension and inherit DocType permissions.',
        );
      }
    }
  }

  Future<void> _validateCustomFieldTransition(
    Transaction transaction, {
    required String moduleId,
    required String docTypeName,
    required List<Map<String, dynamic>> previousFields,
    required List<Map<String, dynamic>> nextFields,
  }) async {
    final previousByName = {
      for (final field in previousFields) field['name'] as String: field,
    };
    final nextByName = {
      for (final field in nextFields) field['name'] as String: field,
    };
    const presentationKeys = {
      'label',
      'labelKey',
      'description',
      'descriptionKey',
    };
    Map<String, dynamic> structural(Map<String, dynamic> field) => {
      for (final entry in field.entries)
        if (!presentationKeys.contains(entry.key)) entry.key: entry.value,
    };
    for (final entry in previousByName.entries) {
      final updated = nextByName[entry.key];
      if (updated != null &&
          canonicalJson(structural(entry.value)) !=
              canonicalJson(structural(updated))) {
        throw const ExtensionStoreException(
          'CUSTOM_FIELD_MIGRATION_REQUIRED',
          'Changing a saved custom field structure requires the schema migration capability.',
        );
      }
    }
    final removed = previousByName.keys
        .where((name) => !nextByName.containsKey(name))
        .toSet();
    if (removed.isEmpty) return;
    final records = await transaction.query(
      _recordsTable,
      columns: const ['data_json', 'conflict_data_json'],
      where: 'module_id = ? AND doctype_name = ?',
      whereArgs: [moduleId, docTypeName],
    );
    for (final row in records) {
      final values = _decodeMap(row['data_json']);
      final conflictJson = row['conflict_data_json'];
      final conflictValues = conflictJson is String
          ? _decodeMap(conflictJson)
          : const <String, dynamic>{};
      if (removed.any(
        (name) => values.containsKey(name) || conflictValues.containsKey(name),
      )) {
        throw const ExtensionStoreException(
          'CUSTOM_FIELD_DATA_IN_USE',
          'A custom field containing saved record data cannot be removed before a migration is available.',
        );
      }
    }
  }

  Future<({LocalExtension extension, List<DocTypeDefinition> definitions})>
  _loadExtensionDefinitionSnapshot(
    Transaction transaction,
    String moduleId,
  ) async {
    final extensionRows = await transaction.query(
      _extensionsTable,
      where: 'module_id = ?',
      whereArgs: [moduleId],
      limit: 1,
    );
    if (extensionRows.isEmpty) {
      throw const ExtensionStoreException(
        'UNKNOWN_MODULE',
        'Create the extension before adding a report or print format.',
      );
    }
    final docTypeRows = await transaction.query(
      _docTypesTable,
      columns: const ['doctype_name', 'metadata_json', _customFieldsJsonColumn],
      where: 'module_id = ?',
      whereArgs: [moduleId],
    );
    return (
      extension: LocalExtension.fromRow(extensionRows.single),
      definitions: docTypeRows
          .map((row) {
            final docTypeName = row['doctype_name']! as String;
            final customFields = _customFieldsFromStorage(
              row[_customFieldsJsonColumn],
              moduleId: moduleId,
              docTypeName: docTypeName,
            );
            return DocTypeDefinition.fromJson(
              _effectiveDocTypeMetadata(
                _decodeMap(row['metadata_json']),
                customFields,
              ),
            );
          })
          .toList(growable: false),
    );
  }

  /// Saves one data-only report definition in the local extension draft.
  /// The definition is exported with the ordinary package and gains no Host
  /// authority until that package is reviewed and approved.
  Future<void> saveReportDefinition({
    required String moduleId,
    required Map<String, dynamic> metadata,
  }) async {
    _ensureOpen();
    _requireLocalPermission('platform.extensions.manage');
    await _runLocalWriteTransaction((transaction) async {
      final snapshot = await _loadExtensionDefinitionSnapshot(
        transaction,
        moduleId,
      );
      final report = ReportDefinition.fromJson(
        metadata,
        moduleId: moduleId,
        docTypes: snapshot.definitions,
      );
      final reports = snapshot.extension.reportDefinitions
          .map((item) => Map<String, dynamic>.from(item))
          .toList();
      final existing = reports.indexWhere((item) => item['id'] == report.id);
      if (existing < 0 &&
          reports.length >= ReportDefinition.maxReportsPerBundle) {
        throw const ExtensionStoreException(
          'TOO_MANY_REPORTS',
          'An extension may define at most 32 reports.',
        );
      }
      if (existing < 0) {
        reports.add(report.toJson());
      } else {
        if (canonicalJson(reports[existing]) ==
            canonicalJson(report.toJson())) {
          return;
        }
        reports[existing] = report.toJson();
      }
      await transaction.update(
        _extensionsTable,
        {
          'reports_json': canonicalJson(reports),
          'version': _nextPatch(snapshot.extension.version),
          'updated_at_utc': _now(),
        },
        where: 'module_id = ?',
        whereArgs: [moduleId],
      );
    });
  }

  /// Saves a bounded data-only print format in an ordinary extension draft.
  Future<void> savePrintFormatDefinition({
    required String moduleId,
    required Map<String, dynamic> metadata,
  }) async {
    _ensureOpen();
    _requireLocalPermission('platform.extensions.manage');
    await _runLocalWriteTransaction((transaction) async {
      final snapshot = await _loadExtensionDefinitionSnapshot(
        transaction,
        moduleId,
      );
      final format = PrintFormatDefinition.fromJson(
        metadata,
        moduleId: moduleId,
        docTypes: snapshot.definitions,
      );
      final formats = snapshot.extension.printFormatDefinitions
          .map((item) => Map<String, dynamic>.from(item))
          .toList();
      final existing = formats.indexWhere((item) => item['id'] == format.id);
      if (existing < 0 &&
          formats.length >= PrintFormatDefinition.maxFormatsPerBundle) {
        throw const ExtensionStoreException(
          'TOO_MANY_PRINT_FORMATS',
          'An extension may define at most 32 print formats.',
        );
      }
      if (existing >= 0 &&
          canonicalJson(formats[existing]) == canonicalJson(format.toJson())) {
        return;
      }
      if (existing < 0) {
        formats.add(format.toJson());
      } else {
        formats[existing] = format.toJson();
      }
      await transaction.update(
        _extensionsTable,
        {
          'print_formats_json': canonicalJson(formats),
          'version': _nextPatch(snapshot.extension.version),
          'updated_at_utc': _now(),
        },
        where: 'module_id = ?',
        whereArgs: [moduleId],
      );
    });
  }

  Future<void> activate(String moduleId) async {
    _ensureOpen();
    _requireLocalPermission('platform.extensions.manage');
    await _runLocalWriteTransaction((transaction) async {
      final module = await transaction.query(
        _extensionsTable,
        where: 'module_id = ?',
        whereArgs: [moduleId],
        limit: 1,
      );
      if (module.isEmpty) throw StateError('Unknown extension: $moduleId');
      final extension = LocalExtension.fromRow(module.single);
      if (!extension.isInstalled) {
        throw const ExtensionStoreException(
          'APPLICATION_UNINSTALLED',
          'Import the local package to reinstall this application before activation.',
        );
      }
      await _validateDependenciesActive(transaction, extension.dependencies);
      final definitions = await transaction.query(
        _docTypesTable,
        columns: const ['metadata_json'],
        where: 'module_id = ?',
        whereArgs: [moduleId],
      );
      if (definitions.isEmpty) {
        throw const ExtensionStoreException(
          'EMPTY_EXTENSION',
          'Add at least one DocType before activating this extension.',
        );
      }
      for (final row in definitions) {
        final definition = DocTypeDefinition.fromJson(
          _decodeMap(row['metadata_json']),
        );
        await _validateExistingUniqueConstraints(transaction, definition);
        await _validateStoredHierarchyGraph(transaction, definition);
        if (definition.namingSeries != null) {
          await _validateNumberingHistory(
            transaction,
            series: definition.namingSeries!,
            moduleId: definition.moduleId,
            docTypeName: definition.name,
          );
          await _validateExistingNumberingRecords(transaction, definition);
        }
      }
      await transaction.update(
        _extensionsTable,
        {
          'state': ExtensionState.active.databaseValue,
          'updated_at_utc': _now(),
        },
        where: 'module_id = ?',
        whereArgs: [moduleId],
      );
    });
  }

  Future<void> disable(String moduleId) async {
    _ensureOpen();
    _requireLocalPermission('platform.extensions.manage');
    await _runLocalWriteTransaction((transaction) async {
      final modules = await transaction.query(
        _extensionsTable,
        where: 'module_id = ?',
        whereArgs: [moduleId],
        limit: 1,
      );
      if (modules.isEmpty) throw StateError('Unknown extension: $moduleId');
      await _ensureNoActiveDependents(transaction, moduleId);
      await transaction.update(
        _extensionsTable,
        {
          'state': ExtensionState.disabled.databaseValue,
          'updated_at_utc': _now(),
        },
        where: 'module_id = ?',
        whereArgs: [moduleId],
      );
    });
  }

  /// Uninstalls runtime/navigation access while retaining application metadata,
  /// schemas and records for a compatible package reinstall.
  Future<void> uninstall(String moduleId) async {
    _ensureOpen();
    _requireLocalPermission('platform.extensions.manage');
    await _runLocalWriteTransaction((transaction) async {
      final modules = await transaction.query(
        _extensionsTable,
        where: 'module_id = ?',
        whereArgs: [moduleId],
        limit: 1,
      );
      if (modules.isEmpty) throw StateError('Unknown extension: $moduleId');
      if (modules.single['installation_state'] == 'UNINSTALLED') return;
      await _ensureNoDependents(transaction, moduleId);
      await transaction.update(
        _extensionsTable,
        {
          'state': ExtensionState.disabled.databaseValue,
          'installation_state': 'UNINSTALLED',
          'updated_at_utc': _now(),
        },
        where: 'module_id = ?',
        whereArgs: [moduleId],
      );
    });
  }

  Future<void> remove(String moduleId) async {
    _ensureOpen();
    _requireLocalPermission('platform.extensions.manage');
    await _runLocalWriteTransaction((transaction) async {
      await _ensureNoDependents(transaction, moduleId);
      final count = await _countRecords(transaction, moduleId);
      if (count != 0) {
        throw const ExtensionStoreException(
          'DATA_PRESERVED',
          'This extension has local records. Disable it to preserve its data; export and review the records before removal.',
        );
      }
      final deleted = await transaction.delete(
        _extensionsTable,
        where: 'module_id = ?',
        whereArgs: [moduleId],
      );
      if (deleted == 0) throw StateError('Unknown extension: $moduleId');
    });
  }

  Future<LocalExtensionRemovalImpact> previewExtensionRemoval(
    String moduleId,
  ) async {
    _ensureOpen();
    _requireLocalPermission('platform.extensions.manage');
    return _database.transaction((transaction) async {
      final rows = await transaction.query(
        _extensionsTable,
        where: 'module_id = ?',
        whereArgs: [moduleId],
        limit: 1,
      );
      if (rows.isEmpty) throw StateError('Unknown extension: $moduleId');
      final extension = LocalExtension.fromRow(rows.single);
      final all = await transaction.query(
        _extensionsTable,
        columns: const ['module_id', 'dependencies_json'],
      );
      final dependents =
          all
              .where(
                (row) => _decodeDependencies(
                  row['dependencies_json']! as String,
                ).containsKey(moduleId),
              )
              .map((row) => row['module_id']! as String)
              .toList()
            ..sort();
      Future<int> count(String table) async =>
          (await transaction.rawQuery(
                'SELECT COUNT(*) FROM $table WHERE module_id = ?',
                [moduleId],
              )).single.values.single
              as int;
      return LocalExtensionRemovalImpact(
        moduleId: moduleId,
        version: extension.version,
        state: extension.state,
        recordCount: await _countRecords(transaction, moduleId),
        schemaHistoryCount: await count(_schemaMigrationHistoryTable),
        recoveryPointCount: await count(_updateRecoveryTable),
        releasedVersionCount: await count(_extensionVersionsTable),
        dependentModuleIds: List.unmodifiable(dependents),
      );
    });
  }

  /// Destructively purges business records only after an explicit confirmation.
  /// The caller must first create and verify a complete workspace archive.
  Future<int> purgeExtensionRecords(
    String moduleId, {
    required bool confirmed,
    required Directory verifiedArchive,
  }) async {
    _ensureOpen();
    _requireLocalPermission('platform.extensions.manage');
    if (!confirmed) {
      throw const ExtensionStoreException(
        'PURGE_CONFIRMATION_REQUIRED',
        'Explicit confirmation is required to purge local application records.',
      );
    }
    // A caller supplied count or confirmation is not proof of protection.
    // Validate the archive manifest and compare the actual backed-up record
    // rows with the live rows before entering the destructive transaction.
    await LocalWorkspaceBackupService(
      factory: _factory,
    ).verify(verifiedArchive);
    final archivedDatabase = await _factory.openDatabase(
      p.join(verifiedArchive.path, 'data', 'ventio_extensions.sqlite3'),
      options: OpenDatabaseOptions(readOnly: true, singleInstance: false),
    );
    late final List<Map<String, Object?>> archivedRecords;
    try {
      archivedRecords = await archivedDatabase.query(
        _recordsTable,
        where: 'module_id = ?',
        whereArgs: [moduleId],
        orderBy: 'record_id',
      );
    } finally {
      await archivedDatabase.close();
    }
    return _runLocalWriteTransaction((transaction) async {
      await LocalWorkspaceBackupService(
        factory: _factory,
      ).verify(verifiedArchive);
      final rows = await transaction.query(
        _extensionsTable,
        columns: const ['state'],
        where: 'module_id = ?',
        whereArgs: [moduleId],
        limit: 1,
      );
      if (rows.isEmpty) throw StateError('Unknown extension: $moduleId');
      if (rows.single['state'] == ExtensionState.active.databaseValue) {
        throw const ExtensionStoreException(
          'DISABLE_BEFORE_PURGE',
          'Disable the application before purging its local records.',
        );
      }
      await _ensureNoDependents(transaction, moduleId);
      final liveRecords = await transaction.query(
        _recordsTable,
        where: 'module_id = ?',
        whereArgs: [moduleId],
        orderBy: 'record_id',
      );
      final count = liveRecords.length;
      if (canonicalJson(liveRecords) != canonicalJson(archivedRecords)) {
        throw const ExtensionStoreException(
          'REMOVAL_IMPACT_CHANGED',
          'Application record content differs from the verified archive.',
        );
      }
      await transaction.delete(
        _recordsTable,
        where: 'module_id = ?',
        whereArgs: [moduleId],
      );
      return count;
    });
  }

  /// Resolve declared defaults for a new generated form without persisting them.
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

  Future<void> markRecordPending({
    required String recordId,
    required RecordScope scope,
    required String commandId,
    String operation = 'update',
  }) async {
    _ensureOpen();
    _requireHostOperationsEnabled();
    scope.validate();
    if (commandId.isEmpty || commandId.length > 80) {
      throw ArgumentError.value(commandId, 'commandId');
    }
    if (operation != 'create' &&
        operation != 'update' &&
        operation != 'delete') {
      throw ArgumentError.value(operation, 'operation');
    }
    final changed = await _database.update(
      _recordsTable,
      {
        'pending_command_id': commandId,
        'authority_state': 'PENDING',
        if (operation == 'delete') 'is_deleted': 1,
      },
      where: '''record_id = ? AND organization_id = ? AND company_id = ?
        AND branch_id = ? AND (pending_command_id IS NULL OR pending_command_id = ?)''',
      whereArgs: [
        recordId,
        scope.organizationId,
        scope.companyId,
        scope.branchId,
        commandId,
      ],
    );
    if (changed != 1) {
      throw const ExtensionStoreException(
        'RECORD_SYNC_STATE_CHANGED',
        'The local record changed before its pending Host command was recorded.',
      );
    }
  }

  /// Persists the offline copy for a governed Amend command and marks its
  /// cancelled source pending in the same SQLite transaction. The copy uses
  /// the command ID as its provisional record ID, matching the Host receipt.
  Future<LocalExtensionRecord> createAmendmentDraft({
    required String moduleId,
    required String docTypeName,
    required String sourceRecordId,
    required RecordScope scope,
    required int expectedSourceRevision,
    required String commandId,
    required String linkField,
  }) async {
    _ensureOpen();
    _requireHostOperationsEnabled();
    scope.validate();
    if (expectedSourceRevision < 1 ||
        commandId.isEmpty ||
        commandId.length > 80) {
      throw ArgumentError('Amendment revision and command ID are required.');
    }
    return _runLocalWriteTransaction((transaction) async {
      final definition = DocTypeDefinition.fromJson(
        await _loadActiveDocType(transaction, moduleId, docTypeName),
      );
      _requireOperation(definition, 'create');
      final link = definition.fields.where((field) => field.name == linkField);
      if (link.length != 1 ||
          link.single.type != 'reference' ||
          link.single.referenceTo != docTypeName ||
          !link.single.readOnly ||
          link.single.required) {
        throw const ExtensionStoreException(
          'INVALID_AMENDMENT_FIELD',
          'Amendment requires an optional read-only self-reference field.',
        );
      }
      final sourceRows = await transaction.query(
        _recordsTable,
        where: '''record_id = ? AND module_id = ? AND doctype_name = ?
          AND organization_id = ? AND company_id = ? AND branch_id = ?
          AND is_deleted = 0''',
        whereArgs: [
          sourceRecordId,
          moduleId,
          docTypeName,
          scope.organizationId,
          scope.companyId,
          scope.branchId,
        ],
        limit: 1,
      );
      if (sourceRows.isEmpty) {
        throw const ExtensionStoreException(
          'AMENDMENT_SOURCE_UNAVAILABLE',
          'The cancelled source is not available in this scope.',
        );
      }
      final source = LocalExtensionRecord.fromRow(sourceRows.single);
      if (source.hostRevision != expectedSourceRevision ||
          source.documentStatus != 2) {
        throw const ExtensionStoreException(
          'AMENDMENT_SOURCE_CHANGED',
          'Amend requires the current Host-accepted cancelled revision.',
        );
      }

      final existingCopy = await transaction.query(
        _recordsTable,
        where: '''record_id = ? AND module_id = ? AND doctype_name = ?
          AND organization_id = ? AND company_id = ? AND branch_id = ?''',
        whereArgs: [
          commandId,
          moduleId,
          docTypeName,
          scope.organizationId,
          scope.companyId,
          scope.branchId,
        ],
        limit: 1,
      );
      if (existingCopy.isNotEmpty) {
        final copy = LocalExtensionRecord.fromRow(existingCopy.single);
        final linkMatches = copy.values[linkField] == sourceRecordId;
        final commandMatches = copy.pendingCommandId == commandId;
        final terminalState = {
          'HOST_ACCEPTED',
          'REJECTED',
          'CONFLICT',
        }.contains(copy.authorityState);
        final followUpCommandPending =
            copy.authorityState == 'PENDING' && copy.pendingCommandId != null;
        if (!linkMatches ||
            (!commandMatches && !terminalState && !followUpCommandPending)) {
          throw ExtensionStoreException(
            'AMENDMENT_COPY_MISMATCH',
            'The provisional amendment copy no longer matches its link or '
                'pending command (linkMatches=$linkMatches, '
                'commandMatches=$commandMatches, '
                'authorityState=${copy.authorityState}).',
          );
        }
        return copy;
      }

      final candidateRows = await transaction.query(
        _recordsTable,
        where: '''module_id = ? AND doctype_name = ? AND organization_id = ?
          AND company_id = ? AND branch_id = ? AND is_deleted = 0''',
        whereArgs: [
          moduleId,
          docTypeName,
          scope.organizationId,
          scope.companyId,
          scope.branchId,
        ],
      );
      for (final row in candidateRows) {
        if (row['document_status'] == 2) continue;
        final data = jsonDecode(row['data_json']! as String);
        if (data is Map && data[linkField] == sourceRecordId) {
          throw const ExtensionStoreException(
            'AMENDMENT_ALREADY_ACTIVE',
            'An active local amendment already exists for this source.',
          );
        }
      }
      if ((source.pendingCommandId != null &&
              source.pendingCommandId != commandId) ||
          (source.authorityState != 'HOST_ACCEPTED' &&
              !(source.authorityState == 'PENDING' &&
                  source.pendingCommandId == commandId) &&
              !(source.pendingCommandId == null &&
                  {'REJECTED', 'CONFLICT'}.contains(source.authorityState)))) {
        throw const ExtensionStoreException(
          'RECORD_COMMAND_PENDING',
          'Resolve the source record command before amending it.',
        );
      }

      final namingSeries = definition.namingSeries;
      final amendedValues = Map<String, dynamic>.of(source.values)
        ..remove(namingSeries?.field)
        ..[linkField] = sourceRecordId;
      final storedValues = definition.applyDefaults(
        amendedValues,
        now: _clock(),
      );
      if (namingSeries != null) {
        storedValues[namingSeries.field] = namingSeries.provisionalName(
          commandId,
        );
      }
      _validatePayload(definition, storedValues);
      await _validateReferences(transaction, definition, storedValues, scope);
      if (source.readableFields case final readMask?) {
        storedValues.removeWhere(
          (field, _) => field != linkField && !readMask.contains(field),
        );
      }
      final now = _now();
      await transaction.insert(_recordsTable, {
        'record_id': commandId,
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
        'pending_command_id': commandId,
        'authority_state': 'PENDING',
        'readable_fields_json': source.readableFields == null
            ? null
            : canonicalJson(source.readableFields!.toList()..sort()),
        'writable_fields_json': source.writableFields == null
            ? null
            : canonicalJson(source.writableFields!.toList()..sort()),
        'creatable_fields_json': source.creatableFields == null
            ? null
            : canonicalJson(source.creatableFields!.toList()..sort()),
        'created_at_utc': now,
        'updated_at_utc': now,
      }, conflictAlgorithm: ConflictAlgorithm.abort);
      final changed = await transaction.update(
        _recordsTable,
        {'pending_command_id': commandId, 'authority_state': 'PENDING'},
        where: '''record_id = ? AND organization_id = ? AND company_id = ?
          AND branch_id = ? AND revision = ?
          AND (pending_command_id IS NULL OR pending_command_id = ?)''',
        whereArgs: [
          sourceRecordId,
          scope.organizationId,
          scope.companyId,
          scope.branchId,
          source.revision,
          commandId,
        ],
      );
      if (changed != 1) {
        throw const ExtensionStoreException(
          'RECORD_SYNC_STATE_CHANGED',
          'The source changed while its amendment was being saved.',
        );
      }
      return LocalExtensionRecord(
        recordId: commandId,
        moduleId: moduleId,
        docTypeName: docTypeName,
        scope: scope,
        schemaVersion: definition.schemaVersion,
        revision: 1,
        values: Map.unmodifiable(storedValues),
        updatedAtUtc: DateTime.parse(now),
        pendingCommandId: commandId,
        authorityState: 'PENDING',
        readableFields: source.readableFields,
        writableFields: source.writableFields,
        creatableFields: source.creatableFields,
      );
    });
  }

  Future<void> deleteLocalRecord({
    required String moduleId,
    required String docTypeName,
    required String recordId,
    required RecordScope scope,
  }) async {
    _ensureOpen();
    _requireLocalPermission('platform.records.delete');
    scope.validate();
    await _runLocalWriteTransaction((transaction) async {
      final definition = DocTypeDefinition.fromJson(
        await _loadActiveDocType(transaction, moduleId, docTypeName),
      );
      _requireOperation(definition, 'delete');
      await _applyRelationshipDeletePolicies(
        transaction,
        moduleId: moduleId,
        docTypeName: docTypeName,
        recordId: recordId,
        scope: scope,
      );
      await _ensureNoReferencingRecords(
        transaction,
        moduleId: moduleId,
        docTypeName: docTypeName,
        recordId: recordId,
        scope: scope,
      );
      final namingSeries = definition.namingSeries;
      if (namingSeries?.gapPolicy == 'reuse_latest') {
        final rows = await transaction.query(
          _recordsTable,
          columns: const ['data_json', 'created_at_utc'],
          where: '''record_id = ? AND module_id = ? AND doctype_name = ?
            AND organization_id = ? AND company_id = ? AND branch_id = ?
            AND is_deleted = 0''',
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
        if (rows.isNotEmpty) {
          await _reclaimLatestDeletedNumber(
            transaction,
            series: namingSeries!,
            moduleId: moduleId,
            docTypeName: docTypeName,
            scope: scope,
            deletedRow: rows.single,
            recordId: recordId,
          );
        }
      }
      final changed = await transaction.update(
        _recordsTable,
        {'is_deleted': 1, 'updated_at_utc': _now()},
        where: '''record_id = ? AND module_id = ? AND doctype_name = ?
          AND organization_id = ? AND company_id = ? AND branch_id = ?
          AND host_revision IS NULL AND pending_command_id IS NULL
          AND is_deleted = 0''',
        whereArgs: [
          recordId,
          moduleId,
          docTypeName,
          scope.organizationId,
          scope.companyId,
          scope.branchId,
        ],
      );
      if (changed != 1) {
        throw const ExtensionStoreException(
          'RECORD_SYNC_STATE_CHANGED',
          'Only an unshared local record with no pending command can be removed locally.',
        );
      }
    });
  }

  Future<void> applyHostReceipt({
    required String recordId,
    required RecordScope scope,
    required String commandId,
    required CommandReceipt receipt,
    String operation = 'update',
    int? documentStatus,
    Map<String, dynamic> valueUpdates = const {},
  }) async {
    _ensureOpen();
    _requireHostOperationsEnabled();
    scope.validate();
    if (receipt.commandId != commandId) {
      throw const FormatException('Host receipt command ID mismatch.');
    }
    if (documentStatus != null && (documentStatus < 0 || documentStatus > 2)) {
      throw const FormatException('Host document status is invalid.');
    }
    final rows = await _database.query(
      _recordsTable,
      where: '''record_id = ? AND organization_id = ? AND company_id = ?
        AND branch_id = ?''',
      whereArgs: [
        recordId,
        scope.organizationId,
        scope.companyId,
        scope.branchId,
      ],
      limit: 1,
    );
    if (rows.isEmpty) return;
    final current = LocalExtensionRecord.fromRow(rows.single);
    if (receipt.status == 'ACCEPTED') {
      final hostRevision = receipt.hostRevision;
      if (hostRevision == null || hostRevision < 1) {
        throw const FormatException('Accepted Host receipt has no revision.');
      }
      if (current.hostRevision != null &&
          hostRevision < current.hostRevision!) {
        return;
      }
      final hasNewerPending =
          current.pendingCommandId != null &&
          current.pendingCommandId != commandId;
      final authorizedUpdates = Map<String, dynamic>.of(valueUpdates)
        ..removeWhere(
          (field, _) =>
              current.readableFields != null &&
              !current.readableFields!.contains(field),
        );
      final mergedValues = Map<String, dynamic>.of(current.values)
        ..addAll(authorizedUpdates);
      await _database.update(
        _recordsTable,
        {
          'host_revision': hostRevision,
          if (!hasNewerPending) 'pending_command_id': null,
          'authority_state': hasNewerPending ? 'PENDING' : 'HOST_ACCEPTED',
          if (!hasNewerPending) 'is_deleted': operation == 'delete' ? 1 : 0,
          if (!hasNewerPending && documentStatus != null)
            'document_status': documentStatus,
          if (!hasNewerPending && authorizedUpdates.isNotEmpty)
            'data_json': canonicalJson(mergedValues),
        },
        where: '''record_id = ? AND organization_id = ? AND company_id = ?
          AND branch_id = ?''',
        whereArgs: [
          recordId,
          scope.organizationId,
          scope.companyId,
          scope.branchId,
        ],
      );
      return;
    }
    if (receipt.status != 'CONFLICT' && receipt.status != 'REJECTED') return;
    if (current.pendingCommandId != null &&
        current.pendingCommandId != commandId) {
      return;
    }
    final hostRevision = receipt.status == 'CONFLICT'
        ? receipt.currentRevision
        : null;
    await _database.update(
      _recordsTable,
      {
        'pending_command_id': null,
        'authority_state': receipt.status,
        'is_deleted': 0,
        'conflict_revision': null,
        'conflict_data_json': null,
        if (hostRevision != null && hostRevision > 0 && operation != 'amend')
          'host_revision': hostRevision,
      },
      where: '''record_id = ? AND organization_id = ? AND company_id = ?
        AND branch_id = ?''',
      whereArgs: [
        recordId,
        scope.organizationId,
        scope.companyId,
        scope.branchId,
      ],
    );
  }

  /// Applies a fresh Host field policy to every cached record in the exact
  /// local scope and removes values that this principal may no longer read.
  Future<void> applyHostFieldPermissions({
    required String moduleId,
    required String docTypeName,
    required RecordScope scope,
    required Iterable<String> readableFields,
    required Iterable<String> writableFields,
    required Iterable<String> creatableFields,
    HostConnectionProfile? profile,
  }) async {
    _ensureOpen();
    _requireHostOperationsEnabled();
    scope.validate();
    final readable = Set<String>.of(readableFields);
    final writable = Set<String>.of(writableFields);
    final creatable = Set<String>.of(creatableFields);
    await _runLocalWriteTransaction((transaction) async {
      final definition = DocTypeDefinition.fromJson(
        await _loadActiveDocType(transaction, moduleId, docTypeName),
      );
      final knownFields = definition.fields.map((field) => field.name).toSet();
      if (!knownFields.containsAll(readable) ||
          !knownFields.containsAll(writable) ||
          !knownFields.containsAll(creatable)) {
        throw const FormatException('Host field permission mask is invalid.');
      }
      final rows = await transaction.query(
        _recordsTable,
        where: '''module_id = ? AND doctype_name = ? AND organization_id = ?
          AND company_id = ? AND branch_id = ?''',
        whereArgs: [
          moduleId,
          docTypeName,
          scope.organizationId,
          scope.companyId,
          scope.branchId,
        ],
      );
      final readJson = canonicalJson(readable.toList()..sort());
      final writeJson = canonicalJson(writable.toList()..sort());
      final createJson = canonicalJson(creatable.toList()..sort());
      if (profile != null) {
        if (profile.tenantId != scope.organizationId ||
            profile.companyId != scope.companyId ||
            profile.branchId != scope.branchId) {
          throw const FormatException(
            'Host field policy profile does not match the record scope.',
          );
        }
        await transaction.insert(_hostFieldPermissionsTable, {
          'endpoint': profile.endpoint,
          'tenant_id': profile.tenantId,
          'company_id': profile.companyId,
          'branch_id': profile.branchId,
          'actor_id': profile.actorId ?? '',
          'device_id': profile.deviceId ?? '',
          'module_id': moduleId,
          'doctype_name': docTypeName,
          'readable_fields_json': readJson,
          'writable_fields_json': writeJson,
          'creatable_fields_json': createJson,
          'updated_at_utc': _now(),
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      }
      for (final row in rows) {
        final record = LocalExtensionRecord.fromRow(row);
        final visibleValues = Map<String, dynamic>.of(record.values)
          ..removeWhere((field, _) => !readable.contains(field));
        Map<String, dynamic>? visibleConflict;
        if (record.conflictValues != null) {
          visibleConflict = Map<String, dynamic>.of(record.conflictValues!)
            ..removeWhere((field, _) => !readable.contains(field));
        }
        await transaction.update(
          _recordsTable,
          {
            'data_json': canonicalJson(visibleValues),
            'conflict_data_json': visibleConflict == null
                ? null
                : canonicalJson(visibleConflict),
            'readable_fields_json': readJson,
            'writable_fields_json': writeJson,
            'creatable_fields_json': createJson,
          },
          where:
              'record_id = ? AND organization_id = ? AND company_id = ? AND branch_id = ?',
          whereArgs: [
            record.recordId,
            scope.organizationId,
            scope.companyId,
            scope.branchId,
          ],
        );
      }
    });
  }

  Future<void> applyHostRecord({
    required String moduleId,
    required String docTypeName,
    required RecordScope scope,
    required String recordId,
    required int revision,
    required Map<String, dynamic> values,
    required DateTime updatedAtUtc,
    Iterable<String>? readableFields,
    Iterable<String>? writableFields,
    Iterable<String>? creatableFields,
  }) async {
    _ensureOpen();
    _requireHostOperationsEnabled();
    scope.validate();
    if (recordId.trim().isEmpty || revision < 1) {
      throw const FormatException('Invalid Host record identity.');
    }
    await _runLocalWriteTransaction((transaction) async {
      final definition = DocTypeDefinition.fromJson(
        await _loadActiveDocType(transaction, moduleId, docTypeName),
      );
      _requireOperation(definition, 'read');
      _validatePayload(definition, values, partial: true);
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
      if (definition.fields.any(
            (field) =>
                field.readPermission != null || field.writePermission != null,
          ) &&
          (readMask == null || writeMask == null || createMask == null)) {
        throw const FormatException(
          'Host field permission masks are required for a protected DocType.',
        );
      }
      if ((readMask != null && !knownFields.containsAll(readMask)) ||
          (writeMask != null && !knownFields.containsAll(writeMask)) ||
          (createMask != null && !knownFields.containsAll(createMask)) ||
          (readMask != null && !readMask.containsAll(values.keys))) {
        throw const FormatException('Host field permission mask is invalid.');
      }
      final readJson = readMask == null
          ? null
          : canonicalJson(readMask.toList()..sort());
      final writeJson = writeMask == null
          ? null
          : canonicalJson(writeMask.toList()..sort());
      final createJson = createMask == null
          ? null
          : canonicalJson(createMask.toList()..sort());
      final where = '''record_id = ? AND module_id = ? AND doctype_name = ?
        AND organization_id = ? AND company_id = ? AND branch_id = ?''';
      final whereArgs = [
        recordId,
        moduleId,
        docTypeName,
        scope.organizationId,
        scope.companyId,
        scope.branchId,
      ];
      final rows = await transaction.query(
        _recordsTable,
        where: where,
        whereArgs: whereArgs,
        limit: 1,
      );
      if (rows.isNotEmpty) {
        final current = LocalExtensionRecord.fromRow(rows.single);
        if (current.authorityState == 'CONFLICT') {
          if (revision >= (current.conflictRevision ?? 0) &&
              revision >= (current.hostRevision ?? 0)) {
            await transaction.update(
              _recordsTable,
              {
                'conflict_revision': revision,
                'conflict_data_json': canonicalJson(values),
                'host_revision': revision,
                'readable_fields_json': readJson,
                'writable_fields_json': writeJson,
                'creatable_fields_json': createJson,
              },
              where: where,
              whereArgs: whereArgs,
            );
          }
          return;
        }
        if (current.pendingCommandId != null ||
            current.authorityState == 'REJECTED' ||
            (current.hostRevision != null &&
                current.hostRevision! > revision) ||
            (current.authorityState == 'LOCAL_ONLY' &&
                current.hostRevision != null &&
                current.revision > revision)) {
          return;
        }
        await transaction.update(
          _recordsTable,
          {
            'data_json': canonicalJson(values),
            'schema_version': definition.schemaVersion,
            'revision': revision,
            'host_revision': revision,
            'pending_command_id': null,
            'authority_state': 'HOST_ACCEPTED',
            'conflict_revision': null,
            'conflict_data_json': null,
            'readable_fields_json': readJson,
            'writable_fields_json': writeJson,
            'creatable_fields_json': createJson,
            'updated_at_utc': updatedAtUtc.toUtc().toIso8601String(),
          },
          where: where,
          whereArgs: whereArgs,
        );
        return;
      }
      final timestamp = updatedAtUtc.toUtc().toIso8601String();
      await transaction.insert(_recordsTable, {
        'record_id': recordId,
        'module_id': moduleId,
        'doctype_name': docTypeName,
        'organization_id': scope.organizationId,
        'company_id': scope.companyId,
        'branch_id': scope.branchId,
        'data_json': canonicalJson(values),
        'schema_version': definition.schemaVersion,
        'revision': revision,
        'sync_state': 'LOCAL_ONLY',
        'host_revision': revision,
        'pending_command_id': null,
        'authority_state': 'HOST_ACCEPTED',
        'readable_fields_json': readJson,
        'writable_fields_json': writeJson,
        'creatable_fields_json': createJson,
        'created_at_utc': timestamp,
        'updated_at_utc': timestamp,
      }, conflictAlgorithm: ConflictAlgorithm.abort);
    });
  }

  /// Replaces a conflicted provisional value only after the user chooses to
  /// discard local edits and adopt a captured Host snapshot.
  Future<LocalExtensionRecord> resolveConflictWithHostSnapshot({
    required String recordId,
    required RecordScope scope,
    Iterable<String>? readableFields,
    Iterable<String>? writableFields,
    Iterable<String>? creatableFields,
  }) async {
    _ensureOpen();
    _requireHostOperationsEnabled();
    scope.validate();
    return _runLocalWriteTransaction((transaction) async {
      final rows = await transaction.query(
        _recordsTable,
        where: '''record_id = ? AND organization_id = ? AND company_id = ?
          AND branch_id = ?''',
        whereArgs: [
          recordId,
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
      final values = current.conflictValues;
      final hostRevision = current.conflictRevision;
      if (current.authorityState != 'CONFLICT' ||
          values == null ||
          hostRevision == null ||
          hostRevision < (current.hostRevision ?? 0)) {
        throw const ExtensionStoreException(
          'CONFLICT_SNAPSHOT_REQUIRED',
          'Fetch the latest Host version before resolving this conflict.',
        );
      }
      final definition = DocTypeDefinition.fromJson(
        await _loadActiveDocType(
          transaction,
          current.moduleId,
          current.docTypeName,
        ),
      );
      final knownFields = definition.fields.map((field) => field.name).toSet();
      final readMask = readableFields == null
          ? definition.fields
                .where((field) => field.readPermission == null)
                .map((field) => field.name)
                .toSet()
          : Set<String>.of(readableFields);
      final writeMask = writableFields == null
          ? definition.fields
                .where((field) => field.writePermission == null)
                .map((field) => field.name)
                .toSet()
          : Set<String>.of(writableFields);
      final createMask = creatableFields == null
          ? definition.fields
                .where(
                  (field) =>
                      field.writePermission == null &&
                      field.readPermission == null,
                )
                .map((field) => field.name)
                .toSet()
          : Set<String>.of(creatableFields);
      if (!knownFields.containsAll(readMask) ||
          !knownFields.containsAll(writeMask) ||
          !knownFields.containsAll(createMask)) {
        throw const FormatException('Host field permission mask is invalid.');
      }
      final visibleValues = Map<String, dynamic>.of(values)
        ..removeWhere((field, _) => !readMask.contains(field));
      _validatePayload(definition, visibleValues, partial: true);
      final now = _now();
      final changed = await transaction.update(
        _recordsTable,
        {
          'data_json': canonicalJson(visibleValues),
          'revision': hostRevision,
          'host_revision': hostRevision,
          'pending_command_id': null,
          'authority_state': 'HOST_ACCEPTED',
          'conflict_revision': null,
          'conflict_data_json': null,
          'readable_fields_json': canonicalJson(readMask.toList()..sort()),
          'writable_fields_json': canonicalJson(writeMask.toList()..sort()),
          'creatable_fields_json': canonicalJson(createMask.toList()..sort()),
          'updated_at_utc': now,
        },
        where: '''record_id = ? AND organization_id = ? AND company_id = ?
          AND branch_id = ? AND authority_state = 'CONFLICT'
          AND conflict_revision = ?''',
        whereArgs: [
          recordId,
          scope.organizationId,
          scope.companyId,
          scope.branchId,
          hostRevision,
        ],
      );
      if (changed != 1) {
        throw const ExtensionStoreException(
          'RECORD_SYNC_STATE_CHANGED',
          'The conflict changed while it was being resolved.',
        );
      }
      return LocalExtensionRecord(
        recordId: current.recordId,
        moduleId: current.moduleId,
        docTypeName: current.docTypeName,
        scope: scope,
        schemaVersion: definition.schemaVersion,
        revision: hostRevision,
        values: Map.unmodifiable(visibleValues),
        updatedAtUtc: DateTime.parse(now),
        hostRevision: hostRevision,
        authorityState: 'HOST_ACCEPTED',
        readableFields: readMask,
        writableFields: writeMask,
        creatableFields: createMask,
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

  Future<LocalRecordFieldPermissions?> getHostFieldPermissions({
    required HostConnectionProfile profile,
    required String moduleId,
    required String docTypeName,
  }) async {
    _ensureOpen();
    final rows = await _database.query(
      _hostFieldPermissionsTable,
      columns: const [
        'readable_fields_json',
        'writable_fields_json',
        'creatable_fields_json',
      ],
      where: '''endpoint = ? AND tenant_id = ? AND company_id = ?
        AND branch_id = ? AND actor_id = ? AND device_id = ?
        AND module_id = ? AND doctype_name = ?''',
      whereArgs: [
        profile.endpoint,
        profile.tenantId,
        profile.companyId,
        profile.branchId,
        profile.actorId ?? '',
        profile.deviceId ?? '',
        moduleId,
        docTypeName,
      ],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    final readable = _decodeFieldSet(rows.single['readable_fields_json']);
    final writable = _decodeFieldSet(rows.single['writable_fields_json']);
    final creatable = _decodeFieldSet(rows.single['creatable_fields_json']);
    if (readable == null || writable == null || creatable == null) {
      throw const FormatException('Stored Host field policy is incomplete.');
    }
    final definition = DocTypeDefinition.fromJson(
      await _loadActiveDocType(_database, moduleId, docTypeName),
    );
    final knownFields = definition.fields.map((field) => field.name).toSet();
    if (!knownFields.containsAll(readable) ||
        !knownFields.containsAll(writable) ||
        !knownFields.containsAll(creatable)) {
      return null;
    }
    return LocalRecordFieldPermissions(
      readableFields: readable,
      writableFields: writable,
      creatableFields: creatable,
    );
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

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    await _database.close();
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

  void _validateDefinition(DocTypeDefinition definition) {
    if (!_docTypeName.hasMatch(definition.name) ||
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
    final permissionPrefix = _permissionPrefix(definition.moduleId);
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
      if (!_fieldName.hasMatch(field.name) || field.name.length > 80) {
        throw ExtensionStoreException(
          'INVALID_FIELD_NAME',
          'Invalid field name: ${field.name}',
        );
      }
      if (field.type == 'reference' &&
          !_docTypeName.hasMatch(field.referenceTo ?? '')) {
        throw ExtensionStoreException(
          'INVALID_RELATION',
          'Invalid referenced DocType for ${field.name}.',
        );
      }
    }
  }

  void _validatePayload(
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

  void _validateNonDestructiveUpgrade(
    DocTypeDefinition previous,
    DocTypeDefinition next,
  ) {
    try {
      validateDocTypeUpgrade(previous, next);
    } on ContractError catch (error) {
      throw ExtensionStoreException(error.code, error.details);
    }
  }

  List<DocTypeMigration> _migrationPath(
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

  String _migrationChecksum(DocTypeMigration migration) =>
      sha256.convert(utf8.encode(canonicalJson(migration.toJson()))).toString();

  Future<void> _validateMigrationHistory(
    DatabaseExecutor executor, {
    required DocTypeDefinition definition,
    required int installedVersion,
    required int targetVersion,
  }) async {
    final rows = await executor.query(
      _schemaMigrationHistoryTable,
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
      if (_migrationChecksum(declaration) != row['checksum']) {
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

  Future<void> _recordSchemaMigrations(
    DatabaseExecutor executor, {
    required String moduleId,
    required String docTypeName,
    required List<DocTypeMigration> path,
    required Map<int, int> migratedCounts,
    required String appliedAtUtc,
  }) async {
    for (final migration in path) {
      await executor.insert(_schemaMigrationHistoryTable, {
        'module_id': moduleId,
        'doctype_name': docTypeName,
        'from_version': migration.fromVersion,
        'to_version': migration.toVersion,
        'checksum': _migrationChecksum(migration),
        'record_count': migratedCounts[migration.fromVersion] ?? 0,
        'applied_at_utc': appliedAtUtc,
      });
    }
  }

  Future<Map<int, int>> _migrateLocalRecords(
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
    final migrationPath = _migrationPath(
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
          _decodeMap(row['data_json']),
          nextDefinition.migrations,
          fromVersion: fromVersion,
          toVersion: nextDefinition.schemaVersion,
        );
      } on ContractError catch (error) {
        throw ExtensionStoreException(error.code, error.details);
      }
      _validatePayload(nextDefinition, values);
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

  Future<void> _validateDependencyTargets(
    DatabaseExecutor executor,
    Map<String, String> dependencies,
  ) async {
    for (final entry in dependencies.entries) {
      final rows = await executor.query(
        _extensionsTable,
        columns: const ['version'],
        where: 'module_id = ?',
        whereArgs: [entry.key],
        limit: 1,
      );
      if (rows.isEmpty) {
        throw ExtensionStoreException(
          'MISSING_DEPENDENCY',
          'Install local dependency ${entry.key} before declaring it.',
        );
      }
      final currentVersion = rows.single['version']! as String;
      if (!_versionSatisfies(currentVersion, entry.value)) {
        throw ExtensionStoreException(
          'INCOMPATIBLE_DEPENDENCY',
          '${entry.key} $currentVersion does not satisfy the compatible range starting at ${entry.value}.',
        );
      }
    }
  }

  Future<void> _validateDependencyGraph(
    DatabaseExecutor executor, {
    required String moduleId,
    required Map<String, String> dependencies,
  }) async {
    final rows = await executor.query(
      _extensionsTable,
      columns: const ['module_id', 'dependencies_json'],
    );
    final graph = <String, Set<String>>{
      for (final row in rows)
        row['module_id']! as String: _decodeDependencies(
          row['dependencies_json']! as String,
        ).keys.toSet(),
    };
    graph[moduleId] = dependencies.keys.toSet();
    final visiting = <String>{};
    final visited = <String>{};
    bool visit(String current) {
      if (visiting.contains(current)) return false;
      if (!visited.add(current)) return true;
      visiting.add(current);
      for (final dependency in graph[current] ?? const <String>{}) {
        if (graph.containsKey(dependency) && !visit(dependency)) return false;
      }
      visiting.remove(current);
      return true;
    }

    for (final id in graph.keys) {
      if (!visit(id)) {
        throw const ExtensionStoreException(
          'DEPENDENCY_CYCLE',
          'Extension dependencies cannot contain a cycle.',
        );
      }
    }
  }

  Future<void> _validateDependenciesActive(
    DatabaseExecutor executor,
    Map<String, String> dependencies,
  ) async {
    for (final entry in dependencies.entries) {
      final rows = await executor.query(
        _extensionsTable,
        columns: const ['version', 'state', 'installation_state'],
        where: 'module_id = ?',
        whereArgs: [entry.key],
        limit: 1,
      );
      if (rows.isEmpty ||
          rows.single['installation_state'] == 'UNINSTALLED' ||
          rows.single['state'] != ExtensionState.active.databaseValue) {
        throw ExtensionStoreException(
          'DEPENDENCY_NOT_ACTIVE',
          '${entry.key} must be active on this device first.',
        );
      }
      if (!_versionSatisfies(rows.single['version']! as String, entry.value)) {
        throw ExtensionStoreException(
          'INCOMPATIBLE_DEPENDENCY',
          '${entry.key} no longer satisfies the required compatible version ${entry.value}.',
        );
      }
    }
  }

  Future<void> _validateDependentsForVersion(
    DatabaseExecutor executor,
    String moduleId,
    String version,
  ) async {
    final rows = await executor.query(
      _extensionsTable,
      columns: const ['module_id', 'dependencies_json'],
    );
    for (final row in rows) {
      final dependencies = _decodeDependencies(
        row['dependencies_json']! as String,
      );
      final requiredVersion = dependencies[moduleId];
      if (requiredVersion != null &&
          !_versionSatisfies(version, requiredVersion)) {
        throw ExtensionStoreException(
          'BREAKING_DEPENDENCY_UPDATE',
          '${row['module_id']} requires $moduleId compatible with $requiredVersion.',
        );
      }
    }
  }

  Future<void> _ensureNoActiveDependents(
    DatabaseExecutor executor,
    String moduleId,
  ) async {
    final rows = await executor.query(
      _extensionsTable,
      columns: const ['module_id', 'state', 'dependencies_json'],
    );
    for (final row in rows) {
      if (row['state'] == ExtensionState.active.databaseValue &&
          _decodeDependencies(
            row['dependencies_json']! as String,
          ).containsKey(moduleId)) {
        throw ExtensionStoreException(
          'ACTIVE_DEPENDENTS',
          'Disable ${row['module_id']} before disabling $moduleId.',
        );
      }
    }
  }

  Future<void> _ensureNoDependents(
    DatabaseExecutor executor,
    String moduleId,
  ) async {
    final rows = await executor.query(
      _extensionsTable,
      columns: const ['module_id', 'dependencies_json'],
    );
    for (final row in rows) {
      if (_decodeDependencies(
        row['dependencies_json']! as String,
      ).containsKey(moduleId)) {
        throw ExtensionStoreException(
          'EXTENSION_IS_DEPENDENCY',
          'Remove ${row['module_id']} dependency on $moduleId before removing it.',
        );
      }
    }
  }

  String _now() => _clock().toUtc().toIso8601String();

  Future<T> _runLocalWriteTransaction<T>(
    Future<T> Function(Transaction transaction) action,
  ) async {
    _ensureOpen();
    // Serialize handles in this process before reserving SQLite's writer.
    // BEGIN IMMEDIATE still protects against other processes. Retry only
    // SQLite BUSY/LOCKED failures; rerunning the full transaction then reads
    // fresh state and lets declared constraints return their stable errors.
    return _withLocalDatabaseWriteQueue(_writeQueueKey, () async {
      for (var attempt = 0; ; attempt++) {
        try {
          return await _database.transaction(action, exclusive: false);
        } on DatabaseException catch (error) {
          final resultCode = error.getResultCode();
          final primaryResultCode = resultCode == null
              ? null
              : resultCode & 0xff;
          if ((primaryResultCode != 5 && primaryResultCode != 6) ||
              attempt >= 8) {
            rethrow;
          }
          await Future<void>.delayed(Duration(milliseconds: 20 << attempt));
        }
      }
    });
  }

  void _ensureOpen() {
    if (_closed) throw StateError('Extension store is closed.');
  }
}
