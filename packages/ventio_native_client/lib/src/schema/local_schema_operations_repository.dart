import 'dart:convert';

import 'package:sqflite_common/sqlite_api.dart';
import 'package:ventio_core/ventio_core.dart';

import '../identity/local_identity_repository.dart';
import '../applications/local_extension.dart';
import '../local_data/local_store_contracts.dart';
import '../records/local_record_models.dart';
import '../schema/local_schema_repository.dart';
import '../schema/schema_models.dart';

class LocalSchemaOperationsRepository implements LocalSchemaOperationsPort {
  const LocalSchemaOperationsRepository({
    required this._transactions,
    required this._identity,
    required this._schema,
    required this._records,
    required this._relationships,
    required this._numbering,
    required this._clock,
  });

  final LocalStoreTransactionBoundary _transactions;
  final LocalOperationAuthorizationPort _identity;
  final LocalSchemaRepository _schema;
  final LocalRecordDataPort _records;
  final LocalRelationshipPort _relationships;
  final LocalNumberingPort _numbering;
  final DateTime Function() _clock;

  @override
  Future<void> saveDocType(Map<String, dynamic> metadata) async {
    _transactions.ensureOpen();
    await _identity.requireLocalPermission('platform.extensions.manage');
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
      final rows = await _transactions.withDatabaseExecutor(
        (executor) => executor.query(
          localDocTypesTableName,
          columns: const [localCustomFieldsJsonColumn],
          where: 'module_id = ? AND doctype_name = ?',
          whereArgs: [input['moduleId'], input['name']],
          limit: 1,
        ),
      );
      if (rows.isNotEmpty) {
        final previousFields = _schema.customFieldsFromStorage(
          rows.single[localCustomFieldsJsonColumn],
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
        _schema.validateRemoveCustomFieldsFromLayout(input, removedNames);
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
    if (!const {'operational', 'sensitive'}.contains(definition.kind)) {
      throw const ExtensionStoreException(
        'UNSUPPORTED_DOCTYPE_KIND',
        'Only operational and sensitive DocTypes are supported by the local data engine.',
      );
    }
    _schema.validateDefinition(definition);
    final now = _clock().toUtc().toIso8601String();
    await _transactions.runRetryingWrite((transaction) async {
      await _identity.requireLocalPermissionWithin(
        transaction,
        'platform.extensions.manage',
      );
      await _saveDocTypeInTransaction(
        transaction,
        input: input,
        definition: definition,
        now: now,
      );
    });
  }

  Future<void> _saveDocTypeInTransaction(
    Transaction transaction, {
    required Map<String, dynamic> input,
    required DocTypeDefinition definition,
    required String now,
  }) async {
    final moduleId = definition.moduleId;
    final activeOverlays = await transaction.query(
      localCustomizationsTableName,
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
    await _records.validateStoredHierarchyGraph(transaction, definition);
    final extensions = await transaction.query(
      localExtensionsTableName,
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
      localDocTypesTableName,
      columns: const ['metadata_json', localCustomFieldsJsonColumn],
      where: 'module_id = ? AND doctype_name = ?',
      whereArgs: [moduleId, definition.name],
      limit: 1,
    );
    final knownRows = await transaction.query(
      localDocTypesTableName,
      columns: const ['doctype_name'],
      where: 'module_id = ?',
      whereArgs: [moduleId],
    );
    final knownNames =
        knownRows.map((row) => row['doctype_name']! as String).toSet()
          ..add(definition.name);
    _relationships.validateRelationshipDeclarations(input, knownNames);
    for (final field in definition.allFields.where(
      (item) => item.type == 'reference' && item.referenceModuleId == null,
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
        : decodeStoredMap(oldRows.single['metadata_json']);
    if (previousBaseJson != null) {
      await _relationships.validateRelationshipChanges(
        transaction,
        moduleId: moduleId,
        sourceDocType: definition.name,
        previousMetadata: previousBaseJson,
        nextMetadata: input,
      );
    }
    final previousCustomFields = oldRows.isEmpty
        ? const <Map<String, dynamic>>[]
        : _schema.customFieldsFromStorage(
            oldRows.single[localCustomFieldsJsonColumn],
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
    _schema.validateRemoveCustomFieldsFromLayout(
      baseMetadata,
      customLayoutNames,
    );
    final candidateBase = DocTypeDefinition.fromJson(baseMetadata);
    _schema.validateDefinition(candidateBase);
    _schema.validateCustomFieldOverlay(candidateBase, customFields);
    await _schema.validateCustomFieldTransition(
      transaction,
      moduleId: moduleId,
      docTypeName: definition.name,
      previousFields: previousCustomFields,
      nextFields: customFields,
    );

    final sameSchema =
        previousBaseJson != null &&
        _schema.validateSameBaseExceptGeneratedVersion(
          previousBaseJson,
          baseMetadata,
        );
    final nextBaseJson = sameSchema
        ? <String, dynamic>{
            for (final entry in baseMetadata.entries)
              if (entry.key != 'migrations') entry.key: entry.value,
            'schemaVersion': previousBaseJson['schemaVersion'],
            if (previousBaseJson.containsKey('migrations'))
              'migrations': previousBaseJson['migrations'],
          }
        : baseMetadata;
    final nextBase = DocTypeDefinition.fromJson(nextBaseJson);
    final baseChanged =
        previousBaseJson != null &&
        canonicalJson(previousBaseJson) != canonicalJson(nextBaseJson);
    final nextDefinition = DocTypeDefinition.fromJson(
      _schema.effectiveDocTypeMetadata(nextBaseJson, customFields),
    );
    _schema.validateDefinition(nextDefinition);

    if (nextDefinition.namingSeries != null) {
      await _numbering.validateNumberingHistory(
        transaction,
        series: nextDefinition.namingSeries!,
        moduleId: moduleId,
        docTypeName: definition.name,
      );
      await _numbering.validateExistingNumberingRecords(
        transaction,
        nextDefinition,
      );
      if (previousBaseJson != null) {
        final previousSeries = DocTypeDefinition.fromJson(
          previousBaseJson,
        ).namingSeries;
        if (previousSeries != null &&
            canonicalJson(previousSeries.toJson()) !=
                canonicalJson(nextDefinition.namingSeries!.toJson())) {
          final records = await transaction.query(
            localRecordsTableName,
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
        if (!sameSchema) {
          if (nextBase.schemaVersion <= previousBase.schemaVersion) {
            throw const ExtensionStoreException(
              'SCHEMA_VERSION_REQUIRED',
              'A saved DocType update must increase its schema version.',
            );
          }
          final retainedPrevious = _schema.effectiveDocTypeMetadata(
            previousBaseJson,
            previousCustomFields
                .where((field) => customNames.contains(field['name']))
                .toList(growable: false),
          );
          final previousForUpgrade = DocTypeDefinition.fromJson(
            retainedPrevious,
          );
          _schema.validateNonDestructiveUpgrade(
            previousForUpgrade,
            nextDefinition,
          );
          final migrationPath = _schema.migrationPath(
            nextDefinition,
            fromVersion: previousForUpgrade.schemaVersion,
            toVersion: nextDefinition.schemaVersion,
          );
          await _schema.validateMigrationHistory(
            transaction,
            definition: nextDefinition,
            installedVersion: previousForUpgrade.schemaVersion,
            targetVersion: nextDefinition.schemaVersion,
          );
          final migratedCounts = await _records.migrateLocalRecords(
            transaction,
            previousDefinition: previousForUpgrade,
            nextDefinition: nextDefinition,
            now: now,
          );
          await _schema.recordSchemaMigrations(
            transaction,
            moduleId: moduleId,
            docTypeName: definition.name,
            path: migrationPath,
            migratedCounts: migratedCounts,
            appliedAtUtc: now,
          );
          await _records.validateStoredHierarchyGraph(
            transaction,
            nextDefinition,
          );
          await _records.validateExistingUniqueConstraints(
            transaction,
            nextDefinition,
          );
          final module = LocalExtension.fromRow(extensions.single);
          await transaction.update(
            localExtensionsTableName,
            {
              'version': _nextSchemaPatch(module.version),
              'updated_at_utc': now,
            },
            where: 'module_id = ?',
            whereArgs: [moduleId],
          );
        }
        await transaction.update(
          localDocTypesTableName,
          {
            'schema_version': nextBase.schemaVersion,
            'metadata_json': canonicalJson(nextBaseJson),
          },
          where: 'module_id = ? AND doctype_name = ?',
          whereArgs: [moduleId, definition.name],
        );
      }
      final previousCustomJson = _schema.encodeCustomFields(
        moduleId: moduleId,
        docTypeName: definition.name,
        fields: previousCustomFields,
      );
      final nextCustomJson = _schema.encodeCustomFields(
        moduleId: moduleId,
        docTypeName: definition.name,
        fields: customFields,
      );
      if (previousCustomJson != nextCustomJson) {
        await transaction.update(
          localDocTypesTableName,
          {localCustomFieldsJsonColumn: nextCustomJson},
          where: 'module_id = ? AND doctype_name = ?',
          whereArgs: [moduleId, definition.name],
        );
      }
      return;
    }

    await transaction.insert(localDocTypesTableName, {
      'module_id': moduleId,
      'doctype_name': definition.name,
      'schema_version': nextBase.schemaVersion,
      'metadata_json': canonicalJson(nextBaseJson),
      localCustomFieldsJsonColumn: _schema.encodeCustomFields(
        moduleId: moduleId,
        docTypeName: definition.name,
        fields: customFields,
      ),
    });
    if (knownRows.isNotEmpty) {
      final module = LocalExtension.fromRow(extensions.single);
      await transaction.update(
        localExtensionsTableName,
        {'version': _nextSchemaPatch(module.version), 'updated_at_utc': now},
        where: 'module_id = ?',
        whereArgs: [moduleId],
      );
    }
  }
}

String _nextSchemaPatch(String version) {
  final parts = semverParts(version);
  return '${parts[0]}.${parts[1]}.${parts[2] + 1}';
}
