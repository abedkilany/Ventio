import 'dart:convert';

const localRecordsTableName = 'local_extension_records';

/// One row in an atomic, revision-checked bulk update request.
class LocalBulkRecordUpdate {
  const LocalBulkRecordUpdate({
    required this.recordId,
    required this.expectedRevision,
  });

  final String recordId;
  final int expectedRevision;
}

class LocalBulkRecordUpdateRequest {
  LocalBulkRecordUpdateRequest({
    required this.moduleId,
    required this.docTypeName,
    required this.scope,
    required Iterable<LocalBulkRecordUpdate> records,
    required Map<String, dynamic> values,
  }) : records = List.unmodifiable(records),
       values = Map.unmodifiable(values);

  final String moduleId;
  final String docTypeName;
  final RecordScope scope;
  final List<LocalBulkRecordUpdate> records;
  final Map<String, dynamic> values;
}

class LocalBulkRecordUpdateResult {
  const LocalBulkRecordUpdateResult({
    required this.recordId,
    required this.status,
    this.errorCode,
    this.revision,
  });

  final String recordId;
  final String status;
  final String? errorCode;
  final int? revision;
}

/// Explicit all-or-nothing outcome. A failed apply never reports a partial
/// commit; earlier tentative writes are marked ROLLED_BACK.
class LocalBulkRecordUpdateReport {
  const LocalBulkRecordUpdateReport({
    required this.attempted,
    required this.succeeded,
    required this.failed,
    required this.committed,
    required this.rows,
  });

  final int attempted;
  final int succeeded;
  final int failed;
  final bool committed;
  final List<LocalBulkRecordUpdateResult> rows;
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
    this.localFormPermissions,
    this.localFormPermissionSession,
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

  /// Transient UI rights from a trusted direct local record read. Never
  /// persisted or used as write authority; Host masks remain independent.
  final LocalRecordFieldPermissions? localFormPermissions;
  final Object? localFormPermissionSession;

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

/// One requested sort key for the internal standalone local record query.
class LocalRecordSortTerm {
  const LocalRecordSortTerm({required this.fieldName, this.ascending = true});

  final String fieldName;
  final bool ascending;
}

/// Count for one typed key in an internal grouped local query result.
class LocalRecordGroupCount {
  const LocalRecordGroupCount({required this.value, required this.count});

  final Object? value;
  final int count;
}

/// The selected page and full-result group counts from a local record query.
class LocalRecordQueryResult {
  LocalRecordQueryResult({
    required Iterable<LocalExtensionRecord> records,
    required Iterable<LocalRecordGroupCount> groupCounts,
  }) : records = List<LocalExtensionRecord>.unmodifiable(records),
       groupCounts = List<LocalRecordGroupCount>.unmodifiable(groupCounts);

  final List<LocalExtensionRecord> records;
  final List<LocalRecordGroupCount> groupCounts;
}

/// Bounded result from a locally declared cross-package operation. Lookup
/// results contain only the target record's current S043 projection; writes
/// return only the target revision and never an unfiltered row.
class LocalSharedOperationResult {
  const LocalSharedOperationResult({
    required this.recordId,
    required this.revision,
    this.values = const {},
  });

  final String recordId;
  final int revision;
  final Map<String, dynamic> values;
}
