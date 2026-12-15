import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'package:sqflite_common/sqlite_api.dart';
import 'package:ventio_core/ventio_core.dart';

import '../audit/local_audit_event_repository.dart';
import '../events/local_lifecycle_automation_binding_repository.dart';
import '../events/local_lifecycle_action_executor.dart';
import '../events/local_lifecycle_before_commit_handler.dart';
import '../events/local_lifecycle_event_dispatcher.dart';
import '../events/local_lifecycle_event_outbox_repository.dart';
import '../identity/local_identity_repository.dart';
import '../applications/local_extension.dart';
import '../local_data/local_store_contracts.dart';
import 'local_form_child_identity.dart';
import 'local_business_rule_models.dart';
import 'local_business_rule_interpreter.dart';
import 'local_condition_action_models.dart';
import 'local_condition_action_repository.dart';
import 'local_record_condition.dart';
import 'local_record_field_permissions_repository.dart';
import 'local_record_models.dart';
import 'local_record_permissions_repository.dart';
import 'stage098_local_record_sharing.dart';
import 'local_record_revision_history_repository.dart';
import 'local_data_mapping_executor.dart';
import 'local_data_mapping_live_source_refresh.dart';
import '../schema/schema_models.dart';

import '../platform/localization/native_english_messages.dart';

const _recordsTable = localRecordsTableName;
const _maxHierarchyNodes = 10000;

bool _sameRecordScope(RecordScope left, RecordScope right) =>
    left.organizationId == right.organizationId &&
    left.companyId == right.companyId &&
    left.branchId == right.branchId;

bool _recordScopeMatchesTarget(
  RecordScope scope,
  LocalLifecycleEventTarget target,
) =>
    scope.organizationId == target.organizationId &&
    scope.companyId == target.companyId &&
    scope.branchId == target.branchId;

bool _sameNullableStringSet(Set<String>? left, Set<String>? right) {
  if (left == null || right == null) return left == right;
  return left.length == right.length && left.containsAll(right);
}

class _LocalCsvImportAbort implements Exception {
  const _LocalCsvImportAbort(this.report);
  final CsvImportApplyReport report;
}

class _LocalBulkRecordUpdateAbort implements Exception {
  const _LocalBulkRecordUpdateAbort(this.report);
  final LocalBulkRecordUpdateReport report;
}

class _LocalBusinessRuleBatchAbort implements Exception {
  const _LocalBusinessRuleBatchAbort(this.report);
  final LocalBusinessRuleBatchReport report;
}

/// Trusted ancestry context for a mutation performed by a Native S073
/// after-commit executor. Ordinary user operations leave this absent and
/// therefore begin a new, empty trigger chain.
class LocalLifecycleMutationContext {
  factory LocalLifecycleMutationContext.fromDelivery(
    LocalLifecycleOutboxDelivery delivery,
  ) {
    final chain = LocalLifecycleEventChain(delivery.chain.triggerIds);
    if (chain.depth == 0 || chain.triggerIds.last != delivery.key.triggerId) {
      throw const ContractError(
        'INVALID_LOCAL_LIFECYCLE_EVENT_CHAIN',
        'The lifecycle delivery ancestry does not include its current trigger.',
      );
    }
    return LocalLifecycleMutationContext._(chain.triggerIds);
  }

  factory LocalLifecycleMutationContext.fromAncestry(
    Iterable<String> ancestry, {
    required String triggerId,
  }) {
    final chain = LocalLifecycleEventChain(ancestry);
    if (chain.depth == 0 || chain.triggerIds.last != triggerId) {
      throw const ContractError(
        'INVALID_LOCAL_LIFECYCLE_EVENT_CHAIN',
        'The lifecycle mutation ancestry does not include its current trigger.',
      );
    }
    return LocalLifecycleMutationContext._(chain.triggerIds);
  }

  const LocalLifecycleMutationContext._(this.ancestry);

  final List<String> ancestry;
}

class _BusinessRuleResourceIdentity {
  const _BusinessRuleResourceIdentity(this.moduleId, this.docTypeName);

  final String moduleId;
  final String docTypeName;
}

class _LocalAuditDenial {
  const _LocalAuditDenial({
    required this.action,
    required this.targetKind,
    required this.targetId,
    required this.reasonCode,
    required this.correlationId,
  });

  final String action;
  final String targetKind;
  final String? targetId;
  final String reasonCode;
  final String correlationId;
}

/// Keeps successful audit appends in their write transaction and defers
/// denial events until that transaction has rolled back.
class _LocalTransactionAuditView implements LocalAuditEventPort {
  const _LocalTransactionAuditView(
    this._parent,
    this._denials, {
    this.redactDeniedTarget = false,
  });

  final LocalAuditEventPort _parent;
  final List<_LocalAuditDenial> _denials;
  final bool redactDeniedTarget;

  @override
  Future<void> appendSuccess(
    DatabaseExecutor transaction, {
    required String action,
    required String targetKind,
    String? targetId,
    required String correlationId,
  }) => _parent.appendSuccess(
    transaction,
    action: action,
    targetKind: targetKind,
    targetId: targetId,
    correlationId: correlationId,
  );

  @override
  Future<void> recordDenied({
    required String action,
    required String targetKind,
    String? targetId,
    required String reasonCode,
    required String correlationId,
  }) async {
    _denials.add(
      _LocalAuditDenial(
        action: redactDeniedTarget ? 'authorization.denied' : action,
        targetKind: redactDeniedTarget ? 'record' : targetKind,
        targetId: redactDeniedTarget ? null : targetId,
        reasonCode: reasonCode,
        correlationId: correlationId,
      ),
    );
  }

  @override
  Future<List<LocalAuditEvent>> readRecent({
    int limit = 100,
    int? beforeSequence,
  }) => _parent.readRecent(limit: limit, beforeSequence: beforeSequence);
}

/// Binds successful audit appends to a workflow caller's open transaction.
/// Denials are left for the workflow boundary to report after that transaction
/// rolls back; this view never opens a second transaction.
class _LocalWorkflowTransactionAuditView implements LocalAuditEventPort {
  const _LocalWorkflowTransactionAuditView(this._parent, this._transaction);

  final LocalAuditEventPort _parent;
  final DatabaseExecutor _transaction;

  @override
  Future<void> appendSuccess(
    DatabaseExecutor transaction, {
    required String action,
    required String targetKind,
    String? targetId,
    required String correlationId,
  }) => _parent.appendSuccess(
    _transaction,
    action: action,
    targetKind: targetKind,
    targetId: targetId,
    correlationId: correlationId,
  );

  @override
  Future<void> recordDenied({
    required String action,
    required String targetKind,
    String? targetId,
    required String reasonCode,
    required String correlationId,
  }) async {}

  @override
  Future<List<LocalAuditEvent>> readRecent({
    int limit = 100,
    int? beforeSequence,
  }) => _parent.readRecent(limit: limit, beforeSequence: beforeSequence);
}

String _workflowConditionActionExecutionId({
  required String eventId,
  required WorkflowInstanceReference before,
  required WorkflowInstanceReference after,
  required WorkflowTransitionDefinition transition,
}) {
  final key = _sha256Canonical({
    'eventId': eventId,
    'before': before.toJson(),
    'after': after.toJson(),
    'transition': transition.toJson(),
  });
  return 'wf_${key.substring(0, 60)}';
}

Future<void> _persistDeferredAuditDenials(
  LocalAuditEventPort? auditEvents,
  Iterable<_LocalAuditDenial> denials,
) async {
  if (auditEvents == null) return;
  for (final denial in denials) {
    try {
      await auditEvents.recordDenied(
        action: denial.action,
        targetKind: denial.targetKind,
        targetId: denial.targetId,
        reasonCode: denial.reasonCode,
        correlationId: denial.correlationId,
      );
    } on Object {
      // Denial events remain best effort after the import transaction rolls back.
    }
  }
}

/// A repository view which binds its nested create/update use cases to the
/// import's already-open transaction. It never opens or closes a connection.
class _LocalTransactionView implements LocalStoreTransactionBoundary {
  const _LocalTransactionView(this._parent, this._transaction);

  final LocalStoreTransactionBoundary _parent;
  final Transaction _transaction;

  @override
  String get databasePath => _parent.databasePath;
  @override
  String get writeQueueKey => _parent.writeQueueKey;
  @override
  void ensureOpen() => _parent.ensureOpen();
  @override
  Future<T> withDatabaseExecutor<T>(
    Future<T> Function(DatabaseExecutor executor) action,
  ) => action(_transaction);
  @override
  Future<T> runRetryingWrite<T>(
    Future<T> Function(Transaction transaction) action,
  ) => action(_transaction);
  @override
  Future<T> runReadTransaction<T>(
    Future<T> Function(Transaction transaction) action,
  ) => action(_transaction);
  @override
  Future<T> withWriteQueue<T>(
    String databaseKey,
    Future<T> Function() action,
  ) => action();
  @override
  Future<void> close() async {}
}

/// A read snapshot never opens a second transaction or exposes a write path.
class _LocalReadSnapshotView implements LocalStoreTransactionBoundary {
  const _LocalReadSnapshotView(this._parent, this._transaction);

  final LocalStoreTransactionBoundary _parent;
  final Transaction _transaction;

  @override
  String get databasePath => _parent.databasePath;
  @override
  String get writeQueueKey => _parent.writeQueueKey;
  @override
  void ensureOpen() => _parent.ensureOpen();
  @override
  Future<T> withDatabaseExecutor<T>(
    Future<T> Function(DatabaseExecutor executor) action,
  ) => action(_transaction);
  @override
  Future<T> runReadTransaction<T>(
    Future<T> Function(Transaction transaction) action,
  ) => action(_transaction);
  @override
  Future<T> runRetryingWrite<T>(
    Future<T> Function(Transaction transaction) action,
  ) => Future<T>.error(StateError('Read snapshot cannot write.'));
  @override
  Future<T> withWriteQueue<T>(
    String databaseKey,
    Future<T> Function() action,
  ) => Future<T>.error(StateError('Read snapshot cannot reserve a writer.'));
  @override
  Future<void> close() async {
    throw StateError('Read snapshot cannot close its parent.');
  }
}

