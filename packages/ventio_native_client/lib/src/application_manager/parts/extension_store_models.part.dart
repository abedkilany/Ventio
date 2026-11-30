part of '../local_extension_store.dart';

enum ExtensionState {
  draft('DRAFT'),
  active('ACTIVE_LOCAL'),
  disabled('DISABLED_LOCAL');

  const ExtensionState(this.databaseValue);

  final String databaseValue;

  static ExtensionState fromDatabase(Object? value) =>
      ExtensionState.values.firstWhere(
        (state) => state.databaseValue == value,
        orElse: () => throw FormatException('Unknown extension state: $value'),
      );
}

class LocalExtension {
  const LocalExtension({
    required this.moduleId,
    required this.displayName,
    required this.description,
    required this.version,
    required this.dependencies,
    required this.reportDefinitions,
    required this.printFormatDefinitions,
    required this.state,
    required this.isInstalled,
    required this.updatedAtUtc,
  });

  final String moduleId;
  final String displayName;
  final String description;
  final String version;
  final Map<String, String> dependencies;
  final List<Map<String, dynamic>> reportDefinitions;
  final List<Map<String, dynamic>> printFormatDefinitions;
  final ExtensionState state;
  final bool isInstalled;
  final DateTime updatedAtUtc;

  /// Local metadata is never evidence of Host approval or shared installation.
  String get authorityState => 'LOCAL_ONLY';

  factory LocalExtension.fromRow(Map<String, Object?> row) {
    final rawDependencies = jsonDecode(row['dependencies_json']! as String);
    if (rawDependencies is! Map ||
        rawDependencies.keys.any((key) => key is! String) ||
        rawDependencies.values.any((value) => value is! String)) {
      throw const FormatException('Stored extension dependencies are invalid.');
    }
    final dependencies = <String, String>{};
    for (final entry in rawDependencies.entries) {
      final id = entry.key as String;
      final version = entry.value as String;
      if (!_moduleId.hasMatch(id) || isReservedModuleId(id)) {
        throw const FormatException(
          'Stored extension dependency ID is invalid.',
        );
      }
      semverParts(version);
      dependencies[id] = version;
    }
    final rawReports = jsonDecode(row['reports_json'] as String? ?? '[]');
    if (rawReports is! List || rawReports.any((report) => report is! Map)) {
      throw const FormatException('Stored extension reports are invalid.');
    }
    final rawPrintFormats = jsonDecode(
      row['print_formats_json'] as String? ?? '[]',
    );
    if (rawPrintFormats is! List ||
        rawPrintFormats.any((format) => format is! Map)) {
      throw const FormatException(
        'Stored extension print formats are invalid.',
      );
    }
    return LocalExtension(
      moduleId: row['module_id']! as String,
      displayName: row['display_name']! as String,
      description: row['description']! as String,
      version: row['version']! as String,
      dependencies: Map.unmodifiable(dependencies),
      reportDefinitions: List.unmodifiable(
        rawReports.map((report) => Map<String, dynamic>.from(report as Map)),
      ),
      printFormatDefinitions: List.unmodifiable(
        rawPrintFormats.map(
          (format) => Map<String, dynamic>.from(format as Map),
        ),
      ),
      state: ExtensionState.fromDatabase(row['state']),
      isInstalled: row['installation_state'] != 'UNINSTALLED',
      updatedAtUtc: DateTime.parse(row['updated_at_utc']! as String).toUtc(),
    );
  }
}

class LocalCustomizationEntry {
  const LocalCustomizationEntry({
    required this.moduleId,
    required this.customizationId,
    required this.package,
    required this.enabled,
    required this.createdAtUtc,
  });

  final String moduleId;
  final String customizationId;
  final LocalCustomizationPackage package;
  final bool enabled;
  final DateTime createdAtUtc;
}

class RecordScope {
  const RecordScope({
    required this.organizationId,
    required this.companyId,
    required this.branchId,
  });

  final String organizationId;
  final String companyId;
  final String branchId;

  void validate() {
    for (final value in [organizationId, companyId, branchId]) {
      if (value.trim().isEmpty || value.length > 128) {
        throw ArgumentError('Organization, company and branch are required.');
      }
    }
  }
}

/// A device-local routing choice. Host permissions remain authoritative and
/// are revalidated for every request; these identifiers are never trusted by
/// the Host without matching the credential's current exact-scope grants.
class HostConnectionProfile {
  const HostConnectionProfile({
    required this.endpoint,
    required this.tenantId,
    required this.companyId,
    required this.branchId,
    this.actorId,
    this.deviceId,
  });

  final String endpoint;
  final String tenantId;
  final String companyId;
  final String branchId;
  final String? actorId;
  final String? deviceId;

  factory HostConnectionProfile.fromRow(Map<String, Object?> row) =>
      HostConnectionProfile(
        endpoint: row['endpoint']! as String,
        tenantId: row['tenant_id']! as String,
        companyId: row['company_id']! as String,
        branchId: row['branch_id']! as String,
        actorId: row['actor_id'] as String?,
        deviceId: row['device_id'] as String?,
      );
}

