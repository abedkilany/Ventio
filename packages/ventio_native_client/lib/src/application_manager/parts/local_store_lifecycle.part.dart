part of '../local_extension_store.dart';

extension _LocalStoreLifecycleOperations on LocalExtensionStore {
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
        decodeLocalDependencies(priorExtension['dependencies_json']! as String),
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
              sameLocalDependencies(current.dependencies, dependencies) &&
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
        updateRecoveryId = _identity.newLocalIdentityId();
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
        _relationships.validateRelationshipDeclarations(entry.value, knownNames);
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
          await _relationships.validateRelationshipChanges(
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




}
