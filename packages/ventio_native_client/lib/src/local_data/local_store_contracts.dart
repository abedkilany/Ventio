import 'package:sqflite_common/sqlite_api.dart';
import 'package:ventio_core/ventio_core.dart';

import '../records/local_record_models.dart';
import '../records/local_relationship_models.dart';

/// Internal transaction boundary shared by local persistence collaborators.
/// Executor and transaction values are valid only for the duration of the
/// callback; repositories must not retain them or open another connection.
abstract interface class LocalStoreTransactionBoundary {
  void ensureOpen();

  Future<T> withDatabaseExecutor<T>(
    Future<T> Function(DatabaseExecutor executor) action,
  );

  Future<T> runRetryingWrite<T>(
    Future<T> Function(Transaction transaction) action,
  );

  Future<T> withWriteQueue<T>(String databaseKey, Future<T> Function() action);

  String get databasePath;
  String get writeQueueKey;
  Future<void> close();
}

enum LocalAuditOutcome { success, denied }

/// Fixed, redacted view of one local S046 audit event.
class LocalAuditEvent {
  const LocalAuditEvent({
    required this.sequence,
    required this.eventId,
    required this.occurredAtUtc,
    required this.actorUserId,
    required this.action,
    required this.targetKind,
    required this.targetId,
    required this.outcome,
    required this.reasonCode,
    required this.correlationId,
  });

  final int sequence;
  final String eventId;
  final DateTime occurredAtUtc;
  final String? actorUserId;
  final String action;
  final String targetKind;
  final String? targetId;
  final LocalAuditOutcome outcome;
  final String? reasonCode;
  final String correlationId;
}

/// Internal append/read capability for the local audit table. Successful
/// appends receive the caller's existing transaction; denied events use a
/// separate transaction after the protected operation has been rejected.
abstract interface class LocalAuditEventPort {
  Future<void> appendSuccess(
    DatabaseExecutor transaction, {
    required String action,
    required String targetKind,
    String? targetId,
    required String correlationId,
  });

  Future<void> recordDenied({
    required String action,
    required String targetKind,
    String? targetId,
    required String reasonCode,
    required String correlationId,
  });

  Future<List<LocalAuditEvent>> readRecent({
    int limit = 100,
    int? beforeSequence,
  });
}

/// Store-owned current identity used by the internal audit repository. Actor
/// identity is resolved from the verified live session, never supplied by a
/// mutation caller.
abstract interface class LocalAuditIdentityPort {
  String? get localAuditActorUserId;
  Future<void> requireLocalOwnerAuthority();
}

String? localAuditDenialReason(Object failure) {
  if (failure is! ExtensionStoreException) return null;
  return switch (failure.code) {
    'LOCAL_AUTH_REQUIRED' => 'local_identity_required',
    'LOCAL_OWNER_REQUIRED' => 'local_owner_required',
    'LOCAL_PERMISSION_DENIED' => 'local_permission_denied',
    'LOCAL_RECORD_PERMISSION_DENIED' || 'LOCAL_FIELD_PERMISSION_DENIED' =>
      'local_policy_unavailable',
    _ => null,
  };
}

Future<void> recordLocalAuditDenialBestEffort(
  LocalAuditEventPort? auditEvents, {
  required String targetKind,
  String? targetId,
  required String reasonCode,
  required String correlationId,
}) async {
  if (auditEvents == null) return;
  try {
    await auditEvents.recordDenied(
      action: 'authorization.denied',
      targetKind: targetKind,
      targetId: targetId,
      reasonCode: reasonCode,
      correlationId: correlationId,
    );
  } on Object {
    // Persistence failures must never replace the original denial.
  }
}

/// Resolves the effective active DocType metadata using the caller's executor.
/// Implementations must not retain the executor or open another transaction.
abstract interface class LocalSchemaReadPort {
  Future<Map<String, dynamic>> loadActiveDocType(
    DatabaseExecutor executor,
    String moduleId,
    String docTypeName,
  );

  void requireOperation(DocTypeDefinition definition, String operation);

  void validatePayload(
    DocTypeDefinition definition,
    Map<String, dynamic> values, {
    bool partial = false,
  });

  List<DocTypeMigration> migrationPath(
    DocTypeDefinition definition, {
    required int fromVersion,
    required int toVersion,
  });
}

abstract interface class LocalSchemaOperationsPort {
  Future<void> saveDocType(Map<String, dynamic> metadata);
}

/// Executor-scoped raw and typed record-data operations used by lifecycle
/// transactions. No method opens, commits or retains a transaction.
abstract interface class LocalRecordDataPort {
  Future<LocalExtensionRecord?> getRecord({
    required String moduleId,
    required String docTypeName,
    required String recordId,
    required RecordScope scope,
  });

  Future<bool> hasActiveLocalRecordForAttachments({
    required String moduleId,
    required String docTypeName,
    required String recordId,
  });

  Future<List<LocalExtensionRecord>> listUnqueuedRecords({
    required RecordScope scope,
    int limit = 1000,
  });

