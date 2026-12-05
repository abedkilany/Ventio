import 'dart:convert';

import 'package:sqflite_common/sqlite_api.dart';
import 'package:ventio_core/ventio_core.dart';

import '../identity/local_identity_repository.dart';
import '../audit/local_audit_event_repository.dart';
import '../local_data/local_store_contracts.dart';
import '../schema/schema_models.dart';
import 'local_extension.dart';

Map<String, String> normalizeLocalDependencies(
  String moduleId,
  Map<String, String> dependencies,
) {
  if (dependencies.length > 32) {
    throw const ExtensionStoreException(
      'TOO_MANY_DEPENDENCIES',
      'An extension may declare at most 32 dependencies.',
    );
  }
  final normalized = <String, String>{};
  for (final entry in dependencies.entries) {
    if (!isValidLocalModuleId(entry.key) ||
        entry.key.length > 128 ||
        isReservedModuleId(entry.key)) {
      throw ExtensionStoreException(
        'INVALID_DEPENDENCY_ID',
        'Invalid dependency module ID: ${entry.key}',
      );
    }
    if (entry.key == moduleId) {
      throw const ExtensionStoreException(
        'INVALID_DEPENDENCY',
        'An extension cannot depend on itself.',
      );
    }
    semverParts(entry.value);
    normalized[entry.key] = entry.value;
  }
  return Map.unmodifiable(normalized);
}

Map<String, String> decodeLocalDependencies(String source) {
  final decoded = jsonDecode(source);
  if (decoded is! Map ||
      decoded.keys.any((key) => key is! String) ||
      decoded.values.any((value) => value is! String)) {
    throw const FormatException('Stored extension dependencies are invalid.');
  }
  final dependencies = decoded.cast<String, String>();
  if (dependencies.keys.any(
    (id) => !isValidLocalModuleId(id) || isReservedModuleId(id),
  )) {
    throw const FormatException('Stored extension dependencies are invalid.');
  }
  return dependencies;
}

bool localVersionSatisfies(String version, String minimumCompatibleVersion) {
  final current = semverParts(version);
  final minimum = semverParts(minimumCompatibleVersion);
  if (compareSemver(version, minimumCompatibleVersion) < 0) return false;
  if (minimum[0] == 0) {
    return current[0] == 0 && current[1] == minimum[1];
  }
  return current[0] == minimum[0];
}

bool sameLocalDependencies(
  Map<String, String> left,
  Map<String, String> right,
) =>
    left.length == right.length &&
    left.entries.every((entry) => right[entry.key] == entry.value);

