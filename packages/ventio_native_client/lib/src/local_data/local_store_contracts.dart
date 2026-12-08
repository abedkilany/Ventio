import 'package:sqflite_common/sqlite_api.dart';
import 'package:ventio_core/ventio_core.dart';

import '../records/local_record_condition.dart';
import '../records/local_business_rule_contracts.dart';
import '../records/local_condition_action_contracts.dart';
import '../records/local_condition_action_models.dart';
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

  /// Opens one consistent SQLite read snapshot. The callback cannot escape
  /// the executor and must not perform mutation writes.
  Future<T> runReadTransaction<T>(
    Future<T> Function(Transaction transaction) action,
  );

  Future<T> withWriteQueue<T>(String databaseKey, Future<T> Function() action);

  String get databasePath;
  String get writeQueueKey;
  Future<void> close();
}

/// Store-owned current identity used by the internal audit repository. Actor
/// identity is resolved from the verified live session, never supplied by a
/// mutation caller.
abstract interface class LocalAuditIdentityPort {
  String? get localAuditActorUserId;
  Future<void> requireLocalOwnerAuthority();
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

/// Re-resolves a target-owned shared operation against the current installed
/// package graph inside the caller's executor. This is internal local policy,
/// not a Host capability or a public operation registry.
abstract interface class LocalSharedOperationPolicyPort {
  Future<DocTypeDefinition> resolveQualifiedReferenceTarget({
    required DatabaseExecutor executor,
    required String sourceModuleId,
    required String sourceDocTypeName,
    required String targetModuleId,
    required String targetDocTypeName,
  });

  Future<DocTypeDefinition> requireSharedOperation({
    required DatabaseExecutor executor,
    required String sourceModuleId,
    required String sourceDocTypeName,
    required String targetModuleId,
    required String targetDocTypeName,
    required String operationId,
    required int operationVersion,
    required String operationKind,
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
abstract interface class LocalRecordOperationsPort
    implements
        LocalBusinessRuleExecutionPort,
        LocalConditionActionExecutionPort {
  /// Executes one workflow-pinned S072 action graph using the existing caller
  /// transaction. Implementations must not create or commit another transaction.
  Future<LocalConditionActionRunReport> executeWorkflowTransitionActionWithin(
    DatabaseExecutor transaction, {
    required WorkflowInstanceReference before,
    required WorkflowInstanceReference after,
    required WorkflowTransitionDefinition transition,
    required int expectedRecordRevision,
    required String eventId,
  });

  /// Validates the active pinned graph against the bounded condition-only
  /// profile inside the caller transaction. Generic S072 action graphs remain
  /// governed by their existing activation/run methods.
  Future<void> requireConditionOnlyGraphProfileWithin(
    DatabaseExecutor transaction, {
    required String graphId,
    required int graphVersion,
  });

  /// Evaluates the explicitly pinned, read-only condition profile in the
  /// caller transaction. Only the validated true terminal can return true.
  Future<bool> evaluateLocalWorkflowConditionGraphWithin(
    DatabaseExecutor transaction,
    WorkflowInstanceReference target,
    WorkflowTransitionDefinition transition,
  );

  Future<CsvImportApplyReport> applyLocalCsvImport({
    required CsvImportPreview preview,
    required RecordScope scope,
  });

  /// Applies one bounded, revision-checked update batch for one DocType.
  /// Implementations must authorize and validate every row in one write
  /// transaction and must never report partial success.
  Future<LocalBulkRecordUpdateReport> applyBulkRecordUpdate({
    required LocalBulkRecordUpdateRequest request,
    Iterable<String>? readableFields,
    Iterable<String>? writableFields,
    Iterable<String>? creatableFields,
  });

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

  Future<LocalExtensionRecord> transitionDocument({
    required String moduleId,
    required String docTypeName,
    required String recordId,
    required RecordScope scope,
    required String transitionId,
    required int expectedRevision,
  });

  Future<LocalSharedOperationResult> invokeSharedOperation({
    required String sourceModuleId,
    required String sourceDocTypeName,
    required String targetModuleId,
    required String targetDocTypeName,
    required String operationId,
    required int operationVersion,
    required String recordId,
    required RecordScope scope,
    int? expectedRevision,
    Map<String, dynamic> values = const {},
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
    LocalRecordCondition? condition,
  });

  Future<LocalRecordQueryResult> queryRecords({
    required String moduleId,
    required String docTypeName,
    required RecordScope scope,
    String search = '',
    String? filterField,
    String filterContains = '',
    List<LocalRecordSortTerm> sortTerms = const [],
    String? groupBy,
    int offset = 0,
    int limit = 200,
    Set<String>? readableFields,
    LocalRecordCondition? condition,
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