  Future<void> validateExistingUniqueConstraints(
    Transaction transaction,
    DocTypeDefinition definition,
  );

  Future<void> validateReferences(
    DatabaseExecutor executor,
    DocTypeDefinition definition,
    Map<String, dynamic> values,
    RecordScope scope,
  );

  Future<void> validateStoredHierarchyGraph(
    DatabaseExecutor executor,
    DocTypeDefinition definition,
  );

  Future<int> countRecords(String moduleId);

  LocalExtensionRecord decodeRecordRow(Map<String, Object?> row);

  Map<String, dynamic> assignChildRowIdentities(
    DocTypeDefinition definition,
    Map<String, dynamic> values, {
    Map<String, dynamic>? existingValues,
  });

  Future<Map<int, int>> migrateLocalRecords(
    DatabaseExecutor executor, {
    required DocTypeDefinition previousDefinition,
    required DocTypeDefinition nextDefinition,
    required String now,
  });
}

/// Public record use cases with their original authorization and transaction
/// semantics. Low-level executor-scoped data remains on LocalRecordDataPort.
abstract interface class LocalRecordOperationsPort {
  Future<LocalExtensionRecord> createRecord({
    required String moduleId,
    required String docTypeName,
    required RecordScope scope,
    required Map<String, dynamic> values,
    required String recordId,
    Iterable<String>? readableFields,
    Iterable<String>? writableFields,
    Iterable<String>? creatableFields,
  });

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
  });

  Future<List<LocalExtensionRecord>> getHierarchyDescendants({
    required String moduleId,
    required String docTypeName,
    required String recordId,
    required RecordScope scope,
    Set<String>? readableFields,
  });

  Future<List<LocalExtensionRecord>> listHierarchyParentCandidates({
    required String moduleId,
    required String docTypeName,
    required RecordScope scope,
    String? currentRecordId,
  });

  Future<List<LocalExtensionRecord>> listRecords({
    required String moduleId,
    required String docTypeName,
    required RecordScope scope,
    String search = '',
    String? filterField,
    String filterContains = '',
    String? sortField,
    bool ascending = true,
    int offset = 0,
    int limit = 200,
    Set<String>? readableFields,
  });
}

/// Numbering operations that may run either inside a caller-owned transaction
/// or, for preview, through the existing direct-read executor.
abstract interface class LocalNumberingPort {
  Future<void> validateNumberingHistory(
    DatabaseExecutor executor, {
    required DocumentNamingSeries series,
    required String moduleId,
    required String docTypeName,
  });

  Future<void> validateExistingNumberingRecords(
    DatabaseExecutor executor,
    DocTypeDefinition definition,
  );

  Future<void> reclaimLatestDeletedNumber(
    Transaction transaction, {
    required DocumentNamingSeries series,
    required String moduleId,
    required String docTypeName,
    required RecordScope scope,
    required Map<String, Object?> deletedRow,
    required String recordId,
  });

  Future<void> resetDocumentNumberSequence({
    required String moduleId,
    required String docTypeName,
  });

  Future<String> allocateNumber(
    Transaction transaction, {
    required DocumentNamingSeries series,
    required String moduleId,
    required String docTypeName,
    required RecordScope scope,
    required DateTime at,
  });

  Future<String?> previewDocumentNumber({
    required String moduleId,
    required String docTypeName,
    required RecordScope scope,
    DateTime? at,
  });
}

abstract interface class LocalRelationshipPort {
  Future<void> validateRelationshipChanges(
    DatabaseExecutor executor, {
    required String moduleId,
    required String sourceDocType,
    required Map<String, dynamic> previousMetadata,
    required Map<String, dynamic> nextMetadata,
  });

  void validateRelationshipDeclarations(
    Map<String, dynamic> metadata,
    Set<String> knownDocTypes,
  );

  List<LocalRelationshipDefinition> relationshipsFromMetadata(
    Map<String, dynamic> metadata,
  );

  Future<List<LocalRelationshipDefinition>> listLocalRelationships({
    required String moduleId,
    required String sourceDocType,
  });

  Future<void> addRelationshipLink({
    required String moduleId,
    required String sourceDocType,
    required String relationshipId,
    required String sourceRecordId,
    required String targetRecordId,
    required RecordScope scope,
  });

  Future<List<LocalExtensionRecord>> getRelationshipTargets({
    required String moduleId,
    required String sourceDocType,
    required String relationshipId,
    required String sourceRecordId,
    required RecordScope scope,
  });

  Future<void> removeRelationshipLink({
    required String moduleId,
    required String sourceDocType,
    required String relationshipId,
    required String sourceRecordId,
    required String targetRecordId,
    required RecordScope scope,
  });

  Future<void> applyRelationshipDeletePolicies(
    Transaction transaction, {
    required String moduleId,
    required String docTypeName,
    required String recordId,
    required RecordScope scope,
  });
}

class ExtensionStoreException implements Exception {
  const ExtensionStoreException(this.code, this.message);

  final String code;
  final String message;

  @override
  String toString() => '$code: $message';
}
