import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:sqflite_common/sqlite_api.dart';

import '../identity/local_identity_repository.dart';
import '../audit/local_audit_event_repository.dart';
import '../local_data/local_store_contracts.dart';
import 'application_catalog_repository.dart';
import 'local_extension.dart';
import '../records/local_record_models.dart';
import '../schema/local_schema_repository.dart';
import 'application_lifecycle_models.dart';
import '../schema/schema_models.dart';
import '../records/local_numbering_repository.dart';

const localExtensionUpdateRecoveryTableName =
    'local_extension_update_recovery_points';

/// Owns local application activation, install/update recovery, and
/// enabled/disabled/uninstalled state transitions.
class LocalApplicationLifecycleRepository {
  const LocalApplicationLifecycleRepository({
    required this._transactions,
    required this._identity,
    required this._catalog,
    required this._records,
    required this._identityIds,
    required this._relationships,
    required this._schema,
    required this._platformApiVersion,
    required this._numbering,
    required this._clock,
    this.auditEvents,
  });

  final LocalStoreTransactionBoundary _transactions;
  final LocalOperationAuthorizationPort _identity;
  final LocalApplicationCatalogRepository _catalog;
  final LocalRecordDataPort _records;
  final LocalIdentityGenerationPort _identityIds;
  final LocalRelationshipPort _relationships;
  final LocalSchemaRepository _schema;
  final String _platformApiVersion;
  final LocalNumberingPort _numbering;
  final DateTime Function() _clock;
  final LocalAuditEventPort? auditEvents;

  Future<T> _captureAuthorizationDenial<T>(
    Future<T> Function() action, {
    required String correlationId,
  }) async {
    try {
      return await action();
    } on Object catch (error) {
      final reason = localAuditDenialReason(error);
      if (reason != null) {
        await recordLocalAuditDenialBestEffort(
          auditEvents,
          targetKind: 'package',
          reasonCode: reason,
          correlationId: correlationId,
        );
      }
      rethrow;
    }
  }