/// Owns local extension catalog SQL and dependency consistency rules.
/// It shares the one transaction boundary and delegates authorization to the
/// identity capability; it never imports or calls the facade.
class LocalApplicationCatalogRepository
    implements LocalSharedOperationPolicyPort {
  LocalApplicationCatalogRepository({
    required this._transactions,
    required this._identity,
    required this._clock,
    this.auditEvents,
  });

  final LocalStoreTransactionBoundary _transactions;
  final LocalOperationAuthorizationPort _identity;
  final DateTime Function() _clock;
  final LocalAuditEventPort? auditEvents;

  @override
  Future<DocTypeDefinition> resolveQualifiedReferenceTarget({
    required DatabaseExecutor executor,
    required String sourceModuleId,
    required String sourceDocTypeName,
    required String targetModuleId,
    required String targetDocTypeName,
  }) async {
    final sourceBundle = await _requireActiveInstalledBundle(
      executor,
      sourceModuleId,
    );
    final targetBundle = await _requireActiveInstalledBundle(
      executor,
      targetModuleId,
    );
    final sourceType = sourceBundle.docTypes
        .where((type) => type.name == sourceDocTypeName)
        .firstOrNull;
    final targetType = targetBundle.docTypes
        .where((type) => type.name == targetDocTypeName)
        .firstOrNull;
    final minimum = sourceBundle.dependencyVersions[targetModuleId];
    if (sourceType == null ||
        targetType == null ||
        minimum == null ||
        !localVersionSatisfies(targetBundle.version, minimum)) {
      throw _sharedOperationUnavailable();
    }
    return targetType;
  }

  Future<void> validateQualifiedReferenceTargets(
    DatabaseExecutor executor,
    String sourceModuleId,
  ) async {
    final localTypes = await executor.query(
      localDocTypesTableName,
      columns: const ['metadata_json'],
      where: 'module_id = ?',
      whereArgs: [sourceModuleId],
    );
    final hasQualifiedReferences = localTypes.any((row) {
      final definition = DocTypeDefinition.fromJson(
        _decodeStoredMap(row['metadata_json']),
      );
      return definition.fields.any((field) => field.referenceModuleId != null);
    });
    if (!hasQualifiedReferences) return;
    final sourceBundle = await _requireActiveInstalledBundle(
      executor,
      sourceModuleId,
      requireActive: false,
    );
    for (final sourceType in sourceBundle.docTypes) {
      for (final field in sourceType.fields) {
        final targetModuleId = field.referenceModuleId;
        if (targetModuleId == null) continue;
        final minimum = sourceBundle.dependencyVersions[targetModuleId];
        final targetBundle = await _requireActiveInstalledBundle(
          executor,
          targetModuleId,
        );
        final targetExists = targetBundle.docTypes.any(
          (type) => type.name == field.referenceTo,
        );
        if (minimum == null ||
            !targetExists ||
            !localVersionSatisfies(targetBundle.version, minimum)) {
          throw _sharedOperationUnavailable();
        }
      }
    }
  }

  @override
  Future<DocTypeDefinition> requireSharedOperation({
    required DatabaseExecutor executor,
    required String sourceModuleId,
    required String sourceDocTypeName,
    required String targetModuleId,
    required String targetDocTypeName,
    required String operationId,
    required int operationVersion,
    required String operationKind,
  }) async {
    final sourceBundle = await _requireActiveInstalledBundle(
      executor,
      sourceModuleId,
    );
    final targetBundle = await _requireActiveInstalledBundle(
      executor,
      targetModuleId,
    );
    final sourceType = sourceBundle.docTypes
        .where((type) => type.name == sourceDocTypeName)
        .firstOrNull;
    final minimum = sourceBundle.dependencyVersions[targetModuleId];
    if (sourceType == null ||
        !sourceBundle.manifest.entryPoints.contains(sourceDocTypeName) ||
        minimum == null ||
        !localVersionSatisfies(targetBundle.version, minimum)) {
      throw _sharedOperationUnavailable();
    }
    final targetType = targetBundle.docTypes
        .where((type) => type.name == targetDocTypeName)
        .firstOrNull;
    if (targetType == null ||
        !targetType.sharedOperations.any(
          (operation) =>
              operation.id == operationId &&
              operation.version == operationVersion &&
              operation.kind == operationKind,
        )) {
      throw _sharedOperationUnavailable();
    }
    return targetType;
  }

  Future<ExtensionBundle> _requireActiveInstalledBundle(
    DatabaseExecutor executor,
    String moduleId, {
    bool requireActive = true,
  }) async {
    final rows = await executor.query(
      localExtensionsTableName,
      where: 'module_id = ?',
      whereArgs: [moduleId],
      limit: 1,
    );
    if (rows.isEmpty) throw _sharedOperationUnavailable();
    late final LocalExtension local;
    try {
      local = LocalExtension.fromRow(rows.single);
    } on Object {
      throw _sharedOperationUnavailable();
    }
    if ((requireActive && local.state != ExtensionState.active) ||
        !local.isInstalled) {
      throw _sharedOperationUnavailable();
    }
    final raw = rows.single['installed_bundle_json'] as String?;
    if (raw == null) throw _sharedOperationUnavailable();
    late final ExtensionBundle bundle;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map || decoded.keys.any((key) => key is! String)) {
        throw const FormatException('Invalid installed package snapshot.');
      }
      bundle = ExtensionBundle.fromJson(
        decoded.cast<String, dynamic>(),
        allowSensitiveDocTypes: true,
      );
    } on Object {
      throw _sharedOperationUnavailable();
    }
    final types = await executor.query(
      localDocTypesTableName,
      where: 'module_id = ?',
      whereArgs: [moduleId],
    );
    try {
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
                canonicalJson(_decodeStoredMap(row['metadata_json'])) ==
                    canonicalJson(type);
          });
      if (!valid) throw _sharedOperationUnavailable();
    } on ExtensionStoreException {
      rethrow;
    } on Object {
      throw _sharedOperationUnavailable();
    }
    return bundle;
  }

  Map<String, dynamic> _decodeStoredMap(Object? raw) {
    if (raw is! String) throw const FormatException('Invalid stored map.');
    final decoded = jsonDecode(raw);
    if (decoded is! Map || decoded.keys.any((key) => key is! String)) {
      throw const FormatException('Invalid stored map.');
    }
    return decoded.cast<String, dynamic>();
  }

  ExtensionStoreException _sharedOperationUnavailable() =>
      const ExtensionStoreException(
        'SHARED_OPERATION_UNAVAILABLE',
        'The local operation is unavailable for the current workspace policy.',
      );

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

  Future<void> createExtension({
    required String moduleId,
    required String displayName,
    required String description,
    String version = '0.1.0',
    Map<String, String> dependencies = const {},
  }) async {
    _transactions.ensureOpen();
    final correlationId = generateLocalIdentityId();
    await _captureAuthorizationDenial(
      () => _identity.requireLocalPermission('platform.extensions.manage'),
      correlationId: correlationId,
    );
    final id = moduleId.trim();
    final name = displayName.trim();
    final summary = description.trim();
    if (!isValidLocalModuleId(id) ||
        id.length > 128 ||
        isReservedModuleId(id)) {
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
    final normalizedDependencies = normalizeLocalDependencies(id, dependencies);
    final now = _clock().toUtc().toIso8601String();
    try {
      await _captureAuthorizationDenial(
        () => _transactions.runRetryingWrite((transaction) async {
          await _identity.requireLocalPermissionWithin(
            transaction,
            'platform.extensions.manage',
          );
          await validateDependencyGraph(
            transaction,
            moduleId: id,
            dependencies: normalizedDependencies,
          );
          await validateDependencyTargets(transaction, normalizedDependencies);
          await transaction.insert(localExtensionsTableName, {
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
        }),
        correlationId: correlationId,
      );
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
    _transactions.ensureOpen();
    await _identity.requireLocalPermission('platform.extensions.read');
    final rows = await _transactions.withDatabaseExecutor(
      (database) => database.query(
        localExtensionsTableName,
        where: "installation_state = 'INSTALLED'",
        orderBy: 'display_name COLLATE NOCASE, module_id',
      ),
    );
    return List.unmodifiable(rows.map(LocalExtension.fromRow));
  }

  Future<List<LocalExtension>> listUninstalledExtensions() async {
    _transactions.ensureOpen();
    await _identity.requireLocalPermission('platform.extensions.read');
    final rows = await _transactions.withDatabaseExecutor(
      (database) => database.query(
        localExtensionsTableName,
        where: "installation_state = 'UNINSTALLED'",
        orderBy: 'display_name COLLATE NOCASE, module_id',
      ),
    );
    return List.unmodifiable(rows.map(LocalExtension.fromRow));
  }

  Future<LocalExtension?> getExtension(String moduleId) async {
    _transactions.ensureOpen();
    await _identity.requireLocalPermission('platform.extensions.read');
    final rows = await _transactions.withDatabaseExecutor(
      (database) => database.query(
        localExtensionsTableName,
        where: 'module_id = ?',
        whereArgs: [moduleId],
        limit: 1,
      ),
    );
    return rows.isEmpty ? null : LocalExtension.fromRow(rows.single);
  }

  Future<void> updateExtensionDetails({
    required String moduleId,
    required String displayName,
    required String description,
    required String version,
    Map<String, String>? dependencies,
  }) async {
    final correlationId = generateLocalIdentityId();
    _transactions.ensureOpen();
    await _captureAuthorizationDenial(
      () => _identity.requireLocalPermission('platform.extensions.manage'),
      correlationId: correlationId,
    );
    final name = displayName.trim();
    final summary = description.trim();
    semverParts(version);
    if (name.isEmpty || name.length > 120 || summary.length > 2000) {
      throw const ExtensionStoreException(
        'INVALID_EXTENSION_DETAILS',
        'Enter a name up to 120 characters and a description up to 2,000 characters.',
      );
    }
    await _captureAuthorizationDenial(
      () => _transactions.runRetryingWrite((transaction) async {
        await _identity.requireLocalPermissionWithin(
          transaction,
          'platform.extensions.manage',
        );
        final rows = await transaction.query(
          localExtensionsTableName,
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
        final nextDependencies = normalizeLocalDependencies(
          moduleId,
          dependencies ?? existing.dependencies,
        );
        if (existing.displayName == name &&
            existing.description == summary &&
            existing.version == version &&
            sameLocalDependencies(existing.dependencies, nextDependencies)) {
          return;
        }
        if (existing.state == ExtensionState.active &&
            !sameLocalDependencies(existing.dependencies, nextDependencies)) {
          throw const ExtensionStoreException(
            'DISABLE_BEFORE_DEPENDENCY_CHANGE',
            'Disable the extension before changing its dependencies.',
          );
        }
        await validateDependencyGraph(
          transaction,
          moduleId: moduleId,
          dependencies: nextDependencies,
        );
        await validateDependencyTargets(transaction, nextDependencies);
        await validateDependentsForVersion(transaction, moduleId, version);
        await transaction.update(
          localExtensionsTableName,
          {
            'display_name': name,
            'description': summary,
            'version': version,
            'dependencies_json': canonicalJson(nextDependencies),
            'updated_at_utc': _clock().toUtc().toIso8601String(),
          },
          where: 'module_id = ?',
          whereArgs: [moduleId],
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

  Future<void> validateDependencyTargets(
    DatabaseExecutor executor,
    Map<String, String> dependencies,
  ) async {
    for (final entry in dependencies.entries) {
      final rows = await executor.query(
        localExtensionsTableName,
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
      if (!localVersionSatisfies(currentVersion, entry.value)) {
        throw ExtensionStoreException(
          'INCOMPATIBLE_DEPENDENCY',
          '${entry.key} $currentVersion does not satisfy the compatible range starting at ${entry.value}.',
        );
      }
    }
  }

  Future<void> validateDependencyGraph(
    DatabaseExecutor executor, {
    required String moduleId,
    required Map<String, String> dependencies,
  }) async {
    final rows = await executor.query(
      localExtensionsTableName,
      columns: const ['module_id', 'dependencies_json'],
    );
    final graph = <String, Set<String>>{
      for (final row in rows)
        row['module_id']! as String: decodeLocalDependencies(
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

  Future<void> validateDependenciesActive(
    DatabaseExecutor executor,
    Map<String, String> dependencies,
  ) async {
    for (final entry in dependencies.entries) {
      final rows = await executor.query(
        localExtensionsTableName,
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
      if (!localVersionSatisfies(
        rows.single['version']! as String,
        entry.value,
      )) {
        throw ExtensionStoreException(
          'INCOMPATIBLE_DEPENDENCY',
          '${entry.key} no longer satisfies the required compatible version ${entry.value}.',
        );
      }
    }
  }

  Future<void> validateDependentsForVersion(
    DatabaseExecutor executor,
    String moduleId,
    String version,
  ) async {
    final rows = await executor.query(
      localExtensionsTableName,
      columns: const ['module_id', 'dependencies_json'],
    );
    for (final row in rows) {
      final dependencies = decodeLocalDependencies(
        row['dependencies_json']! as String,
      );
      final requiredVersion = dependencies[moduleId];
      if (requiredVersion != null &&
          !localVersionSatisfies(version, requiredVersion)) {
        throw ExtensionStoreException(
          'BREAKING_DEPENDENCY_UPDATE',
          '${row['module_id']} requires $moduleId compatible with $requiredVersion.',
        );
      }
    }
  }

  Future<void> ensureNoActiveDependents(
    DatabaseExecutor executor,
    String moduleId,
  ) async {
    final rows = await executor.query(
      localExtensionsTableName,
      columns: const ['module_id', 'state', 'dependencies_json'],
    );
    for (final row in rows) {
      if (row['state'] == ExtensionState.active.databaseValue &&
          decodeLocalDependencies(
            row['dependencies_json']! as String,
          ).containsKey(moduleId)) {
        throw ExtensionStoreException(
          'ACTIVE_DEPENDENTS',
          'Disable ${row['module_id']} before disabling $moduleId.',
        );
      }
    }
  }

  Future<void> ensureNoDependents(
    DatabaseExecutor executor,
    String moduleId,
  ) async {
    final rows = await executor.query(
      localExtensionsTableName,
      columns: const ['module_id', 'dependencies_json'],
    );
    for (final row in rows) {
      if (decodeLocalDependencies(
        row['dependencies_json']! as String,
      ).containsKey(moduleId)) {
        throw ExtensionStoreException(
          'EXTENSION_IS_DEPENDENCY',
          'Remove ${row['module_id']} dependency on $moduleId before removing it.',
        );
      }
    }
  }
}