/// Re-resolves permission checks against the active import transaction.
/// Record mutation use cases call the non-executor authorization method first;
/// routing it to the transaction avoids querying the same SQLite handle from
/// outside its open transaction.
class _LocalTransactionAuthorizationView
    implements LocalOperationAuthorizationPort {
  const _LocalTransactionAuthorizationView(this._parent, this._transaction);

  final LocalOperationAuthorizationPort _parent;
  final Transaction _transaction;

  @override
  LocalWorkspaceSession? get authenticatedLocalSession =>
      _parent.authenticatedLocalSession;

  @override
  Future<void> requireLocalPermission(String permission) =>
      _parent.requireLocalPermissionWithin(_transaction, permission);

  @override
  Future<void> requireLocalPermissionWithin(
    DatabaseExecutor executor,
    String permission,
  ) => _parent.requireLocalPermissionWithin(executor, permission);

  Future<void> requireDeclaredExtensionPermission({
    required DatabaseExecutor executor,
    required String moduleId,
    required String docTypeName,
    required String operation,
    required String permission,
  }) async {
    final parent = _parent;
    if (!identical(executor, _transaction)) {
      throw const ExtensionStoreException(
        'LOCAL_PERMISSION_DENIED',
        'The local extension authorization transaction changed.',
      );
    }
    if (parent is LocalIdentityRepository) {
      await parent.requireLocalDeclaredExtensionPermission(
        moduleId: moduleId,
        docTypeName: docTypeName,
        operation: operation,
        permission: permission,
        executor: _transaction,
      );
    } else if (parent is _LocalTransactionAuthorizationView) {
      await parent.requireDeclaredExtensionPermission(
        executor: _transaction,
        moduleId: moduleId,
        docTypeName: docTypeName,
        operation: operation,
        permission: permission,
      );
    } else {
      throw const ExtensionStoreException(
        'LOCAL_PERMISSION_DENIED',
        'The local extension authorization provider is unavailable.',
      );
    }
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

String _csvImportErrorCode(Object error) => switch (error) {
  ExtensionStoreException(:final code) => code,
  ContractError(:final code) => code,
  FormatException() => 'INVALID_CSV',
  _ => 'IMPORT_FAILED',
};

String _bulkUpdateErrorCode(Object error) => switch (error) {
  ExtensionStoreException(:final code) => code,
  ContractError(:final code) => code,
  FormatException() => 'INVALID_BULK_UPDATE',
  ArgumentError() => 'INVALID_BULK_UPDATE',
  _ => 'BULK_UPDATE_FAILED',
};

String _businessRuleErrorCode(Object error) => switch (error) {
  LocalBusinessRuleEvaluationException(:final code) => code,
  ExtensionStoreException(:final code) => code,
  ContractError(:final code) => code,
  FormatException() || ArgumentError() => 'INVALID_BUSINESS_RULE_BATCH',
  _ => 'BUSINESS_RULE_EXECUTION_FAILED',
};

String _conditionActionErrorCode(Object error) => switch (error) {
  ExtensionStoreException(:final code) => code,
  ContractError(:final code) => code,
  LocalBusinessRuleEvaluationException(:final code) => code,
  FormatException() || ArgumentError() => 'INVALID_CONDITION_ACTION_REQUEST',
  _ => 'CONDITION_ACTION_EXECUTION_FAILED',
};

LocalConditionActionRunReport _conditionActionFailureReport(
  int attempted,
  int failedIndex,
  String errorCode,
) {
  final rowCount = attempted.clamp(0, 100);
  final safeFailedIndex = rowCount == 0
      ? -1
      : failedIndex.clamp(0, rowCount - 1);
  final rows = <LocalConditionActionInvocationResult>[];
  for (var index = 0; index < rowCount; index++) {
    rows.add(
      LocalConditionActionInvocationResult(
        index: index,
        status: index == safeFailedIndex
            ? 'FAILED'
            : index < safeFailedIndex
            ? 'ROLLED_BACK'
            : 'NOT_RUN',
        errorCode: index == safeFailedIndex ? errorCode : null,
        changedRecords: 0,
        effects: const [],
      ),
    );
  }
  return LocalConditionActionRunReport(
    receiptId: '',
    attempted: attempted,
    succeeded: 0,
    skipped: 0,
    failed: attempted == 0 ? 0 : 1,
    committed: false,
    replayed: false,
    rows: rows,
  );
}

class _InstalledConditionActionBundle {
  const _InstalledConditionActionBundle(this.bundle);
  final ExtensionBundle bundle;
}

class _WorkflowConditionGraphProfile {
  const _WorkflowConditionGraphProfile({
    required this.session,
    required this.validatedGraph,
    required this.targetAlias,
    required this.definition,
    required this.resources,
    required this.branchReadFields,
  });

  final LocalWorkspaceSession session;
  final ValidatedConditionActionGraph validatedGraph;
  final String targetAlias;
  final DocTypeDefinition definition;
  final List<BusinessRuleResourceDefinition> resources;
  final Set<String> branchReadFields;
}

Future<_InstalledConditionActionBundle> _requireInstalledConditionActionBundle(
  DatabaseExecutor executor,
  String moduleId,
) async {
  final rows = await executor.query(
    localExtensionsTableName,
    where: 'module_id = ?',
    whereArgs: [moduleId],
    limit: 1,
  );
  if (rows.isEmpty) {
    throw const ExtensionStoreException(
      'CONDITION_ACTION_PACKAGE_UNAVAILABLE',
      'The referenced local package is not installed.',
    );
  }
  final row = rows.single;
  final extension = LocalExtension.fromRow(row);
  final raw = row['installed_bundle_json'];
  if (extension.state != ExtensionState.active ||
      !extension.isInstalled ||
      raw is! String ||
      raw.isEmpty) {
    throw const ExtensionStoreException(
      'CONDITION_ACTION_PACKAGE_UNAVAILABLE',
      'The referenced local package has no active installed snapshot.',
    );
  }
  final decoded = jsonDecode(raw);
  if (decoded is! Map || decoded.keys.any((key) => key is! String)) {
    throw const ExtensionStoreException(
      'INVALID_INSTALLED_CONDITION_ACTION_PACKAGE',
      'The installed package snapshot is malformed.',
    );
  }
  final bundle = ExtensionBundle.fromJson(
    Map<String, dynamic>.from(decoded),
    allowSensitiveDocTypes: true,
  );
  final storedDocTypes = await executor.query(
    localDocTypesTableName,
    where: 'module_id = ?',
    whereArgs: [moduleId],
  );
  final expectedDocTypes = {
    for (final type in bundle.docTypeJson) type['name']: type,
  };
  final docTypesMatch =
      storedDocTypes.length == expectedDocTypes.length &&
      storedDocTypes.every((row) {
        final expected = expectedDocTypes[row['doctype_name']];
        final rawMetadata = row['metadata_json'];
        if (expected == null || rawMetadata is! String) return false;
        final storedMetadata = jsonDecode(rawMetadata);
        return row['schema_version'] == expected['schemaVersion'] &&
            storedMetadata is Map &&
            storedMetadata.keys.every((key) => key is String) &&
            canonicalJson(storedMetadata) == canonicalJson(expected);
      });
  if (bundle.moduleId != moduleId ||
      bundle.moduleId != extension.moduleId ||
      bundle.version != extension.version ||
      bundle.manifest.displayName != extension.displayName ||
      bundle.manifest.description != extension.description ||
      canonicalJson(bundle.dependencyVersions) !=
          canonicalJson(extension.dependencies) ||
      canonicalJson(bundle.reportJson) !=
          canonicalJson(extension.reportDefinitions) ||
      canonicalJson(bundle.printFormatJson) !=
          canonicalJson(extension.printFormatDefinitions) ||
      !docTypesMatch) {
    throw const ExtensionStoreException(
      'INVALID_INSTALLED_CONDITION_ACTION_PACKAGE',
      'The stored package does not match its active installation metadata.',
    );
  }
  return _InstalledConditionActionBundle(bundle);
}

Map<String, _BusinessRuleResourceIdentity> _conditionActionResourceCatalog(
  ConditionActionGraph graph,
) {
  final resources = <String, _BusinessRuleResourceIdentity>{};
  void add(String alias, String moduleId, String docTypeName) {
    final identity = _BusinessRuleResourceIdentity(moduleId, docTypeName);
    final prior = resources[alias];
    if (prior != null &&
        (prior.moduleId != moduleId || prior.docTypeName != docTypeName)) {
      throw const ContractError(
        'INVALID_CONDITION_ACTION_RESOURCE',
        'A graph alias resolves to conflicting resource identities.',
      );
    }
    resources[alias] = identity;
  }

  void expression(BusinessRuleExpression value) {
    switch (value) {
      case BusinessRuleFieldExpression(:final reference):
        add(reference.recordAlias, reference.moduleId, reference.docTypeName);
        break;
      case BusinessRuleCallExpression(:final arguments):
        for (final child in arguments) {
          expression(child);
        }
        break;
      case BusinessRuleLiteralExpression():
        break;
    }
  }

  for (final node in graph.nodes) {
    switch (node) {
      case ConditionActionBranchNode(:final condition):
        expression(condition);
        break;
      case ConditionActionPerformNode(:final action):
        switch (action) {
          case ConditionActionSetField(:final target, :final value):
            add(target.recordAlias, target.moduleId, target.docTypeName);
            expression(value);
            break;
          case ConditionActionCreateRecord(:final target, :final assignments):
            add(target.recordAlias, target.moduleId, target.docTypeName);
            for (final assignment in assignments) {
              add(
                assignment.field.recordAlias,
                assignment.field.moduleId,
                assignment.field.docTypeName,
              );
              expression(assignment.value);
            }
            break;
          case ConditionActionUpdateRecord(
            :final target,
            :final recordId,
            :final assignments,
          ):
            add(target.recordAlias, target.moduleId, target.docTypeName);
            expression(recordId);
            for (final assignment in assignments) {
              add(
                assignment.field.recordAlias,
                assignment.field.moduleId,
                assignment.field.docTypeName,
              );
              expression(assignment.value);
            }
            break;
          case ConditionActionShowMessage():
            break;
        }
        break;
      case ConditionActionEndNode():
        break;
    }
  }
  if (resources.isEmpty || resources.length > maxBusinessRuleResources) {
    throw const ContractError(
      'INVALID_CONDITION_ACTION_RESOURCE',
      'The graph resource catalog is empty or exceeds its bound.',
    );
  }
  return Map.unmodifiable(resources);
}

Map<String, Set<String>> _conditionActionReadFields(
  ConditionActionGraph graph,
) {
  final fields = <String, Set<String>>{};
  void expression(BusinessRuleExpression value) {
    switch (value) {
      case BusinessRuleFieldExpression(:final reference):
        fields
            .putIfAbsent(reference.recordAlias, () => <String>{})
            .add(reference.fieldName);
        break;
      case BusinessRuleCallExpression(:final arguments):
        for (final child in arguments) {
          expression(child);
        }
        break;
      case BusinessRuleLiteralExpression():
        break;
    }
  }

  for (final node in graph.nodes) {
    switch (node) {
      case ConditionActionBranchNode(:final condition):
        expression(condition);
        break;
      case ConditionActionPerformNode(:final action):
        switch (action) {
          case ConditionActionSetField(:final value):
            expression(value);
            break;
          case ConditionActionCreateRecord(:final assignments):
            for (final assignment in assignments) {
              expression(assignment.value);
            }
            break;
          case ConditionActionUpdateRecord(:final recordId, :final assignments):
            expression(recordId);
            for (final assignment in assignments) {
              expression(assignment.value);
            }
            break;
          case ConditionActionShowMessage():
            break;
        }
        break;
      case ConditionActionEndNode():
        break;
    }
  }
  return {
    for (final entry in fields.entries)
      entry.key: Set.unmodifiable(entry.value),
  };
}

Map<String, Set<String>> _conditionActionUpdateFields(
  ConditionActionGraph graph,
) {
  final fields = <String, Set<String>>{};
  for (final node in graph.nodes.whereType<ConditionActionPerformNode>()) {
    switch (node.action) {
      case ConditionActionSetField(:final target):
        fields
            .putIfAbsent(target.recordAlias, () => <String>{})
            .add(target.fieldName);
        break;
      case ConditionActionUpdateRecord(:final target, :final assignments):
        for (final assignment in assignments) {
          fields
              .putIfAbsent(target.recordAlias, () => <String>{})
              .add(assignment.field.fieldName);
        }
        break;
      case ConditionActionCreateRecord():
      case ConditionActionShowMessage():
        break;
    }
  }
  return {
    for (final entry in fields.entries)
      entry.key: Set.unmodifiable(entry.value),
  };
}

void _validateConditionActionMessageKeys(ConditionActionGraph graph) {
  for (final node in graph.nodes.whereType<ConditionActionPerformNode>()) {
    if (node.action case ConditionActionShowMessage(:final messageKey)) {
      if (!ventioNativeEnglishMessages.containsKey(messageKey)) {
        throw const ContractError(
          'CONDITION_ACTION_MESSAGE_NOT_ALLOWED',
          'The message key is not in the Native localization allowlist.',
        );
      }
    }
  }
}

void _validateConditionActionPermissions(
  ConditionActionGraph graph,
  Map<String, DocTypeDefinition> definitionsByAlias,
  LocalSchemaReadPort schema,
) {
  void requirePermission(String alias, String operation, String declared) {
    final definition = definitionsByAlias[alias];
    if (definition == null) {
      throw const ContractError(
        'INVALID_CONDITION_ACTION_TARGET',
        'An action target is outside the current DocType catalog.',
      );
    }
    schema.requireOperation(definition, operation);
    if (definition.permissions[operation] != declared) {
      throw const ContractError(
        'CONDITION_ACTION_PERMISSION_MISMATCH',
        'The action permission must match the active DocType operation permission.',
      );
    }
  }

  for (final node in graph.nodes.whereType<ConditionActionPerformNode>()) {
    switch (node.action) {
      case ConditionActionSetField(:final target, :final permission):
        requirePermission(target.recordAlias, 'update', permission);
        break;
      case ConditionActionCreateRecord(:final target, :final permission):
        requirePermission(target.recordAlias, 'create', permission);
        break;
      case ConditionActionUpdateRecord(:final target, :final permission):
        requirePermission(target.recordAlias, 'update', permission);
        break;
      case ConditionActionShowMessage():
        break;
    }
  }
}

void _rejectLaterCreatedAliasUse(ConditionActionGraph graph) {
  void requireNoAliasReference(
    BusinessRuleExpression expression,
    String alias,
  ) {
    switch (expression) {
      case BusinessRuleFieldExpression(:final reference):
        if (reference.recordAlias == alias) {
          throw const ContractError(
            'CREATED_RECORD_REFERENCE_UNSUPPORTED',
            'Graph v1 cannot reference a newly created record later in its path.',
          );
        }
        break;
      case BusinessRuleCallExpression(:final arguments):
        for (final argument in arguments) {
          requireNoAliasReference(argument, alias);
        }
        break;
      case BusinessRuleLiteralExpression():
        break;
    }
  }

  String? targetAlias(ConditionActionDefinition action) => switch (action) {
    ConditionActionSetField(:final target) => target.recordAlias,
    ConditionActionCreateRecord(:final target) => target.recordAlias,
    ConditionActionUpdateRecord(:final target) => target.recordAlias,
    ConditionActionShowMessage() => null,
  };

  for (var createdAt = 0; createdAt < graph.nodes.length; createdAt++) {
    final createdNode = graph.nodes[createdAt];
    if (createdNode is! ConditionActionPerformNode ||
        createdNode.action is! ConditionActionCreateRecord) {
      continue;
    }
    final createdAlias =
        (createdNode.action as ConditionActionCreateRecord).target.recordAlias;
    for (var index = createdAt + 1; index < graph.nodes.length; index++) {
      final node = graph.nodes[index];
      if (node case ConditionActionBranchNode(:final condition)) {
        requireNoAliasReference(condition, createdAlias);
      }
      if (node case ConditionActionPerformNode(:final action)) {
        if (targetAlias(action) == createdAlias) {
          throw const ContractError(
            'CREATED_RECORD_REFERENCE_UNSUPPORTED',
            'Graph v1 cannot target a newly created record later in its path.',
          );
        }
        for (final expression in action.expressions) {
          requireNoAliasReference(expression, createdAlias);
        }
      }
    }
  }
}

Map<String, dynamic> _evaluateConditionActionAssignments(
  List<BusinessRuleResourceDefinition> resources,
  Map<String, Map<String, Object?>> snapshots,
  String targetAlias,
  String moduleId,
  String docTypeName,
  List<ConditionActionAssignment> assignments,
  String permission,
) {
  final definition = BusinessRuleDefinition(
    id: 's072_action',
    version: 1,
    condition: const BusinessRuleLiteralExpression(
      BusinessRuleValueType.boolean,
      true,
    ),
    operations: assignments
        .map(
          (assignment) => BusinessRuleSetFieldOperation(
            target: assignment.field,
            value: assignment.value,
            permission: permission,
          ),
        )
        .toList(growable: false),
  );
  final plan = BusinessRuleValidator(resources).validate(definition);
  final evaluationSnapshots = <String, Map<String, Object?>>{
    for (final entry in snapshots.entries)
      entry.key: Map<String, Object?>.of(entry.value),
  };
  for (final assignment in assignments) {
    evaluationSnapshots
        .putIfAbsent(assignment.field.recordAlias, () => <String, Object?>{})
        .putIfAbsent(assignment.field.fieldName, () => null);
  }
  final evaluation = const LocalBusinessRuleInterpreter().evaluate(
    plan,
    evaluationSnapshots,
  );
  final identity = resources.firstWhere(
    (resource) => resource.recordAlias == targetAlias,
  );
  if (identity.moduleId != moduleId || identity.docTypeName != docTypeName) {
    throw const ContractError(
      'INVALID_CONDITION_ACTION_TARGET',
      'An action target no longer matches its validated resource.',
    );
  }
  return Map<String, dynamic>.of(
    evaluation.patchesByAlias[targetAlias] ?? const {},
  );
}

String _sha256Canonical(Object? value) =>
    sha256.convert(utf8.encode(canonicalJson(value))).toString();

void _validateConditionActionRunIdentity(
  LocalConditionActionRunRequest request,
) {
  request.validate();
}

void _validateConditionActionBindings(
  LocalConditionActionRunRequest request,
  LocalBusinessRuleInvocation invocation,
  Map<String, _BusinessRuleResourceIdentity> resources,
) {
  final aliases = resources.keys.toSet();
  if (invocation.recordsByAlias.length != aliases.length ||
      !invocation.recordsByAlias.keys.toSet().containsAll(aliases)) {
    throw const ContractError(
      'INVALID_CONDITION_ACTION_BINDINGS',
      'Each invocation must bind every graph input alias exactly once.',
    );
  }
  final seen = <String>{};
  for (final entry in invocation.recordsByAlias.entries) {
    final identity = resources[entry.key];
    final binding = entry.value;
    if (identity == null ||
        binding.moduleId != identity.moduleId ||
        binding.docTypeName != identity.docTypeName ||
        binding.recordId.trim().isEmpty ||
        binding.recordId.length > 128 ||
        binding.expectedRevision < 1) {
      throw const ContractError(
        'INVALID_CONDITION_ACTION_BINDINGS',
        'A graph input binding is invalid.',
      );
    }
    final key = canonicalJson({
      'organizationId': request.scope.organizationId,
      'companyId': request.scope.companyId,
      'branchId': request.scope.branchId,
      'moduleId': binding.moduleId,
      'docTypeName': binding.docTypeName,
      'recordId': binding.recordId,
    });
    if (!seen.add(key)) {
      throw const ContractError(
        'DUPLICATE_CONDITION_ACTION_BINDING',
        'Two graph aliases cannot bind the same physical record.',
      );
    }
  }
}

String _conditionActionRequestHash(
  LocalConditionActionRunRequest request,
  ConditionActionGraph graph,
) => _sha256Canonical({
  'moduleId': request.moduleId,
  'docTypeName': request.docTypeName,
  'graphId': request.graphId,
  'graphVersion': request.graphVersion,
  'graph': graph.toJson(),
  'scope': {
    'organizationId': request.scope.organizationId,
    'companyId': request.scope.companyId,
    'branchId': request.scope.branchId,
  },
  'invocations': request.invocations
      .map(
        (invocation) => {
          'recordsByAlias': {
            for (final alias in invocation.recordsByAlias.keys.toList()..sort())
              alias: {
                'moduleId': invocation.recordsByAlias[alias]!.moduleId,
                'docTypeName': invocation.recordsByAlias[alias]!.docTypeName,
                'recordId': invocation.recordsByAlias[alias]!.recordId,
                'expectedRevision':
                    invocation.recordsByAlias[alias]!.expectedRevision,
              },
          },
        },
      )
      .toList(growable: false),
});

LocalBusinessRuleBatchReport _businessRuleFailureReport({
  required int attempted,
  required int failedIndex,
  required String errorCode,
  required List<LocalBusinessRuleInvocationResult> completed,
}) {
  if (attempted == 0) {
    return const LocalBusinessRuleBatchReport(
      attempted: 0,
      succeeded: 0,
      skipped: 0,
      failed: 0,
      committed: false,
      rows: [],
    );
  }
  final boundedCount = attempted > 100 ? 100 : attempted;
  final rows = <LocalBusinessRuleInvocationResult>[];
  var skipped = 0;
  for (var index = 0; index < boundedCount; index++) {
    if (index == failedIndex) {
      rows.add(
        LocalBusinessRuleInvocationResult(
          index: index,
          status: 'FAILED',
          errorCode: errorCode,
        ),
      );
    } else if (index < completed.length &&
        completed[index].status == 'CONDITION_FALSE') {
      rows.add(completed[index]);
      skipped++;
    } else {
      rows.add(
        LocalBusinessRuleInvocationResult(
          index: index,
          status: 'ROLLED_BACK',
          errorCode: index < failedIndex
              ? 'BUSINESS_RULE_BATCH_ROLLED_BACK'
              : 'BUSINESS_RULE_BATCH_ABORTED',
        ),
      );
    }
  }
  return LocalBusinessRuleBatchReport(
    attempted: attempted,
    succeeded: 0,
    skipped: skipped,
    failed: 1,
    committed: false,
    rows: rows,
  );
}

Map<String, _BusinessRuleResourceIdentity> _businessRuleResourceCatalog(
  BusinessRuleDefinition definition,
) {
  final resources = <String, _BusinessRuleResourceIdentity>{};
  void addReference(BusinessRuleFieldReference reference) {
    final identity = _BusinessRuleResourceIdentity(
      reference.moduleId,
      reference.docTypeName,
    );
    final existing = resources[reference.recordAlias];
    if (existing != null &&
        (existing.moduleId != identity.moduleId ||
            existing.docTypeName != identity.docTypeName)) {
      throw const ContractError(
        'INVALID_BUSINESS_RULE',
        'One record alias cannot identify multiple schemas.',
      );
    }
    resources[reference.recordAlias] = identity;
  }

  void visit(BusinessRuleExpression expression) {
    switch (expression) {
      case BusinessRuleFieldExpression(:final reference):
        addReference(reference);
        break;
      case BusinessRuleCallExpression(:final arguments):
        for (final argument in arguments) {
          visit(argument);
        }
        break;
      case BusinessRuleLiteralExpression():
        break;
    }
  }

  visit(definition.condition);
  for (final operation in definition.operations) {
    switch (operation) {
      case BusinessRuleAssertOperation(:final condition):
        visit(condition);
        break;
      case BusinessRuleSetFieldOperation(:final target, :final value):
        addReference(target);
        visit(value);
        break;
    }
  }
  if (resources.isEmpty || resources.length > maxBusinessRuleResources) {
    throw const ContractError(
      'INVALID_BUSINESS_RULE',
      'The rule must bind a bounded set of record aliases.',
    );
  }
  return Map.unmodifiable(resources);
}

Set<BusinessRuleFieldReference> _businessRuleReadReferences(
  BusinessRuleDefinition definition,
) {
  final references = <BusinessRuleFieldReference>{};
  void visit(BusinessRuleExpression expression) {
    switch (expression) {
      case BusinessRuleFieldExpression(:final reference):
        references.add(reference);
        break;
      case BusinessRuleCallExpression(:final arguments):
        for (final argument in arguments) {
          visit(argument);
        }
        break;
      case BusinessRuleLiteralExpression():
        break;
    }
  }

  visit(definition.condition);
  for (final operation in definition.operations) {
    switch (operation) {
      case BusinessRuleAssertOperation(:final condition):
        visit(condition);
        break;
      case BusinessRuleSetFieldOperation(:final value):
        visit(value);
        break;
    }
  }
  return Set.unmodifiable(references);
}

LocalBulkRecordUpdateReport _bulkUpdateFailureReport(
  List<LocalBulkRecordUpdate> rows,
  int failedIndex,
  String errorCode,
) => LocalBulkRecordUpdateReport(
  attempted: rows.length,
  succeeded: 0,
  failed: rows.length,
  committed: false,
  rows: [
    for (var index = 0; index < rows.length; index++)
      LocalBulkRecordUpdateResult(
        recordId: rows[index].recordId,
        status: index == failedIndex
            ? 'FAILED'
            : index < failedIndex
            ? 'ROLLED_BACK'
            : 'NOT_ATTEMPTED',
        errorCode: index == failedIndex
            ? errorCode
            : index < failedIndex
            ? 'BULK_UPDATE_ROLLED_BACK'
            : 'BULK_UPDATE_ABORTED',
      ),
  ],
);

String _csvImportScopeIdentity(RecordScope scope) => canonicalJson({
  'organizationId': scope.organizationId,
  'companyId': scope.companyId,
  'branchId': scope.branchId,
});

CsvImportApplyReport _csvImportFailureReport(
  Iterable<CsvImportPreviewRow> sourceRows,
  String errorCode,
) {
  final rows = sourceRows.toList(growable: false);
  return CsvImportApplyReport(
    attempted: rows.length,
    succeeded: 0,
    failed: rows.length,
    committed: false,
    rows: [
      for (final row in rows)
        CsvImportRowResult(
          sourceRow: row.sourceRow,
          recordId: row.recordId,
          operation: row.operation,
          status: 'FAILED',
          errorCode: row.errors.isEmpty ? errorCode : row.errors.first,
        ),
    ],
  );
}

CsvImportApplyReport _csvImportApplyFailureReport(
  List<CsvImportPreviewRow> sourceRows,
  int failedSourceRow,
  String errorCode,
) => CsvImportApplyReport(
  attempted: sourceRows.length,
  succeeded: 0,
  failed: sourceRows.length,
  committed: false,
  rows: [
    for (final row in sourceRows)
      CsvImportRowResult(
        sourceRow: row.sourceRow,
        recordId: row.recordId,
        operation: row.operation,
        status: row.sourceRow == failedSourceRow
            ? 'FAILED'
            : row.sourceRow < failedSourceRow
            ? 'ROLLED_BACK'
            : 'NOT_ATTEMPTED',
        errorCode: row.sourceRow == failedSourceRow
            ? errorCode
            : row.sourceRow < failedSourceRow
            ? 'IMPORT_ROLLED_BACK'
            : 'IMPORT_ABORTED',
      ),
  ],
);

/// Owns local record persistence use cases and executor-scoped record data.
/// Transaction and authorization boundaries remain those of the original
/// public operations.
class LocalRecordRepository
    implements
        LocalRecordDataPort,
        LocalRecordOperationsPort,
        LocalLifecycleConditionActionRunnerPort,
        LocalLifecycleBeforeCommitConditionActionRunnerPort,
        LocalDataMappingTransactionPort {
  LocalRecordRepository({
    required this._transactions,
    required this._identity,
    required this._identityIds,
    required this._schema,
    this._permissions,
    this._sharingRepository,
    this.fieldPermissions,
    required this._enforceLocalIdentity,
    required this._numbering,
    required this._clock,
    this.auditEvents,
    this.revisionHistory,
    this.sharedOperationPolicy,
    this.conditionActions,
    this.lifecycleOutbox,
    this.lifecycleBindings,
    this.lifecycleMutationContext,
    this._beforeCommitLifecycleHandler,
    this._dataMappingLiveSourceRefresh,
    this._transactionMetadataCache,
  });

  final LocalStoreTransactionBoundary _transactions;
  final LocalOperationAuthorizationPort _identity;
  final LocalIdentityGenerationPort _identityIds;
  final LocalSchemaReadPort _schema;

  /// Direct repository fixtures used by earlier S041 operation-boundary tests
  /// may omit this collaborator. Production composition always supplies it.
  final LocalRecordPermissionsRepository? _permissions;
  LocalRecordSharingRepository? _sharingRepository;

  void attachSharingRepository(LocalRecordSharingRepository repository) {
    if (_sharingRepository != null) {
      throw StateError('The local record sharing router is already attached.');
    }
    _sharingRepository = repository;
  }

  /// Local role-derived field rights. This remains separate from per-record
  /// Host field masks and is absent only in explicit compatibility fixtures.
  final LocalRecordFieldPermissionPort? fieldPermissions;
  final LocalNumberingPort _numbering;
  final DateTime Function() _clock;
  final LocalAuditEventPort? auditEvents;
  final LocalRecordRevisionHistoryPort? revisionHistory;
  final LocalSharedOperationPolicyPort? sharedOperationPolicy;
  final LocalConditionActionRepository? conditionActions;
  final LocalLifecycleEventOutboxRepository? lifecycleOutbox;
  final LocalLifecycleAutomationBindingRepository? lifecycleBindings;
  final LocalLifecycleMutationContext? lifecycleMutationContext;
  LocalLifecycleBeforeCommitHandler? _beforeCommitLifecycleHandler;
  LocalDataMappingLiveSourceRefresh? _dataMappingLiveSourceRefresh;
  final LocalRecordFieldMetadataCache? _transactionMetadataCache;
  final bool _enforceLocalIdentity;

  /// Internal composition only: use the same canonical authorized query and
  /// projection paths against an already-open trusted read transaction.
  LocalRecordRepository readSnapshotView(
    Transaction transaction, {
    LocalRecordFieldMetadataCache? metadataCache,
  }) => LocalRecordRepository(
    transactions: _LocalReadSnapshotView(_transactions, transaction),
    identity: _LocalTransactionAuthorizationView(_identity, transaction),
    identityIds: _identityIds,
    schema: _schema,
    permissions: _permissions,
    sharingRepository: _sharingRepository,
    fieldPermissions: fieldPermissions,
    enforceLocalIdentity: _enforceLocalIdentity,
    numbering: _numbering,
    clock: _clock,
    transactionMetadataCache: metadataCache,
  );

  /// Includes child paths and calculation dependencies, using the same
  /// permission evaluation as the actual record projection.
  Future<Set<String>> readableFieldPathsWithin(
    Transaction transaction, {
    required String moduleId,
    required String docTypeName,
  }) async {
    await _identity.requireLocalPermissionWithin(
      transaction,
      'platform.records.read',
    );
    final definition = DocTypeDefinition.fromJson(
      await _schema.loadActiveDocType(transaction, moduleId, docTypeName),
    );
    _schema.requireOperation(definition, 'read');
    final readable = <String>{};
    Future<void> collect(List<FieldDefinition> fields, String prefix) async {
      for (final field in fields) {
        final path = prefix.isEmpty ? field.name : '$prefix.${field.name}';
        if (fieldPermissions == null && field.readPermission != null) continue;
        if (!await _fieldReadable(
          transaction,
          definition,
          path,
          field,
          moduleId: moduleId,
          docTypeName: docTypeName,
          visiting: <String>{},
        )) {
          continue;
        }
        readable.add(path);
        if (field.childDocType case final child?) {
          await collect(child.fields, path);
        }
      }
    }

    await collect(definition.fields, '');
    return Set.unmodifiable(readable);
  }

  /// Reauthorizes one notification target using the same current DocType,
  /// row policy and field projection used by the normal record reader.
  Future<bool> canReadTargetWithin(
    DatabaseExecutor transaction, {
    required String moduleId,
    required String docTypeName,
    required String recordId,
    required RecordScope scope,
    bool allowWithoutMatchingRowPolicy = false,
  }) async {
    scope.validate();
    await _identity.requireLocalPermissionWithin(
      transaction,
      'platform.records.read',
    );
    final definition = DocTypeDefinition.fromJson(
      await _schema.loadActiveDocType(transaction, moduleId, docTypeName),
    );
    _schema.requireOperation(definition, 'read');
    final rows = await transaction.query(
      _recordsTable,
      where: '''record_id = ? AND module_id = ? AND doctype_name = ?
        AND organization_id = ? AND company_id = ? AND branch_id = ?
        AND is_deleted = 0${_enforceLocalIdentity ? " AND authority_state = 'LOCAL_ONLY' AND pending_command_id IS NULL" : ''}''',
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
    if (rows.isEmpty) return false;
    final record = decodeRecordRow(rows.single);
    final rowAllowed =
        await (_permissions?.rowAccessAllowsShareWithUnknownFields(
              transaction,
              moduleId: moduleId,
              docTypeName: docTypeName,
              operation: 'read',
              values: record.values,
              unknownFields: const {},
            ) ??
            Future<bool>.value(true));
    if (!rowAllowed && !allowWithoutMatchingRowPolicy) return false;
    if (_permissions == null) {
      await _requireRowAccess(
        transaction,
        moduleId: moduleId,
        docTypeName: docTypeName,
        operation: 'read',
        values: record.values,
      );
    }
    final session = _identity.authenticatedLocalSession;
    await _projectRecord(transaction, record, definition, formSession: session);
    return true;
  }

  /// Evaluates whether an active workspace user can navigate to a local
  /// record without switching the authenticated producer session. Used by
  /// narrow trusted notification-audience checks, not as a record read API.
  Future<bool> canReadTargetForUserWithin(
    DatabaseExecutor executor, {
    required String workspaceId,
    required String userId,
    required String moduleId,
    required String docTypeName,
    required String recordId,
    required RecordScope scope,
    String? internalNoteVisibilityScopeId,
  }) async {
    final producerSession = _identity.authenticatedLocalSession;
    final identity = _identity;
    final permissions = _permissions;
    final fieldPolicies = fieldPermissions;
    if (!_enforceLocalIdentity ||
        producerSession == null ||
        producerSession.workspaceId != workspaceId ||
        identity is! LocalIdentityRepository ||
        permissions == null ||
        fieldPolicies is! LocalRecordFieldPermissionsRepository ||
        userId.trim().isEmpty ||
        userId.length > 256) {
      return false;
    }
    try {
      scope.validate();
      if (internalNoteVisibilityScopeId != null &&
          internalNoteVisibilityScopeId != 'internal') {
        return false;
      }
      if (!await identity.userHasPermissionWithin(
        executor,
        workspaceId: workspaceId,
        userId: userId,
        permission: 'platform.records.read',
      )) {
        return false;
      }
      if (internalNoteVisibilityScopeId != null &&
          !await identity.userHasPermissionWithin(
            executor,
            workspaceId: workspaceId,
            userId: userId,
            permission: 'platform.records.internal_notes.read',
          )) {
        return false;
      }
      final definition = DocTypeDefinition.fromJson(
        await _schema.loadActiveDocType(executor, moduleId, docTypeName),
      );
      _schema.requireOperation(definition, 'read');
      final rows = await executor.query(
        _recordsTable,
        where: '''record_id = ? AND module_id = ? AND doctype_name = ?
          AND organization_id = ? AND company_id = ? AND branch_id = ?
          AND is_deleted = 0 AND authority_state = 'LOCAL_ONLY'
          AND pending_command_id IS NULL''',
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
      if (rows.length != 1) return false;
      final record = decodeRecordRow(rows.single);
      final directRowAccess = await permissions.allowsUserRowWithin(
        executor,
        workspaceId: workspaceId,
        userId: userId,
        moduleId: moduleId,
        docTypeName: docTypeName,
        operation: 'read',
        values: record.values,
      );
      if (!directRowAccess) {
        final sharing = _sharingRepository;
        if (sharing == null ||
            !await sharing.permitsSharedOperationForUserWithin(
              executor,
              target: LocalRecordSharingTarget(
                workspaceId: workspaceId,
                moduleId: moduleId,
                docTypeName: docTypeName,
                recordId: recordId,
                scope: scope,
              ),
              userId: userId,
              operation: 'read',
            )) {
          return false;
        }
      }

      Future<bool> hasReadableField(
        List<FieldDefinition> fields,
        String prefix,
        Set<String> parentsAllowed,
      ) async {
        for (final field in fields) {
          if (field.name == childRowIdentityKey) continue;
          final path = prefix.isEmpty ? field.name : '$prefix.${field.name}';
          final segments = path.split('.');
          var pathAllowed = true;
          var partial = '';
          for (final segment in segments) {
            partial = partial.isEmpty ? segment : '$partial.$segment';
            if (!parentsAllowed.contains(partial) &&
                !await fieldPolicies.allowsUserFieldWithin(
                  executor,
                  workspaceId: workspaceId,
                  userId: userId,
                  moduleId: moduleId,
                  docTypeName: docTypeName,
                  fieldPath: partial,
                  operation: 'read',
                )) {
              pathAllowed = false;
              break;
            }
          }
          if (!pathAllowed) continue;
          if (field.childDocType case final child?) {
            if (await hasReadableField(child.fields, path, {
              ...parentsAllowed,
              path,
            })) {
              return true;
            }
          } else if (field.calculation == null) {
            return true;
          }
        }
        return false;
      }

      final visible = await hasReadableField(definition.fields, '', const {});
      return visible &&
          identical(producerSession, _identity.authenticatedLocalSession);
    } on Object {
      return false;
    }
  }

  void attachDataMappingLiveSourceRefresh(
    LocalDataMappingLiveSourceRefresh liveSourceRefresh,
  ) {
    if (_dataMappingLiveSourceRefresh != null) {
      throw StateError(
        'The local data mapping refresh router is already attached.',
      );
    }
    _dataMappingLiveSourceRefresh = liveSourceRefresh;
  }

  void attachBeforeCommitLifecycleHandler(
    LocalLifecycleBeforeCommitHandler handler,
  ) {
    if (_beforeCommitLifecycleHandler != null) {
      throw StateError(
        'The local before-commit lifecycle handler is already attached.',
      );
    }
    _beforeCommitLifecycleHandler = handler;
  }

  void _requireWorkflowTransactionAuthorizationBoundary() {
    if (!_enforceLocalIdentity ||
        _permissions == null ||
        fieldPermissions is! LocalRecordFieldTransactionPermissionPort) {
      throw const ExtensionStoreException(
        'WORKFLOW_AUTHORIZATION_UNAVAILABLE',
        'Workflow record and field authorization are unavailable.',
      );
    }
  }

  Future<void> _enqueueLifecycleEventsWithin(
    Transaction transaction, {
    required String correlationId,
    required String moduleId,
    required String docTypeName,
    required RecordScope scope,
    required String recordId,
    required LocalLifecycleEventKind kind,
  }) async {
    final outbox = lifecycleOutbox;
    final bindings = lifecycleBindings;
    // The explicit legacy compatibility mode has no authenticated identity
    // from which trigger bindings or an actor can safely be resolved.
    if (!_enforceLocalIdentity || bindings == null) return;
    final session = _identity.authenticatedLocalSession;
    if (session == null) {
      throw const ContractError(
        'LOCAL_LIFECYCLE_ACTOR_REQUIRED',
        'An authenticated local actor is required for lifecycle events.',
      );
    }
    final target = LocalLifecycleEventTarget(
      organizationId: scope.organizationId,
      companyId: scope.companyId,
      branchId: scope.branchId,
      moduleId: moduleId,
      docTypeName: docTypeName,
      recordId: recordId,
    );
    final beforeCommitHandler = _beforeCommitLifecycleHandler;
    if (beforeCommitHandler != null) {
      await beforeCommitHandler.runWithin(
        transaction,
        LocalLifecycleBeforeCommitRequest(
          workspaceId: session.workspaceId,
          event: LocalLifecycleEventEnvelope(
            logicalEventId: correlationId,
            correlationId: correlationId,
            kind: kind,
            actorUserId: session.userId,
            target: target,
          ),
          ancestry: lifecycleMutationContext?.ancestry ?? const [],
        ),
      );
    }
    if (outbox == null) return;
    final triggerIds = await bindings.listAfterCommitTriggerIdsWithin(
      transaction,
      workspaceId: session.workspaceId,
      moduleId: moduleId,
      docTypeName: docTypeName,
      scope: scope,
      eventKind: kind,
    );
    for (final triggerId in triggerIds) {
      await outbox.enqueueAfterCommit(
        transaction,
        LocalLifecycleEventOutboxRequest(
          logicalEventId: correlationId,
          correlationId: correlationId,
          kind: kind,
          target: target,
          triggerId: triggerId,
          ancestry: lifecycleMutationContext?.ancestry ?? const [],
        ),
      );
    }
  }

  Future<T> _captureAuthorizationDenial<T>(
    Future<T> Function() action, {
    required String correlationId,
    required String? targetId,
  }) async {
    try {
      return await action();
    } on Object catch (error) {
      final reason = localAuditDenialReason(error);
      if (reason != null) {
        await recordLocalAuditDenialBestEffort(
          auditEvents,
          targetKind: 'record',
          targetId: targetId,
          reasonCode: reason,
          correlationId: correlationId,
        );
      }
      rethrow;
    }
  }

  @override
  LocalExtensionRecord decodeRecordRow(Map<String, Object?> row) =>
      LocalExtensionRecord.fromRow(row);

  @override
  Future<LocalExtensionRecord?> getRecord({
    required String moduleId,
    required String docTypeName,
    required String recordId,
    required RecordScope scope,
  }) async {
    _transactions.ensureOpen();
    await _identity.requireLocalPermission('platform.records.read');
    final formSession = _identity.authenticatedLocalSession;
    scope.validate();
    return _transactions.withDatabaseExecutor((database) async {
      final definition = DocTypeDefinition.fromJson(
        await _schema.loadActiveDocType(database, moduleId, docTypeName),
      );
      _schema.requireOperation(definition, 'read');
      final rows = await database.query(
        _recordsTable,
        where: '''record_id = ? AND module_id = ? AND doctype_name = ?
          AND organization_id = ? AND company_id = ?
          AND branch_id = ? AND is_deleted = 0
          ${_enforceLocalIdentity ? "AND authority_state = 'LOCAL_ONLY' AND pending_command_id IS NULL" : ''}''',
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
      final record = decodeRecordRow(rows.single);
      try {
        await _requireShareAwareRowAccess(
          database,
          record: record,
          operation: 'read',
        );
      } on ExtensionStoreException catch (error) {
        if (error.code == 'LOCAL_RECORD_PERMISSION_DENIED') return null;
        rethrow;
      }
      return _projectRecord(
        database,
        record,
        definition,
        formSession: formSession,
      );
    });
  }

  @override
  Future<LocalDataMappingAuthorizedCatalog> loadCurrentCatalog(
    Transaction transaction,
    DataMappingDefinition mapping,
  ) async {
    _transactions.ensureOpen();
    if (!_enforceLocalIdentity || _identity.authenticatedLocalSession == null) {
      throw const LocalDataMappingException(
        'DATA_MAPPING_UNAVAILABLE',
        'Current local identity is unavailable for data mapping.',
      );
    }
    await _identity.requireLocalPermissionWithin(
      transaction,
      'platform.records.read',
    );
    final identities = <String, (String, String)>{};
    for (final rule in mapping.rules) {
      for (final reference in [rule.reference, rule.source, rule.target]) {
        final key = reference.recordAlias;
        final identity = (reference.moduleId, reference.docTypeName);
        final previous = identities[key];
        if (previous != null && previous != identity) {
          throw const LocalDataMappingException(
            'DATA_MAPPING_UNAVAILABLE',
            'Current mapping metadata is unavailable.',
          );
        }
        identities[key] = identity;
      }
    }
    final resources = <DataMappingResourceDefinition>[];
    final versions = <String, int>{};
    for (final entry in identities.entries) {
      final (moduleId, docTypeName) = entry.value;
      final definition = DocTypeDefinition.fromJson(
        await _schema.loadActiveDocType(transaction, moduleId, docTypeName),
      );
      final isTarget = mapping.rules.any(
        (rule) => rule.target.recordAlias == entry.key,
      );
      _schema.requireOperation(definition, 'read');
      if (isTarget) _schema.requireOperation(definition, 'update');
      final fields = <DataMappingFieldDefinition>[];
      for (final field in definition.fields) {
        if (BusinessRuleValueType.fromFieldType(field.type) == null) continue;
        fields.add(
          DataMappingFieldDefinition(
            name: field.name,
            type: field.type,
            readable: await _allowsField(
              transaction,
              moduleId: moduleId,
              docTypeName: docTypeName,
              fieldPath: field.name,
              operation: 'read',
            ),
            writable:
                isTarget &&
                !field.readOnly &&
                field.calculation == null &&
                await _allowsField(
                  transaction,
                  moduleId: moduleId,
                  docTypeName: docTypeName,
                  fieldPath: field.name,
                  operation: 'update',
                ),
            relatedModuleId: field.referenceModuleId,
            relatedDocTypeName: field.referenceTo,
            enumValues: field.enumValues,
          ),
        );
      }
      resources.add(
        DataMappingResourceDefinition(
          recordAlias: entry.key,
          moduleId: moduleId,
          docTypeName: docTypeName,
          fields: fields,
        ),
      );
      versions[entry.key] = definition.schemaVersion;
    }
    return LocalDataMappingAuthorizedCatalog(
      resources: resources,
      schemaVersionsByAlias: versions,
    );
  }

  @override
  Future<LocalDataMappingProjection?> readAuthorizedProjection(
    Transaction transaction, {
    required String moduleId,
    required String docTypeName,
    required String recordId,
    required RecordScope scope,
    required Set<String> fieldNames,
  }) async {
    _transactions.ensureOpen();
    scope.validate();
    if (!_enforceLocalIdentity || _identity.authenticatedLocalSession == null) {
      throw const LocalDataMappingException(
        'DATA_MAPPING_UNAVAILABLE',
        'Current local identity is unavailable for data mapping.',
      );
    }
    await _identity.requireLocalPermissionWithin(
      transaction,
      'platform.records.read',
    );
    final definition = DocTypeDefinition.fromJson(
      await _schema.loadActiveDocType(transaction, moduleId, docTypeName),
    );
    _schema.requireOperation(definition, 'read');
    final rows = await transaction.query(
      _recordsTable,
      where: '''record_id = ? AND module_id = ? AND doctype_name = ?
        AND organization_id = ? AND company_id = ? AND branch_id = ?
        AND is_deleted = 0 AND authority_state = 'LOCAL_ONLY'
        AND pending_command_id IS NULL''',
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
    final record = decodeRecordRow(rows.single);
    if (record.schemaVersion != definition.schemaVersion) return null;
    try {
      await _requireShareAwareRowAccess(
        transaction,
        record: record,
        operation: 'read',
      );
    } on ExtensionStoreException catch (error) {
      if (error.code == 'LOCAL_RECORD_PERMISSION_DENIED') return null;
      rethrow;
    }
    final projected = <String, Object?>{};
    for (final name in fieldNames) {
      final matches = definition.fields.where((field) => field.name == name);
      if (matches.length != 1 || !record.values.containsKey(name)) return null;
      if (!await _allowsField(
        transaction,
        moduleId: moduleId,
        docTypeName: docTypeName,
        fieldPath: name,
        operation: 'read',
      )) {
        return null;
      }
      projected[name] = record.values[name];
    }
    return LocalDataMappingProjection(
      moduleId: moduleId,
      docTypeName: docTypeName,
      recordId: record.recordId,
      scope: record.scope,
      schemaVersion: definition.schemaVersion,
      revision: record.revision,
      values: projected,
    );
  }

  @override
  Future<int?> applyAuthorizedUpdate(
    Transaction transaction, {
    required String moduleId,
    required String docTypeName,
    required String recordId,
    required RecordScope scope,
    required int schemaVersion,
    required int expectedRevision,
    required String referenceFieldName,
    required String? referenceRecordIdToWrite,
    required String? expectedReferenceRecordId,
    required Map<String, Object?> copiedValues,
  }) async {
    _transactions.ensureOpen();
    scope.validate();
    if (!_enforceLocalIdentity || _identity.authenticatedLocalSession == null) {
      throw const LocalDataMappingException(
        'DATA_MAPPING_UNAVAILABLE',
        'Current local identity is unavailable for data mapping.',
      );
    }
    await _identity.requireLocalPermissionWithin(
      transaction,
      'platform.records.update',
    );
    final definition = DocTypeDefinition.fromJson(
      await _schema.loadActiveDocType(transaction, moduleId, docTypeName),
    );
    if (definition.schemaVersion != schemaVersion) return null;
    final rows = await transaction.query(
      _recordsTable,
      where: '''record_id = ? AND module_id = ? AND doctype_name = ?
        AND organization_id = ? AND company_id = ? AND branch_id = ?
        AND is_deleted = 0 AND authority_state = 'LOCAL_ONLY'
        AND pending_command_id IS NULL AND revision = ?''',
      whereArgs: [
        recordId,
        moduleId,
        docTypeName,
        scope.organizationId,
        scope.companyId,
        scope.branchId,
        expectedRevision,
      ],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    final current = decodeRecordRow(rows.single);
    if (current.revision != expectedRevision ||
        (expectedReferenceRecordId != null &&
            current.values[referenceFieldName] != expectedReferenceRecordId)) {
      return null;
    }
    final patch = <String, dynamic>{
      ...copiedValues,
      referenceFieldName: ?referenceRecordIdToWrite,
    };
    if (patch.isEmpty || copiedValues.containsKey(referenceFieldName)) {
      return null;
    }
    final updated = await _updateRecordWithin(
      transaction,
      moduleId: moduleId,
      docTypeName: docTypeName,
      recordId: recordId,
      scope: scope,
      expectedRevision: expectedRevision,
      values: patch,
      correlationId: _identityIds.newLocalIdentityId(),
      // S074 mappings are deliberately single-hop; a mapped target update
      // cannot recursively emit another source-change refresh.
      suppressDataMappingSourceChange: true,
    );
    if (updated.schemaVersion != schemaVersion) return null;
    return updated.revision;
  }

  @override
  Future<CsvImportApplyReport> applyLocalCsvImport({
    required CsvImportPreview preview,
    required RecordScope scope,
  }) async {
    _transactions.ensureOpen();
    scope.validate();
    if (!preview.canApply) {
      return _csvImportFailureReport(preview.rows, 'INVALID_IMPORT_PREVIEW');
    }
    if (preview.rows.isEmpty) {
      return CsvImportApplyReport(
        attempted: 0,
        succeeded: 0,
        failed: 0,
        committed: false,
        rows: const [],
      );
    }
    final deferredAuditDenials = <_LocalAuditDenial>[];
    try {
      final report = await _transactions.runRetryingWrite((transaction) async {
        final scopedRepository = LocalRecordRepository(
          transactions: _LocalTransactionView(_transactions, transaction),
          identity: _LocalTransactionAuthorizationView(_identity, transaction),
          identityIds: _identityIds,
          schema: _schema,
          permissions: _permissions,
          fieldPermissions: fieldPermissions,
          enforceLocalIdentity: _enforceLocalIdentity,
          numbering: _numbering,
          clock: _clock,
          // Successful appends use the active transaction. Denials are held
          // until the outer transaction rolls back, then persisted separately.
          auditEvents: auditEvents == null
              ? null
              : _LocalTransactionAuditView(auditEvents!, deferredAuditDenials),
          revisionHistory: revisionHistory,
          sharedOperationPolicy: sharedOperationPolicy,
          lifecycleOutbox: lifecycleOutbox,
          lifecycleBindings: lifecycleBindings,
          lifecycleMutationContext: lifecycleMutationContext,
          beforeCommitLifecycleHandler: _beforeCommitLifecycleHandler,
          dataMappingLiveSourceRefresh: _dataMappingLiveSourceRefresh,
        );
        final metadata = await _schema.loadActiveDocType(
          transaction,
          preview.moduleId,
          preview.docTypeName,
        );
        final definition = DocTypeDefinition.fromJson(metadata);
        if (definition.schemaVersion != preview.schemaVersion) {
          throw _LocalCsvImportAbort(
            _csvImportFailureReport(preview.rows, 'SCHEMA_CHANGED'),
          );
        }

        Map<String, CsvImportExistingRecord> existing = {};
        try {
          final parsed = StructuredCsv.decodeUtf8Bytes(
            preview.sourceBytes,
            delimiter: preview.delimiter,
          );
          final headers = parsed.first;
          final idIndex = headers.indexOf(preview.recordIdHeader);
          if (idIndex < 0) {
            throw const ContractError(
              'INVALID_IMPORT_MAPPING',
              'The record ID column is unavailable.',
            );
          }
          final recordIds = <String>{
            for (final row in parsed.skip(1))
              if (row.length == headers.length &&
                  RegExp(
                    r'^[A-Za-z0-9][A-Za-z0-9_.:-]{0,127}$',
                  ).hasMatch(row[idIndex]))
                row[idIndex],
          };
          for (final recordId in recordIds) {
            final record = await scopedRepository.getRecord(
              moduleId: preview.moduleId,
              docTypeName: preview.docTypeName,
              recordId: recordId,
              scope: scope,
            );
            if (record != null) {
              existing[recordId] = CsvImportExistingRecord(
                recordId: record.recordId,
                revision: record.revision,
                values: record.values,
              );
            }
          }
          final refreshed = previewLocalCsvImport(
            sourceBytes: preview.sourceBytes,
            delimiter: preview.delimiter,
            definition: definition,
            mapping: preview.mapping,
            recordIdHeader: preview.recordIdHeader,
            matchMode: preview.matchMode,
            scopeIdentity: _csvImportScopeIdentity(scope),
            defaultTimeUtc: preview.defaultTimeUtc,
            writableFields: preview.writableFields,
            existingRecords: existing,
          );
          if (!refreshed.canApply || !preview.equivalentTo(refreshed)) {
            throw _LocalCsvImportAbort(
              _csvImportFailureReport(preview.rows, 'PREVIEW_STALE'),
            );
          }
          for (final row in refreshed.rows) {
            try {
              switch (row.operation) {
                case CsvImportOperation.create:
                  await scopedRepository.createRecord(
                    moduleId: preview.moduleId,
                    docTypeName: preview.docTypeName,
                    scope: scope,
                    values: Map<String, dynamic>.of(row.patchValues),
                    recordId: row.recordId,
                    defaultTimeOverride: preview.defaultTimeUtc,
                  );
                  break;
                case CsvImportOperation.update:
                  await scopedRepository.updateRecord(
                    moduleId: preview.moduleId,
                    docTypeName: preview.docTypeName,
                    recordId: row.recordId,
                    scope: scope,
                    expectedRevision: row.expectedRevision!,
                    values: Map<String, dynamic>.of(row.patchValues),
                  );
                  break;
                case CsvImportOperation.none:
                  throw const ContractError(
                    'INVALID_IMPORT_PREVIEW',
                    'A preview row has no import operation.',
                  );
              }
            } on _LocalCsvImportAbort {
              rethrow;
            } on Object catch (error) {
              throw _LocalCsvImportAbort(
                _csvImportApplyFailureReport(
                  refreshed.rows,
                  row.sourceRow,
                  _csvImportErrorCode(error),
                ),
              );
            }
          }
          return CsvImportApplyReport(
            attempted: refreshed.rows.length,
            succeeded: refreshed.rows.length,
            failed: 0,
            committed: true,
            rows: [
              for (final row in refreshed.rows)
                CsvImportRowResult(
                  sourceRow: row.sourceRow,
                  recordId: row.recordId,
                  operation: row.operation,
                  status: 'SUCCEEDED',
                ),
            ],
          );
        } on _LocalCsvImportAbort {
          rethrow;
        } on Object catch (error) {
          throw _LocalCsvImportAbort(
            _csvImportFailureReport(preview.rows, _csvImportErrorCode(error)),
          );
        }
      });
      await _persistDeferredAuditDenials(auditEvents, deferredAuditDenials);
      return report;
    } on _LocalCsvImportAbort catch (abort) {
      await _persistDeferredAuditDenials(auditEvents, deferredAuditDenials);
      return abort.report;
    } on Object catch (error) {
      await _persistDeferredAuditDenials(auditEvents, deferredAuditDenials);
      return _csvImportFailureReport(preview.rows, _csvImportErrorCode(error));
    }
  }

  @override
  Future<LocalBulkRecordUpdateReport> applyBulkRecordUpdate({
    required LocalBulkRecordUpdateRequest request,
    Iterable<String>? readableFields,
    Iterable<String>? writableFields,
    Iterable<String>? creatableFields,
  }) async {
    _transactions.ensureOpen();
    final rows = request.records;
    final deferredAuditDenials = <_LocalAuditDenial>[];
    if (rows.isEmpty || rows.length > 100 || request.values.isEmpty) {
      return _bulkUpdateFailureReport(rows, 0, 'INVALID_BULK_UPDATE');
    }
    try {
      request.scope.validate();
      if (rows.any(
            (row) => row.recordId.trim().isEmpty || row.expectedRevision < 1,
          ) ||
          rows.map((row) => row.recordId).toSet().length != rows.length) {
        throw const FormatException('Bulk record selection is invalid.');
      }
      await _captureAuthorizationDenial(
        () => _identity.requireLocalPermission('platform.records.update'),
        correlationId: _identityIds.newLocalIdentityId(),
        targetId: null,
      );
      final updated = await _transactions.runRetryingWrite((transaction) async {
        await _identity.requireLocalPermissionWithin(
          transaction,
          'platform.records.update',
        );
        final scopedRepository = LocalRecordRepository(
          transactions: _LocalTransactionView(_transactions, transaction),
          identity: _LocalTransactionAuthorizationView(_identity, transaction),
          identityIds: _identityIds,
          schema: _schema,
          permissions: _permissions,
          fieldPermissions: fieldPermissions,
          enforceLocalIdentity: _enforceLocalIdentity,
          numbering: _numbering,
          clock: _clock,
          auditEvents: auditEvents == null
              ? null
              : _LocalTransactionAuditView(auditEvents!, deferredAuditDenials),
          revisionHistory: revisionHistory,
          sharedOperationPolicy: sharedOperationPolicy,
          lifecycleOutbox: lifecycleOutbox,
          lifecycleBindings: lifecycleBindings,
          lifecycleMutationContext: lifecycleMutationContext,
          beforeCommitLifecycleHandler: _beforeCommitLifecycleHandler,
          dataMappingLiveSourceRefresh: _dataMappingLiveSourceRefresh,
        );
        final result = <LocalExtensionRecord>[];
        for (var index = 0; index < rows.length; index++) {
          final row = rows[index];
          try {
            result.add(
              await scopedRepository.updateRecord(
                moduleId: request.moduleId,
                docTypeName: request.docTypeName,
                recordId: row.recordId,
                scope: request.scope,
                expectedRevision: row.expectedRevision,
                values: request.values,
                readableFields: readableFields,
                writableFields: writableFields,
                creatableFields: creatableFields,
              ),
            );
          } on Object catch (error) {
            throw _LocalBulkRecordUpdateAbort(
              _bulkUpdateFailureReport(
                rows,
                index,
                _bulkUpdateErrorCode(error),
              ),
            );
          }
        }
        return result;
      });
      await _persistDeferredAuditDenials(auditEvents, deferredAuditDenials);
      return LocalBulkRecordUpdateReport(
        attempted: rows.length,
        succeeded: rows.length,
        failed: 0,
        committed: true,
        rows: [
          for (var index = 0; index < rows.length; index++)
            LocalBulkRecordUpdateResult(
              recordId: rows[index].recordId,
              status: 'SUCCEEDED',
              revision: updated[index].revision,
            ),
        ],
      );
    } on _LocalBulkRecordUpdateAbort catch (abort) {
      await _persistDeferredAuditDenials(auditEvents, deferredAuditDenials);
      return abort.report;
    } on Object catch (error) {
      await _persistDeferredAuditDenials(auditEvents, deferredAuditDenials);
      return _bulkUpdateFailureReport(rows, 0, _bulkUpdateErrorCode(error));
    }
  }

  @override
  Future<LocalBusinessRuleBatchReport> applyBusinessRuleBatch({
    required LocalBusinessRuleBatchRequest request,
  }) async {
    _transactions.ensureOpen();
    final invocations = request.invocations;
    final attempted = invocations.length;
    if (attempted == 0) {
      return _businessRuleFailureReport(
        attempted: 0,
        failedIndex: 0,
        errorCode: 'EMPTY_BUSINESS_RULE_BATCH',
        completed: const [],
      );
    }
    if (attempted > 100) {
      return LocalBusinessRuleBatchReport(
        attempted: attempted,
        succeeded: 0,
        skipped: 0,
        failed: attempted,
        committed: false,
        rows: [
          for (var index = 0; index < 100; index++)
            LocalBusinessRuleInvocationResult(
              index: index,
              status: 'FAILED',
              errorCode: 'BUSINESS_RULE_BATCH_LIMIT',
            ),
        ],
      );
    }

    final deferredAuditDenials = <_LocalAuditDenial>[];
    final completed = <LocalBusinessRuleInvocationResult>[];
    try {
      request.scope.validate();
      final definition = BusinessRuleDefinition.fromJson(
        request.definition.toJson(),
      );
      final resourceIdentities = _businessRuleResourceCatalog(definition);
      final readReferences = _businessRuleReadReferences(definition);
      final setOperations = definition.operations
          .whereType<BusinessRuleSetFieldOperation>()
          .toList(growable: false);
      final targetAliases = setOperations
          .map((operation) => operation.target.recordAlias)
          .toSet();
      final bindingKeys = resourceIdentities.keys.toSet();
      final seenTargets = <String>{};
      final recordIdPattern = RegExp(r'^[A-Za-z0-9][A-Za-z0-9_.:-]{0,127}$');
      for (final invocation in invocations) {
        if (invocation.recordsByAlias.keys.toSet().length !=
                bindingKeys.length ||
            !invocation.recordsByAlias.keys.toSet().containsAll(bindingKeys)) {
          throw const ContractError(
            'INVALID_BUSINESS_RULE_BINDINGS',
            'Each invocation must bind every rule alias exactly once.',
          );
        }
        final seenInInvocation = <String>{};
        for (final entry in invocation.recordsByAlias.entries) {
          final identity = resourceIdentities[entry.key];
          final binding = entry.value;
          if (identity == null ||
              binding.moduleId != identity.moduleId ||
              binding.docTypeName != identity.docTypeName ||
              !recordIdPattern.hasMatch(binding.recordId) ||
              binding.expectedRevision < 1) {
            throw const ContractError(
              'INVALID_BUSINESS_RULE_BINDINGS',
              'A rule record binding is invalid.',
            );
          }
          final physicalId = canonicalJson({
            'organizationId': request.scope.organizationId,
            'companyId': request.scope.companyId,
            'branchId': request.scope.branchId,
            'moduleId': binding.moduleId,
            'docTypeName': binding.docTypeName,
            'recordId': binding.recordId,
          });
          if (!seenInInvocation.add(physicalId)) {
            throw const ContractError(
              'DUPLICATE_BUSINESS_RULE_BINDING',
              'Two aliases in one invocation cannot bind the same record.',
            );
          }
          if (targetAliases.contains(entry.key) &&
              !seenTargets.add(physicalId)) {
            throw const ContractError(
              'DUPLICATE_BUSINESS_RULE_TARGET',
              'A physical record can be targeted only once per batch.',
            );
          }
        }
      }

      await _captureAuthorizationDenial(
        () => _identity.requireLocalPermission('platform.records.read'),
        correlationId: _identityIds.newLocalIdentityId(),
        targetId: null,
      );
      if (setOperations.isNotEmpty) {
        await _captureAuthorizationDenial(
          () => _identity.requireLocalPermission('platform.records.update'),
          correlationId: _identityIds.newLocalIdentityId(),
          targetId: null,
        );
      }

      final report = await _transactions.runRetryingWrite((transaction) async {
        // The transaction boundary may rerun this callback after a retryable
        // conflict. Keep the invocation result ledger to the active attempt.
        completed.clear();

        Future<void> requireBusinessRulePermission(String permission) async {
          try {
            await _identity.requireLocalPermissionWithin(
              transaction,
              permission,
            );
          } on Object catch (error) {
            final reason = localAuditDenialReason(error);
            if (reason != null) {
              deferredAuditDenials.add(
                _LocalAuditDenial(
                  action: 'authorization.denied',
                  targetKind: 'record',
                  targetId: null,
                  reasonCode: reason,
                  correlationId: _identityIds.newLocalIdentityId(),
                ),
              );
            }
            rethrow;
          }
        }

        final scopedRepository = LocalRecordRepository(
          transactions: _LocalTransactionView(_transactions, transaction),
          identity: _LocalTransactionAuthorizationView(_identity, transaction),
          identityIds: _identityIds,
          schema: _schema,
          permissions: _permissions,
          fieldPermissions: fieldPermissions,
          enforceLocalIdentity: _enforceLocalIdentity,
          numbering: _numbering,
          clock: _clock,
          auditEvents: auditEvents == null
              ? null
              : _LocalTransactionAuditView(
                  auditEvents!,
                  deferredAuditDenials,
                  redactDeniedTarget: true,
                ),
          revisionHistory: revisionHistory,
          sharedOperationPolicy: sharedOperationPolicy,
          lifecycleOutbox: lifecycleOutbox,
          lifecycleBindings: lifecycleBindings,
          lifecycleMutationContext: lifecycleMutationContext,
          beforeCommitLifecycleHandler: _beforeCommitLifecycleHandler,
          dataMappingLiveSourceRefresh: _dataMappingLiveSourceRefresh,
        );
        await requireBusinessRulePermission('platform.records.read');
        if (setOperations.isNotEmpty) {
          await requireBusinessRulePermission('platform.records.update');
        }
        final schemas = <String, DocTypeDefinition>{};
        final resources = <BusinessRuleResourceDefinition>[];
        for (final entry in resourceIdentities.entries) {
          final metadata = await _schema.loadActiveDocType(
            transaction,
            entry.value.moduleId,
            entry.value.docTypeName,
          );
          final schema = DocTypeDefinition.fromJson(metadata);
          schemas[entry.key] = schema;
          resources.add(
            BusinessRuleResourceDefinition.fromDocType(
              recordAlias: entry.key,
              moduleId: entry.value.moduleId,
              definition: schema,
            ),
          );
        }
        final plan = BusinessRuleValidator(resources).validate(definition);
        // Resolve the rule's permission against its active update declaration.
        for (final operation in setOperations) {
          final target = schemas[operation.target.recordAlias]!;
          if (target.moduleId != operation.target.moduleId ||
              target.name != operation.target.docTypeName ||
              target.permissions['update'] != operation.permission) {
            throw const ExtensionStoreException(
              'LOCAL_PERMISSION_DENIED',
              'The declared rule update permission is unavailable.',
            );
          }
          await _requireConditionActionPermission(
            transaction,
            operation.permission,
            deferredAuditDenials,
            declaration: (
              moduleId: target.moduleId,
              docTypeName: target.name,
              operation: 'update',
            ),
          );
        }
        final readFieldsByAlias = <String, Set<String>>{
          for (final alias in resourceIdentities.keys) alias: <String>{},
        };
        for (final reference in readReferences) {
          readFieldsByAlias[reference.recordAlias]!.add(reference.fieldName);
        }

        for (var index = 0; index < invocations.length; index++) {
          final invocation = invocations[index];
          final deferredDenialCountBeforeInvocation =
              deferredAuditDenials.length;
          try {
            final recordsByAlias = <String, LocalExtensionRecord>{};
            final snapshotsByAlias = <String, Map<String, dynamic>>{};
            for (final alias in resourceIdentities.keys) {
              final binding = invocation.recordsByAlias[alias]!;
              final record = await scopedRepository.getRecord(
                moduleId: binding.moduleId,
                docTypeName: binding.docTypeName,
                recordId: binding.recordId,
                scope: request.scope,
              );
              if (record == null) {
                throw const ExtensionStoreException(
                  'LOCAL_RECORD_PERMISSION_DENIED',
                  'A bound record is unavailable in the current scope.',
                );
              }
              if (record.revision != binding.expectedRevision) {
                throw const ExtensionStoreException(
                  'REVISION_CONFLICT',
                  'A bound record revision changed before rule evaluation.',
                );
              }
              for (final fieldName in readFieldsByAlias[alias]!) {
                final field = schemas[alias]!.fields
                    .where((candidate) => candidate.name == fieldName)
                    .firstOrNull;
                if (field == null ||
                    !_enforceLocalIdentity && field.readPermission != null ||
                    (record.readableFields != null &&
                        !record.readableFields!.contains(fieldName)) ||
                    !await _allowsField(
                      transaction,
                      moduleId: binding.moduleId,
                      docTypeName: binding.docTypeName,
                      fieldPath: fieldName,
                      operation: 'read',
                    ) ||
                    !record.values.containsKey(fieldName)) {
                  throw const ExtensionStoreException(
                    'LOCAL_FIELD_PERMISSION_DENIED',
                    'A referenced field is not readable for this record.',
                  );
                }
              }
              recordsByAlias[alias] = record;
              snapshotsByAlias[alias] = Map<String, dynamic>.of(record.values);
            }

            // A write-only target does not require reading its prior value.
            // The interpreter only needs the key to validate a target's
            // presence; null keeps an unreadable value out of the snapshot.
            for (final operation in setOperations) {
              final alias = operation.target.recordAlias;
              snapshotsByAlias[alias]!.putIfAbsent(
                operation.target.fieldName,
                () => null,
              );
            }
            final evaluation = const LocalBusinessRuleInterpreter().evaluate(
              plan,
              snapshotsByAlias,
            );
            if (!evaluation.conditionMatched) {
              completed.add(
                LocalBusinessRuleInvocationResult(
                  index: index,
                  status: 'CONDITION_FALSE',
                ),
              );
              continue;
            }
            var changedRecords = 0;
            for (final entry in evaluation.patchesByAlias.entries) {
              if (entry.value.isEmpty) continue;
              final binding = invocation.recordsByAlias[entry.key]!;
              final updated = await scopedRepository.updateRecord(
                moduleId: binding.moduleId,
                docTypeName: binding.docTypeName,
                recordId: binding.recordId,
                scope: request.scope,
                expectedRevision: binding.expectedRevision,
                values: Map<String, dynamic>.of(entry.value),
              );
              if (updated.revision != binding.expectedRevision) {
                changedRecords++;
              }
            }
            completed.add(
              LocalBusinessRuleInvocationResult(
                index: index,
                status: 'SUCCEEDED',
                changedRecords: changedRecords,
              ),
            );
          } on Object catch (error) {
            final reason = localAuditDenialReason(error);
            if (reason != null &&
                deferredAuditDenials.length ==
                    deferredDenialCountBeforeInvocation) {
              deferredAuditDenials.add(
                _LocalAuditDenial(
                  action: 'authorization.denied',
                  targetKind: 'record',
                  targetId: null,
                  reasonCode: reason,
                  correlationId: _identityIds.newLocalIdentityId(),
                ),
              );
            }
            throw _LocalBusinessRuleBatchAbort(
              _businessRuleFailureReport(
                attempted: attempted,
                failedIndex: index,
                errorCode: _businessRuleErrorCode(error),
                completed: completed,
              ),
            );
          }
        }
        return LocalBusinessRuleBatchReport(
          attempted: attempted,
          succeeded: completed.where((row) => row.status == 'SUCCEEDED').length,
          skipped: completed
              .where((row) => row.status == 'CONDITION_FALSE')
              .length,
          failed: 0,
          committed: true,
          rows: List.unmodifiable(completed),
        );
      });
      await _persistDeferredAuditDenials(auditEvents, deferredAuditDenials);
      return report;
    } on _LocalBusinessRuleBatchAbort catch (abort) {
      await _persistDeferredAuditDenials(auditEvents, deferredAuditDenials);
      return abort.report;
    } on Object catch (error) {
      await _persistDeferredAuditDenials(auditEvents, deferredAuditDenials);
      return _businessRuleFailureReport(
        attempted: attempted,
        failedIndex: 0,
        errorCode: _businessRuleErrorCode(error),
        completed: completed,
      );
    }
  }

  Future<void> _requireConditionActionPermission(
    DatabaseExecutor transaction,
    String permission,
    List<_LocalAuditDenial> denials, {
    ({String moduleId, String docTypeName, String operation})? declaration,
  }) async {
    try {
      if (declaration == null) {
        await _identity.requireLocalPermissionWithin(transaction, permission);
      } else {
        final identity = _identity;
        if (identity is LocalIdentityRepository) {
          await identity.requireLocalDeclaredExtensionPermission(
            moduleId: declaration.moduleId,
            docTypeName: declaration.docTypeName,
            operation: declaration.operation,
            permission: permission,
            executor: transaction,
          );
        } else if (identity is _LocalTransactionAuthorizationView) {
          await identity.requireDeclaredExtensionPermission(
            executor: transaction,
            moduleId: declaration.moduleId,
            docTypeName: declaration.docTypeName,
            operation: declaration.operation,
            permission: permission,
          );
        } else {
          throw const ExtensionStoreException(
            'LOCAL_PERMISSION_DENIED',
            'The local extension authorization provider is unavailable.',
          );
        }
      }
    } on Object catch (error) {
      final reason = localAuditDenialReason(error);
      if (reason != null) {
        denials.add(
          _LocalAuditDenial(
            action: 'authorization.denied',
            targetKind: 'record',
            targetId: null,
            reasonCode: reason,
            correlationId: _identityIds.newLocalIdentityId(),
          ),
        );
      }
      rethrow;
    }
  }

  /// Executes one after-commit S073 automation inside the dispatcher’s active
  /// transaction. This deliberately does not call the public manual runner,
  /// which owns a separate retryable transaction.
  @override
  Future<void> executeLocalLifecycleConditionActionWithin(
    Transaction transaction, {
    required LocalLifecycleOutboxDelivery delivery,
    required LocalLifecycleActiveAutomation automation,
    required LocalLifecycleAuthorizedExecution authorization,
    required AutomaticActionIdempotencyKey idempotencyKey,
  }) => _executeLifecycleConditionActionWithin(
    transaction,
    event: delivery.event,
    workspaceId: delivery.workspaceId,
    triggerId: delivery.key.triggerId,
    phase: LocalLifecycleEventPhase.afterCommit,
    ancestry: delivery.chain.triggerIds,
    automation: automation,
    authorization: authorization,
    idempotencyKey: idempotencyKey,
  );

  @override
  Future<void> executeLocalLifecycleBeforeCommitConditionActionWithin(
    Transaction transaction,
    LocalLifecycleBeforeCommitRequest request, {
    required LocalLifecycleActiveAutomation automation,
    required LocalLifecycleAuthorizedExecution authorization,
    required AutomaticActionIdempotencyKey idempotencyKey,
  }) => _executeLifecycleConditionActionWithin(
    transaction,
    event: request.event,
    workspaceId: request.workspaceId,
    triggerId: idempotencyKey.triggerId,
    phase: LocalLifecycleEventPhase.beforeCommit,
    ancestry: request.ancestry.triggerIds,
    automation: automation,
    authorization: authorization,
    idempotencyKey: idempotencyKey,
  );

  Future<void> _executeLifecycleConditionActionWithin(
    Transaction transaction, {
    required LocalLifecycleEventEnvelope event,
    required String workspaceId,
    required String triggerId,
    required LocalLifecycleEventPhase phase,
    required Iterable<String> ancestry,
    required LocalLifecycleActiveAutomation automation,
    required LocalLifecycleAuthorizedExecution authorization,
    required AutomaticActionIdempotencyKey idempotencyKey,
  }) async {
    _transactions.ensureOpen();
    final graphRepository = conditionActions;
    if (graphRepository == null) {
      throw const ExtensionStoreException(
        'CONDITION_ACTION_UNAVAILABLE',
        'Local condition/action storage is unavailable.',
      );
    }
    final session = _identity.authenticatedLocalSession;
    final definition = automation.definition;
    final target = event.target;
    if (session == null ||
        session.userId != event.actorUserId ||
        session.userId != authorization.actorUserId ||
        session.workspaceId != workspaceId ||
        session.workspaceId != authorization.workspaceId ||
        definition.phase != phase ||
        definition.eventKind != event.kind ||
        definition.triggerId != triggerId ||
        !definition.enabled ||
        definition.graph != automation.approvedGraph ||
        idempotencyKey.logicalEventId != event.logicalEventId ||
        idempotencyKey.triggerId != triggerId ||
        idempotencyKey.automationId != definition.id ||
        idempotencyKey.automationVersion != definition.version ||
        idempotencyKey.graph != definition.graph ||
        automation.moduleId != target.moduleId ||
        automation.docTypeName != target.docTypeName ||
        !_sameRecordScope(automation.scope, authorization.scope) ||
        !_recordScopeMatchesTarget(authorization.scope, target)) {
      throw const ExtensionStoreException(
        'AUTOMATION_BINDING_MISMATCH',
        'The lifecycle automation is not active for this actor and target.',
      );
    }
    late final ValidatedAutomaticAction validatedAutomation;
    try {
      validatedAutomation = AutomaticActionValidator().validate(
        definition,
        approvedGraph: automation.approvedGraph,
      );
    } on ContractError {
      throw const ExtensionStoreException(
        'INVALID_AUTOMATION',
        'The lifecycle automation binding is invalid.',
      );
    }
    if (validatedAutomation.keyFor(event: event, phase: phase) !=
        idempotencyKey) {
      throw const ExtensionStoreException(
        'AUTOMATION_BINDING_MISMATCH',
        'The lifecycle idempotency key does not match its current binding.',
      );
    }

    final denials = <_LocalAuditDenial>[];
    await _requireConditionActionPermission(
      transaction,
      'platform.records.read',
      denials,
    );
    if (!identical(session, _identity.authenticatedLocalSession)) {
      throw const ExtensionStoreException(
        'LOCAL_SESSION_CHANGED',
        'The authenticated local session changed during execution.',
      );
    }

    final activeGraphRow = await graphRepository.loadActiveGraph(
      transaction,
      workspaceId: session.workspaceId,
      moduleId: target.moduleId,
      docTypeName: target.docTypeName,
      graphId: definition.graph.id,
    );
    if (activeGraphRow == null ||
        activeGraphRow['graph_version'] != definition.graph.version ||
        activeGraphRow['graph_version'] != automation.approvedGraph.version) {
      throw const ExtensionStoreException(
        'ACTIVE_CONDITION_ACTION_GRAPH_UNAVAILABLE',
        'The approved S072 graph revision is no longer active.',
      );
    }
    final graph = ConditionActionGraph.fromJson(
      Map<String, dynamic>.from(
        jsonDecode(activeGraphRow['graph_json']! as String) as Map,
      ),
    );
    if (canonicalJson(graph.toJson()) !=
        canonicalJson(automation.graph.toJson())) {
      throw const ExtensionStoreException(
        'ACTIVE_CONDITION_ACTION_GRAPH_STALE',
        'The resolved automation graph differs from the active S072 revision.',
      );
    }
    final resourceIdentities = _conditionActionResourceCatalog(graph);
    final targetAliases = resourceIdentities.entries
        .where(
          (entry) =>
              entry.value.moduleId == target.moduleId &&
              entry.value.docTypeName == target.docTypeName,
        )
        .toList(growable: false);
    if (resourceIdentities.length != 1 || targetAliases.length != 1) {
      throw const ExtensionStoreException(
        'AMBIGUOUS_CONDITION_ACTION_EVENT_BINDING',
        'An automatic graph must bind exactly one unambiguous event target alias.',
      );
    }
    final targetAlias = targetAliases.single.key;
    if (automation.moduleId != target.moduleId ||
        automation.docTypeName != target.docTypeName ||
        graph.nodes.whereType<ConditionActionPerformNode>().any(
          (node) => node.action is ConditionActionShowMessage,
        )) {
      throw const ExtensionStoreException(
        'AUTOMATIC_ACTION_CAPABILITY_DENIED',
        'The automatic graph targets an unsupported capability.',
      );
    }

    final bundleFingerprints = <String, String>{};
    final schemaFingerprints = <String, String>{};
    final resources = <BusinessRuleResourceDefinition>[];
    final definitionsByAlias = <String, DocTypeDefinition>{};
    for (final moduleId
        in resourceIdentities.values
            .map((identity) => identity.moduleId)
            .toSet()
            .toList()
          ..sort()) {
      final installed = await _requireInstalledConditionActionBundle(
        transaction,
        moduleId,
      );
      bundleFingerprints[moduleId] = _sha256Canonical(
        installed.bundle.toJson(),
      );
    }
    for (final entry in resourceIdentities.entries) {
      final metadata = await _schema.loadActiveDocType(
        transaction,
        entry.value.moduleId,
        entry.value.docTypeName,
      );
      final docType = DocTypeDefinition.fromJson(metadata);
      final installed = await _requireInstalledConditionActionBundle(
        transaction,
        entry.value.moduleId,
      );
      if (!installed.bundle.docTypes.any(
        (candidate) => candidate.name == entry.value.docTypeName,
      )) {
        throw const ExtensionStoreException(
          'CONDITION_ACTION_DOCTYPE_NOT_INSTALLED',
          'The graph target is not part of its active installed package.',
        );
      }
      definitionsByAlias[entry.key] = docType;
      resources.add(
        BusinessRuleResourceDefinition.fromDocType(
          recordAlias: entry.key,
          moduleId: entry.value.moduleId,
          definition: docType,
        ),
      );
      schemaFingerprints[entry.key] = _sha256Canonical(metadata);
    }
    if (_sha256Canonical(bundleFingerprints) !=
            activeGraphRow['bundle_fingerprint'] ||
        _sha256Canonical(schemaFingerprints) !=
            activeGraphRow['schema_fingerprint']) {
      throw const ExtensionStoreException(
        'ACTIVE_CONDITION_ACTION_GRAPH_STALE',
        'The installed package or effective schema changed after activation.',
      );
    }
    final validatedGraph = ConditionActionGraphValidator(
      resources,
    ).validate(graph);
    _validateConditionActionPermissions(graph, definitionsByAlias, _schema);
    _validateConditionActionMessageKeys(graph);
    _rejectLaterCreatedAliasUse(graph);

    final writePermissions = <(String, String)>{};
    var canCreate = false;
    var canUpdate = false;
    for (final node in graph.nodes.whereType<ConditionActionPerformNode>()) {
      switch (node.action) {
        case ConditionActionSetField(:final permission):
          canUpdate = true;
          writePermissions.add(('update', permission));
        case ConditionActionCreateRecord(:final permission):
          canCreate = true;
          writePermissions.add(('create', permission));
        case ConditionActionUpdateRecord(:final permission):
          canUpdate = true;
          writePermissions.add(('update', permission));
        case ConditionActionShowMessage():
          throw const ExtensionStoreException(
            'AUTOMATIC_ACTION_CAPABILITY_DENIED',
            'Automatic event actions cannot display messages.',
          );
      }
    }
    if (canUpdate) {
      await _requireConditionActionPermission(
        transaction,
        'platform.records.update',
        denials,
      );
    }
    if (canCreate) {
      await _requireConditionActionPermission(
        transaction,
        'platform.records.create',
        denials,
      );
    }
    for (final (operation, permission) in writePermissions) {
      await _requireConditionActionPermission(
        transaction,
        permission,
        denials,
        declaration: (
          moduleId: target.moduleId,
          docTypeName: target.docTypeName,
          operation: operation,
        ),
      );
    }

    final readFields = _conditionActionReadFields(graph);
    final updateFields = _conditionActionUpdateFields(graph);
    final targetDefinition = definitionsByAlias[targetAlias]!;
    final scopedRepository = LocalRecordRepository(
      transactions: _LocalTransactionView(_transactions, transaction),
      identity: _LocalTransactionAuthorizationView(_identity, transaction),
      identityIds: _identityIds,
      schema: _schema,
      permissions: _permissions,
      fieldPermissions: fieldPermissions,
      enforceLocalIdentity: _enforceLocalIdentity,
      numbering: _numbering,
      clock: _clock,
      auditEvents: auditEvents == null
          ? null
          : _LocalTransactionAuditView(
              auditEvents!,
              denials,
              redactDeniedTarget: true,
            ),
      revisionHistory: revisionHistory,
      sharedOperationPolicy: sharedOperationPolicy,
      conditionActions: conditionActions,
      lifecycleOutbox: lifecycleOutbox,
      lifecycleBindings: lifecycleBindings,
      lifecycleMutationContext: LocalLifecycleMutationContext.fromAncestry(
        ancestry,
        triggerId: triggerId,
      ),
      beforeCommitLifecycleHandler: _beforeCommitLifecycleHandler,
      dataMappingLiveSourceRefresh: _dataMappingLiveSourceRefresh,
    );
    final targetRecord = await scopedRepository.getRecord(
      moduleId: target.moduleId,
      docTypeName: target.docTypeName,
      recordId: target.recordId,
      scope: authorization.scope,
    );
    if (targetRecord == null || targetRecord.revision < 1) {
      throw const ExtensionStoreException(
        'AUTOMATION_EVENT_TARGET_UNAVAILABLE',
        'The lifecycle target is unavailable under current permissions.',
      );
    }
    final updateFieldNames = updateFields[targetAlias] ?? const <String>{};
    if (updateFieldNames.isNotEmpty) {
      await scopedRepository._requireRowAccess(
        transaction,
        moduleId: target.moduleId,
        docTypeName: target.docTypeName,
        operation: 'update',
        values: targetRecord.values,
      );
    }
    Future<void> requireGraphUpdateFields() async {
      if (updateFieldNames.isNotEmpty) {
        await scopedRepository._requireSuppliedFieldRights(
          transaction,
          targetDefinition,
          {for (final field in updateFieldNames) field: null},
          operation: 'update',
          moduleId: target.moduleId,
          docTypeName: target.docTypeName,
        );
      }
    }

    final isAfterCommit = phase == LocalLifecycleEventPhase.afterCommit;
    if (!isAfterCommit) await requireGraphUpdateFields();

    Future<void> recheckBeforeReturning() async {
      if (isAfterCommit) await requireGraphUpdateFields();
      if (!identical(session, _identity.authenticatedLocalSession)) {
        throw const ExtensionStoreException(
          'LOCAL_SESSION_CHANGED',
          'The authenticated local session changed during execution.',
        );
      }
    }

    final snapshots = <String, Map<String, Object?>>{};
    final selected = <String, Object?>{};
    for (final fieldName in readFields[targetAlias] ?? const <String>{}) {
      final field = targetDefinition.fields
          .where((candidate) => candidate.name == fieldName)
          .firstOrNull;
      if (field == null) {
        throw const ExtensionStoreException(
          'LOCAL_FIELD_PERMISSION_DENIED',
          'The automatic graph references an unavailable field.',
        );
      }
      if (field.readPermission != null) {
        await _requireConditionActionPermission(
          transaction,
          field.readPermission!,
          denials,
        );
      }
      if ((targetRecord.readableFields != null &&
              !targetRecord.readableFields!.contains(fieldName)) ||
          !await scopedRepository._allowsField(
            transaction,
            moduleId: target.moduleId,
            docTypeName: target.docTypeName,
            fieldPath: fieldName,
            operation: 'read',
          ) ||
          !targetRecord.values.containsKey(fieldName)) {
        throw const ExtensionStoreException(
          'LOCAL_FIELD_PERMISSION_DENIED',
          'The automatic graph references an unreadable field.',
        );
      }
      selected[fieldName] = targetRecord.values[fieldName];
    }
    snapshots[targetAlias] = Map.unmodifiable(selected);

    final invocation = LocalBusinessRuleInvocation(
      recordsByAlias: {
        targetAlias: LocalBusinessRuleRecordBinding(
          moduleId: target.moduleId,
          docTypeName: target.docTypeName,
          recordId: target.recordId,
          expectedRevision: targetRecord.revision,
        ),
      },
    );
    final executionIdentity = LocalLifecycleActionReceiptIdentity.fromKey(
      idempotencyKey,
    );
    final runRequest = LocalConditionActionRunRequest(
      moduleId: target.moduleId,
      docTypeName: target.docTypeName,
      graphId: definition.graph.id,
      graphVersion: definition.graph.version,
      executionId: executionIdentity.executionId,
      scope: authorization.scope,
      invocations: [invocation],
    );
    _validateConditionActionBindings(
      runRequest,
      invocation,
      resourceIdentities,
    );
    final requestHash = _sha256Canonical({
      'workspaceId': session.workspaceId,
      'userId': session.userId,
      'key': idempotencyKey.toJson(),
      'graph': graph.toJson(),
      'target': event.target.toJson(),
      'scope': {
        'organizationId': authorization.scope.organizationId,
        'companyId': authorization.scope.companyId,
        'branchId': authorization.scope.branchId,
      },
    });
    final priorReceipt = await graphRepository.findReceipt(
      transaction,
      workspaceId: session.workspaceId,
      userId: session.userId,
      moduleId: target.moduleId,
      docTypeName: target.docTypeName,
      graphId: definition.graph.id,
      graphVersion: definition.graph.version,
      executionId: executionIdentity.executionId,
    );
    if (priorReceipt != null) {
      if (priorReceipt['request_hash'] != requestHash ||
          priorReceipt['receipt_id'] != executionIdentity.receiptId) {
        throw const ExtensionStoreException(
          'IDEMPOTENCY_KEY_CONFLICT',
          'The lifecycle event key is already bound to different work.',
        );
      }
      final priorReport = LocalConditionActionRunReport.fromJson(
        jsonDecode(priorReceipt['result_json']! as String),
      );
      if (!priorReport.committed ||
          priorReport.receiptId != executionIdentity.receiptId ||
          priorReport.failed != 0 ||
          priorReport.rows.length != 1) {
        throw const ExtensionStoreException(
          'INVALID_CONDITION_ACTION_RECEIPT',
          'The stored lifecycle execution receipt is invalid.',
        );
      }
      await recheckBeforeReturning();
      return;
    }

    final evaluation = ConditionActionGraphEvaluator(
      resources,
    ).evaluate(graph: validatedGraph.graph, snapshotsByAlias: snapshots);
    final latestRevision = <String, int>{targetAlias: targetRecord.revision};
    final effects = <LocalConditionActionEffectResult>[];
    var changedRecords = 0;
    for (final actionNode in evaluation.actionNodes) {
      final action = actionNode.action;
      switch (action) {
        case ConditionActionSetField(:final target, :final value):
          final binding = invocation.recordsByAlias[target.recordAlias]!;
          final patch = _evaluateConditionActionAssignments(
            resources,
            snapshots,
            target.recordAlias,
            target.moduleId,
            target.docTypeName,
            [ConditionActionAssignment(field: target, value: value)],
            action.permission,
          );
          final updated = await scopedRepository.updateRecord(
            moduleId: binding.moduleId,
            docTypeName: binding.docTypeName,
            recordId: binding.recordId,
            scope: authorization.scope,
            expectedRevision: latestRevision[target.recordAlias]!,
            values: patch,
          );
          if (updated.revision != latestRevision[target.recordAlias]) {
            changedRecords++;
          }
          latestRevision[target.recordAlias] = updated.revision;
          effects.add(
            LocalConditionActionEffectResult(
              actionNodeId: actionNode.id,
              kind: 'setField',
              targetAlias: target.recordAlias,
              recordId: updated.recordId,
              revision: updated.revision,
            ),
          );
        case ConditionActionCreateRecord(:final target, :final assignments):
          final patch = _evaluateConditionActionAssignments(
            resources,
            snapshots,
            target.recordAlias,
            target.moduleId,
            target.docTypeName,
            assignments,
            action.permission,
          );
          final created = await scopedRepository.createRecord(
            moduleId: target.moduleId,
            docTypeName: target.docTypeName,
            scope: authorization.scope,
            values: patch,
            recordId: _identityIds.newLocalIdentityId(),
          );
          changedRecords++;
          effects.add(
            LocalConditionActionEffectResult(
              actionNodeId: actionNode.id,
              kind: 'createRecord',
              targetAlias: target.recordAlias,
              recordId: created.recordId,
              revision: created.revision,
            ),
          );
        case ConditionActionUpdateRecord(
          :final target,
          :final recordId,
          :final assignments,
        ):
          if (target.recordAlias != targetAlias ||
              recordId is! BusinessRuleFieldExpression ||
              recordId.reference.recordAlias != targetAlias ||
              recordId.reference.moduleId != target.moduleId ||
              recordId.reference.docTypeName != target.docTypeName ||
              snapshots[targetAlias]?[recordId.reference.fieldName] !=
                  targetRecord.recordId) {
            throw const ExtensionStoreException(
              'CONDITION_ACTION_UPDATE_TARGET_MISMATCH',
              'The automatic update target does not match its event binding.',
            );
          }
          final patch = _evaluateConditionActionAssignments(
            resources,
            snapshots,
            target.recordAlias,
            target.moduleId,
            target.docTypeName,
            assignments,
            action.permission,
          );
          final updated = await scopedRepository.updateRecord(
            moduleId: target.moduleId,
            docTypeName: target.docTypeName,
            recordId: targetRecord.recordId,
            scope: authorization.scope,
            expectedRevision: latestRevision[targetAlias]!,
            values: patch,
          );
          if (updated.revision != latestRevision[targetAlias]) {
            changedRecords++;
          }
          latestRevision[targetAlias] = updated.revision;
          effects.add(
            LocalConditionActionEffectResult(
              actionNodeId: actionNode.id,
              kind: 'updateRecord',
              targetAlias: target.recordAlias,
              recordId: updated.recordId,
              revision: updated.revision,
            ),
          );
        case ConditionActionShowMessage():
          throw const ExtensionStoreException(
            'AUTOMATIC_ACTION_CAPABILITY_DENIED',
            'Automatic event actions cannot display messages.',
          );
      }
    }
    // Each executed mutation enforces S043 on its own patch. After-commit
    // delivery also checks every potential write before publishing a receipt.
    // Both checks use the delivery transaction, so a denial rolls back effects.
    await recheckBeforeReturning();
    final succeeded = evaluation.actionNodes.isNotEmpty;
    final report = LocalConditionActionRunReport(
      receiptId: executionIdentity.receiptId,
      attempted: 1,
      succeeded: succeeded ? 1 : 0,
      skipped: succeeded ? 0 : 1,
      failed: 0,
      committed: true,
      replayed: false,
      rows: [
        LocalConditionActionInvocationResult(
          index: 0,
          status: succeeded ? 'SUCCEEDED' : 'NO_ACTIONS',
          changedRecords: changedRecords,
          effects: effects,
        ),
      ],
    );
    await graphRepository.insertReceipt(
      transaction,
      receiptId: executionIdentity.receiptId,
      workspaceId: session.workspaceId,
      userId: session.userId,
      moduleId: target.moduleId,
      docTypeName: target.docTypeName,
      graphId: definition.graph.id,
      graphVersion: definition.graph.version,
      executionId: executionIdentity.executionId,
      requestHash: requestHash,
      resultJson: canonicalJson(report.toJson()),
      createdAtUtc: _clock().toUtc().toIso8601String(),
    );
  }

  @override
  Future<void> activateLocalConditionActionGraph({
    required LocalConditionActionActivationRequest request,
  }) async {
    _transactions.ensureOpen();
    final repository = conditionActions;
    if (repository == null) {
      throw const ExtensionStoreException(
        'CONDITION_ACTION_UNAVAILABLE',
        'Local condition/action storage is unavailable.',
      );
    }
    request.validate();
    final session = _identity.authenticatedLocalSession;
    if (session == null) {
      throw const ExtensionStoreException(
        'LOCAL_IDENTITY_REQUIRED',
        'Sign in to activate a local condition/action graph.',
      );
    }
    final denials = <_LocalAuditDenial>[];
    try {
      await _transactions.runRetryingWrite((transaction) async {
        await _requireConditionActionPermission(
          transaction,
          'platform.extensions.manage',
          denials,
        );
        if (!identical(session, _identity.authenticatedLocalSession)) {
          throw const ExtensionStoreException(
            'LOCAL_SESSION_CHANGED',
            'The authenticated local session changed during activation.',
          );
        }
        final resourceIdentities = _conditionActionResourceCatalog(
          request.graph,
        );
        if (!resourceIdentities.values.any(
          (identity) =>
              identity.moduleId == request.moduleId &&
              identity.docTypeName == request.docTypeName,
        )) {
          throw const ExtensionStoreException(
            'INVALID_CONDITION_ACTION_IDENTITY',
            'The graph owner DocType is not one of its declared resources.',
          );
        }
        final resources = <BusinessRuleResourceDefinition>[];
        final definitionsByAlias = <String, DocTypeDefinition>{};
        final schemaFingerprints = <String, String>{};
        final bundleFingerprints = <String, String>{};
        for (final moduleId
            in resourceIdentities.values
                .map((identity) => identity.moduleId)
                .toSet()
                .toList()
              ..sort()) {
          final installed = await _requireInstalledConditionActionBundle(
            transaction,
            moduleId,
          );
          bundleFingerprints[moduleId] = _sha256Canonical(
            installed.bundle.toJson(),
          );
        }
        for (final entry in resourceIdentities.entries) {
          final metadata = await _schema.loadActiveDocType(
            transaction,
            entry.value.moduleId,
            entry.value.docTypeName,
          );
          final definition = DocTypeDefinition.fromJson(metadata);
          definitionsByAlias[entry.key] = definition;
          final installedBundle = await _requireInstalledConditionActionBundle(
            transaction,
            entry.value.moduleId,
          );
          if (!installedBundle.bundle.docTypes.any(
            (candidate) => candidate.name == entry.value.docTypeName,
          )) {
            throw const ExtensionStoreException(
              'CONDITION_ACTION_DOCTYPE_NOT_INSTALLED',
              'The resource DocType is not declared by its installed package.',
            );
          }
          resources.add(
            BusinessRuleResourceDefinition.fromDocType(
              recordAlias: entry.key,
              moduleId: entry.value.moduleId,
              definition: definition,
            ),
          );
          schemaFingerprints[entry.key] = _sha256Canonical(metadata);
        }
        ConditionActionGraphValidator(resources).validate(request.graph);
        _validateConditionActionPermissions(
          request.graph,
          definitionsByAlias,
          _schema,
        );
        _validateConditionActionMessageKeys(request.graph);
        _rejectLaterCreatedAliasUse(request.graph);
        final bundleFingerprint = _sha256Canonical(bundleFingerprints);
        final schemaFingerprint = _sha256Canonical(schemaFingerprints);
        final bindings = lifecycleBindings;
        if (bindings == null) {
          throw const ExtensionStoreException(
            'LIFECYCLE_AUTOMATION_UNAVAILABLE',
            'Local lifecycle binding storage is unavailable.',
          );
        }
        await repository.activateGraph(
          transaction,
          workspaceId: session.workspaceId,
          moduleId: request.moduleId,
          docTypeName: request.docTypeName,
          graphId: request.graphId,
          graphVersion: request.graphVersion,
          graphJson: canonicalJson(request.graph.toJson()),
          bundleFingerprint: bundleFingerprint,
          schemaFingerprint: schemaFingerprint,
          activatedByUserId: session.userId,
          updatedAtUtc: _clock().toUtc().toIso8601String(),
        );
        await bindings.removeGraphBindingsWithin(
          transaction,
          workspaceId: session.workspaceId,
          moduleId: request.moduleId,
          docTypeName: request.docTypeName,
          graphId: request.graphId,
        );
        if (request.automaticActions.isNotEmpty) {
          final scope = request.automaticActionScope!;
          final approvedGraph = AutomaticActionGraphIdentity(
            id: request.graphId,
            version: request.graphVersion,
          );
          for (final definition in request.automaticActions) {
            await bindings.activateApprovedWithin(
              transaction,
              workspaceId: session.workspaceId,
              moduleId: request.moduleId,
              docTypeName: request.docTypeName,
              scope: scope,
              definition: definition,
              approvedGraph: approvedGraph,
              graph: request.graph,
            );
          }
        }
      });
    } on Object {
      await _persistDeferredAuditDenials(auditEvents, denials);
      rethrow;
    }
  }

  /// Executes the action graph pinned by one workflow transition using the
  /// workflow repository's already-open SQLite transaction. The graph identity
  /// is never accepted as a separate caller argument.
  @override
  Future<LocalConditionActionRunReport> executeWorkflowTransitionActionWithin(
    DatabaseExecutor transaction, {
    required WorkflowInstanceReference before,
    required WorkflowInstanceReference after,
    required WorkflowTransitionDefinition transition,
    required int expectedRecordRevision,
    required String eventId,
  }) async {
    _transactions.ensureOpen();
    _requireWorkflowTransactionAuthorizationBoundary();
    if (transaction is! Transaction) {
      throw const ExtensionStoreException(
        'WORKFLOW_TRANSACTION_UNAVAILABLE',
        'The workflow action requires the caller transaction executor.',
      );
    }
    before.validate();
    after.validate();
    final pinnedTransition = WorkflowTransitionDefinition.fromJson(
      transition.toJson(),
    );
    final scope = RecordScope(
      organizationId: before.organizationId,
      companyId: before.companyId,
      branchId: before.branchId,
    );
    scope.validate();
    final graphId = pinnedTransition.actionGraphId;
    final graphVersion = pinnedTransition.actionGraphVersion;
    if (eventId.trim().isEmpty ||
        eventId != eventId.trim() ||
        utf8.encode(eventId).length > 256 ||
        before.instanceId != after.instanceId ||
        before.workflowId != after.workflowId ||
        before.workflowVersion != after.workflowVersion ||
        before.moduleId != after.moduleId ||
        before.docTypeName != after.docTypeName ||
        before.recordId != after.recordId ||
        !_sameRecordScope(
          scope,
          RecordScope(
            organizationId: after.organizationId,
            companyId: after.companyId,
            branchId: after.branchId,
          ),
        ) ||
        before.stateId != pinnedTransition.fromStateId ||
        after.stateId != pinnedTransition.toStateId ||
        expectedRecordRevision < 1 ||
        expectedRecordRevision > 2147483647 ||
        graphId == null ||
        graphVersion == null) {
      throw const ExtensionStoreException(
        'INVALID_WORKFLOW_ACTION_CONTEXT',
        'The pinned workflow action context is unavailable.',
      );
    }
    final session = _identity.authenticatedLocalSession;
    if (session == null) {
      throw const ExtensionStoreException(
        'LOCAL_IDENTITY_REQUIRED',
        'Sign in to execute a local workflow action.',
      );
    }
    final denials = <_LocalAuditDenial>[];
    await _requireConditionActionPermission(
      transaction,
      'platform.records.read',
      denials,
    );
    if (!identical(session, _identity.authenticatedLocalSession)) {
      throw const ExtensionStoreException(
        'LOCAL_SESSION_CHANGED',
        'The authenticated local session changed during execution.',
      );
    }
    final repository = conditionActions;
    if (repository == null) {
      throw const ExtensionStoreException(
        'CONDITION_ACTION_UNAVAILABLE',
        'Local condition/action storage is unavailable.',
      );
    }
    final graphRow = await repository.loadActiveGraph(
      transaction,
      workspaceId: session.workspaceId,
      moduleId: before.moduleId,
      docTypeName: before.docTypeName,
      graphId: graphId,
    );
    if (graphRow == null || graphRow['graph_version'] != graphVersion) {
      throw const ExtensionStoreException(
        'ACTIVE_CONDITION_ACTION_GRAPH_UNAVAILABLE',
        'The workflow transition graph is not active at its pinned version.',
      );
    }
    final graphJson = graphRow['graph_json'];
    if (graphJson is! String || graphJson.isEmpty) {
      throw const ExtensionStoreException(
        'INVALID_ACTIVE_CONDITION_ACTION_GRAPH',
        'The active workflow action graph is unavailable.',
      );
    }
    final graph = ConditionActionGraph.fromJson(
      Map<String, dynamic>.from(jsonDecode(graphJson) as Map),
    );
    final resources = _conditionActionResourceCatalog(graph);
    if (resources.length != 1 ||
        resources.values.single.moduleId != before.moduleId ||
        resources.values.single.docTypeName != before.docTypeName ||
        graph.nodes.whereType<ConditionActionPerformNode>().any(
          (node) => node.action is ConditionActionShowMessage,
        )) {
      throw const ExtensionStoreException(
        'INVALID_WORKFLOW_ACTION_GRAPH',
        'The workflow action graph must target its bound record and cannot show messages.',
      );
    }
    final targetAlias = resources.keys.single;
    final request = LocalConditionActionRunRequest(
      moduleId: before.moduleId,
      docTypeName: before.docTypeName,
      graphId: graphId,
      graphVersion: graphVersion,
      executionId: _workflowConditionActionExecutionId(
        eventId: eventId,
        before: before,
        after: after,
        transition: pinnedTransition,
      ),
      scope: scope,
      invocations: [
        LocalBusinessRuleInvocation(
          recordsByAlias: {
            targetAlias: LocalBusinessRuleRecordBinding(
              moduleId: before.moduleId,
              docTypeName: before.docTypeName,
              recordId: before.recordId,
              expectedRevision: expectedRecordRevision,
            ),
          },
        ),
      ],
    );
    final scopedRepository = LocalRecordRepository(
      transactions: _LocalTransactionView(_transactions, transaction),
      identity: _LocalTransactionAuthorizationView(_identity, transaction),
      identityIds: _identityIds,
      schema: _schema,
      permissions: _permissions,
      fieldPermissions: fieldPermissions,
      enforceLocalIdentity: _enforceLocalIdentity,
      numbering: _numbering,
      clock: _clock,
      auditEvents: auditEvents == null
          ? null
          : _LocalWorkflowTransactionAuditView(auditEvents!, transaction),
      revisionHistory: revisionHistory,
      sharedOperationPolicy: sharedOperationPolicy,
      conditionActions: repository,
      lifecycleOutbox: lifecycleOutbox,
      lifecycleBindings: lifecycleBindings,
      lifecycleMutationContext: lifecycleMutationContext,
      beforeCommitLifecycleHandler: _beforeCommitLifecycleHandler,
      dataMappingLiveSourceRefresh: _dataMappingLiveSourceRefresh,
    );
    final report = await scopedRepository.runLocalConditionActionGraph(
      request: request,
    );
    if (!report.committed || report.failed != 0 || report.attempted != 1) {
      final errorCode = report.rows
          .where((row) => row.errorCode != null)
          .map((row) => row.errorCode!)
          .firstOrNull;
      throw ExtensionStoreException(
        errorCode ?? 'WORKFLOW_ACTION_FAILED',
        'The workflow action failed and must roll back its transition.',
      );
    }
    if (!report.replayed) {
      await auditEvents?.appendSuccess(
        transaction,
        action: 'workflow.action_graph.executed',
        targetKind: 'workflow',
        targetId: before.instanceId,
        correlationId: eventId,
      );
    }
    return report;
  }

  /// Validates the pinned graph's publish profile in the publisher's open
  /// transaction. The caller must already have authorized the publisher with
  /// `platform.extensions.manage`. This method checks local identity and the
  /// active graph/package/schema but does not read or authorize a record.
  @override
  Future<void> requireConditionOnlyGraphProfileWithin(
    DatabaseExecutor transaction, {
    required String graphId,
    required int graphVersion,
  }) async {
    _transactions.ensureOpen();
    if (!_enforceLocalIdentity) {
      throw const ExtensionStoreException(
        'LOCAL_IDENTITY_REQUIRED',
        'Condition profile validation requires an authenticated local workspace.',
      );
    }
    await _resolveWorkflowConditionGraphProfileWithin(
      transaction,
      graphId: graphId,
      graphVersion: graphVersion,
    );
  }

  @override
  Future<bool> evaluateLocalWorkflowConditionGraphWithin(
    DatabaseExecutor transaction,
    WorkflowInstanceReference target,
    WorkflowTransitionDefinition transition,
  ) async {
    _transactions.ensureOpen();
    _requireWorkflowTransactionAuthorizationBoundary();
    if (transaction is! Transaction) {
      throw const ExtensionStoreException(
        'WORKFLOW_TRANSACTION_UNAVAILABLE',
        'The workflow condition requires the caller transaction executor.',
      );
    }
    target.validate();
    final pinnedTransition = WorkflowTransitionDefinition.fromJson(
      transition.toJson(),
    );
    final graphId = pinnedTransition.conditionGraphId;
    final graphVersion = pinnedTransition.conditionGraphVersion;
    if (graphId == null ||
        graphVersion == null ||
        target.stateId != pinnedTransition.fromStateId) {
      throw const ExtensionStoreException(
        'INVALID_WORKFLOW_CONDITION_CONTEXT',
        'The workflow condition graph is not pinned to the current state.',
      );
    }
    final runtimeSession = _identity.authenticatedLocalSession;
    if (runtimeSession == null) {
      throw const ExtensionStoreException(
        'LOCAL_IDENTITY_REQUIRED',
        'Sign in to evaluate a local workflow condition.',
      );
    }
    final denials = <_LocalAuditDenial>[];
    await _requireConditionActionPermission(
      transaction,
      'platform.records.read',
      denials,
    );
    if (!identical(runtimeSession, _identity.authenticatedLocalSession)) {
      throw const ExtensionStoreException(
        'LOCAL_SESSION_CHANGED',
        'The authenticated local session changed during evaluation.',
      );
    }
    final profile = await _resolveWorkflowConditionGraphProfileWithin(
      transaction,
      graphId: graphId,
      graphVersion: graphVersion,
      expectedModuleId: target.moduleId,
      expectedDocTypeName: target.docTypeName,
    );
    if (!identical(runtimeSession, _identity.authenticatedLocalSession)) {
      throw const ExtensionStoreException(
        'LOCAL_SESSION_CHANGED',
        'The authenticated local session changed during evaluation.',
      );
    }
    final session = profile.session;
    final targetAlias = profile.targetAlias;
    final definition = profile.definition;
    final resources = profile.resources;
    final scope = RecordScope(
      organizationId: target.organizationId,
      companyId: target.companyId,
      branchId: target.branchId,
    )..validate();
    final scopedRepository = LocalRecordRepository(
      transactions: _LocalTransactionView(_transactions, transaction),
      identity: _LocalTransactionAuthorizationView(_identity, transaction),
      identityIds: _identityIds,
      schema: _schema,
      permissions: _permissions,
      fieldPermissions: fieldPermissions,
      enforceLocalIdentity: _enforceLocalIdentity,
      numbering: _numbering,
      clock: _clock,
      auditEvents: auditEvents == null
          ? null
          : _LocalWorkflowTransactionAuditView(auditEvents!, transaction),
      revisionHistory: revisionHistory,
      sharedOperationPolicy: sharedOperationPolicy,
      conditionActions: conditionActions,
      lifecycleOutbox: lifecycleOutbox,
      lifecycleBindings: lifecycleBindings,
      lifecycleMutationContext: lifecycleMutationContext,
      beforeCommitLifecycleHandler: _beforeCommitLifecycleHandler,
      dataMappingLiveSourceRefresh: _dataMappingLiveSourceRefresh,
    );
    final record = await scopedRepository.getRecord(
      moduleId: target.moduleId,
      docTypeName: target.docTypeName,
      recordId: target.recordId,
      scope: scope,
    );
    if (record == null) {
      throw const ExtensionStoreException(
        'LOCAL_RECORD_PERMISSION_DENIED',
        'The workflow condition target is unavailable in the current scope.',
      );
    }
    final snapshot = <String, Object?>{};
    for (final fieldName in profile.branchReadFields) {
      final field = definition.fields
          .where((candidate) => candidate.name == fieldName)
          .firstOrNull;
      if (field == null ||
          (record.readableFields != null &&
              !record.readableFields!.contains(fieldName)) ||
          !await _allowsField(
            transaction,
            moduleId: target.moduleId,
            docTypeName: target.docTypeName,
            fieldPath: fieldName,
            operation: 'read',
          ) ||
          !record.values.containsKey(fieldName)) {
        throw const ExtensionStoreException(
          'LOCAL_FIELD_PERMISSION_DENIED',
          'A workflow condition references an unreadable field.',
        );
      }
      if (field.readPermission != null) {
        await _requireConditionActionPermission(
          transaction,
          field.readPermission!,
          denials,
        );
      }
      snapshot[fieldName] = record.values[fieldName];
    }
    if (!identical(session, _identity.authenticatedLocalSession)) {
      throw const ExtensionStoreException(
        'LOCAL_SESSION_CHANGED',
        'The authenticated local session changed during evaluation.',
      );
    }
    final evaluation = ConditionActionGraphEvaluator(resources).evaluate(
      graph: profile.validatedGraph.graph,
      snapshotsByAlias: {targetAlias: snapshot},
    );
    return switch (evaluation.terminalNodeId) {
      'true' => true,
      'false' => false,
      _ => throw const ExtensionStoreException(
        'INVALID_WORKFLOW_CONDITION_RESULTS',
        'The workflow condition reached an unknown result terminal.',
      ),
    };
  }

  Future<_WorkflowConditionGraphProfile>
  _resolveWorkflowConditionGraphProfileWithin(
    DatabaseExecutor transaction, {
    required String graphId,
    required int graphVersion,
    String? expectedModuleId,
    String? expectedDocTypeName,
  }) async {
    if (transaction is! Transaction) {
      throw const ExtensionStoreException(
        'WORKFLOW_TRANSACTION_UNAVAILABLE',
        'The workflow condition requires the caller transaction executor.',
      );
    }
    if (graphId.isEmpty || graphVersion <= 0) {
      throw const ExtensionStoreException(
        'INVALID_WORKFLOW_CONDITION_CONTEXT',
        'A workflow condition graph must have a bounded pinned identity.',
      );
    }
    final session = _identity.authenticatedLocalSession;
    if (session == null) {
      throw const ExtensionStoreException(
        'LOCAL_IDENTITY_REQUIRED',
        'Sign in to evaluate a local workflow condition.',
      );
    }
    final repository = conditionActions;
    if (repository == null) {
      throw const ExtensionStoreException(
        'CONDITION_ACTION_UNAVAILABLE',
        'Local condition/action storage is unavailable.',
      );
    }
    final where = StringBuffer('workspace_id = ? AND graph_id = ?');
    final whereArgs = <Object?>[session.workspaceId, graphId];
    if (expectedModuleId != null) {
      where.write(' AND module_id = ?');
      whereArgs.add(expectedModuleId);
    }
    if (expectedDocTypeName != null) {
      where.write(' AND doctype_name = ?');
      whereArgs.add(expectedDocTypeName);
    }
    final graphRows = await transaction.query(
      localConditionActionGraphsTableName,
      where: where.toString(),
      whereArgs: whereArgs,
      limit: 2,
    );
    if (graphRows.length != 1 ||
        graphRows.single['graph_version'] != graphVersion) {
      throw const ExtensionStoreException(
        'ACTIVE_CONDITION_ACTION_GRAPH_UNAVAILABLE',
        'The pinned workflow condition graph is not active or is ambiguous.',
      );
    }
    final graphRow = Map<String, Object?>.of(graphRows.single);
    final rawGraph = graphRow['graph_json'];
    if (rawGraph is! String || rawGraph.isEmpty) {
      throw const ExtensionStoreException(
        'INVALID_ACTIVE_CONDITION_ACTION_GRAPH',
        'The pinned workflow condition graph is malformed.',
      );
    }
    final graph = ConditionActionGraph.fromJson(
      Map<String, dynamic>.from(jsonDecode(rawGraph) as Map),
    );
    if (graph.nodes.any(
      (node) =>
          node is! ConditionActionBranchNode && node is! ConditionActionEndNode,
    )) {
      throw const ExtensionStoreException(
        'WORKFLOW_CONDITION_GRAPH_HAS_ACTIONS',
        'A workflow condition graph cannot contain executable actions.',
      );
    }
    final endNodes = graph.nodes.whereType<ConditionActionEndNode>().toList();
    final resultTerminals = endNodes.map((node) => node.id).toSet();
    if (endNodes.length != 2 ||
        resultTerminals.length != 2 ||
        !resultTerminals.contains('true') ||
        !resultTerminals.contains('false')) {
      throw const ExtensionStoreException(
        'INVALID_WORKFLOW_CONDITION_RESULTS',
        'A workflow condition graph must end at exactly true or false.',
      );
    }
    final resourceIdentities = _conditionActionResourceCatalog(graph);
    if (resourceIdentities.length != 1 ||
        (expectedModuleId != null &&
            resourceIdentities.values.single.moduleId != expectedModuleId) ||
        (expectedDocTypeName != null &&
            resourceIdentities.values.single.docTypeName !=
                expectedDocTypeName) ||
        graphRow['module_id'] != resourceIdentities.values.single.moduleId ||
        graphRow['doctype_name'] !=
            resourceIdentities.values.single.docTypeName) {
      throw const ExtensionStoreException(
        'WORKFLOW_CONDITION_TARGET_MISMATCH',
        'The workflow condition graph must reference only its bound record type.',
      );
    }
    final moduleId = resourceIdentities.values.single.moduleId;
    final docTypeName = resourceIdentities.values.single.docTypeName;
    final targetAlias = resourceIdentities.keys.single;
    final installed = await _requireInstalledConditionActionBundle(
      transaction,
      moduleId,
    );
    if (!installed.bundle.docTypes.any(
      (docType) => docType.name == docTypeName,
    )) {
      throw const ExtensionStoreException(
        'CONDITION_ACTION_DOCTYPE_NOT_INSTALLED',
        'The condition target is not part of its active installed package.',
      );
    }
    final metadata = await _schema.loadActiveDocType(
      transaction,
      moduleId,
      docTypeName,
    );
    final definition = DocTypeDefinition.fromJson(metadata);
    final resources = [
      BusinessRuleResourceDefinition.fromDocType(
        recordAlias: targetAlias,
        moduleId: moduleId,
        definition: definition,
      ),
    ];
    final bundleFingerprints = {
      moduleId: _sha256Canonical(installed.bundle.toJson()),
    };
    final schemaFingerprints = {targetAlias: _sha256Canonical(metadata)};
    if (_sha256Canonical(bundleFingerprints) !=
            graphRow['bundle_fingerprint'] ||
        _sha256Canonical(schemaFingerprints) !=
            graphRow['schema_fingerprint']) {
      throw const ExtensionStoreException(
        'ACTIVE_CONDITION_ACTION_GRAPH_STALE',
        'The installed package or effective schema changed after graph activation.',
      );
    }
    final validatedGraph = ConditionActionGraphValidator(
      resources,
    ).validate(graph);
    final branchReadFields =
        _conditionActionReadFields(graph)[targetAlias] ?? const <String>{};
    for (final fieldName in branchReadFields) {
      final field = definition.fields
          .where((candidate) => candidate.name == fieldName)
          .firstOrNull;
      if (field == null) {
        throw const ExtensionStoreException(
          'INVALID_WORKFLOW_CONDITION_FIELD',
          'A workflow condition references a field outside its pinned schema.',
        );
      }
    }
    if (!identical(session, _identity.authenticatedLocalSession)) {
      throw const ExtensionStoreException(
        'LOCAL_SESSION_CHANGED',
        'The authenticated local session changed during evaluation.',
      );
    }
    return _WorkflowConditionGraphProfile(
      session: session,
      validatedGraph: validatedGraph,
      targetAlias: targetAlias,
      definition: definition,
      resources: resources,
      branchReadFields: Set.unmodifiable(branchReadFields),
    );
  }

  @override
  Future<LocalConditionActionRunReport> runLocalConditionActionGraph({
    required LocalConditionActionRunRequest request,
  }) async {
    _transactions.ensureOpen();
    final repository = conditionActions;
    if (repository == null) {
      throw const ExtensionStoreException(
        'CONDITION_ACTION_UNAVAILABLE',
        'Local condition/action storage is unavailable.',
      );
    }
    final attempted = request.invocations.length;
    if (attempted == 0 || attempted > 100) {
      return _conditionActionFailureReport(
        attempted == 0 ? 0 : attempted,
        0,
        attempted == 0
            ? 'EMPTY_CONDITION_ACTION_BATCH'
            : 'CONDITION_ACTION_BATCH_LIMIT',
      );
    }
    final session = _identity.authenticatedLocalSession;
    if (session == null) {
      return _conditionActionFailureReport(
        attempted,
        0,
        'LOCAL_IDENTITY_REQUIRED',
      );
    }
    final denials = <_LocalAuditDenial>[];
    final completed = <LocalConditionActionInvocationResult>[];
    try {
      request.scope.validate();
      _validateConditionActionRunIdentity(request);
      final report = await _transactions.runRetryingWrite((transaction) async {
        completed.clear();
        var nextMessageOrdinal = 0;
        await _requireConditionActionPermission(
          transaction,
          'platform.records.read',
          denials,
        );
        if (!identical(session, _identity.authenticatedLocalSession)) {
          throw const ExtensionStoreException(
            'LOCAL_SESSION_CHANGED',
            'The authenticated local session changed during execution.',
          );
        }
        final graphRow = await repository.loadActiveGraph(
          transaction,
          workspaceId: session.workspaceId,
          moduleId: request.moduleId,
          docTypeName: request.docTypeName,
          graphId: request.graphId,
        );
        if (graphRow == null ||
            graphRow['graph_version'] != request.graphVersion) {
          throw const ExtensionStoreException(
            'ACTIVE_CONDITION_ACTION_GRAPH_UNAVAILABLE',
            'The requested condition/action graph is not active.',
          );
        }
        final graph = ConditionActionGraph.fromJson(
          Map<String, dynamic>.from(
            jsonDecode(graphRow['graph_json']! as String) as Map,
          ),
        );
        final requestHash = _conditionActionRequestHash(request, graph);
        final resourceIdentities = _conditionActionResourceCatalog(graph);
        final resources = <BusinessRuleResourceDefinition>[];
        final definitionsByAlias = <String, DocTypeDefinition>{};
        final schemaFingerprints = <String, String>{};
        final bundleFingerprints = <String, String>{};
        for (final moduleId
            in resourceIdentities.values
                .map((identity) => identity.moduleId)
                .toSet()
                .toList()
              ..sort()) {
          final installed = await _requireInstalledConditionActionBundle(
            transaction,
            moduleId,
          );
          bundleFingerprints[moduleId] = _sha256Canonical(
            installed.bundle.toJson(),
          );
        }
        for (final entry in resourceIdentities.entries) {
          final metadata = await _schema.loadActiveDocType(
            transaction,
            entry.value.moduleId,
            entry.value.docTypeName,
          );
          final installedBundle = await _requireInstalledConditionActionBundle(
            transaction,
            entry.value.moduleId,
          );
          if (!installedBundle.bundle.docTypes.any(
            (candidate) => candidate.name == entry.value.docTypeName,
          )) {
            throw const ExtensionStoreException(
              'CONDITION_ACTION_DOCTYPE_NOT_INSTALLED',
              'The resource DocType is not declared by its installed package.',
            );
          }
          final definition = DocTypeDefinition.fromJson(metadata);
          definitionsByAlias[entry.key] = definition;
          resources.add(
            BusinessRuleResourceDefinition.fromDocType(
              recordAlias: entry.key,
              moduleId: entry.value.moduleId,
              definition: definition,
            ),
          );
          schemaFingerprints[entry.key] = _sha256Canonical(metadata);
        }
        final liveBundleFingerprint = _sha256Canonical(bundleFingerprints);
        final liveSchemaFingerprint = _sha256Canonical(schemaFingerprints);
        if (liveBundleFingerprint != graphRow['bundle_fingerprint'] ||
            liveSchemaFingerprint != graphRow['schema_fingerprint']) {
          throw const ExtensionStoreException(
            'ACTIVE_CONDITION_ACTION_GRAPH_STALE',
            'The installed package or effective schema changed after activation.',
          );
        }
        final validated = ConditionActionGraphValidator(
          resources,
        ).validate(graph);
        _validateConditionActionPermissions(graph, definitionsByAlias, _schema);
        _validateConditionActionMessageKeys(graph);
        _rejectLaterCreatedAliasUse(graph);
        final writePermissions = <(String, String, String, String)>{};
        var canCreate = false;
        var canUpdate = false;
        for (final node
            in graph.nodes.whereType<ConditionActionPerformNode>()) {
          switch (node.action) {
            case ConditionActionSetField(:final target, :final permission):
              canUpdate = true;
              writePermissions.add((
                definitionsByAlias[target.recordAlias]!.moduleId,
                definitionsByAlias[target.recordAlias]!.name,
                'update',
                permission,
              ));
              break;
            case ConditionActionCreateRecord(:final target, :final permission):
              canCreate = true;
              writePermissions.add((
                definitionsByAlias[target.recordAlias]!.moduleId,
                definitionsByAlias[target.recordAlias]!.name,
                'create',
                permission,
              ));
              break;
            case ConditionActionUpdateRecord(:final target, :final permission):
              canUpdate = true;
              writePermissions.add((
                definitionsByAlias[target.recordAlias]!.moduleId,
                definitionsByAlias[target.recordAlias]!.name,
                'update',
                permission,
              ));
              break;
            case ConditionActionShowMessage():
              break;
          }
        }
        if (canUpdate) {
          await _requireConditionActionPermission(
            transaction,
            'platform.records.update',
            denials,
          );
        }
        if (canCreate) {
          await _requireConditionActionPermission(
            transaction,
            'platform.records.create',
            denials,
          );
        }
        for (final (moduleId, docTypeName, operation, permission)
            in writePermissions) {
          await _requireConditionActionPermission(
            transaction,
            permission,
            denials,
            declaration: (
              moduleId: moduleId,
              docTypeName: docTypeName,
              operation: operation,
            ),
          );
        }

        final readFields = _conditionActionReadFields(graph);
        final updateFields = _conditionActionUpdateFields(graph);
        final batchTargets = <String>{};
        for (final invocation in request.invocations) {
          _validateConditionActionBindings(
            request,
            invocation,
            resourceIdentities,
          );
          for (final alias in updateFields.keys) {
            final binding = invocation.recordsByAlias[alias]!;
            final physicalTarget = canonicalJson({
              'organizationId': request.scope.organizationId,
              'companyId': request.scope.companyId,
              'branchId': request.scope.branchId,
              'moduleId': binding.moduleId,
              'docTypeName': binding.docTypeName,
              'recordId': binding.recordId,
            });
            if (!batchTargets.add(physicalTarget)) {
              throw const ContractError(
                'DUPLICATE_CONDITION_ACTION_TARGET',
                'A physical record can be updated only once in one batch.',
              );
            }
          }
        }
        final scopedRepository = LocalRecordRepository(
          transactions: _LocalTransactionView(_transactions, transaction),
          identity: _LocalTransactionAuthorizationView(_identity, transaction),
          identityIds: _identityIds,
          schema: _schema,
          permissions: _permissions,
          fieldPermissions: fieldPermissions,
          enforceLocalIdentity: _enforceLocalIdentity,
          numbering: _numbering,
          clock: _clock,
          auditEvents: auditEvents == null
              ? null
              : _LocalTransactionAuditView(
                  auditEvents!,
                  denials,
                  redactDeniedTarget: true,
                ),
          revisionHistory: revisionHistory,
          sharedOperationPolicy: sharedOperationPolicy,
          conditionActions: conditionActions,
          lifecycleOutbox: lifecycleOutbox,
          lifecycleBindings: lifecycleBindings,
          lifecycleMutationContext: lifecycleMutationContext,
          beforeCommitLifecycleHandler: _beforeCommitLifecycleHandler,
          dataMappingLiveSourceRefresh: _dataMappingLiveSourceRefresh,
        );

        final priorReceipt = await repository.findReceipt(
          transaction,
          workspaceId: session.workspaceId,
          userId: session.userId,
          moduleId: request.moduleId,
          docTypeName: request.docTypeName,
          graphId: request.graphId,
          graphVersion: request.graphVersion,
          executionId: request.executionId,
        );
        if (priorReceipt != null) {
          if (priorReceipt['request_hash'] != requestHash) {
            throw const ExtensionStoreException(
              'IDEMPOTENCY_KEY_CONFLICT',
              'This execution ID was already used for a different request.',
            );
          }
          for (final invocation in request.invocations) {
            _validateConditionActionBindings(
              request,
              invocation,
              resourceIdentities,
            );
            for (final alias in resourceIdentities.keys) {
              final binding = invocation.recordsByAlias[alias]!;
              final record = await scopedRepository.getRecord(
                moduleId: binding.moduleId,
                docTypeName: binding.docTypeName,
                recordId: binding.recordId,
                scope: request.scope,
              );
              if (record == null) {
                throw const ExtensionStoreException(
                  'LOCAL_RECORD_PERMISSION_DENIED',
                  'A replay binding is no longer available in the current scope.',
                );
              }
              final definition = DocTypeDefinition.fromJson(
                await _schema.loadActiveDocType(
                  transaction,
                  binding.moduleId,
                  binding.docTypeName,
                ),
              );
              final fieldsToUpdate = updateFields[alias] ?? const <String>{};
              if (fieldsToUpdate.isNotEmpty) {
                await scopedRepository._captureAuthorizationDenial(
                  () => scopedRepository._requireRowAccess(
                    transaction,
                    moduleId: binding.moduleId,
                    docTypeName: binding.docTypeName,
                    operation: 'update',
                    values: record.values,
                  ),
                  correlationId: _identityIds.newLocalIdentityId(),
                  targetId: null,
                );
                await scopedRepository._captureAuthorizationDenial(
                  () => scopedRepository._requireSuppliedFieldRights(
                    transaction,
                    definition,
                    {for (final field in fieldsToUpdate) field: null},
                    operation: 'update',
                    moduleId: binding.moduleId,
                    docTypeName: binding.docTypeName,
                  ),
                  correlationId: _identityIds.newLocalIdentityId(),
                  targetId: null,
                );
              }
              for (final fieldName in readFields[alias] ?? const <String>{}) {
                final field = definition.fields
                    .where((candidate) => candidate.name == fieldName)
                    .firstOrNull;
                if (field == null) {
                  throw const ExtensionStoreException(
                    'LOCAL_FIELD_PERMISSION_DENIED',
                    'A replay field is no longer readable.',
                  );
                }
                if (field.readPermission != null) {
                  await _requireConditionActionPermission(
                    transaction,
                    field.readPermission!,
                    denials,
                  );
                }
                if ((record.readableFields != null &&
                        !record.readableFields!.contains(fieldName)) ||
                    !await _allowsField(
                      transaction,
                      moduleId: binding.moduleId,
                      docTypeName: binding.docTypeName,
                      fieldPath: fieldName,
                      operation: 'read',
                    )) {
                  throw const ExtensionStoreException(
                    'LOCAL_FIELD_PERMISSION_DENIED',
                    'A replay field is no longer readable.',
                  );
                }
              }
            }
          }
          if (!identical(session, _identity.authenticatedLocalSession)) {
            throw const ExtensionStoreException(
              'LOCAL_SESSION_CHANGED',
              'The authenticated local session changed during execution.',
            );
          }
          return LocalConditionActionRunReport.fromJson(
            jsonDecode(priorReceipt['result_json']! as String),
          ).asReplay();
        }

        for (var index = 0; index < attempted; index++) {
          final invocation = request.invocations[index];
          _validateConditionActionBindings(
            request,
            invocation,
            resourceIdentities,
          );
          final boundRecords = <LocalExtensionRecord>[];
          final snapshots = <String, Map<String, Object?>>{};
          for (final alias in resourceIdentities.keys) {
            final binding = invocation.recordsByAlias[alias]!;
            final record = await scopedRepository.getRecord(
              moduleId: binding.moduleId,
              docTypeName: binding.docTypeName,
              recordId: binding.recordId,
              scope: request.scope,
            );
            if (record == null) {
              throw const ExtensionStoreException(
                'LOCAL_RECORD_PERMISSION_DENIED',
                'A bound record is unavailable in the current scope.',
              );
            }
            if (record.revision != binding.expectedRevision) {
              throw const ExtensionStoreException(
                'REVISION_CONFLICT',
                'A bound record revision changed before execution.',
              );
            }
            final selected = <String, Object?>{};
            for (final fieldName in readFields[alias] ?? const <String>{}) {
              final definition = DocTypeDefinition.fromJson(
                await _schema.loadActiveDocType(
                  transaction,
                  binding.moduleId,
                  binding.docTypeName,
                ),
              );
              final field = definition.fields
                  .where((candidate) => candidate.name == fieldName)
                  .firstOrNull;
              if (field == null) {
                throw const ExtensionStoreException(
                  'LOCAL_FIELD_PERMISSION_DENIED',
                  'A graph expression references an unavailable field.',
                );
              }
              if (field.readPermission != null) {
                await _requireConditionActionPermission(
                  transaction,
                  field.readPermission!,
                  denials,
                );
              }
              if ((record.readableFields != null &&
                      !record.readableFields!.contains(fieldName)) ||
                  !await _allowsField(
                    transaction,
                    moduleId: binding.moduleId,
                    docTypeName: binding.docTypeName,
                    fieldPath: fieldName,
                    operation: 'read',
                  ) ||
                  !record.values.containsKey(fieldName)) {
                throw const ExtensionStoreException(
                  'LOCAL_FIELD_PERMISSION_DENIED',
                  'A graph expression references an unreadable field.',
                );
              }
              selected[fieldName] = record.values[fieldName];
            }
            boundRecords.add(record);
            snapshots[alias] = Map.unmodifiable(selected);
          }
          final evaluation = ConditionActionGraphEvaluator(
            resources,
          ).evaluate(graph: validated.graph, snapshotsByAlias: snapshots);
          final effects = <LocalConditionActionEffectResult>[];
          final latestRevision = <String, int>{
            for (
              var aliasIndex = 0;
              aliasIndex < resourceIdentities.length;
              aliasIndex++
            )
              resourceIdentities.keys.elementAt(aliasIndex):
                  boundRecords[aliasIndex].revision,
          };
          final boundIds = <String, String>{
            for (
              var aliasIndex = 0;
              aliasIndex < resourceIdentities.length;
              aliasIndex++
            )
              resourceIdentities.keys.elementAt(aliasIndex):
                  boundRecords[aliasIndex].recordId,
          };
          var changedRecords = 0;
          for (final actionNode in evaluation.actionNodes) {
            final action = actionNode.action;
            switch (action) {
              case ConditionActionSetField(:final target, :final value):
                final binding = invocation.recordsByAlias[target.recordAlias]!;
                final patch = _evaluateConditionActionAssignments(
                  resources,
                  snapshots,
                  target.recordAlias,
                  target.moduleId,
                  target.docTypeName,
                  [ConditionActionAssignment(field: target, value: value)],
                  action.permission,
                );
                final updated = await scopedRepository.updateRecord(
                  moduleId: binding.moduleId,
                  docTypeName: binding.docTypeName,
                  recordId: binding.recordId,
                  scope: request.scope,
                  expectedRevision: latestRevision[target.recordAlias]!,
                  values: patch,
                );
                if (updated.revision != latestRevision[target.recordAlias]) {
                  changedRecords++;
                }
                latestRevision[target.recordAlias] = updated.revision;
                effects.add(
                  LocalConditionActionEffectResult(
                    actionNodeId: actionNode.id,
                    kind: 'setField',
                    targetAlias: target.recordAlias,
                    recordId: updated.recordId,
                    revision: updated.revision,
                  ),
                );
                break;
              case ConditionActionCreateRecord(
                :final target,
                :final assignments,
              ):
                final patch = _evaluateConditionActionAssignments(
                  resources,
                  snapshots,
                  target.recordAlias,
                  target.moduleId,
                  target.docTypeName,
                  assignments,
                  action.permission,
                );
                final createdId = _identityIds.newLocalIdentityId();
                final created = await scopedRepository.createRecord(
                  moduleId: target.moduleId,
                  docTypeName: target.docTypeName,
                  scope: request.scope,
                  values: patch,
                  recordId: createdId,
                );
                changedRecords++;
                effects.add(
                  LocalConditionActionEffectResult(
                    actionNodeId: actionNode.id,
                    kind: 'createRecord',
                    targetAlias: target.recordAlias,
                    recordId: created.recordId,
                    revision: created.revision,
                  ),
                );
                break;
              case ConditionActionUpdateRecord(
                :final target,
                :final recordId,
                :final assignments,
              ):
                final boundId = boundIds[target.recordAlias];
                if (boundId == null ||
                    recordId is! BusinessRuleFieldExpression ||
                    recordId.reference.recordAlias != target.recordAlias ||
                    recordId.reference.moduleId != target.moduleId ||
                    recordId.reference.docTypeName != target.docTypeName ||
                    snapshots[target.recordAlias]?[recordId
                            .reference
                            .fieldName] !=
                        boundId) {
                  throw const ExtensionStoreException(
                    'CONDITION_ACTION_UPDATE_TARGET_MISMATCH',
                    'The update record reference does not match its bound target.',
                  );
                }
                final patch = _evaluateConditionActionAssignments(
                  resources,
                  snapshots,
                  target.recordAlias,
                  target.moduleId,
                  target.docTypeName,
                  assignments,
                  action.permission,
                );
                final updated = await scopedRepository.updateRecord(
                  moduleId: target.moduleId,
                  docTypeName: target.docTypeName,
                  recordId: boundId,
                  scope: request.scope,
                  expectedRevision: latestRevision[target.recordAlias]!,
                  values: patch,
                );
                if (updated.revision != latestRevision[target.recordAlias]) {
                  changedRecords++;
                }
                latestRevision[target.recordAlias] = updated.revision;
                effects.add(
                  LocalConditionActionEffectResult(
                    actionNodeId: actionNode.id,
                    kind: 'updateRecord',
                    targetAlias: target.recordAlias,
                    recordId: updated.recordId,
                    revision: updated.revision,
                  ),
                );
                break;
              case ConditionActionShowMessage(:final messageKey):
                effects.add(
                  LocalConditionActionEffectResult(
                    actionNodeId: actionNode.id,
                    kind: 'showMessage',
                    messageKey: messageKey,
                    messageOrdinal: nextMessageOrdinal++,
                  ),
                );
                break;
            }
          }
          completed.add(
            LocalConditionActionInvocationResult(
              index: index,
              status: evaluation.actionNodes.isEmpty
                  ? 'NO_ACTIONS'
                  : 'SUCCEEDED',
              changedRecords: changedRecords,
              effects: effects,
            ),
          );
        }
        if (!identical(session, _identity.authenticatedLocalSession)) {
          throw const ExtensionStoreException(
            'LOCAL_SESSION_CHANGED',
            'The authenticated local session changed during execution.',
          );
        }
        final result = LocalConditionActionRunReport(
          // Receipt identity follows the authenticated idempotency namespace.
          // It stays opaque while preventing two users who choose the same
          // execution ID from receiving an indistinguishable receipt ID.
          receiptId:
              'ca_${_sha256Canonical({'workspaceId': session.workspaceId, 'userId': session.userId, 'moduleId': request.moduleId, 'docTypeName': request.docTypeName, 'graphId': request.graphId, 'graphVersion': request.graphVersion, 'executionId': request.executionId})}',
          attempted: attempted,
          succeeded: completed.where((row) => row.status == 'SUCCEEDED').length,
          skipped: completed.where((row) => row.status == 'NO_ACTIONS').length,
          failed: 0,
          committed: true,
          replayed: false,
          rows: completed,
        );
        await repository.insertReceipt(
          transaction,
          receiptId: result.receiptId,
          workspaceId: session.workspaceId,
          userId: session.userId,
          moduleId: request.moduleId,
          docTypeName: request.docTypeName,
          graphId: request.graphId,
          graphVersion: request.graphVersion,
          executionId: request.executionId,
          requestHash: requestHash,
          resultJson: canonicalJson(result.toJson()),
          createdAtUtc: _clock().toUtc().toIso8601String(),
        );
        return result;
      });
      await _persistDeferredAuditDenials(auditEvents, denials);
      return report;
    } on Object catch (error) {
      await _persistDeferredAuditDenials(auditEvents, denials);
      final code = _conditionActionErrorCode(error);
      final failIndex = completed.length.clamp(0, attempted - 1);
      return _conditionActionFailureReport(attempted, failIndex, code);
    }
  }

  @override
  Map<String, dynamic> assignChildRowIdentities(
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
          row[childRowIdentityKey] = _identityIds.newLocalIdentityId();
        } else if (supplied == null) {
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
            row[childRowIdentityKey] = _identityIds.newLocalIdentityId();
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

  @override
  Future<Map<int, int>> migrateLocalRecords(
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
    final migrationPath = _schema.migrationPath(
      nextDefinition,
      fromVersion: previousDefinition.schemaVersion,
      toVersion: nextDefinition.schemaVersion,
    );
    final hasTransformations = nextDefinition.migrations.any(
      (migration) => migration.steps.isNotEmpty,
    );
    final addsDerivedFields = nextDefinition.fields.any(
      (field) =>
          field.calculation != null &&
          !previousDefinition.fields.any((old) => old.name == field.name),
    );
    if ((hasTransformations || addsDerivedFields) &&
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
          decodeStoredMap(row['data_json']),
          nextDefinition.migrations,
          fromVersion: fromVersion,
          toVersion: nextDefinition.schemaVersion,
        );
      } on ContractError catch (error) {
        throw ExtensionStoreException(error.code, error.details);
      }
      // Persist the authoritative derived values for the next schema, rather
      // than validating a recomputed copy while retaining stale saved values.
      final normalized = nextDefinition.calculateValues(
        values,
        applyDefaults: false,
      );
      _schema.validatePayload(nextDefinition, normalized);
      values = normalized;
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

  @override
  Future<bool> hasActiveLocalRecordForAttachments({
    required String moduleId,
    required String docTypeName,
    required String recordId,
  }) async {
    _transactions.ensureOpen();
    await _identity.requireLocalOwnerAuthority();
    return _transactions.withDatabaseExecutor((database) async {
      final rows = await database.query(
        _recordsTable,
        where: '''record_id = ? AND module_id = ? AND doctype_name = ?
          AND host_revision IS NULL AND pending_command_id IS NULL
          AND authority_state = 'LOCAL_ONLY' AND is_deleted = 0''',
        whereArgs: [recordId, moduleId, docTypeName],
        limit: 1,
      );
      if (rows.isEmpty) return false;
      final record = decodeRecordRow(rows.single);
      try {
        await _requireRowAccess(
          database,
          moduleId: moduleId,
          docTypeName: docTypeName,
          operation: 'read',
          values: record.values,
        );
      } on ExtensionStoreException catch (error) {
        // Match the false result for an absent or otherwise unavailable row.
        // Attachment callers must not learn whether this ID exists outside
        // their row policy.
        if (error.code == 'LOCAL_RECORD_PERMISSION_DENIED') return false;
        rethrow;
      }
      return true;
    });
  }

  @override
  Future<List<LocalExtensionRecord>> listUnqueuedRecords({
    required RecordScope scope,
    int limit = 1000,
  }) async {
    _transactions.ensureOpen();
    await _identity.requireLocalPermission('platform.records.read');
    scope.validate();
    if (limit < 1 || limit > 1000) {
      throw ArgumentError.value(limit, 'limit', 'Must be between 1 and 1000');
    }
    final rows = await _transactions.withDatabaseExecutor((database) async {
      final candidates = await database.query(
        _recordsTable,
        where: '''organization_id = ? AND company_id = ? AND branch_id = ?
          AND authority_state = 'LOCAL_ONLY' AND pending_command_id IS NULL
          AND is_deleted = 0''',
        whereArgs: [scope.organizationId, scope.companyId, scope.branchId],
        orderBy: 'updated_at_utc ASC, record_id ASC',
      );
      final visible = <LocalExtensionRecord>[];
      for (final row in candidates) {
        final record = decodeRecordRow(row);
        try {
          await _requireShareAwareRowAccess(
            database,
            record: record,
            operation: 'read',
          );
          final definition = DocTypeDefinition.fromJson(
            await _schema.loadActiveDocType(
              database,
              record.moduleId,
              record.docTypeName,
            ),
          );
          visible.add(await _projectRecord(database, record, definition));
        } on ExtensionStoreException catch (error) {
          if (error.code != 'LOCAL_RECORD_PERMISSION_DENIED') rethrow;
        }
      }
      return visible;
    });
    return List.unmodifiable(rows.take(limit));
  }

  @override
  Future<int> countRecords(String moduleId) async {
    _transactions.ensureOpen();
    await _identity.requireLocalPermission('platform.records.read');
    return _transactions.withDatabaseExecutor((executor) async {
      final rows = await executor.query(
        _recordsTable,
        where: 'module_id = ?',
        whereArgs: [moduleId],
      );
      var count = 0;
      for (final row in rows) {
        final values = decodeStoredMap(row['data_json']);
        try {
          final record = decodeRecordRow(row);
          await _requireShareAwareRowAccess(
            executor,
            record: record,
            operation: 'read',
            values: values,
          );
          count++;
        } on ExtensionStoreException catch (error) {
          if (error.code != 'LOCAL_RECORD_PERMISSION_DENIED') rethrow;
        }
      }
      return count;
    });
  }

  static Future<int> countUsingExecutor(
    DatabaseExecutor executor,
    String moduleId,
  ) async {
    final rows = await executor.rawQuery(
      'SELECT COUNT(*) AS count FROM $_recordsTable WHERE module_id = ?',
      [moduleId],
    );
    return rows.single['count']! as int;
  }

  @override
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
  }) async => (await _queryRecords(
    moduleId: moduleId,
    docTypeName: docTypeName,
    scope: scope,
    search: search,
    filterField: filterField,
    filterContains: filterContains,
    legacySortField: sortField,
    legacyAscending: ascending,
    offset: offset,
    limit: limit,
    readableFields: readableFields,
    condition: condition,
  )).records;

  @override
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
  }) => _queryRecords(
    moduleId: moduleId,
    docTypeName: docTypeName,
    scope: scope,
    search: search,
    filterField: filterField,
    filterContains: filterContains,
    sortTerms: sortTerms,
    groupBy: groupBy,
    offset: offset,
    limit: limit,
    readableFields: readableFields,
    condition: condition,
  );

  Future<LocalRecordQueryResult> _queryRecords({
    required String moduleId,
    required String docTypeName,
    required RecordScope scope,
    String search = '',
    String? filterField,
    String filterContains = '',
    List<LocalRecordSortTerm> sortTerms = const [],
    String? groupBy,
    String? legacySortField,
    bool legacyAscending = true,
    int offset = 0,
    int limit = 200,
    Set<String>? readableFields,
    LocalRecordCondition? condition,
  }) async {
    _transactions.ensureOpen();
    return _transactions.runReadTransaction((transaction) async {
      final session = _identity.authenticatedLocalSession;
      final permissions = fieldPermissions;
      final cache =
          permissions is LocalRecordFieldPermissionsRepository &&
              permissions.enableTransactionMetadataCache
          ? LocalRecordFieldMetadataCache(transaction)
          : null;
      final snapshot = readSnapshotView(transaction, metadataCache: cache);
      try {
        final result = await snapshot._queryRecordsInReadSnapshot(
          moduleId: moduleId,
          docTypeName: docTypeName,
          scope: scope,
          search: search,
          filterField: filterField,
          filterContains: filterContains,
          sortTerms: sortTerms,
          groupBy: groupBy,
          legacySortField: legacySortField,
          legacyAscending: legacyAscending,
          offset: offset,
          limit: limit,
          readableFields: readableFields,
          condition: condition,
        );
        if (!identical(session, _identity.authenticatedLocalSession)) {
          throw const ExtensionStoreException(
            'LOCAL_SESSION_CHANGED',
            'The authenticated local session changed during execution.',
          );
        }
        return result;
      } finally {
        if (cache != null) {
          cache.dispose();
          if (permissions is LocalRecordFieldPermissionsRepository) {
            permissions.metadataCacheObserver?.call(cache.stats);
          }
        }
      }
    });
  }

  Future<LocalRecordQueryResult> _queryRecordsInReadSnapshot({
    required String moduleId,
    required String docTypeName,
    required RecordScope scope,
    String search = '',
    String? filterField,
    String filterContains = '',
    List<LocalRecordSortTerm> sortTerms = const [],
    String? groupBy,
    String? legacySortField,
    bool legacyAscending = true,
    int offset = 0,
    int limit = 200,
    Set<String>? readableFields,
    LocalRecordCondition? condition,
  }) async {
    final effectiveSortTerms = List<LocalRecordSortTerm>.unmodifiable(
      sortTerms,
    );
    _transactions.ensureOpen();
    await _identity.requireLocalPermission('platform.records.read');
    scope.validate();
    if (limit < 1 || limit > 1000) {
      throw ArgumentError.value(limit, 'limit', 'Must be between 1 and 1000');
    }
    if (offset < 0) {
      throw ArgumentError.value(offset, 'offset', 'Must not be negative');
    }
    if (effectiveSortTerms.length > 3 ||
        effectiveSortTerms.map((term) => term.fieldName).toSet().length !=
            effectiveSortTerms.length ||
        (legacySortField != null && effectiveSortTerms.isNotEmpty)) {
      throw ArgumentError('The record query is invalid.');
    }
    if (search.length > LocalRecordCondition.maxQueryTextCharacters ||
        filterContains.length > LocalRecordCondition.maxQueryTextCharacters) {
      throw ArgumentError('Record search input exceeds the supported bound.');
    }
    final definition = DocTypeDefinition.fromJson(
      await _transactions.withDatabaseExecutor(
        (executor) =>
            _schema.loadActiveDocType(executor, moduleId, docTypeName),
      ),
    );
    _schema.requireOperation(definition, 'read');
    final fieldPermissionEnabled = fieldPermissions != null;
    final querySession = _identity.authenticatedLocalSession;
    final accessibleFields = <String>{};
    if (fieldPermissionEnabled) {
      await _transactions.withDatabaseExecutor((executor) async {
        for (final field in definition.fields) {
          if (await _fieldReadable(
            executor,
            definition,
            field.name,
            field,
            moduleId: moduleId,
            docTypeName: docTypeName,
            visiting: <String>{},
          )) {
            if (readableFields == null || readableFields.contains(field.name)) {
              accessibleFields.add(field.name);
            }
          }
        }
      });
    } else {
      final declaredReadableFields = definition.fields
          .where((field) => field.readPermission == null)
          .map((field) => field.name)
          .toSet();
      accessibleFields.addAll(
        readableFields == null
            ? declaredReadableFields
            : declaredReadableFields.intersection(readableFields),
      );
    }
    for (final queryField in [
      filterField,
      legacySortField,
    ].whereType<String>()) {
      final field = _fieldDefinitionAtPath(definition, queryField);
      if (field == null) {
        if (fieldPermissionEnabled) throw _fieldPermissionDenied();
        throw ArgumentError(
          'Filter and sort fields must belong to this DocType.',
        );
      }
      if (fieldPermissionEnabled) {
        await _transactions.withDatabaseExecutor(
          (executor) => _requireQueryFieldReadable(
            executor,
            definition,
            queryField,
            moduleId: moduleId,
            docTypeName: docTypeName,
          ),
        );
        if (readableFields != null &&
            !readableFields.contains(queryField.split('.').first)) {
          throw _fieldPermissionDenied();
        }
      } else if (!accessibleFields.contains(queryField)) {
        throw const ExtensionStoreException(
          'PERMISSION_DENIED',
          'The current Host field policy does not allow filtering or sorting by this field.',
        );
      }
    }

    final sortFieldDefinitions = <String, FieldDefinition>{};
    final requestedTypedFields = <String>{
      ...effectiveSortTerms.map((term) => term.fieldName),
      ?groupBy,
    };
    const scalarTypes = {
      'text',
      'long_text',
      'integer',
      'decimal',
      'boolean',
      'date',
      'datetime',
      'enum',
      'reference',
    };
    for (final queryField in requestedTypedFields) {
      final matches = definition.fields.where(
        (field) => field.name == queryField,
      );
      if (matches.length != 1) {
        throw ArgumentError('The record query is invalid.');
      }
      final field = matches.single;
      if (fieldPermissionEnabled) {
        await _transactions.withDatabaseExecutor(
          (executor) => _requireQueryFieldReadable(
            executor,
            definition,
            queryField,
            moduleId: moduleId,
            docTypeName: docTypeName,
          ),
        );
        if (readableFields != null && !readableFields.contains(queryField)) {
          throw _fieldPermissionDenied();
        }
      } else if (field.readPermission != null ||
          (readableFields != null && !readableFields.contains(queryField))) {
        throw _fieldPermissionDenied();
      }
      if (!scalarTypes.contains(field.type) || field.childDocType != null) {
        throw ArgumentError('The record query is invalid.');
      }
      sortFieldDefinitions[queryField] = field;
    }

    // Resolve every condition field before looking at record rows. When S043
    // is active, field denial wins over operator/type validation so a caller
    // cannot learn anything about an unreadable field from an invalid branch.
    final referencedConditionFields =
        condition?.referencedFields ?? const <String>{};
    for (final queryField in referencedConditionFields) {
      final matches = definition.fields.where(
        (field) => field.name == queryField,
      );
      if (matches.length != 1) {
        throw ArgumentError('The record query condition is invalid.');
      }
      final field = matches.single;
      if (fieldPermissionEnabled) {
        await _transactions.withDatabaseExecutor(
          (executor) => _requireQueryFieldReadable(
            executor,
            definition,
            queryField,
            moduleId: moduleId,
            docTypeName: docTypeName,
          ),
        );
        if (readableFields != null && !readableFields.contains(queryField)) {
          throw _fieldPermissionDenied();
        }
      } else if (field.readPermission != null ||
          (readableFields != null && !readableFields.contains(queryField))) {
        throw _fieldPermissionDenied();
      }
    }
    condition?.validateForDocType(definition);

    final conditions = <String>[
      'module_id = ? AND doctype_name = ? AND organization_id = ? '
          'AND company_id = ? AND branch_id = ? AND is_deleted = 0',
    ];
    if (_enforceLocalIdentity) {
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
    final query = search.trim().toLowerCase();
    final filterValue = filterContains.trim().toLowerCase();

    final queryResult = await _transactions.withDatabaseExecutor((
      executor,
    ) async {
      final candidates = await executor.rawQuery(
        '''SELECT * FROM $localRecordsTableName
        WHERE ${conditions.join(' AND ')} ORDER BY record_id ASC LIMIT ?''',
        [...parameters, LocalRecordCondition.maxRawScopedCandidates + 1],
      );
      // Refuse an incomplete scan before applying row/field policy or filters.
      // Reports normalize this same error to their generic unavailable result.
      if (candidates.length > LocalRecordCondition.maxRawScopedCandidates) {
        throw ArgumentError(
          'The query exceeds the supported processing limit.',
        );
      }
      final visible = <(Map<String, Object?>, LocalExtensionRecord)>[];
      // Only the canonical transaction-bound metadata path can reuse the
      // already evaluated top-level field rights. Row authorization, child
      // rights and Host masks still run through their original checks.
      final reuseFieldRights = querySession != null &&
          _transactionMetadataCache?.isBoundTo(executor) == true;
      for (final row in candidates) {
        final record = decodeRecordRow(row);
        try {
          await _requireShareAwareRowAccess(
            executor,
            record: record,
            operation: 'read',
          );
        } on ExtensionStoreException catch (error) {
          if (error.code == 'LOCAL_RECORD_PERMISSION_DENIED') continue;
          rethrow;
        }
        if (reuseFieldRights &&
            !identical(querySession, _identity.authenticatedLocalSession)) {
          throw const ExtensionStoreException(
            'LOCAL_SESSION_CHANGED',
            'The authenticated local session changed during execution.',
          );
        }
        final projected = fieldPermissionEnabled
            ? await _projectRecord(
                executor,
                record,
                definition,
                additionalReadMask: readableFields,
                snapshotReadableFields:
                    reuseFieldRights ? accessibleFields : null,
              )
            : _projectLegacyRecord(record, accessibleFields);
        if (fieldPermissionEnabled &&
            record.authorityState != 'LOCAL_ONLY' &&
            record.readableFields != null) {
          for (final queryField in {
            ...[filterField, legacySortField].whereType<String>(),
            ...effectiveSortTerms.map((term) => term.fieldName),
            ?groupBy,
            ...referencedConditionFields,
          }) {
            if (!record.readableFields!.contains(queryField.split('.').first)) {
              throw _fieldPermissionDenied();
            }
          }
        }
        visible.add((row, projected));
      }
      bool matches(LocalExtensionRecord record) {
        if (query.isNotEmpty &&
            !_projectedValues(
              record.values,
            ).any((value) => value.contains(query))) {
          return false;
        }
        if (filterField != null &&
            filterValue.isNotEmpty &&
            !(_valueAtPath(
                      record.values,
                      filterField,
                    )?.toString().toLowerCase() ??
                    '')
                .contains(filterValue)) {
          return false;
        }
        if (condition != null &&
            !condition.matches(record.values, definition)) {
          return false;
        }
        return true;
      }

      visible.removeWhere((entry) => !matches(entry.$2));
      final groupCounts = groupBy == null
          ? const <LocalRecordGroupCount>[]
          : _countGroups(
              visible.map((entry) => entry.$2),
              sortFieldDefinitions[groupBy]!,
            );
      visible.sort((left, right) {
        if (effectiveSortTerms.isNotEmpty) {
          for (final term in effectiveSortTerms) {
            final field = sortFieldDefinitions[term.fieldName]!;
            final leftValue = left.$2.values[term.fieldName];
            final rightValue = right.$2.values[term.fieldName];
            final comparison = _compareSortValue(field, leftValue, rightValue);
            final directed = leftValue == null || rightValue == null
                ? comparison
                : term.ascending
                ? comparison
                : -comparison;
            if (directed != 0) return directed;
          }
        } else {
          final leftValue = legacySortField == null
              ? left.$1['updated_at_utc']
              : _valueAtPath(left.$2.values, legacySortField);
          final rightValue = legacySortField == null
              ? right.$1['updated_at_utc']
              : _valueAtPath(right.$2.values, legacySortField);
          final comparison = _compareLegacySortValue(leftValue, rightValue);
          final directed = legacyAscending ? comparison : -comparison;
          if (directed != 0) return directed;
        }
        return (left.$1['record_id']! as String).compareTo(
          right.$1['record_id']! as String,
        );
      });
      return LocalRecordQueryResult(
        records: visible.skip(offset).take(limit).map((entry) => entry.$2),
        groupCounts: groupCounts,
      );
    });
    return queryResult;
  }

  @override
  Future<LocalExtensionRecord> createRecord({
    required String moduleId,
    required String docTypeName,
    required RecordScope scope,
    required Map<String, dynamic> values,
    required String recordId,
    DateTime? defaultTimeOverride,
    Iterable<String>? readableFields,
    Iterable<String>? writableFields,
    Iterable<String>? creatableFields,
  }) async {
    _transactions.ensureOpen();
    final correlationId = _identityIds.newLocalIdentityId();
    await _captureAuthorizationDenial(
      () => _identity.requireLocalPermission('platform.records.create'),
      correlationId: correlationId,
      targetId: recordId,
    );
    scope.validate();
    return _captureAuthorizationDenial(
      () => _transactions.runRetryingWrite((transaction) async {
        await _identity.requireLocalPermissionWithin(
          transaction,
          'platform.records.create',
        );
        final metadata = await _schema.loadActiveDocType(
          transaction,
          moduleId,
          docTypeName,
        );
        final definition = DocTypeDefinition.fromJson(metadata);
        _schema.requireOperation(definition, 'create');
        final creationTime = defaultTimeOverride ?? _clock();
        final lifecycleInput = Map<String, dynamic>.of(values);
        final lifecycle = definition.documentLifecycle;
        if (lifecycle != null) {
          if (lifecycleInput.containsKey(lifecycle.stateField)) {
            throw const ExtensionStoreException(
              'READ_ONLY_FIELD',
              'The lifecycle state is assigned by the local lifecycle policy.',
            );
          }
          lifecycleInput[lifecycle.stateField] = lifecycle.initialState;
        }
        final malformedConditionSources = _malformedConditionalDependencyNames(
          definition,
          values,
        );
        if (malformedConditionSources.isNotEmpty) {
          final unknownFields = _conditionAuthorizationUnknownFields(
            definition,
            malformedConditionSources,
          );
          final rowCandidate = _buildUnknownConditionRowCandidate(
            definition,
            lifecycleInput,
            unknownFields,
            applyDefaults: true,
            now: creationTime,
          );
          final namingSeries = definition.namingSeries;
          if (namingSeries != null) {
            rowCandidate[namingSeries.field] = _enforceLocalIdentity
                ? await _numbering.allocateNumber(
                    transaction,
                    series: namingSeries,
                    moduleId: moduleId,
                    docTypeName: docTypeName,
                    scope: scope,
                    at: creationTime,
                  )
                : namingSeries.provisionalName(recordId);
          }
          await _requireRowAccessWithUnknownFields(
            transaction,
            moduleId: moduleId,
            docTypeName: docTypeName,
            operation: 'create',
            values: rowCandidate,
            unknownFields: unknownFields,
          );
          if (fieldPermissions != null) {
            await _requireSuppliedFieldRights(
              transaction,
              definition,
              values,
              operation: 'create',
              moduleId: moduleId,
              docTypeName: docTypeName,
            );
            await _requireOmittedRequiredFieldRights(
              transaction,
              definition,
              lifecycleInput,
              operation: 'create',
              moduleId: moduleId,
              docTypeName: docTypeName,
              prefix: '',
            );
          }
          await _requireReadableConditionDependencies(
            transaction,
            definition,
            moduleId: moduleId,
            docTypeName: docTypeName,
          );
          throw const ExtensionStoreException(
            'LOCAL_CONDITION_UNAVAILABLE',
            'A conditional field could not be evaluated.',
          );
        }
        Map<String, dynamic> storedValues;
        try {
          storedValues = definition.applyDefaults(
            lifecycleInput,
            now: creationTime,
          );
        } on ContractError catch (error) {
          throw ExtensionStoreException(error.code, error.details);
        }
        if (_enforceLocalIdentity) {
          storedValues = assignChildRowIdentities(definition, storedValues);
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
          storedValues[namingSeries.field] = _enforceLocalIdentity
              ? await _numbering.allocateNumber(
                  transaction,
                  series: namingSeries,
                  moduleId: moduleId,
                  docTypeName: docTypeName,
                  scope: scope,
                  at: creationTime,
                )
              : namingSeries.provisionalName(recordId);
        }
        try {
          _schema.validatePayload(definition, storedValues);
        } on ExtensionStoreException catch (error) {
          if (error.code != 'INVALID_RECORD' ||
              !_hasMalformedConditionalDependency(definition, storedValues)) {
            rethrow;
          }
          // Preserve the normal schema-error path for unrelated invalid fields.
          // When a conditional source itself is malformed, re-establish the
          // trusted row and S043 dependency gates before returning a generic
          // unavailable result instead of the field-specific schema issue.
          await _requireRowAccess(
            transaction,
            moduleId: moduleId,
            docTypeName: docTypeName,
            operation: 'create',
            values: storedValues,
          );
          await _requireReadableConditionDependencies(
            transaction,
            definition,
            moduleId: moduleId,
            docTypeName: docTypeName,
          );
          throw const ExtensionStoreException(
            'LOCAL_CONDITION_UNAVAILABLE',
            'A conditional field could not be evaluated.',
          );
        }
        // Authorize the normalized proposal before probes whose outcomes depend
        // on other records (references, hierarchy, and uniqueness).
        await _requireRowAccess(
          transaction,
          moduleId: moduleId,
          docTypeName: docTypeName,
          operation: 'create',
          values: storedValues,
        );
        if (fieldPermissions != null) {
          await _requireSuppliedFieldRights(
            transaction,
            definition,
            values,
            operation: 'create',
            moduleId: moduleId,
            docTypeName: docTypeName,
          );
          await _requireOmittedRequiredFieldRights(
            transaction,
            definition,
            lifecycleInput,
            operation: 'create',
            moduleId: moduleId,
            docTypeName: docTypeName,
            prefix: '',
          );
        }
        await _validateConditionalRequiredFields(
          transaction,
          definition,
          storedValues,
          moduleId: moduleId,
          docTypeName: docTypeName,
        );
        await validateReferences(transaction, definition, storedValues, scope);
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
        final knownFields = definition.fields
            .map((field) => field.name)
            .toSet();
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
        _requireCalculatedReadDependencies(definition, readMask);
        if (fieldPermissions == null && readMask != null) {
          storedValues.removeWhere(
            (field, _) =>
                !readMask.contains(field) &&
                !(_enforceLocalIdentity && field == namingSeries?.field),
          );
        }
        final now = _clock().toUtc().toIso8601String();
        try {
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
        } on DatabaseException catch (error) {
          // SQLite reports both record-ID and unique-field collisions as
          // unique failures here. Keep the safe distinction generic; never
          // silently treat an uncertain retry as a successful insert.
          if (error.isUniqueConstraintError()) {
            throw const ExtensionStoreException(
              'UNIQUE_CONSTRAINT_VIOLATION',
              'A unique record value is already in use.',
            );
          }
          rethrow;
        }
        await auditEvents?.appendSuccess(
          transaction,
          action: 'record.create',
          targetKind: 'record',
          targetId: recordId,
          correlationId: correlationId,
        );
        await revisionHistory?.appendRevision(
          transaction,
          moduleId: moduleId,
          docTypeName: docTypeName,
          recordId: recordId,
          reason: 'record.create',
          previousRevision: null,
          currentRevision: 1,
          beforeValues: null,
          afterValues: storedValues,
          definition: definition,
          revisionId: _identityIds.newLocalIdentityId(),
          occurredAtUtc: DateTime.parse(now).toUtc(),
        );
        await _enqueueLifecycleEventsWithin(
          transaction,
          correlationId: correlationId,
          moduleId: moduleId,
          docTypeName: docTypeName,
          scope: scope,
          recordId: recordId,
          kind: LocalLifecycleEventKind.recordCreated,
        );
        final created = LocalExtensionRecord(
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
        return _projectRecord(
          transaction,
          created,
          definition,
          additionalReadMask: readMask,
        );
      }),
      correlationId: correlationId,
      targetId: recordId,
    );
  }

  @override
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
    _transactions.ensureOpen();
    final correlationId = _identityIds.newLocalIdentityId();
    await _captureAuthorizationDenial(
      () => _identity.requireLocalPermission('platform.records.update'),
      correlationId: correlationId,
      targetId: recordId,
    );
    scope.validate();
    if (expectedRevision < 1) throw ArgumentError.value(expectedRevision);
    return _captureAuthorizationDenial(
      () => _transactions.runRetryingWrite(
        (transaction) => _updateRecordWithin(
          transaction,
          moduleId: moduleId,
          docTypeName: docTypeName,
          recordId: recordId,
          scope: scope,
          expectedRevision: expectedRevision,
          values: values,
          readableFields: readableFields,
          writableFields: writableFields,
          creatableFields: creatableFields,
          correlationId: correlationId,
        ),
      ),
      correlationId: correlationId,
      targetId: recordId,
    );
  }

  Future<LocalExtensionRecord> _updateRecordWithin(
    Transaction transaction, {
    required String moduleId,
    required String docTypeName,
    required String recordId,
    required RecordScope scope,
    required int expectedRevision,
    required Map<String, dynamic> values,
    Iterable<String>? readableFields,
    Iterable<String>? writableFields,
    Iterable<String>? creatableFields,
    required String correlationId,
    // Executor-owned writes use the same authorized update path but stop the
    // source-change callback to keep the v1 mapping graph non-recursive.
    bool suppressDataMappingSourceChange = false,
  }) async {
    await _identity.requireLocalPermissionWithin(
      transaction,
      'platform.records.update',
    );
    final definition = DocTypeDefinition.fromJson(
      await _schema.loadActiveDocType(transaction, moduleId, docTypeName),
    );
    _schema.requireOperation(definition, 'update');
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
      if (_permissions != null) {
        throw const ExtensionStoreException(
          'LOCAL_RECORD_PERMISSION_DENIED',
          'The record is not available.',
        );
      }
      throw StateError('Record is not available in this scope.');
    }
    final current = decodeRecordRow(rows.single);
    await _requireShareAwareRowAccess(
      transaction,
      record: current,
      operation: 'update',
    );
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
    final lifecycle = definition.documentLifecycle;
    if (lifecycle != null) {
      final currentStateId = current.values[lifecycle.stateField];
      final currentState = lifecycle.state(
        currentStateId is String ? currentStateId : null,
      );
      if (currentState == null) {
        throw const ExtensionStoreException(
          'DOCUMENT_LIFECYCLE_INVALID',
          'The stored document lifecycle state is unavailable.',
        );
      }
      if (!currentState.mutable) {
        throw const ExtensionStoreException(
          'DOCUMENT_NOT_MUTABLE',
          'The current document lifecycle state does not permit edits.',
        );
      }
      if (values.containsKey(lifecycle.stateField)) {
        throw const ExtensionStoreException(
          'DOCUMENT_TRANSITION_REQUIRED',
          'Document state can change only through a declared transition.',
        );
      }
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
    if (_enforceLocalIdentity) {
      values = assignChildRowIdentities(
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
    _requireCalculatedReadDependencies(definition, effectiveReadMask);
    if (effectiveWriteMask != null &&
        (fieldPermissions == null || current.authorityState != 'LOCAL_ONLY')) {
      if (values.keys.any((field) => !effectiveWriteMask.contains(field))) {
        throw const ExtensionStoreException(
          'PERMISSION_DENIED',
          'This record contains fields that the current Host policy does not allow you to change.',
        );
      }
    }
    final mergedValues = fieldPermissions == null
        ? (Map<String, dynamic>.of(current.values)..addAll(values))
        : await _mergeFieldPolicyPatch(
            transaction,
            definition,
            current.values,
            values,
            moduleId: moduleId,
            docTypeName: docTypeName,
            prefix: '',
          );
    final malformedConditionSources = _malformedConditionalDependencyNames(
      definition,
      mergedValues,
    );
    if (malformedConditionSources.isNotEmpty) {
      final unknownFields = _conditionAuthorizationUnknownFields(
        definition,
        malformedConditionSources,
      );
      final rowCandidate = _buildUnknownConditionRowCandidate(
        definition,
        mergedValues,
        unknownFields,
        applyDefaults: false,
      );
      await _requireRowAccessWithUnknownFields(
        transaction,
        moduleId: moduleId,
        docTypeName: docTypeName,
        operation: 'update',
        values: rowCandidate,
        unknownFields: unknownFields,
      );
      if (fieldPermissions != null) {
        await _requireSuppliedFieldRights(
          transaction,
          definition,
          values,
          operation: 'update',
          moduleId: moduleId,
          docTypeName: docTypeName,
        );
      }
      await _requireReadableConditionDependencies(
        transaction,
        definition,
        moduleId: moduleId,
        docTypeName: docTypeName,
      );
      throw const ExtensionStoreException(
        'LOCAL_CONDITION_UNAVAILABLE',
        'A conditional field could not be evaluated.',
      );
    }
    // A partial update may omit persisted operands of a parent
    // expression. Evaluate those expressions against the merged record,
    // never against the patch alone. Keep the early validation scoped
    // to supplied fields and authoritative derived values; the complete
    // record is validated after the existing row and field gates.
    final hasParentExpression = definition.fields.any(
      (field) => field.calculation?.type == 'expression',
    );
    if (!hasParentExpression) {
      _schema.validatePayload(definition, values, partial: true);
    }
    final completeCandidate = definition.calculateValues(
      mergedValues,
      applyDefaults: false,
    );
    if (hasParentExpression) {
      final normalizedPatch = <String, dynamic>{
        for (final key in values.keys) key: completeCandidate[key],
        for (final field in definition.fields)
          if (field.calculation != null &&
              completeCandidate.containsKey(field.name))
            field.name: completeCandidate[field.name],
      };
      final issues = definition.validatePayload(normalizedPatch, partial: true);
      if (issues.isNotEmpty) {
        throw ExtensionStoreException('INVALID_RECORD', issues.join(', '));
      }
    }
    await _requireShareAwareRowAccess(
      transaction,
      record: current,
      operation: 'update',
      values: completeCandidate,
    );
    if (fieldPermissions != null) {
      await _requireSuppliedFieldRights(
        transaction,
        definition,
        values,
        operation: 'update',
        moduleId: moduleId,
        docTypeName: docTypeName,
      );
    }
    await _validateConditionalRequiredFields(
      transaction,
      definition,
      completeCandidate,
      moduleId: moduleId,
      docTypeName: docTypeName,
    );
    // Cross-field rules must see the full persisted record before a read
    // mask removes values the caller is not allowed to inspect.
    _schema.validatePayload(definition, completeCandidate, partial: true);
    await _validateHierarchyCandidate(
      transaction,
      definition,
      recordId: recordId,
      scope: scope,
      values: completeCandidate,
    );
    if (fieldPermissions == null) {
      if (effectiveReadMask case final readMask?) {
        mergedValues.removeWhere((field, _) => !readMask.contains(field));
      }
    }
    final calculatedValues = Map<String, dynamic>.of(
      definition.calculateValues(mergedValues, applyDefaults: false),
    );
    if (fieldPermissions == null) {
      if (effectiveReadMask case final readMask?) {
        calculatedValues.removeWhere((field, _) => !readMask.contains(field));
      }
    }
    _schema.validatePayload(definition, calculatedValues, partial: true);
    await validateReferences(transaction, definition, values, scope);
    await _validateUniqueConstraints(
      transaction,
      definition,
      calculatedValues,
      scope,
      excludingRecordId: recordId,
    );
    final currentValuesJson = canonicalJson(current.values);
    final nextValuesJson = canonicalJson(calculatedValues);
    final changedFieldNames = <String>[
      for (final field in definition.fields)
        if (canonicalJson(current.values[field.name]) !=
            canonicalJson(calculatedValues[field.name]))
          field.name,
    ];
    if (currentValuesJson == nextValuesJson &&
        current.schemaVersion == definition.schemaVersion &&
        _sameNullableStringSet(current.readableFields, effectiveReadMask) &&
        _sameNullableStringSet(current.writableFields, effectiveWriteMask) &&
        _sameNullableStringSet(current.creatableFields, effectiveCreateMask)) {
      // A semantic no-op must not advance revision/time, transition record
      // authority state, or append an S046 record.update event. Still
      // return a fresh current-policy projection from this transaction.
      return _projectRecord(
        transaction,
        current,
        definition,
        additionalReadMask: effectiveReadMask,
      );
    }
    final nextRevision = current.revision + 1;
    final now = _clock().toUtc().toIso8601String();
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
    await auditEvents?.appendSuccess(
      transaction,
      action: 'record.update',
      targetKind: 'record',
      targetId: recordId,
      correlationId: correlationId,
    );
    await revisionHistory?.appendRevision(
      transaction,
      moduleId: moduleId,
      docTypeName: docTypeName,
      recordId: recordId,
      reason: 'record.update',
      previousRevision: current.revision,
      currentRevision: nextRevision,
      beforeValues: current.values,
      afterValues: calculatedValues,
      definition: definition,
      revisionId: _identityIds.newLocalIdentityId(),
      occurredAtUtc: DateTime.parse(now).toUtc(),
    );
    await _enqueueLifecycleEventsWithin(
      transaction,
      correlationId: correlationId,
      moduleId: moduleId,
      docTypeName: docTypeName,
      scope: scope,
      recordId: recordId,
      kind: LocalLifecycleEventKind.recordUpdated,
    );
    final liveSourceRefresh = _dataMappingLiveSourceRefresh;
    if (!suppressDataMappingSourceChange &&
        changedFieldNames.isNotEmpty &&
        liveSourceRefresh != null) {
      final session = _identity.authenticatedLocalSession;
      if (session == null) {
        throw const ExtensionStoreException(
          'LOCAL_AUTH_REQUIRED',
          'An authenticated local actor is required for data mapping.',
        );
      }
      final sourceChange = LocalDataMappingSourceChangeEvent(
        event: LocalLifecycleEventEnvelope(
          logicalEventId: correlationId,
          correlationId: correlationId,
          kind: LocalLifecycleEventKind.recordUpdated,
          actorUserId: session.userId,
          target: LocalLifecycleEventTarget(
            organizationId: scope.organizationId,
            companyId: scope.companyId,
            branchId: scope.branchId,
            moduleId: moduleId,
            docTypeName: docTypeName,
            recordId: recordId,
          ),
        ),
        sourceSchemaVersion: definition.schemaVersion,
        sourceRevision: nextRevision,
        changedFieldNames: changedFieldNames,
      );
      await liveSourceRefresh.refreshWithin(transaction, sourceChange);
    }
    final updated = LocalExtensionRecord(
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
    return _projectRecord(
      transaction,
      updated,
      definition,
      additionalReadMask: effectiveReadMask,
    );
  }

  @override
  Future<LocalExtensionRecord> transitionDocument({
    required String moduleId,
    required String docTypeName,
    required String recordId,
    required RecordScope scope,
    required String transitionId,
    required int expectedRevision,
  }) async {
    _transactions.ensureOpen();
    final correlationId = _identityIds.newLocalIdentityId();
    await _captureAuthorizationDenial(
      () => _identity.requireLocalPermission('platform.records.update'),
      correlationId: correlationId,
      targetId: recordId,
    );
    scope.validate();
    if (expectedRevision < 1) throw ArgumentError.value(expectedRevision);
    return _captureAuthorizationDenial(
      () => _transactions.runRetryingWrite((transaction) async {
        await _identity.requireLocalPermissionWithin(
          transaction,
          'platform.records.update',
        );
        final definition = DocTypeDefinition.fromJson(
          await _schema.loadActiveDocType(transaction, moduleId, docTypeName),
        );
        _schema.requireOperation(definition, 'update');
        final lifecycle = definition.documentLifecycle;
        final transition = lifecycle?.transition(transitionId);
        if (lifecycle == null || transition == null) {
          throw const ExtensionStoreException(
            'DOCUMENT_TRANSITION_UNAVAILABLE',
            'The requested document transition is unavailable.',
          );
        }
        final identity = _identity;
        if (identity is! LocalIdentityRepository) {
          throw const ExtensionStoreException(
            'LOCAL_PERMISSION_DENIED',
            'The local lifecycle authorization provider is unavailable.',
          );
        }
        await identity.requireLocalLifecycleEdgePermission(
          moduleId: moduleId,
          permission: transition.permission,
          executor: transaction,
        );
        final rows = await transaction.query(
          _recordsTable,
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
        if (rows.isEmpty) {
          throw const ExtensionStoreException(
            'LOCAL_RECORD_PERMISSION_DENIED',
            'The record is not available.',
          );
        }
        final current = decodeRecordRow(rows.single);
        await _requireRowAccess(
          transaction,
          moduleId: moduleId,
          docTypeName: docTypeName,
          operation: 'update',
          values: current.values,
        );
        if (current.authorityState != 'LOCAL_ONLY' ||
            current.hostRevision != null ||
            current.pendingCommandId != null ||
            current.documentStatus != 0) {
          throw const ExtensionStoreException(
            'DOCUMENT_NOT_LOCAL',
            'Only an unqueued local document can use local transitions.',
          );
        }
        if (current.revision != expectedRevision) {
          throw const ExtensionStoreException(
            'REVISION_CONFLICT',
            'The document changed; reload before transitioning it.',
          );
        }
        final currentStateId = current.values[lifecycle.stateField];
        final currentState = lifecycle.state(
          currentStateId is String ? currentStateId : null,
        );
        if (currentState == null) {
          throw const ExtensionStoreException(
            'DOCUMENT_LIFECYCLE_INVALID',
            'The stored document lifecycle state is unavailable.',
          );
        }
        if (currentState.id != transition.from) {
          throw const ExtensionStoreException(
            'DOCUMENT_TRANSITION_NOT_ALLOWED',
            'The requested transition is not allowed from the current state.',
          );
        }
        final stateField = definition.fields.firstWhere(
          (field) => field.name == lifecycle.stateField,
        );
        if (fieldPermissions != null &&
            !await _allowsField(
              transaction,
              moduleId: moduleId,
              docTypeName: docTypeName,
              fieldPath: stateField.name,
              operation: 'update',
            )) {
          throw _fieldPermissionDenied();
        }
        final candidate = Map<String, dynamic>.of(current.values)
          ..[lifecycle.stateField] = transition.to;
        final calculated = definition.calculateValues(
          candidate,
          applyDefaults: false,
        );
        _schema.validatePayload(definition, calculated);
        await _requireRowAccess(
          transaction,
          moduleId: moduleId,
          docTypeName: docTypeName,
          operation: 'update',
          values: calculated,
        );
        await _validateConditionalRequiredFields(
          transaction,
          definition,
          calculated,
          moduleId: moduleId,
          docTypeName: docTypeName,
        );
        await _validateUniqueConstraints(
          transaction,
          definition,
          calculated,
          scope,
          excludingRecordId: recordId,
        );
        final nextRevision = current.revision + 1;
        final now = _clock().toUtc().toIso8601String();
        final changed = await transaction.update(
          _recordsTable,
          {
            'data_json': canonicalJson(calculated),
            'revision': nextRevision,
            'updated_at_utc': now,
          },
          where: '''record_id = ? AND module_id = ? AND doctype_name = ?
            AND organization_id = ? AND company_id = ? AND branch_id = ?
            AND revision = ? AND document_status = 0
            AND authority_state = 'LOCAL_ONLY'
            AND pending_command_id IS NULL AND is_deleted = 0''',
          whereArgs: [
            recordId,
            moduleId,
            docTypeName,
            scope.organizationId,
            scope.companyId,
            scope.branchId,
            expectedRevision,
          ],
        );
        if (changed != 1) {
          throw const ExtensionStoreException(
            'REVISION_CONFLICT',
            'The document changed while its transition was being saved.',
          );
        }
        await auditEvents?.appendSuccess(
          transaction,
          action: 'record.update',
          targetKind: 'record',
          targetId: recordId,
          correlationId: correlationId,
        );
        await revisionHistory?.appendRevision(
          transaction,
          moduleId: moduleId,
          docTypeName: docTypeName,
          recordId: recordId,
          reason: 'record.update',
          previousRevision: current.revision,
          currentRevision: nextRevision,
          beforeValues: current.values,
          afterValues: calculated,
          definition: definition,
          revisionId: _identityIds.newLocalIdentityId(),
          occurredAtUtc: DateTime.parse(now).toUtc(),
        );
        await _enqueueLifecycleEventsWithin(
          transaction,
          correlationId: correlationId,
          moduleId: moduleId,
          docTypeName: docTypeName,
          scope: scope,
          recordId: recordId,
          kind: LocalLifecycleEventKind.recordTransitioned,
        );
        final transitioned = LocalExtensionRecord(
          recordId: recordId,
          moduleId: moduleId,
          docTypeName: docTypeName,
          scope: scope,
          schemaVersion: definition.schemaVersion,
          revision: nextRevision,
          values: Map.unmodifiable(calculated),
          updatedAtUtc: DateTime.parse(now),
          documentStatus: current.documentStatus,
          authorityState: 'LOCAL_ONLY',
          readableFields: current.readableFields,
          writableFields: current.writableFields,
          creatableFields: current.creatableFields,
        );
        return _projectRecord(
          transaction,
          transitioned,
          definition,
          additionalReadMask: current.readableFields,
        );
      }),
      correlationId: correlationId,
      targetId: recordId,
    );
  }

  @override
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
  }) async {
    _transactions.ensureOpen();
    scope.validate();
    if (!_enforceLocalIdentity) throw _sharedOperationUnavailable();
    final isUpdate = expectedRevision != null;
    final requestedKind = isUpdate ? 'record.updateFields' : 'record.lookup';
    if (recordId.trim().isEmpty ||
        recordId.length > 128 ||
        operationId.trim().isEmpty ||
        operationId.length > 128 ||
        operationVersion < 1 ||
        operationVersion > 255 ||
        (isUpdate && (expectedRevision < 1 || values.isEmpty)) ||
        (!isUpdate && values.isNotEmpty)) {
      throw _sharedOperationUnavailable();
    }
    final permission = isUpdate
        ? 'platform.records.update'
        : 'platform.records.read';
    final correlationId = _identityIds.newLocalIdentityId();
    await _captureAuthorizationDenial(
      () => _identity.requireLocalPermission(permission),
      correlationId: correlationId,
      targetId: recordId,
    );
    Future<LocalSharedOperationResult> execute(
      DatabaseExecutor transaction,
    ) async {
      await _identity.requireLocalPermissionWithin(transaction, permission);
      final policy = sharedOperationPolicy;
      if (policy == null) throw _sharedOperationUnavailable();
      final packageDefinition = await policy.requireSharedOperation(
        executor: transaction,
        sourceModuleId: sourceModuleId,
        sourceDocTypeName: sourceDocTypeName,
        targetModuleId: targetModuleId,
        targetDocTypeName: targetDocTypeName,
        operationId: operationId,
        operationVersion: operationVersion,
        operationKind: requestedKind,
      );
      late final DocTypeDefinition definition;
      try {
        definition = DocTypeDefinition.fromJson(
          await _schema.loadActiveDocType(
            transaction,
            targetModuleId,
            targetDocTypeName,
          ),
        );
      } on Object {
        throw _sharedOperationUnavailable();
      }
      if (canonicalJson(
            definition.sharedOperations.map((item) => item.toJson()).toList(),
          ) !=
          canonicalJson(
            packageDefinition.sharedOperations
                .map((item) => item.toJson())
                .toList(),
          )) {
        throw _sharedOperationUnavailable();
      }
      try {
        _schema.requireOperation(definition, isUpdate ? 'update' : 'read');
      } on Object {
        throw _sharedOperationUnavailable();
      }
      final operation = definition.sharedOperations.firstWhere(
        (item) =>
            item.id == operationId &&
            item.version == operationVersion &&
            item.kind == requestedKind,
      );
      if (isUpdate) {
        final allowed = operation.fields.toSet();
        if (values.length > 32 ||
            values.keys.any((field) => !allowed.contains(field))) {
          throw _sharedOperationUnavailable();
        }
        try {
          if (utf8.encode(canonicalJson(values)).length > 64 * 1024) {
            throw _sharedOperationUnavailable();
          }
        } on ExtensionStoreException {
          rethrow;
        } on Object {
          throw _sharedOperationUnavailable();
        }
      }
      final rows = await transaction.query(
        _recordsTable,
        where: '''record_id = ? AND module_id = ? AND doctype_name = ?
            AND organization_id = ? AND company_id = ?
            AND branch_id = ? AND is_deleted = 0
            ${_enforceLocalIdentity ? "AND authority_state = 'LOCAL_ONLY' AND pending_command_id IS NULL" : ''}''',
        whereArgs: [
          recordId,
          targetModuleId,
          targetDocTypeName,
          scope.organizationId,
          scope.companyId,
          scope.branchId,
        ],
        limit: 1,
      );
      if (rows.isEmpty) throw _sharedOperationUnavailable();
      final current = decodeRecordRow(rows.single);
      await _requireRowAccess(
        transaction,
        moduleId: targetModuleId,
        docTypeName: targetDocTypeName,
        operation: isUpdate ? 'update' : 'read',
        values: current.values,
      );
      if (isUpdate) _validateSharedPayload(definition, values);
      if (!isUpdate) {
        final projected = await _projectRecord(
          transaction,
          current,
          definition,
        );
        return LocalSharedOperationResult(
          recordId: projected.recordId,
          revision: projected.revision,
          values: Map.unmodifiable(projected.values),
        );
      }
      if (transaction is! Transaction) {
        throw _sharedOperationUnavailable();
      }
      final writeTransaction = transaction;
      final lifecycle = definition.documentLifecycle;
      final lifecycleStateId = lifecycle == null
          ? null
          : current.values[lifecycle.stateField];
      final lifecycleState = lifecycle?.state(
        lifecycleStateId is String ? lifecycleStateId : null,
      );
      if (current.pendingCommandId != null ||
          current.documentStatus != 0 ||
          (lifecycle != null &&
              (lifecycleState == null ||
                  !lifecycleState.mutable ||
                  values.containsKey(lifecycle.stateField))) ||
          (current.authorityState == 'CONFLICT' &&
              (current.conflictValues == null ||
                  current.conflictRevision == null ||
                  current.conflictRevision != current.hostRevision))) {
        throw _sharedOperationUnavailable();
      }
      if (current.revision != expectedRevision) {
        throw const ExtensionStoreException(
          'REVISION_CONFLICT',
          'The target record changed; reload before applying the operation.',
        );
      }
      final priorValues = Map<String, dynamic>.of(current.values);
      final merged = fieldPermissions == null
          ? (Map<String, dynamic>.of(priorValues)..addAll(values))
          : await _mergeFieldPolicyPatch(
              writeTransaction,
              definition,
              priorValues,
              values,
              moduleId: targetModuleId,
              docTypeName: targetDocTypeName,
              prefix: '',
            );
      late final Map<String, dynamic> candidate;
      try {
        candidate = definition.calculateValues(merged, applyDefaults: false);
      } on Object {
        throw _sharedOperationUnavailable();
      }
      await _requireRowAccess(
        writeTransaction,
        moduleId: targetModuleId,
        docTypeName: targetDocTypeName,
        operation: 'update',
        values: candidate,
      );
      if (fieldPermissions != null) {
        await _requireSuppliedFieldRights(
          writeTransaction,
          definition,
          values,
          operation: 'update',
          moduleId: targetModuleId,
          docTypeName: targetDocTypeName,
        );
      }
      try {
        await _validateConditionalRequiredFields(
          writeTransaction,
          definition,
          candidate,
          moduleId: targetModuleId,
          docTypeName: targetDocTypeName,
        );
      } on ExtensionStoreException catch (error) {
        if (error.code == 'LOCAL_FIELD_PERMISSION_DENIED') rethrow;
        throw _sharedOperationUnavailable();
      }
      _validateSharedPayload(definition, candidate);
      await validateReferences(writeTransaction, definition, values, scope);
      try {
        await _validateUniqueConstraints(
          writeTransaction,
          definition,
          candidate,
          scope,
          excludingRecordId: recordId,
        );
      } on ExtensionStoreException {
        throw _sharedOperationUnavailable();
      }
      if (canonicalJson(current.values) == canonicalJson(candidate)) {
        return LocalSharedOperationResult(
          recordId: current.recordId,
          revision: current.revision,
        );
      }
      final nextRevision = current.revision + 1;
      final now = _clock().toUtc().toIso8601String();
      final changed = await writeTransaction.update(
        _recordsTable,
        {
          'data_json': canonicalJson(candidate),
          'schema_version': definition.schemaVersion,
          'revision': nextRevision,
          'pending_command_id': null,
          'authority_state': 'LOCAL_ONLY',
          'conflict_revision': null,
          'conflict_data_json': null,
          'updated_at_utc': now,
        },
        where: '''record_id = ? AND module_id = ? AND doctype_name = ?
            AND organization_id = ? AND company_id = ? AND branch_id = ?
            AND revision = ? AND is_deleted = 0''',
        whereArgs: [
          recordId,
          targetModuleId,
          targetDocTypeName,
          scope.organizationId,
          scope.companyId,
          scope.branchId,
          expectedRevision,
        ],
      );
      if (changed != 1) {
        throw const ExtensionStoreException(
          'REVISION_CONFLICT',
          'The target record changed while the operation was being applied.',
        );
      }
      await auditEvents?.appendSuccess(
        writeTransaction,
        action: 'record.update',
        targetKind: 'record',
        targetId: recordId,
        correlationId: correlationId,
      );
      await revisionHistory?.appendRevision(
        writeTransaction,
        moduleId: targetModuleId,
        docTypeName: targetDocTypeName,
        recordId: recordId,
        reason: 'record.update',
        previousRevision: current.revision,
        currentRevision: nextRevision,
        beforeValues: current.values,
        afterValues: candidate,
        definition: definition,
        revisionId: _identityIds.newLocalIdentityId(),
        occurredAtUtc: DateTime.parse(now).toUtc(),
      );
      return LocalSharedOperationResult(
        recordId: current.recordId,
        revision: nextRevision,
      );
    }

    return _captureAuthorizationDenial(
      () => isUpdate
          ? _transactions.runRetryingWrite(execute)
          : _transactions.runReadTransaction(execute),
      correlationId: correlationId,
      targetId: recordId,
    );
  }

  ExtensionStoreException _sharedOperationUnavailable() =>
      const ExtensionStoreException(
        'SHARED_OPERATION_UNAVAILABLE',
        'The local operation is unavailable for the current workspace policy.',
      );

  void _validateSharedPayload(
    DocTypeDefinition definition,
    Map<String, dynamic> values,
  ) {
    try {
      _schema.validatePayload(definition, values, partial: true);
    } on Object {
      throw _sharedOperationUnavailable();
    }
  }

  @override
  Future<void> validateReferences(
    DatabaseExecutor transaction,
    DocTypeDefinition definition,
    Map<String, dynamic> values,
    RecordScope scope,
  ) async {
    for (final reference in definition.referencesIn(values)) {
      final targetModuleId = reference.targetModuleId ?? definition.moduleId;
      if (reference.targetModuleId != null) {
        await _identity.requireLocalPermissionWithin(
          transaction,
          'platform.records.read',
        );
        final policy = sharedOperationPolicy;
        if (policy == null) throw _sharedOperationUnavailable();
        await policy.resolveQualifiedReferenceTarget(
          executor: transaction,
          sourceModuleId: definition.moduleId,
          sourceDocTypeName: definition.name,
          targetModuleId: targetModuleId,
          targetDocTypeName: reference.targetDocType,
        );
      } else {
        await _identity.requireLocalPermissionWithin(
          transaction,
          'platform.records.read',
        );
      }
      final targets = await transaction.query(
        _recordsTable,
        where: '''record_id = ? AND module_id = ? AND doctype_name = ?
          AND organization_id = ? AND company_id = ? AND branch_id = ?
          AND is_deleted = 0
          ${_enforceLocalIdentity ? "AND authority_state = 'LOCAL_ONLY' AND pending_command_id IS NULL" : ''}''',
        whereArgs: [
          reference.recordId,
          targetModuleId,
          reference.targetDocType,
          scope.organizationId,
          scope.companyId,
          scope.branchId,
        ],
        limit: 1,
      );
      if (targets.isEmpty) {
        if (reference.targetModuleId != null) {
          throw _sharedOperationUnavailable();
        }
        throw _unavailableReference();
      }
      try {
        await _requireRowAccess(
          transaction,
          moduleId: targetModuleId,
          docTypeName: reference.targetDocType,
          operation: 'read',
          values: decodeRecordRow(targets.single).values,
        );
      } on ExtensionStoreException catch (error) {
        if (error.code == 'LOCAL_RECORD_PERMISSION_DENIED') {
          if (reference.targetModuleId != null) {
            throw _sharedOperationUnavailable();
          }
          throw _unavailableReference();
        }
        rethrow;
      }
    }
  }

  ExtensionStoreException _unavailableReference() =>
      const ExtensionStoreException(
        'INVALID_REFERENCE',
        'The reference target is unavailable.',
      );

  Future<Map<String, String?>> _loadHierarchyParents(
    DatabaseExecutor executor,
    DocTypeDefinition definition,
    RecordScope scope, {
    bool requireReadableParentField = false,
  }) async {
    if (requireReadableParentField) {
      await _requireHierarchyFieldReadable(
        executor,
        definition,
        definition.hierarchy!.parentField,
      );
    }
    final conditions = <String>[
      '''module_id = ? AND doctype_name = ? AND organization_id = ?
        AND company_id = ? AND branch_id = ? AND is_deleted = 0''',
    ];
    if (_enforceLocalIdentity) {
      conditions.add(
        "authority_state = 'LOCAL_ONLY' AND pending_command_id IS NULL",
      );
    }
    final rows = await executor.query(
      _recordsTable,
      columns: const ['record_id', 'data_json', 'module_id', 'doctype_name'],
      where: conditions.join(' AND '),
      whereArgs: [
        definition.moduleId,
        definition.name,
        scope.organizationId,
        scope.companyId,
        scope.branchId,
      ],
    );
    final hierarchy = definition.hierarchy!;
    final parents = <String, String?>{};
    for (final row in rows) {
      try {
        await _requireRowAccess(
          executor,
          moduleId: row['module_id']! as String,
          docTypeName: row['doctype_name']! as String,
          operation: 'read',
          values: decodeStoredMap(row['data_json']),
        );
      } on ExtensionStoreException catch (error) {
        if (error.code == 'LOCAL_RECORD_PERMISSION_DENIED') continue;
        rethrow;
      }
      final recordId = row['record_id']! as String;
      if (parents.length >= _maxHierarchyNodes) {
        throw const ExtensionStoreException(
          'HIERARCHY_NODE_LIMIT',
          'This hierarchy exceeds the supported traversal limit.',
        );
      }
      final values = decodeStoredMap(row['data_json']);
      final parent = values[hierarchy.parentField];
      if (parent != null && parent is! String) {
        throw const ExtensionStoreException(
          'INVALID_HIERARCHY',
          'A stored hierarchy parent value is invalid.',
        );
      }
      parents[recordId] = parent as String?;
    }
    if (_permissions != null) {
      // A hierarchy edge to an excluded row is treated as an opaque root for
      // this view; never reveal the excluded parent through a traversal error.
      for (final id in parents.keys.toList(growable: false)) {
        final parent = parents[id];
        if (parent != null && !parents.containsKey(parent)) parents[id] = null;
      }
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

  Future<void> _validateUniqueConstraints(
    Transaction transaction,
    DocTypeDefinition definition,
    Map<String, dynamic> values,
    RecordScope scope, {
    String? excludingRecordId,
  }) async {
    if (definition.uniqueConstraints.isEmpty) return;
    final rows = await transaction.query(
      _recordsTable,
      columns: const ['record_id', 'data_json'],
      where: '''module_id=? AND doctype_name=? AND organization_id=?
        AND company_id=? AND branch_id=? AND is_deleted=0''',
      whereArgs: [
        definition.moduleId,
        definition.name,
        scope.organizationId,
        scope.companyId,
        scope.branchId,
      ],
    );
    for (final constraint in definition.uniqueConstraints) {
      final candidate = _uniqueConstraintKey(constraint, values);
      if (candidate == null) continue;
      for (final row in rows) {
        if (row['record_id'] == excludingRecordId) continue;
        final existing = _decodeConstraintRecord(row['data_json']);
        if (_uniqueConstraintKey(constraint, existing) == candidate) {
          throw const ExtensionStoreException(
            'UNIQUE_CONSTRAINT_VIOLATION',
            'A record with the same value already exists for a declared unique constraint.',
          );
        }
      }
    }
  }

  String? _uniqueConstraintKey(
    UniqueConstraintDefinition constraint,
    Map<String, dynamic> values,
  ) {
    final components = <Map<String, Object?>>[];
    for (final name in constraint.fields) {
      if (!values.containsKey(name) || values[name] == null) {
        // S009 uses NULLS DISTINCT: any null component opts out.
        return null;
      }
      final value = values[name];
      final normalized = value is String && constraint.collation == 'unicode_ci'
          ? value.trim().toLowerCase()
          : value;
      components.add({
        'type': value.runtimeType.toString(),
        'value': normalized,
      });
    }
    return canonicalJson(components);
  }

  Map<String, dynamic> _decodeConstraintRecord(Object? raw) {
    try {
      final decoded = jsonDecode(raw! as String);
      if (decoded is! Map) throw const FormatException();
      return Map<String, dynamic>.from(decoded);
    } catch (_) {
      throw const ExtensionStoreException(
        'INVALID_STORED_RECORD',
        'A stored record cannot be evaluated against the declared constraints.',
      );
    }
  }

  @override
  Future<List<LocalExtensionRecord>> getHierarchyDescendants({
    required String moduleId,
    required String docTypeName,
    required String recordId,
    required RecordScope scope,
    Set<String>? readableFields,
  }) async {
    _transactions.ensureOpen();
    await _identity.requireLocalPermission('platform.records.read');
    scope.validate();
    final definition = DocTypeDefinition.fromJson(
      await _transactions.withDatabaseExecutor(
        (executor) =>
            _schema.loadActiveDocType(executor, moduleId, docTypeName),
      ),
    );
    _schema.requireOperation(definition, 'read');
    final hierarchy = definition.hierarchy;
    if (hierarchy == null) {
      throw const ExtensionStoreException(
        'HIERARCHY_NOT_CONFIGURED',
        'This DocType has no declared hierarchy.',
      );
    }
    final parents = await _transactions.withDatabaseExecutor(
      (executor) => _loadHierarchyParents(
        executor,
        definition,
        scope,
        requireReadableParentField: true,
      ),
    );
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
    if (_enforceLocalIdentity) {
      recordConditions.add(
        "authority_state = 'LOCAL_ONLY' AND pending_command_id IS NULL",
      );
    }
    final rows = await _transactions.withDatabaseExecutor(
      (executor) => executor.query(
        _recordsTable,
        where: recordConditions.join(' AND '),
        whereArgs: [
          moduleId,
          docTypeName,
          scope.organizationId,
          scope.companyId,
          scope.branchId,
        ],
      ),
    );
    final scopedRows = {
      for (final row in rows) row['record_id'] as String: row,
    };
    final byId = {
      for (final id in descendants)
        if (scopedRows[id] != null) id: scopedRows[id]!,
    };
    final projected = <LocalExtensionRecord>[];
    for (final id in descendants) {
      final row = byId[id];
      if (row == null) continue;
      final record = decodeRecordRow(row);
      if (fieldPermissions == null) {
        final visibleFields =
            readableFields ??
            definition.fields
                .where((field) => field.readPermission == null)
                .map((field) => field.name)
                .toSet();
        projected.add(_projectHierarchyRecord(record, visibleFields));
      } else {
        projected.add(
          await _transactions.withDatabaseExecutor(
            (executor) => _projectRecord(
              executor,
              record,
              definition,
              additionalReadMask: readableFields,
            ),
          ),
        );
      }
    }
    return List.unmodifiable(projected);
  }

  @override
  Future<List<LocalExtensionRecord>> listHierarchyParentCandidates({
    required String moduleId,
    required String docTypeName,
    required RecordScope scope,
    String? currentRecordId,
  }) async {
    _transactions.ensureOpen();
    await _identity.requireLocalPermission('platform.records.read');
    scope.validate();
    final definition = DocTypeDefinition.fromJson(
      await _transactions.withDatabaseExecutor(
        (executor) =>
            _schema.loadActiveDocType(executor, moduleId, docTypeName),
      ),
    );
    _schema.requireOperation(definition, 'read');
    final hierarchy = definition.hierarchy;
    if (hierarchy == null) {
      throw const ExtensionStoreException(
        'HIERARCHY_NOT_CONFIGURED',
        'This DocType has no declared hierarchy.',
      );
    }
    final parents = await _transactions.withDatabaseExecutor(
      (executor) => _loadHierarchyParents(
        executor,
        definition,
        scope,
        requireReadableParentField: true,
      ),
    );
    _validateHierarchyGraph(parents, hierarchy);
    var candidateId = currentRecordId ?? _identityIds.newLocalIdentityId();
    while (currentRecordId == null && parents.containsKey(candidateId)) {
      candidateId = _identityIds.newLocalIdentityId();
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

  Future<void> _requireShareAwareRowAccess(
    DatabaseExecutor executor, {
    required LocalExtensionRecord record,
    required String operation,
    Map<String, dynamic>? values,
  }) async {
    final permissions = _permissions;
    if (permissions == null) return;
    final allowed = await permissions.rowAccessAllowsShareWithUnknownFields(
      executor,
      moduleId: record.moduleId,
      docTypeName: record.docTypeName,
      operation: operation,
      values: values ?? record.values,
      unknownFields: const {},
    );
    if (allowed) return;
    final sharing = _sharingRepository;
    final session = _identity.authenticatedLocalSession;
    if (sharing != null &&
        session != null &&
        await sharing.permitsSharedOperationWithin(
          executor,
          target: LocalRecordSharingTarget(
            workspaceId: session.workspaceId,
            moduleId: record.moduleId,
            docTypeName: record.docTypeName,
            recordId: record.recordId,
            scope: record.scope,
          ),
          operation: operation == 'read' ? 'read' : 'write',
        )) {
      return;
    }
    throw const ExtensionStoreException(
      'LOCAL_RECORD_PERMISSION_DENIED',
      'The record is not available.',
    );
  }

  Future<void> _requireRowAccess(
    DatabaseExecutor executor, {
    required String moduleId,
    required String docTypeName,
    required String operation,
    required Map<String, dynamic> values,
  }) =>
      _permissions?.requireRowAccess(
        executor,
        moduleId: moduleId,
        docTypeName: docTypeName,
        operation: operation,
        values: values,
      ) ??
      Future<void>.value();

  Future<void> _requireRowAccessWithUnknownFields(
    DatabaseExecutor executor, {
    required String moduleId,
    required String docTypeName,
    required String operation,
    required Map<String, dynamic> values,
    required Set<String> unknownFields,
  }) =>
      _permissions?.requireRowAccessWithUnknownFields(
        executor,
        moduleId: moduleId,
        docTypeName: docTypeName,
        operation: operation,
        values: values,
        unknownFields: unknownFields,
      ) ??
      Future<void>.value();

  Future<bool> _allowsField(
    DatabaseExecutor? executor, {
    required String moduleId,
    required String docTypeName,
    required String fieldPath,
    required String operation,
  }) {
    final permissions = fieldPermissions;
    if (permissions == null) return Future<bool>.value(true);
    if (executor != null &&
        permissions is LocalRecordFieldTransactionPermissionPort) {
      return permissions.allowsFieldWithin(
        executor,
        moduleId: moduleId,
        docTypeName: docTypeName,
        fieldPath: fieldPath,
        operation: operation,
        metadataCache: _transactionMetadataCache,
      );
    }
    return permissions.allowsField(
      moduleId: moduleId,
      docTypeName: docTypeName,
      fieldPath: fieldPath,
      operation: operation,
    );
  }

  Future<void> _requireSuppliedFieldRights(
    DatabaseExecutor executor,
    DocTypeDefinition definition,
    Map<String, dynamic> supplied, {
    required String operation,
    String prefix = '',
    required String moduleId,
    required String docTypeName,
  }) async {
    final fields = prefix.isEmpty
        ? definition.fields
        : _fieldDefinitionAtPath(definition, prefix)?.childDocType?.fields ??
              const <FieldDefinition>[];
    for (final entry in supplied.entries) {
      if (entry.key == childRowIdentityKey) continue;
      final matches = fields.where((field) => field.name == entry.key);
      if (matches.length != 1) throw _fieldPermissionDenied();
      final field = matches.single;
      final fieldPath = prefix.isEmpty ? field.name : '$prefix.${field.name}';
      if (field.readOnly ||
          field.calculation != null ||
          !await _allowsField(
            executor,
            moduleId: moduleId,
            docTypeName: docTypeName,
            fieldPath: fieldPath,
            operation: operation,
          )) {
        throw _fieldPermissionDenied();
      }
      if (field.childDocType != null && entry.value is List) {
        for (final rawChild in entry.value as List) {
          if (rawChild is! Map) throw _fieldPermissionDenied();
          await _requireSuppliedChildFieldRights(
            executor,
            definition,
            field.childDocType!,
            Map<String, dynamic>.from(rawChild),
            operation: operation,
            prefix: fieldPath,
            moduleId: moduleId,
            docTypeName: docTypeName,
          );
        }
      }
    }
  }

  Future<void> _validateConditionalRequiredFields(
    DatabaseExecutor executor,
    DocTypeDefinition definition,
    Map<String, dynamic> values, {
    required String moduleId,
    required String docTypeName,
  }) async {
    if (definition.formFieldConditions.isEmpty) return;
    await _requireReadableConditionDependencies(
      executor,
      definition,
      moduleId: moduleId,
      docTypeName: docTypeName,
    );
    final fields = {for (final field in definition.fields) field.name: field};
    void preflightConditionExpression(FormFieldConditionExpression expression) {
      if (expression.op == 'and' || expression.op == 'or') {
        for (final child in expression.children) {
          preflightConditionExpression(child);
        }
        return;
      }
      expression.evaluate(values, fields);
    }

    try {
      // Validate every expression and every leaf across the complete
      // DocType before any missing-required result can short-circuit later
      // conditions. This includes enabledWhen and static-required targets.
      for (final condition in definition.formFieldConditions) {
        for (final expression in condition.expressions) {
          preflightConditionExpression(expression);
        }
      }
    } on ContractError {
      throw const ExtensionStoreException(
        'LOCAL_CONDITION_UNAVAILABLE',
        'A conditional field could not be evaluated.',
      );
    }

    for (final condition in definition.formFieldConditions) {
      late final bool conditionRequiresValue;
      try {
        conditionRequiresValue = condition.isRequired(values, fields);
      } on ContractError {
        throw const ExtensionStoreException(
          'LOCAL_CONDITION_UNAVAILABLE',
          'A conditional field could not be evaluated.',
        );
      }
      if (!conditionRequiresValue) continue;
      final value = values[condition.field];
      if (value == null ||
          (value is String && value.trim().isEmpty) ||
          (value is List && value.isEmpty)) {
        throw const ExtensionStoreException(
          'REQUIRED_FIELD_MISSING',
          'A required field is missing.',
        );
      }
    }
  }

  Future<void> _requireReadableConditionDependencies(
    DatabaseExecutor executor,
    DocTypeDefinition definition, {
    required String moduleId,
    required String docTypeName,
  }) async {
    for (final dependency in _conditionDependencyNames(definition)) {
      if (!await _allowsField(
        executor,
        moduleId: moduleId,
        docTypeName: docTypeName,
        fieldPath: dependency,
        operation: 'read',
      )) {
        throw _fieldPermissionDenied();
      }
    }
  }

  Set<String> _conditionDependencyNames(DocTypeDefinition definition) => {
    for (final condition in definition.formFieldConditions)
      for (final expression in condition.expressions)
        ...expression.referencedFields,
  };

  bool _hasMalformedConditionalDependency(
    DocTypeDefinition definition,
    Map<String, dynamic> values,
  ) => _malformedConditionalDependencyNames(definition, values).isNotEmpty;

  Set<String> _malformedConditionalDependencyNames(
    DocTypeDefinition definition,
    Map<String, dynamic> values,
  ) {
    if (definition.formFieldConditions.isEmpty) return const {};
    final fields = {for (final field in definition.fields) field.name: field};
    final malformed = <String>{};
    for (final dependency in _conditionDependencyNames(definition)) {
      final field = fields[dependency];
      final value = values[dependency];
      if (field == null || value == null) continue;
      if (!_isTypedConditionalDependency(field, value)) {
        malformed.add(dependency);
      }
    }
    return malformed;
  }

  Set<String> _conditionAuthorizationUnknownFields(
    DocTypeDefinition definition,
    Set<String> malformedSources,
  ) {
    final affected = <String>{...malformedSources};
    var changed = true;
    while (changed) {
      changed = false;
      for (final field in definition.fields) {
        final calculation = field.calculation;
        if (calculation == null || affected.contains(field.name)) continue;
        final dependencies = _calculationDependencies(calculation);
        if (dependencies.any(
          (dependency) => affected.any(
            (source) =>
                dependency == source || dependency.startsWith('$source.'),
          ),
        )) {
          changed = affected.add(field.name) || changed;
        }
      }
    }
    return affected;
  }

  Map<String, dynamic> _buildUnknownConditionRowCandidate(
    DocTypeDefinition definition,
    Map<String, dynamic> rawValues,
    Set<String> unknownFields, {
    required bool applyDefaults,
    DateTime? now,
  }) {
    final unknownCalculations = definition.fields
        .where(
          (field) =>
              field.calculation != null && unknownFields.contains(field.name),
        )
        .map((field) => field.name)
        .toSet();
    // Keep defaults and calculations independent of malformed condition
    // sources exact for S042, while excluding only calculations that consume
    // those sources (directly or through another calculated field).
    final safeDefinition = _definitionWithoutCalculations(
      definition,
      unknownCalculations,
    );
    final values = Map<String, dynamic>.of(rawValues)
      ..removeWhere((name, _) => unknownCalculations.contains(name));
    return safeDefinition.calculateValues(
      values,
      applyDefaults: applyDefaults,
      now: now,
    );
  }

  DocTypeDefinition _definitionWithoutCalculations(
    DocTypeDefinition definition,
    Set<String> omittedCalculations,
  ) => DocTypeDefinition(
    name: definition.name,
    moduleId: definition.moduleId,
    schemaVersion: definition.schemaVersion,
    kind: definition.kind,
    label: definition.label,
    labelKey: definition.labelKey,
    operations: definition.operations,
    permissions: definition.permissions,
    fields: [
      for (final field in definition.fields)
        FieldDefinition(
          name: field.name,
          type: field.type,
          required: field.required,
          label: field.label,
          labelKey: field.labelKey,
          readPermission: field.readPermission,
          writePermission: field.writePermission,
          minLength: field.minLength,
          maxLength: field.maxLength,
          minValue: field.minValue,
          maxValue: field.maxValue,
          precision: field.precision,
          pattern: field.pattern,
          defaultValue: field.defaultValue,
          defaultContext: field.defaultContext,
          readOnly: field.readOnly,
          description: field.description,
          descriptionKey: field.descriptionKey,
          enumValues: field.enumValues,
          enumLabels: field.enumLabels,
          enumLabelKeys: field.enumLabelKeys,
          referenceTo: field.referenceTo,
          childDocType: field.childDocType,
          calculation: omittedCalculations.contains(field.name)
              ? null
              : field.calculation,
        ),
    ],
    listColumns: definition.listColumns,
    formFields: definition.formFields,
    formSections: definition.formSections,
    formFieldConditions: definition.formFieldConditions,
    detailFields: definition.detailFields,
    pageTitle: definition.pageTitle,
    pageTitleKey: definition.pageTitleKey,
    pageIcon: definition.pageIcon,
    pageOrder: definition.pageOrder,
    migrations: definition.migrations,
    namingSeries: definition.namingSeries,
    businessOperations: definition.businessOperations,
    crossFieldValidations: definition.crossFieldValidations,
    uniqueConstraints: definition.uniqueConstraints,
    hierarchy: definition.hierarchy,
  );

  bool _isTypedConditionalDependency(FieldDefinition field, Object value) {
    // Keep the malformed-input check aligned with
    // FormFieldConditionExpression's typed source validation. Empty text is a
    // distinct, valid condition value even when ordinary schema validation
    // rejects it for a required field.
    switch (field.type) {
      case 'text':
      case 'long_text':
        return value is String &&
            (value.isEmpty || field.validate(value) == null);
      case 'integer':
        return value is int && field.validate(value) == null;
      case 'decimal':
        return value is num && value.isFinite && field.validate(value) == null;
      case 'date':
      case 'datetime':
      case 'boolean':
      case 'enum':
        return field.validate(value) == null;
      default:
        return false;
    }
  }

  Future<void> _requireOmittedRequiredFieldRights(
    DatabaseExecutor executor,
    DocTypeDefinition definition,
    Map<String, dynamic> supplied, {
    required String operation,
    required String moduleId,
    required String docTypeName,
    required String prefix,
  }) async {
    final fields = prefix.isEmpty
        ? definition.fields
        : _fieldDefinitionAtPath(definition, prefix)?.childDocType?.fields ??
              const <FieldDefinition>[];
    for (final field in fields) {
      final fieldPath = prefix.isEmpty ? field.name : '$prefix.${field.name}';
      if (!supplied.containsKey(field.name) &&
          field.required &&
          !field.hasDefault &&
          field.calculation == null &&
          !await _allowsField(
            executor,
            moduleId: moduleId,
            docTypeName: docTypeName,
            fieldPath: fieldPath,
            operation: operation,
          )) {
        throw _fieldPermissionDenied();
      }
      final value = supplied[field.name];
      if (field.childDocType != null && value is List) {
        for (final rawChild in value) {
          if (rawChild is! Map) throw _fieldPermissionDenied();
          await _requireOmittedRequiredChildFieldRights(
            executor,
            definition,
            field.childDocType!,
            Map<String, dynamic>.from(rawChild),
            operation: operation,
            moduleId: moduleId,
            docTypeName: docTypeName,
            prefix: fieldPath,
          );
        }
      }
    }
  }

  Future<void> _requireOmittedRequiredChildFieldRights(
    DatabaseExecutor executor,
    DocTypeDefinition definition,
    ChildDocTypeDefinition child,
    Map<String, dynamic> supplied, {
    required String operation,
    required String moduleId,
    required String docTypeName,
    required String prefix,
  }) async {
    for (final field in child.fields) {
      final fieldPath = '$prefix.${field.name}';
      if (!supplied.containsKey(field.name) &&
          field.required &&
          !field.hasDefault &&
          field.calculation == null &&
          !await _allowsField(
            executor,
            moduleId: moduleId,
            docTypeName: docTypeName,
            fieldPath: fieldPath,
            operation: operation,
          )) {
        throw _fieldPermissionDenied();
      }
      final value = supplied[field.name];
      if (field.childDocType != null && value is List) {
        for (final rawNested in value) {
          if (rawNested is! Map) throw _fieldPermissionDenied();
          await _requireOmittedRequiredChildFieldRights(
            executor,
            definition,
            field.childDocType!,
            Map<String, dynamic>.from(rawNested),
            operation: operation,
            moduleId: moduleId,
            docTypeName: docTypeName,
            prefix: fieldPath,
          );
        }
      }
    }
  }

  Future<void> _requireSuppliedChildFieldRights(
    DatabaseExecutor executor,
    DocTypeDefinition rootDefinition,
    ChildDocTypeDefinition childDefinition,
    Map<String, dynamic> supplied, {
    required String operation,
    required String prefix,
    required String moduleId,
    required String docTypeName,
  }) async {
    for (final entry in supplied.entries) {
      if (entry.key == childRowIdentityKey) continue;
      final matches = childDefinition.fields.where(
        (field) => field.name == entry.key,
      );
      if (matches.length != 1) throw _fieldPermissionDenied();
      final field = matches.single;
      final fieldPath = '$prefix.${field.name}';
      if (field.readOnly ||
          field.calculation != null ||
          !await _allowsField(
            executor,
            moduleId: moduleId,
            docTypeName: docTypeName,
            fieldPath: fieldPath,
            operation: operation,
          )) {
        throw _fieldPermissionDenied();
      }
      if (field.childDocType != null && entry.value is List) {
        for (final rawNested in entry.value as List) {
          if (rawNested is! Map) throw _fieldPermissionDenied();
          await _requireSuppliedChildFieldRights(
            executor,
            rootDefinition,
            field.childDocType!,
            Map<String, dynamic>.from(rawNested),
            operation: operation,
            prefix: fieldPath,
            moduleId: moduleId,
            docTypeName: docTypeName,
          );
        }
      }
    }
  }

  Future<Map<String, dynamic>> _mergeFieldPolicyPatch(
    DatabaseExecutor executor,
    DocTypeDefinition definition,
    Map<String, dynamic> persisted,
    Map<String, dynamic> patch, {
    required String moduleId,
    required String docTypeName,
    required String prefix,
  }) async {
    final fields = prefix.isEmpty
        ? definition.fields
        : _fieldDefinitionAtPath(definition, prefix)?.childDocType?.fields ??
              const <FieldDefinition>[];
    final merged = Map<String, dynamic>.of(persisted);
    for (final entry in patch.entries) {
      if (entry.key == childRowIdentityKey) continue;
      final matching = fields.where((field) => field.name == entry.key);
      if (matching.length != 1) throw _fieldPermissionDenied();
      final field = matching.single;
      final fieldPath = prefix.isEmpty ? field.name : '$prefix.${field.name}';
      if (field.childDocType == null || entry.value is! List) {
        merged[field.name] = entry.value;
        continue;
      }
      final priorRows = persisted[field.name] is List
          ? (persisted[field.name] as List)
                .whereType<Map>()
                .map((row) => Map<String, dynamic>.from(row))
                .toList(growable: false)
          : const <Map<String, dynamic>>[];
      final priorById = <String, Map<String, dynamic>>{
        for (final row in priorRows)
          if (row[childRowIdentityKey] is String)
            row[childRowIdentityKey] as String: row,
      };
      final includedIds = <String>{};
      final nextRows = <Map<String, dynamic>>[];
      for (final rawRow in entry.value as List) {
        if (rawRow is! Map) throw _fieldPermissionDenied();
        final row = Map<String, dynamic>.from(rawRow);
        final identity = row[childRowIdentityKey];
        final prior = identity is String ? priorById[identity] : null;
        final child = await _mergeChildFieldPolicyPatch(
          executor,
          definition,
          field.childDocType!,
          prior ?? const <String, dynamic>{},
          row,
          moduleId: moduleId,
          docTypeName: docTypeName,
          prefix: fieldPath,
        );
        if (identity is String) {
          child[childRowIdentityKey] = identity;
          includedIds.add(identity);
        }
        nextRows.add(child);
      }
      final completeVisibility = await _hasFullChildReadAccess(
        executor,
        definition,
        field,
        fieldPath,
        moduleId: moduleId,
        docTypeName: docTypeName,
      );
      if (!completeVisibility) {
        for (final prior in priorRows) {
          final identity = prior[childRowIdentityKey];
          if (identity is String && !includedIds.contains(identity)) {
            nextRows.add(Map<String, dynamic>.from(prior));
          }
        }
      }
      merged[field.name] = nextRows;
    }
    return merged;
  }

  Future<Map<String, dynamic>> _mergeChildFieldPolicyPatch(
    DatabaseExecutor executor,
    DocTypeDefinition definition,
    ChildDocTypeDefinition childDefinition,
    Map<String, dynamic> persisted,
    Map<String, dynamic> patch, {
    required String moduleId,
    required String docTypeName,
    required String prefix,
  }) async {
    final merged = Map<String, dynamic>.of(persisted);
    for (final entry in patch.entries) {
      if (entry.key == childRowIdentityKey) continue;
      final matching = childDefinition.fields.where(
        (field) => field.name == entry.key,
      );
      if (matching.length != 1) throw _fieldPermissionDenied();
      final field = matching.single;
      final fieldPath = '$prefix.${field.name}';
      if (field.childDocType == null || entry.value is! List) {
        merged[field.name] = entry.value;
        continue;
      }
      final priorRows = persisted[field.name] is List
          ? (persisted[field.name] as List)
                .whereType<Map>()
                .map((row) => Map<String, dynamic>.from(row))
                .toList(growable: false)
          : const <Map<String, dynamic>>[];
      final priorById = <String, Map<String, dynamic>>{
        for (final row in priorRows)
          if (row[childRowIdentityKey] is String)
            row[childRowIdentityKey] as String: row,
      };
      final includedIds = <String>{};
      final nextRows = <Map<String, dynamic>>[];
      for (final rawRow in entry.value as List) {
        if (rawRow is! Map) throw _fieldPermissionDenied();
        final row = Map<String, dynamic>.from(rawRow);
        final identity = row[childRowIdentityKey];
        final prior = identity is String ? priorById[identity] : null;
        final child = await _mergeChildFieldPolicyPatch(
          executor,
          definition,
          field.childDocType!,
          prior ?? const <String, dynamic>{},
          row,
          moduleId: moduleId,
          docTypeName: docTypeName,
          prefix: fieldPath,
        );
        if (identity is String) {
          child[childRowIdentityKey] = identity;
          includedIds.add(identity);
        }
        nextRows.add(child);
      }
      if (!await _hasFullChildReadAccess(
        executor,
        definition,
        field,
        fieldPath,
        moduleId: moduleId,
        docTypeName: docTypeName,
      )) {
        for (final prior in priorRows) {
          final identity = prior[childRowIdentityKey];
          if (identity is String && !includedIds.contains(identity)) {
            nextRows.add(Map<String, dynamic>.from(prior));
          }
        }
      }
      merged[field.name] = nextRows;
    }
    return merged;
  }

  Future<bool> _hasFullChildReadAccess(
    DatabaseExecutor executor,
    DocTypeDefinition definition,
    FieldDefinition tableField,
    String fieldPath, {
    required String moduleId,
    required String docTypeName,
  }) async {
    if (!await _fieldReadable(
      executor,
      definition,
      fieldPath,
      tableField,
      moduleId: moduleId,
      docTypeName: docTypeName,
      visiting: <String>{},
    )) {
      return false;
    }
    Future<bool> visit(List<FieldDefinition> fields, String prefix) async {
      for (final field in fields) {
        final path = '$prefix.${field.name}';
        if (!await _fieldReadable(
          executor,
          definition,
          path,
          field,
          moduleId: moduleId,
          docTypeName: docTypeName,
          visiting: <String>{},
        )) {
          return false;
        }
        if (field.childDocType != null &&
            !await visit(field.childDocType!.fields, path)) {
          return false;
        }
      }
      return true;
    }

    return visit(tableField.childDocType!.fields, fieldPath);
  }

  // Resolve form rights only on direct record reads, not on every list row.
  Future<LocalRecordFieldPermissions> _resolveLocalFormPermissions(
    DatabaseExecutor executor,
    LocalExtensionRecord record,
    DocTypeDefinition definition,
  ) async {
    final readable = <String>{};
    for (final field in definition.fields) {
      if (await _fieldReadable(
        executor,
        definition,
        field.name,
        field,
        moduleId: record.moduleId,
        docTypeName: record.docTypeName,
        visiting: <String>{},
      )) {
        readable.add(field.name);
      }
    }

    Future<Set<String>> writableFor(String operation) async {
      if (!definition.operations.contains(operation)) return <String>{};
      try {
        await _identity.requireLocalPermissionWithin(
          executor,
          'platform.records.$operation',
        );
        if (operation == 'update') {
          await _requireRowAccess(
            executor,
            moduleId: record.moduleId,
            docTypeName: record.docTypeName,
            operation: operation,
            values: record.values,
          );
        }
        final allowed = <String>{};
        for (final field in definition.fields) {
          if (field.readOnly || field.calculation != null) continue;
          if (await _pathAllowed(
            executor,
            moduleId: record.moduleId,
            docTypeName: record.docTypeName,
            path: field.name,
            operation: operation,
          )) {
            allowed.add(field.name);
          }
        }
        return allowed;
      } on ExtensionStoreException catch (error) {
        if (const {
          'LOCAL_AUTH_REQUIRED',
          'LOCAL_PERMISSION_DENIED',
          'LOCAL_RECORD_PERMISSION_DENIED',
          'LOCAL_FIELD_PERMISSION_DENIED',
        }.contains(error.code)) {
          return <String>{};
        }
        rethrow;
      }
    }

    return LocalRecordFieldPermissions(
      readableFields: readable,
      writableFields: await writableFor('update'),
      creatableFields: await writableFor('create'),
    );
  }

  Future<LocalExtensionRecord> _projectRecord(
    DatabaseExecutor executor,
    LocalExtensionRecord record,
    DocTypeDefinition definition, {
    Set<String>? additionalReadMask,
    Set<String>? snapshotReadableFields,
    LocalWorkspaceSession? formSession,
  }) async {
    if (fieldPermissions == null) return record;
    final hostMask = record.authorityState == 'LOCAL_ONLY'
        ? null
        : record.readableFields;
    final values = await _projectMap(
      executor,
      definition,
      definition.fields,
      record.values,
      moduleId: record.moduleId,
      docTypeName: record.docTypeName,
      prefix: '',
      additionalReadMask: additionalReadMask,
      snapshotReadableFields: snapshotReadableFields,
      hostMask: hostMask,
      localFormSession: record.authorityState == 'LOCAL_ONLY'
          ? formSession
          : null,
    );
    final conflictValues = record.conflictValues == null
        ? null
        : await _projectMap(
            executor,
            definition,
            definition.fields,
            record.conflictValues!,
            moduleId: record.moduleId,
            docTypeName: record.docTypeName,
            prefix: '',
            additionalReadMask: additionalReadMask,
            snapshotReadableFields: snapshotReadableFields,
            hostMask: hostMask,
          );
    final localFormPermissions =
        formSession != null && record.authorityState == 'LOCAL_ONLY'
        ? await _resolveLocalFormPermissions(executor, record, definition)
        : null;
    if (formSession != null &&
        !identical(formSession, _identity.authenticatedLocalSession)) {
      throw const ExtensionStoreException(
        'LOCAL_AUTH_REQUIRED',
        'Sign in to the local workspace before using local data.',
      );
    }
    return LocalExtensionRecord(
      localFormPermissions: localFormPermissions,
      localFormPermissionSession: localFormPermissions == null
          ? null
          : formSession,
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
      documentStatus: record.documentStatus,
      isDeleted: record.isDeleted,
      conflictRevision: record.conflictRevision,
      conflictValues: conflictValues == null
          ? null
          : Map.unmodifiable(conflictValues),
      // Preserve the Host masks as Host metadata. They never grant local
      // access; all returned values above are independently projected.
      readableFields: record.readableFields,
      writableFields: record.writableFields,
      creatableFields: record.creatableFields,
    );
  }

  Future<Map<String, dynamic>> _projectMap(
    DatabaseExecutor executor,
    DocTypeDefinition definition,
    List<FieldDefinition> fields,
    Map<String, dynamic> raw, {
    required String moduleId,
    required String docTypeName,
    required String prefix,
    Set<String>? additionalReadMask,
    Set<String>? snapshotReadableFields,
    Set<String>? hostMask,
    LocalWorkspaceSession? localFormSession,
  }) async {
    final result = <String, dynamic>{};
    for (final field in fields) {
      if (!raw.containsKey(field.name) ||
          (prefix.isEmpty &&
              additionalReadMask != null &&
              !additionalReadMask.contains(field.name)) ||
          (prefix.isEmpty &&
              hostMask != null &&
              !hostMask.contains(field.name))) {
        continue;
      }
      final fieldPath = prefix.isEmpty ? field.name : '$prefix.${field.name}';
      final readable = prefix.isEmpty && snapshotReadableFields != null
          ? snapshotReadableFields.contains(field.name)
          : await _fieldReadable(
              executor,
              definition,
              fieldPath,
              field,
              moduleId: moduleId,
              docTypeName: docTypeName,
              visiting: <String>{},
            );
      if (!readable) continue;
      final value = raw[field.name];
      if (field.childDocType != null && value is List) {
        final projectedRows = <Map<String, dynamic>>[];
        for (final rawRow in value) {
          if (rawRow is! Map) continue;
          final row = Map<String, dynamic>.from(rawRow);
          final projectedChild = await _projectChildMap(
            executor,
            definition,
            field.childDocType!,
            row,
            moduleId: moduleId,
            docTypeName: docTypeName,
            prefix: fieldPath,
          );
          // Child row identities are internal patch bookkeeping, never data
          // returned to a caller or rendered as a field.
          if (projectedChild.isNotEmpty) {
            final projectedRow = Map<String, dynamic>.unmodifiable(
              projectedChild,
            );
            final identity = row[childRowIdentityKey];
            if (localFormSession != null && identity is String) {
              rememberLocalFormChildIdentity(
                projectedRow,
                localFormSession,
                identity,
              );
            }
            projectedRows.add(projectedRow);
          }
        }
        result[field.name] = List.unmodifiable(projectedRows);
      } else {
        result[field.name] = value;
      }
    }
    return result;
  }

  Future<Map<String, dynamic>> _projectChildMap(
    DatabaseExecutor executor,
    DocTypeDefinition definition,
    ChildDocTypeDefinition child,
    Map<String, dynamic> raw, {
    required String moduleId,
    required String docTypeName,
    required String prefix,
  }) async {
    final result = <String, dynamic>{};
    for (final field in child.fields) {
      if (field.name == childRowIdentityKey || !raw.containsKey(field.name)) {
        continue;
      }
      final fieldPath = '$prefix.${field.name}';
      if (!await _fieldReadable(
        executor,
        definition,
        fieldPath,
        field,
        moduleId: moduleId,
        docTypeName: docTypeName,
        visiting: <String>{},
      )) {
        continue;
      }
      final value = raw[field.name];
      if (field.childDocType != null && value is List) {
        final nested = <Map<String, dynamic>>[];
        for (final rawNested in value) {
          if (rawNested is Map) {
            final projectedNested = await _projectChildMap(
              executor,
              definition,
              field.childDocType!,
              Map<String, dynamic>.from(rawNested),
              moduleId: moduleId,
              docTypeName: docTypeName,
              prefix: fieldPath,
            );
            if (projectedNested.isNotEmpty) {
              nested.add(Map.unmodifiable(projectedNested));
            }
          }
        }
        result[field.name] = List.unmodifiable(nested);
      } else {
        result[field.name] = value;
      }
    }
    return result;
  }

  Future<bool> _fieldReadable(
    DatabaseExecutor executor,
    DocTypeDefinition definition,
    String path,
    FieldDefinition field, {
    required String moduleId,
    required String docTypeName,
    required Set<String> visiting,
  }) async {
    if (!visiting.add(path)) return false;
    try {
      if (!await _pathAllowed(
        executor,
        moduleId: moduleId,
        docTypeName: docTypeName,
        path: path,
        operation: 'read',
      )) {
        return false;
      }
      if (field.calculation != null) {
        final separator = path.lastIndexOf('.');
        final prefix = separator < 0 ? '' : path.substring(0, separator + 1);
        for (final dependency in _calculationDependencies(field.calculation!)) {
          final dependencyPath = '$prefix$dependency';
          final dependencyField = _fieldDefinitionAtPath(
            definition,
            dependencyPath,
          );
          if (dependencyField == null ||
              !await _fieldReadable(
                executor,
                definition,
                dependencyPath,
                dependencyField,
                moduleId: moduleId,
                docTypeName: docTypeName,
                visiting: visiting,
              )) {
            return false;
          }
        }
      }
      return true;
    } finally {
      visiting.remove(path);
    }
  }

  Future<bool> _pathAllowed(
    DatabaseExecutor executor, {
    required String moduleId,
    required String docTypeName,
    required String path,
    required String operation,
  }) async {
    final segments = path.split('.');
    var prefix = '';
    for (final segment in segments) {
      prefix = prefix.isEmpty ? segment : '$prefix.$segment';
      if (!await _allowsField(
        executor,
        moduleId: moduleId,
        docTypeName: docTypeName,
        fieldPath: prefix,
        operation: operation,
      )) {
        return false;
      }
    }
    return true;
  }

  Future<void> _requireQueryFieldReadable(
    DatabaseExecutor executor,
    DocTypeDefinition definition,
    String path, {
    required String moduleId,
    required String docTypeName,
  }) async {
    final field = _fieldDefinitionAtPath(definition, path);
    if (field == null ||
        !await _fieldReadable(
          executor,
          definition,
          path,
          field,
          moduleId: moduleId,
          docTypeName: docTypeName,
          visiting: <String>{},
        )) {
      throw _fieldPermissionDenied();
    }
  }

  Future<void> _requireHierarchyFieldReadable(
    DatabaseExecutor executor,
    DocTypeDefinition definition,
    String fieldName,
  ) async {
    await _requireQueryFieldReadable(
      executor,
      definition,
      fieldName,
      moduleId: definition.moduleId,
      docTypeName: definition.name,
    );
  }

  FieldDefinition? _fieldDefinitionAtPath(
    DocTypeDefinition definition,
    String path,
  ) {
    final segments = path.split('.');
    if (segments.isEmpty || segments.any((segment) => segment.isEmpty)) {
      return null;
    }
    List<FieldDefinition> fields = definition.fields;
    FieldDefinition? found;
    for (var index = 0; index < segments.length; index++) {
      final matches = fields.where((field) => field.name == segments[index]);
      if (matches.length != 1) return null;
      found = matches.single;
      if (index < segments.length - 1) {
        final child = found.childDocType;
        if (child == null) return null;
        fields = child.fields;
      }
    }
    return found;
  }

  Set<String> _calculationDependencies(FieldCalculationDefinition calculation) {
    if (calculation.type == 'multiply') {
      return {calculation.leftField!, calculation.rightField!};
    }
    if (calculation.type == 'sum') {
      return {'${calculation.rowsField}.${calculation.valueField}'};
    }
    final dependencies = <String>{};
    void visit(Object? node, {String? childPrefix}) {
      if (node is List) {
        for (final item in node) {
          visit(item, childPrefix: childPrefix);
        }
      } else if (node is Map) {
        final operation = node['op'];
        if (operation == 'field' && node['name'] is String) {
          final name = node['name'] as String;
          dependencies.add(childPrefix == null ? name : '$childPrefix.$name');
        } else if (operation == 'sum' && node['rowsField'] is String) {
          final rows = node['rowsField'] as String;
          dependencies.add(rows);
          visit(node['childValue'], childPrefix: rows);
        } else {
          for (final entry in node.entries) {
            if (entry.key != 'op' &&
                entry.key != 'version' &&
                entry.key != 'rounding') {
              visit(entry.value, childPrefix: childPrefix);
            }
          }
        }
      }
    }

    visit(calculation.expression?.toJson());
    return dependencies;
  }

  static ExtensionStoreException _fieldPermissionDenied() =>
      const ExtensionStoreException(
        'LOCAL_FIELD_PERMISSION_DENIED',
        'The requested local field operation is unavailable.',
      );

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

  @override
  Future<void> validateStoredHierarchyGraph(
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

  @override
  Future<void> validateExistingUniqueConstraints(
    Transaction transaction,
    DocTypeDefinition definition,
  ) async {
    if (definition.uniqueConstraints.isEmpty) return;
    final rows = await transaction.query(
      _recordsTable,
      columns: const [
        'record_id',
        'organization_id',
        'company_id',
        'branch_id',
        'data_json',
      ],
      where: 'module_id=? AND doctype_name=? AND is_deleted=0',
      whereArgs: [definition.moduleId, definition.name],
    );
    final seen = <String>{};
    for (final row in rows) {
      final values = _decodeConstraintRecord(row['data_json']);
      for (final constraint in definition.uniqueConstraints) {
        final key = _uniqueConstraintKey(constraint, values);
        if (key == null) continue;
        final identity = canonicalJson([
          row['organization_id'],
          row['company_id'],
          row['branch_id'],
          constraint.id,
          key,
        ]);
        if (!seen.add(identity)) {
          throw const ExtensionStoreException(
            'UNIQUE_CONSTRAINT_COLLISION',
            'Existing records conflict with the requested schema constraints.',
          );
        }
      }
    }
  }
}

LocalExtensionRecord _projectLegacyRecord(
  LocalExtensionRecord record,
  Set<String> readableFields,
) {
  final values = Map<String, dynamic>.of(record.values)
    ..removeWhere((field, _) => !readableFields.contains(field));
  final conflict = record.conflictValues == null
      ? null
      : (Map<String, dynamic>.of(record.conflictValues!)
          ..removeWhere((field, _) => !readableFields.contains(field)));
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
    documentStatus: record.documentStatus,
    isDeleted: record.isDeleted,
    conflictRevision: record.conflictRevision,
    conflictValues: conflict == null ? null : Map.unmodifiable(conflict),
    readableFields: readableFields,
    writableFields: record.writableFields,
    creatableFields: record.creatableFields,
  );
}

Object? _valueAtPath(Map<String, dynamic> values, String? path) {
  if (path == null) return null;
  Object? current = values;
  for (final segment in path.split('.')) {
    if (current is Map) {
      current = current[segment];
    } else if (current is List) {
      current = [
        for (final row in current)
          if (row is Map && row.containsKey(segment)) row[segment],
      ];
    } else {
      return null;
    }
  }
  return current;
}

Iterable<String> _projectedValues(Map<String, dynamic> values) sync* {
  for (final entry in values.entries) {
    if (entry.key == childRowIdentityKey) continue;
    final value = entry.value;
    if (value is Map) {
      yield* _projectedValues(Map<String, dynamic>.from(value));
    } else if (value is List) {
      for (final child in value) {
        if (child is Map) {
          yield* _projectedValues(Map<String, dynamic>.from(child));
        } else if (child is String || child is num || child is bool) {
          yield child.toString().toLowerCase();
        }
      }
    } else if (value is String || value is num || value is bool) {
      yield value.toString().toLowerCase();
    }
  }
}

int _compareLegacySortValue(Object? left, Object? right) {
  if (left == null) return right == null ? 0 : -1;
  if (right == null) return 1;
  if (left is num && right is num) return left.compareTo(right);
  return left.toString().compareTo(right.toString());
}

int _compareSortValue(FieldDefinition field, Object? left, Object? right) {
  if (left == null) return right == null ? 0 : 1;
  if (right == null) return -1;
  if (field.validate(left) != null || field.validate(right) != null) {
    throw _invalidRecordQuery();
  }
  switch (field.type) {
    case 'integer':
      return (left as int).compareTo(right as int);
    case 'decimal':
      return _compareExactDecimals(left as num, right as num, field.precision);
    case 'boolean':
      final leftBool = left as bool;
      final rightBool = right as bool;
      return leftBool == rightBool
          ? 0
          : leftBool
          ? 1
          : -1;
    case 'date':
      final leftDate = _parseRecordDate(left as String);
      final rightDate = _parseRecordDate(right as String);
      return leftDate.compareTo(rightDate);
    case 'datetime':
      return _parseRecordInstant(
        left as String,
      ).compareTo(_parseRecordInstant(right as String));
    case 'text':
    case 'long_text':
    case 'enum':
    case 'reference':
      return (left as String).compareTo(right as String);
    default:
      throw _invalidRecordQuery();
  }
}

List<LocalRecordGroupCount> _countGroups(
  Iterable<LocalExtensionRecord> records,
  FieldDefinition field,
) {
  final byIdentity = <String, _RecordGroupAccumulator>{};
  for (final record in records) {
    final value = record.values[field.name];
    if (value != null && field.validate(value) != null) {
      throw _invalidRecordQuery();
    }
    final identity = localRecordGroupIdentity(field, value);
    final accumulator = byIdentity[identity];
    if (accumulator == null) {
      byIdentity[identity] = _RecordGroupAccumulator(value);
    } else {
      accumulator.count++;
    }
  }
  final groups = [
    for (final accumulator in byIdentity.values)
      LocalRecordGroupCount(value: accumulator.value, count: accumulator.count),
  ];
  groups.sort(
    (left, right) => _compareSortValue(field, left.value, right.value),
  );
  return List.unmodifiable(groups);
}

/// Canonical grouping identity shared by the authorized query and grid.
/// Call only for values already validated by the record projection.
String localRecordGroupIdentity(FieldDefinition field, Object? value) {
  if (value == null) return '${field.type}:null';
  final canonical = switch (field.type) {
    'decimal' => _canonicalDecimal(value as num),
    'date' => _parseRecordDate(value as String).toIso8601String(),
    'datetime' => _parseRecordInstant(value as String).canonical,
    _ => jsonEncode(value),
  };
  return '${field.type}:$canonical';
}

String _canonicalDecimal(num value) {
  final parts = _decimalParts(value);
  return '${parts.$1}/${parts.$2}';
}

int _compareExactDecimals(num left, num right, int? precision) {
  if (precision != null) {
    try {
      return ExactDecimal.toScaledInteger(
        left,
        precision,
      ).compareTo(ExactDecimal.toScaledInteger(right, precision));
    } on FormatException {
      throw _invalidRecordQuery();
    }
  }
  final leftParts = _decimalParts(left);
  final rightParts = _decimalParts(right);
  final commonScale = leftParts.$2 > rightParts.$2
      ? leftParts.$2
      : rightParts.$2;
  final leftScaled =
      leftParts.$1 * BigInt.from(10).pow(commonScale - leftParts.$2);
  final rightScaled =
      rightParts.$1 * BigInt.from(10).pow(commonScale - rightParts.$2);
  return leftScaled.compareTo(rightScaled);
}

(BigInt, int) _decimalParts(num value) {
  final source = value.toString().toLowerCase();
  final match = RegExp(
    r'^([+-]?)(\d+)(?:\.(\d*))?(?:e([+-]?\d+))?$',
  ).firstMatch(source);
  if (match == null) throw _invalidRecordQuery();
  final fraction = match.group(3) ?? '';
  final exponent = int.tryParse(match.group(4) ?? '0');
  if (exponent == null) throw _invalidRecordQuery();
  final digits = '${match.group(2)}$fraction';
  var scale = fraction.length - exponent;
  var coefficient = BigInt.parse(digits);
  if (match.group(1) == '-') coefficient = -coefficient;
  if (scale < 0) {
    coefficient *= BigInt.from(10).pow(-scale);
    scale = 0;
  }
  while (scale > 0 && coefficient.remainder(BigInt.from(10)) == BigInt.zero) {
    coefficient ~/= BigInt.from(10);
    scale--;
  }
  return (coefficient, scale);
}

DateTime _parseRecordDate(String value) {
  if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value)) {
    throw _invalidRecordQuery();
  }
  final parsed = DateTime.tryParse(value);
  if (parsed == null || parsed.toIso8601String().substring(0, 10) != value) {
    throw _invalidRecordQuery();
  }
  return DateTime.utc(parsed.year, parsed.month, parsed.day);
}

final class _RecordInstant implements Comparable<_RecordInstant> {
  const _RecordInstant(this.utcWholeSecond, this.fraction);

  final DateTime utcWholeSecond;
  final String fraction;

  String get canonical =>
      '${utcWholeSecond.toIso8601String()}|${fraction.replaceFirst(RegExp(r'0+$'), '')}';

  @override
  int compareTo(_RecordInstant other) {
    final wholeSecondOrder = utcWholeSecond.compareTo(other.utcWholeSecond);
    if (wholeSecondOrder != 0) return wholeSecondOrder;
    final width = fraction.length > other.fraction.length
        ? fraction.length
        : other.fraction.length;
    return fraction
        .padRight(width, '0')
        .compareTo(other.fraction.padRight(width, '0'));
  }
}

_RecordInstant _parseRecordInstant(String value) {
  final match = RegExp(
    r'^(\d{4}-\d{2}-\d{2})[T ](\d{2}):(\d{2})(?::(\d{2})(?:\.(\d+))?)?(Z|[+-]\d{2}:\d{2})$',
  ).firstMatch(value);
  if (match == null) throw _invalidRecordQuery();
  final offset = match.group(6)!;
  if (offset != 'Z') {
    final offsetHour = int.tryParse(offset.substring(1, 3));
    final offsetMinute = int.tryParse(offset.substring(4, 6));
    if (offsetHour == null ||
        offsetHour > 23 ||
        offsetMinute == null ||
        offsetMinute > 59) {
      throw _invalidRecordQuery();
    }
  }
  _parseRecordDate(match.group(1)!);
  final hour = int.tryParse(match.group(2)!);
  final minute = int.tryParse(match.group(3)!);
  final second = int.tryParse(match.group(4) ?? '0');
  if (hour == null ||
      hour > 23 ||
      minute == null ||
      minute > 59 ||
      second == null ||
      second > 59) {
    throw _invalidRecordQuery();
  }
  final seconds = match.group(4) ?? '00';
  final wholeSecond = DateTime.tryParse(
    '${match.group(1)}T${match.group(2)}:${match.group(3)}:$seconds$offset',
  );
  if (wholeSecond == null) throw _invalidRecordQuery();
  return _RecordInstant(wholeSecond.toUtc(), match.group(5) ?? '');
}

final class _RecordGroupAccumulator {
  _RecordGroupAccumulator(this.value);

  final Object? value;
  int count = 1;
}

ArgumentError _invalidRecordQuery() =>
    ArgumentError('The record query is invalid.');

/// A calculated value is only observable when every ordinary input it may
/// reveal is readable under the effective per-record Host mask. Child row
/// bindings are covered by their containing table's mask.
void _requireCalculatedReadDependencies(
  DocTypeDefinition definition,
  Set<String>? readableFields,
) {
  if (readableFields == null) return;
  final byName = {for (final field in definition.fields) field.name: field};

  Set<String> directSources(FieldCalculationDefinition calculation) {
    if (calculation.type == 'multiply') {
      return {calculation.leftField!, calculation.rightField!};
    }
    if (calculation.type == 'sum') return {calculation.rowsField!};
    final result = <String>{};
    void collect(CalculationExpression node) {
      if (node.op == 'field') {
        result.add(node.name!);
      } else if (node.op == 'sum') {
        result.add(node.rowsField!);
      } else {
        if (node.left != null) collect(node.left!);
        if (node.right != null) collect(node.right!);
        for (final value in node.values) {
          collect(value);
        }
        if (node.condition != null) collect(node.condition!);
        if (node.thenExpression != null) collect(node.thenExpression!);
        if (node.elseExpression != null) collect(node.elseExpression!);
      }
    }

    collect(calculation.expression!);
    return result;
  }

  Set<String> exposedInputs(String name, Set<String> visiting) {
    if (!visiting.add(name)) return const {};
    final source = byName[name];
    final calculation = source?.calculation;
    if (calculation == null) return {name};
    final result = <String>{};
    for (final dependency in directSources(calculation)) {
      final dependencyField = byName[dependency];
      if (dependencyField?.calculation == null) {
        result.add(dependency);
      } else {
        result.addAll(exposedInputs(dependency, visiting));
      }
    }
    visiting.remove(name);
    return result;
  }

  for (final target in definition.fields.where(
    (field) => field.calculation != null && readableFields.contains(field.name),
  )) {
    final missing = exposedInputs(
      target.name,
      <String>{},
    ).where((name) => !readableFields.contains(name));
    if (missing.isNotEmpty) {
      throw const ExtensionStoreException(
        'PERMISSION_DENIED',
        'A calculated field cannot be returned unless its inputs are readable.',
      );
    }
  }
}