  Future<void> activate(String moduleId) async {
    _transactions.ensureOpen();
    final correlationId = generateLocalIdentityId();
    await _captureAuthorizationDenial(
      () => _identity.requireLocalPermission('platform.extensions.manage'),
      correlationId: correlationId,
    );
    await _captureAuthorizationDenial(
      () => _transactions.runRetryingWrite((transaction) async {
        await _identity.requireLocalPermissionWithin(
          transaction,
          'platform.extensions.manage',
        );
        final module = await transaction.query(
          localExtensionsTableName,
          where: 'module_id = ?',
          whereArgs: [moduleId],
          limit: 1,
        );
        if (module.isEmpty) throw StateError('Unknown extension: $moduleId');
        final extension = LocalExtension.fromRow(module.single);
        if (extension.state == ExtensionState.active) return;
        if (!extension.isInstalled) {
          throw const ExtensionStoreException(
            'APPLICATION_UNINSTALLED',
            'Import the local package to reinstall this application before activation.',
          );
        }
        await _catalog.validateDependenciesActive(
          transaction,
          extension.dependencies,
        );
        await _catalog.validateQualifiedReferenceTargets(transaction, moduleId);
        final definitions = await transaction.query(
          localDocTypesTableName,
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
            decodeStoredMap(row['metadata_json']),
          );
          await _records.validateExistingUniqueConstraints(
            transaction,
            definition,
          );
          await _records.validateStoredHierarchyGraph(transaction, definition);
          if (definition.namingSeries != null) {
            await _numbering.validateNumberingHistory(
              transaction,
              series: definition.namingSeries!,
              moduleId: definition.moduleId,
              docTypeName: definition.name,
            );
            await _numbering.validateExistingNumberingRecords(
              transaction,
              definition,
            );
          }
        }
        await transaction.update(
          localExtensionsTableName,
          {
            'state': ExtensionState.active.databaseValue,
            'updated_at_utc': _clock().toUtc().toIso8601String(),
          },
          where: 'module_id = ?',
          whereArgs: [moduleId],
        );
        await auditEvents?.appendSuccess(
          transaction,
          action: 'package.activate',
          targetKind: 'package',
          correlationId: correlationId,
        );
      }),
      correlationId: correlationId,
    );
  }

  Future<void> disable(String moduleId) async {
    _transactions.ensureOpen();
    final correlationId = generateLocalIdentityId();
    await _captureAuthorizationDenial(
      () => _identity.requireLocalPermission('platform.extensions.manage'),
      correlationId: correlationId,
    );
    await _captureAuthorizationDenial(
      () => _transactions.runRetryingWrite((transaction) async {
        await _identity.requireLocalPermissionWithin(
          transaction,
          'platform.extensions.manage',
        );
        final modules = await transaction.query(
          localExtensionsTableName,
          where: 'module_id = ?',
          whereArgs: [moduleId],
          limit: 1,
        );
        if (modules.isEmpty) throw StateError('Unknown extension: $moduleId');
        if (modules.single['state'] == ExtensionState.disabled.databaseValue) {
          return;
        }
        await _catalog.ensureNoActiveDependents(transaction, moduleId);
        await transaction.update(
          localExtensionsTableName,
          {
            'state': ExtensionState.disabled.databaseValue,
            'updated_at_utc': _clock().toUtc().toIso8601String(),
          },
          where: 'module_id = ?',
          whereArgs: [moduleId],
        );
        await auditEvents?.appendSuccess(
          transaction,
          action: 'package.disable',
          targetKind: 'package',
          correlationId: correlationId,
        );
      }),
      correlationId: correlationId,
    );
  }

  Future<void> uninstall(String moduleId) async {
    _transactions.ensureOpen();
    final correlationId = generateLocalIdentityId();
    await _captureAuthorizationDenial(
      () => _identity.requireLocalPermission('platform.extensions.manage'),
      correlationId: correlationId,
    );
    await _captureAuthorizationDenial(
      () => _transactions.runRetryingWrite((transaction) async {
        await _identity.requireLocalPermissionWithin(
          transaction,
          'platform.extensions.manage',
        );
        final modules = await transaction.query(
          localExtensionsTableName,
          where: 'module_id = ?',
          whereArgs: [moduleId],
          limit: 1,
        );
        if (modules.isEmpty) throw StateError('Unknown extension: $moduleId');
        if (modules.single['installation_state'] == 'UNINSTALLED') return;
        await _catalog.ensureNoDependents(transaction, moduleId);
        await revokeExtensionActionGrantsForRemovalWithin(
          transaction,
          moduleId,
        );
        await transaction.update(
          localExtensionsTableName,
          {
            'state': ExtensionState.disabled.databaseValue,
            'installation_state': 'UNINSTALLED',
            'updated_at_utc': _clock().toUtc().toIso8601String(),
          },
          where: 'module_id = ?',
          whereArgs: [moduleId],
        );
        await auditEvents?.appendSuccess(
          transaction,
          action: 'package.remove',
          targetKind: 'package',
          correlationId: correlationId,
        );
      }),
      correlationId: correlationId,
    );
  }

  Future<void> installBundle(
    ExtensionBundle bundle, {
    bool requireNewApplication = false,
  }) async {
    _transactions.ensureOpen();
    final correlationId = generateLocalIdentityId();
    await _captureAuthorizationDenial(
      () => _identity.requireLocalPermission('platform.extensions.manage'),
      correlationId: correlationId,
    );
    if (compareSemver(_platformApiVersion, bundle.manifest.minPlatformApi) <
        0) {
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
    final now = _clock().toUtc().toIso8601String();
    String? updateRecoveryId;

    await _captureAuthorizationDenial(
      () => _transactions.runRetryingWrite((transaction) async {
        await _identity.requireLocalPermissionWithin(
          transaction,
          'platform.extensions.manage',
        );
        final modules = await transaction.query(
          localExtensionsTableName,
          where: 'module_id = ?',
          whereArgs: [moduleId],
          limit: 1,
        );
        final wasUninstalled =
            modules.isNotEmpty &&
            modules.single['installation_state'] == 'UNINSTALLED';
        if (wasUninstalled || modules.isEmpty) {
          // Never resurrect historical action grants for a new installation.
          await revokeExtensionActionGrantsForRemovalWithin(
            transaction,
            moduleId,
          );
        }
        if (requireNewApplication && modules.isNotEmpty) {
          throw const ExtensionStoreException(
            'APPLICATION_ID_COLLISION',
            'An application with this ID already exists on this device.',
          );
        }
        await _catalog.validateDependencyGraph(
          transaction,
          moduleId: moduleId,
          dependencies: dependencies,
        );
        await _catalog.validateDependencyTargets(transaction, dependencies);

        final existingByName = <String, Map<String, dynamic>>{};
        if (modules.isNotEmpty) {
          final current = LocalExtension.fromRow(modules.single);
          final currentRows = await transaction.query(
            localDocTypesTableName,
            columns: const ['doctype_name', 'metadata_json'],
            where: 'module_id = ?',
            whereArgs: [moduleId],
          );
          for (final row in currentRows) {
            existingByName[row['doctype_name']! as String] = decodeStoredMap(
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
              localCustomizationsTableName,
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
              localDocTypesTableName,
              columns: const [localCustomFieldsJsonColumn],
              where: 'module_id = ? AND doctype_name = ?',
              whereArgs: [moduleId, entry.key],
              limit: 1,
            );
            final customFields = overlayRows.isEmpty
                ? const <Map<String, dynamic>>[]
                : _schema.customFieldsFromStorage(
                    overlayRows.single[localCustomFieldsJsonColumn],
                    moduleId: moduleId,
                    docTypeName: entry.key,
                  );
            final previousDefinition = DocTypeDefinition.fromJson(
              _schema.effectiveDocTypeMetadata(entry.value, customFields),
            );
            final nextDefinition = DocTypeDefinition.fromJson(
              _schema.effectiveDocTypeMetadata(next, customFields),
            );
            _schema.validateDefinition(nextDefinition);
            if (nextDefinition.schemaVersion <
                previousDefinition.schemaVersion) {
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
            if (nextDefinition.schemaVersion >
                previousDefinition.schemaVersion) {
              _schema.validateNonDestructiveUpgrade(
                previousDefinition,
                nextDefinition,
              );
            }
          }

          if (versionOrder == 0) {
            final unchanged =
                current.displayName == displayName &&
                current.description == description &&
                canonicalJson(current.reportDefinitions) == incomingReports &&
                canonicalJson(current.printFormatDefinitions) ==
                    incomingPrintFormats &&
                sameLocalDependencies(current.dependencies, dependencies) &&
                incomingByName.length == existingByName.length &&
                incomingByName.entries.every(
                  (entry) =>
                      existingByName.containsKey(entry.key) &&
                      canonicalJson(entry.value) ==
                          canonicalJson(existingByName[entry.key]),
                );
            if (unchanged) {
              final original =
                  modules.single['installed_bundle_json'] as String?;
              if (original != null &&
                  canonicalJson(decodeStoredMap(original)) !=
                      canonicalJson(bundle.toJson())) {
                throw const ExtensionStoreException(
                  'VERSION_CONFLICT',
                  'Package contents changed without increasing the extension version.',
                );
              }
              if (original == null) {
                await transaction.update(
                  localExtensionsTableName,
                  {
                    'installed_bundle_json': canonicalJson(bundle.toJson()),
                    if (modules.single['installation_state'] == 'UNINSTALLED')
                      'installation_state': 'INSTALLED',
                    if (modules.single['installation_state'] == 'UNINSTALLED')
                      'state': ExtensionState.draft.databaseValue,
                    'updated_at_utc': _clock().toUtc().toIso8601String(),
                  },
                  where: 'module_id = ?',
                  whereArgs: [moduleId],
                );
              } else if (modules.single['installation_state'] ==
                  'UNINSTALLED') {
                await transaction.update(
                  localExtensionsTableName,
                  {
                    'installation_state': 'INSTALLED',
                    'state': ExtensionState.draft.databaseValue,
                    'updated_at_utc': _clock().toUtc().toIso8601String(),
                  },
                  where: 'module_id = ?',
                  whereArgs: [moduleId],
                );
              }
              if (wasUninstalled) {
                await auditEvents?.appendSuccess(
                  transaction,
                  action: 'package.install',
                  targetKind: 'package',
                  correlationId: correlationId,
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
          await _catalog.validateDependentsForVersion(
            transaction,
            moduleId,
            bundle.version,
          );
          await _catalog.validateDependenciesActive(transaction, dependencies);
          final recoverySnapshot = <String, dynamic>{
            'formatVersion': 1,
            'moduleId': moduleId,
            'fromVersion': current.version,
            'toVersion': bundle.version,
            'extension': Map<String, Object?>.from(modules.single),
            'docTypes': (await transaction.query(
              localDocTypesTableName,
              where: 'module_id = ?',
              whereArgs: [moduleId],
            )).map(Map<String, Object?>.from).toList(growable: false),
            'records': (await transaction.query(
              localRecordsTableName,
              where: 'module_id = ?',
              whereArgs: [moduleId],
            )).map(Map<String, Object?>.from).toList(growable: false),
            'migrationHistory': (await transaction.query(
              localSchemaMigrationHistoryTableName,
              where: 'module_id = ?',
              whereArgs: [moduleId],
            )).map(Map<String, Object?>.from).toList(growable: false),
            'numberingCounters': (await transaction.query(
              localNumberingCountersTableName,
              where: 'module_id = ?',
              whereArgs: [moduleId],
            )).map(Map<String, Object?>.from).toList(growable: false),
          };
          final recoveryJson = canonicalJson(recoverySnapshot);
          updateRecoveryId = _identityIds.newLocalIdentityId();
          await transaction.insert(localExtensionUpdateRecoveryTableName, {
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
            localExtensionsTableName,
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
          await transaction.insert(localExtensionsTableName, {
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
          _schema.validateDefinition(definition);
          _relationships.validateRelationshipDeclarations(
            entry.value,
            knownNames,
          );
          if (definition.allFields.any(
            (field) =>
                field.type == 'reference' &&
                field.referenceModuleId == null &&
                !knownNames.contains(field.referenceTo),
          )) {
            throw ExtensionStoreException(
              'UNKNOWN_RELATION_TARGET',
              '${definition.name} refers to a DocType outside the installed package.',
            );
          }
          final previous = existingByName[entry.key];
          if (previous != null) {
            await _relationships.validateRelationshipChanges(
              transaction,
              moduleId: moduleId,
              sourceDocType: entry.key,
              previousMetadata: previous,
              nextMetadata: entry.value,
            );
          }
          if (previous == null) {
            await transaction.insert(localDocTypesTableName, {
              'module_id': moduleId,
              'doctype_name': entry.key,
              'schema_version': definition.schemaVersion,
              'metadata_json': canonicalJson(entry.value),
            });
          } else if (canonicalJson(previous) != canonicalJson(entry.value)) {
            final overlayRows = await transaction.query(
              localDocTypesTableName,
              columns: const [localCustomFieldsJsonColumn],
              where: 'module_id = ? AND doctype_name = ?',
              whereArgs: [moduleId, entry.key],
              limit: 1,
            );
            final customFields = overlayRows.isEmpty
                ? const <Map<String, dynamic>>[]
                : _schema.customFieldsFromStorage(
                    overlayRows.single[localCustomFieldsJsonColumn],
                    moduleId: moduleId,
                    docTypeName: entry.key,
                  );
            final previousDefinition = DocTypeDefinition.fromJson(
              _schema.effectiveDocTypeMetadata(previous, customFields),
            );
            final nextDefinition = DocTypeDefinition.fromJson(
              _schema.effectiveDocTypeMetadata(entry.value, customFields),
            );
            final migrationPath = _schema.migrationPath(
              nextDefinition,
              fromVersion: previousDefinition.schemaVersion,
              toVersion: nextDefinition.schemaVersion,
            );
            await _schema.validateMigrationHistory(
              transaction,
              definition: nextDefinition,
              installedVersion: previousDefinition.schemaVersion,
              targetVersion: nextDefinition.schemaVersion,
            );
            final migratedCounts = await _records.migrateLocalRecords(
              transaction,
              previousDefinition: previousDefinition,
              nextDefinition: nextDefinition,
              now: now,
            );
            await _schema.recordSchemaMigrations(
              transaction,
              moduleId: moduleId,
              docTypeName: entry.key,
              path: migrationPath,
              migratedCounts: migratedCounts,
              appliedAtUtc: now,
            );
            await transaction.update(
              localDocTypesTableName,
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
            localExtensionUpdateRecoveryTableName,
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
            decodeStoredMap(rows.single['snapshot_json']),
          )..['updatedState'] = await currentUpdateState(transaction, moduleId);
          final recoveryJson = canonicalJson(recoverySnapshot);
          await transaction.update(
            localExtensionUpdateRecoveryTableName,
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
        await auditEvents?.appendSuccess(
          transaction,
          action: modules.isEmpty || wasUninstalled
              ? 'package.install'
              : 'package.update',
          targetKind: 'package',
          correlationId: correlationId,
        );
      }),
      correlationId: correlationId,
    );
  }

  Future<void> rollbackLocalExtensionUpdate(
    String moduleId, {
    required String recoveryId,
  }) async {
    _transactions.ensureOpen();
    final correlationId = generateLocalIdentityId();
    await _captureAuthorizationDenial(
      () => _identity.requireLocalPermission('platform.extensions.manage'),
      correlationId: correlationId,
    );
    await _captureAuthorizationDenial(
      () => _transactions.runRetryingWrite((transaction) async {
        await _identity.requireLocalPermissionWithin(
          transaction,
          'platform.extensions.manage',
        );
        final point = await getUpdateRecoveryPoint(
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
        final current = await currentUpdateState(transaction, moduleId);
        if (canonicalJson(rollbackComparableState(current)) !=
            canonicalJson(
              rollbackComparableState(Map<String, dynamic>.from(expectedState)),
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
        await _catalog.validateDependentsForVersion(
          transaction,
          moduleId,
          point.fromVersion,
        );
        await _catalog.validateDependenciesActive(
          transaction,
          decodeLocalDependencies(
            priorExtension['dependencies_json']! as String,
          ),
        );

        await transaction.delete(
          localRecordsTableName,
          where: 'module_id = ?',
          whereArgs: [moduleId],
        );
        await transaction.delete(
          localSchemaMigrationHistoryTableName,
          where: 'module_id = ?',
          whereArgs: [moduleId],
        );
        await transaction.delete(
          localNumberingCountersTableName,
          where: 'module_id = ?',
          whereArgs: [moduleId],
        );
        await transaction.delete(
          localDocTypesTableName,
          where: 'module_id = ?',
          whereArgs: [moduleId],
        );
        await transaction.update(
          localExtensionsTableName,
          Map<String, Object?>.from(priorExtension),
          where: 'module_id = ?',
          whereArgs: [moduleId],
        );
        for (final row in docTypes) {
          await transaction.insert(
            localDocTypesTableName,
            Map<String, Object?>.from(row as Map),
          );
        }
        for (final row in records) {
          await transaction.insert(
            localRecordsTableName,
            Map<String, Object?>.from(row as Map),
          );
        }
        for (final row in history) {
          await transaction.insert(
            localSchemaMigrationHistoryTableName,
            Map<String, Object?>.from(row as Map),
          );
        }
        for (final row in counters) {
          await transaction.insert(
            localNumberingCountersTableName,
            Map<String, Object?>.from(row as Map),
          );
        }
        await transaction.delete(
          localExtensionUpdateRecoveryTableName,
          where: 'recovery_id = ?',
          whereArgs: [recoveryId],
        );
        await auditEvents?.appendSuccess(
          transaction,
          action: 'package.update',
          targetKind: 'package',
          correlationId: correlationId,
        );
      }),
      correlationId: correlationId,
    );
  }

  Future<LocalExtensionUpdateRecoveryPoint?> getLatestUpdateRecoveryPoint(
    String moduleId,
  ) async {
    _transactions.ensureOpen();
    await _identity.requireLocalPermission('platform.extensions.read');
    final rows = await _transactions.withDatabaseExecutor(
      (executor) => executor.query(
        localExtensionUpdateRecoveryTableName,
        where: 'module_id = ?',
        whereArgs: [moduleId],
        orderBy: 'created_at_utc DESC, recovery_id DESC',
        limit: 1,
      ),
    );
    if (rows.isEmpty) return null;
    try {
      final row = rows.single;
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

  Future<LocalExtensionRollbackPreview> previewLocalExtensionRollback(
    String moduleId, {
    String? recoveryId,
  }) async {
    _transactions.ensureOpen();
    await _identity.requireLocalPermission('platform.extensions.manage');
    final point = recoveryId == null
        ? await getLatestUpdateRecoveryPoint(moduleId)
        : await getUpdateRecoveryPoint(moduleId, recoveryId: recoveryId);
    if (point == null) {
      throw const ExtensionStoreException(
        'UPDATE_RECOVERY_POINT_MISSING',
        'No local recovery point exists for this application update.',
      );
    }
    final current = await _transactions.withDatabaseExecutor(
      (executor) => currentUpdateState(executor, moduleId),
    );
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
        canonicalJson(rollbackComparableState(current)) !=
        canonicalJson(
          rollbackComparableState(Map<String, dynamic>.from(expected)),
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

  Future<LocalExtensionUpdateRecoveryPoint?> getUpdateRecoveryPoint(
    String moduleId, {
    required String recoveryId,
    DatabaseExecutor? executor,
  }) async {
    Future<List<Map<String, Object?>>> read(DatabaseExecutor db) => db.query(
      localExtensionUpdateRecoveryTableName,
      where: 'module_id = ? AND recovery_id = ?',
      whereArgs: [moduleId, recoveryId],
      limit: 1,
    );
    final rows = executor == null
        ? await _transactions.withDatabaseExecutor(read)
        : await read(executor);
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

  Future<Map<String, dynamic>> currentUpdateState(
    DatabaseExecutor executor,
    String moduleId,
  ) async => {
    'extension': (await executor.query(
      localExtensionsTableName,
      where: 'module_id = ?',
      whereArgs: [moduleId],
      limit: 1,
    )).map(Map<String, Object?>.from).firstOrNull,
    'docTypes': (await executor.query(
      localDocTypesTableName,
      where: 'module_id = ?',
      whereArgs: [moduleId],
    )).map(Map<String, Object?>.from).toList(growable: false),
    'records': (await executor.query(
      localRecordsTableName,
      where: 'module_id = ?',
      whereArgs: [moduleId],
    )).map(Map<String, Object?>.from).toList(growable: false),
    'migrationHistory': (await executor.query(
      localSchemaMigrationHistoryTableName,
      where: 'module_id = ?',
      whereArgs: [moduleId],
    )).map(Map<String, Object?>.from).toList(growable: false),
    'numberingCounters': (await executor.query(
      localNumberingCountersTableName,
      where: 'module_id = ?',
      whereArgs: [moduleId],
    )).map(Map<String, Object?>.from).toList(growable: false),
  };

  Map<String, dynamic> rollbackComparableState(Map<String, dynamic> state) {
    final extension = state['extension'];
    if (extension is Map) {
      state['extension'] = Map<String, dynamic>.from(extension)
        ..remove('state')
        ..remove('updated_at_utc');
    }
    return state;
  }
}