class LocalExtensionRecord {
  LocalExtensionRecord({
    required this.recordId,
    required this.moduleId,
    required this.docTypeName,
    required this.scope,
    required this.schemaVersion,
    required this.revision,
    required this.values,
    required this.updatedAtUtc,
    this.hostRevision,
    this.pendingCommandId,
    this.authorityState = 'LOCAL_ONLY',
    this.documentStatus = 0,
    this.isDeleted = false,
    this.conflictRevision,
    this.conflictValues,
    Iterable<String>? readableFields,
    Iterable<String>? writableFields,
    Iterable<String>? creatableFields,
  }) : readableFields = readableFields == null
           ? null
           : Set.unmodifiable(readableFields),
       writableFields = writableFields == null
           ? null
           : Set.unmodifiable(writableFields),
       creatableFields = creatableFields == null
           ? null
           : Set.unmodifiable(creatableFields);

  final String recordId;
  final String moduleId;
  final String docTypeName;
  final RecordScope scope;
  final int schemaVersion;
  final int revision;
  final Map<String, dynamic> values;
  final DateTime updatedAtUtc;
  final int? hostRevision;
  final String? pendingCommandId;
  final String authorityState;
  final int documentStatus;
  final bool isDeleted;
  final int? conflictRevision;
  final Map<String, dynamic>? conflictValues;

  /// Last Host-authorized field masks for this exact local scope. Null means
  /// the record is local-only or has not yet received a Host policy snapshot.
  final Set<String>? readableFields;
  final Set<String>? writableFields;
  final Set<String>? creatableFields;

  String get syncState => authorityState;

  factory LocalExtensionRecord.fromRow(Map<String, Object?> row) {
    final decoded = jsonDecode(row['data_json']! as String);
    if (decoded is! Map) throw const FormatException('Record data is invalid.');
    final rawConflictValues = row['conflict_data_json'];
    Map<String, dynamic>? conflictValues;
    if (rawConflictValues != null) {
      final decodedConflict = jsonDecode(rawConflictValues as String);
      if (decodedConflict is! Map) {
        throw const FormatException('Conflict snapshot data is invalid.');
      }
      conflictValues = Map.unmodifiable(
        Map<String, dynamic>.from(decodedConflict),
      );
    }
    return LocalExtensionRecord(
      recordId: row['record_id']! as String,
      moduleId: row['module_id']! as String,
      docTypeName: row['doctype_name']! as String,
      scope: RecordScope(
        organizationId: row['organization_id']! as String,
        companyId: row['company_id']! as String,
        branchId: row['branch_id']! as String,
      ),
      schemaVersion: row['schema_version']! as int,
      revision: row['revision']! as int,
      values: Map<String, dynamic>.from(decoded),
      updatedAtUtc: DateTime.parse(row['updated_at_utc']! as String).toUtc(),
      hostRevision: row['host_revision'] as int?,
      pendingCommandId: row['pending_command_id'] as String?,
      authorityState: row['authority_state'] as String? ?? 'LOCAL_ONLY',
      documentStatus: row['document_status'] as int? ?? 0,
      isDeleted: (row['is_deleted'] as int? ?? 0) == 1,
      conflictRevision: row['conflict_revision'] as int?,
      conflictValues: conflictValues,
      readableFields: _decodeFieldSet(row['readable_fields_json']),
      writableFields: _decodeFieldSet(row['writable_fields_json']),
      creatableFields: _decodeFieldSet(row['creatable_fields_json']),
    );
  }
}

Set<String>? _decodeFieldSet(Object? encoded) {
  if (encoded == null) return null;
  final decoded = jsonDecode(encoded as String);
  if (decoded is! List ||
      decoded.any(
        (field) =>
            field is! String ||
            !RegExp(r'^[a-z][A-Za-z0-9_]*$').hasMatch(field),
      )) {
    throw const FormatException('Stored field permission mask is invalid.');
  }
  final fields = decoded.cast<String>().toSet();
  if (fields.length != decoded.length) {
    throw const FormatException('Stored field permission mask is invalid.');
  }
  return Set.unmodifiable(fields);
}

class ExtensionStoreException implements Exception {
  const ExtensionStoreException(this.code, this.message);

  final String code;
  final String message;

  @override
  String toString() => '$code: $message';
}

class LocalRecordFieldPermissions {
  LocalRecordFieldPermissions({
    required Iterable<String> readableFields,
    required Iterable<String> writableFields,
    required Iterable<String> creatableFields,
  }) : readableFields = Set.unmodifiable(readableFields),
       writableFields = Set.unmodifiable(writableFields),
       creatableFields = Set.unmodifiable(creatableFields);

  final Set<String> readableFields;
  final Set<String> writableFields;
  final Set<String> creatableFields;
}
