import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:sqflite_common/sqlite_api.dart';
import 'package:ventio_core/ventio_core.dart';

import '../application_manager/local_customization_package.dart';
import '../applications/local_extension.dart';
import '../local_data/local_store_contracts.dart';
import '../identity/local_identity_repository.dart';
import '../records/local_record_models.dart';
import 'schema_models.dart';

/// Owns effective schema reads, declarative schema policy and migration history.
/// Schema use-case transactions are composed by LocalSchemaOperationsRepository.
class LocalSchemaRepository implements LocalSchemaReadPort {
  const LocalSchemaRepository({
    required this._transactions,
    required this._identity,
  });

  final LocalStoreTransactionBoundary _transactions;
  final LocalIdentityStorePort _identity;

  @override
  Future<Map<String, dynamic>> loadActiveDocType(
    DatabaseExecutor transaction,
    String moduleId,
    String docTypeName,
  ) async {
    final modules = await transaction.query(
      localExtensionsTableName,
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
      localDocTypesTableName,
      columns: const ['metadata_json', localCustomFieldsJsonColumn],
      where: 'module_id = ? AND doctype_name = ?',
      whereArgs: [moduleId, docTypeName],
      limit: 1,
    );
    if (rows.isEmpty) throw StateError('Unknown DocType: $docTypeName');
    final customFields = customFieldsFromStorage(
      rows.single[localCustomFieldsJsonColumn],
      moduleId: moduleId,
      docTypeName: docTypeName,
    );
    final customizationRows = await transaction.query(
      localCustomizationsTableName,
      where: 'module_id = ?',
      whereArgs: [moduleId],
      orderBy: 'customization_id ASC',
    );
    final activeCustomizations = customizationRows.any(
      (row) => row['enabled'] == 1,
    );
    final overlaidMetadata = activeCustomizations
        ? (await composeCustomizationRows(
                await storedBaseBundle(transaction, moduleId),
                customizationRows,
              )).docTypeJson
              .where((item) => item['name'] == docTypeName)
              .firstOrNull
        : null;
    return effectiveDocTypeMetadata(
      overlaidMetadata ?? decodeStoredMap(rows.single['metadata_json']),
      customFields,
    );
  }

  List<Map<String, dynamic>> customFieldsFromStorage(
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

  String encodeCustomFields({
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

  Map<String, dynamic> effectiveDocTypeMetadata(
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

  Future<ExtensionBundle> storedBaseBundle(
    DatabaseExecutor executor,
    String moduleId,
  ) async {
    final rows = await executor.query(
      localExtensionsTableName,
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
      decodeStoredMap(rows.single['installed_bundle_json']),
      allowSensitiveDocTypes: true,
    );
  }

  Future<ExtensionBundle> composeCustomizationRows(
    ExtensionBundle base,
    List<Map<String, Object?>> rows,
  ) async {
    final digest = sha256
        .convert(utf8.encode(canonicalJson(base.toJson())))
        .toString();
    var effective = base;
    for (final row in rows.where((row) => row['enabled'] == 1)) {
      final package = LocalCustomizationPackage.fromJson(
        decodeStoredMap(row['package_json']),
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
        effective = package.overlay.merge(
          effective,
          allowSensitiveDocTypes: true,
        );
      } on ContractError catch (error) {
        throw ExtensionStoreException(
          'CUSTOMIZATION_CONFLICT',
          'Customization ${row['customization_id']} conflicts: ${error.details}',
        );
      }
    }
    return effective;
  }

  Future<List<LocalSchemaMigrationHistoryEntry>> listSchemaMigrationHistory(
    String moduleId,
    String docTypeName,
  ) async {
    _transactions.ensureOpen();
    await _identity.requireLocalPermission('platform.extensions.read');
    final rows = await _transactions.withDatabaseExecutor(
      (database) => database.query(
        localSchemaMigrationHistoryTableName,
        where: 'module_id = ? AND doctype_name = ?',
        whereArgs: [moduleId, docTypeName],
        orderBy: 'from_version ASC',
      ),
    );
    return List.unmodifiable(
      rows.map(LocalSchemaMigrationHistoryEntry.fromRow),
    );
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

  @override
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

  @override
  void requireOperation(DocTypeDefinition definition, String operation) {
    if (!definition.operations.contains(operation)) {
      throw ExtensionStoreException(
        'OPERATION_NOT_DECLARED',
        'The ${definition.name} DocType does not declare the $operation operation.',
      );
    }
  }

  void validateNonDestructiveUpgrade(
    DocTypeDefinition previous,
    DocTypeDefinition next,
  ) {
    try {
      validateDocTypeUpgrade(
        previous,
        next,
        recomputeNewDerivedFields: true,
      );
    } on ContractError catch (error) {
      throw ExtensionStoreException(error.code, error.details);
    }
  }

  @override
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

  void validateRemoveCustomFieldsFromLayout(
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
    final rawSections = ui['formSections'];
    if (rawSections is List) {
      final sections = rawSections
          .whereType<Map>()
          .map((raw) {
            final section = Map<String, dynamic>.from(raw);
            final fields = (section['fields'] as List? ?? const [])
                .whereType<String>()
                .where((name) => !customNames.contains(name))
                .toList(growable: false);
            section['fields'] = fields;
            return section;
          })
          .where((section) => (section['fields'] as List).isNotEmpty)
          .toList();
      if (sections.isEmpty) {
        ui.remove('formSections');
      } else {
        ui['formSections'] = sections;
        ui['formFields'] = sections
            .expand((section) => (section['fields'] as List).cast<String>())
            .toList(growable: false);
      }
    }
    metadata['ui'] = ui;
  }

  bool validateSameBaseExceptGeneratedVersion(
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
      // Section IDs, labels, membership and form field order are presentation
      // only. Their flattened sequence is persisted separately without a
      // schema migration or record rewrite.
      ui.remove('formFields');
      ui.remove('formSections');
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

  void validateCustomFieldOverlay(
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
    final namespace = '${localPermissionPrefix(base.moduleId)}.custom.';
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

  Future<void> validateCustomFieldTransition(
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
      localRecordsTableName,
      columns: const ['data_json', 'conflict_data_json'],
      where: 'module_id = ? AND doctype_name = ?',
      whereArgs: [moduleId, docTypeName],
    );
    for (final row in records) {
      final values = decodeStoredMap(row['data_json']);
      final conflictJson = row['conflict_data_json'];
      final conflictValues = conflictJson is String
          ? decodeStoredMap(conflictJson)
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
}
