import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite_common/sqlite_api.dart';
import 'package:sqlite3/sqlite3.dart' as native_sqlite;
import 'package:ventio_core/ventio_core.dart';

import 'local_customization_package.dart';
import '../audit/local_audit_event_repository.dart';
import '../local_data/local_store_transaction.dart';
import '../records/local_data_aggregation_service.dart';
import '../records/local_multiple_currency_service.dart';
import '../local_data/local_store_contracts.dart';
import '../identity/local_identity_repository.dart';
import '../identity/local_password_policy.dart';
import '../applications/local_extension.dart';
import '../applications/application_catalog_repository.dart';
import '../applications/application_lifecycle_repository.dart';
import '../applications/application_lifecycle_models.dart';
export '../applications/application_lifecycle_models.dart'
    show LocalExtensionUpdateRecoveryPoint, LocalExtensionRollbackPreview;
import '../applications/local_package_metadata_repository.dart';
import '../schema/schema_models.dart';
import '../schema/local_schema_repository.dart';
import '../schema/local_schema_operations_repository.dart';
import '../records/local_record_models.dart';
import '../records/local_business_rule_models.dart';
import '../records/local_record_condition.dart';
import '../records/local_record_repository.dart';
import '../records/local_numbering_repository.dart';
import '../records/local_record_deletion_repository.dart';
import '../records/local_record_permissions_repository.dart';
import '../records/local_record_field_permissions_repository.dart';
import '../records/local_record_revision_history_repository.dart';
import '../records/stage098_local_record_sharing.dart';
import '../records/stage098_record_sharing_authorization_adapter.dart';
import '../records/local_record_comment_models.dart';
import '../records/local_record_comment_repository.dart';
import '../records/stage096_internal_note_repository.dart';
import '../records/stage097_user_mentions.dart';
import 'stage091_print_template_state_repository.dart';
import '../application_runtime/stage088_dashboard_layout.dart';
import '../application_runtime/stage088_dashboard_editor.dart';
import '../notifications/stage081_local_notification_models.dart';
import '../notifications/stage081_local_notification_repository.dart';
import '../application_runtime/stage097_mention_composer.dart';
import '../records/local_data_mapping_executor.dart';
import '../records/local_data_mapping_live_source_refresh.dart';
import '../records/local_data_mapping_reference_binding_repository.dart';
import '../records/local_grid_preferences_repository.dart';
import '../records/local_calendar_preferences_repository.dart';
import '../records/local_condition_action_models.dart';
import '../records/local_condition_action_repository.dart';
import '../events/local_lifecycle_event_outbox_repository.dart';
import '../events/local_lifecycle_automation_binding_repository.dart';
import '../events/local_lifecycle_action_executor.dart';
import '../events/local_lifecycle_before_commit_handler.dart';
import '../events/local_lifecycle_event_dispatcher.dart';
import '../events/local_lifecycle_event_reauthorization.dart';
import '../events/local_lifecycle_event_recovery.dart';
import '../workflows/local_workflow_repository.dart';
import '../workflows/local_workflow_session_access.dart';
import '../workflows/local_workflow_approval_repository.dart';
import '../jobs/local_job_queue.dart';
import '../jobs/local_workflow_transition_job_handler.dart';
import '../jobs/stage079_local_schedule.dart';
import '../application_runtime/stage093_report_schedule_policy.dart';
import '../platform/applications/stage093_scheduled_report_opener.dart';
import '../application_runtime/stage086_report_chart.dart';
import '../application_runtime/print_format_renderer.dart';
import '../platform/applications/local_sample_report_service.dart';
import '../platform/applications/local_application_service.dart';
import '../platform/applications/local_report_staging.dart';
import '../platform/applications/stage089_report_csv_export_service.dart';
import '../platform/applications/stage092_pdf_file_service.dart';
import '../tasks/local_task_repository.dart';
import '../tasks/local_task_models.dart';
import '../tasks/local_task_target_access_adapter.dart';
import '../records/local_relationship_repository.dart';
import '../records/local_relationship_models.dart';
export '../records/local_relationship_models.dart'
    show LocalRelationshipDefinition;
export '../local_data/local_store_contracts.dart' show ExtensionStoreException;
export '../identity/local_identity_repository.dart'
    show
        LocalWorkspaceInfo,
        LocalWorkspaceSession,
        LocalAuthenticatedSessionListener,
        LocalUserSummary,
        LocalUserAdministrationPort,
        LocalRoleSummary,
        LocalPermissionEffect,
        LocalPermissionResolution,
        LocalRoleAdministrationPort,
        LocalOwnerSecurityPort,
        LocalPasswordPolicyPort,
        LocalWorkspaceSetupResult,
        LocalOwnerRecoveryResult;
export '../identity/local_password_policy.dart' show LocalPasswordPolicy;
export '../applications/local_extension.dart'
    show ExtensionState, LocalExtension;
export '../schema/schema_models.dart'
    show LocalSchemaChangePreview, LocalSchemaMigrationHistoryEntry;
export '../records/local_record_models.dart'
    show
        RecordScope,
        LocalExtensionRecord,
        LocalRecordFieldPermissions,
        LocalBulkRecordUpdate,
        LocalBulkRecordUpdateRequest,
        LocalBulkRecordUpdateResult,
        LocalBulkRecordUpdateReport;
export '../records/local_record_comment_models.dart'
    show
        LocalRecordComment,
        LocalRecordCommentTarget,
        LocalRecordCommentHistoryEntry;
export '../records/stage096_internal_note_models.dart'
    show LocalInternalNote, LocalInternalNoteAuditEntry;
export '../records/stage097_user_mentions.dart' show Stage097MentionContentKind;
export '../records/local_business_rule_models.dart'
    show
        LocalBusinessRuleRecordBinding,
        LocalBusinessRuleInvocation,
        LocalBusinessRuleBatchRequest,
        LocalBusinessRuleInvocationResult,
        LocalBusinessRuleBatchReport;
export '../records/local_condition_action_models.dart'
    show
        LocalConditionActionActivationRequest,
        LocalConditionActionRunRequest,
        LocalConditionActionEffectResult,
        LocalConditionActionInvocationResult,
        LocalConditionActionRunReport;
export '../events/local_lifecycle_event_recovery.dart'
    show LocalLifecycleRecoverySummary, LocalLifecycleRecoveryStopReason;
import '../platform/backup/local_workspace_backup_service.dart';

part 'parts/extension_store_models.part.dart';
part 'parts/extension_store_validation.part.dart';
part 'local_data/extension_store_relationships.part.dart';

const _extensionsTable = localExtensionsTableName;
const _docTypesTable = localDocTypesTableName;
const _customFieldsJsonColumn = localCustomFieldsJsonColumn;
const _recordsTable = localRecordsTableName;
const _hostProfileTable = 'local_host_profile';
const _hostRecordDenialsTable = 'local_host_record_read_denials';
const _hostFieldPermissionsTable = 'local_host_field_permissions';
const _localWorkspaceTable = localWorkspaceTableName;
const _localUsersTable = localUsersTableName;
const _localRolesTable = localRolesTableName;
const _localRoleAssignmentsTable = localRoleAssignmentsTableName;
const _localRolePermissionsTable = localRolePermissionsTableName;
const _localPasswordPolicyTable = 'local_password_policy';
const _localNumberingTable = localNumberingCountersTableName;
const _schemaMigrationHistoryTable = localSchemaMigrationHistoryTableName;
const _extensionVersionsTable = 'local_extension_versions';
const _updateRecoveryTable = localExtensionUpdateRecoveryTableName;
const _customizationsTable = localCustomizationsTableName;
const _printTemplateCatalogsTable = 'local_print_template_catalogs';
const _stage081TaskHistorySyncTable = 'stage081_task_history_sync';
const _stage093ReportEffectsTable = 'stage093_scheduled_report_effects';

enum Stage093EffectTestPoint {
  beforePublish,
  afterPublishBeforeAck,
  beforeRetentionCleanup,
}

typedef Stage093EffectTestHook =
    Future<void> Function(Stage093EffectTestPoint point, String eventId);

/// Read-only preview of a DocType schema change and its local data impact.
class LocalPackageUpdatePreview {
  const LocalPackageUpdatePreview({
    required this.moduleId,
    required this.installedVersion,
    required this.packageVersion,
    required this.dependencies,
    required this.schemaChanges,
    required this.blockingReasons,
  });

  final String moduleId;
  final String? installedVersion;
  final String packageVersion;
  final LocalDependencyPreview dependencies;
  final Map<String, LocalSchemaChangePreview> schemaChanges;
  final List<String> blockingReasons;

  bool get canInstall => blockingReasons.isEmpty && dependencies.canActivate;
  bool get isUpdate => installedVersion != null;
}

/// Impact summary shared by disable, uninstall and explicit purge flows.
class LocalExtensionRemovalImpact {
  const LocalExtensionRemovalImpact({
    required this.moduleId,
    required this.version,
    required this.state,
    required this.recordCount,
    required this.schemaHistoryCount,
    required this.recoveryPointCount,
    required this.releasedVersionCount,
    required this.dependentModuleIds,
  });

  final String moduleId;
  final String version;
  final ExtensionState state;
  final int recordCount;
  final int schemaHistoryCount;
  final int recoveryPointCount;
  final int releasedVersionCount;
  final List<String> dependentModuleIds;

  bool get hasDependents => dependentModuleIds.isNotEmpty;
}

/// Immutable, locally released declarative extension snapshot.
class LocalExtensionRelease {
  const LocalExtensionRelease({
    required this.moduleId,
    required this.version,
    required this.contentSha256,
    required this.snapshotJson,
    required this.releasedAtUtc,
  });

  final String moduleId;
  final String version;
  final String contentSha256;
  final Map<String, dynamic> snapshotJson;
  final DateTime releasedAtUtc;

  String get releaseId => '$moduleId@$version';
}

/// One actionable problem found while resolving a local dependency graph.
class LocalDependencyIssue {
  const LocalDependencyIssue({
    required this.code,
    required this.moduleId,
    required this.message,
    required this.path,
  });

  final String code;
  final String moduleId;
  final String message;
  final List<String> path;
}

/// Read-only resolution of dependencies needed to activate one extension.
class LocalDependencyPreview {
  const LocalDependencyPreview({
    required this.rootModuleId,
    required this.activationOrder,
    required this.issues,
  });

  final String rootModuleId;
  final List<String> activationOrder;
  final List<LocalDependencyIssue> issues;

  bool get canActivate => issues.isEmpty;
}

LocalExtensionRelease _localExtensionReleaseFromRow(Map<String, Object?> row) {
  try {
    final moduleId = row['module_id']! as String;
    final version = row['version']! as String;
    semverParts(version);
    final source = jsonDecode(row['snapshot_json']! as String);
    if (source is! Map) {
      throw const FormatException('Release snapshot must be an object.');
    }
    final snapshot = Map<String, dynamic>.from(source);
    final digest = sha256
        .convert(utf8.encode(canonicalJson(snapshot)))
        .toString();
    if (digest != row['content_sha256']! as String) {
      throw const FormatException('Release snapshot digest is invalid.');
    }
    final bundle = ExtensionBundle.fromJson(
      snapshot,
      allowSensitiveDocTypes: true,
    );
    if (bundle.moduleId != moduleId || bundle.version != version) {
      throw const FormatException('Release identity does not match snapshot.');
    }
    return LocalExtensionRelease(
      moduleId: moduleId,
      version: version,
      contentSha256: digest,
      snapshotJson: immutableJson(snapshot) as Map<String, dynamic>,
      releasedAtUtc: DateTime.parse(row['released_at_utc']! as String),
    );
  } on Object {
    throw const ExtensionStoreException(
      'RELEASE_INTEGRITY_FAILURE',
      'A stored extension release failed its integrity checks.',
    );
  }
}

/// Durable device-local extension drafts, schemas and provisional records.
/// This store deliberately has no Host transport or approval authority.
Future<T> _withLocalDatabaseWriteQueue<T>(
  String databaseKey,
  Future<T> Function() action,
) => LocalStoreTransactionCoordinator.withDatabaseWriteQueue(
  databaseKey,
  action,
);

class LocalExtensionStore
    implements
        LocalIdentityStorePort,
        LocalUserAdministrationPort,
        LocalRoleAdministrationPort,
        LocalOwnerSecurityPort,
        LocalPasswordPolicyPort,
        LocalJobAuthorizationPort,
        LocalScheduleAuthorizationPort {
  LocalExtensionStore._(
    this._database,
    this._transactions,
    this._factory,
    DateTime Function() clock,
    this.platformApiVersion,
    bool enforceLocalIdentity,
    Map<String, LocalJobHandler> jobHandlers,
    this._stage093EffectTestHook,
    bool enableTransactionMetadataCache,
    LocalRecordFieldMetadataCacheObserver? transactionMetadataCacheObserver,
  ) : _clock = clock,
      enforceLocalIdentity = enforceLocalIdentity {
    _identity = LocalIdentityRepository(
      transactions: _transactions,
      enforceIdentity: enforceLocalIdentity,
      clock: clock,
      extensionSchema: () => _schemaReads,
    );
    _currencyService = LocalMultipleCurrencyService(
      transactions: _transactions,
      authorization: _LocalCurrencyAuthorizationAdapter(_identity),
      utcNow: () => clock().toUtc(),
    );
    _auditEvents = LocalAuditEventRepository(
      transactions: _transactions,
      identity: _identity,
      clock: clock,
      newId: generateLocalIdentityId,
    );
    _identity.attachAuditEventPort(_auditEvents);
    LocalAuditEventRepository.registerForStore(this, _auditEvents);
    _lifecycleBindings = LocalLifecycleAutomationBindingRepository(
      transactions: _transactions,
    );
    _lifecycleOutbox = LocalLifecycleEventOutboxRepository(
      transactions: _transactions,
      identity: _identity,
      identityIds: _identity,
      clock: clock,
    );
    _catalog = LocalApplicationCatalogRepository(
      transactions: _transactions,
      identity: _identity,
      clock: clock,
      auditEvents: _auditEvents,
    );
    _schema = LocalSchemaRepository(
      transactions: _transactions,
      identity: _identity,
    );
    _schemaReads = _schema;
    _recordPermissions = LocalRecordPermissionsRepository(
      transactions: _transactions,
      identity: _identity,
      schema: _schemaReads,
    );
    _recordFieldPermissions = LocalRecordFieldPermissionsRepository(
      transactions: _transactions,
      identity: _identity,
      schema: _schema,
      enableTransactionMetadataCache: enableTransactionMetadataCache,
      metadataCacheObserver: transactionMetadataCacheObserver,
    );
    _stage097MentionAccess = _LocalStage097MentionRecipientAdapter(
      identity: _identity,
      canReadTargetForUser:
          (executor, userId, target, visibilityScopeId) async {
            if (executor is! Transaction ||
                !await _identity.userHasPermissionWithin(
                  executor,
                  workspaceId: target.workspaceId,
                  userId: userId,
                  permission: 'platform.extensions.read',
                )) {
              return false;
            }
            final extensionRows = await executor.query(
              _extensionsTable,
              where: 'module_id = ?',
              whereArgs: [target.moduleId],
              limit: 1,
            );
            if (extensionRows.length != 1) return false;
            final extension = LocalExtension.fromRow(extensionRows.single);
            if (!extension.isInstalled ||
                extension.state != ExtensionState.active) {
              return false;
            }
            final bundle = await _readInstalledBundleWithin(
              executor,
              target.moduleId,
            );
            if (bundle.moduleId != target.moduleId ||
                bundle.version != extension.version ||
                !bundle.manifest.entryPoints.contains(target.docTypeName) ||
                !bundle.docTypes.any(
                  (type) => type.name == target.docTypeName,
                )) {
              return false;
            }
            return _recordRepository.canReadTargetForUserWithin(
              executor,
              workspaceId: target.workspaceId,
              userId: userId,
              moduleId: target.moduleId,
              docTypeName: target.docTypeName,
              recordId: target.recordId,
              scope: target.scope,
              internalNoteVisibilityScopeId: visibilityScopeId,
            );
          },
    );
    _stage097MentionDelivery = Stage097LocalMentionDelivery(
      recipients: _stage097MentionAccess,
      notifications: _LocalStage097MentionNotificationAdapter(
        () => _notifications,
      ),
    );
    _recordComments = LocalRecordCommentRepository(
      transactions: _transactions,
      authorization: _LocalRecordCommentAuthorizationAdapter(
        identity: _identity,
        schema: _schemaReads,
        rowPermissions: _recordPermissions,
      ),
      mentionDelivery: _stage097MentionDelivery,
      clock: clock,
      idGenerator: _identity.newLocalIdentityId,
    );
    _internalNotes = Stage096InternalNoteRepository(
      transactions: _transactions,
      authorization: _LocalInternalNoteAuthorizationAdapter(
        identity: _identity,
        recordAuthorization: _LocalRecordCommentAuthorizationAdapter(
          identity: _identity,
          schema: _schemaReads,
          rowPermissions: _recordPermissions,
        ),
      ),
      mentionDelivery: _stage097MentionDelivery,
      clock: clock,
      idGenerator: _identity.newLocalIdentityId,
    );
    _printTemplateStates = Stage091PrintTemplateStateRepository(
      transactions: _transactions,
      identity: _identity,
      fieldPermissions: _recordFieldPermissions,
      context: _LocalPrintTemplateContextAdapter(
        identity: _identity,
        schema: _schemaReads,
        loadBundleWithin: (executor, moduleId) =>
            _readInstalledBundleWithin(executor as Transaction, moduleId),
      ),
      clock: clock,
    );
    _notifications = Stage081LocalNotificationRepository(
      transactions: _transactions,
      authorization: _LocalNotificationAuthorizationAdapter(
        identity: _identity,
        mentionRecipients: _stage097MentionAccess,
        canReadTarget: (executor, target) =>
            _recordRepository.canReadTargetWithin(
              executor as Transaction,
              moduleId: target.moduleId,
              docTypeName: target.docTypeName,
              recordId: target.recordId,
              scope: RecordScope(
                organizationId: target.organizationId,
                companyId: target.companyId,
                branchId: target.branchId,
              ),
            ),
      ),
      clock: clock,
      idGenerator: _identity.newLocalIdentityId,
    );
    _recordRevisionHistory = LocalRecordRevisionHistoryRepository(
      transactions: _transactions,
      identity: _identity,
      schema: _schemaReads,
      rowPermissions: _recordPermissions,
      fieldPermissions: _recordFieldPermissions,
    );
    LocalRecordRevisionHistoryRepository.registerForStore(
      this,
      _recordRevisionHistory,
    );
    _gridPreferences = LocalGridPreferencesRepository(
      transactions: _transactions,
      identity: _identity,
      schema: _schema,
      fieldPermissions: _recordFieldPermissions,
      enforceLocalIdentity: enforceLocalIdentity,
    );
    LocalGridPreferencesRepository.registerForStore(this, _gridPreferences);
    _calendarPreferences = LocalCalendarPreferencesRepository(
      transactions: _transactions,
      identity: _identity,
      schema: _schema,
      fieldPermissions: _recordFieldPermissions,
      enforceLocalIdentity: enforceLocalIdentity,
    );
    LocalCalendarPreferencesRepository.registerForStore(
      this,
      _calendarPreferences,
    );
    _conditionActions = const LocalConditionActionRepository();
    _numbering = LocalNumberingRepository(
      transactions: _transactions,
      identity: _identity,
      schema: _schemaReads,
      clock: clock,
    );
    final recordRepository = LocalRecordRepository(
      transactions: _transactions,
      identity: _identity,
      identityIds: _identity,
      schema: _schemaReads,
      permissions: enforceLocalIdentity ? _recordPermissions : null,
      fieldPermissions: enforceLocalIdentity ? _recordFieldPermissions : null,
      // Preserve the explicit legacy/test compatibility mode. With identity
      // enforcement disabled there is no authenticated local subject from
      // which to resolve a row policy; applying S042 here would change the
      // documented compatibility behavior. Production/default composition
      // keeps identity enforcement enabled and always applies row policy.
      enforceLocalIdentity: enforceLocalIdentity,
      numbering: _numbering,
      clock: clock,
      auditEvents: _auditEvents,
      revisionHistory: _recordRevisionHistory,
      sharedOperationPolicy: _catalog,
      conditionActions: _conditionActions,
      lifecycleOutbox: enforceLocalIdentity ? _lifecycleOutbox : null,
      lifecycleBindings: enforceLocalIdentity ? _lifecycleBindings : null,
    );
    _recordData = recordRepository;
    _recordOperations = recordRepository;
    _aggregateService = LocalDataAggregationService(
      records: _recordOperations,
      fieldAuthorization: _LocalAggregateFieldAuthorizationAdapter(
        _identity,
        _recordFieldPermissions,
      ),
      metadata: _LocalAggregateMetadataAdapter(this),
      readSnapshot: _LocalAggregateReadSnapshotAdapter(this),
    );
    _recordRepository = recordRepository;
    _recordSharing = LocalRecordSharingRepository(
      transactions: _transactions,
      authorization: Stage098LocalRecordSharingAuthorizationAdapter(
        identity: _identity,
        schema: _schemaReads,
        rowPermissions: _recordPermissions,
        records: recordRepository,
      ),
      auditEvents: _auditEvents,
      clock: clock,
      idGenerator: _identity.newLocalIdentityId,
    );
    if (enforceLocalIdentity) {
      recordRepository.attachSharingRepository(_recordSharing);
    }
    _tasks = enforceLocalIdentity
        ? LocalTaskRepository(
            transactions: _transactions,
            identity: _identity,
            targetAccess: LocalTaskTargetAccessAdapter(
              identity: _identity,
              schema: _schema,
              rowPermissions: _recordPermissions,
            ),
            clock: clock,
            newId: _identity.newLocalIdentityId,
          )
        : null;
    _workflowRepository = enforceLocalIdentity
        ? LocalWorkflowRepository(
            database: _database,
            access: LocalWorkflowSessionAccess(
              identity: _identity,
              recordPermissions: _recordPermissions,
              readRecordSnapshot: _readWorkflowRecordSnapshotWithin,
            ),
            evaluateCondition: (transaction, instance, transition) async {
              if (transition.condition == null) return true;
              throw const ContractError(
                'INLINE_WORKFLOW_CONDITION_UNSUPPORTED',
                'Publish a pinned condition graph for this workflow condition.',
              );
            },
            evaluateConditionGraph:
                _recordRepository.evaluateLocalWorkflowConditionGraphWithin,
            runAction: (transaction, before, after, transition, eventId) async {
              final graphId = transition.actionGraphId;
              final graphVersion = transition.actionGraphVersion;
              if (graphId == null && graphVersion == null) return;
              if (graphId == null || graphVersion == null) {
                throw const ContractError(
                  'INVALID_WORKFLOW_ACTION_GRAPH',
                  'A workflow action graph requires an exact ID and version.',
                );
              }
              final recordRevision = await _readWorkflowRecordRevisionWithin(
                transaction,
                before,
              );
              await _recordRepository.executeWorkflowTransitionActionWithin(
                transaction,
                before: before,
                after: after,
                transition: transition,
                expectedRecordRevision: recordRevision,
                eventId: eventId,
              );
            },
            validateConditionGraphProfile: (transaction, graphId, version) =>
                _recordRepository.requireConditionOnlyGraphProfileWithin(
                  transaction,
                  graphId: graphId,
                  graphVersion: version,
                ),
          )
        : null;
    _workflowApprovals = enforceLocalIdentity
        ? LocalWorkflowApprovalRepository(
            database: _database,
            access: LocalWorkflowSessionAccess(
              identity: _identity,
              recordPermissions: _recordPermissions,
              readRecordSnapshot: _readWorkflowRecordSnapshotWithin,
            ),
          )
        : null;
    if (enforceLocalIdentity) {
      if (jobHandlers.containsKey(stage093ReportScheduleJobType)) {
        throw ArgumentError.value(
          jobHandlers.keys,
          'jobHandlers',
          'The scheduled report handler is registered by the local store.',
        );
      }
      final handlers = <String, LocalJobHandler>{
        ...jobHandlers,
        stage093ReportScheduleJobType: _Stage093ReportQueueHandler(this),
        'workflow.transition': _Stage081ScheduledWorkflowNotificationHandler(
          handler: LocalWorkflowTransitionJobHandler(_workflowRepository!),
          notifications: _notifications,
          identity: _identity,
        ),
      };
      _jobQueue = LocalJobQueue(
        transactions: _transactions,
        authorization: this,
        handlers: handlers,
        newId: _identity.newLocalIdentityId,
        clock: clock,
      );
      _scheduleJobTypes = Set.unmodifiable(handlers.keys);
      _schedules = LocalScheduleService(
        transactions: _transactions,
        authorization: this,
        timeZones: const IanaLocalScheduleTimeZoneRules(),
        jobQueue: _jobQueue!,
        newId: _identity.newLocalIdentityId,
        clock: clock,
      );
    } else {
      _jobQueue = null;
      _scheduleJobTypes = const <String>{};
      _schedules = null;
    }
    _localDataMappingExecutor = LocalDataMappingExecutor(
      transactions: _transactions,
      adapter: recordRepository,
    );
    _localDataMappingBindings = LocalDataMappingReferenceBindingRepository(
      transactions: _transactions,
      identity: _identity,
      adapter: recordRepository,
    );
    final lifecycleAuthorization = LocalLifecycleEventReauthorizationAdapter(
      _identity,
    );
    final lifecycleActionExecutor = LocalLifecycleActionExecutor(
      runner: recordRepository,
    );
    final beforeCommitLifecycleHandler = enforceLocalIdentity
        ? LocalLifecycleBeforeCommitHandler(
            automations: _lifecycleBindings,
            authorization: lifecycleAuthorization,
            actions: lifecycleActionExecutor,
          )
        : null;
    if (beforeCommitLifecycleHandler != null) {
      recordRepository.attachBeforeCommitLifecycleHandler(
        beforeCommitLifecycleHandler,
      );
    }
    if (enforceLocalIdentity) {
      recordRepository.attachDataMappingLiveSourceRefresh(
        LocalDataMappingLiveSourceRefresh(
          executor: _localDataMappingExecutor,
          resolver: _localDataMappingBindings,
          authorization: _localDataMappingBindings,
          bindingRevision: _localDataMappingBindings,
        ),
      );
    }
    if (enforceLocalIdentity) {
      final dispatcher = LocalLifecycleEventDispatcher(
        transactions: _transactions,
        outbox: _lifecycleOutbox,
        automationResolver: _lifecycleBindings,
        authorization: lifecycleAuthorization,
        executor: lifecycleActionExecutor,
        clock: clock,
      );
      _lifecycleEventRecovery = LocalLifecycleEventRecovery(dispatcher);
    } else {
      _lifecycleEventRecovery = null;
    }
    _relationships = LocalRelationshipRepository(
      transactions: _transactions,
      identity: _identity,
      schema: _schemaReads,
      records: _recordData,
      permissions: enforceLocalIdentity ? _recordPermissions : null,
      clock: clock,
    );
    _recordDeletion = LocalRecordDeletionRepository(
      transactions: _transactions,
      identity: _identity,
      schema: _schemaReads,
      relationships: _relationships,
      numbering: _numbering,
      permissions: enforceLocalIdentity ? _recordPermissions : null,
      clock: clock,
      auditEvents: _auditEvents,
      revisionHistory: _recordRevisionHistory,
      lifecycleOutbox: enforceLocalIdentity ? _lifecycleOutbox : null,
      lifecycleBindings: enforceLocalIdentity ? _lifecycleBindings : null,
      beforeCommitLifecycleHandler: beforeCommitLifecycleHandler,
    );
    _lifecycle = LocalApplicationLifecycleRepository(
      transactions: _transactions,
      identity: _identity,
      catalog: _catalog,
      records: _recordData,
      identityIds: _identity,
      relationships: _relationships,
      schema: _schema,
      platformApiVersion: platformApiVersion,
      numbering: _numbering,
      clock: clock,
      auditEvents: _auditEvents,
    );
    _schemaOperations = LocalSchemaOperationsRepository(
      transactions: _transactions,
      identity: _identity,
      schema: _schema,
      records: _recordData,
      relationships: _relationships,
      numbering: _numbering,
      clock: clock,
    );
  }

  final Database _database;
  native_sqlite.Database? _navigationChangeReader;
  int _navigationChangeReaderGeneration = 0;
  final LocalStoreTransactionCoordinator _transactions;
  final DatabaseFactory _factory;
  final DateTime Function() _clock;
  final String platformApiVersion;
  final bool enforceLocalIdentity;
  final Stage093EffectTestHook? _stage093EffectTestHook;
  late final LocalIdentityRepository _identity;
  late final LocalMultipleCurrencyService _currencyService;
  late final LocalDataAggregationService _aggregateService;
  late final LocalAuditEventRepository _auditEvents;
  late final LocalLifecycleEventOutboxRepository _lifecycleOutbox;
  late final LocalLifecycleAutomationBindingRepository _lifecycleBindings;
  late final LocalLifecycleEventRecovery? _lifecycleEventRecovery;
  late final LocalApplicationCatalogRepository _catalog;
  late final LocalApplicationLifecycleRepository _lifecycle;
  late final LocalSchemaOperationsRepository _schemaOperations;
  late final LocalSchemaRepository _schema;
  late final LocalRecordPermissionsRepository _recordPermissions;
  late final LocalRecordFieldPermissionsRepository _recordFieldPermissions;
  late final LocalRecordSharingRepository _recordSharing;
  late final _LocalStage097MentionRecipientAdapter _stage097MentionAccess;
  late final Stage097LocalMentionDelivery _stage097MentionDelivery;
  late final LocalRecordCommentRepository _recordComments;
  late final Stage096InternalNoteRepository _internalNotes;
  late final Stage091PrintTemplateStateRepository _printTemplateStates;
  late final Stage081LocalNotificationRepository _notifications;
  late final LocalRecordRevisionHistoryRepository _recordRevisionHistory;
  late final LocalGridPreferencesRepository _gridPreferences;
  late final LocalCalendarPreferencesRepository _calendarPreferences;
  late final LocalConditionActionRepository _conditionActions;
  late final LocalSchemaReadPort _schemaReads;
  late final LocalNumberingPort _numbering;
  late final LocalRecordDataPort _recordData;
  late final LocalRecordOperationsPort _recordOperations;
  late final LocalRecordRepository _recordRepository;
  late final LocalWorkflowRepository? _workflowRepository;
  late final LocalWorkflowApprovalRepository? _workflowApprovals;
  late final LocalTaskRepository? _tasks;
  late final LocalJobQueue? _jobQueue;
  late final LocalScheduleService? _schedules;
  late final Set<String> _scheduleJobTypes;
  late final LocalDataMappingExecutor _localDataMappingExecutor;
  late final LocalDataMappingReferenceBindingRepository
  _localDataMappingBindings;
  late final LocalRecordDeletionRepository _recordDeletion;
  late final LocalRelationshipPort _relationships;
  final LocalPackageMetadataRepository _packageMetadata =
      const LocalPackageMetadataRepository();

  @override
  Future<LocalWorkspaceInfo?> getLocalWorkspaceInfo() =>
      _identity.getLocalWorkspaceInfo();

  /// Workspace-owned currency and rate persistence on this store's
  /// transaction boundary.
  LocalMultipleCurrencyService get currencies => _currencyService;

  /// Authenticated, owner-scoped local schedules backed by the durable S078
  /// queue. No operating-system or closed-app execution is installed.
  LocalScheduleService get schedules => _requireSchedules();

  /// Typed S093 schedule authoring over the exact queue handlers registered
  /// by this authenticated store. Only the built-in CSV/PDF producers are
  /// accepted; raw paths and executable payloads are never exposed.
  Stage093ScheduledReportService get reportSchedules =>
      Stage093ScheduledReportService(
        schedules: _requireSchedules(),
        registeredJobTypes: _scheduleJobTypes,
        registeredOutputFormats: const {'csv', 'pdf'},
      );

  /// Current-actor-only execution status for the report scheduling surface.
  /// The query exposes bounded display metadata, never the serialized report
  /// request or report contents.
  Future<List<Stage093ReportExecutionSnapshot>> listScheduledReportExecutions({
    String? scheduleId,
    int limit = 50,
  }) async => (await listScheduledReportExecutionsPage(
    scheduleId: scheduleId,
    limit: limit,
  )).executions;

  Future<Stage093ReportExecutionListing> listScheduledReportExecutionsPage({
    String? scheduleId,
    String? moduleId,
    String? reportId,
    int limit = 50,
  }) async {
    if (limit < 1 || limit > 100) throw ArgumentError.value(limit, 'limit');
    if ((moduleId == null) != (reportId == null)) {
      throw ArgumentError('moduleId and reportId must be supplied together.');
    }
    final session = _identity.authenticatedLocalSession;
    if (session == null) throw const LocalJobAuthorizationDenied();
    return _readAuthorizedSnapshot((transaction) async {
      if (!identical(session, _identity.authenticatedLocalSession)) {
        throw const LocalJobAuthorizationDenied();
      }
      final visibleRows = <Map<String, Object?>>[];
      const pageSize = 100;
      const maximumSourceRows = 10000;
      var offset = 0;
      var truncated = false;
      while (visibleRows.length <= limit) {
        final remaining = maximumSourceRows - offset;
        if (remaining <= 0) {
          truncated = true;
          break;
        }
        final pageLimit = remaining < pageSize ? remaining : pageSize;
        if (!identical(session, _identity.authenticatedLocalSession)) {
          throw const LocalJobAuthorizationDenied();
        }
        await _identity.requireLocalPermissionWithin(
          transaction,
          'platform.records.read',
        );
        final rows = await transaction.query(
          _stage093ReportEffectsTable,
          where: scheduleId == null
              ? 'workspace_id = ? AND execution_user_id = ?'
              : 'workspace_id = ? AND execution_user_id = ? AND schedule_id = ?',
          whereArgs: [session.workspaceId, session.userId, ?scheduleId],
          orderBy: 'created_at_utc DESC, event_id DESC',
          limit: pageLimit,
          offset: offset,
        );
        if (!identical(session, _identity.authenticatedLocalSession)) {
          throw const LocalJobAuthorizationDenied();
        }
        for (final row in rows) {
          if (moduleId != null && reportId != null) {
            try {
              final rawPayload = row['payload_json'];
              if (rawPayload is! String) continue;
              final decoded = jsonDecode(rawPayload);
              if (decoded is! Map ||
                  decoded.keys.any((key) => key is! String)) {
                continue;
              }
              final request = Stage093ReportScheduleRequest.fromJobPayload(
                Map<String, Object?>.from(decoded),
              ).request;
              if (request.moduleId != moduleId ||
                  request.reportId != reportId) {
                continue;
              }
            } on Object {
              // Malformed payloads cannot be attributed to a report.
              continue;
            }
          }
          visibleRows.add(row);
          if (visibleRows.length > limit) {
            truncated = true;
            break;
          }
        }
        if (visibleRows.length > limit || rows.length < pageLimit) break;
        offset += rows.length;
        if (offset >= maximumSourceRows) truncated = true;
      }
      if (!identical(session, _identity.authenticatedLocalSession)) {
        throw const LocalJobAuthorizationDenied();
      }
      final executions = visibleRows
          .take(limit)
          .map(Stage093ReportExecutionSnapshot.fromRow)
          .toList(growable: false);
      return Stage093ReportExecutionListing(
        executions: List<Stage093ReportExecutionSnapshot>.unmodifiable(
          executions,
        ),
        truncated: truncated,
      );
    });
  }

  /// Returns only the current actor's schedules for the selected installed
  /// report, without exposing durable payloads or technical IDs to the UI.
  Future<Stage093ReportScheduleListing> listScheduledReportSchedules({
    required String moduleId,
    required String reportId,
    int limit = 100,
  }) async {
    if (limit < 1 || limit > 100) throw ArgumentError.value(limit, 'limit');
    final session = _identity.authenticatedLocalSession;
    if (session == null) throw const LocalJobAuthorizationDenied();
    const pageSize = 100;
    const maximumSourceRows = 10000;
    var offset = 0;
    String? afterScheduleId;
    var truncated = false;
    final matchingSchedules = <LocalScheduleSnapshot>[];
    while (matchingSchedules.length <= limit) {
      final remaining = maximumSourceRows - offset;
      if (remaining <= 0) {
        truncated = true;
        break;
      }
      final pageLimit = remaining < pageSize ? remaining : pageSize;
      if (!identical(session, _identity.authenticatedLocalSession)) {
        throw const LocalJobAuthorizationDenied();
      }
      final schedulePage = await _requireSchedules().listOwned(
        limit: pageLimit,
        afterScheduleId: afterScheduleId,
        orderByScheduleId: true,
      );
      if (!identical(session, _identity.authenticatedLocalSession)) {
        throw const LocalJobAuthorizationDenied();
      }
      if (schedulePage.isEmpty) break;
      afterScheduleId = schedulePage.last.scheduleId;
      final scheduleIds = schedulePage
          .where(
            (schedule) => schedule.jobType == stage093ReportScheduleJobType,
          )
          .map((schedule) => schedule.scheduleId)
          .toList(growable: false);
      if (scheduleIds.isNotEmpty) {
        final matchingIds = await _readAuthorizedSnapshot((transaction) async {
          if (!identical(session, _identity.authenticatedLocalSession)) {
            throw const LocalJobAuthorizationDenied();
          }
          await _identity.requireLocalPermissionWithin(
            transaction,
            'platform.records.read',
          );
          final placeholders = List.filled(scheduleIds.length, '?').join(',');
          final rows = await transaction.query(
            localSchedulesTableName,
            columns: const ['schedule_id', 'payload_json'],
            where: '''workspace_id = ? AND owner_user_id = ? AND job_type = ?
              AND schedule_id IN ($placeholders)''',
            whereArgs: [
              session.workspaceId,
              session.userId,
              stage093ReportScheduleJobType,
              ...scheduleIds,
            ],
            limit: pageSize,
          );
          final ids = <String>{};
          for (final row in rows) {
            final id = row['schedule_id'];
            final payload = row['payload_json'];
            if (id is! String || payload is! String) continue;
            try {
              final decoded = jsonDecode(payload);
              if (decoded is! Map ||
                  decoded.keys.any((key) => key is! String)) {
                continue;
              }
              final request = Stage093ReportScheduleRequest.fromPayload(
                Map<String, Object?>.from(decoded),
              );
              if (request.moduleId == moduleId &&
                  request.reportId == reportId) {
                ids.add(id);
              }
            } on Object {
              // An invalid payload cannot be associated with a report.
            }
          }
          if (!identical(session, _identity.authenticatedLocalSession)) {
            throw const LocalJobAuthorizationDenied();
          }
          return ids;
        });
        matchingSchedules.addAll(
          schedulePage.where(
            (schedule) => matchingIds.contains(schedule.scheduleId),
          ),
        );
        if (matchingSchedules.length > limit) {
          truncated = true;
          break;
        }
      }
      if (!identical(session, _identity.authenticatedLocalSession)) {
        throw const LocalJobAuthorizationDenied();
      }
      if (schedulePage.length < pageLimit) break;
      offset += schedulePage.length;
      if (offset >= maximumSourceRows) truncated = true;
    }
    if (!identical(session, _identity.authenticatedLocalSession)) {
      throw const LocalJobAuthorizationDenied();
    }
    return Stage093ReportScheduleListing(
      schedules: List<LocalScheduleSnapshot>.unmodifiable(
        matchingSchedules.take(limit),
      ),
      truncated: truncated,
    );
  }

  /// Opens a completed scheduled output only after reauthorizing its execution
  /// row and verifying the retained file against the stored publication hash.
  /// Callers pass an execution ID from the actor-filtered status projection;
  /// paths and filenames are never supplied by UI code.
  Future<void> openScheduledReportOutput(
    String eventId, {
    bool revealInFolder = false,
  }) async {
    final session = _identity.authenticatedLocalSession;
    if (session == null) throw const LocalJobAuthorizationDenied();
    if (eventId.isEmpty || eventId.length > 256) {
      throw const ExtensionStoreException(
        'SCHEDULE_REPORT_OUTPUT_MISSING',
        'The scheduled report output is unavailable.',
      );
    }
    final output = await _readAuthorizedSnapshot((transaction) async {
      if (!identical(session, _identity.authenticatedLocalSession)) {
        throw const LocalJobAuthorizationDenied();
      }
      await _identity.requireLocalPermissionWithin(
        transaction,
        'platform.records.read',
      );
      final rows = await transaction.query(
        _stage093ReportEffectsTable,
        columns: const ['output_name', 'output_sha256', 'state'],
        where: 'workspace_id = ? AND execution_user_id = ? AND event_id = ?',
        whereArgs: [session.workspaceId, session.userId, eventId],
        limit: 1,
      );
      if (!identical(session, _identity.authenticatedLocalSession)) {
        throw const LocalJobAuthorizationDenied();
      }
      if (rows.length != 1 || rows.single['state'] != 'COMPLETED') {
        throw const ExtensionStoreException(
          'SCHEDULE_REPORT_OUTPUT_MISSING',
          'The scheduled report output is unavailable.',
        );
      }
      final name = rows.single['output_name'];
      final digest = rows.single['output_sha256'];
      if (name is! String ||
          !RegExp(r'^scheduled-[a-f0-9]{64}\.(csv|pdf)$').hasMatch(name) ||
          digest is! String ||
          !RegExp(r'^[a-f0-9]{64}$').hasMatch(digest)) {
        throw const ExtensionStoreException(
          'SCHEDULE_REPORT_OUTPUT_MISSING',
          'The scheduled report output is unavailable.',
        );
      }
      return (name: name, digest: digest);
    });

    final directory = await _existingScheduledReportTargetDirectory();
    final file = File(p.join(directory.path, output.name));
    if (await FileSystemEntity.type(file.path, followLinks: false) !=
            FileSystemEntityType.file ||
        await _fileSha256(file) != output.digest ||
        !identical(session, _identity.authenticatedLocalSession)) {
      throw const ExtensionStoreException(
        'SCHEDULE_REPORT_OUTPUT_MISSING',
        'The scheduled report output is unavailable.',
      );
    }
    final currentDirectory = await _existingScheduledReportTargetDirectory();
    if (p.normalize(p.absolute(currentDirectory.path)) !=
            p.normalize(p.absolute(directory.path)) ||
        await FileSystemEntity.type(file.path, followLinks: false) !=
            FileSystemEntityType.file ||
        await _fileSha256(file) != output.digest ||
        !identical(session, _identity.authenticatedLocalSession)) {
      throw const ExtensionStoreException(
        'SCHEDULE_REPORT_OUTPUT_MISSING',
        'The scheduled report output is unavailable.',
      );
    }
    try {
      await openScheduledReportOutputPath(
        file.path,
        revealInFolder: revealInFolder,
        isStillAuthorized: () =>
            identical(session, _identity.authenticatedLocalSession),
      );
    } on Object {
      if (!identical(session, _identity.authenticatedLocalSession)) {
        throw const LocalJobAuthorizationDenied();
      }
      throw const ExtensionStoreException(
        'SCHEDULE_REPORT_OUTPUT_OPEN_FAILED',
        'The scheduled report could not be opened.',
      );
    }
  }

  /// Owner-authorized lifecycle for workspace-local record share grants.
  /// Each repository call rechecks the current local session and target.
  LocalRecordSharingRepository get recordSharing {
    _ensureOpen();
    return _recordSharing;
  }

  LocalScheduleService _requireSchedules() {
    _ensureOpen();
    final service = _schedules;
    if (service == null) {
      throw const ExtensionStoreException(
        'LOCAL_IDENTITY_REQUIRED',
        'Local schedules require an authenticated identity-enabled workspace.',
      );
    }
    return service;
  }

  Set<String> get supportedLocalScheduleJobTypes =>
      Set.unmodifiable(_scheduleJobTypes);

  Future<void> _recordScheduledReportEffectWithin(
    Transaction transaction,
    LocalDurableJob job,
    String idempotencyKey,
  ) async {
    final occurrence = Stage093ReportScheduleRequest.fromJobPayload(
      job.payload,
    );
    if (job.jobType != stage093ReportScheduleJobType ||
        job.status != LocalJobStatus.leased ||
        job.idempotencyKey != idempotencyKey ||
        occurrence.eventId != idempotencyKey ||
        occurrence.request.destinationProfileId !=
            stage093DocumentsReportsProfile) {
      throw const LocalJobHandlerFailure('SCHEDULE_REPORT_INVALID');
    }
    final leasedRows = await transaction.query(
      localDurableJobsTableName,
      columns: const ['payload_json', 'execution_user_id', 'status'],
      where: '''job_id = ? AND workspace_id = ? AND idempotency_key = ?
        AND job_type = ? AND execution_user_id = ? AND status = 'LEASED' ''',
      whereArgs: [
        job.id,
        job.workspaceId,
        idempotencyKey,
        stage093ReportScheduleJobType,
        job.executionUserId,
      ],
      limit: 2,
    );
    if (leasedRows.length != 1 ||
        leasedRows.single['payload_json'] != canonicalJson(job.payload)) {
      throw const LocalJobHandlerFailure('SCHEDULE_LEASE_UNAVAILABLE');
    }
    // The handler may record effects only for a real S079 occurrence which
    // this queue has persisted and leased. Caller supplied payload metadata
    // alone is never sufficient proof of a schedule execution.
    final occurrenceRows = await transaction.query(
      localScheduleOccurrencesTableName,
      where: '''workspace_id = ? AND schedule_id = ? AND event_id = ?
        AND job_type = ? AND execution_user_id = ?''',
      whereArgs: [
        job.workspaceId,
        occurrence.scheduleId,
        occurrence.eventId,
        job.jobType,
        job.executionUserId,
      ],
      limit: 2,
    );
    if (occurrenceRows.length != 1 ||
        occurrenceRows.single['payload_json'] != canonicalJson(job.payload)) {
      throw const LocalJobHandlerFailure('SCHEDULE_OCCURRENCE_UNAVAILABLE');
    }
    final extension = await _getExtensionWithin(
      transaction,
      occurrence.request.moduleId,
    );
    if (extension == null ||
        !extension.isInstalled ||
        extension.state != ExtensionState.active ||
        extension.version != occurrence.request.reportVersion) {
      throw const LocalJobHandlerFailure(
        'SCHEDULE_REPORT_UNAVAILABLE',
        retryable: true,
      );
    }
    final payloadJson = canonicalJson(job.payload);
    final hash = sha256.convert(utf8.encode(occurrence.eventId)).toString();
    final outputName = 'scheduled-$hash.${occurrence.request.outputFormat}';
    final now = _clock().toUtc().toIso8601String();
    await transaction.insert(_stage093ReportEffectsTable, {
      'workspace_id': job.workspaceId,
      'event_id': occurrence.eventId,
      'schedule_id': occurrence.scheduleId,
      'execution_user_id': job.executionUserId,
      'payload_json': payloadJson,
      'state': 'PENDING',
      'output_name': outputName,
      'created_at_utc': now,
      'updated_at_utc': now,
    }, conflictAlgorithm: ConflictAlgorithm.ignore);
    final rows = await transaction.query(
      _stage093ReportEffectsTable,
      where: 'workspace_id = ? AND event_id = ?',
      whereArgs: [job.workspaceId, occurrence.eventId],
      limit: 1,
    );
    if (rows.length != 1 ||
        rows.single['schedule_id'] != occurrence.scheduleId ||
        rows.single['execution_user_id'] != job.executionUserId ||
        rows.single['payload_json'] != payloadJson ||
        rows.single['output_name'] != outputName) {
      throw const LocalJobHandlerFailure('SCHEDULE_OCCURRENCE_CONFLICT');
    }
  }

  /// Enqueues due schedules and runs a bounded number of durable jobs only
  /// while the caller explicitly dispatches from the foreground.
  Future<List<LocalJobRunResult>> dispatchDueLocalSchedulesForeground({
    int maxSchedules = 100,
    int maxJobs = 20,
    bool Function()? canContinue,
  }) async {
    final schedules = _requireSchedules();
    if (maxJobs < 1 || maxJobs > 20) {
      throw ArgumentError.value(maxJobs, 'maxJobs');
    }
    final session = _identity.authenticatedLocalSession;
    if (session == null) throw const LocalJobAuthorizationDenied();
    // Failure bookkeeping is scoped to the authenticated execution identity;
    // it never reads report contents or authorizes publication.
    if (await _failRevokedScheduledReportEffects(session)) {
      throw const ExtensionStoreException(
        'LOCAL_PERMISSION_DENIED',
        'Report execution permission is unavailable.',
      );
    }
    await schedules.enqueueDue(
      limit: maxSchedules,
      isSessionCurrent: () =>
          identical(session, _identity.authenticatedLocalSession),
      canContinue: canContinue,
    );
    if (!identical(session, _identity.authenticatedLocalSession)) {
      throw const LocalJobAuthorizationDenied();
    }
    if (canContinue != null && !canContinue()) return const [];
    final results = await runLocalJobsForeground(
      maxJobs: maxJobs,
      canContinue: canContinue,
    );
    await _processPendingScheduledReportEffects(
      limit: maxJobs,
      expectedSession: session,
      canContinue: canContinue,
    );
    return results;
  }

  /// Runs the foreground scheduler poll with normal authorization and expiry
  /// checks, while preventing its session reads from counting as user input.
  Future<T> runScheduledWorkWithoutHumanActivity<T>(
    Future<T> Function() action,
  ) => _identity.runWithoutHumanActivity(action);

  Future<bool> _failRevokedScheduledReportEffects(
    LocalWorkspaceSession session,
  ) async {
    return _transactions.runRetryingWrite((transaction) async {
      if (!identical(session, _identity.authenticatedLocalSession)) {
        throw const LocalJobAuthorizationDenied();
      }
      final permitted = await _identity.userHasPermissionWithin(
        transaction,
        workspaceId: session.workspaceId,
        userId: session.userId,
        permission: 'platform.records.read',
      );
      if (!identical(session, _identity.authenticatedLocalSession)) {
        throw const LocalJobAuthorizationDenied();
      }
      if (permitted) return false;
      await transaction.update(
        _stage093ReportEffectsTable,
        {
          'state': 'FAILED',
          'claim_at_utc': null,
          'next_attempt_at_utc': null,
          'last_error_code': 'SCHEDULE_REPORT_AUTHORIZATION_FAILED',
          'updated_at_utc': _clock().toUtc().toIso8601String(),
        },
        where:
            "workspace_id = ? AND execution_user_id = ? AND state IN ('PENDING', 'PUBLISHING')",
        whereArgs: [session.workspaceId, session.userId],
      );
      if (!identical(session, _identity.authenticatedLocalSession)) {
        throw const LocalJobAuthorizationDenied();
      }
      return true;
    });
  }

  Future<void> _processPendingScheduledReportEffects({
    required int limit,
    required LocalWorkspaceSession expectedSession,
    bool Function()? canContinue,
  }) async {
    if (limit < 1 || limit > 20) throw ArgumentError.value(limit, 'limit');
    if (!identical(expectedSession, _identity.authenticatedLocalSession)) {
      throw const LocalJobAuthorizationDenied();
    }
    final rows = await _transactions.withDatabaseExecutor(
      (executor) => executor.query(
        _stage093ReportEffectsTable,
        where: '''workspace_id = ? AND execution_user_id = ? AND
          state IN ('PENDING', 'PUBLISHING')
          AND (next_attempt_at_utc IS NULL OR next_attempt_at_utc <= ?)
          AND (claim_at_utc IS NULL OR claim_at_utc <= ?)''',
        whereArgs: [
          expectedSession.workspaceId,
          expectedSession.userId,
          _clock().toUtc().toIso8601String(),
          _clock()
              .toUtc()
              .subtract(const Duration(minutes: 10))
              .toIso8601String(),
        ],
        orderBy: 'created_at_utc ASC, event_id ASC',
        limit: limit,
      ),
    );
    for (final row in rows) {
      if (canContinue != null && !canContinue()) return;
      if (!identical(expectedSession, _identity.authenticatedLocalSession)) {
        throw const LocalJobAuthorizationDenied();
      }
      if (await _failRevokedScheduledReportEffects(expectedSession)) {
        throw const ExtensionStoreException(
          'LOCAL_PERMISSION_DENIED',
          'Report execution permission is unavailable.',
        );
      }
      final claimed = await _claimScheduledReportEffect(
        workspaceId: expectedSession.workspaceId,
        userId: expectedSession.userId,
        eventId: row['event_id']! as String,
        state: row['state']! as String,
      );
      if (claimed == null) continue;
      final claimAt = claimed['claim_at_utc']! as String;
      try {
        await _publishScheduledReportEffect(claimed, expectedSession);
      } on Object catch (error) {
        final cause = error is LocalReportCsvExportFailure
            ? error.cause
            : error;
        final code = switch (cause) {
          ExtensionStoreException() => cause.code,
          LocalJobHandlerFailure() => cause.code,
          LocalReportCsvDestinationAlreadyExists() ||
          Stage092PdfDestinationExists() => 'SCHEDULE_REPORT_OUTPUT_CONFLICT',
          ContractError() => cause.code,
          LocalJobAuthorizationDenied() =>
            'SCHEDULE_REPORT_AUTHORIZATION_FAILED',
          LocalReportCsvExportContextChanged() =>
            'SCHEDULE_REPORT_CONTEXT_CHANGED',
          _ => switch (error) {
            LocalReportCsvExportFailure(
              stage: LocalReportCsvExportFailureStage.context,
            ) =>
              'SCHEDULE_REPORT_CONTEXT_CHANGED',
            LocalReportCsvExportFailure(
              stage: LocalReportCsvExportFailureStage.loadAuthorizedResult,
            ) =>
              'SCHEDULE_REPORT_AUTHORIZATION_FAILED',
            LocalReportCsvExportFailure(
              stage: LocalReportCsvExportFailureStage.serialize,
            ) =>
              'SCHEDULE_REPORT_SERIALIZATION_FAILED',
            LocalReportCsvExportFailure() => 'SCHEDULE_REPORT_OUTPUT_FAILED',
            _ => 'SCHEDULE_REPORT_FAILED',
          },
        };
        final attempts = (claimed['attempt_count'] as int? ?? 0) + 1;
        final retryable =
            attempts < 5 && _isRetryableScheduledReportError(error, code);
        await _finishScheduledReportAttempt(
          workspaceId: expectedSession.workspaceId,
          userId: expectedSession.userId,
          eventId: row['event_id']! as String,
          claimAt: claimAt,
          state: retryable ? 'PENDING' : 'FAILED',
          attempts: attempts,
          retryAt: retryable
              ? _clock().toUtc().add(
                  Duration(seconds: 30 * (1 << (attempts - 1))),
                )
              : null,
          errorCode: _safeScheduledReportError(code),
        );
      }
    }
  }

  Future<Map<String, Object?>?> _claimScheduledReportEffect({
    required String workspaceId,
    required String userId,
    required String eventId,
    required String state,
  }) async {
    final now = _clock().toUtc();
    final session = _identity.authenticatedLocalSession;
    if (session == null ||
        session.workspaceId != workspaceId ||
        session.userId != userId) {
      throw const LocalJobAuthorizationDenied();
    }
    return _transactions.runRetryingWrite((transaction) async {
      if (!identical(session, _identity.authenticatedLocalSession)) {
        throw const LocalJobAuthorizationDenied();
      }
      await _identity.requireLocalPermissionWithin(
        transaction,
        'platform.records.read',
      );
      final changed = await transaction.update(
        _stage093ReportEffectsTable,
        {
          'claim_at_utc': now.toIso8601String(),
          'updated_at_utc': now.toIso8601String(),
        },
        where:
            '''workspace_id = ? AND execution_user_id = ? AND event_id = ? AND state = ?
          AND (claim_at_utc IS NULL OR claim_at_utc <= ?)
          AND (next_attempt_at_utc IS NULL OR next_attempt_at_utc <= ?)''',
        whereArgs: [
          workspaceId,
          userId,
          eventId,
          state,
          now.subtract(const Duration(minutes: 10)).toIso8601String(),
          now.toIso8601String(),
        ],
      );
      if (changed != 1) return null;
      final rows = await transaction.query(
        _stage093ReportEffectsTable,
        where:
            'workspace_id = ? AND execution_user_id = ? AND event_id = ? AND claim_at_utc = ?',
        whereArgs: [workspaceId, userId, eventId, now.toIso8601String()],
        limit: 1,
      );
      return rows.single;
    });
  }

  bool _isRetryableScheduledReportError(Object error, String code) {
    if (error is LocalJobAuthorizationDenied ||
        code.contains('AUTHORIZATION') ||
        code.contains('PERMISSION') ||
        code.contains('CONFLICT') ||
        code.contains('INVALID') ||
        code.contains('SOURCE_CHANGED') ||
        code.contains('UNAVAILABLE') ||
        code.contains('CANCELLED') ||
        code.contains('CONTEXT_CHANGED')) {
      return false;
    }
    return error is FileSystemException ||
        (error is LocalReportCsvExportFailure &&
            (error.stage == LocalReportCsvExportFailureStage.destination ||
                error.stage == LocalReportCsvExportFailureStage.publish)) ||
        (error is LocalJobHandlerFailure && error.retryable) ||
        code.contains('OUTPUT_FAILED');
  }

  Future<void> _finishScheduledReportAttempt({
    required String workspaceId,
    required String userId,
    required String eventId,
    required String claimAt,
    required String state,
    required int attempts,
    required DateTime? retryAt,
    required String errorCode,
  }) async {
    final session = _identity.authenticatedLocalSession;
    if (session == null ||
        session.workspaceId != workspaceId ||
        session.userId != userId) {
      throw const LocalJobAuthorizationDenied();
    }
    await _transactions.runRetryingWrite((transaction) async {
      if (!identical(session, _identity.authenticatedLocalSession)) {
        throw const LocalJobAuthorizationDenied();
      }
      // The permission denial can itself be the reason for failure.
      // Keep the identity and claim fence; never authorize output here.
      final mayRead = await _identity.userHasPermissionWithin(
        transaction,
        workspaceId: workspaceId,
        userId: userId,
        permission: 'platform.records.read',
      );
      if (!identical(session, _identity.authenticatedLocalSession)) {
        throw const LocalJobAuthorizationDenied();
      }
      final rows = await transaction.query(
        _stage093ReportEffectsTable,
        columns: const ['state'],
        where: '''workspace_id = ? AND execution_user_id = ? AND event_id = ?
          AND state IN ('PENDING', 'PUBLISHING') AND claim_at_utc = ?''',
        whereArgs: [workspaceId, userId, eventId, claimAt],
        limit: 1,
      );
      // A competing/recovered claim or completed effect must never be
      // overwritten by a stale worker's failure path.
      if (rows.isEmpty) return;
      final persistedState = rows.single['state'];
      final changed = await transaction.update(
        _stage093ReportEffectsTable,
        {
          'state': !mayRead
              ? 'FAILED'
              : (state == 'PENDING' ? persistedState : state),
          'attempt_count': attempts,
          'next_attempt_at_utc': mayRead ? retryAt?.toIso8601String() : null,
          'claim_at_utc': null,
          'last_error_code': mayRead
              ? errorCode
              : 'SCHEDULE_REPORT_AUTHORIZATION_FAILED',
          'updated_at_utc': _clock().toUtc().toIso8601String(),
        },
        where: '''workspace_id = ? AND execution_user_id = ? AND event_id = ?
          AND state IN ('PENDING', 'PUBLISHING') AND claim_at_utc = ?''',
        whereArgs: [workspaceId, userId, eventId, claimAt],
      );
      if (changed != 1) {
        throw const LocalJobHandlerFailure('SCHEDULE_REPORT_STATE_CHANGED');
      }
    });
  }

  Future<void> _publishScheduledReportEffect(
    Map<String, Object?> effect,
    LocalWorkspaceSession expectedSession,
  ) async {
    final eventId = effect['event_id']! as String;
    final state = effect['state']! as String;
    final payload = jsonDecode(effect['payload_json']! as String);
    if (payload is! Map || payload.keys.any((key) => key is! String)) {
      throw const LocalJobHandlerFailure('SCHEDULE_REPORT_INVALID');
    }
    final occurrence = Stage093ReportScheduleRequest.fromJobPayload(
      Map<String, Object?>.from(payload),
    );
    if (occurrence.eventId != eventId ||
        occurrence.scheduleId != effect['schedule_id'] ||
        occurrence.request.destinationProfileId !=
            stage093DocumentsReportsProfile) {
      throw const LocalJobHandlerFailure('SCHEDULE_REPORT_INVALID');
    }
    final initial = await _loadScheduledReportSnapshot(
      occurrence.request,
      expectedSession,
    );
    final sourceDigest = _scheduledReportSourceHash(initial);
    final target = await _scheduledReportTarget(
      effect['output_name']! as String,
      occurrence.request.outputFormat,
    );
    final existingType = await FileSystemEntity.type(
      target.path,
      followLinks: false,
    );
    final priorHash = effect['output_sha256'] as String?;
    final priorSourceHash = effect['source_sha256'] as String?;
    if (state == 'PUBLISHING' && existingType == FileSystemEntityType.file) {
      if (priorHash == null || await _fileSha256(target) != priorHash) {
        throw const LocalJobHandlerFailure('SCHEDULE_REPORT_OUTPUT_CONFLICT');
      }
      await _setScheduledReportEffectState(
        workspaceId: expectedSession.workspaceId,
        userId: expectedSession.userId,
        eventId: eventId,
        state: 'COMPLETED',
        expectedState: 'PUBLISHING',
        expectedClaimAt: effect['claim_at_utc']! as String,
        outputSha256: priorHash,
      );
      try {
        await _stage093EffectTestHook?.call(
          Stage093EffectTestPoint.beforeRetentionCleanup,
          eventId,
        );
        await _pruneScheduledReportOutputs(
          scheduleId: occurrence.scheduleId,
          keepAfter: _clock().toUtc().subtract(
            Duration(days: occurrence.request.retentionDays),
          ),
          expectedSession: expectedSession,
        );
      } on Object {
        // Retention cleanup is best-effort and cannot invalidate a published report.
      }
      return;
    }
    if (existingType != FileSystemEntityType.notFound) {
      throw const LocalJobHandlerFailure('SCHEDULE_REPORT_OUTPUT_CONFLICT');
    }
    await _requireScheduledReportPublication(
      expectedSession: expectedSession,
      scheduleId: occurrence.scheduleId,
      eventId: eventId,
      claimAt: effect['claim_at_utc']! as String,
    );
    final bytes = await _scheduledReportBytes(
      initial,
      occurrence.request.outputFormat,
    );
    final digest = sha256.convert(bytes).toString();
    if (state == 'PUBLISHING' &&
        (priorSourceHash == null
            ? priorHash != digest
            : priorSourceHash != sourceDigest)) {
      throw const LocalJobHandlerFailure('SCHEDULE_REPORT_SOURCE_CHANGED');
    }
    if (state == 'PENDING') {
      await _setScheduledReportEffectState(
        workspaceId: expectedSession.workspaceId,
        userId: expectedSession.userId,
        eventId: eventId,
        state: 'PUBLISHING',
        expectedState: 'PENDING',
        expectedClaimAt: effect['claim_at_utc']! as String,
        outputSha256: digest,
        sourceSha256: sourceDigest,
      );
    } else if (state == 'PUBLISHING' && priorHash != digest) {
      // The rendered PDF may carry nondeterministic document metadata. The
      // authorized semantic source and installed report context were matched
      // above, so refresh only the expected file digest before publication.
      await _setScheduledReportEffectState(
        workspaceId: expectedSession.workspaceId,
        userId: expectedSession.userId,
        eventId: eventId,
        state: 'PUBLISHING',
        expectedState: 'PUBLISHING',
        expectedClaimAt: effect['claim_at_utc']! as String,
        outputSha256: digest,
        sourceSha256: sourceDigest,
      );
    }
    Future<_Stage093ScheduledReportSnapshot> readAuthorizedSnapshot() async {
      final current = await _loadScheduledReportSnapshot(
        occurrence.request,
        expectedSession,
      );
      if (!initial.context.sameAs(current.context) ||
          _scheduledReportSourceHash(current) != sourceDigest) {
        throw const LocalReportCsvExportContextChanged();
      }
      await _requireScheduledReportPublication(
        expectedSession: expectedSession,
        scheduleId: occurrence.scheduleId,
        eventId: eventId,
        claimAt: effect['claim_at_utc']! as String,
      );
      return current;
    }

    await _stage093EffectTestHook?.call(
      Stage093EffectTestPoint.beforePublish,
      eventId,
    );
    if (occurrence.request.outputFormat == 'csv') {
      await const LocalReportCsvExportWorkflow().export(
        initialContext: initial.context,
        readCurrentContext: () async =>
            (await readAuthorizedSnapshot()).context,
        pickDestination: () async => target,
        loadAuthorizedResult: () async =>
            (await readAuthorizedSnapshot()).result,
        columns: initial.columns,
      );
    } else {
      await const Stage092PdfFileService().publish(
        pdfBytes: Uint8List.fromList(bytes),
        destination: target,
        authorizeBeforePublish: () async {
          await readAuthorizedSnapshot();
        },
      );
    }
    await _stage093EffectTestHook?.call(
      Stage093EffectTestPoint.afterPublishBeforeAck,
      eventId,
    );
    if (!identical(expectedSession, _identity.authenticatedLocalSession)) {
      throw const LocalJobAuthorizationDenied();
    }
    await _setScheduledReportEffectState(
      workspaceId: expectedSession.workspaceId,
      userId: expectedSession.userId,
      eventId: eventId,
      state: 'COMPLETED',
      expectedState: 'PUBLISHING',
      expectedClaimAt: effect['claim_at_utc']! as String,
      outputSha256: digest,
    );
    try {
      await _stage093EffectTestHook?.call(
        Stage093EffectTestPoint.beforeRetentionCleanup,
        eventId,
      );
      await _pruneScheduledReportOutputs(
        scheduleId: occurrence.scheduleId,
        keepAfter: _clock().toUtc().subtract(
          Duration(days: occurrence.request.retentionDays),
        ),
        expectedSession: expectedSession,
      );
    } on Object {
      // Retention cleanup is best-effort and cannot invalidate a published report.
    }
  }

  /// Cancelled schedules cannot publish already queued but unpublished
  /// occurrences. Completed schedules may finish their final occurrence;
  /// pausing affects future enqueues, not already-issued occurrences.
  Future<void> _requireScheduledReportPublication({
    required LocalWorkspaceSession expectedSession,
    required String scheduleId,
    required String eventId,
    required String claimAt,
  }) async {
    if (!identical(expectedSession, _identity.authenticatedLocalSession)) {
      throw const LocalJobAuthorizationDenied();
    }
    await _transactions.runReadTransaction((transaction) async {
      await _identity.requireLocalPermissionWithin(
        transaction,
        'platform.records.read',
      );
      final schedules = await transaction.query(
        localSchedulesTableName,
        columns: const ['state'],
        where:
            'workspace_id = ? AND owner_user_id = ? AND schedule_id = ? AND job_type = ?',
        whereArgs: [
          expectedSession.workspaceId,
          expectedSession.userId,
          scheduleId,
          stage093ReportScheduleJobType,
        ],
        limit: 1,
      );
      if (schedules.length != 1 ||
          !const {
            'ACTIVE',
            'PAUSED',
            'COMPLETED',
          }.contains(schedules.single['state'])) {
        throw const LocalJobHandlerFailure('SCHEDULE_REPORT_CANCELLED');
      }
      final claims = await transaction.query(
        _stage093ReportEffectsTable,
        columns: const ['event_id'],
        where: '''workspace_id = ? AND execution_user_id = ? AND schedule_id = ?
          AND event_id = ? AND claim_at_utc = ? AND state IN ('PENDING', 'PUBLISHING')''',
        whereArgs: [
          expectedSession.workspaceId,
          expectedSession.userId,
          scheduleId,
          eventId,
          claimAt,
        ],
        limit: 1,
      );
      if (claims.length != 1) {
        throw const LocalJobHandlerFailure('SCHEDULE_REPORT_STATE_CHANGED');
      }
      if (!identical(expectedSession, _identity.authenticatedLocalSession)) {
        throw const LocalJobAuthorizationDenied();
      }
    });
  }

  Future<_Stage093ScheduledReportSnapshot> _loadScheduledReportSnapshot(
    Stage093ReportScheduleRequest request,
    LocalWorkspaceSession expectedSession,
  ) async {
    if (!identical(expectedSession, _identity.authenticatedLocalSession)) {
      throw const LocalJobAuthorizationDenied();
    }
    final extension = await getExtension(request.moduleId);
    if (extension == null ||
        !extension.isInstalled ||
        extension.state != ExtensionState.active ||
        extension.version != request.reportVersion) {
      throw const LocalJobHandlerFailure(
        'SCHEDULE_REPORT_UNAVAILABLE',
        retryable: true,
      );
    }
    final bundle = await readInstalledBundle(request.moduleId);
    if (bundle.moduleId != request.moduleId ||
        bundle.version != request.reportVersion) {
      throw const LocalJobHandlerFailure('SCHEDULE_REPORT_UNAVAILABLE');
    }
    final reports = bundle.reports.where(
      (value) => value.id == request.reportId,
    );
    if (reports.length != 1) {
      throw const LocalJobHandlerFailure('SCHEDULE_REPORT_UNAVAILABLE');
    }
    final report = reports.single;
    final String? chartId;
    if (request.pdfContentMode == 'chart') {
      chartId = request.pdfChartId;
      final chart = chartId == null
          ? null
          : Stage086ReportChartDefinition.fromInstalledMetadata(
              bundle: bundle,
              reportId: report.id,
              chartId: chartId,
            );
      if (chart == null || !chart.isValid) {
        throw const LocalJobHandlerFailure('SCHEDULE_REPORT_CHART_UNAVAILABLE');
      }
    } else {
      chartId = null;
    }
    final result = await LocalSampleReportService(this).run(
      moduleId: request.moduleId,
      reportId: request.reportId,
      scope: request.scope,
      filters: request.filters,
    );
    if (!identical(expectedSession, _identity.authenticatedLocalSession) ||
        result.packageVersion != request.reportVersion) {
      throw const LocalJobAuthorizationDenied();
    }
    final docTypes = bundle.docTypes.where(
      (type) => type.name == report.docType,
    );
    if (docTypes.length != 1) {
      throw const LocalJobHandlerFailure('SCHEDULE_REPORT_UNAVAILABLE');
    }
    final fieldLabels = {
      for (final field in docTypes.single.fields) field.name: field.label,
    };
    final filterLabels = {
      for (final fieldName in report.filterFields)
        if (fieldLabels.containsKey(fieldName))
          fieldName: fieldLabels[fieldName]!,
    };
    final referenceFieldNames = docTypes.single.fields
        .where((field) => field.type == 'reference')
        .map((field) => field.name)
        .toSet();
    final aggregateTotals = <String, LocalReportPdfAggregateTotal>{};
    // Never append base-summary totals to an advanced analytics projection.
    if (report.analytics == null &&
        report.reportType == 'summary' &&
        report.groupBy != null) {
      for (final aggregate in report.aggregates) {
        if (aggregate.operation == 'count') {
          aggregateTotals[aggregate.id] = const LocalReportPdfAggregateTotal(
            operation: 'count',
            valueType: 'integer',
            scale: 0,
          );
        } else if (aggregate.operation == 'sum') {
          final sourceField = docTypes.single.fields.singleWhere(
            (field) => field.name == aggregate.field,
          );
          final scale = switch (sourceField.type) {
            'integer' => 0,
            'decimal' => sourceField.precision,
            _ => null,
          };
          if (scale == null || scale < 0 || scale > 9) {
            throw const LocalJobHandlerFailure('SCHEDULE_REPORT_UNAVAILABLE');
          }
          aggregateTotals[aggregate.id] = LocalReportPdfAggregateTotal(
            operation: 'sum',
            valueType: sourceField.type,
            scale: scale,
          );
        }
      }
    }
    final columns = report.reportType == 'detail'
        ? [
            for (final field in report.detailFields)
              LocalReportCsvColumn.detailField(
                fieldName: field,
                label: fieldLabels[field] ?? field,
              ),
            for (final calculated in report.calculatedColumns)
              LocalReportCsvColumn.detailField(
                fieldName: calculated.id,
                label: calculated.label,
              ),
          ]
        : [
            if (report.groupBy != null)
              LocalReportCsvColumn.groupKey(
                label: fieldLabels[report.groupBy] ?? report.groupBy!,
              ),
            for (final aggregate in report.aggregates)
              LocalReportCsvColumn.aggregate(
                aggregateId: aggregate.id,
                label: aggregate.label,
              ),
            for (final calculated in report.calculatedColumns)
              LocalReportCsvColumn.aggregate(
                aggregateId: calculated.id,
                label: calculated.label,
              ),
          ];
    if (columns.isEmpty) {
      throw const LocalJobHandlerFailure('SCHEDULE_REPORT_UNAVAILABLE');
    }
    final context = LocalReportCsvExportContext(
      sessionIdentity: expectedSession,
      moduleId: request.moduleId,
      scopeIdentity: canonicalJson({
        'organizationId': request.scope.organizationId,
        'companyId': request.scope.companyId,
        'branchId': request.scope.branchId,
      }),
      packageVersion: request.reportVersion,
      reportId: request.reportId,
      reportMetadataIdentity: canonicalJson(report.toJson()),
      resolvedFilters: result.appliedFilters,
    );
    final referenceLabels = request.outputFormat == 'pdf'
        ? await Stage086ReferenceLabels.load(
            applications: LocalApplicationService(this),
            bundle: bundle,
            result: result,
            scope: request.scope,
            isCurrent: () =>
                identical(expectedSession, _identity.authenticatedLocalSession),
          )
        : null;
    if (!identical(expectedSession, _identity.authenticatedLocalSession)) {
      throw const LocalJobAuthorizationDenied();
    }
    return _Stage093ScheduledReportSnapshot(
      result: result,
      referenceLabels: referenceLabels,
      context: context,
      columns: columns,
      title: report.label,
      filterLabels: filterLabels,
      bundle: bundle,
      pdfContentMode: request.pdfContentMode,
      pdfChartId: chartId,
      referenceFieldNames: referenceFieldNames,
      groupKeyIsReference:
          report.groupBy != null &&
          referenceFieldNames.contains(report.groupBy),
      aggregateTotals: Map.unmodifiable(aggregateTotals),
    );
  }

  Future<Uint8List> _scheduledReportBytes(
    _Stage093ScheduledReportSnapshot snapshot,
    String format,
  ) async => format == 'csv'
      ? const LocalReportCsvExportService().serialize(
          snapshot.result,
          columns: snapshot.columns,
        )
      : Uint8List.fromList(
          await buildAuthorizedReportPdf(
            title: snapshot.title,
            result: snapshot.result,
            referenceLabels: snapshot.referenceLabels,
            columns: snapshot.columns,
            chartBundle: snapshot.pdfContentMode == 'chart'
                ? snapshot.bundle
                : null,
            chartId: snapshot.pdfContentMode == 'chart'
                ? snapshot.pdfChartId
                : null,
            filterLabels: snapshot.filterLabels,
            referenceFieldNames: snapshot.referenceFieldNames,
            groupKeyIsReference: snapshot.groupKeyIsReference,
            unavailableValue: 'Unavailable',
            aggregateTotals: snapshot.aggregateTotals,
          ),
        );

  Future<File> _scheduledReportTarget(String outputName, String format) async {
    if (!RegExp(r'^scheduled-[a-f0-9]{64}\.(csv|pdf)$').hasMatch(outputName) ||
        !outputName.endsWith('.$format')) {
      throw const LocalJobHandlerFailure('SCHEDULE_REPORT_INVALID');
    }
    final documents = await getApplicationDocumentsDirectory();
    if (await FileSystemEntity.type(documents.path, followLinks: false) !=
        FileSystemEntityType.directory) {
      throw const LocalJobHandlerFailure(
        'SCHEDULE_REPORT_DESTINATION_UNAVAILABLE',
      );
    }
    var root = Directory(await documents.resolveSymbolicLinks());
    for (final segment in const ['Ventio', 'Reports']) {
      final next = Directory(p.join(root.path, segment));
      var kind = await FileSystemEntity.type(next.path, followLinks: false);
      if (kind == FileSystemEntityType.notFound) {
        await next.create();
        kind = await FileSystemEntity.type(next.path, followLinks: false);
      }
      final resolvedPath = await next.resolveSymbolicLinks();
      if (kind != FileSystemEntityType.directory ||
          !await LocalReportStaging.sameDirectoryIdentity(
            next.path,
            resolvedPath,
          )) {
        throw const LocalJobHandlerFailure(
          'SCHEDULE_REPORT_DESTINATION_UNAVAILABLE',
        );
      }
      root = next;
    }
    return File(p.join(root.path, outputName));
  }

  Future<String> _fileSha256(File file) async =>
      sha256.convert(await file.readAsBytes()).toString();

  Future<void> _setScheduledReportEffectState({
    required String workspaceId,
    required String userId,
    required String eventId,
    required String state,
    required String expectedState,
    required String expectedClaimAt,
    String? outputSha256,
    String? sourceSha256,
    String? errorCode,
  }) async {
    final session = _identity.authenticatedLocalSession;
    if (session == null ||
        session.workspaceId != workspaceId ||
        session.userId != userId) {
      throw const LocalJobAuthorizationDenied();
    }
    await _transactions.runRetryingWrite((transaction) async {
      if (!identical(session, _identity.authenticatedLocalSession)) {
        throw const LocalJobAuthorizationDenied();
      }
      await _identity.requireLocalPermissionWithin(
        transaction,
        'platform.records.read',
      );
      final changed = await transaction.update(
        _stage093ReportEffectsTable,
        {
          'state': state,
          'output_sha256': ?outputSha256,
          'source_sha256': ?sourceSha256,
          if (state == 'COMPLETED' || state == 'FAILED') 'claim_at_utc': null,
          if (state != 'PENDING') 'next_attempt_at_utc': null,
          'last_error_code': errorCode,
          'updated_at_utc': _clock().toUtc().toIso8601String(),
        },
        where: '''workspace_id = ? AND execution_user_id = ? AND event_id = ?
          AND state = ? AND claim_at_utc = ?''',
        whereArgs: [
          workspaceId,
          userId,
          eventId,
          expectedState,
          expectedClaimAt,
        ],
      );
      if (changed != 1) {
        throw const LocalJobHandlerFailure('SCHEDULE_REPORT_UNAVAILABLE');
      }
    });
  }

  Future<void> _pruneScheduledReportOutputs({
    required String scheduleId,
    required DateTime keepAfter,
    required LocalWorkspaceSession expectedSession,
  }) async {
    if (!identical(expectedSession, _identity.authenticatedLocalSession)) {
      throw const LocalJobAuthorizationDenied();
    }
    final rows = await _transactions.withDatabaseExecutor(
      (executor) => executor.query(
        _stage093ReportEffectsTable,
        where:
            'workspace_id = ? AND execution_user_id = ? AND schedule_id = ? AND state = ? AND created_at_utc < ?',
        whereArgs: [
          expectedSession.workspaceId,
          expectedSession.userId,
          scheduleId,
          'COMPLETED',
          keepAfter.toIso8601String(),
        ],
      ),
    );
    final target = await _scheduledReportTargetDirectory();
    for (final row in rows) {
      final name = row['output_name'];
      final digest = row['output_sha256'];
      if (name is! String ||
          digest is! String ||
          !RegExp(r'^scheduled-[a-f0-9]{64}\.(csv|pdf)$').hasMatch(name)) {
        continue;
      }
      final file = File(p.join(target.path, name));
      if (await FileSystemEntity.type(file.path, followLinks: false) ==
              FileSystemEntityType.file &&
          await _fileSha256(file) == digest) {
        if (!identical(expectedSession, _identity.authenticatedLocalSession)) {
          throw const LocalJobAuthorizationDenied();
        }
        final currentTarget = await _scheduledReportTargetDirectory();
        if (p.normalize(p.absolute(currentTarget.path)) !=
                p.normalize(p.absolute(target.path)) ||
            await FileSystemEntity.type(file.path, followLinks: false) !=
                FileSystemEntityType.file ||
            await _fileSha256(file) != digest) {
          continue;
        }
        await file.delete();
      }
    }
  }

  Future<Directory> _scheduledReportTargetDirectory() async {
    final sample = await _scheduledReportTarget(
      'scheduled-${List<String>.filled(64, '0').join()}.csv',
      'csv',
    );
    return sample.parent;
  }

  /// Resolves the fixed schedule destination without creating it. Browsing an
  /// output must report missing/expired files rather than recreating folders.
  Future<Directory> _existingScheduledReportTargetDirectory() async {
    final documents = await getApplicationDocumentsDirectory();
    if (await FileSystemEntity.type(documents.path, followLinks: false) !=
        FileSystemEntityType.directory) {
      throw const ExtensionStoreException(
        'SCHEDULE_REPORT_OUTPUT_MISSING',
        'The scheduled report output is unavailable.',
      );
    }
    var root = Directory(await documents.resolveSymbolicLinks());
    for (final segment in const ['Ventio', 'Reports']) {
      final next = Directory(p.join(root.path, segment));
      if (await FileSystemEntity.type(next.path, followLinks: false) !=
          FileSystemEntityType.directory) {
        throw const ExtensionStoreException(
          'SCHEDULE_REPORT_OUTPUT_MISSING',
          'The scheduled report output is unavailable.',
        );
      }
      final resolvedPath = await next.resolveSymbolicLinks();
      if (!await LocalReportStaging.sameDirectoryIdentity(
        next.path,
        resolvedPath,
      )) {
        throw const ExtensionStoreException(
          'SCHEDULE_REPORT_OUTPUT_MISSING',
          'The scheduled report output is unavailable.',
        );
      }
      root = next;
    }
    return root;
  }

  static String _scheduledReportContentIdentity(
    LocalSampleReportResult result,
  ) => canonicalJson({
    'rowCount': result.rowCount,
    'rows': result.rows
        .map((row) => {'recordId': row.recordId, 'values': row.values})
        .toList(growable: false),
    'groups': result.groups
        .map((group) => {'key': group.key, 'aggregates': group.aggregates})
        .toList(growable: false),
    'filters': result.appliedFilters,
    'analytics': ?authorizedAnalyticsExportIdentity(result),
  });

  static String _scheduledReportSourceHash(
    _Stage093ScheduledReportSnapshot snapshot,
  ) => sha256
      .convert(
        utf8.encode(
          canonicalJson({
            'context': {
              'moduleId': snapshot.context.moduleId,
              'scopeIdentity': snapshot.context.scopeIdentity,
              'packageVersion': snapshot.context.packageVersion,
              'reportId': snapshot.context.reportId,
              'reportMetadataIdentity': snapshot.context.reportMetadataIdentity,
              'resolvedFiltersIdentity': snapshot.context.filtersIdentity,
              if (snapshot.pdfContentMode == 'chart') ...{
                'pdfContentMode': 'chart',
                'pdfChartId': snapshot.pdfChartId,
              },
            },
            'result': _scheduledReportContentIdentity(snapshot.result),
            if (snapshot.referenceLabels case final labels?)
              'referenceLabels': labels.labels,
          }),
        ),
      )
      .toString();

  static String _safeScheduledReportError(String code) =>
      RegExp(r'^[A-Z][A-Z0-9_]{1,63}$').hasMatch(code)
      ? code
      : 'SCHEDULE_REPORT_FAILED';

  /// Shared read boundary for reports and print preview. No caller can supply
  /// a session or transaction; identity is pinned before acquisition and
  /// checked inside the snapshot and again before the result is returned.
  Future<T> _readAuthorizedSnapshot<T>(
    Future<T> Function(Transaction transaction) action,
  ) async {
    _ensureOpen();
    final session = _identity.authenticatedLocalSession;
    void requireCurrentSession() {
      if ((enforceLocalIdentity && session == null) ||
          !identical(session, _identity.authenticatedLocalSession)) {
        throw const ExtensionStoreException(
          'LOCAL_AUTH_REQUIRED',
          'The current local identity changed.',
        );
      }
    }

    requireCurrentSession();
    final value = await _transactions.runReadTransaction((transaction) async {
      requireCurrentSession();
      await _identity.requireLocalPermissionWithin(
        transaction,
        'platform.records.read',
      );
      final result = await action(transaction);
      requireCurrentSession();
      return result;
    });
    requireCurrentSession();
    return value;
  }

  /// Executes bounded aggregates through authorized local record projections.
  LocalDataAggregationService get aggregates => _aggregateService;

  @override
  Future<LocalWorkspaceSession> createLocalWorkspace({
    required String workspaceName,
    required String ownerDisplayName,
    required String username,
    required String password,
  }) => _identity.createLocalWorkspace(
    workspaceName: workspaceName,
    ownerDisplayName: ownerDisplayName,
    username: username,
    password: password,
  );

  @override
  Future<LocalPasswordPolicy> readLocalPasswordPolicy() =>
      _identity.readLocalPasswordPolicy();

  @override
  Future<LocalPasswordPolicy> readPasswordPolicyForCredentialSetup() =>
      _identity.readPasswordPolicyForCredentialSetup();

  @override
  Future<LocalPasswordPolicy> updateLocalPasswordPolicy({
    required int expectedRevision,
    required int minimumLength,
    required bool requireUppercase,
    required bool requireLowercase,
    required bool requireNumber,
    required bool requireSpecialCharacter,
  }) => _identity.updateLocalPasswordPolicy(
    expectedRevision: expectedRevision,
    minimumLength: minimumLength,
    requireUppercase: requireUppercase,
    requireLowercase: requireLowercase,
    requireNumber: requireNumber,
    requireSpecialCharacter: requireSpecialCharacter,
  );

  @override
  Future<LocalWorkspaceSetupResult> createLocalWorkspaceWithRecovery({
    required String workspaceName,
    required String ownerDisplayName,
    required String username,
    required String password,
  }) => _identity.createLocalWorkspaceWithRecovery(
    workspaceName: workspaceName,
    ownerDisplayName: ownerDisplayName,
    username: username,
    password: password,
  );

  @override
  Future<void> changeAuthenticatedOwnerPassword({
    required String currentPassword,
    required String newPassword,
  }) => _identity.changeAuthenticatedOwnerPassword(
    currentPassword: currentPassword,
    newPassword: newPassword,
  );

  @override
  Future<String?> provisionOwnerRecoveryCodeIfMissing() =>
      _identity.provisionOwnerRecoveryCodeIfMissing();

  @override
  Future<LocalOwnerRecoveryResult?> recoverLocalOwner({
    required String username,
    required String recoveryCode,
    required String newPassword,
  }) => _identity.recoverLocalOwner(
    username: username,
    recoveryCode: recoveryCode,
    newPassword: newPassword,
  );

  @override
  Future<bool> requiresLocalOwnerReauthentication() =>
      _identity.requiresLocalOwnerReauthentication();

  @override
  Future<LocalWorkspaceSession> reconfigureRestoredLocalOwner({
    required String ownerDisplayName,
    required String username,
    required String password,
  }) => _identity.reconfigureRestoredLocalOwner(
    ownerDisplayName: ownerDisplayName,
    username: username,
    password: password,
  );

  @override
  Future<LocalWorkspaceSession?> authenticateLocalOwner({
    required String username,
    required String password,
  }) =>
      _identity.authenticateLocalOwner(username: username, password: password);

  @override
  Future<List<LocalUserSummary>> listLocalUsers() => _identity.listLocalUsers();

  @override
  Future<LocalUserSummary> createLocalUser({
    required String username,
    required String displayName,
    required String password,
  }) => _identity.createLocalUser(
    username: username,
    displayName: displayName,
    password: password,
  );

  @override
  Future<LocalUserSummary> setLocalUserEnabled({
    required String userId,
    required bool enabled,
  }) => _identity.setLocalUserEnabled(userId: userId, enabled: enabled);

  @override
  Future<List<LocalRoleSummary>> listLocalRoles() => _identity.listLocalRoles();

  @override
  Future<LocalRoleSummary> createLocalRole({required String name}) =>
      _identity.createLocalRole(name: name);

  @override
  Future<LocalRoleSummary> renameLocalRole({
    required String roleId,
    required String name,
  }) => _identity.renameLocalRole(roleId: roleId, name: name);

  @override
  Future<void> deleteLocalRole({required String roleId}) =>
      _identity.deleteLocalRole(roleId: roleId);

  @override
  Future<void> assignLocalRole({
    required String userId,
    required String roleId,
  }) => _identity.assignLocalRole(userId: userId, roleId: roleId);

  @override
  Future<void> revokeLocalRole({
    required String userId,
    required String roleId,
  }) => _identity.revokeLocalRole(userId: userId, roleId: roleId);

  @override
  Future<LocalRoleSummary> setLocalRolePermission({
    required String roleId,
    required String permission,
    required LocalPermissionEffect effect,
  }) => _identity.setLocalRolePermission(
    roleId: roleId,
    permission: permission,
    effect: effect,
  );

  @override
  Future<LocalRoleSummary> removeLocalRolePermission({
    required String roleId,
    required String permission,
  }) => _identity.removeLocalRolePermission(
    roleId: roleId,
    permission: permission,
  );

  Future<void> setLocalExtensionRolePermission({
    required String roleId,
    required String moduleId,
    required String docTypeName,
    required String operation,
    required String permission,
    required LocalPermissionEffect effect,
  }) => _identity.setLocalExtensionRolePermission(
    roleId: roleId,
    moduleId: moduleId,
    docTypeName: docTypeName,
    operation: operation,
    permission: permission,
    effect: effect,
  );

  Future<void> removeLocalExtensionRolePermission({
    required String roleId,
    required String moduleId,
    required String docTypeName,
    required String operation,
    required String permission,
  }) => _identity.removeLocalExtensionRolePermission(
    roleId: roleId,
    moduleId: moduleId,
    docTypeName: docTypeName,
    operation: operation,
    permission: permission,
  );

  @override
  Future<LocalPermissionResolution> resolveLocalUserPermissions({
    required String userId,
  }) => _identity.resolveLocalUserPermissions(userId: userId);

  @override
  void signOutLocalOwner() => _identity.signOutLocalOwner();

  @override
  LocalWorkspaceSession? get authenticatedLocalSession =>
      _identity.authenticatedLocalSession;

  void addAuthenticatedLocalSessionListener(
    LocalAuthenticatedSessionListener listener,
  ) => _identity.addAuthenticatedSessionListener(listener);

  void removeAuthenticatedLocalSessionListener(
    LocalAuthenticatedSessionListener listener,
  ) => _identity.removeAuthenticatedSessionListener(listener);

  @override
  LocalWorkspaceSession requireAuthenticatedLocalOwner() =>
      _identity.requireAuthenticatedLocalOwner();

  @override
  Future<void> requireLocalOwnerAuthority() =>
      _identity.requireLocalOwnerAuthority();

  @override
  Future<void> requireLocalPermission(String permission) =>
      _identity.requireLocalPermission(permission);

  /// Windows-only read-only connection. Its data_version changes when any
  /// other connection commits, including the store's own write connection.
  /// A synchronous probe avoids a pending authorization frame on focus restore.
  /// Never wait for a SQLite lock: fall back to the ordinary live check.
  (int, int)? readWindowsNavigationVersion({bool initialize = false}) {
    if (!Platform.isWindows || !enforceLocalIdentity) return null;
    try {
      _ensureOpen();
      if (_database.path == ':memory:' ||
          _identity.authenticatedLocalSession == null) {
        return null;
      }
      var reader = _navigationChangeReader;
      if (reader == null) {
        if (!initialize) return null;
        reader = native_sqlite.sqlite3.open(
          _database.path,
          mode: native_sqlite.OpenMode.readOnly,
        );
        _navigationChangeReader = reader;
        _navigationChangeReaderGeneration++;
        reader.execute('PRAGMA busy_timeout = 0');
      }
      final version = reader.select('PRAGMA data_version').single['data_version'];
      if (version is! int) return null;
      return (_navigationChangeReaderGeneration, version);
    } on Object {
      _closeNavigationChangeReader();
      return null;
    }
  }

  void _closeNavigationChangeReader() {
    final reader = _navigationChangeReader;
    _navigationChangeReader = null;
    try {
      reader?.close();
    } on Object {
      // A failed probe is never reused.
    }
  }

  /// An opaque change stamp for a previously validated navigation snapshot.
  /// data_version detects commits by other SQLite connections; total_changes
  /// detects writes on this connection; schema_version covers local DDL.
  /// The stamp is comparable only on this store's existing database handle.
  /// A missing stamp is never an authorization grant.
  Future<(int, int, int)?> readLocalNavigationChangeStamp() async {
    _ensureOpen();
    try {
      final session = _identity.authenticatedLocalSession;
      if (session == null) return null;
      final rows = await _database.rawQuery(
        'SELECT data_version, schema_version, '
        'total_changes() AS local_changes '
        'FROM pragma_data_version, pragma_schema_version',
      );
      if (!identical(session, _identity.authenticatedLocalSession)) {
        return null;
      }
      final row = rows.single;
      return (
        row['data_version'] as int,
        row['schema_version'] as int,
        row['local_changes'] as int,
      );
    } on Object {
      // Unsupported PRAGMA, closed storage, or a lost session all require
      // the ordinary live authorization path, never a cached allow.
      return null;
    }
  }

  /// Internal owner-only policy management for the S042 verification boundary.
  /// This is intentionally not wired to any application or UI control.
  Future<void> setLocalRecordPolicy({
    required String roleId,
    required String moduleId,
    required String docTypeName,
    required String operation,
    required String effect,
    required Map<String, dynamic> predicate,
  }) => _recordPermissions.setPolicy(
    roleId: roleId,
    moduleId: moduleId,
    docTypeName: docTypeName,
    operation: operation,
    effect: effect,
    predicate: predicate,
  );

  Future<void> removeLocalRecordPolicy({
    required String roleId,
    required String moduleId,
    required String docTypeName,
    required String operation,
  }) => _recordPermissions.removePolicy(
    roleId: roleId,
    moduleId: moduleId,
    docTypeName: docTypeName,
    operation: operation,
  );

  /// Read-only UI admission; mutation repeats the owner check transactionally.
  Future<void> requireLocalLifecycleEdgePermission({
    required String moduleId,
    required String permission,
  }) async {
    await _identity.requireLocalPermission('platform.records.update');
    await _identity.requireLocalLifecycleEdgePermission(
      moduleId: moduleId,
      permission: permission,
    );
  }

  Future<void> _requireLocalPermission(String permission) =>
      _identity.checkLocalPermission(permission);

  void _requireHostOperationsEnabled() {
    if (enforceLocalIdentity) {
      throw const ExtensionStoreException(
        'HOST_OPERATION_DISABLED',
        'Host operations are disabled in standalone workspace mode.',
      );
    }
  }

  void _requireOperation(DocTypeDefinition definition, String operation) =>
      _schemaReads.requireOperation(definition, operation);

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

  Future<void> createExtension({
    required String moduleId,
    required String displayName,
    required String description,
    String version = '0.1.0',
    Map<String, String> dependencies = const {},
  }) => _catalog.createExtension(
    moduleId: moduleId,
    displayName: displayName,
    description: description,
    version: version,
    dependencies: dependencies,
  );

  Future<List<LocalExtension>> listExtensions() => _catalog.listExtensions();

  Future<List<LocalExtension>> listUninstalledExtensions() =>
      _catalog.listUninstalledExtensions();

  Future<LocalExtension?> getExtension(String moduleId) =>
      _catalog.getExtension(moduleId);

  Future<void> updateExtensionDetails({
    required String moduleId,
    required String displayName,
    required String description,
    required String version,
    Map<String, String>? dependencies,
  }) => _catalog.updateExtensionDetails(
    moduleId: moduleId,
    displayName: displayName,
    description: description,
    version: version,
    dependencies: dependencies,
  );

  Future<List<LocalSchemaMigrationHistoryEntry>> listSchemaMigrationHistory(
    String moduleId,
    String docTypeName,
  ) => _schema.listSchemaMigrationHistory(moduleId, docTypeName);

  Future<void> disable(String moduleId) => _lifecycle.disable(moduleId);

  Future<void> uninstall(String moduleId) => _lifecycle.uninstall(moduleId);

  Future<bool> hasActiveLocalRecordForAttachments({
    required String moduleId,
    required String docTypeName,
    required String recordId,
  }) => _recordData.hasActiveLocalRecordForAttachments(
    moduleId: moduleId,
    docTypeName: docTypeName,
    recordId: recordId,
  );

  Future<List<LocalExtensionRecord>> listUnqueuedRecords({
    required RecordScope scope,
    int limit = 1000,
  }) => _recordData.listUnqueuedRecords(scope: scope, limit: limit);

  Future<int> countRecords(String moduleId) =>
      _recordData.countRecords(moduleId);

  Future<LocalExtensionRecord> createRecord({
    required String moduleId,
    required String docTypeName,
    required RecordScope scope,
    required Map<String, dynamic> values,
    required String recordId,
    Iterable<String>? readableFields,
    Iterable<String>? writableFields,
    Iterable<String>? creatableFields,
  }) => _recordOperations.createRecord(
    moduleId: moduleId,
    docTypeName: docTypeName,
    scope: scope,
    values: values,
    recordId: recordId,
    readableFields: readableFields,
    writableFields: writableFields,
    creatableFields: creatableFields,
  );

  Future<CsvImportApplyReport> applyLocalCsvImport({
    required CsvImportPreview preview,
    required RecordScope scope,
  }) => _recordOperations.applyLocalCsvImport(preview: preview, scope: scope);

  Future<LocalBulkRecordUpdateReport> applyBulkRecordUpdate({
    required LocalBulkRecordUpdateRequest request,
    Iterable<String>? readableFields,
    Iterable<String>? writableFields,
    Iterable<String>? creatableFields,
  }) => _recordOperations.applyBulkRecordUpdate(
    request: request,
    readableFields: readableFields,
    writableFields: writableFields,
    creatableFields: creatableFields,
  );

  Future<LocalBusinessRuleBatchReport> applyBusinessRuleBatch({
    required LocalBusinessRuleBatchRequest request,
  }) => _recordOperations.applyBusinessRuleBatch(request: request);

  /// Activates an explicitly selected mapping against current local schema and
  /// permissions. Draft saves never activate or execute mappings.
  Future<void> activateLocalDataMapping({
    required DataMappingDefinition mapping,
    required RecordScope scope,
  }) => _transactions.runRetryingWrite(
    (transaction) => _localDataMappingBindings.activateWithin(
      transaction,
      mapping: mapping,
      scope: scope,
    ),
  );

  /// Deactivates one exact-scope mapping and removes its saved target bindings.
  Future<void> deactivateLocalDataMapping({
    required String moduleId,
    required String docTypeName,
    required String mappingId,
    required RecordScope scope,
  }) => _transactions.runRetryingWrite((transaction) async {
    await _localDataMappingBindings.deactivateWithin(
      transaction,
      moduleId: moduleId,
      docTypeName: docTypeName,
      mappingId: mappingId,
      scope: scope,
    );
  });

  /// Lists only explicitly activated mappings for this exact target scope.
  /// Draft definitions are never loaded by this runtime discovery API.
  Future<List<DataMappingDefinition>> listActiveLocalDataMappings({
    required String moduleId,
    required String docTypeName,
    required RecordScope scope,
  }) => _transactions.runReadTransaction((transaction) async {
    final definitions = await _localDataMappingBindings.listActiveWithin(
      transaction,
      moduleId: moduleId,
      docTypeName: docTypeName,
      scope: scope,
    );
    return List.unmodifiable(definitions);
  });

  /// Explicitly selects a referenced record for an active mapping. The active
  /// definition lookup, record update, and target binding share one transaction.
  Future<LocalDataMappingExecutionResult> selectLocalDataMappingReference({
    required String moduleId,
    required String docTypeName,
    required String mappingId,
    required int mappingVersion,
    required String targetRecordId,
    required RecordScope scope,
    required int expectedTargetRevision,
    required int expectedSourceRevision,
    required String selectedReferenceRecordId,
  }) {
    _requireSupportedDataMappingVersion(mappingVersion);
    return _transactions.runRetryingWrite((transaction) async {
      final mapping = await _localDataMappingBindings.activeMappingWithin(
        transaction,
        moduleId: moduleId,
        docTypeName: docTypeName,
        mappingId: mappingId,
        scope: scope,
      );
      _requireActiveMappingTarget(
        mapping,
        mappingId: mappingId,
        moduleId: moduleId,
        docTypeName: docTypeName,
      );
      final result = await _localDataMappingExecutor.executeWithin(
        transaction,
        LocalDataMappingExecutionRequest(
          mapping: mapping,
          targetRecordId: targetRecordId,
          scope: scope,
          expectedTargetRevision: expectedTargetRevision,
          expectedSourceRevision: expectedSourceRevision,
          trigger: LocalDataMappingRefreshTrigger.referenceSelection,
          selectedReferenceRecordId: selectedReferenceRecordId,
        ),
      );
      final sourceSchemaVersion = await _mappingSourceSchemaVersion(
        transaction,
        mapping,
      );
      await _localDataMappingBindings.recordReferenceSelectionWithin(
        transaction,
        scope: scope,
        selection: result,
        sourceSchemaVersion: sourceSchemaVersion,
      );
      return result;
    });
  }

  /// Explicitly refreshes copied values from the currently selected reference.
  /// This is a user action; the method does not register or dispatch triggers.
  Future<LocalDataMappingExecutionResult> refreshLocalDataMapping({
    required String moduleId,
    required String docTypeName,
    required String mappingId,
    required int mappingVersion,
    required String targetRecordId,
    required RecordScope scope,
    required int expectedTargetRevision,
    required int expectedSourceRevision,
    required String? selectedReferenceRecordId,
  }) {
    _requireSupportedDataMappingVersion(mappingVersion);
    return _transactions.runRetryingWrite((transaction) async {
      final mapping = await _localDataMappingBindings.activeMappingWithin(
        transaction,
        moduleId: moduleId,
        docTypeName: docTypeName,
        mappingId: mappingId,
        scope: scope,
      );
      _requireActiveMappingTarget(
        mapping,
        mappingId: mappingId,
        moduleId: moduleId,
        docTypeName: docTypeName,
      );
      final result = await _localDataMappingExecutor.executeWithin(
        transaction,
        LocalDataMappingExecutionRequest(
          mapping: mapping,
          targetRecordId: targetRecordId,
          scope: scope,
          expectedTargetRevision: expectedTargetRevision,
          expectedSourceRevision: expectedSourceRevision,
          trigger: LocalDataMappingRefreshTrigger.manualRefresh,
          selectedReferenceRecordId: selectedReferenceRecordId,
        ),
      );
      return result;
    });
  }

  void _requireSupportedDataMappingVersion(int mappingVersion) {
    if (mappingVersion != 1) {
      throw const LocalDataMappingException(
        'DATA_MAPPING_UNAVAILABLE',
        'The requested mapping version is unavailable.',
      );
    }
  }

  void _requireActiveMappingTarget(
    DataMappingDefinition mapping, {
    required String mappingId,
    required String moduleId,
    required String docTypeName,
  }) {
    if (mapping.id != mappingId ||
        mapping.rules.any(
          (rule) =>
              rule.target.moduleId != moduleId ||
              rule.target.docTypeName != docTypeName,
        )) {
      throw const LocalDataMappingException(
        'DATA_MAPPING_UNAVAILABLE',
        'The active mapping is unavailable for this record type.',
      );
    }
  }

  Future<int> _mappingSourceSchemaVersion(
    Transaction transaction,
    DataMappingDefinition mapping,
  ) async {
    final catalog = await _recordRepository.loadCurrentCatalog(
      transaction,
      mapping,
    );
    final alias = mapping.rules.first.source.recordAlias;
    final version = catalog.schemaVersionsByAlias[alias];
    if (version == null) {
      throw const LocalDataMappingException(
        'DATA_MAPPING_UNAVAILABLE',
        'Current mapping metadata is unavailable.',
      );
    }
    return version;
  }

  Future<void> activateLocalConditionActionGraph({
    required LocalConditionActionActivationRequest request,
  }) => _recordOperations.activateLocalConditionActionGraph(request: request);

  Future<LocalConditionActionRunReport> runLocalConditionActionGraph({
    required LocalConditionActionRunRequest request,
  }) => _recordOperations.runLocalConditionActionGraph(request: request);

  /// Publishes one immutable, workspace-local workflow version using the
  /// authenticated administrator and the live S072 condition-profile check.
  Future<void> publishLocalWorkflow({
    required WorkflowDefinition definition,
  }) async {
    _ensureOpen();
    final repository = _workflowRepository;
    final session = _identity.authenticatedLocalSession;
    if (repository == null || session == null) {
      throw const ExtensionStoreException(
        'LOCAL_IDENTITY_REQUIRED',
        'Workflow publication requires an authenticated local identity.',
      );
    }
    await repository.publish(
      definition: definition,
      actorUserId: session.userId,
      publishedAtUtc: _clock().toUtc(),
    );
  }

  Future<WorkflowInstanceReference> startLocalWorkflow({
    required String instanceId,
    required String workflowId,
    required int workflowVersion,
    required String moduleId,
    required String docTypeName,
    required String recordId,
    required RecordScope scope,
  }) async {
    _ensureOpen();
    final repository = _workflowRepository;
    final session = _identity.authenticatedLocalSession;
    if (repository == null || session == null) {
      throw const ExtensionStoreException(
        'LOCAL_IDENTITY_REQUIRED',
        'Workflow execution requires an authenticated local identity.',
      );
    }
    return repository.start(
      instanceId: instanceId,
      workflowId: workflowId,
      workflowVersion: workflowVersion,
      moduleId: moduleId,
      docTypeName: docTypeName,
      recordId: recordId,
      organizationId: scope.organizationId,
      companyId: scope.companyId,
      branchId: scope.branchId,
      actorUserId: session.userId,
      startedAtUtc: _clock().toUtc(),
    );
  }

  Future<WorkflowInstanceReference> transitionLocalWorkflow({
    required String instanceId,
    required String transitionId,
    required int expectedRevision,
    required String eventId,
  }) async {
    _ensureOpen();
    final repository = _workflowRepository;
    final session = _identity.authenticatedLocalSession;
    if (repository == null || session == null) {
      throw const ExtensionStoreException(
        'LOCAL_IDENTITY_REQUIRED',
        'Workflow execution requires an authenticated local identity.',
      );
    }
    return repository.transition(
      instanceId: instanceId,
      transitionId: transitionId,
      expectedRevision: expectedRevision,
      actorUserId: session.userId,
      eventId: eventId,
      occurredAtUtc: _clock().toUtc(),
    );
  }

  Future<void> submitLocalWorkflowApproval({
    required WorkflowApprovalRequest request,
  }) async {
    _ensureOpen();
    final approvals = _workflowApprovals;
    final session = _identity.authenticatedLocalSession;
    if (approvals == null || session == null) {
      throw const ExtensionStoreException(
        'LOCAL_IDENTITY_REQUIRED',
        'Workflow approvals require an authenticated local identity.',
      );
    }
    await approvals.submit(
      request: request,
      actorUserId: session.userId,
      occurredAtUtc: _clock().toUtc(),
    );
  }

  Future<WorkflowApprovalRequest?> getLocalWorkflowApproval(
    String requestId,
  ) async {
    _ensureOpen();
    final approvals = _workflowApprovals;
    final session = _identity.authenticatedLocalSession;
    if (approvals == null || session == null) {
      throw const ExtensionStoreException(
        'LOCAL_IDENTITY_REQUIRED',
        'Workflow approvals require an authenticated local identity.',
      );
    }
    return approvals.get(requestId: requestId, actorUserId: session.userId);
  }

  Future<WorkflowApprovalRequest> decideLocalWorkflowApproval({
    required String requestId,
    required WorkflowApprovalDecision decision,
    required int expectedRevision,
    required String eventId,
    String? reason,
  }) async {
    _ensureOpen();
    final approvals = _workflowApprovals;
    final session = _identity.authenticatedLocalSession;
    if (approvals == null || session == null) {
      throw const ExtensionStoreException(
        'LOCAL_IDENTITY_REQUIRED',
        'Workflow approvals require an authenticated local identity.',
      );
    }
    return approvals.decide(
      requestId: requestId,
      decision: decision,
      actorUserId: session.userId,
      expectedRevision: expectedRevision,
      decidedAtUtc: _clock().toUtc(),
      eventId: eventId,
      reason: reason,
    );
  }

  Future<WorkflowApprovalRequest> cancelLocalWorkflowApproval({
    required String requestId,
    required int expectedRevision,
    required String eventId,
  }) async {
    _ensureOpen();
    final approvals = _workflowApprovals;
    final session = _identity.authenticatedLocalSession;
    if (approvals == null || session == null) {
      throw const ExtensionStoreException(
        'LOCAL_IDENTITY_REQUIRED',
        'Workflow approvals require an authenticated local identity.',
      );
    }
    return approvals.cancel(
      requestId: requestId,
      actorUserId: session.userId,
      expectedRevision: expectedRevision,
      occurredAtUtc: _clock().toUtc(),
      eventId: eventId,
    );
  }

  Future<List<Map<String, Object?>>> readLocalWorkflowApprovalEvents(
    String requestId,
  ) async {
    _ensureOpen();
    final approvals = _workflowApprovals;
    final session = _identity.authenticatedLocalSession;
    if (approvals == null || session == null) {
      throw const ExtensionStoreException(
        'LOCAL_IDENTITY_REQUIRED',
        'Workflow approvals require an authenticated local identity.',
      );
    }
    return approvals.events(requestId: requestId, actorUserId: session.userId);
  }

  Future<LocalTask> createLocalTask({
    required LocalTaskTarget target,
    required String assigneeUserId,
    required String title,
    required String idempotencyKey,
    DateTime? dueAt,
  }) => _requireTasks().createTask(
    target: target,
    assigneeUserId: assigneeUserId,
    title: title,
    idempotencyKey: idempotencyKey,
    dueAt: dueAt,
  );

  Future<List<LocalTask>> listAssignedLocalTasks({
    LocalTaskStatus? status,
    int limit = 100,
  }) => _requireTasks().listAssignedTasks(status: status, limit: limit);

  Future<List<LocalTask>> listOwnedLocalTasks({
    LocalTaskStatus? status,
    int limit = 100,
  }) => _requireTasks().listOwnedTasks(status: status, limit: limit);

  Future<LocalTask> reassignLocalTask({
    required String taskId,
    required String assigneeUserId,
    required int expectedRevision,
  }) => _requireTasks().reassignTask(
    taskId: taskId,
    assigneeUserId: assigneeUserId,
    expectedRevision: expectedRevision,
  );

  Future<LocalTask> completeLocalTask({
    required String taskId,
    required int expectedRevision,
  }) => _requireTasks().completeTask(
    taskId: taskId,
    expectedRevision: expectedRevision,
  );

  Future<LocalTask> getLocalTask(String taskId) =>
      _requireTasks().getTask(taskId);

  Future<List<LocalTaskHistoryEvent>> readLocalTaskHistory(String taskId) =>
      _requireTasks().readTaskHistory(taskId);

  LocalTaskRepository _requireTasks() {
    _ensureOpen();
    final tasks = _tasks;
    if (tasks == null) {
      throw const ExtensionStoreException(
        'LOCAL_IDENTITY_REQUIRED',
        'Local tasks require an authenticated workspace.',
      );
    }
    return tasks;
  }

  Future<LocalDurableJob> enqueueLocalJob({
    required String jobType,
    required Map<String, Object?> payload,
    required String idempotencyKey,
    int maxAttempts = 3,
  }) {
    _ensureOpen();
    final queue = _jobQueue;
    if (queue == null) {
      throw const LocalJobQueueException(
        'JOB_HANDLER_UNAVAILABLE',
        'No approved local job handler is available.',
      );
    }
    return queue.enqueue(
      jobType: jobType,
      payload: payload,
      idempotencyKey: idempotencyKey,
      maxAttempts: maxAttempts,
    );
  }

  /// Queues an authenticated, pinned transition for explicit foreground
  /// processing. The event ID is the queue idempotency key.
  Future<LocalDurableJob> enqueueLocalWorkflowTransition({
    required String instanceId,
    required String transitionId,
    required int expectedRevision,
    required String eventId,
  }) => enqueueLocalJob(
    jobType: 'workflow.transition',
    payload: {
      'instanceId': instanceId,
      'transitionId': transitionId,
      'expectedRevision': expectedRevision,
      'eventId': eventId,
      'occurredAtUtc': _clock().toUtc().toIso8601String(),
    },
    idempotencyKey: eventId,
  );

  /// Runs bounded work only when explicitly called on an open, authenticated
  /// store. Startup and background timers never dispatch jobs.
  Future<List<LocalJobRunResult>> runLocalJobsForeground({
    int maxJobs = 5,
    bool Function()? canContinue,
  }) async {
    _ensureOpen();
    if (maxJobs < 1 || maxJobs > 20) {
      throw ArgumentError.value(maxJobs, 'maxJobs');
    }
    final queue = _jobQueue;
    if (queue == null || _identity.authenticatedLocalSession == null) {
      throw const ExtensionStoreException(
        'LOCAL_IDENTITY_REQUIRED',
        'Local job execution requires an authenticated open workspace.',
      );
    }
    final session = _identity.authenticatedLocalSession;
    final results = <LocalJobRunResult>[];
    for (var index = 0; index < maxJobs; index++) {
      if (canContinue != null && !canContinue()) break;
      if (!identical(session, _identity.authenticatedLocalSession)) {
        throw const LocalJobAuthorizationDenied();
      }
      final result = await queue.runNext(
        workerId: _identity.newLocalIdentityId(),
        isSessionCurrent: () =>
            identical(session, _identity.authenticatedLocalSession),
      );
      if (!identical(session, _identity.authenticatedLocalSession)) {
        throw const LocalJobAuthorizationDenied();
      }
      if (result == LocalJobRunResult.idle) break;
      results.add(result);
    }
    return List.unmodifiable(results);
  }

  Future<List<LocalDurableJob>> listLocalJobs({int limit = 100}) {
    _ensureOpen();
    final queue = _jobQueue;
    if (queue == null) {
      throw const LocalJobQueueException(
        'JOB_HANDLER_UNAVAILABLE',
        'No approved local job handler is available.',
      );
    }
    return queue.list(limit: limit);
  }

  Future<bool> cancelLocalJob(String jobId) {
    _ensureOpen();
    final queue = _jobQueue;
    if (queue == null) return Future.value(false);
    return queue.cancel(jobId);
  }

  @override
  Future<LocalJobActor> requireQueuePermissionWithin(
    Transaction transaction,
  ) async {
    final session = _identity.authenticatedLocalSession;
    if (session == null) throw const LocalJobAuthorizationDenied();
    try {
      await _identity.requireLocalPermissionWithin(
        transaction,
        'platform.records.update',
      );
    } on Object {
      throw const LocalJobAuthorizationDenied();
    }
    if (!identical(session, _identity.authenticatedLocalSession)) {
      throw const LocalJobAuthorizationDenied();
    }
    return LocalJobActor(
      workspaceId: session.workspaceId,
      userId: session.userId,
    );
  }

  @override
  Future<LocalJobActor> requireScheduleManagementWithin(
    Transaction transaction,
  ) => requireQueuePermissionWithin(transaction);

  @override
  Future<void> authorizeScheduledExecutionWithin(
    Transaction transaction, {
    required String workspaceId,
    required String userId,
    required String jobType,
  }) async {
    if (!_scheduleJobTypes.contains(jobType)) {
      throw const LocalScheduleException('SCHEDULE_JOB_TYPE_DENIED');
    }
    final actor = await requireQueuePermissionWithin(transaction);
    if (actor.workspaceId != workspaceId || actor.userId != userId) {
      throw const LocalJobAuthorizationDenied();
    }
  }

  @override
  Future<void> reauthorizeWithin(
    Transaction transaction,
    LocalDurableJob job,
  ) async {
    final actor = await requireQueuePermissionWithin(transaction);
    if (actor.workspaceId != job.workspaceId ||
        actor.userId != job.executionUserId) {
      throw const LocalJobAuthorizationDenied();
    }
  }

  /// Manually dispatches a bounded number of durable local after-commit
  /// lifecycle events. This method is never invoked during store open or from
  /// a timer/background worker.
  Future<LocalLifecycleRecoverySummary> recoverPendingLifecycleEvents({
    required int maxDeliveries,
  }) {
    final recovery = _lifecycleEventRecovery;
    if (recovery == null || _identity.authenticatedLocalSession == null) {
      throw const ExtensionStoreException(
        'LOCAL_IDENTITY_REQUIRED',
        'Lifecycle dispatch requires an authenticated local identity.',
      );
    }
    return recovery.recoverPending(maxDeliveries: maxDeliveries);
  }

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
  }) => _recordOperations.updateRecord(
    moduleId: moduleId,
    docTypeName: docTypeName,
    recordId: recordId,
    scope: scope,
    expectedRevision: expectedRevision,
    values: values,
    readableFields: readableFields,
    writableFields: writableFields,
    creatableFields: creatableFields,
  );

  Future<LocalExtensionRecord> transitionDocument({
    required String moduleId,
    required String docTypeName,
    required String recordId,
    required RecordScope scope,
    required String transitionId,
    required int expectedRevision,
  }) => _recordOperations.transitionDocument(
    moduleId: moduleId,
    docTypeName: docTypeName,
    recordId: recordId,
    scope: scope,
    transitionId: transitionId,
    expectedRevision: expectedRevision,
  );

  Future<List<LocalExtensionRecord>> getHierarchyDescendants({
    required String moduleId,
    required String docTypeName,
    required String recordId,
    required RecordScope scope,
    Set<String>? readableFields,
  }) => _recordOperations.getHierarchyDescendants(
    moduleId: moduleId,
    docTypeName: docTypeName,
    recordId: recordId,
    scope: scope,
    readableFields: readableFields,
  );

  Future<List<LocalExtensionRecord>> listHierarchyParentCandidates({
    required String moduleId,
    required String docTypeName,
    required RecordScope scope,
    String? currentRecordId,
  }) => _recordOperations.listHierarchyParentCandidates(
    moduleId: moduleId,
    docTypeName: docTypeName,
    scope: scope,
    currentRecordId: currentRecordId,
  );

  Future<void> _validateReferences(
    DatabaseExecutor executor,
    DocTypeDefinition definition,
    Map<String, dynamic> values,
    RecordScope scope,
  ) => _recordData.validateReferences(executor, definition, values, scope);

  Future<List<LocalExtensionRecord>> listRecords({
    required String moduleId,
    required String docTypeName,
    required RecordScope scope,
    String search = '',
    String? filterField,
    String filterContains = '',
    String? sortField,
    bool ascending = true,
    int limit = 200,
    Set<String>? readableFields,
  }) => _recordOperations.listRecords(
    moduleId: moduleId,
    docTypeName: docTypeName,
    scope: scope,
    search: search,
    filterField: filterField,
    filterContains: filterContains,
    sortField: sortField,
    ascending: ascending,
    limit: limit,
    readableFields: readableFields,
  );

  Future<LocalExtensionRecord?> getRecord({
    required String moduleId,
    required String docTypeName,
    required String recordId,
    required RecordScope scope,
  }) => _recordData.getRecord(
    moduleId: moduleId,
    docTypeName: docTypeName,
    recordId: recordId,
    scope: scope,
  );

  LocalRecordCommentRepository get recordComments => _recordComments;
  Stage096InternalNoteRepository get internalNotes => _internalNotes;
  Stage091PrintTemplateStateRepository get printTemplateStates =>
      _printTemplateStates;
  Stage081LocalNotificationRepository get notifications => _notifications;

  Future<List<Stage097MentionRecipient>> listRecordMentionRecipients({
    required LocalRecordCommentTarget target,
    required Stage097MentionContentKind contentKind,
    String? visibilityScopeId,
  }) async {
    _ensureOpen();
    target.validate();
    final session = _identity.authenticatedLocalSession;
    if (session == null || session.workspaceId != target.workspaceId) {
      return const [];
    }
    if ((contentKind == Stage097MentionContentKind.internalNote &&
            (visibilityScopeId == null || visibilityScopeId.trim().isEmpty)) ||
        (contentKind == Stage097MentionContentKind.comment &&
            visibilityScopeId != null)) {
      return const [];
    }
    return _transactions.runReadTransaction((executor) async {
      final rows = await executor.query(
        localUsersTableName,
        columns: const ['user_id', 'display_name'],
        where: "workspace_id = ? AND state = 'ACTIVE'",
        whereArgs: [target.workspaceId],
        orderBy: 'display_name COLLATE NOCASE, user_id',
        limit: 501,
      );
      if (rows.length > 500) return const [];
      final recipients = <Stage097MentionRecipient>[];
      for (final row in rows) {
        final userId = row['user_id'];
        final displayName = row['display_name'];
        if (userId is! String || displayName is! String) return const [];
        if (await _stage097MentionAccess.mayReceiveMention(
          executor,
          workspaceId: target.workspaceId,
          recipientUserId: userId,
          target: target,
          contentKind: contentKind,
          contentId: '__recipient_preview__',
          visibilityScopeId: visibilityScopeId,
        )) {
          recipients.add(
            Stage097MentionRecipient(userId: userId, displayName: displayName),
          );
        }
      }
      if (!identical(session, _identity.authenticatedLocalSession)) {
        return const [];
      }
      return List.unmodifiable(recipients);
    });
  }

  /// Reads only the content-free stable mention IDs for one exact authorized
  /// comment/note. Entries whose recipients are no longer eligible are
  /// omitted so an edit cannot preserve stale access.
  Future<Set<String>> loadMentionRecipientUserIds({
    required LocalRecordCommentTarget target,
    required Stage097MentionContentKind contentKind,
    required String contentId,
    String? visibilityScopeId,
  }) async {
    _ensureOpen();
    target.validate();
    if (contentId.trim().isEmpty || contentId.length > 256) return const {};
    final session = _identity.authenticatedLocalSession;
    if (session == null || session.workspaceId != target.workspaceId) {
      return const {};
    }
    if ((contentKind == Stage097MentionContentKind.internalNote &&
            visibilityScopeId != 'internal') ||
        (contentKind == Stage097MentionContentKind.comment &&
            visibilityScopeId != null)) {
      return const {};
    }
    return _transactions.runReadTransaction((executor) async {
      final rows = contentKind == Stage097MentionContentKind.comment
          ? await executor.query(
              localRecordCommentsTableName,
              columns: const ['comment_id'],
              where: '''comment_id = ? AND workspace_id = ? AND module_id = ?
                AND doctype_name = ? AND record_id = ? AND organization_id = ?
                AND company_id = ? AND branch_id = ? AND deleted_at_utc IS NULL''',
              whereArgs: [contentId, ...target.databaseKey],
              limit: 1,
            )
          : await executor.query(
              stage096InternalNotesTableName,
              columns: const ['note_id'],
              where: '''note_id = ? AND workspace_id = ? AND module_id = ?
                AND doctype_name = ? AND record_id = ? AND organization_id = ?
                AND company_id = ? AND branch_id = ? AND visibility_scope_id = ?
                AND deleted_at_utc IS NULL''',
              whereArgs: [contentId, ...target.databaseKey, visibilityScopeId],
              limit: 1,
            );
      if (rows.length != 1 ||
          !await _stage097MentionAccess.mayReceiveMention(
            executor,
            workspaceId: target.workspaceId,
            recipientUserId: session.userId,
            target: target,
            contentKind: contentKind,
            contentId: contentId,
            visibilityScopeId: visibilityScopeId,
          )) {
        return const {};
      }
      final stored = await executor.query(
        stage097MentionRecipientHistoryTable,
        columns: const ['recipient_user_id'],
        where: '''workspace_id = ? AND content_kind = ? AND content_id = ?
          AND visibility_scope_id = ?''',
        whereArgs: [
          target.workspaceId,
          contentKind == Stage097MentionContentKind.comment
              ? 'COMMENT'
              : 'INTERNAL_NOTE',
          contentId,
          visibilityScopeId ?? '',
        ],
        limit: 33,
      );
      if (stored.length > 32) return const {};
      final eligible = <String>{};
      for (final row in stored) {
        final recipientId = row['recipient_user_id'];
        if (recipientId is! String ||
            recipientId.trim().isEmpty ||
            recipientId.length > 256) {
          return const {};
        }
        if (await _stage097MentionAccess.mayReceiveMention(
          executor,
          workspaceId: target.workspaceId,
          recipientUserId: recipientId,
          target: target,
          contentKind: contentKind,
          contentId: contentId,
          visibilityScopeId: visibilityScopeId,
        )) {
          eligible.add(recipientId);
        }
      }
      if (!identical(session, _identity.authenticatedLocalSession)) {
        return const {};
      }
      return Set.unmodifiable(eligible);
    });
  }

  Future<Stage088DashboardLayout?> loadDashboardLayout(String moduleId) async {
    _ensureOpen();
    await _identity.requireLocalPermission('platform.extensions.read');
    final session = _identity.authenticatedLocalSession;
    if (session == null) return null;
    return _transactions.runReadTransaction((transaction) async {
      await _identity.requireLocalPermissionWithin(
        transaction,
        'platform.extensions.read',
      );
      final current = _identity.authenticatedLocalSession;
      if (!identical(current, session)) {
        return null;
      }
      final rows = await transaction.query(
        'stage088_dashboard_layouts',
        columns: const ['layout_json'],
        where: 'workspace_id = ? AND module_id = ? AND user_id = ?',
        whereArgs: [session.workspaceId, moduleId, session.userId],
        limit: 1,
      );
      if (rows.isEmpty) return null;
      final raw = rows.single['layout_json'];
      if (raw is! String) {
        throw const FormatException('Invalid dashboard layout.');
      }
      final layout = Stage088DashboardLayout.decode(raw);
      final bundle = await _readInstalledBundleWithin(transaction, moduleId);
      final catalog = Stage088DashboardEditor.catalogForPackage(bundle);
      if (!Stage088DashboardEditor.validateLayout(layout, catalog.components)) {
        throw const ExtensionStoreException(
          'DASHBOARD_LAYOUT_INCOMPATIBLE',
          'The saved dashboard no longer matches the installed package.',
        );
      }
      final after = _identity.authenticatedLocalSession;
      if (!identical(after, session)) return null;
      return layout;
    });
  }

  Future<void> saveDashboardLayout({
    required String moduleId,
    required Stage088DashboardLayout layout,
  }) async {
    _ensureOpen();
    final encoded = layout.encode();
    await _identity.requireLocalPermission('platform.extensions.manage');
    final session = _identity.authenticatedLocalSession;
    if (session == null) {
      throw const ExtensionStoreException(
        'LOCAL_AUTH_REQUIRED',
        'Sign in to save dashboard layouts.',
      );
    }
    await _transactions.runRetryingWrite((transaction) async {
      await _identity.requireLocalPermissionWithin(
        transaction,
        'platform.extensions.manage',
      );
      final current = _identity.authenticatedLocalSession;
      if (!identical(current, session)) {
        throw const ExtensionStoreException(
          'LOCAL_AUTH_REQUIRED',
          'The dashboard layout session changed.',
        );
      }
      final extension = await transaction.query(
        _extensionsTable,
        columns: const ['module_id'],
        where: 'module_id = ?',
        whereArgs: [moduleId],
        limit: 1,
      );
      if (extension.isEmpty) {
        throw const ExtensionStoreException(
          'UNKNOWN_MODULE',
          'The dashboard module is unavailable.',
        );
      }
      final bundle = await _readInstalledBundleWithin(transaction, moduleId);
      final catalog = Stage088DashboardEditor.catalogForPackage(bundle);
      if (!Stage088DashboardEditor.validateLayout(layout, catalog.components)) {
        throw const ExtensionStoreException(
          'DASHBOARD_LAYOUT_INCOMPATIBLE',
          'The dashboard does not match the current package components or typed parameters.',
        );
      }
      if (!identical(session, _identity.authenticatedLocalSession)) {
        throw const ExtensionStoreException(
          'LOCAL_AUTH_REQUIRED',
          'The dashboard layout session changed.',
        );
      }
      await transaction.insert('stage088_dashboard_layouts', {
        'workspace_id': session.workspaceId,
        'module_id': moduleId,
        'user_id': session.userId,
        'layout_json': encoded,
        'updated_at_utc': _now(),
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    });
  }

  Future<String> exportDashboardLayout(String moduleId) async {
    final layout = await loadDashboardLayout(moduleId);
    if (layout == null) {
      throw const ExtensionStoreException(
        'DASHBOARD_LAYOUT_UNAVAILABLE',
        'A saved dashboard layout is unavailable.',
      );
    }
    return layout.encode();
  }

  Future<void> importDashboardLayout({
    required String moduleId,
    required String encoded,
  }) async {
    final layout = Stage088DashboardLayout.decode(encoded);
    await saveDashboardLayout(moduleId: moduleId, layout: layout);
  }

  /// Builds the current user's inbox from durable S080 task history and
  /// foreground S079 alerts. The source event ID is the idempotency key.
  Future<List<Stage081Notification>> refreshNotificationInbox() async {
    _ensureOpen();
    final entrySession = _identity.authenticatedLocalSession;
    if (entrySession == null) {
      throw const ExtensionStoreException(
        'LOCAL_AUTH_REQUIRED',
        'Sign in to access notifications.',
      );
    }
    const pageSize = 100;
    final events = await _transactions.runReadTransaction((transaction) async {
      await _identity.requireLocalPermissionWithin(
        transaction,
        'platform.records.read',
      );
      return transaction.rawQuery(
        '''SELECT h.event_id, h.action, h.assignee_user_id, t.target_json
          FROM $localTaskHistoryTableName h
          JOIN $localTasksTableName t
            ON t.workspace_id = h.workspace_id AND t.task_id = h.task_id
          WHERE h.workspace_id = ? AND h.assignee_user_id = ?
            AND t.assignee_user_id = ?
            AND NOT EXISTS (
              SELECT 1 FROM $_stage081TaskHistorySyncTable s
              WHERE s.workspace_id = h.workspace_id AND s.user_id = ?
                AND s.event_id = h.event_id
            )
            AND NOT EXISTS (
              SELECT 1 FROM $stage081NotificationsTable n
              WHERE n.workspace_id = h.workspace_id AND n.recipient_user_id = ?
                AND n.deduplication_key = h.event_id
            )
          ORDER BY h.occurred_at_utc ASC, h.event_id ASC
          LIMIT $pageSize''',
        [
          entrySession.workspaceId,
          entrySession.userId,
          entrySession.userId,
          entrySession.userId,
          entrySession.userId,
        ],
      );
    });
    if (!identical(entrySession, _identity.authenticatedLocalSession)) {
      throw const ExtensionStoreException(
        'LOCAL_AUTH_REQUIRED',
        'The notification session changed.',
      );
    }
    for (final event in events) {
      if (!identical(entrySession, _identity.authenticatedLocalSession)) {
        throw const ExtensionStoreException(
          'LOCAL_AUTH_REQUIRED',
          'The notification session changed.',
        );
      }
      final eventId = event['event_id'];
      var disposition = 'QUARANTINED';
      try {
        if (eventId is! String ||
            eventId.isEmpty ||
            event['assignee_user_id'] != entrySession.userId ||
            event['target_json'] is! String) {
          throw const FormatException('Invalid task event envelope.');
        }
        final rawTarget = jsonDecode(event['target_json']! as String);
        if (rawTarget is! Map) {
          throw const FormatException('Invalid task target.');
        }
        final taskTarget = LocalTaskTarget.fromJson(
          Map<String, dynamic>.from(rawTarget),
        );
        final target = _notificationTargetFromTask(
          entrySession.workspaceId,
          taskTarget,
        );
        final action = event['action'];
        final kind = switch (action) {
          'CREATED' => 'task.created',
          'ASSIGNED' || 'REASSIGNED' => 'task.assigned',
          'COMPLETED' || 'CANCELLED' => 'task.updated',
          _ => throw const FormatException('Unsupported task event.'),
        };
        await _notifications.trigger(
          workspaceId: entrySession.workspaceId,
          recipientUserId: entrySession.userId,
          deduplicationKey: eventId,
          producerEventId: eventId,
          producerKind: 'task.history',
          kind: kind,
          target: target,
          sessionToken: entrySession,
        );
        disposition = 'SYNCED';
      } on Stage081NotificationAccessDeniedException catch (error) {
        if (error.denial == Stage081NotificationDenial.recipient) rethrow;
      } on Stage081NotificationConflictException {
        // A conflicting idempotency payload is isolated from later inbox items.
      } on FormatException {
        // Malformed/unsupported source rows are quarantined with no payload.
      }
      if (eventId is String && eventId.isNotEmpty) {
        await _transactions.runRetryingWrite((transaction) async {
          if (!identical(entrySession, _identity.authenticatedLocalSession)) {
            throw const ExtensionStoreException(
              'LOCAL_AUTH_REQUIRED',
              'The notification session changed.',
            );
          }
          await transaction.insert(
            _stage081TaskHistorySyncTable,
            {
              'workspace_id': entrySession.workspaceId,
              'user_id': entrySession.userId,
              'event_id': eventId,
              'disposition': disposition,
              'updated_at_utc': _clock().toUtc().toIso8601String(),
            },
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
        });
      }
    }
    if (!identical(entrySession, _identity.authenticatedLocalSession)) {
      throw const ExtensionStoreException(
        'LOCAL_AUTH_REQUIRED',
        'The notification session changed.',
      );
    }
    final result = await _notifications.inbox(
      entrySession.workspaceId,
      entrySession.userId,
    );
    if (!identical(entrySession, _identity.authenticatedLocalSession)) {
      throw const ExtensionStoreException(
        'LOCAL_AUTH_REQUIRED',
        'The notification session changed.',
      );
    }
    return result;
  }

  Future<void> resetDocumentNumberSequence({
    required String moduleId,
    required String docTypeName,
  }) => _numbering.resetDocumentNumberSequence(
    moduleId: moduleId,
    docTypeName: docTypeName,
  );

  Future<String?> previewDocumentNumber({
    required String moduleId,
    required String docTypeName,
    required RecordScope scope,
    DateTime? at,
  }) => _numbering.previewDocumentNumber(
    moduleId: moduleId,
    docTypeName: docTypeName,
    scope: scope,
    at: at,
  );

  Future<List<LocalRelationshipDefinition>> listLocalRelationships({
    required String moduleId,
    required String sourceDocType,
  }) => _relationships.listLocalRelationships(
    moduleId: moduleId,
    sourceDocType: sourceDocType,
  );

  Future<void> addRelationshipLink({
    required String moduleId,
    required String sourceDocType,
    required String relationshipId,
    required String sourceRecordId,
    required String targetRecordId,
    required RecordScope scope,
  }) => _relationships.addRelationshipLink(
    moduleId: moduleId,
    sourceDocType: sourceDocType,
    relationshipId: relationshipId,
    sourceRecordId: sourceRecordId,
    targetRecordId: targetRecordId,
    scope: scope,
  );

  Future<List<LocalExtensionRecord>> getRelationshipTargets({
    required String moduleId,
    required String sourceDocType,
    required String relationshipId,
    required String sourceRecordId,
    required RecordScope scope,
  }) => _relationships.getRelationshipTargets(
    moduleId: moduleId,
    sourceDocType: sourceDocType,
    relationshipId: relationshipId,
    sourceRecordId: sourceRecordId,
    scope: scope,
  );

  Future<void> removeRelationshipLink({
    required String moduleId,
    required String sourceDocType,
    required String relationshipId,
    required String sourceRecordId,
    required String targetRecordId,
    required RecordScope scope,
  }) => _relationships.removeRelationshipLink(
    moduleId: moduleId,
    sourceDocType: sourceDocType,
    relationshipId: relationshipId,
    sourceRecordId: sourceRecordId,
    targetRecordId: targetRecordId,
    scope: scope,
  );

  Future<Map<String, dynamic>> exportLocalPackage(String moduleId) async =>
      _packageMetadata.seal(await exportBundle(moduleId));

  ExtensionBundle parseLocalPackage(
    Map<String, dynamic> source, {
    bool allowLegacyWithoutChecksum = false,
  }) => _packageMetadata.parse(
    source,
    allowLegacyWithoutChecksum: allowLegacyWithoutChecksum,
  );

  static Future<LocalExtensionStore> open({
    required DatabaseFactory factory,
    required String path,
    DateTime Function()? clock,
    String platformApiVersion = currentPlatformApiVersion,
    bool enforceLocalIdentity = true,
    bool singleInstance = true,
    Map<String, LocalJobHandler> jobHandlers = const {},
    @visibleForTesting Stage093EffectTestHook? stage093EffectTestHook,
    @visibleForTesting bool enableTransactionMetadataCache = true,
    @visibleForTesting
    LocalRecordFieldMetadataCacheObserver? transactionMetadataCacheObserver,
  }) async {
    semverParts(platformApiVersion);
    final database = await factory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 28,
        singleInstance: singleInstance,
        onConfigure: (database) async {
          await database.execute('PRAGMA foreign_keys = ON');
          await database.rawQuery('PRAGMA journal_mode = WAL');
          await database.execute('PRAGMA synchronous = FULL');
          await database.execute('PRAGMA busy_timeout = 5000');
        },
        onCreate: (database, version) async {
          await _createHostSetupDraftTable(database);
          await _createLocalIdentityTables(database);
          await _createLocalRoleTables(database);
          await _createLocalPasswordProtectionTables(database);
          await _createLocalPasswordPolicyTable(database);
          await _createLocalNumberingTable(database);
          await _createSchemaMigrationHistoryTable(database);
          await database.execute('''
            CREATE TABLE $_extensionsTable (
              module_id TEXT PRIMARY KEY NOT NULL,
              display_name TEXT NOT NULL,
              description TEXT NOT NULL,
              version TEXT NOT NULL,
              dependencies_json TEXT NOT NULL DEFAULT '{}',
              reports_json TEXT NOT NULL DEFAULT '[]',
              print_formats_json TEXT NOT NULL DEFAULT '[]',
              installed_bundle_json TEXT,
              installation_state TEXT NOT NULL DEFAULT 'INSTALLED'
                CHECK (installation_state IN ('INSTALLED', 'UNINSTALLED')),
              state TEXT NOT NULL CHECK (state IN ('DRAFT', 'ACTIVE_LOCAL', 'DISABLED_LOCAL')),
              created_at_utc TEXT NOT NULL,
              updated_at_utc TEXT NOT NULL
            )
          ''');
          await _createExtensionVersionsTable(database);
          await _createUpdateRecoveryTable(database);
          await _createCustomizationsTable(database);
          await database.execute('''
            CREATE TABLE $_docTypesTable (
              module_id TEXT NOT NULL,
              doctype_name TEXT NOT NULL,
              schema_version INTEGER NOT NULL CHECK (schema_version > 0),
              metadata_json TEXT NOT NULL,
              custom_fields_json TEXT NOT NULL DEFAULT '[]',
              PRIMARY KEY (module_id, doctype_name),
              FOREIGN KEY (module_id) REFERENCES $_extensionsTable(module_id)
                ON DELETE CASCADE
            )
          ''');
          await database.execute('''
            CREATE TABLE $_recordsTable (
              record_id TEXT PRIMARY KEY NOT NULL,
              module_id TEXT NOT NULL,
              doctype_name TEXT NOT NULL,
              organization_id TEXT NOT NULL,
              company_id TEXT NOT NULL,
              branch_id TEXT NOT NULL,
              data_json TEXT NOT NULL,
              schema_version INTEGER NOT NULL CHECK (schema_version > 0),
              revision INTEGER NOT NULL CHECK (revision > 0),
              sync_state TEXT NOT NULL DEFAULT 'LOCAL_ONLY'
                CHECK (sync_state = 'LOCAL_ONLY'),
              host_revision INTEGER CHECK (host_revision IS NULL OR host_revision > 0),
              pending_command_id TEXT,
              authority_state TEXT NOT NULL DEFAULT 'LOCAL_ONLY'
                CHECK (authority_state IN ('LOCAL_ONLY', 'PENDING', 'HOST_ACCEPTED', 'CONFLICT', 'REJECTED')),
              document_status INTEGER NOT NULL DEFAULT 0
                CHECK (document_status IN (0, 1, 2)),
              is_deleted INTEGER NOT NULL DEFAULT 0 CHECK (is_deleted IN (0, 1)),
              conflict_revision INTEGER
                CHECK (conflict_revision IS NULL OR conflict_revision > 0),
              conflict_data_json TEXT,
              readable_fields_json TEXT,
              writable_fields_json TEXT,
              creatable_fields_json TEXT,
              created_at_utc TEXT NOT NULL,
              updated_at_utc TEXT NOT NULL,
              FOREIGN KEY (module_id, doctype_name)
                REFERENCES $_docTypesTable(module_id, doctype_name)
                ON DELETE RESTRICT
            )
          ''');
          await database.execute('''
            CREATE INDEX local_extension_records_scope
            ON $_recordsTable(module_id, doctype_name, organization_id, company_id,
              branch_id, updated_at_utc DESC)
          ''');
          await _createRelationshipLinksTable(database);
          await database.execute('''
            CREATE TABLE $_hostProfileTable (
              singleton INTEGER PRIMARY KEY CHECK (singleton = 1),
              endpoint TEXT NOT NULL,
              tenant_id TEXT NOT NULL,
              company_id TEXT NOT NULL,
              branch_id TEXT NOT NULL,
              actor_id TEXT,
              device_id TEXT,
              updated_at_utc TEXT NOT NULL
            )
          ''');
          await database.execute('''
            CREATE TABLE $_hostRecordDenialsTable (
              endpoint TEXT NOT NULL,
              tenant_id TEXT NOT NULL,
              company_id TEXT NOT NULL,
              branch_id TEXT NOT NULL,
              actor_id TEXT NOT NULL,
              device_id TEXT NOT NULL,
              module_id TEXT NOT NULL,
              reason_code TEXT NOT NULL,
              updated_at_utc TEXT NOT NULL,
              PRIMARY KEY (
                endpoint, tenant_id, company_id, branch_id, actor_id,
                device_id, module_id
              ),
              FOREIGN KEY (module_id) REFERENCES $_extensionsTable(module_id)
                ON DELETE CASCADE
            )
          ''');
          await database.execute('''
            CREATE TABLE $_hostFieldPermissionsTable (
              endpoint TEXT NOT NULL,
              tenant_id TEXT NOT NULL,
              company_id TEXT NOT NULL,
              branch_id TEXT NOT NULL,
              actor_id TEXT NOT NULL,
              device_id TEXT NOT NULL,
              module_id TEXT NOT NULL,
              doctype_name TEXT NOT NULL,
              readable_fields_json TEXT NOT NULL,
              writable_fields_json TEXT NOT NULL,
              creatable_fields_json TEXT NOT NULL,
              updated_at_utc TEXT NOT NULL,
              PRIMARY KEY (
                endpoint, tenant_id, company_id, branch_id, actor_id,
                device_id, module_id, doctype_name
              ),
              FOREIGN KEY (module_id) REFERENCES $_extensionsTable(module_id)
                ON DELETE CASCADE
            )
          ''');
        },
        onUpgrade: (database, oldVersion, newVersion) async {
          if (oldVersion < 14) {
            await _createHostSetupDraftTable(database);
          }
          if (oldVersion < 2) {
            await database.execute('''
              ALTER TABLE $_extensionsTable
              ADD COLUMN dependencies_json TEXT NOT NULL DEFAULT '{}'
            ''');
          }
          if (oldVersion < 3) {
            await database.execute('''
              CREATE TABLE $_hostProfileTable (
                singleton INTEGER PRIMARY KEY CHECK (singleton = 1),
                endpoint TEXT NOT NULL,
                tenant_id TEXT NOT NULL,
                company_id TEXT NOT NULL,
                branch_id TEXT NOT NULL,
                actor_id TEXT,
                device_id TEXT,
                updated_at_utc TEXT NOT NULL
              )
            ''');
          }
          if (oldVersion < 4) {
            final recordTable = await database.rawQuery(
              "SELECT name FROM sqlite_master WHERE type='table' AND name=?",
              [_recordsTable],
            );
            if (recordTable.isNotEmpty) {
              await database.execute('''
                ALTER TABLE $_recordsTable ADD COLUMN host_revision INTEGER
                  CHECK (host_revision IS NULL OR host_revision > 0)
              ''');
              await database.execute('''
                ALTER TABLE $_recordsTable ADD COLUMN pending_command_id TEXT
              ''');
              await database.execute('''
                ALTER TABLE $_recordsTable ADD COLUMN authority_state TEXT NOT NULL
                  DEFAULT 'LOCAL_ONLY'
                  CHECK (authority_state IN ('LOCAL_ONLY', 'PENDING', 'HOST_ACCEPTED', 'CONFLICT', 'REJECTED'))
              ''');
            }
            if (oldVersion >= 3) {
              final profileTable = await database.rawQuery(
                "SELECT name FROM sqlite_master WHERE type='table' AND name=?",
                [_hostProfileTable],
              );
              if (profileTable.isNotEmpty) {
                await database.execute('''
                  ALTER TABLE $_hostProfileTable ADD COLUMN actor_id TEXT
                ''');
                await database.execute('''
                  ALTER TABLE $_hostProfileTable ADD COLUMN device_id TEXT
                ''');
              }
            }
          }
          if (oldVersion < 5) {
            final recordTable = await database.rawQuery(
              "SELECT name FROM sqlite_master WHERE type='table' AND name=?",
              [_recordsTable],
            );
            if (recordTable.isNotEmpty) {
              await database.execute('''
                ALTER TABLE $_recordsTable ADD COLUMN conflict_revision INTEGER
                  CHECK (conflict_revision IS NULL OR conflict_revision > 0)
              ''');
              await database.execute('''
                ALTER TABLE $_recordsTable ADD COLUMN conflict_data_json TEXT
              ''');
            }
          }
          if (oldVersion < 6) {
            await database.execute('''
              CREATE TABLE $_hostRecordDenialsTable (
                endpoint TEXT NOT NULL,
                tenant_id TEXT NOT NULL,
                company_id TEXT NOT NULL,
                branch_id TEXT NOT NULL,
                actor_id TEXT NOT NULL,
                device_id TEXT NOT NULL,
                module_id TEXT NOT NULL,
                reason_code TEXT NOT NULL,
                updated_at_utc TEXT NOT NULL,
                PRIMARY KEY (
                  endpoint, tenant_id, company_id, branch_id, actor_id,
                  device_id, module_id
                ),
                FOREIGN KEY (module_id) REFERENCES $_extensionsTable(module_id)
                  ON DELETE CASCADE
              )
            ''');
          }
          if (oldVersion < 7) {
            final recordTable = await database.rawQuery(
              "SELECT name FROM sqlite_master WHERE type='table' AND name=?",
              [_recordsTable],
            );
            if (recordTable.isNotEmpty) {
              await database.execute('''
                ALTER TABLE $_recordsTable ADD COLUMN readable_fields_json TEXT
              ''');
              await database.execute('''
                ALTER TABLE $_recordsTable ADD COLUMN writable_fields_json TEXT
              ''');
            }
          }
          if (oldVersion < 8) {
            final recordTable = await database.rawQuery(
              "SELECT name FROM sqlite_master WHERE type='table' AND name=?",
              [_recordsTable],
            );
            if (recordTable.isNotEmpty) {
              await database.execute('''
                ALTER TABLE $_recordsTable ADD COLUMN creatable_fields_json TEXT
              ''');
            }
          }
          if (oldVersion < 9) {
            await database.execute('''
              CREATE TABLE $_hostFieldPermissionsTable (
                endpoint TEXT NOT NULL,
                tenant_id TEXT NOT NULL,
                company_id TEXT NOT NULL,
                branch_id TEXT NOT NULL,
                actor_id TEXT NOT NULL,
                device_id TEXT NOT NULL,
                module_id TEXT NOT NULL,
                doctype_name TEXT NOT NULL,
                readable_fields_json TEXT NOT NULL,
                writable_fields_json TEXT NOT NULL,
                creatable_fields_json TEXT NOT NULL,
                updated_at_utc TEXT NOT NULL,
                PRIMARY KEY (
                  endpoint, tenant_id, company_id, branch_id, actor_id,
                  device_id, module_id, doctype_name
                ),
                FOREIGN KEY (module_id) REFERENCES $_extensionsTable(module_id)
                  ON DELETE CASCADE
              )
            ''');
          }
          if (oldVersion < 10) {
            final recordTable = await database.rawQuery(
              "SELECT name FROM sqlite_master WHERE type='table' AND name=?",
              [_recordsTable],
            );
            if (recordTable.isNotEmpty) {
              await database.execute('''
                ALTER TABLE $_recordsTable ADD COLUMN document_status INTEGER
                  NOT NULL DEFAULT 0 CHECK (document_status IN (0, 1, 2))
              ''');
              await database.execute('''
                ALTER TABLE $_recordsTable ADD COLUMN is_deleted INTEGER
                  NOT NULL DEFAULT 0 CHECK (is_deleted IN (0, 1))
              ''');
            }
          }
          if (oldVersion < 11) {
            final extensionTable = await database.rawQuery(
              "SELECT name FROM sqlite_master WHERE type='table' AND name=?",
              [_extensionsTable],
            );
            if (extensionTable.isNotEmpty) {
              await database.execute('''
                ALTER TABLE $_extensionsTable ADD COLUMN reports_json TEXT
                  NOT NULL DEFAULT '[]'
              ''');
            }
          }
          if (oldVersion < 13) {
            final table = await database.rawQuery(
              "SELECT name FROM sqlite_master WHERE type='table' AND name=?",
              [_extensionsTable],
            );
            if (table.isNotEmpty) {
              await database.execute(
                'ALTER TABLE $_extensionsTable ADD COLUMN installed_bundle_json TEXT',
              );
            }
          }
          if (oldVersion < 12) {
            final extensionTable = await database.rawQuery(
              "SELECT name FROM sqlite_master WHERE type='table' AND name=?",
              [_extensionsTable],
            );
            if (extensionTable.isNotEmpty) {
              await database.execute('''
                ALTER TABLE $_extensionsTable ADD COLUMN print_formats_json TEXT
                  NOT NULL DEFAULT '[]'
              ''');
            }
          }
          if (oldVersion < 15) {
            await _createLocalIdentityTables(database);
            await _createLocalRoleTables(database);
          }
          if (oldVersion < 16) {
            final table = await database.rawQuery(
              "SELECT name FROM sqlite_master WHERE type='table' AND name=?",
              [_docTypesTable],
            );
            if (table.isNotEmpty) {
              await database.execute('''
                ALTER TABLE $_docTypesTable
                ADD COLUMN $_customFieldsJsonColumn TEXT NOT NULL DEFAULT '[]'
              ''');
            }
          }
          if (oldVersion < 17) {
            await _createRelationshipLinksTable(database);
          }
          if (oldVersion < 18) {
            await _migrateRelationshipLinkIdentity(database);
          }
          if (oldVersion < 19) {
            await _createLocalNumberingTable(database);
          }
          if (oldVersion < 20) {
            await _migrateLocalChildRowIdentities(database);
          }
          if (oldVersion < 21) {
            await _createSchemaMigrationHistoryTable(database);
          }
          if (oldVersion < 22) {
            await _createExtensionVersionsTable(database);
          }
          if (oldVersion < 23) {
            await _createUpdateRecoveryTable(database);
          }
          if (oldVersion < 24) {
            await database.execute('''
              ALTER TABLE $_extensionsTable ADD COLUMN installation_state TEXT
                NOT NULL DEFAULT 'INSTALLED'
                CHECK (installation_state IN ('INSTALLED', 'UNINSTALLED'))
            ''');
          }
          if (oldVersion < 25) await _createCustomizationsTable(database);
          if (oldVersion < 26) {
            await _ensureLocalIdentityTables(database);
            if (await _localUsersHasColumn(database, 'role')) {
              await _migrateLocalUsersToV26(database);
            }
          }
          if (oldVersion < 27) {
            await _ensureLocalIdentityTables(database);
            if (await _localUsersHasColumn(database, 'role')) {
              await _migrateLocalIdentityToV27(database);
            } else {
              await _createLocalRoleTables(database);
            }
          }
          if (oldVersion < 28) {
            await _createLocalPasswordProtectionTables(database);
          }
        },
      ),
    );
    // Add the local security, audit, and revision-history tables
    // transactionally without advancing SQLite's compatibility version:
    // existing S020 restore admission intentionally supports v28 archives,
    // and restore copies the authoritative workspace.
    await database.transaction((transaction) async {
      await LocalMultipleCurrencyService.createTables(transaction);
      await _createLocalRecordPoliciesTable(transaction);
      await _createLocalRecordFieldPoliciesTable(transaction);
      await LocalAuditEventRepository.createTable(transaction);
      await _createLocalPasswordPolicyTable(transaction);
      await LocalRecordRevisionHistoryRepository.createTable(transaction);
      await LocalGridPreferencesRepository.createTable(transaction);
      await LocalCalendarPreferencesRepository.createTable(transaction);
      await LocalConditionActionRepository.createTables(transaction);
      await LocalLifecycleEventOutboxRepository.createTable(transaction);
      await LocalLifecycleAutomationBindingRepository.createTables(transaction);
      await LocalDataMappingReferenceBindingRepository.createTables(
        transaction,
      );
      await createWorkflowTables(transaction);
      await LocalJobQueue.createTable(transaction);
      await LocalScheduleService.createTable(transaction);
      await transaction.execute('''
        CREATE TABLE IF NOT EXISTS $_stage093ReportEffectsTable (
          workspace_id TEXT NOT NULL,
          event_id TEXT NOT NULL,
          schedule_id TEXT NOT NULL,
          execution_user_id TEXT NOT NULL,
          payload_json TEXT NOT NULL CHECK(length(payload_json) <= $localScheduleMaxPayloadBytes),
          state TEXT NOT NULL CHECK(state IN ('PENDING', 'PUBLISHING', 'COMPLETED', 'FAILED')),
          output_name TEXT NOT NULL,
          output_sha256 TEXT,
          source_sha256 TEXT,
          attempt_count INTEGER NOT NULL DEFAULT 0 CHECK(attempt_count BETWEEN 0 AND 5),
          next_attempt_at_utc TEXT,
          claim_at_utc TEXT,
          last_error_code TEXT,
          created_at_utc TEXT NOT NULL,
          updated_at_utc TEXT NOT NULL,
          PRIMARY KEY (workspace_id, event_id),
          FOREIGN KEY (schedule_id) REFERENCES $localSchedulesTableName(schedule_id)
            ON DELETE RESTRICT,
          CHECK(output_sha256 IS NULL OR length(output_sha256) = 64)
        )
      ''');
      final effectColumns = await transaction.rawQuery(
        'PRAGMA table_info($_stage093ReportEffectsTable)',
      );
      final effectColumnNames = effectColumns
          .map((row) => row['name'])
          .whereType<String>()
          .toSet();
      if (!effectColumnNames.contains('attempt_count')) {
        await transaction.execute('''
          ALTER TABLE $_stage093ReportEffectsTable
          ADD COLUMN attempt_count INTEGER NOT NULL DEFAULT 0
        ''');
      }
      if (!effectColumnNames.contains('next_attempt_at_utc')) {
        await transaction.execute('''
          ALTER TABLE $_stage093ReportEffectsTable ADD COLUMN next_attempt_at_utc TEXT
        ''');
      }
      if (!effectColumnNames.contains('claim_at_utc')) {
        await transaction.execute('''
          ALTER TABLE $_stage093ReportEffectsTable ADD COLUMN claim_at_utc TEXT
        ''');
      }
      if (!effectColumnNames.contains('source_sha256')) {
        await transaction.execute('''
          ALTER TABLE $_stage093ReportEffectsTable ADD COLUMN source_sha256 TEXT
        ''');
      }
      await transaction.execute('''
        CREATE INDEX IF NOT EXISTS stage093_report_effects_owner_pending_idx
        ON $_stage093ReportEffectsTable(workspace_id, execution_user_id, state, created_at_utc)
      ''');
      await LocalTaskRepository.createTables(transaction);
      await LocalRecordCommentRepository.createSchema(transaction);
      await LocalRecordSharingRepository.createSchema(transaction);
      await Stage096InternalNoteRepository.createSchema(transaction);
      await Stage097MentionRecipientHistory.createSchema(transaction);
      await Stage091PrintTemplateStateRepository.createSchema(transaction);
      await transaction.execute('''
        CREATE TABLE IF NOT EXISTS $_printTemplateCatalogsTable (
          module_id TEXT PRIMARY KEY NOT NULL,
          catalog_json TEXT NOT NULL,
          updated_at_utc TEXT NOT NULL,
          FOREIGN KEY (module_id) REFERENCES $_extensionsTable(module_id)
            ON DELETE CASCADE
        )
      ''');
      await Stage081LocalNotificationRepository.createSchema(transaction);
      await Stage097MentionRecipientHistory.backfillAssociatedSourceEvents(
        transaction,
      );
      await transaction.execute('''
        CREATE TABLE IF NOT EXISTS $_stage081TaskHistorySyncTable (
          workspace_id TEXT NOT NULL,
          user_id TEXT NOT NULL,
          event_id TEXT NOT NULL,
          disposition TEXT NOT NULL CHECK (disposition IN ('SYNCED', 'QUARANTINED')),
          updated_at_utc TEXT NOT NULL,
          PRIMARY KEY (workspace_id, user_id, event_id),
          FOREIGN KEY (workspace_id, user_id)
            REFERENCES local_users(workspace_id, user_id) ON DELETE CASCADE
        )
      ''');
      await _createStage088DashboardLayoutsTable(transaction);
    });
    return LocalExtensionStore._(
      database,
      LocalStoreTransactionCoordinator(database, path),
      factory,
      clock ?? DateTime.now,
      platformApiVersion,
      enforceLocalIdentity,
      jobHandlers,
      stage093EffectTestHook,
      enableTransactionMetadataCache,
      transactionMetadataCacheObserver,
    );
  }

  static Future<void> _createStage088DashboardLayoutsTable(
    DatabaseExecutor executor,
  ) => executor.execute('''
    CREATE TABLE IF NOT EXISTS stage088_dashboard_layouts (
      workspace_id TEXT NOT NULL,
      module_id TEXT NOT NULL,
      user_id TEXT NOT NULL,
      layout_json TEXT NOT NULL,
      updated_at_utc TEXT NOT NULL,
      PRIMARY KEY (workspace_id, module_id, user_id)
    )
  ''');

  static Future<void> _createCustomizationsTable(
    DatabaseExecutor executor,
  ) async {
    await executor.execute('''
      CREATE TABLE IF NOT EXISTS $_customizationsTable (
        module_id TEXT NOT NULL,
        customization_id TEXT NOT NULL,
        package_json TEXT NOT NULL,
        enabled INTEGER NOT NULL DEFAULT 1 CHECK (enabled IN (0, 1)),
        created_at_utc TEXT NOT NULL,
        PRIMARY KEY (module_id, customization_id),
        FOREIGN KEY (module_id) REFERENCES $_extensionsTable(module_id)
          ON DELETE CASCADE
      )
    ''');
  }

  static Future<void> _createLocalRecordPoliciesTable(
    DatabaseExecutor executor,
  ) => executor.execute('''
    CREATE TABLE IF NOT EXISTS $localRecordPoliciesTableName (
      workspace_id TEXT NOT NULL,
      role_id TEXT NOT NULL,
      module_id TEXT NOT NULL,
      doctype_name TEXT NOT NULL,
      operation TEXT NOT NULL CHECK (operation IN ('read', 'create', 'update', 'delete')),
      policy_json TEXT NOT NULL,
      PRIMARY KEY (workspace_id, role_id, module_id, doctype_name, operation),
      FOREIGN KEY (workspace_id, role_id)
        REFERENCES $_localRolesTable(workspace_id, role_id) ON DELETE CASCADE,
      FOREIGN KEY (module_id, doctype_name)
        REFERENCES $_docTypesTable(module_id, doctype_name) ON DELETE CASCADE
    )
  ''');

  static Future<void> _createLocalRecordFieldPoliciesTable(
    DatabaseExecutor executor,
  ) => executor.execute('''
    CREATE TABLE IF NOT EXISTS $localRecordFieldPoliciesTableName (
      workspace_id TEXT NOT NULL,
      role_id TEXT NOT NULL,
      module_id TEXT NOT NULL,
      doctype_name TEXT NOT NULL,
      field_path TEXT NOT NULL,
      operation TEXT NOT NULL CHECK (operation IN ('read', 'create', 'update')),
      effect TEXT NOT NULL CHECK (effect IN ('ALLOW', 'DENY')),
      PRIMARY KEY (
        workspace_id, role_id, module_id, doctype_name, field_path, operation
      ),
      FOREIGN KEY (workspace_id, role_id)
        REFERENCES $_localRolesTable(workspace_id, role_id) ON DELETE CASCADE,
      FOREIGN KEY (module_id, doctype_name)
        REFERENCES $_docTypesTable(module_id, doctype_name) ON DELETE CASCADE
    )
  ''');

  static Future<void> _createLocalIdentityTables(Database database) async {
    await _createLocalWorkspaceTable(database);
    await _createLocalUsersTable(database);
  }

  static Future<void> _createLocalPasswordProtectionTables(
    DatabaseExecutor database,
  ) async {
    await database.execute('''
      CREATE TABLE IF NOT EXISTS $localAuthAttemptsTableName (
        workspace_id TEXT PRIMARY KEY NOT NULL,
        failure_count INTEGER NOT NULL CHECK (failure_count >= 0),
        locked_until_utc TEXT,
        updated_at_utc TEXT NOT NULL,
        FOREIGN KEY (workspace_id) REFERENCES $_localWorkspaceTable(workspace_id)
          ON DELETE CASCADE
      )
    ''');
    await database.execute('''
      CREATE TABLE IF NOT EXISTS $localOwnerRecoveryTableName (
        workspace_id TEXT PRIMARY KEY NOT NULL,
        owner_user_id TEXT NOT NULL,
        recovery_verifier TEXT NOT NULL,
        updated_at_utc TEXT NOT NULL,
        FOREIGN KEY (workspace_id, owner_user_id)
          REFERENCES $_localUsersTable(workspace_id, user_id) ON DELETE CASCADE
      )
    ''');
  }

  static Future<void> _createLocalPasswordPolicyTable(
    DatabaseExecutor database,
  ) => database.execute('''
    CREATE TABLE IF NOT EXISTS $_localPasswordPolicyTable (
      workspace_id TEXT PRIMARY KEY NOT NULL,
      minimum_length INTEGER NOT NULL CHECK (minimum_length BETWEEN 1 AND 1024),
      require_uppercase INTEGER NOT NULL CHECK (require_uppercase IN (0, 1)),
      require_lowercase INTEGER NOT NULL CHECK (require_lowercase IN (0, 1)),
      require_number INTEGER NOT NULL CHECK (require_number IN (0, 1)),
      require_special_character INTEGER NOT NULL CHECK (require_special_character IN (0, 1)),
      revision INTEGER NOT NULL CHECK (revision >= 1),
      updated_at_utc TEXT NOT NULL
    )
  ''');

  static Future<void> _ensureLocalIdentityTables(
    DatabaseExecutor database,
  ) async {
    final workspace = await database.rawQuery(
      '''
      SELECT name FROM sqlite_master
      WHERE type = 'table' AND name = ?
    ''',
      [_localWorkspaceTable],
    );
    if (workspace.isEmpty) await _createLocalWorkspaceTable(database);
    final users = await database.rawQuery(
      '''
      SELECT name FROM sqlite_master
      WHERE type = 'table' AND name = ?
    ''',
      [_localUsersTable],
    );
    if (users.isEmpty) await _createLocalUsersTable(database);
  }

  static Future<void> _createLocalWorkspaceTable(
    DatabaseExecutor database,
  ) async {
    await database.execute('''
      CREATE TABLE $_localWorkspaceTable (
        singleton INTEGER PRIMARY KEY CHECK (singleton = 1),
        workspace_id TEXT NOT NULL UNIQUE,
        display_name TEXT NOT NULL,
        owner_user_id TEXT NOT NULL,
        created_at_utc TEXT NOT NULL
      )
    ''');
  }

  static Future<void> _createLocalUsersTable(DatabaseExecutor database) async {
    await database.execute('''
      CREATE TABLE $_localUsersTable (
        user_id TEXT PRIMARY KEY NOT NULL,
        workspace_id TEXT NOT NULL,
        username TEXT NOT NULL,
        username_key TEXT NOT NULL UNIQUE,
        display_name TEXT NOT NULL,
        password_verifier TEXT NOT NULL,
        state TEXT NOT NULL CHECK (state IN ('ACTIVE', 'DISABLED')),
        created_at_utc TEXT NOT NULL,
        updated_at_utc TEXT NOT NULL,
        UNIQUE (workspace_id, user_id),
        FOREIGN KEY (workspace_id) REFERENCES $_localWorkspaceTable(workspace_id)
          ON DELETE CASCADE
      )
    ''');
  }

  static Future<void> _createLocalRoleTables(DatabaseExecutor database) async {
    await database.execute('''
      CREATE TABLE IF NOT EXISTS $_localRolesTable (
        role_id TEXT PRIMARY KEY NOT NULL,
        workspace_id TEXT NOT NULL,
        name TEXT NOT NULL,
        name_key TEXT NOT NULL,
        role_kind TEXT NOT NULL CHECK (role_kind IN ('OWNER', 'MEMBER', 'CUSTOM')),
        is_reserved INTEGER NOT NULL CHECK (is_reserved IN (0, 1)),
        created_at_utc TEXT NOT NULL,
        updated_at_utc TEXT NOT NULL,
        CHECK ((role_kind = 'OWNER' AND is_reserved = 1 AND name_key = 'owner') OR
          (role_kind <> 'OWNER' AND is_reserved = 0)),
        UNIQUE (workspace_id, name_key),
        UNIQUE (workspace_id, role_id),
        FOREIGN KEY (workspace_id) REFERENCES $_localWorkspaceTable(workspace_id)
          ON DELETE CASCADE
      )
    ''');
    await database.execute('''
      CREATE UNIQUE INDEX IF NOT EXISTS local_roles_one_owner
      ON $_localRolesTable(workspace_id) WHERE role_kind = 'OWNER'
    ''');
    await database.execute('''
      CREATE UNIQUE INDEX IF NOT EXISTS local_roles_one_member
      ON $_localRolesTable(workspace_id) WHERE role_kind = 'MEMBER'
    ''');
    await database.execute('''
      CREATE TABLE IF NOT EXISTS $_localRoleAssignmentsTable (
        workspace_id TEXT NOT NULL,
        user_id TEXT NOT NULL,
        role_id TEXT NOT NULL,
        assigned_at_utc TEXT NOT NULL,
        PRIMARY KEY (workspace_id, user_id, role_id),
        FOREIGN KEY (workspace_id, user_id)
          REFERENCES $_localUsersTable(workspace_id, user_id) ON DELETE CASCADE,
        FOREIGN KEY (workspace_id, role_id)
          REFERENCES $_localRolesTable(workspace_id, role_id) ON DELETE RESTRICT
      )
    ''');
    await database.execute('''
      CREATE TABLE IF NOT EXISTS $_localRolePermissionsTable (
        workspace_id TEXT NOT NULL,
        role_id TEXT NOT NULL,
        permission_key TEXT NOT NULL,
        effect TEXT NOT NULL CHECK (effect IN ('ALLOW', 'DENY')),
        created_at_utc TEXT NOT NULL,
        updated_at_utc TEXT NOT NULL,
        PRIMARY KEY (workspace_id, role_id, permission_key),
        FOREIGN KEY (workspace_id, role_id)
          REFERENCES $_localRolesTable(workspace_id, role_id) ON DELETE CASCADE
      )
    ''');
  }

  static Future<bool> _localUsersHasColumn(
    DatabaseExecutor database,
    String column,
  ) async => (await database.rawQuery(
    'PRAGMA table_info($_localUsersTable)',
  )).any((row) => row['name'] == column);

  /// Replaces the transitional account discriminator with durable role
  /// assignments while retaining the workspace pointer as owner authority.
  static Future<void> _migrateLocalIdentityToV27(
    DatabaseExecutor database,
  ) async {
    await database.execute('''
      CREATE TABLE local_users_migration_v27 (
        user_id TEXT PRIMARY KEY NOT NULL,
        workspace_id TEXT NOT NULL,
        username TEXT NOT NULL,
        username_key TEXT NOT NULL UNIQUE,
        display_name TEXT NOT NULL,
        password_verifier TEXT NOT NULL,
        state TEXT NOT NULL CHECK (state IN ('ACTIVE', 'DISABLED')),
        created_at_utc TEXT NOT NULL,
        updated_at_utc TEXT NOT NULL,
        UNIQUE (workspace_id, user_id),
        FOREIGN KEY (workspace_id) REFERENCES $_localWorkspaceTable(workspace_id)
          ON DELETE CASCADE
      )
    ''');
    await database.execute('''
      INSERT INTO local_users_migration_v27 (
        user_id, workspace_id, username, username_key, display_name,
        password_verifier, state, created_at_utc, updated_at_utc
      )
      SELECT user_id, workspace_id, username, username_key, display_name,
        password_verifier, state, created_at_utc, updated_at_utc
      FROM $_localUsersTable
    ''');
    await database.execute('DROP TABLE $_localUsersTable');
    await database.execute('''
      ALTER TABLE local_users_migration_v27 RENAME TO $_localUsersTable
    ''');
    await _createLocalRoleTables(database);

    final workspaces = await database.query(
      _localWorkspaceTable,
      columns: const ['workspace_id', 'owner_user_id', 'created_at_utc'],
    );
    for (final workspace in workspaces) {
      final workspaceId = workspace['workspace_id']! as String;
      final ownerUserId = workspace['owner_user_id']! as String;
      final timestamp = workspace['created_at_utc']! as String;
      final ownerRoleId = generateLocalIdentityId();
      final memberRoleId = generateLocalIdentityId();
      await database.insert(_localRolesTable, {
        'role_id': ownerRoleId,
        'workspace_id': workspaceId,
        'name': 'owner',
        'name_key': 'owner',
        'role_kind': 'OWNER',
        'is_reserved': 1,
        'created_at_utc': timestamp,
        'updated_at_utc': timestamp,
      });
      await database.insert(_localRolesTable, {
        'role_id': memberRoleId,
        'workspace_id': workspaceId,
        'name': 'member',
        'name_key': 'member',
        'role_kind': 'MEMBER',
        'is_reserved': 0,
        'created_at_utc': timestamp,
        'updated_at_utc': timestamp,
      });
      final users = await database.query(
        _localUsersTable,
        columns: const ['user_id', 'created_at_utc'],
        where: 'workspace_id = ?',
        whereArgs: [workspaceId],
        orderBy: 'user_id ASC',
      );
      for (final user in users) {
        final isOwner = user['user_id'] == ownerUserId;
        await database.insert(_localRoleAssignmentsTable, {
          'workspace_id': workspaceId,
          'user_id': user['user_id'],
          'role_id': isOwner ? ownerRoleId : memberRoleId,
          'assigned_at_utc': user['created_at_utc'],
        });
      }
    }
  }

  /// Adds the transitional MEMBER role without changing the S000 owner row
  /// or its singleton workspace pointer. SQLite runs onUpgrade transactionally.
  static Future<void> _migrateLocalUsersToV26(DatabaseExecutor database) async {
    await database.execute('''
      CREATE TABLE local_users_migration_v26 (
        user_id TEXT PRIMARY KEY NOT NULL,
        workspace_id TEXT NOT NULL,
        username TEXT NOT NULL,
        username_key TEXT NOT NULL UNIQUE,
        display_name TEXT NOT NULL,
        password_verifier TEXT NOT NULL,
        role TEXT NOT NULL CHECK (role IN ('OWNER', 'MEMBER')),
        state TEXT NOT NULL CHECK (state IN ('ACTIVE', 'DISABLED')),
        created_at_utc TEXT NOT NULL,
        updated_at_utc TEXT NOT NULL,
        FOREIGN KEY (workspace_id) REFERENCES $_localWorkspaceTable(workspace_id)
          ON DELETE CASCADE
      )
    ''');
    await database.execute('''
      INSERT INTO local_users_migration_v26 (
        user_id, workspace_id, username, username_key, display_name,
        password_verifier, role, state, created_at_utc, updated_at_utc
      )
      SELECT user_id, workspace_id, username, username_key, display_name,
        password_verifier, role, state, created_at_utc, updated_at_utc
      FROM $_localUsersTable
    ''');
    await database.execute('DROP TABLE $_localUsersTable');
    await database.execute('''
      ALTER TABLE local_users_migration_v26 RENAME TO $_localUsersTable
    ''');
  }

  static Future<void> _createLocalNumberingTable(DatabaseExecutor database) =>
      database.execute('''
        CREATE TABLE IF NOT EXISTS $_localNumberingTable (
          workspace_id TEXT NOT NULL,
          module_id TEXT NOT NULL,
          doctype_name TEXT NOT NULL,
          series_id TEXT NOT NULL,
          scope_key TEXT NOT NULL,
          period_key TEXT NOT NULL,
          next_value INTEGER NOT NULL CHECK (next_value > 0),
          config_fingerprint TEXT NOT NULL,
          PRIMARY KEY (workspace_id, module_id, doctype_name, series_id,
            scope_key, period_key)
        )
      ''');

  static Future<void> _createSchemaMigrationHistoryTable(
    DatabaseExecutor database,
  ) => database.execute('''
    CREATE TABLE IF NOT EXISTS $_schemaMigrationHistoryTable (
      module_id TEXT NOT NULL,
      doctype_name TEXT NOT NULL,
      from_version INTEGER NOT NULL CHECK (from_version > 0),
      to_version INTEGER NOT NULL CHECK (to_version = from_version + 1),
      checksum TEXT NOT NULL CHECK (length(checksum) = 64),
      record_count INTEGER NOT NULL CHECK (record_count >= 0),
      applied_at_utc TEXT NOT NULL,
      PRIMARY KEY (module_id, doctype_name, from_version, to_version),
      FOREIGN KEY (module_id, doctype_name)
        REFERENCES $_docTypesTable(module_id, doctype_name)
        ON DELETE RESTRICT
    )
  ''');

  static Future<void> _createExtensionVersionsTable(
    DatabaseExecutor database,
  ) async {
    await database.execute('''
      CREATE TABLE IF NOT EXISTS $_extensionVersionsTable (
        module_id TEXT NOT NULL,
        version TEXT NOT NULL,
        content_sha256 TEXT NOT NULL CHECK (length(content_sha256) = 64),
        snapshot_json TEXT NOT NULL,
        released_at_utc TEXT NOT NULL,
        PRIMARY KEY (module_id, version),
        FOREIGN KEY (module_id) REFERENCES $_extensionsTable(module_id)
          ON DELETE CASCADE
      )
    ''');
    await database.execute('''
      CREATE TRIGGER IF NOT EXISTS local_extension_versions_immutable
      BEFORE UPDATE ON $_extensionVersionsTable
      BEGIN
        SELECT RAISE(ABORT, 'Released extension versions are immutable.');
      END
    ''');
  }

  static Future<void> _createUpdateRecoveryTable(DatabaseExecutor database) =>
      database.execute('''
    CREATE TABLE IF NOT EXISTS $_updateRecoveryTable (
      recovery_id TEXT PRIMARY KEY NOT NULL,
      module_id TEXT NOT NULL,
      from_version TEXT NOT NULL,
      to_version TEXT NOT NULL,
      snapshot_json TEXT NOT NULL,
      content_sha256 TEXT NOT NULL CHECK (length(content_sha256) = 64),
      created_at_utc TEXT NOT NULL,
      FOREIGN KEY (module_id) REFERENCES $_extensionsTable(module_id)
        ON DELETE CASCADE
    )
  ''');

  static Future<void> _migrateLocalChildRowIdentities(
    DatabaseExecutor database,
  ) async {
    final workspace = await database.rawQuery(
      "SELECT 1 FROM sqlite_master WHERE type='table' AND name=?",
      [_localWorkspaceTable],
    );
    if (workspace.isEmpty ||
        (await database.query(_localWorkspaceTable, limit: 1)).isEmpty) {
      return;
    }
    final records = await database.query(
      _recordsTable,
      where: "authority_state = 'LOCAL_ONLY' AND pending_command_id IS NULL",
    );
    for (final record in records) {
      final metadata = await database.query(
        _docTypesTable,
        columns: ['metadata_json'],
        where: 'module_id = ? AND doctype_name = ?',
        whereArgs: [record['module_id'], record['doctype_name']],
        limit: 1,
      );
      if (metadata.isEmpty) continue;
      final definition = DocTypeDefinition.fromJson(
        jsonDecode(metadata.single['metadata_json']! as String)
            as Map<String, dynamic>,
      );
      final values =
          jsonDecode(record['data_json']! as String) as Map<String, dynamic>;
      var changed = false;
      for (final field in definition.fields) {
        if (field.childDocType == null || values[field.name] is! List) {
          continue;
        }
        final rows = (values[field.name] as List)
            .map((raw) => Map<String, dynamic>.from(raw as Map))
            .toList(growable: false);
        final seen = <String>{};
        for (final row in rows) {
          final identity = row[childRowIdentityKey];
          if (identity is! String ||
              identity.isEmpty ||
              identity.length > 64 ||
              !seen.add(identity)) {
            row[childRowIdentityKey] = generateLocalIdentityId();
            seen.add(row[childRowIdentityKey]! as String);
            changed = true;
          }
        }
        values[field.name] = rows;
      }
      if (changed) {
        await database.update(
          _recordsTable,
          {'data_json': canonicalJson(values)},
          where: 'record_id = ?',
          whereArgs: [record['record_id']],
        );
      }
    }
  }

  /// Serializes a workspace backup against every local application write.
  /// The callback must be short-lived, read-only with respect to the live
  /// database, and must not call another LocalExtensionStore write method.
  Future<T> withBackupSnapshotLock<T>(
    Future<T> Function(File databaseFile) action,
  ) async {
    _ensureOpen();
    await _requireLocalPermission('platform.extensions.read');
    return _withLocalDatabaseWriteQueue(
      _transactions.writeQueueKey,
      () => action(File(_database.path)),
    );
  }

  static Future<void> _createHostSetupDraftTable(Database database) async {
    await database.execute('''
      CREATE TABLE IF NOT EXISTS local_host_setup_draft (
        singleton INTEGER PRIMARY KEY CHECK (singleton = 1),
        requester_sid TEXT NOT NULL,
        tenant_id TEXT NOT NULL,
        company_id TEXT NOT NULL,
        branch_id TEXT NOT NULL,
        organization_name TEXT NOT NULL,
        company_name TEXT NOT NULL,
        branch_name TEXT NOT NULL,
        created_at_utc TEXT NOT NULL
      )
    ''');
  }

  Future<Map<String, Object?>?> getHostSetupDraft() async {
    _ensureOpen();

    final rows = await _database.query(
      'local_host_setup_draft',
      where: 'singleton = 1',
      limit: 1,
    );

    return rows.isEmpty ? null : Map<String, Object?>.unmodifiable(rows.single);
  }

  Future<void> saveHostSetupDraft({
    required String requesterSid,
    required String tenantId,
    required String companyId,
    required String branchId,
    required String organizationName,
    required String companyName,
    required String branchName,
  }) async {
    _ensureOpen();

    final identifier = RegExp(r'^[A-Za-z0-9][A-Za-z0-9_.:-]{0,255}$');

    for (final value in [tenantId, companyId, branchId]) {
      if (!identifier.hasMatch(value)) {
        throw ArgumentError('Invalid Host setup identifier.');
      }
    }

    for (final value in [organizationName, companyName, branchName]) {
      if (value.trim().isEmpty || value.trim().length > 120) {
        throw ArgumentError('Invalid Host setup display name.');
      }
    }

    if (requesterSid.trim().isEmpty) {
      throw ArgumentError('Missing Host setup requester identity.');
    }

    await _database.insert('local_host_setup_draft', {
      'singleton': 1,
      'requester_sid': requesterSid,
      'tenant_id': tenantId,
      'company_id': companyId,
      'branch_id': branchId,
      'organization_name': organizationName.trim(),
      'company_name': companyName.trim(),
      'branch_name': branchName.trim(),
      'created_at_utc': _now(),
    }, conflictAlgorithm: ConflictAlgorithm.abort);
  }

  Future<void> clearHostSetupDraft({
    required String requesterSid,
    required String tenantId,
    required String companyId,
    required String branchId,
  }) async {
    _ensureOpen();

    final deleted = await _database.delete(
      'local_host_setup_draft',
      where: '''
        singleton = 1 AND requester_sid = ?
        AND tenant_id = ? AND company_id = ? AND branch_id = ?
      ''',
      whereArgs: [requesterSid, tenantId, companyId, branchId],
    );

    if (deleted != 1) {
      throw StateError('Host setup draft identity mismatch.');
    }
  }

  Future<HostConnectionProfile?> getHostProfile() async {
    _ensureOpen();
    final rows = await _database.query(_hostProfileTable, limit: 1);
    return rows.isEmpty ? null : HostConnectionProfile.fromRow(rows.single);
  }

  Future<void> saveHostProfile(HostConnectionProfile profile) async {
    _ensureOpen();
    if (profile.endpoint.trim().isEmpty || profile.endpoint.length > 2048) {
      throw ArgumentError('A valid Host endpoint is required.');
    }
    for (final value in [
      profile.tenantId,
      profile.companyId,
      profile.branchId,
    ]) {
      if (value.trim().isEmpty || value.length > 256) {
        throw ArgumentError('The selected Host scope is invalid.');
      }
    }
    await _database.insert(_hostProfileTable, {
      'singleton': 1,
      'endpoint': profile.endpoint,
      'tenant_id': profile.tenantId,
      'company_id': profile.companyId,
      'branch_id': profile.branchId,
      'actor_id': profile.actorId,
      'device_id': profile.deviceId,
      'updated_at_utc': _now(),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> clearHostProfile() async {
    _ensureOpen();
    await _database.delete(_hostProfileTable);
  }

  Future<bool> hasHostRecordReadDenial({
    required HostConnectionProfile profile,
    required String moduleId,
  }) async =>
      await hostRecordReadDenialCode(profile: profile, moduleId: moduleId) !=
      null;

  Future<String?> hostRecordReadDenialCode({
    required HostConnectionProfile profile,
    required String moduleId,
  }) async {
    _ensureOpen();
    final key = _hostRecordDenialKey(profile, moduleId);
    final rows = await _database.query(
      _hostRecordDenialsTable,
      columns: const ['reason_code'],
      where: '''endpoint = ? AND tenant_id = ? AND company_id = ?
        AND branch_id = ? AND actor_id = ? AND device_id = ? AND module_id = ?''',
      whereArgs: key,
      limit: 1,
    );
    if (rows.isEmpty) return null;
    final code = rows.single['reason_code'];
    if (code is! String || !RegExp(r'^[A-Z0-9_]{1,80}$').hasMatch(code)) {
      return 'HOST_ACCESS_DENIED';
    }
    return code;
  }

  Future<void> markHostRecordReadDenied({
    required HostConnectionProfile profile,
    required String moduleId,
    required String reasonCode,
  }) async {
    _ensureOpen();
    _hostRecordDenialKey(profile, moduleId);
    if (!RegExp(r'^[A-Z0-9_]{1,80}$').hasMatch(reasonCode)) {
      throw ArgumentError('A Host denial code is invalid.');
    }
    await _database.insert(_hostRecordDenialsTable, {
      'endpoint': profile.endpoint,
      'tenant_id': profile.tenantId,
      'company_id': profile.companyId,
      'branch_id': profile.branchId,
      'actor_id': profile.actorId!,
      'device_id': profile.deviceId!,
      'module_id': moduleId,
      'reason_code': reasonCode,
      'updated_at_utc': _now(),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> clearHostRecordReadDenial({
    required HostConnectionProfile profile,
    required String moduleId,
  }) async {
    _ensureOpen();
    final key = _hostRecordDenialKey(profile, moduleId);
    await _database.delete(
      _hostRecordDenialsTable,
      where: '''endpoint = ? AND tenant_id = ? AND company_id = ?
        AND branch_id = ? AND actor_id = ? AND device_id = ? AND module_id = ?''',
      whereArgs: key,
    );
  }

  List<String> _hostRecordDenialKey(
    HostConnectionProfile profile,
    String moduleId,
  ) {
    final actorId = profile.actorId;
    final deviceId = profile.deviceId;
    final identityIds = [
      profile.tenantId,
      profile.companyId,
      profile.branchId,
      actorId,
      deviceId,
    ];
    if (actorId == null ||
        deviceId == null ||
        profile.endpoint.trim().isEmpty ||
        profile.endpoint.length > 2048 ||
        identityIds.any(
          (value) =>
              value == null || value.trim().isEmpty || value.length > 256,
        ) ||
        !isValidLocalModuleId(moduleId)) {
      throw ArgumentError('A complete Host identity and module are required.');
    }
    return [
      profile.endpoint,
      profile.tenantId,
      profile.companyId,
      profile.branchId,
      actorId,
      deviceId,
      moduleId,
    ];
  }

  /// Retains an imported package's complete declarative identity. Draft export
  /// deliberately generates a new catalog/manifest and is not a byte identity.
  /// This local snapshot grants no authority: callers must still compare its
  /// digest with the current authenticated Host-approved package.
  Future<ExtensionBundle> readInstalledBundle(String moduleId) async {
    _ensureOpen();
    await _requireLocalPermission('platform.extensions.read');
    return _transactions.runReadTransaction(
      (tx) => _readInstalledBundleWithin(tx, moduleId),
    );
  }

  Future<LocalExtension?> _getExtensionWithin(
    DatabaseExecutor executor,
    String moduleId,
  ) async {
    await _identity.requireLocalPermissionWithin(
      executor,
      'platform.extensions.read',
    );
    final rows = await executor.query(
      _extensionsTable,
      where: 'module_id = ?',
      whereArgs: [moduleId],
      limit: 1,
    );
    return rows.isEmpty ? null : LocalExtension.fromRow(rows.single);
  }

  Future<ExtensionBundle> _readInstalledBundleWithin(
    Transaction tx,
    String moduleId,
  ) async {
    await _identity.requireLocalPermissionWithin(
      tx,
      'platform.extensions.read',
    );
    final rows = await tx.query(
      _extensionsTable,
      where: 'module_id = ?',
      whereArgs: [moduleId],
      limit: 1,
    );
    if (rows.isEmpty) {
      throw const ExtensionStoreException(
        'UNKNOWN_MODULE',
        'The local module is unavailable.',
      );
    }
    final local = LocalExtension.fromRow(rows.single);
    final raw = rows.single['installed_bundle_json'] as String?;
    if (raw == null || !local.isInstalled) {
      // Draft metadata is intentionally editable. Resolve it from the
      // authoritative local schema/report/format/catalog tables. A package
      // may still be in DRAFT state immediately after import, but its
      // installed identity is already immutable. Only uninstalled drafts
      // should use the editable projection.
      return _exportBundleWithin(tx, moduleId); // Legacy/draft, same snapshot.
    }
    final bundle = ExtensionBundle.fromJson(
      _decodeMap(raw),
      allowSensitiveDocTypes: true,
    );
    final types = await tx.query(
      _docTypesTable,
      where: 'module_id = ?',
      whereArgs: [moduleId],
    );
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
              canonicalJson(_decodeMap(row['metadata_json'])) ==
                  canonicalJson(type);
        });
    if (!valid) {
      throw const ExtensionStoreException(
        'LOCAL_PACKAGE_INTEGRITY_FAILED',
        'Installed metadata differs from its package.',
      );
    }
    return bundle;
  }

  Future<List<LocalCustomizationEntry>> listCustomizations(
    String moduleId,
  ) async {
    _ensureOpen();
    await _requireLocalPermission('platform.extensions.read');
    final rows = await _database.query(
      _customizationsTable,
      where: 'module_id = ?',
      whereArgs: [moduleId],
      orderBy: 'customization_id ASC',
    );
    return List.unmodifiable(rows.map(_customizationEntryFromRow));
  }

  /// Validates and atomically imports a customization overlay. The original
  /// installed bundle remains byte-for-byte unchanged.
  Future<LocalCustomizationEntry> importCustomization(
    Map<String, dynamic> source,
  ) async {
    _ensureOpen();
    await _requireLocalPermission('platform.extensions.manage');
    final package = LocalCustomizationPackage.fromJson(source);
    final moduleId = package.overlay.moduleId;
    final base = await readInstalledBundle(moduleId);
    package.previewApply(base);
    final id = package.json['packageSha256']! as String;
    return _runLocalWriteTransaction((transaction) async {
      await _identity.requireLocalPermissionWithin(
        transaction,
        'platform.extensions.manage',
      );
      await _identity.requireLocalPermissionWithin(
        transaction,
        'platform.records.read',
      );
      final storedBase = await _storedBaseBundle(transaction, moduleId);
      final baseDigest = sha256
          .convert(utf8.encode(canonicalJson(storedBase.toJson())))
          .toString();
      if (baseDigest != package.overlay.baseSha256) {
        throw const ExtensionStoreException(
          'CUSTOMIZATION_BASE_INCOMPATIBLE',
          'The installed base changed while the customization was being imported.',
        );
      }
      final rows = await transaction.query(
        _customizationsTable,
        where: 'module_id = ?',
        whereArgs: [moduleId],
        orderBy: 'customization_id ASC',
      );
      if (rows.any((row) => row['customization_id'] == id)) {
        throw const ExtensionStoreException(
          'CUSTOMIZATION_ALREADY_IMPORTED',
          'This customization is already present.',
        );
      }
      await _composeCustomizationRows(storedBase, [
        ...rows,
        {'package_json': canonicalJson(package.toJson()), 'enabled': 1},
      ]);
      final now = _now();
      await transaction.insert(_customizationsTable, {
        'module_id': moduleId,
        'customization_id': id,
        'package_json': canonicalJson(package.toJson()),
        'enabled': 1,
        'created_at_utc': now,
      });
      return LocalCustomizationEntry(
        moduleId: moduleId,
        customizationId: id,
        package: package,
        enabled: true,
        createdAtUtc: DateTime.parse(now).toUtc(),
      );
    });
  }

  Future<void> setCustomizationEnabled({
    required String moduleId,
    required String customizationId,
    required bool enabled,
  }) async {
    _ensureOpen();
    await _requireLocalPermission('platform.extensions.manage');
    await _runLocalWriteTransaction((transaction) async {
      await _identity.requireLocalPermissionWithin(
        transaction,
        'platform.extensions.manage',
      );
      final base = await _storedBaseBundle(transaction, moduleId);
      final rows = await transaction.query(
        _customizationsTable,
        where: 'module_id = ?',
        whereArgs: [moduleId],
        orderBy: 'customization_id ASC',
      );
      if (!rows.any((row) => row['customization_id'] == customizationId)) {
        throw const ExtensionStoreException(
          'CUSTOMIZATION_NOT_FOUND',
          'The customization is not installed.',
        );
      }
      final prospective = rows
          .map(
            (row) => {
              ...row,
              if (row['customization_id'] == customizationId)
                'enabled': enabled ? 1 : 0,
            },
          )
          .toList();
      await _composeCustomizationRows(base, prospective);
      await transaction.update(
        _customizationsTable,
        {'enabled': enabled ? 1 : 0},
        where: 'module_id = ? AND customization_id = ?',
        whereArgs: [moduleId, customizationId],
      );
    });
  }

  /// Rebases every retained overlay together against the currently installed
  /// package. A failed mapping or competing override leaves all prior rows.
  Future<void> rebaseCustomizations(String moduleId) async {
    _ensureOpen();
    await _requireLocalPermission('platform.extensions.manage');
    await _runLocalWriteTransaction((transaction) async {
      await _identity.requireLocalPermissionWithin(
        transaction,
        'platform.extensions.manage',
      );
      final base = await _storedBaseBundle(transaction, moduleId);
      final rows = await transaction.query(
        _customizationsTable,
        where: 'module_id = ?',
        whereArgs: [moduleId],
        orderBy: 'customization_id ASC',
      );
      if (rows.isEmpty) return;
      final now = _now();
      final rebasedRows = <Map<String, Object?>>[];
      for (final row in rows) {
        final package = LocalCustomizationPackage.fromJson(
          _decodeMap(row['package_json']),
        );
        final updated = package.overlay.moduleVersion == base.version
            ? package
            : package.rebaseOnto(base, createdAtUtc: DateTime.parse(now));
        rebasedRows.add({
          'module_id': moduleId,
          'customization_id': updated.json['packageSha256']! as String,
          'package_json': canonicalJson(updated.toJson()),
          'enabled': row['enabled'],
          'created_at_utc': row['enabled'] == 1 ? now : row['created_at_utc'],
        });
      }
      await _composeCustomizationRows(base, rebasedRows);
      await transaction.delete(
        _customizationsTable,
        where: 'module_id = ?',
        whereArgs: [moduleId],
      );
      for (final row in rebasedRows) {
        await transaction.insert(_customizationsTable, row);
      }
    });
  }

  LocalCustomizationEntry _customizationEntryFromRow(Map<String, Object?> row) {
    final package = LocalCustomizationPackage.fromJson(
      _decodeMap(row['package_json']),
    );
    return LocalCustomizationEntry(
      moduleId: row['module_id']! as String,
      customizationId: row['customization_id']! as String,
      package: package,
      enabled: row['enabled'] == 1,
      createdAtUtc: DateTime.parse(row['created_at_utc']! as String).toUtc(),
    );
  }

  Future<ExtensionBundle> _storedBaseBundle(
    DatabaseExecutor executor,
    String moduleId,
  ) => _schema.storedBaseBundle(executor, moduleId);

  Future<ExtensionBundle> _composeCustomizationRows(
    ExtensionBundle base,
    List<Map<String, Object?>> rows,
  ) => _schema.composeCustomizationRows(base, rows);

  /// Produces a bounded declarative package from the persisted local draft.
  /// The result is metadata only; exporting it does not grant Host approval.
  Future<ExtensionBundle> exportBundle(String moduleId) async {
    _ensureOpen();
    await _requireLocalPermission('platform.extensions.read');
    return _transactions.runReadTransaction(
      (transaction) => _exportBundleWithin(transaction, moduleId),
    );
  }

  Future<ExtensionBundle> _exportBundleWithin(
    Transaction transaction,
    String moduleId,
  ) async {
    final extension = await _getExtensionWithin(transaction, moduleId);
    if (extension == null) {
      throw const ExtensionStoreException(
        'UNKNOWN_MODULE',
        'Create the extension before exporting it.',
      );
    }
    final baseRows = await transaction.query(
      _docTypesTable,
      columns: const ['doctype_name', 'metadata_json', _customFieldsJsonColumn],
      where: 'module_id = ?',
      whereArgs: [moduleId],
      orderBy: 'doctype_name COLLATE NOCASE',
    );
    final docTypes = baseRows
        .map((row) {
          final name = row['doctype_name']! as String;
          return _effectiveDocTypeMetadata(
            _decodeMap(row['metadata_json']),
            _customFieldsFromStorage(
              row[_customFieldsJsonColumn],
              moduleId: moduleId,
              docTypeName: name,
            ),
          );
        })
        .toList(growable: false);
    if (docTypes.isEmpty) {
      throw const ExtensionStoreException(
        'EMPTY_EXTENSION',
        'Add at least one DocType before exporting the extension.',
      );
    }

    final namespace =
        'extension.${moduleId.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '_')}';
    Map<String, String> priorEnglishCatalog = const {};
    Map<String, dynamic>? priorPrintTemplateCatalogJson;
    final installedCatalogRows = await transaction.query(
      _extensionsTable,
      columns: const ['installed_bundle_json'],
      where: 'module_id = ?',
      whereArgs: [moduleId],
      limit: 1,
    );
    final installedCatalogJson = installedCatalogRows.isEmpty
        ? null
        : installedCatalogRows.single['installed_bundle_json'] as String?;
    if (installedCatalogJson != null) {
      try {
        final priorBundle = ExtensionBundle.fromJson(
          _decodeMap(installedCatalogJson),
          allowSensitiveDocTypes: true,
        );
        priorEnglishCatalog = priorBundle.englishCatalog;
        priorPrintTemplateCatalogJson = priorBundle.printTemplateCatalog
            ?.toJson();
      } on Object {
        // A stale imported package label is never used as a fallback.
      }
    }
    final savedCatalogRows = await transaction.query(
      _printTemplateCatalogsTable,
      columns: const ['catalog_json'],
      where: 'module_id = ?',
      whereArgs: [moduleId],
      limit: 1,
    );
    if (savedCatalogRows.isNotEmpty) {
      priorPrintTemplateCatalogJson = _decodeMap(
        savedCatalogRows.single['catalog_json'],
      );
    }
    final exportDocTypes = docTypes
        .map((type) {
          final exported = jsonDecode(jsonEncode(type)) as Map<String, dynamic>;
          // Custom-field ownership is local persistence metadata. The bundle
          // schema receives the effective field list, not this local overlay.
          exported.remove('customFields');
          return exported;
        })
        .toList(growable: false);
    final exportReports = extension.reportDefinitions
        .map((report) => jsonDecode(jsonEncode(report)) as Map<String, dynamic>)
        .toList(growable: false);
    final catalog = <String, String>{};
    void addLabel(Object? rawKey, Object? rawLabel) {
      if (rawKey is! String || rawLabel is! String) {
        throw const ExtensionStoreException(
          'INVALID_BUNDLE_METADATA',
          'Every exported message needs a nonempty key and English label.',
        );
      }
      final existing = catalog[rawKey];
      if (existing != null && existing != rawLabel) {
        throw const ExtensionStoreException(
          'DUPLICATE_MESSAGE_KEY',
          'Different labels use the same localization key.',
        );
      }
      catalog[rawKey] = rawLabel;
    }

    String collisionSafeLabelKey({
      required Object? key,
      required Object? label,
      required String fallbackKey,
    }) {
      if (key is! String || label is! String) {
        throw const ExtensionStoreException(
          'INVALID_BUNDLE_METADATA',
          'Every exported message needs a nonempty key and English label.',
        );
      }
      final existing = catalog[key];
      return existing != null && existing != label ||
              !key.startsWith('$namespace.')
          ? fallbackKey
          : key;
    }

    final displayNameKey = '$namespace.module.name';
    final descriptionKey = '$namespace.module.description';
    addLabel(displayNameKey, extension.displayName);
    addLabel(descriptionKey, extension.description);
    for (final docType in exportDocTypes) {
      final rawName = docType['name'];
      if (rawName is! String) {
        throw const ExtensionStoreException(
          'INVALID_BUNDLE_METADATA',
          'A DocType needs a stable name before it can be exported.',
        );
      }
      final typeNamespace = '$namespace.${rawName.toLowerCase()}';
      docType['labelKey'] = collisionSafeLabelKey(
        key: docType['labelKey'],
        label: docType['label'],
        fallbackKey: '$namespace.doctype.${rawName.toLowerCase()}.label',
      );
      addLabel(docType['labelKey'], docType['label']);
      final ui = docType['ui'];
      if (ui is Map && ui['pageTitleKey'] is String) {
        ui['pageTitleKey'] = collisionSafeLabelKey(
          key: ui['pageTitleKey'],
          label: ui['pageTitle'],
          fallbackKey: '$namespace.doctype.${rawName.toLowerCase()}.page_title',
        );
        addLabel(ui['pageTitleKey'], ui['pageTitle']);
      }
      if (ui is Map && ui['actions'] is Map) {
        final actions = ui['actions'] as Map;
        final items = actions['items'];
        if (actions['version'] != 1 || items is! List) {
          throw const ExtensionStoreException(
            'INVALID_BUNDLE_METADATA',
            'A DocType has invalid local action metadata.',
          );
        }
        for (final rawAction in items) {
          if (rawAction is! Map<String, dynamic>) {
            throw const ExtensionStoreException(
              'INVALID_BUNDLE_METADATA',
              'A local action has invalid metadata.',
            );
          }
          final labelKey = rawAction['labelKey'];
          final prefix = '$typeNamespace.actions.';
          if (labelKey is! String) {
            throw const ExtensionStoreException(
              'INVALID_BUNDLE_METADATA',
              'A local action needs an English catalog key.',
            );
          }
          final importedLabel = priorEnglishCatalog[labelKey];
          if (importedLabel != null) {
            addLabel(labelKey, importedLabel);
          } else {
            if (!labelKey.startsWith(prefix)) {
              throw const ExtensionStoreException(
                'INVALID_BUNDLE_METADATA',
                'A local action needs an English catalog key.',
              );
            }
            final slug = labelKey.substring(prefix.length);
            String? generatedLabel;
            if (slug.startsWith('label_')) {
              final encoded = slug.substring('label_'.length);
              if (encoded.isEmpty ||
                  encoded.length.isOdd ||
                  !RegExp(r'^(?:[0-9a-f]{2})+$').hasMatch(encoded)) {
                throw const ExtensionStoreException(
                  'INVALID_BUNDLE_METADATA',
                  'A local action needs an English catalog key.',
                );
              }
              try {
                generatedLabel = ascii.decode([
                  for (var index = 0; index < encoded.length; index += 2)
                    int.parse(encoded.substring(index, index + 2), radix: 16),
                ]);
              } on Object {
                throw const ExtensionStoreException(
                  'INVALID_BUNDLE_METADATA',
                  'A local action needs an English catalog key.',
                );
              }
              if (generatedLabel.isEmpty ||
                  generatedLabel.length > 120 ||
                  !RegExp(r'^[\x20-\x7E]+$').hasMatch(generatedLabel)) {
                throw const ExtensionStoreException(
                  'INVALID_BUNDLE_METADATA',
                  'A local action needs an English catalog key.',
                );
              }
            } else if (RegExp(r'^[a-z][a-z0-9_]{0,63}$').hasMatch(slug)) {
              final words = slug.replaceAll('_', ' ');
              generatedLabel = '${words[0].toUpperCase()}${words.substring(1)}';
            } else {
              throw const ExtensionStoreException(
                'INVALID_BUNDLE_METADATA',
                'A local action needs an English catalog key.',
              );
            }
            addLabel(labelKey, generatedLabel);
          }
        }
      }
      if (ui is Map && ui['formSections'] is List) {
        for (final rawSection in ui['formSections'] as List) {
          if (rawSection is! Map<String, dynamic> ||
              rawSection['id'] is! String) {
            throw const ExtensionStoreException(
              'INVALID_BUNDLE_METADATA',
              'A form section needs a stable ID before it can be exported.',
            );
          }
          final sectionId = rawSection['id'] as String;
          final sectionLabelSlug = sectionId.toLowerCase().replaceAll(
            RegExp(r'[^a-z0-9]+'),
            '_',
          );
          rawSection['labelKey'] = collisionSafeLabelKey(
            key: rawSection['labelKey'],
            label: rawSection['label'],
            fallbackKey: '$typeNamespace.section.$sectionLabelSlug.label',
          );
          addLabel(rawSection['labelKey'], rawSection['label']);
        }
      }
      if (docType.containsKey('descriptionKey')) {
        docType['descriptionKey'] = collisionSafeLabelKey(
          key: docType['descriptionKey'],
          label: docType['description'],
          fallbackKey:
              '$namespace.doctype.${rawName.toLowerCase()}.description',
        );
        addLabel(docType['descriptionKey'], docType['description']);
      }
      final fields = docType['fields'];
      if (fields is! List) {
        throw const ExtensionStoreException(
          'INVALID_BUNDLE_METADATA',
          'A DocType has an invalid fields definition.',
        );
      }
      for (final rawField in fields) {
        if (rawField is! Map<String, dynamic>) {
          throw const ExtensionStoreException(
            'INVALID_BUNDLE_METADATA',
            'A field has an invalid metadata definition.',
          );
        }
        final rawFieldName = rawField['name'];
        if (rawFieldName is! String) {
          throw const ExtensionStoreException(
            'INVALID_BUNDLE_METADATA',
            'A field needs a stable name before it can be exported.',
          );
        }
        final fieldNamespace =
            '$typeNamespace.field.${rawFieldName.toLowerCase()}';
        rawField['labelKey'] = collisionSafeLabelKey(
          key: rawField['labelKey'],
          label: rawField['label'],
          fallbackKey: '$fieldNamespace.label',
        );
        addLabel(rawField['labelKey'], rawField['label']);
        if (rawField.containsKey('descriptionKey')) {
          rawField['descriptionKey'] = collisionSafeLabelKey(
            key: rawField['descriptionKey'],
            label: rawField['description'],
            fallbackKey: '$fieldNamespace.description',
          );
          addLabel(rawField['descriptionKey'], rawField['description']);
        }
        final enumLabels = rawField['enumLabels'];
        if (enumLabels is Map) {
          for (final entry in enumLabels.entries) {
            final rawLabel = entry.value;
            if (rawLabel is! Map) {
              throw const ExtensionStoreException(
                'INVALID_BUNDLE_METADATA',
                'An enum option has an invalid label definition.',
              );
            }
            final option = entry.key.toString().toLowerCase();
            rawLabel['labelKey'] = collisionSafeLabelKey(
              key: rawLabel['labelKey'],
              label: rawLabel['label'],
              fallbackKey: '$fieldNamespace.enum.$option',
            );
            addLabel(rawLabel['labelKey'], rawLabel['label']);
          }
        }
        if (rawField['childDocType'] case final Map<String, dynamic> child) {
          final childName = child['name'];
          final childLabel = child['label'];
          if (childName is! String || childLabel is! String) {
            throw const ExtensionStoreException(
              'INVALID_BUNDLE_METADATA',
              'A child DocType needs a stable name and label before export.',
            );
          }
          final childNamespace =
              '$fieldNamespace.child.${childName.toLowerCase()}';
          child['labelKey'] = collisionSafeLabelKey(
            key: child['labelKey'],
            label: childLabel,
            fallbackKey: '$childNamespace.label',
          );
          addLabel(child['labelKey'], childLabel);
          final childFields = child['fields'];
          if (childFields is! List) {
            throw const ExtensionStoreException(
              'INVALID_BUNDLE_METADATA',
              'A child DocType has an invalid fields definition.',
            );
          }
          for (final rawChildField in childFields) {
            if (rawChildField is! Map<String, dynamic> ||
                rawChildField['name'] is! String) {
              throw const ExtensionStoreException(
                'INVALID_BUNDLE_METADATA',
                'A child field needs a stable name before it can be exported.',
              );
            }
            final childFieldNamespace =
                '$childNamespace.field.${(rawChildField['name'] as String).toLowerCase()}';
            rawChildField['labelKey'] = collisionSafeLabelKey(
              key: rawChildField['labelKey'],
              label: rawChildField['label'],
              fallbackKey: '$childFieldNamespace.label',
            );
            addLabel(rawChildField['labelKey'], rawChildField['label']);
            if (rawChildField.containsKey('descriptionKey')) {
              rawChildField['descriptionKey'] = collisionSafeLabelKey(
                key: rawChildField['descriptionKey'],
                label: rawChildField['description'],
                fallbackKey: '$childFieldNamespace.description',
              );
              addLabel(
                rawChildField['descriptionKey'],
                rawChildField['description'],
              );
            }
            final childEnumLabels = rawChildField['enumLabels'];
            if (childEnumLabels is Map) {
              for (final entry in childEnumLabels.entries) {
                final rawLabel = entry.value;
                if (rawLabel is! Map) {
                  throw const ExtensionStoreException(
                    'INVALID_BUNDLE_METADATA',
                    'A child enum option has an invalid label definition.',
                  );
                }
                final option = entry.key.toString().toLowerCase();
                rawLabel['labelKey'] = collisionSafeLabelKey(
                  key: rawLabel['labelKey'],
                  label: rawLabel['label'],
                  fallbackKey: '$childFieldNamespace.enum.$option',
                );
                addLabel(rawLabel['labelKey'], rawLabel['label']);
              }
            }
          }
        }
      }
    }
    for (final report in exportReports) {
      addLabel(report['labelKey'], report['label']);
      final aggregates = report['aggregates'];
      if (aggregates is! List) {
        throw const ExtensionStoreException(
          'INVALID_BUNDLE_METADATA',
          'A report needs an aggregate definition.',
        );
      }
      for (final aggregate in aggregates) {
        if (aggregate is! Map<String, dynamic>) {
          throw const ExtensionStoreException(
            'INVALID_BUNDLE_METADATA',
            'A report aggregate has an invalid definition.',
          );
        }
        addLabel(aggregate['labelKey'], aggregate['label']);
      }
      final charts = report['charts'];
      if (charts is List) {
        for (final chart in charts) {
          if (chart is! Map<String, dynamic>) {
            throw const ExtensionStoreException(
              'INVALID_BUNDLE_METADATA',
              'A report chart has an invalid definition.',
            );
          }
          addLabel(chart['titleKey'], chart['title']);
        }
      }
    }
    final exportPrintFormats = extension.printFormatDefinitions
        .map((format) => jsonDecode(jsonEncode(format)) as Map<String, dynamic>)
        .toList(growable: false);
    for (final format in exportPrintFormats) {
      addLabel(format['labelKey'], format['label']);
    }
    final exportDefinitions = exportDocTypes
        .map((type) => DocTypeDefinition.fromJson(type))
        .toList(growable: false);
    final exportTemplateCatalog = priorPrintTemplateCatalogJson == null
        ? null
        : PrintTemplateCatalog.fromJson(
            priorPrintTemplateCatalogJson,
            docTypes: exportDefinitions,
          );
    for (final template
        in exportTemplateCatalog?.templates ??
            const <PrintTemplateDefinition>[]) {
      addLabel(template.layout.labelKey, template.layout.label);
    }

    return ExtensionBundle.fromJson({
      'manifest': {
        'manifestVersion': 0,
        'moduleId': moduleId,
        'version': extension.version,
        'minPlatformApi': platformApiVersion,
        'displayName': extension.displayName,
        'displayNameKey': displayNameKey,
        'description': extension.description,
        'descriptionKey': descriptionKey,
        'englishCatalog':
            'localization/en.${namespace.substring('extension.'.length)}.json',
        'dependencies': extension.dependencies.keys.toList()..sort(),
        'docTypes': exportDocTypes
            .map((type) => type['name'] as String)
            .toList(),
        'entryPoints': exportDocTypes
            .map((type) => type['name'] as String)
            .toList(),
        'commands': <Object>[],
        'requiredCapabilities': <String>[],
        'offline': {'enabled': false, 'allowedCommands': <String>[]},
      },
      'docTypes': exportDocTypes,
      if (exportReports.isNotEmpty) 'reports': exportReports,
      if (exportPrintFormats.isNotEmpty) 'printFormats': exportPrintFormats,
      if (exportTemplateCatalog != null)
        'printTemplateCatalog': exportTemplateCatalog.toJson(),
      'dependencyVersions': extension.dependencies,
      'englishCatalog': catalog,
    }, allowSensitiveDocTypes: true);
  }

  /// Creates a portable local JSON package with a canonical SHA-256 integrity
  /// checksum. The checksum detects accidental or uncoordinated content edits;
  /// it does not authenticate the package author or replace Host approval.
  /// Read-only package preflight for an install or update. This check repeats
  /// at install time inside the authoritative transaction.
  Future<LocalPackageUpdatePreview> previewLocalPackageUpdate(
    Map<String, dynamic> source, {
    bool allowLegacyWithoutChecksum = false,
  }) async {
    _ensureOpen();
    await _requireLocalPermission('platform.extensions.manage');
    final bundle = parseLocalPackage(
      source,
      allowLegacyWithoutChecksum: allowLegacyWithoutChecksum,
    );
    final extension = await getExtension(bundle.moduleId);
    final dependencies = await previewDependencyActivation(
      bundle.moduleId,
      dependencies: bundle.dependencyVersions,
    );
    final blockers = <String>[];
    final schemaChanges = <String, LocalSchemaChangePreview>{};
    if (extension != null) {
      final versionOrder = compareSemver(bundle.version, extension.version);
      if (versionOrder < 0) {
        blockers.add(
          'VERSION_DOWNGRADE: Installed version cannot move backwards.',
        );
      }
      if (versionOrder == 0) {
        try {
          final installed = await readInstalledBundle(bundle.moduleId);
          if (canonicalJson(installed.toJson()) !=
              canonicalJson(bundle.toJson())) {
            blockers.add(
              'VERSION_CONFLICT: Same-version package content differs.',
            );
          }
        } on Object catch (error) {
          blockers.add('PACKAGE_INTEGRITY: $error');
        }
      }
      if (versionOrder > 0) {
        final customizations = await _database.query(
          _customizationsTable,
          where: 'module_id = ? AND enabled = 1',
          whereArgs: [bundle.moduleId],
          limit: 1,
        );
        if (customizations.isNotEmpty) {
          blockers.add(
            'CUSTOMIZATION_REBASE_REQUIRED: Disable or explicitly rebase application overlays before updating the base release.',
          );
        }
        if (extension.state == ExtensionState.active) {
          blockers.add(
            'DISABLE_BEFORE_UPDATE: Disable the application before updating.',
          );
        }
        final currentTypes = await listDocTypes(bundle.moduleId);
        final currentNames = currentTypes.map((type) => type['name']).toSet();
        final incomingNames = bundle.docTypeJson
            .map((type) => type['name'])
            .toSet();
        if (!incomingNames.containsAll(currentNames)) {
          blockers.add(
            'DESTRUCTIVE_PACKAGE_UPDATE: A package cannot remove an installed DocType or its saved data.',
          );
        }
        try {
          await _database.transaction(
            (transaction) => _validateDependentsForVersion(
              transaction,
              bundle.moduleId,
              bundle.version,
            ),
          );
        } on Object catch (error) {
          blockers.add(error.toString());
        }
        for (final metadata in bundle.docTypeJson) {
          try {
            final preview = await previewDocTypeUpgrade(metadata);
            schemaChanges[metadata['name'] as String] = preview;
            blockers.addAll(preview.blockingReasons);
            if (preview.currentVersion case final currentVersion?
                when preview.nextVersion > currentVersion) {
              final definition = DocTypeDefinition.fromJson(metadata);
              _migrationPath(
                definition,
                fromVersion: currentVersion,
                toVersion: preview.nextVersion,
              );
              await _validateMigrationHistory(
                _database,
                definition: definition,
                installedVersion: currentVersion,
                targetVersion: preview.nextVersion,
              );
            }
          } on Object catch (error) {
            blockers.add(error.toString());
          }
        }
        final inactiveDependencies = dependencies.activationOrder
            .where((id) => id != bundle.moduleId)
            .toList(growable: false);
        if (inactiveDependencies.isNotEmpty) {
          blockers.add(
            'DEPENDENCY_NOT_ACTIVE: Activate dependencies first: ${inactiveDependencies.join(', ')}.',
          );
        }
      }
    }
    blockers.addAll(
      dependencies.issues.map((issue) => '${issue.code}: ${issue.message}'),
    );
    return LocalPackageUpdatePreview(
      moduleId: bundle.moduleId,
      installedVersion: extension?.version,
      packageVersion: bundle.version,
      dependencies: dependencies,
      schemaChanges: Map.unmodifiable(schemaChanges),
      blockingReasons: List.unmodifiable(blockers),
    );
  }

  /// Revalidates package integrity at the persistence boundary, then installs
  /// atomically as a draft. Activation remains an explicit separate action.
  /// Captures the current draft as an immutable local semantic-version release.
  /// Releasing only records declarative metadata; it never activates the app.
  Future<LocalExtensionRelease> releaseExtensionVersion(String moduleId) async {
    _ensureOpen();
    await _requireLocalPermission('platform.extensions.manage');
    return _withLocalDatabaseWriteQueue(_transactions.writeQueueKey, () async {
      final extension = await getExtension(moduleId);
      if (extension == null) {
        throw const ExtensionStoreException(
          'UNKNOWN_MODULE',
          'Create the extension before releasing a version.',
        );
      }
      if (extension.state != ExtensionState.draft) {
        throw const ExtensionStoreException(
          'RELEASE_REQUIRES_DRAFT',
          'Disable the extension before capturing an editable draft release.',
        );
      }
      final bundle = await exportBundle(moduleId);
      final snapshot = bundle.toJson();
      final snapshotJson = canonicalJson(snapshot);
      final digest = sha256.convert(utf8.encode(snapshotJson)).toString();
      final now = _now();
      return _database.transaction((transaction) async {
        await _identity.requireLocalPermissionWithin(
          transaction,
          'platform.extensions.manage',
        );
        final sameVersionRows = await transaction.query(
          _extensionVersionsTable,
          where: 'module_id = ? AND version = ?',
          whereArgs: [moduleId, bundle.version],
          limit: 1,
        );
        if (sameVersionRows.isNotEmpty) {
          final previous = _localExtensionReleaseFromRow(
            sameVersionRows.single,
          );
          if (previous.contentSha256 == digest) return previous;
          throw const ExtensionStoreException(
            'RELEASE_VERSION_IMMUTABLE',
            'This semantic version already identifies different content.',
          );
        }
        final historyRows = await transaction.query(
          _extensionVersionsTable,
          columns: ['version'],
          where: 'module_id = ?',
          whereArgs: [moduleId],
        );
        for (final row in historyRows) {
          if (compareSemver(bundle.version, row['version']! as String) <= 0) {
            throw const ExtensionStoreException(
              'VERSION_DOWNGRADE',
              'A new local release must have a higher semantic version.',
            );
          }
        }
        await transaction.insert(_extensionVersionsTable, {
          'module_id': moduleId,
          'version': bundle.version,
          'content_sha256': digest,
          'snapshot_json': snapshotJson,
          'released_at_utc': now,
        });
        return LocalExtensionRelease(
          moduleId: moduleId,
          version: bundle.version,
          contentSha256: digest,
          snapshotJson: immutableJson(snapshot) as Map<String, dynamic>,
          releasedAtUtc: DateTime.parse(now),
        );
      });
    });
  }

  /// Returns validated local releases in semantic version order.
  Future<List<LocalExtensionRelease>> listExtensionVersions(
    String moduleId,
  ) async {
    _ensureOpen();
    await _requireLocalPermission('platform.extensions.read');
    final rows = await _database.query(
      _extensionVersionsTable,
      where: 'module_id = ?',
      whereArgs: [moduleId],
    );
    final releases = rows.map(_localExtensionReleaseFromRow).toList()
      ..sort((left, right) => compareSemver(left.version, right.version));
    return List.unmodifiable(releases);
  }

  /// Looks up one release by its stable module ID and semantic version.
  Future<LocalExtensionRelease?> getExtensionVersion(
    String moduleId,
    String version,
  ) async {
    _ensureOpen();
    await _requireLocalPermission('platform.extensions.read');
    semverParts(version);
    final rows = await _database.query(
      _extensionVersionsTable,
      where: 'module_id = ? AND version = ?',
      whereArgs: [moduleId, version],
      limit: 1,
    );
    return rows.isEmpty ? null : _localExtensionReleaseFromRow(rows.single);
  }

  Future<LocalExtensionUpdateRecoveryPoint?> getLatestUpdateRecoveryPoint(
    String moduleId,
  ) => _lifecycle.getLatestUpdateRecoveryPoint(moduleId);

  /// Checks whether the installed state still matches the exact post-update
  /// baseline retained with the recovery point. Any subsequent writes make
  /// destructive rollback unsafe until the current data is separately backed
  /// up and reconciled.
  Future<LocalExtensionRollbackPreview> previewLocalExtensionRollback(
    String moduleId, {
    String? recoveryId,
  }) => _lifecycle.previewLocalExtensionRollback(
    moduleId,
    recoveryId: recoveryId,
  );

  /// Restores the exact pre-update package, schemas and local records in one
  /// transaction. The recovery point is revalidated and post-update writes
  /// cause a fail-closed refusal; metadata replacement alone is never used.
  Future<LocalDependencyPreview> previewDependencyActivation(
    String moduleId, {
    Map<String, String>? dependencies,
  }) async {
    _ensureOpen();
    await _requireLocalPermission('platform.extensions.read');
    final rows = await _database.query(
      _extensionsTable,
      columns: const [
        'module_id',
        'version',
        'state',
        'installation_state',
        'dependencies_json',
      ],
      orderBy: 'module_id ASC',
    );
    final installed = <String, Map<String, Object?>>{
      for (final row in rows) row['module_id']! as String: row,
    };
    if (dependencies == null && !installed.containsKey(moduleId)) {
      throw const ExtensionStoreException(
        'UNKNOWN_MODULE',
        'Create or import the application before previewing its dependencies.',
      );
    }

    final issues = <LocalDependencyIssue>[];
    void addIssue(
      String code,
      String dependencyId,
      String message,
      List<String> path,
    ) {
      if (issues.any(
        (issue) =>
            issue.code == code &&
            issue.moduleId == dependencyId &&
            issue.path.join('\u0000') == path.join('\u0000'),
      )) {
        return;
      }
      issues.add(
        LocalDependencyIssue(
          code: code,
          moduleId: dependencyId,
          message: message,
          path: List.unmodifiable(path),
        ),
      );
    }

    Map<String, String> candidateDependencies = {};
    if (dependencies != null) {
      if (dependencies.length > 32) {
        addIssue(
          'TOO_MANY_DEPENDENCIES',
          moduleId,
          'An application may declare at most 32 dependencies.',
          [moduleId],
        );
      }
      final orderedDependencies = dependencies.entries.toList()
        ..sort((left, right) => left.key.compareTo(right.key));
      for (final entry in orderedDependencies) {
        if (!isValidModuleId(entry.key) || isReservedModuleId(entry.key)) {
          addIssue(
            'INVALID_DEPENDENCY_ID',
            entry.key,
            'Dependency IDs must use a non-reserved lowercase namespace.',
            [moduleId, entry.key],
          );
          continue;
        }
        if (entry.key == moduleId) {
          addIssue(
            'INVALID_DEPENDENCY',
            entry.key,
            'An application cannot depend on itself.',
            [moduleId, entry.key],
          );
          continue;
        }
        try {
          semverParts(entry.value);
        } on ContractError {
          addIssue(
            'INVALID_DEPENDENCY_VERSION',
            entry.key,
            'Use a compatible minimum version in major.minor.patch form.',
            [moduleId, entry.key],
          );
          continue;
        }
        candidateDependencies[entry.key] = entry.value;
      }
    } else {
      try {
        candidateDependencies = decodeLocalDependencies(
          installed[moduleId]!['dependencies_json']! as String,
        );
      } on Object {
        addIssue(
          'INVALID_DEPENDENCY_METADATA',
          moduleId,
          'Stored dependency metadata is invalid and needs repair.',
          [moduleId],
        );
      }
    }

    final graph = <String, Map<String, String>>{};
    for (final row in rows) {
      final id = row['module_id']! as String;
      try {
        graph[id] = decodeLocalDependencies(
          row['dependencies_json']! as String,
        );
      } on Object {
        addIssue(
          'INVALID_DEPENDENCY_METADATA',
          id,
          'Stored dependency metadata is invalid and needs repair.',
          [moduleId, id],
        );
        graph[id] = const {};
      }
    }
    graph[moduleId] = candidateDependencies;

    final visiting = <String>[];
    final visited = <String>{};
    final activationOrder = <String>[];
    void visit(String current) {
      if (visiting.contains(current)) {
        final cycleStart = visiting.indexOf(current);
        final cycle = [...visiting.skip(cycleStart), current];
        addIssue(
          'DEPENDENCY_CYCLE',
          current,
          'Dependency cycle: ${cycle.join(' → ')}.',
          cycle,
        );
        return;
      }
      if (!visited.add(current)) return;
      visiting.add(current);
      final dependencies = graph[current] ?? const <String, String>{};
      final orderedDependencies = dependencies.entries.toList()
        ..sort((left, right) => left.key.compareTo(right.key));
      for (final entry in orderedDependencies) {
        final dependency = installed[entry.key];
        if (dependency == null) {
          addIssue(
            'MISSING_DEPENDENCY',
            entry.key,
            'Install ${entry.key} on this device before activating $moduleId.',
            [...visiting, entry.key],
          );
          continue;
        }
        if (dependency['installation_state'] == 'UNINSTALLED') {
          addIssue(
            'DEPENDENCY_NOT_INSTALLED',
            entry.key,
            'Reinstall ${entry.key} on this device before activating $moduleId.',
            [...visiting, entry.key],
          );
          continue;
        }
        var compatible = false;
        try {
          compatible = localVersionSatisfies(
            dependency['version']! as String,
            entry.value,
          );
        } on Object {
          addIssue(
            'INVALID_DEPENDENCY_VERSION',
            entry.key,
            'The version requirement for ${entry.key} is invalid.',
            [...visiting, entry.key],
          );
        }
        if (!compatible) {
          addIssue(
            'INCOMPATIBLE_DEPENDENCY',
            entry.key,
            '${entry.key} ${dependency['version']} does not satisfy the compatible minimum ${entry.value}.',
            [...visiting, entry.key],
          );
        }
        visit(entry.key);
      }
      visiting.removeLast();
      final currentRow = installed[current];
      if (current != moduleId &&
          currentRow?['state'] != ExtensionState.active.databaseValue) {
        activationOrder.add(current);
      }
    }

    if (!isValidModuleId(moduleId) || isReservedModuleId(moduleId)) {
      addIssue(
        'INVALID_MODULE_ID',
        moduleId,
        'Application IDs must use a non-reserved lowercase namespace.',
        [moduleId],
      );
    }
    visit(moduleId);
    final root = installed[moduleId];
    if (root == null || root['state'] != ExtensionState.active.databaseValue) {
      activationOrder.add(moduleId);
    }
    return LocalDependencyPreview(
      rootModuleId: moduleId,
      activationOrder: issues.isEmpty
          ? List.unmodifiable(activationOrder)
          : const [],
      issues: List.unmodifiable(issues),
    );
  }

  /// Installs or upgrades a metadata-only package atomically.
  /// Executable content is rejected by ExtensionBundle before this method can
  /// be called. A new package remains a local draft; an existing disabled
  /// package is migrated and reactivated in the same transaction.
  List<Map<String, dynamic>> _customFieldsFromStorage(
    Object? value, {
    required String moduleId,
    required String docTypeName,
  }) => _schema.customFieldsFromStorage(
    value,
    moduleId: moduleId,
    docTypeName: docTypeName,
  );

  Map<String, dynamic> _effectiveDocTypeMetadata(
    Map<String, dynamic> baseMetadata,
    List<Map<String, dynamic>> customFields,
  ) => _schema.effectiveDocTypeMetadata(baseMetadata, customFields);

  Future<({LocalExtension extension, List<DocTypeDefinition> definitions})>
  _loadExtensionDefinitionSnapshot(
    Transaction transaction,
    String moduleId,
  ) async {
    final extensionRows = await transaction.query(
      _extensionsTable,
      where: 'module_id = ?',
      whereArgs: [moduleId],
      limit: 1,
    );
    if (extensionRows.isEmpty) {
      throw const ExtensionStoreException(
        'UNKNOWN_MODULE',
        'Create the extension before adding a report or print format.',
      );
    }
    final docTypeRows = await transaction.query(
      _docTypesTable,
      columns: const ['doctype_name', 'metadata_json', _customFieldsJsonColumn],
      where: 'module_id = ?',
      whereArgs: [moduleId],
    );
    return (
      extension: LocalExtension.fromRow(extensionRows.single),
      definitions: docTypeRows
          .map((row) {
            final docTypeName = row['doctype_name']! as String;
            final customFields = _customFieldsFromStorage(
              row[_customFieldsJsonColumn],
              moduleId: moduleId,
              docTypeName: docTypeName,
            );
            return DocTypeDefinition.fromJson(
              _effectiveDocTypeMetadata(
                _decodeMap(row['metadata_json']),
                customFields,
              ),
            );
          })
          .toList(growable: false),
    );
  }

  /// Saves one data-only report definition in the local extension draft.
  /// The definition is exported with the ordinary package and gains no Host
  /// authority until that package is reviewed and approved.
  Future<void> saveReportDefinition({
    required String moduleId,
    required Map<String, dynamic> metadata,
  }) async {
    _ensureOpen();
    await _requireLocalPermission('platform.extensions.manage');
    await _runLocalWriteTransaction((transaction) async {
      await _identity.requireLocalPermissionWithin(
        transaction,
        'platform.extensions.manage',
      );
      await _identity.requireLocalPermissionWithin(
        transaction,
        'platform.records.read',
      );
      final snapshot = await _loadExtensionDefinitionSnapshot(
        transaction,
        moduleId,
      );
      final report = ReportDefinition.fromJson(
        metadata,
        moduleId: moduleId,
        docTypes: snapshot.definitions,
      );
      final reports = snapshot.extension.reportDefinitions
          .map((item) => Map<String, dynamic>.from(item))
          .toList();
      final existing = reports.indexWhere((item) => item['id'] == report.id);
      if (existing < 0 &&
          reports.length >= ReportDefinition.maxReportsPerBundle) {
        throw const ExtensionStoreException(
          'TOO_MANY_REPORTS',
          'An extension may define at most 32 reports.',
        );
      }
      if (existing < 0) {
        reports.add(report.toJson());
      } else {
        if (canonicalJson(reports[existing]) ==
            canonicalJson(report.toJson())) {
          return;
        }
        reports[existing] = report.toJson();
      }
      await transaction.update(
        _extensionsTable,
        {
          'reports_json': canonicalJson(reports),
          'version': _nextPatch(snapshot.extension.version),
          'updated_at_utc': _now(),
        },
        where: 'module_id = ?',
        whereArgs: [moduleId],
      );
    });
  }

  // Draft authoring only: no record projection and no active-schema fallback.
  // Only the authenticated owner may bind ordinary, unprotected fields from
  // draft metadata. Runtime preview still requires the active record/schema
  // and its full policy projection.
  Future<Set<String>> _newDraftPrintFieldsWithin(
    Transaction transaction,
    ({LocalExtension extension, List<DocTypeDefinition> definitions}) snapshot,
    String docTypeName,
  ) async {
    if (!enforceLocalIdentity ||
        snapshot.extension.state != ExtensionState.draft) {
      throw const ExtensionStoreException(
        'LOCAL_PERMISSION_DENIED',
        'Draft print authoring is unavailable.',
      );
    }
    final session = _identity.authenticatedLocalSession;
    await _identity.requireLocalPermissionWithin(
      transaction,
      'platform.extensions.manage',
    );
    await _identity.requireLocalPermissionWithin(
      transaction,
      'platform.records.read',
    );
    await _identity.requireLocalOwnerAuthorityWithin(transaction);
    final matches = snapshot.definitions.where(
      (item) => item.name == docTypeName,
    );
    if (matches.length != 1 || !matches.single.operations.contains('read')) {
      return const <String>{};
    }
    final paths = <String>{};
    void collect(List<FieldDefinition> fields, String prefix) {
      for (final field in fields) {
        if (field.readPermission != null) continue;
        final path = prefix.isEmpty ? field.name : '$prefix.${field.name}';
        paths.add(path);
        if (field.childDocType case final child?) {
          collect(child.fields, path);
        }
      }
    }

    collect(matches.single.fields, '');
    if (session == null ||
        !identical(session, _identity.authenticatedLocalSession)) {
      throw const ExtensionStoreException(
        'LOCAL_AUTH_REQUIRED',
        'The current local identity changed.',
      );
    }
    return Set.unmodifiable(paths);
  }

  /// Saves a bounded data-only print format in an ordinary extension draft.
  Future<void> savePrintFormatDefinition({
    required String moduleId,
    required Map<String, dynamic> metadata,
  }) async {
    _ensureOpen();
    await _requireLocalPermission('platform.extensions.manage');
    await _runLocalWriteTransaction((transaction) async {
      await _identity.requireLocalPermissionWithin(
        transaction,
        'platform.extensions.manage',
      );
      final snapshot = await _loadExtensionDefinitionSnapshot(
        transaction,
        moduleId,
      );
      final format = PrintFormatDefinition.fromJson(
        metadata,
        moduleId: moduleId,
        docTypes: snapshot.definitions,
      );
      // Recheck every binding in the same write transaction. Draft metadata
      // authoring is owner-only and never reads records.
      final draftFields = snapshot.extension.state == ExtensionState.draft
          ? await _newDraftPrintFieldsWithin(
              transaction,
              snapshot,
              format.docType,
            )
          : null;
      for (final block in format.blocks) {
        final paths = <String>{
          if (block.field != null) block.field!,
          if (block.type == 'table' && block.field != null)
            for (final column in block.columns) '${block.field}.$column',
        };
        for (final path in paths) {
          final allowed = draftFields != null
              ? draftFields.contains(path)
              : await _recordFieldPermissions.allowsFieldWithin(
                  transaction,
                  moduleId: moduleId,
                  docTypeName: format.docType,
                  fieldPath: path,
                  operation: 'read',
                );
          if (!allowed) {
            throw const ExtensionStoreException(
              'LOCAL_PERMISSION_DENIED',
              'The current identity cannot publish a restricted print field.',
            );
          }
        }
      }
      final formats = snapshot.extension.printFormatDefinitions
          .map((item) => Map<String, dynamic>.from(item))
          .toList();
      final existing = formats.indexWhere((item) => item['id'] == format.id);
      if (existing < 0 &&
          formats.length >= PrintFormatDefinition.maxFormatsPerBundle) {
        throw const ExtensionStoreException(
          'TOO_MANY_PRINT_FORMATS',
          'An extension may define at most 32 print formats.',
        );
      }
      if (existing >= 0 &&
          canonicalJson(formats[existing]) == canonicalJson(format.toJson())) {
        return;
      }
      if (existing < 0) {
        formats.add(format.toJson());
      } else {
        formats[existing] = format.toJson();
      }
      await transaction.update(
        _extensionsTable,
        {
          'print_formats_json': canonicalJson(formats),
          'version': _nextPatch(snapshot.extension.version),
          'updated_at_utc': _now(),
        },
        where: 'module_id = ?',
        whereArgs: [moduleId],
      );
    });
  }

  /// Publishes the bounded reusable catalog with the same package snapshot
  /// consumed by installation, import, export and compatibility rechecks.
  Future<void> savePrintTemplateCatalog({
    required String moduleId,
    required PrintTemplateCatalog catalog,
  }) async {
    _ensureOpen();
    final session = _identity.authenticatedLocalSession;
    if (session == null) {
      throw const ExtensionStoreException(
        'LOCAL_AUTH_REQUIRED',
        'Sign in to manage print templates.',
      );
    }
    await _identity.requireLocalPermission('platform.extensions.manage');
    if (!identical(session, _identity.authenticatedLocalSession)) {
      throw const ExtensionStoreException(
        'LOCAL_AUTH_REQUIRED',
        'The print-template session changed.',
      );
    }
    await _runLocalWriteTransaction((transaction) async {
      if (!identical(session, _identity.authenticatedLocalSession)) {
        throw const ExtensionStoreException(
          'LOCAL_AUTH_REQUIRED',
          'The print-template session changed.',
        );
      }
      await _identity.requireLocalPermissionWithin(
        transaction,
        'platform.extensions.manage',
      );
      final extensionRows = await transaction.query(
        _extensionsTable,
        where: 'module_id = ?',
        whereArgs: [moduleId],
        limit: 1,
      );
      if (extensionRows.isEmpty) {
        throw const ExtensionStoreException(
          'UNKNOWN_MODULE',
          'The local module is unavailable.',
        );
      }
      final extension = LocalExtension.fromRow(extensionRows.single);
      if (extension.state != ExtensionState.draft) {
        throw const ExtensionStoreException(
          'PRINT_TEMPLATE_RELEASE_IMMUTABLE',
          'Disable and reopen a package draft before changing its templates.',
        );
      }
      final current = await _exportBundleWithin(transaction, moduleId);
      final source = Map<String, dynamic>.from(current.toJson());
      final manifest = Map<String, dynamic>.from(source['manifest']! as Map);
      var nextVersion = _nextPatch(current.version);
      final releasedVersions = await transaction.query(
        _extensionVersionsTable,
        columns: const ['version'],
        where: 'module_id = ?',
        whereArgs: [moduleId],
      );
      for (
        var attempts = 0;
        releasedVersions.any(
          (row) => compareSemver(nextVersion, row['version']! as String) <= 0,
        );
        attempts++
      ) {
        if (attempts == 63) {
          throw const ExtensionStoreException(
            'PRINT_TEMPLATE_VERSION_UNAVAILABLE',
            'A new immutable package version is required.',
          );
        }
        nextVersion = _nextPatch(nextVersion);
      }
      manifest['version'] = nextVersion;
      source['manifest'] = manifest;
      source['printTemplateCatalog'] = catalog.toJson();
      final updated = ExtensionBundle.fromJson(
        source,
        allowSensitiveDocTypes: true,
      );
      for (final template in catalog.templates) {
        if (template.moduleId != moduleId) {
          throw const ExtensionStoreException(
            'INVALID_PRINT_TEMPLATE_CATALOG',
            'A template belongs to another module.',
          );
        }
        for (final block in template.layout.blocks) {
          final paths = <String>{
            if (block.field != null) block.field!,
            if (block.type == 'table' && block.field != null)
              for (final column in block.columns) '${block.field}.$column',
          };
          for (final path in paths) {
            if (!await _recordFieldPermissions.allowsFieldWithin(
              transaction,
              moduleId: moduleId,
              docTypeName: template.layout.docType,
              fieldPath: path,
              operation: 'read',
            )) {
              throw const ExtensionStoreException(
                'LOCAL_PERMISSION_DENIED',
                'The current identity cannot publish a restricted template field.',
              );
            }
          }
        }
      }
      final changed = await transaction.update(
        _extensionsTable,
        {
          'version': updated.version,
          'installed_bundle_json': canonicalJson(updated.toJson()),
          'updated_at_utc': _now(),
        },
        where: 'module_id = ?',
        whereArgs: [moduleId],
      );
      if (changed != 1) {
        throw const ExtensionStoreException(
          'UNKNOWN_MODULE',
          'The local module is unavailable.',
        );
      }
      await transaction.insert(_printTemplateCatalogsTable, {
        'module_id': moduleId,
        'catalog_json': canonicalJson(catalog.toJson()),
        'updated_at_utc': _now(),
      }, conflictAlgorithm: ConflictAlgorithm.replace);
      if (!identical(session, _identity.authenticatedLocalSession)) {
        throw const ExtensionStoreException(
          'LOCAL_AUTH_REQUIRED',
          'The print-template session changed.',
        );
      }
    });
  }

  Future<void> saveDocType(Map<String, dynamic> metadata) =>
      _schemaOperations.saveDocType(metadata);

  Future<void> activate(String moduleId) => _lifecycle.activate(moduleId);

  Future<void> remove(String moduleId) async {
    _ensureOpen();
    await _requireLocalPermission('platform.extensions.manage');
    await _runLocalWriteTransaction((transaction) async {
      await _identity.requireLocalPermissionWithin(
        transaction,
        'platform.extensions.manage',
      );
      await _ensureNoDependents(transaction, moduleId);
      final count = await _countRecords(transaction, moduleId);
      if (count != 0) {
        throw const ExtensionStoreException(
          'DATA_PRESERVED',
          'This extension has local records. Disable it to preserve its data; export and review the records before removal.',
        );
      }
      final deleted = await transaction.delete(
        _extensionsTable,
        where: 'module_id = ?',
        whereArgs: [moduleId],
      );
      if (deleted == 0) throw StateError('Unknown extension: $moduleId');
      await revokeExtensionActionGrantsForRemovalWithin(transaction, moduleId);
    });
  }

  Future<LocalExtensionRemovalImpact> previewExtensionRemoval(
    String moduleId,
  ) async {
    _ensureOpen();
    await _requireLocalPermission('platform.extensions.manage');
    return _database.transaction((transaction) async {
      final rows = await transaction.query(
        _extensionsTable,
        where: 'module_id = ?',
        whereArgs: [moduleId],
        limit: 1,
      );
      if (rows.isEmpty) throw StateError('Unknown extension: $moduleId');
      final extension = LocalExtension.fromRow(rows.single);
      final all = await transaction.query(
        _extensionsTable,
        columns: const ['module_id', 'dependencies_json'],
      );
      final dependents =
          all
              .where(
                (row) => decodeLocalDependencies(
                  row['dependencies_json']! as String,
                ).containsKey(moduleId),
              )
              .map((row) => row['module_id']! as String)
              .toList()
            ..sort();
      Future<int> count(String table) async =>
          (await transaction.rawQuery(
                'SELECT COUNT(*) FROM $table WHERE module_id = ?',
                [moduleId],
              )).single.values.single
              as int;
      return LocalExtensionRemovalImpact(
        moduleId: moduleId,
        version: extension.version,
        state: extension.state,
        recordCount: await _countRecords(transaction, moduleId),
        schemaHistoryCount: await count(_schemaMigrationHistoryTable),
        recoveryPointCount: await count(_updateRecoveryTable),
        releasedVersionCount: await count(_extensionVersionsTable),
        dependentModuleIds: List.unmodifiable(dependents),
      );
    });
  }

  /// Destructively purges business records only after an explicit confirmation.
  /// The caller must first create and verify a complete workspace archive.
  Future<int> purgeExtensionRecords(
    String moduleId, {
    required bool confirmed,
    required Directory verifiedArchive,
  }) async {
    _ensureOpen();
    await _identity.requireLocalOwnerAuthority();
    await _requireLocalPermission('platform.extensions.manage');
    if (!confirmed) {
      throw const ExtensionStoreException(
        'PURGE_CONFIRMATION_REQUIRED',
        'Explicit confirmation is required to purge local application records.',
      );
    }
    // A caller supplied count or confirmation is not proof of protection.
    // Validate the archive manifest and compare the actual backed-up record
    // rows with the live rows before entering the destructive transaction.
    await LocalWorkspaceBackupService(
      factory: _factory,
    ).verify(verifiedArchive);
    final archivedDatabase = await _factory.openDatabase(
      p.join(verifiedArchive.path, 'data', 'ventio_extensions.sqlite3'),
      options: OpenDatabaseOptions(readOnly: true, singleInstance: false),
    );
    late final List<Map<String, Object?>> archivedRecords;
    try {
      archivedRecords = await archivedDatabase.query(
        _recordsTable,
        where: 'module_id = ?',
        whereArgs: [moduleId],
        orderBy: 'record_id',
      );
    } finally {
      await archivedDatabase.close();
    }
    return _runLocalWriteTransaction((transaction) async {
      await _identity.requireLocalPermissionWithin(
        transaction,
        'platform.extensions.manage',
      );
      await LocalWorkspaceBackupService(
        factory: _factory,
      ).verify(verifiedArchive);
      final rows = await transaction.query(
        _extensionsTable,
        columns: const ['state'],
        where: 'module_id = ?',
        whereArgs: [moduleId],
        limit: 1,
      );
      if (rows.isEmpty) throw StateError('Unknown extension: $moduleId');
      if (rows.single['state'] == ExtensionState.active.databaseValue) {
        throw const ExtensionStoreException(
          'DISABLE_BEFORE_PURGE',
          'Disable the application before purging its local records.',
        );
      }
      await _ensureNoDependents(transaction, moduleId);
      final liveRecords = await transaction.query(
        _recordsTable,
        where: 'module_id = ?',
        whereArgs: [moduleId],
        orderBy: 'record_id',
      );
      final count = liveRecords.length;
      if (canonicalJson(liveRecords) != canonicalJson(archivedRecords)) {
        throw const ExtensionStoreException(
          'REMOVAL_IMPACT_CHANGED',
          'Application record content differs from the verified archive.',
        );
      }
      await transaction.delete(
        _recordsTable,
        where: 'module_id = ?',
        whereArgs: [moduleId],
      );
      return count;
    });
  }

  /// Resolve declared defaults for a new generated form without persisting them.
  Future<void> markRecordPending({
    required String recordId,
    required RecordScope scope,
    required String commandId,
    String operation = 'update',
  }) async {
    _ensureOpen();
    _requireHostOperationsEnabled();
    scope.validate();
    if (commandId.isEmpty || commandId.length > 80) {
      throw ArgumentError.value(commandId, 'commandId');
    }
    if (operation != 'create' &&
        operation != 'update' &&
        operation != 'delete') {
      throw ArgumentError.value(operation, 'operation');
    }
    final changed = await _database.update(
      _recordsTable,
      {
        'pending_command_id': commandId,
        'authority_state': 'PENDING',
        if (operation == 'delete') 'is_deleted': 1,
      },
      where: '''record_id = ? AND organization_id = ? AND company_id = ?
        AND branch_id = ? AND (pending_command_id IS NULL OR pending_command_id = ?)''',
      whereArgs: [
        recordId,
        scope.organizationId,
        scope.companyId,
        scope.branchId,
        commandId,
      ],
    );
    if (changed != 1) {
      throw const ExtensionStoreException(
        'RECORD_SYNC_STATE_CHANGED',
        'The local record changed before its pending Host command was recorded.',
      );
    }
  }

  /// Persists the offline copy for a governed Amend command and marks its
  /// cancelled source pending in the same SQLite transaction. The copy uses
  /// the command ID as its provisional record ID, matching the Host receipt.
  Future<LocalExtensionRecord> createAmendmentDraft({
    required String moduleId,
    required String docTypeName,
    required String sourceRecordId,
    required RecordScope scope,
    required int expectedSourceRevision,
    required String commandId,
    required String linkField,
  }) async {
    _ensureOpen();
    _requireHostOperationsEnabled();
    scope.validate();
    if (expectedSourceRevision < 1 ||
        commandId.isEmpty ||
        commandId.length > 80) {
      throw ArgumentError('Amendment revision and command ID are required.');
    }
    return _runLocalWriteTransaction((transaction) async {
      final definition = DocTypeDefinition.fromJson(
        await _schemaReads.loadActiveDocType(
          transaction,
          moduleId,
          docTypeName,
        ),
      );
      _requireOperation(definition, 'create');
      final link = definition.fields.where((field) => field.name == linkField);
      if (link.length != 1 ||
          link.single.type != 'reference' ||
          link.single.referenceTo != docTypeName ||
          !link.single.readOnly ||
          link.single.required) {
        throw const ExtensionStoreException(
          'INVALID_AMENDMENT_FIELD',
          'Amendment requires an optional read-only self-reference field.',
        );
      }
      final sourceRows = await transaction.query(
        _recordsTable,
        where: '''record_id = ? AND module_id = ? AND doctype_name = ?
          AND organization_id = ? AND company_id = ? AND branch_id = ?
          AND is_deleted = 0''',
        whereArgs: [
          sourceRecordId,
          moduleId,
          docTypeName,
          scope.organizationId,
          scope.companyId,
          scope.branchId,
        ],
        limit: 1,
      );
      if (sourceRows.isEmpty) {
        throw const ExtensionStoreException(
          'AMENDMENT_SOURCE_UNAVAILABLE',
          'The cancelled source is not available in this scope.',
        );
      }
      final source = _recordData.decodeRecordRow(sourceRows.single);
      if (source.hostRevision != expectedSourceRevision ||
          source.documentStatus != 2) {
        throw const ExtensionStoreException(
          'AMENDMENT_SOURCE_CHANGED',
          'Amend requires the current Host-accepted cancelled revision.',
        );
      }

      final existingCopy = await transaction.query(
        _recordsTable,
        where: '''record_id = ? AND module_id = ? AND doctype_name = ?
          AND organization_id = ? AND company_id = ? AND branch_id = ?''',
        whereArgs: [
          commandId,
          moduleId,
          docTypeName,
          scope.organizationId,
          scope.companyId,
          scope.branchId,
        ],
        limit: 1,
      );
      if (existingCopy.isNotEmpty) {
        final copy = _recordData.decodeRecordRow(existingCopy.single);
        final linkMatches = copy.values[linkField] == sourceRecordId;
        final commandMatches = copy.pendingCommandId == commandId;
        final terminalState = {
          'HOST_ACCEPTED',
          'REJECTED',
          'CONFLICT',
        }.contains(copy.authorityState);
        final followUpCommandPending =
            copy.authorityState == 'PENDING' && copy.pendingCommandId != null;
        if (!linkMatches ||
            (!commandMatches && !terminalState && !followUpCommandPending)) {
          throw ExtensionStoreException(
            'AMENDMENT_COPY_MISMATCH',
            'The provisional amendment copy no longer matches its link or '
                'pending command (linkMatches=$linkMatches, '
                'commandMatches=$commandMatches, '
                'authorityState=${copy.authorityState}).',
          );
        }
        return copy;
      }

      final candidateRows = await transaction.query(
        _recordsTable,
        where: '''module_id = ? AND doctype_name = ? AND organization_id = ?
          AND company_id = ? AND branch_id = ? AND is_deleted = 0''',
        whereArgs: [
          moduleId,
          docTypeName,
          scope.organizationId,
          scope.companyId,
          scope.branchId,
        ],
      );
      for (final row in candidateRows) {
        if (row['document_status'] == 2) continue;
        final data = jsonDecode(row['data_json']! as String);
        if (data is Map && data[linkField] == sourceRecordId) {
          throw const ExtensionStoreException(
            'AMENDMENT_ALREADY_ACTIVE',
            'An active local amendment already exists for this source.',
          );
        }
      }
      if ((source.pendingCommandId != null &&
              source.pendingCommandId != commandId) ||
          (source.authorityState != 'HOST_ACCEPTED' &&
              !(source.authorityState == 'PENDING' &&
                  source.pendingCommandId == commandId) &&
              !(source.pendingCommandId == null &&
                  {'REJECTED', 'CONFLICT'}.contains(source.authorityState)))) {
        throw const ExtensionStoreException(
          'RECORD_COMMAND_PENDING',
          'Resolve the source record command before amending it.',
        );
      }

      final namingSeries = definition.namingSeries;
      final amendedValues = Map<String, dynamic>.of(source.values)
        ..remove(namingSeries?.field)
        ..[linkField] = sourceRecordId;
      final storedValues = definition.applyDefaults(
        amendedValues,
        now: _clock(),
      );
      if (namingSeries != null) {
        storedValues[namingSeries.field] = namingSeries.provisionalName(
          commandId,
        );
      }
      _validatePayload(definition, storedValues);
      await _validateReferences(transaction, definition, storedValues, scope);
      if (source.readableFields case final readMask?) {
        storedValues.removeWhere(
          (field, _) => field != linkField && !readMask.contains(field),
        );
      }
      final now = _now();
      await transaction.insert(_recordsTable, {
        'record_id': commandId,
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
        'pending_command_id': commandId,
        'authority_state': 'PENDING',
        'readable_fields_json': source.readableFields == null
            ? null
            : canonicalJson(source.readableFields!.toList()..sort()),
        'writable_fields_json': source.writableFields == null
            ? null
            : canonicalJson(source.writableFields!.toList()..sort()),
        'creatable_fields_json': source.creatableFields == null
            ? null
            : canonicalJson(source.creatableFields!.toList()..sort()),
        'created_at_utc': now,
        'updated_at_utc': now,
      }, conflictAlgorithm: ConflictAlgorithm.abort);
      final changed = await transaction.update(
        _recordsTable,
        {'pending_command_id': commandId, 'authority_state': 'PENDING'},
        where: '''record_id = ? AND organization_id = ? AND company_id = ?
          AND branch_id = ? AND revision = ?
          AND (pending_command_id IS NULL OR pending_command_id = ?)''',
        whereArgs: [
          sourceRecordId,
          scope.organizationId,
          scope.companyId,
          scope.branchId,
          source.revision,
          commandId,
        ],
      );
      if (changed != 1) {
        throw const ExtensionStoreException(
          'RECORD_SYNC_STATE_CHANGED',
          'The source changed while its amendment was being saved.',
        );
      }
      return LocalExtensionRecord(
        recordId: commandId,
        moduleId: moduleId,
        docTypeName: docTypeName,
        scope: scope,
        schemaVersion: definition.schemaVersion,
        revision: 1,
        values: Map.unmodifiable(storedValues),
        updatedAtUtc: DateTime.parse(now),
        pendingCommandId: commandId,
        authorityState: 'PENDING',
        readableFields: source.readableFields,
        writableFields: source.writableFields,
        creatableFields: source.creatableFields,
      );
    });
  }

  Future<void> deleteLocalRecord({
    required String moduleId,
    required String docTypeName,
    required String recordId,
    required RecordScope scope,
    int? expectedRevision,
  }) => _recordDeletion.deleteLocalRecord(
    moduleId: moduleId,
    docTypeName: docTypeName,
    recordId: recordId,
    scope: scope,
    expectedRevision: expectedRevision,
  );

  Future<void> applyHostReceipt({
    required String recordId,
    required RecordScope scope,
    required String commandId,
    required CommandReceipt receipt,
    String operation = 'update',
    int? documentStatus,
    Map<String, dynamic> valueUpdates = const {},
  }) async {
    _ensureOpen();
    _requireHostOperationsEnabled();
    scope.validate();
    if (receipt.commandId != commandId) {
      throw const FormatException('Host receipt command ID mismatch.');
    }
    if (documentStatus != null && (documentStatus < 0 || documentStatus > 2)) {
      throw const FormatException('Host document status is invalid.');
    }
    final rows = await _database.query(
      _recordsTable,
      where: '''record_id = ? AND organization_id = ? AND company_id = ?
        AND branch_id = ?''',
      whereArgs: [
        recordId,
        scope.organizationId,
        scope.companyId,
        scope.branchId,
      ],
      limit: 1,
    );
    if (rows.isEmpty) return;
    final current = _recordData.decodeRecordRow(rows.single);
    if (receipt.status == 'ACCEPTED') {
      final hostRevision = receipt.hostRevision;
      if (hostRevision == null || hostRevision < 1) {
        throw const FormatException('Accepted Host receipt has no revision.');
      }
      if (current.hostRevision != null &&
          hostRevision < current.hostRevision!) {
        return;
      }
      final hasNewerPending =
          current.pendingCommandId != null &&
          current.pendingCommandId != commandId;
      final authorizedUpdates = Map<String, dynamic>.of(valueUpdates)
        ..removeWhere(
          (field, _) =>
              current.readableFields != null &&
              !current.readableFields!.contains(field),
        );
      final mergedValues = Map<String, dynamic>.of(current.values)
        ..addAll(authorizedUpdates);
      await _database.update(
        _recordsTable,
        {
          'host_revision': hostRevision,
          if (!hasNewerPending) 'pending_command_id': null,
          'authority_state': hasNewerPending ? 'PENDING' : 'HOST_ACCEPTED',
          if (!hasNewerPending) 'is_deleted': operation == 'delete' ? 1 : 0,
          if (!hasNewerPending && documentStatus != null)
            'document_status': documentStatus,
          if (!hasNewerPending && authorizedUpdates.isNotEmpty)
            'data_json': canonicalJson(mergedValues),
        },
        where: '''record_id = ? AND organization_id = ? AND company_id = ?
          AND branch_id = ?''',
        whereArgs: [
          recordId,
          scope.organizationId,
          scope.companyId,
          scope.branchId,
        ],
      );
      return;
    }
    if (receipt.status != 'CONFLICT' && receipt.status != 'REJECTED') return;
    if (current.pendingCommandId != null &&
        current.pendingCommandId != commandId) {
      return;
    }
    final hostRevision = receipt.status == 'CONFLICT'
        ? receipt.currentRevision
        : null;
    await _database.update(
      _recordsTable,
      {
        'pending_command_id': null,
        'authority_state': receipt.status,
        'is_deleted': 0,
        'conflict_revision': null,
        'conflict_data_json': null,
        if (hostRevision != null && hostRevision > 0 && operation != 'amend')
          'host_revision': hostRevision,
      },
      where: '''record_id = ? AND organization_id = ? AND company_id = ?
        AND branch_id = ?''',
      whereArgs: [
        recordId,
        scope.organizationId,
        scope.companyId,
        scope.branchId,
      ],
    );
  }

  /// Applies a fresh Host field policy to every cached record in the exact
  /// local scope and removes values that this principal may no longer read.
  Future<void> applyHostFieldPermissions({
    required String moduleId,
    required String docTypeName,
    required RecordScope scope,
    required Iterable<String> readableFields,
    required Iterable<String> writableFields,
    required Iterable<String> creatableFields,
    HostConnectionProfile? profile,
  }) async {
    _ensureOpen();
    _requireHostOperationsEnabled();
    scope.validate();
    final readable = Set<String>.of(readableFields);
    final writable = Set<String>.of(writableFields);
    final creatable = Set<String>.of(creatableFields);
    await _runLocalWriteTransaction((transaction) async {
      final definition = DocTypeDefinition.fromJson(
        await _schemaReads.loadActiveDocType(
          transaction,
          moduleId,
          docTypeName,
        ),
      );
      final knownFields = definition.fields.map((field) => field.name).toSet();
      if (!knownFields.containsAll(readable) ||
          !knownFields.containsAll(writable) ||
          !knownFields.containsAll(creatable)) {
        throw const FormatException('Host field permission mask is invalid.');
      }
      final rows = await transaction.query(
        _recordsTable,
        where: '''module_id = ? AND doctype_name = ? AND organization_id = ?
          AND company_id = ? AND branch_id = ?''',
        whereArgs: [
          moduleId,
          docTypeName,
          scope.organizationId,
          scope.companyId,
          scope.branchId,
        ],
      );
      final readJson = canonicalJson(readable.toList()..sort());
      final writeJson = canonicalJson(writable.toList()..sort());
      final createJson = canonicalJson(creatable.toList()..sort());
      if (profile != null) {
        if (profile.tenantId != scope.organizationId ||
            profile.companyId != scope.companyId ||
            profile.branchId != scope.branchId) {
          throw const FormatException(
            'Host field policy profile does not match the record scope.',
          );
        }
        await transaction.insert(_hostFieldPermissionsTable, {
          'endpoint': profile.endpoint,
          'tenant_id': profile.tenantId,
          'company_id': profile.companyId,
          'branch_id': profile.branchId,
          'actor_id': profile.actorId ?? '',
          'device_id': profile.deviceId ?? '',
          'module_id': moduleId,
          'doctype_name': docTypeName,
          'readable_fields_json': readJson,
          'writable_fields_json': writeJson,
          'creatable_fields_json': createJson,
          'updated_at_utc': _now(),
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      }
      for (final row in rows) {
        final record = _recordData.decodeRecordRow(row);
        final visibleValues = Map<String, dynamic>.of(record.values)
          ..removeWhere((field, _) => !readable.contains(field));
        Map<String, dynamic>? visibleConflict;
        if (record.conflictValues != null) {
          visibleConflict = Map<String, dynamic>.of(record.conflictValues!)
            ..removeWhere((field, _) => !readable.contains(field));
        }
        await transaction.update(
          _recordsTable,
          {
            'data_json': canonicalJson(visibleValues),
            'conflict_data_json': visibleConflict == null
                ? null
                : canonicalJson(visibleConflict),
            'readable_fields_json': readJson,
            'writable_fields_json': writeJson,
            'creatable_fields_json': createJson,
          },
          where:
              'record_id = ? AND organization_id = ? AND company_id = ? AND branch_id = ?',
          whereArgs: [
            record.recordId,
            scope.organizationId,
            scope.companyId,
            scope.branchId,
          ],
        );
      }
    });
  }

  Future<void> applyHostRecord({
    required String moduleId,
    required String docTypeName,
    required RecordScope scope,
    required String recordId,
    required int revision,
    required Map<String, dynamic> values,
    required DateTime updatedAtUtc,
    Iterable<String>? readableFields,
    Iterable<String>? writableFields,
    Iterable<String>? creatableFields,
  }) async {
    _ensureOpen();
    _requireHostOperationsEnabled();
    scope.validate();
    if (recordId.trim().isEmpty || revision < 1) {
      throw const FormatException('Invalid Host record identity.');
    }
    await _runLocalWriteTransaction((transaction) async {
      final definition = DocTypeDefinition.fromJson(
        await _schemaReads.loadActiveDocType(
          transaction,
          moduleId,
          docTypeName,
        ),
      );
      _requireOperation(definition, 'read');
      _validatePayload(definition, values, partial: true);
      final knownFields = definition.fields.map((field) => field.name).toSet();
      final readMask = readableFields == null
          ? null
          : Set<String>.of(readableFields);
      final writeMask = writableFields == null
          ? null
          : Set<String>.of(writableFields);
      final createMask = creatableFields == null
          ? null
          : Set<String>.of(creatableFields);
      if (definition.fields.any(
            (field) =>
                field.readPermission != null || field.writePermission != null,
          ) &&
          (readMask == null || writeMask == null || createMask == null)) {
        throw const FormatException(
          'Host field permission masks are required for a protected DocType.',
        );
      }
      if ((readMask != null && !knownFields.containsAll(readMask)) ||
          (writeMask != null && !knownFields.containsAll(writeMask)) ||
          (createMask != null && !knownFields.containsAll(createMask)) ||
          (readMask != null && !readMask.containsAll(values.keys))) {
        throw const FormatException('Host field permission mask is invalid.');
      }
      final readJson = readMask == null
          ? null
          : canonicalJson(readMask.toList()..sort());
      final writeJson = writeMask == null
          ? null
          : canonicalJson(writeMask.toList()..sort());
      final createJson = createMask == null
          ? null
          : canonicalJson(createMask.toList()..sort());
      final where = '''record_id = ? AND module_id = ? AND doctype_name = ?
        AND organization_id = ? AND company_id = ? AND branch_id = ?''';
      final whereArgs = [
        recordId,
        moduleId,
        docTypeName,
        scope.organizationId,
        scope.companyId,
        scope.branchId,
      ];
      final rows = await transaction.query(
        _recordsTable,
        where: where,
        whereArgs: whereArgs,
        limit: 1,
      );
      if (rows.isNotEmpty) {
        final current = _recordData.decodeRecordRow(rows.single);
        if (current.authorityState == 'CONFLICT') {
          if (revision >= (current.conflictRevision ?? 0) &&
              revision >= (current.hostRevision ?? 0)) {
            await transaction.update(
              _recordsTable,
              {
                'conflict_revision': revision,
                'conflict_data_json': canonicalJson(values),
                'host_revision': revision,
                'readable_fields_json': readJson,
                'writable_fields_json': writeJson,
                'creatable_fields_json': createJson,
              },
              where: where,
              whereArgs: whereArgs,
            );
          }
          return;
        }
        if (current.pendingCommandId != null ||
            current.authorityState == 'REJECTED' ||
            (current.hostRevision != null &&
                current.hostRevision! > revision) ||
            (current.authorityState == 'LOCAL_ONLY' &&
                current.hostRevision != null &&
                current.revision > revision)) {
          return;
        }
        await transaction.update(
          _recordsTable,
          {
            'data_json': canonicalJson(values),
            'schema_version': definition.schemaVersion,
            'revision': revision,
            'host_revision': revision,
            'pending_command_id': null,
            'authority_state': 'HOST_ACCEPTED',
            'conflict_revision': null,
            'conflict_data_json': null,
            'readable_fields_json': readJson,
            'writable_fields_json': writeJson,
            'creatable_fields_json': createJson,
            'updated_at_utc': updatedAtUtc.toUtc().toIso8601String(),
          },
          where: where,
          whereArgs: whereArgs,
        );
        return;
      }
      final timestamp = updatedAtUtc.toUtc().toIso8601String();
      await transaction.insert(_recordsTable, {
        'record_id': recordId,
        'module_id': moduleId,
        'doctype_name': docTypeName,
        'organization_id': scope.organizationId,
        'company_id': scope.companyId,
        'branch_id': scope.branchId,
        'data_json': canonicalJson(values),
        'schema_version': definition.schemaVersion,
        'revision': revision,
        'sync_state': 'LOCAL_ONLY',
        'host_revision': revision,
        'pending_command_id': null,
        'authority_state': 'HOST_ACCEPTED',
        'readable_fields_json': readJson,
        'writable_fields_json': writeJson,
        'creatable_fields_json': createJson,
        'created_at_utc': timestamp,
        'updated_at_utc': timestamp,
      }, conflictAlgorithm: ConflictAlgorithm.abort);
    });
  }

  /// Replaces a conflicted provisional value only after the user chooses to
  /// discard local edits and adopt a captured Host snapshot.
  Future<LocalExtensionRecord> resolveConflictWithHostSnapshot({
    required String recordId,
    required RecordScope scope,
    Iterable<String>? readableFields,
    Iterable<String>? writableFields,
    Iterable<String>? creatableFields,
  }) async {
    _ensureOpen();
    _requireHostOperationsEnabled();
    scope.validate();
    return _runLocalWriteTransaction((transaction) async {
      final rows = await transaction.query(
        _recordsTable,
        where: '''record_id = ? AND organization_id = ? AND company_id = ?
          AND branch_id = ?''',
        whereArgs: [
          recordId,
          scope.organizationId,
          scope.companyId,
          scope.branchId,
        ],
        limit: 1,
      );
      if (rows.isEmpty) {
        throw StateError('Record is not available in this scope.');
      }
      final current = _recordData.decodeRecordRow(rows.single);
      final values = current.conflictValues;
      final hostRevision = current.conflictRevision;
      if (current.authorityState != 'CONFLICT' ||
          values == null ||
          hostRevision == null ||
          hostRevision < (current.hostRevision ?? 0)) {
        throw const ExtensionStoreException(
          'CONFLICT_SNAPSHOT_REQUIRED',
          'Fetch the latest Host version before resolving this conflict.',
        );
      }
      final definition = DocTypeDefinition.fromJson(
        await _schemaReads.loadActiveDocType(
          transaction,
          current.moduleId,
          current.docTypeName,
        ),
      );
      final knownFields = definition.fields.map((field) => field.name).toSet();
      final readMask = readableFields == null
          ? definition.fields
                .where((field) => field.readPermission == null)
                .map((field) => field.name)
                .toSet()
          : Set<String>.of(readableFields);
      final writeMask = writableFields == null
          ? definition.fields
                .where((field) => field.writePermission == null)
                .map((field) => field.name)
                .toSet()
          : Set<String>.of(writableFields);
      final createMask = creatableFields == null
          ? definition.fields
                .where(
                  (field) =>
                      field.writePermission == null &&
                      field.readPermission == null,
                )
                .map((field) => field.name)
                .toSet()
          : Set<String>.of(creatableFields);
      if (!knownFields.containsAll(readMask) ||
          !knownFields.containsAll(writeMask) ||
          !knownFields.containsAll(createMask)) {
        throw const FormatException('Host field permission mask is invalid.');
      }
      final visibleValues = Map<String, dynamic>.of(values)
        ..removeWhere((field, _) => !readMask.contains(field));
      _validatePayload(definition, visibleValues, partial: true);
      final now = _now();
      final changed = await transaction.update(
        _recordsTable,
        {
          'data_json': canonicalJson(visibleValues),
          'revision': hostRevision,
          'host_revision': hostRevision,
          'pending_command_id': null,
          'authority_state': 'HOST_ACCEPTED',
          'conflict_revision': null,
          'conflict_data_json': null,
          'readable_fields_json': canonicalJson(readMask.toList()..sort()),
          'writable_fields_json': canonicalJson(writeMask.toList()..sort()),
          'creatable_fields_json': canonicalJson(createMask.toList()..sort()),
          'updated_at_utc': now,
        },
        where: '''record_id = ? AND organization_id = ? AND company_id = ?
          AND branch_id = ? AND authority_state = 'CONFLICT'
          AND conflict_revision = ?''',
        whereArgs: [
          recordId,
          scope.organizationId,
          scope.companyId,
          scope.branchId,
          hostRevision,
        ],
      );
      if (changed != 1) {
        throw const ExtensionStoreException(
          'RECORD_SYNC_STATE_CHANGED',
          'The conflict changed while it was being resolved.',
        );
      }
      return LocalExtensionRecord(
        recordId: current.recordId,
        moduleId: current.moduleId,
        docTypeName: current.docTypeName,
        scope: scope,
        schemaVersion: definition.schemaVersion,
        revision: hostRevision,
        values: Map.unmodifiable(visibleValues),
        updatedAtUtc: DateTime.parse(now),
        hostRevision: hostRevision,
        authorityState: 'HOST_ACCEPTED',
        readableFields: readMask,
        writableFields: writeMask,
        creatableFields: createMask,
      );
    });
  }

  Future<LocalRecordFieldPermissions?> getHostFieldPermissions({
    required HostConnectionProfile profile,
    required String moduleId,
    required String docTypeName,
  }) async {
    _ensureOpen();
    final rows = await _database.query(
      _hostFieldPermissionsTable,
      columns: const [
        'readable_fields_json',
        'writable_fields_json',
        'creatable_fields_json',
      ],
      where: '''endpoint = ? AND tenant_id = ? AND company_id = ?
        AND branch_id = ? AND actor_id = ? AND device_id = ?
        AND module_id = ? AND doctype_name = ?''',
      whereArgs: [
        profile.endpoint,
        profile.tenantId,
        profile.companyId,
        profile.branchId,
        profile.actorId ?? '',
        profile.deviceId ?? '',
        moduleId,
        docTypeName,
      ],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    final readable = _decodeFieldSet(rows.single['readable_fields_json']);
    final writable = _decodeFieldSet(rows.single['writable_fields_json']);
    final creatable = _decodeFieldSet(rows.single['creatable_fields_json']);
    if (readable == null || writable == null || creatable == null) {
      throw const FormatException('Stored Host field policy is incomplete.');
    }
    final definition = DocTypeDefinition.fromJson(
      await _schemaReads.loadActiveDocType(_database, moduleId, docTypeName),
    );
    final knownFields = definition.fields.map((field) => field.name).toSet();
    if (!knownFields.containsAll(readable) ||
        !knownFields.containsAll(writable) ||
        !knownFields.containsAll(creatable)) {
      return null;
    }
    return LocalRecordFieldPermissions(
      readableFields: readable,
      writableFields: writable,
      creatableFields: creatable,
    );
  }

  Future<void> installLocalPackage(
    Map<String, dynamic> source, {
    bool allowLegacyWithoutChecksum = false,
  }) async {
    final bundle = parseLocalPackage(
      source,
      allowLegacyWithoutChecksum: allowLegacyWithoutChecksum,
    );
    await _lifecycle.installBundle(bundle);
  }

  Future<void> installBundle(
    ExtensionBundle bundle, {
    bool requireNewApplication = false,
  }) => _lifecycle.installBundle(
    bundle,
    requireNewApplication: requireNewApplication,
  );

  Future<void> rollbackLocalExtensionUpdate(
    String moduleId, {
    required String recoveryId,
  }) =>
      _lifecycle.rollbackLocalExtensionUpdate(moduleId, recoveryId: recoveryId);

  Future<List<Map<String, dynamic>>> listDocTypes(String moduleId) async {
    _ensureOpen();
    await _requireLocalPermission('platform.extensions.read');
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
    await _requireLocalPermission('platform.extensions.read');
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
    await _requireLocalPermission('platform.extensions.manage');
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
        final migratedValues = applyDocTypeMigrations(
          _decodeMap(record['data_json']),
          next.migrations,
          fromVersion: record['schema_version']! as int,
          toVersion: next.schemaVersion,
        );
        final normalized = next.calculateValues(
          migratedValues,
          applyDefaults: false,
        );
        _validatePayload(next, normalized);
        if (canonicalJson(normalized) != record['data_json']) changedRecords++;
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
    'calculation': field.calculation?.toJson(),
  };

  Map<String, dynamic> defaultValuesForNewRecord(DocTypeDefinition definition) {
    _ensureOpen();
    final now = _clock();
    return {
      for (final field in definition.fields)
        if (field.hasDefault) field.name: field.resolveDefault(now: now),
    };
  }

  /// Resolve declared defaults for a newly added child row without persistence.
  Map<String, dynamic> defaultValuesForNewChildRow(
    ChildDocTypeDefinition definition,
  ) {
    _ensureOpen();
    final now = _clock();
    return {
      for (final field in definition.fields)
        if (field.hasDefault) field.name: field.resolveDefault(now: now),
    };
  }

  Future<Map<String, dynamic>> _readWorkflowRecordSnapshotWithin(
    DatabaseExecutor transaction,
    WorkflowInstanceReference target,
  ) async {
    final rows = await transaction.query(
      localRecordsTableName,
      columns: const ['data_json'],
      where: '''record_id = ? AND module_id = ? AND doctype_name = ?
        AND organization_id = ? AND company_id = ? AND branch_id = ?
        AND is_deleted = 0 AND authority_state = 'LOCAL_ONLY'
        AND pending_command_id IS NULL''',
      whereArgs: [
        target.recordId,
        target.moduleId,
        target.docTypeName,
        target.organizationId,
        target.companyId,
        target.branchId,
      ],
      limit: 2,
    );
    if (rows.length != 1 || rows.single['data_json'] is! String) {
      throw const ExtensionStoreException(
        'WORKFLOW_RECORD_UNAVAILABLE',
        'The workflow target is unavailable in the current local scope.',
      );
    }
    final decoded = jsonDecode(rows.single['data_json']! as String);
    if (decoded is! Map) {
      throw const ExtensionStoreException(
        'WORKFLOW_RECORD_UNAVAILABLE',
        'The workflow target is unavailable in the current local scope.',
      );
    }
    return Map<String, dynamic>.from(decoded);
  }

  Future<int> _readWorkflowRecordRevisionWithin(
    DatabaseExecutor transaction,
    WorkflowInstanceReference target,
  ) async {
    final rows = await transaction.query(
      localRecordsTableName,
      columns: const ['revision'],
      where: '''record_id = ? AND module_id = ? AND doctype_name = ?
        AND organization_id = ? AND company_id = ? AND branch_id = ?
        AND is_deleted = 0 AND authority_state = 'LOCAL_ONLY'
        AND pending_command_id IS NULL''',
      whereArgs: [
        target.recordId,
        target.moduleId,
        target.docTypeName,
        target.organizationId,
        target.companyId,
        target.branchId,
      ],
      limit: 2,
    );
    if (rows.length != 1) {
      throw const ExtensionStoreException(
        'WORKFLOW_RECORD_UNAVAILABLE',
        'The workflow target is unavailable in the current local scope.',
      );
    }
    final revision = rows.single['revision'];
    if (revision is! int || revision < 1) {
      throw const ExtensionStoreException(
        'WORKFLOW_RECORD_UNAVAILABLE',
        'The workflow target is unavailable in the current local scope.',
      );
    }
    return revision;
  }

  Future<void> close() async {
    _closeNavigationChangeReader();
    _identity.signOutLocalOwner();
    await _transactions.close();
  }

  void _validateDefinition(DocTypeDefinition definition) =>
      _schema.validateDefinition(definition);

  void _validatePayload(
    DocTypeDefinition definition,
    Map<String, dynamic> values, {
    bool partial = false,
  }) => _schema.validatePayload(definition, values, partial: partial);

  void _validateNonDestructiveUpgrade(
    DocTypeDefinition previous,
    DocTypeDefinition next,
  ) => _schema.validateNonDestructiveUpgrade(previous, next);

  List<DocTypeMigration> _migrationPath(
    DocTypeDefinition definition, {
    required int fromVersion,
    required int toVersion,
  }) => _schema.migrationPath(
    definition,
    fromVersion: fromVersion,
    toVersion: toVersion,
  );

  Future<void> _validateMigrationHistory(
    DatabaseExecutor executor, {
    required DocTypeDefinition definition,
    required int installedVersion,
    required int targetVersion,
  }) => _schema.validateMigrationHistory(
    executor,
    definition: definition,
    installedVersion: installedVersion,
    targetVersion: targetVersion,
  );

  Future<void> _validateDependentsForVersion(
    DatabaseExecutor executor,
    String moduleId,
    String version,
  ) => _catalog.validateDependentsForVersion(executor, moduleId, version);

  Future<void> _ensureNoDependents(
    DatabaseExecutor executor,
    String moduleId,
  ) => _catalog.ensureNoDependents(executor, moduleId);

  String _now() => _clock().toUtc().toIso8601String();

  Future<T> _runLocalWriteTransaction<T>(
    Future<T> Function(Transaction transaction) action,
  ) async {
    _ensureOpen();
    return _transactions.runRetryingWrite(action);
  }

  void _ensureOpen() {
    _transactions.ensureOpen();
  }
}

/// Resolves comment access against the live session and record policy inside
/// the comment repository's transaction. A record id is never an authority.
final class _LocalRecordCommentAuthorizationAdapter
    implements LocalRecordCommentAuthorizationPort {
  const _LocalRecordCommentAuthorizationAdapter({
    required this.identity,
    required this.schema,
    required this.rowPermissions,
  });

  final LocalIdentityRepository identity;
  final LocalSchemaReadPort schema;
  final LocalRecordPermissionsRepository rowPermissions;

  @override
  Object? get authenticatedSessionIdentity =>
      identity.authenticatedLocalSession;

  @override
  Future<String> requireRecordAccess(
    DatabaseExecutor executor,
    LocalRecordCommentTarget target, {
    required String operation,
  }) async {
    final session = identity.authenticatedLocalSession;
    if (session == null || session.workspaceId != target.workspaceId) {
      throw const ExtensionStoreException(
        'LOCAL_AUTH_REQUIRED',
        'Sign in to access this record.',
      );
    }
    final recordOperation = switch (operation) {
      'comment.read' => 'read',
      'comment.create' || 'comment.edit' || 'comment.delete' => 'update',
      _ => throw const ExtensionStoreException(
        'LOCAL_RECORD_PERMISSION_DENIED',
        'Comment access is denied.',
      ),
    };
    await identity.requireLocalPermissionWithin(
      executor,
      recordOperation == 'read'
          ? 'platform.records.read'
          : 'platform.records.update',
    );
    final metadata = DocTypeDefinition.fromJson(
      await schema.loadActiveDocType(
        executor,
        target.moduleId,
        target.docTypeName,
      ),
    );
    if (!metadata.operations.contains(recordOperation)) {
      throw const ExtensionStoreException(
        'LOCAL_RECORD_PERMISSION_DENIED',
        'Record access is denied.',
      );
    }
    final rows = await executor.query(
      _recordsTable,
      where: '''record_id = ? AND module_id = ? AND doctype_name = ?
        AND organization_id = ? AND company_id = ? AND branch_id = ?
        AND is_deleted = 0 AND authority_state = 'LOCAL_ONLY'
        AND pending_command_id IS NULL AND document_status IN (0, 1)''',
      whereArgs: [
        target.recordId,
        target.moduleId,
        target.docTypeName,
        target.scope.organizationId,
        target.scope.companyId,
        target.scope.branchId,
      ],
      limit: 1,
    );
    if (rows.isEmpty) {
      throw const ExtensionStoreException(
        'LOCAL_RECORD_PERMISSION_DENIED',
        'Record access is denied.',
      );
    }
    final decoded = jsonDecode(rows.single['data_json']! as String);
    if (decoded is! Map) {
      throw const ExtensionStoreException(
        'LOCAL_RECORD_PERMISSION_DENIED',
        'Record access is denied.',
      );
    }
    await rowPermissions.requireRowAccess(
      executor,
      moduleId: target.moduleId,
      docTypeName: target.docTypeName,
      operation: recordOperation,
      values: Map<String, dynamic>.from(decoded),
    );
    if (!identical(session, identity.authenticatedLocalSession)) {
      throw const ExtensionStoreException(
        'LOCAL_AUTH_REQUIRED',
        'The comment session changed.',
      );
    }
    return session.userId;
  }

  @override
  Future<bool> mayManageComment(
    DatabaseExecutor executor, {
    required LocalRecordCommentTarget target,
    required String actorUserId,
    required String authorUserId,
    required String operation,
  }) async {
    final session = identity.authenticatedLocalSession;
    return session != null &&
        session.workspaceId == target.workspaceId &&
        session.userId == actorUserId &&
        actorUserId == authorUserId &&
        const {'edit', 'delete'}.contains(operation);
  }
}

final class _LocalInternalNoteAuthorizationAdapter
    implements Stage096InternalNoteAuthorizationPort {
  const _LocalInternalNoteAuthorizationAdapter({
    required this.identity,
    required this.recordAuthorization,
  });

  final LocalIdentityRepository identity;
  final LocalRecordCommentAuthorizationPort recordAuthorization;

  @override
  Object? get authenticatedSessionIdentity =>
      identity.authenticatedLocalSession;

  @override
  Future<String> requireRecordAccess(
    DatabaseExecutor executor,
    LocalRecordCommentTarget target, {
    required String operation,
  }) => recordAuthorization.requireRecordAccess(
    executor,
    target,
    operation: switch (operation) {
      'note.read' || 'note.audit' || 'note.export' => 'comment.read',
      'note.create' || 'note.edit' || 'note.delete' => 'comment.edit',
      _ => throw const ExtensionStoreException(
        'LOCAL_RECORD_PERMISSION_DENIED',
        'Internal note access is denied.',
      ),
    },
  );

  Future<bool> _hasPermission(
    DatabaseExecutor executor, {
    required String permission,
  }) async {
    try {
      await identity.requireLocalPermissionWithin(executor, permission);
      return true;
    } on ExtensionStoreException {
      return false;
    }
  }

  @override
  Future<bool> mayViewInternalNotes(
    DatabaseExecutor executor, {
    required LocalRecordCommentTarget target,
    required String actorUserId,
    required String visibilityScopeId,
    required String operation,
  }) async {
    final session = identity.authenticatedLocalSession;
    final permittedOperation = switch (operation) {
      'note.read' || 'note.audit' => true,
      'note.export' => await _hasPermission(
        executor,
        permission: 'platform.records.internal_notes.export',
      ),
      'note.edit' || 'note.delete' => await _hasPermission(
        executor,
        permission: 'platform.records.internal_notes.manage',
      ),
      _ => false,
    };
    return permittedOperation &&
        visibilityScopeId == 'internal' &&
        session != null &&
        session.workspaceId == target.workspaceId &&
        session.userId == actorUserId &&
        await _hasPermission(
          executor,
          permission: 'platform.records.internal_notes.read',
        );
  }

  @override
  Future<bool> mayWriteInternalNotes(
    DatabaseExecutor executor, {
    required LocalRecordCommentTarget target,
    required String actorUserId,
    required String visibilityScopeId,
  }) async {
    final session = identity.authenticatedLocalSession;
    return visibilityScopeId == 'internal' &&
        session != null &&
        session.workspaceId == target.workspaceId &&
        session.userId == actorUserId &&
        await _hasPermission(
          executor,
          permission: 'platform.records.internal_notes.manage',
        );
  }

  @override
  Future<bool> mayManageInternalNote(
    DatabaseExecutor executor, {
    required LocalRecordCommentTarget target,
    required String actorUserId,
    required String authorUserId,
    required String visibilityScopeId,
    required String operation,
  }) async {
    final session = identity.authenticatedLocalSession;
    // Delegated management is intentionally disabled for this release:
    // manage permission is necessary, but authors retain ownership of their
    // own notes. Record/comment manage rights do not transfer note ownership.
    return visibilityScopeId == 'internal' &&
        session != null &&
        session.workspaceId == target.workspaceId &&
        session.userId == actorUserId &&
        const {'edit', 'delete'}.contains(operation) &&
        actorUserId == authorUserId &&
        await _hasPermission(
          executor,
          permission: 'platform.records.internal_notes.manage',
        );
  }
}

final class _LocalPrintTemplateContextAdapter
    implements Stage091PrintTemplateContextPort {
  const _LocalPrintTemplateContextAdapter({
    required this.identity,
    required this.schema,
    required this.loadBundleWithin,
  });

  final LocalIdentityRepository identity;
  final LocalSchemaReadPort schema;
  final Future<ExtensionBundle> Function(
    DatabaseExecutor executor,
    String moduleId,
  )
  loadBundleWithin;

  @override
  Future<Stage091PrintTemplateContext> loadWithin(
    DatabaseExecutor executor, {
    required String moduleId,
    required String docTypeName,
  }) async {
    await identity.requireLocalPermissionWithin(
      executor,
      'platform.extensions.read',
    );
    final bundle = await loadBundleWithin(executor, moduleId);
    final currentTypes = <DocTypeDefinition>[];
    for (final type in bundle.docTypes) {
      final raw = await schema.loadActiveDocType(executor, moduleId, type.name);
      currentTypes.add(DocTypeDefinition.fromJson(raw));
    }
    if (!currentTypes.any((type) => type.name == docTypeName)) {
      throw const ExtensionStoreException(
        'UNKNOWN_DOCTYPE',
        'The current print template DocType is unavailable.',
      );
    }
    return Stage091PrintTemplateContext(
      catalog:
          bundle.printTemplateCatalog ??
          PrintTemplateCatalog(templates: const []),
      docTypes: List.unmodifiable(currentTypes),
    );
  }
}

final class _Stage081ScheduledWorkflowNotificationHandler
    implements LocalJobHandler {
  const _Stage081ScheduledWorkflowNotificationHandler({
    required this.handler,
    required this.notifications,
    required this.identity,
  });

  final LocalJobHandler handler;
  final Stage081LocalNotificationRepository notifications;
  final LocalIdentityRepository identity;

  @override
  Future<void> executeWithin(
    Transaction transaction,
    LocalDurableJob job, {
    required String idempotencyKey,
  }) async {
    final session = identity.authenticatedLocalSession;
    if (session == null ||
        session.workspaceId != job.workspaceId ||
        session.userId != job.executionUserId) {
      throw const LocalJobAuthorizationDenied();
    }
    await handler.executeWithin(
      transaction,
      job,
      idempotencyKey: idempotencyKey,
    );
    if (!identical(session, identity.authenticatedLocalSession)) {
      throw const LocalJobAuthorizationDenied();
    }
    final instanceId = job.payload['instanceId'];
    if (instanceId is! String) {
      throw const LocalJobHandlerFailure(
        'WORKFLOW_JOB_INVALID',
        retryable: false,
      );
    }
    final instances = await transaction.query(
      'local_workflow_instances',
      where: 'instance_id = ?',
      whereArgs: [instanceId],
      limit: 1,
    );
    if (instances.length != 1) {
      throw const LocalJobHandlerFailure(
        'WORKFLOW_INSTANCE_UNAVAILABLE',
        retryable: false,
      );
    }
    final row = instances.single;
    final target = Stage081NotificationTarget(
      workspaceId: job.workspaceId,
      moduleId: row['module_id']! as String,
      docTypeName: row['doc_type_name']! as String,
      recordId: row['record_id']! as String,
      organizationId: row['organization_id']! as String,
      companyId: row['company_id']! as String,
      branchId: row['branch_id']! as String,
    );
    try {
      await notifications.triggerWithin(
        transaction,
        workspaceId: job.workspaceId,
        recipientUserId: job.executionUserId,
        deduplicationKey: idempotencyKey,
        producerEventId: idempotencyKey,
        producerKind: 'scheduled.job',
        kind: 'scheduled.alert',
        target: target,
        sessionToken: session,
      );
    } on Stage081NotificationAccessDeniedException catch (error) {
      if (error.denial == Stage081NotificationDenial.recipient) rethrow;
      // A genuine scheduled occurrence may complete even when its target was
      // deleted or is no longer readable; the alert itself is safely omitted.
    }
  }
}

final class _LocalNotificationAuthorizationAdapter
    implements
        Stage081NotificationAuthorizationPort,
        Stage081ExplicitMentionAuthorizationPort {
  const _LocalNotificationAuthorizationAdapter({
    required this.identity,
    required this.canReadTarget,
    required this.mentionRecipients,
  });

  final LocalIdentityRepository identity;
  final Future<bool> Function(
    DatabaseExecutor executor,
    Stage081NotificationTarget target,
  )
  canReadTarget;
  final _LocalStage097MentionRecipientAdapter mentionRecipients;

  @override
  Object? captureSessionToken() => identity.authenticatedLocalSession;

  @override
  bool isSessionCurrent(
    Object sessionToken,
    String workspaceId,
    String userId,
  ) {
    final current = identity.authenticatedLocalSession;
    return identical(current, sessionToken) &&
        current?.workspaceId == workspaceId &&
        current?.userId == userId;
  }

  Future<bool> _hasPermission(
    DatabaseExecutor executor,
    String permission,
  ) async {
    try {
      await identity.requireLocalPermissionWithin(executor, permission);
      return true;
    } on ExtensionStoreException {
      return false;
    }
  }

  @override
  Future<bool> mayReceive(
    DatabaseExecutor executor,
    String workspaceId,
    String recipientUserId, {
    required Object sessionToken,
  }) async {
    final session = identity.authenticatedLocalSession;
    return identical(session, sessionToken) &&
        session?.workspaceId == workspaceId &&
        session?.userId == recipientUserId &&
        await _hasPermission(executor, 'platform.records.read');
  }

  @override
  Future<bool> mayProduce(
    DatabaseExecutor executor, {
    required String workspaceId,
    required String producerEventId,
    required String producerKind,
    required String notificationKind,
    required String recipientUserId,
    required Stage081NotificationTarget? target,
  }) async {
    final session = identity.authenticatedLocalSession;
    if (session == null ||
        session.workspaceId != workspaceId ||
        session.userId != recipientUserId) {
      return false;
    }
    if (producerKind == 'scheduled.job') {
      if (notificationKind != 'scheduled.alert' || target == null) return false;
      final jobRows = await executor.query(
        localDurableJobsTableName,
        columns: const [
          'job_type',
          'payload_json',
          'execution_user_id',
          'status',
        ],
        where: '''workspace_id = ? AND idempotency_key = ? AND status = 'LEASED'
          AND execution_user_id = ?''',
        whereArgs: [workspaceId, producerEventId, recipientUserId],
        limit: 2,
      );
      if (jobRows.length != 1 ||
          jobRows.single['job_type'] != 'workflow.transition' ||
          jobRows.single['status'] != 'LEASED') {
        return false;
      }
      final rawPayload = jsonDecode(jobRows.single['payload_json']! as String);
      if (rawPayload is! Map) return false;
      final payload = Map<String, dynamic>.from(rawPayload);
      final occurredAtRaw = payload['occurredAtUtc'];
      final occurredAt = occurredAtRaw is String
          ? DateTime.tryParse(occurredAtRaw)
          : null;
      final instanceId = payload['instanceId'];
      if (occurredAt == null ||
          !occurredAt.isUtc ||
          payload['eventId'] != producerEventId ||
          instanceId is! String) {
        return false;
      }
      final occurrenceRows = await executor.rawQuery(
        '''SELECT o.schedule_id, o.job_type, o.execution_user_id,
            o.event_id, o.payload_json
          FROM $localScheduleOccurrencesTableName o
          JOIN $localSchedulesTableName s ON s.schedule_id = o.schedule_id
          WHERE o.workspace_id = ? AND o.event_id = ?
            AND o.job_type = 'workflow.transition'
            AND o.execution_user_id = ?
            AND s.workspace_id = ? AND s.owner_user_id = ?''',
        [
          workspaceId,
          producerEventId,
          recipientUserId,
          workspaceId,
          recipientUserId,
        ],
      );
      if (occurrenceRows.length != 1) return false;
      final occurrence = occurrenceRows.single;
      final scheduleId = occurrence['schedule_id'];
      if (scheduleId is! String ||
          occurrence['job_type'] != 'workflow.transition' ||
          occurrence['execution_user_id'] != recipientUserId ||
          occurrence['event_id'] != producerEventId ||
          producerEventId != '$scheduleId:${occurredAt.toIso8601String()}') {
        return false;
      }
      final proofPayload = jsonDecode(occurrence['payload_json']! as String);
      if (proofPayload is! Map ||
          canonicalJson(proofPayload) != canonicalJson(payload)) {
        return false;
      }
      final instances = await executor.query(
        'local_workflow_instances',
        where: 'instance_id = ?',
        whereArgs: [instanceId],
        limit: 1,
      );
      if (instances.length != 1) return false;
      final row = instances.single;
      final instanceTarget = Stage081NotificationTarget(
        workspaceId: workspaceId,
        moduleId: row['module_id']! as String,
        docTypeName: row['doc_type_name']! as String,
        recordId: row['record_id']! as String,
        organizationId: row['organization_id']! as String,
        companyId: row['company_id']! as String,
        branchId: row['branch_id']! as String,
      );
      return _sameNotificationTarget(instanceTarget, target) &&
          await mayAccessTarget(executor, recipientUserId, target) &&
          identical(session, identity.authenticatedLocalSession);
    }
    if (producerKind != 'task.history') return false;
    final rows = await executor.rawQuery(
      '''SELECT h.action, h.assignee_user_id AS event_assignee,
          t.assignee_user_id AS task_assignee, t.target_json
        FROM $localTaskHistoryTableName h
        JOIN $localTasksTableName t
          ON t.workspace_id = h.workspace_id AND t.task_id = h.task_id
        WHERE h.workspace_id = ? AND h.event_id = ?''',
      [workspaceId, producerEventId],
    );
    if (rows.length != 1 ||
        rows.single['event_assignee'] != recipientUserId ||
        rows.single['task_assignee'] != recipientUserId) {
      return false;
    }
    final expectedKind = switch (rows.single['action']) {
      'CREATED' => 'task.created',
      'ASSIGNED' || 'REASSIGNED' => 'task.assigned',
      'COMPLETED' || 'CANCELLED' => 'task.updated',
      _ => null,
    };
    if (expectedKind == null || expectedKind != notificationKind) return false;
    try {
      final eventTarget = LocalTaskTarget.fromJson(
        jsonDecode(rows.single['target_json']! as String),
      );
      final resolvedTarget = _notificationTargetFromTask(
        workspaceId,
        eventTarget,
      );
      return _sameNotificationTarget(resolvedTarget, target);
    } on Object {
      return false;
    }
  }

  @override
  Future<bool> mayReceiveExplicitMention(
    DatabaseExecutor executor, {
    required String workspaceId,
    required String recipientUserId,
    required String? visibilityScopeId,
    required Stage081NotificationTarget target,
  }) async {
    final session = identity.authenticatedLocalSession;
    if (session == null ||
        session.workspaceId != workspaceId ||
        target.workspaceId != workspaceId) {
      return false;
    }
    return mentionRecipients.mayReceiveMention(
      executor,
      workspaceId: workspaceId,
      recipientUserId: recipientUserId,
      target: _commentTargetFromStage081(target),
      contentKind: visibilityScopeId == null
          ? Stage097MentionContentKind.comment
          : Stage097MentionContentKind.internalNote,
      contentId: '__notification_access__',
      visibilityScopeId: visibilityScopeId,
    );
  }

  @override
  Future<bool> mayReadExplicitMentionEvent(
    DatabaseExecutor executor, {
    required String workspaceId,
    required String recipientUserId,
    required String sourceEventId,
    required Stage081NotificationTarget target,
  }) async {
    final session = identity.authenticatedLocalSession;
    if (session == null ||
        session.workspaceId != workspaceId ||
        session.userId != recipientUserId ||
        target.workspaceId != workspaceId ||
        sourceEventId.trim().isEmpty ||
        sourceEventId.length > 256) {
      return false;
    }
    final commentRows = await executor.rawQuery(
      '''
      SELECT h.actor_user_id, h.action, h.comment_id, h.next_body,
        c.author_user_id, c.deleted_at_utc, c.workspace_id, c.module_id,
        c.doctype_name, c.record_id, c.organization_id, c.company_id,
        c.branch_id, c.body
      FROM $localRecordCommentHistoryTableName h
      JOIN $localRecordCommentsTableName c ON c.comment_id = h.comment_id
      WHERE h.event_id = ? AND c.workspace_id = ?
    ''',
      [sourceEventId, workspaceId],
    );
    final noteRows = await executor.rawQuery(
      '''
      SELECT a.actor_user_id, a.action, a.note_id,
        n.author_user_id, n.visibility_scope_id, n.deleted_at_utc,
        n.workspace_id, n.module_id, n.doctype_name, n.record_id,
        n.organization_id, n.company_id, n.branch_id
      FROM $stage096InternalNoteAuditTableName a
      JOIN $stage096InternalNotesTableName n ON n.note_id = a.note_id
      WHERE a.event_id = ? AND n.workspace_id = ?
    ''',
      [sourceEventId, workspaceId],
    );
    if (commentRows.length + noteRows.length != 1) return false;

    final Stage097MentionContentKind contentKind;
    final String contentId;
    final String? visibilityScopeId;
    if (commentRows.length == 1) {
      final row = commentRows.single;
      if (!{'CREATED', 'EDITED'}.contains(row['action']) ||
          row['actor_user_id'] != row['author_user_id'] ||
          row['deleted_at_utc'] != null ||
          !_rowMatchesMentionTarget(row, target)) {
        return false;
      }
      contentKind = Stage097MentionContentKind.comment;
      contentId = row['comment_id']! as String;
      visibilityScopeId = null;
    } else {
      final row = noteRows.single;
      if (!{'CREATED', 'EDITED'}.contains(row['action']) ||
          row['actor_user_id'] != row['author_user_id'] ||
          row['deleted_at_utc'] != null ||
          row['visibility_scope_id'] != 'internal' ||
          !_rowMatchesMentionTarget(row, target)) {
        return false;
      }
      contentKind = Stage097MentionContentKind.internalNote;
      contentId = row['note_id']! as String;
      visibilityScopeId = 'internal';
    }
    final selectedRecipient = await executor.query(
      stage097MentionRecipientHistoryTable,
      columns: const ['recipient_user_id', 'associated_source_event_id'],
      where: '''workspace_id = ? AND content_kind = ? AND content_id = ?
        AND visibility_scope_id = ? AND recipient_user_id = ?''',
      whereArgs: [
        workspaceId,
        contentKind == Stage097MentionContentKind.comment
            ? 'COMMENT'
            : 'INTERNAL_NOTE',
        contentId,
        visibilityScopeId ?? '',
        recipientUserId,
      ],
      limit: 1,
    );
    if (selectedRecipient.length != 1 ||
        selectedRecipient.single['associated_source_event_id'] !=
            sourceEventId) {
      return false;
    }
    return identical(session, identity.authenticatedLocalSession) &&
        await mentionRecipients.mayReceiveMention(
          executor,
          workspaceId: workspaceId,
          recipientUserId: recipientUserId,
          target: _commentTargetFromStage081(target),
          contentKind: contentKind,
          contentId: contentId,
          visibilityScopeId: visibilityScopeId,
        ) &&
        identical(session, identity.authenticatedLocalSession);
  }

  @override
  Future<bool> mayProduceExplicitMention(
    DatabaseExecutor executor, {
    required String workspaceId,
    required String producerUserId,
    required String sourceEventId,
    required String sourceContentId,
    required String contentKind,
    required String recipientUserId,
    required String? visibilityScopeId,
    required Stage081NotificationTarget target,
  }) async {
    final session = identity.authenticatedLocalSession;
    if (session == null ||
        session.workspaceId != workspaceId ||
        session.userId != producerUserId ||
        target.workspaceId != workspaceId ||
        (contentKind != 'comment' && contentKind != 'internal_note')) {
      return false;
    }
    final historyKind = contentKind == 'comment' ? 'COMMENT' : 'INTERNAL_NOTE';
    final scopeKey = visibilityScopeId ?? '';
    final selected = await executor.query(
      stage097MentionRecipientHistoryTable,
      columns: const ['recipient_user_id', 'associated_source_event_id'],
      where: '''workspace_id = ? AND content_kind = ? AND content_id = ?
        AND visibility_scope_id = ? AND recipient_user_id = ?''',
      whereArgs: [
        workspaceId,
        historyKind,
        sourceContentId,
        scopeKey,
        recipientUserId,
      ],
      limit: 1,
    );
    if (selected.length != 1 ||
        selected.single['associated_source_event_id'] != sourceEventId) {
      return false;
    }
    if (contentKind == 'comment') {
      if (visibilityScopeId != null) return false;
      final rows = await executor.rawQuery(
        '''
        SELECT h.actor_user_id, h.action, h.comment_id, h.next_body,
          c.author_user_id, c.deleted_at_utc, c.workspace_id, c.module_id,
          c.doctype_name, c.record_id, c.organization_id, c.company_id,
          c.branch_id, c.body
        FROM $localRecordCommentHistoryTableName h
        JOIN $localRecordCommentsTableName c ON c.comment_id = h.comment_id
        WHERE h.event_id = ? AND h.comment_id = ?
      ''',
        [sourceEventId, sourceContentId],
      );
      if (rows.length != 1 ||
          !{'CREATED', 'EDITED'}.contains(rows.single['action']) ||
          rows.single['actor_user_id'] != producerUserId ||
          rows.single['author_user_id'] != producerUserId ||
          rows.single['deleted_at_utc'] != null ||
          (rows.single['next_body'] != null &&
              rows.single['next_body'] != rows.single['body']) ||
          !_rowMatchesMentionTarget(rows.single, target)) {
        return false;
      }
    } else {
      if (visibilityScopeId == null || visibilityScopeId.trim().isEmpty) {
        return false;
      }
      final rows = await executor.rawQuery(
        '''
        SELECT a.actor_user_id, a.action, a.note_id,
          n.author_user_id, n.visibility_scope_id, n.deleted_at_utc,
          n.workspace_id, n.module_id, n.doctype_name, n.record_id,
          n.organization_id, n.company_id, n.branch_id
        FROM $stage096InternalNoteAuditTableName a
        JOIN $stage096InternalNotesTableName n ON n.note_id = a.note_id
        WHERE a.event_id = ? AND a.note_id = ?
      ''',
        [sourceEventId, sourceContentId],
      );
      if (rows.length != 1 ||
          !{'CREATED', 'EDITED'}.contains(rows.single['action']) ||
          rows.single['actor_user_id'] != producerUserId ||
          rows.single['author_user_id'] != producerUserId ||
          rows.single['visibility_scope_id'] != visibilityScopeId ||
          rows.single['deleted_at_utc'] != null ||
          !_rowMatchesMentionTarget(rows.single, target)) {
        return false;
      }
    }
    if (!identical(session, identity.authenticatedLocalSession)) return false;
    return true;
  }

  @override
  Future<bool> mayAccessTarget(
    DatabaseExecutor executor,
    String recipientUserId,
    Stage081NotificationTarget target,
  ) async {
    final session = identity.authenticatedLocalSession;
    if (session == null ||
        session.workspaceId != target.workspaceId ||
        session.userId != recipientUserId) {
      return false;
    }
    try {
      await identity.requireLocalPermissionWithin(
        executor,
        'platform.records.read',
      );
      final allowed = await canReadTarget(executor, target);
      if (!allowed) return false;
      return identical(session, identity.authenticatedLocalSession);
    } on ExtensionStoreException {
      return false;
    }
  }
}

final class _LocalStage097MentionRecipientAdapter
    implements Stage097MentionRecipientPort {
  const _LocalStage097MentionRecipientAdapter({
    required this.identity,
    required this.canReadTargetForUser,
  });

  final LocalIdentityRepository identity;
  final Future<bool> Function(
    DatabaseExecutor executor,
    String userId,
    LocalRecordCommentTarget target,
    String? internalNoteVisibilityScopeId,
  )
  canReadTargetForUser;

  @override
  Future<bool> mayReceiveMention(
    DatabaseExecutor executor, {
    required String workspaceId,
    required String recipientUserId,
    required LocalRecordCommentTarget target,
    required Stage097MentionContentKind contentKind,
    required String contentId,
    required String? visibilityScopeId,
  }) async {
    final producerSession = identity.authenticatedLocalSession;
    if (producerSession == null ||
        producerSession.workspaceId != workspaceId ||
        workspaceId != target.workspaceId ||
        recipientUserId.trim().isEmpty ||
        recipientUserId.length > 256 ||
        contentId.trim().isEmpty ||
        contentId.length > 256 ||
        (contentKind == Stage097MentionContentKind.internalNote &&
            visibilityScopeId != 'internal') ||
        (contentKind == Stage097MentionContentKind.comment &&
            visibilityScopeId != null)) {
      return false;
    }
    final readAllowed = await canReadTargetForUser(
      executor,
      recipientUserId,
      target,
      visibilityScopeId,
    );
    if (!identical(producerSession, identity.authenticatedLocalSession)) {
      return false;
    }
    return readAllowed;
  }
}

final class _LocalStage097MentionNotificationAdapter
    implements Stage097MentionNotificationPort {
  const _LocalStage097MentionNotificationAdapter(this.repository);

  final Stage081LocalNotificationRepository Function() repository;

  @override
  Future<void> notifyMentionWithin(
    DatabaseExecutor executor, {
    required String workspaceId,
    required String recipientUserId,
    required String sourceEventId,
    required String sourceContentId,
    required Stage097MentionContentKind contentKind,
    required LocalRecordCommentTarget target,
    required String producerUserId,
    required String? visibilityScopeId,
  }) async {
    await repository().triggerExplicitMentionWithin(
      executor as Transaction,
      workspaceId: workspaceId,
      producerUserId: producerUserId,
      recipientUserId: recipientUserId,
      sourceEventId: sourceEventId,
      sourceContentId: sourceContentId,
      contentKind: contentKind == Stage097MentionContentKind.comment
          ? 'comment'
          : 'internal_note',
      visibilityScopeId: visibilityScopeId,
      target: _stage081TargetFromCommentTarget(target),
    );
  }
}

Stage081NotificationTarget _stage081TargetFromCommentTarget(
  LocalRecordCommentTarget target,
) => Stage081NotificationTarget(
  workspaceId: target.workspaceId,
  moduleId: target.moduleId,
  docTypeName: target.docTypeName,
  recordId: target.recordId,
  organizationId: target.scope.organizationId,
  companyId: target.scope.companyId,
  branchId: target.scope.branchId,
);

LocalRecordCommentTarget _commentTargetFromStage081(
  Stage081NotificationTarget target,
) => LocalRecordCommentTarget(
  workspaceId: target.workspaceId,
  moduleId: target.moduleId,
  docTypeName: target.docTypeName,
  recordId: target.recordId,
  scope: RecordScope(
    organizationId: target.organizationId,
    companyId: target.companyId,
    branchId: target.branchId,
  ),
);

bool _rowMatchesMentionTarget(
  Map<String, Object?> row,
  Stage081NotificationTarget target,
) =>
    row['workspace_id'] == target.workspaceId &&
    row['module_id'] == target.moduleId &&
    row['doctype_name'] == target.docTypeName &&
    row['record_id'] == target.recordId &&
    row['organization_id'] == target.organizationId &&
    row['company_id'] == target.companyId &&
    row['branch_id'] == target.branchId;

Stage081NotificationTarget _notificationTargetFromTask(
  String workspaceId,
  LocalTaskTarget target,
) => Stage081NotificationTarget(
  workspaceId: workspaceId,
  moduleId: target.moduleId,
  docTypeName: target.docTypeName,
  recordId: target.recordId,
  organizationId: target.scope.organizationId,
  companyId: target.scope.companyId,
  branchId: target.scope.branchId,
);

bool _sameNotificationTarget(
  Stage081NotificationTarget left,
  Stage081NotificationTarget? right,
) =>
    right != null &&
    left.workspaceId == right.workspaceId &&
    left.moduleId == right.moduleId &&
    left.docTypeName == right.docTypeName &&
    left.recordId == right.recordId &&
    left.organizationId == right.organizationId &&
    left.companyId == right.companyId &&
    left.branchId == right.branchId;

/// Internal local-only page query for the application service.
///
/// Keep offset out of the public LocalExtensionStore package facade. The
/// existing operation port remains responsible for current-session, row and
/// field checks before it applies offset/limit.
extension LocalExtensionStoreInternalRecordPaging on LocalExtensionStore {
  Future<List<LocalExtensionRecord>> listLocalRecordPage({
    required String moduleId,
    required String docTypeName,
    required RecordScope scope,
    String search = '',
    String? filterField,
    String filterContains = '',
    String? sortField,
    bool ascending = true,
    required int offset,
    int limit = 200,
    Set<String>? readableFields,
    LocalRecordCondition? condition,
  }) => _recordOperations.listRecords(
    moduleId: moduleId,
    docTypeName: docTypeName,
    scope: scope,
    search: search,
    filterField: filterField,
    filterContains: filterContains,
    sortField: sortField,
    ascending: ascending,
    offset: offset,
    limit: limit,
    readableFields: readableFields,
    condition: condition,
  );

  Future<LocalRecordQueryResult> queryLocalRecordPage({
    required String moduleId,
    required String docTypeName,
    required RecordScope scope,
    String search = '',
    String? filterField,
    String filterContains = '',
    List<LocalRecordSortTerm> sortTerms = const [],
    String? groupBy,
    required int offset,
    int limit = 200,
    Set<String>? readableFields,
    LocalRecordCondition? condition,
  }) => _recordOperations.queryRecords(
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
}

/// Private package-internal bridge used only by LocalApplicationService.
/// The package barrel hides this function; application callers cannot select
/// the source route or invoke record operations through LocalExtensionStore.
Future<LocalSharedOperationResult> invokeLocalSharedOperationForTrustedPage({
  required LocalExtensionStore store,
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
}) => store._recordOperations.invokeSharedOperation(
  sourceModuleId: sourceModuleId,
  sourceDocTypeName: sourceDocTypeName,
  targetModuleId: targetModuleId,
  targetDocTypeName: targetDocTypeName,
  operationId: operationId,
  operationVersion: operationVersion,
  recordId: recordId,
  scope: scope,
  expectedRevision: expectedRevision,
  values: values,
);

/// Internal-only composition access for authenticated member scenarios.
/// Credentials are verified by the store-owned identity repository; callers
/// cannot provide an actor, session, role, grant, or field mask. The public
/// package barrel explicitly hides this extension.
extension LocalExtensionStoreInternalAuthentication on LocalExtensionStore {
  Future<LocalWorkspaceSession?> internalAuthenticateLocalUser({
    required String username,
    required String password,
  }) => _identity.authenticateLocalUser(username: username, password: password);
}

/// Returns only fields the current local identity may read, for local query
/// choice lists. Each call resolves active metadata and current S043 policy;
/// the result is never cached or accepted as an authorization substitute.
extension LocalExtensionStoreInternalFieldChoices on LocalExtensionStore {
  Future<Set<String>> readableLocalFieldNames({
    required String moduleId,
    required String docTypeName,
  }) async {
    _transactions.ensureOpen();
    return _readAuthorizedSnapshot((transaction) async {
      final definition = DocTypeDefinition.fromJson(
        await _schema.loadActiveDocType(transaction, moduleId, docTypeName),
      );
      final cache = _recordFieldPermissions.enableTransactionMetadataCache
          ? LocalRecordFieldMetadataCache(transaction)
          : null;
      try {
        final readable = <String>{};
        for (final field in definition.fields) {
          if (field.childDocType != null) continue;
          try {
            if (await _recordFieldPermissions.allowsFieldWithin(
              transaction,
              moduleId: moduleId,
              docTypeName: docTypeName,
              fieldPath: field.name,
              operation: 'read',
              metadataCache: cache,
            )) {
              readable.add(field.name);
            }
          } on Object {
            return const <String>{};
          }
        }
        return Set<String>.unmodifiable(readable);
      } finally {
        cache?.dispose();
      }
    });
  }

  /// Current read-authorized scalar and child-field paths used by the S090
  /// layout editor. This projection is not an authorization substitute; the
  /// record query used for every preview applies row and field policy again.
  Future<Set<String>> readableLocalPrintFieldPaths({
    required String moduleId,
    required String docTypeName,
  }) async {
    try {
      return await _readAuthorizedSnapshot(
        (transaction) => _recordRepository.readableFieldPathsWithin(
          transaction,
          moduleId: moduleId,
          docTypeName: docTypeName,
        ),
      );
    } on Object {
      return const <String>{};
    }
  }

  /// Authoring choices are distinct from runtime record readability.
  Future<Set<String>> readablePrintAuthoringFieldPaths({
    required String moduleId,
    required String docTypeName,
  }) async {
    try {
      return await _readAuthorizedSnapshot((transaction) async {
        final snapshot = await _loadExtensionDefinitionSnapshot(
          transaction,
          moduleId,
        );
        if (snapshot.extension.state == ExtensionState.draft) {
          return _newDraftPrintFieldsWithin(transaction, snapshot, docTypeName);
        }
        return _recordRepository.readableFieldPathsWithin(
          transaction,
          moduleId: moduleId,
          docTypeName: docTypeName,
        );
      });
    } on Object {
      return const <String>{};
    }
  }

  /// The record, its child projection and permitted bindings come from one
  /// authorized read transaction. A specified ID is never substituted.
  Future<
    ({
      String recordId,
      Map<String, dynamic> values,
      Set<String> permittedFields,
    })
  >
  readLocalPrintPreviewSnapshot({
    required String moduleId,
    required String docTypeName,
    required RecordScope scope,
    String? recordId,
  }) => _readAuthorizedSnapshot((transaction) async {
    final records = _recordRepository.readSnapshotView(transaction);
    final fields = await records.readableFieldPathsWithin(
      transaction,
      moduleId: moduleId,
      docTypeName: docTypeName,
    );
    final LocalExtensionRecord? record;
    if (recordId == null) {
      final page = await records.queryRecords(
        moduleId: moduleId,
        docTypeName: docTypeName,
        scope: scope,
        limit: 1,
      );
      record = page.records.isEmpty ? null : page.records.first;
    } else {
      record = await records.getRecord(
        moduleId: moduleId,
        docTypeName: docTypeName,
        scope: scope,
        recordId: recordId,
      );
    }
    if (record == null ||
        record.isDeleted ||
        record.authorityState != 'LOCAL_ONLY' ||
        record.pendingCommandId != null) {
      throw const ExtensionStoreException(
        'PRINT_PREVIEW_UNAVAILABLE',
        'The authorized preview record is unavailable.',
      );
    }
    return (
      recordId: record.recordId,
      values: Map<String, dynamic>.unmodifiable(record.values),
      permittedFields: fields,
    );
  });
}

/// Current-session update projection used to make only writable local grid
/// cells interactive. Record writes still pass through the trusted service.
extension LocalExtensionStoreInternalGridFieldChoices on LocalExtensionStore {
  Future<Set<String>> writableLocalGridFieldNames({
    required String moduleId,
    required String docTypeName,
  }) async {
    _transactions.ensureOpen();
    final session = _identity.authenticatedLocalSession;
    if (session == null) return const <String>{};
    try {
      final result = await _transactions.runReadTransaction((transaction) async {
        await _identity.requireLocalPermissionWithin(
          transaction, 'platform.records.update',
        );
        if (!identical(session, _identity.authenticatedLocalSession)) {
          return const <String>{};
        }
        final definition = DocTypeDefinition.fromJson(
          await _schema.loadActiveDocType(transaction, moduleId, docTypeName),
        );
        if (!definition.operations.contains('update')) return const <String>{};
        final cache = _recordFieldPermissions.enableTransactionMetadataCache
            ? LocalRecordFieldMetadataCache(transaction)
            : null;
        try {
          final writable = <String>{};
          for (final field in definition.fields) {
            if (field.type == 'table' ||
                field.childDocType != null ||
                field.readOnly ||
                field.calculation != null) {
              continue;
            }
            if (await _recordFieldPermissions.allowsFieldWithin(
              transaction,
              moduleId: moduleId,
              docTypeName: docTypeName,
              fieldPath: field.name,
              operation: 'update',
              metadataCache: cache,
            )) {
              writable.add(field.name);
            }
          }
          return Set<String>.unmodifiable(writable);
        } finally {
          cache?.dispose();
        }
      });
      return identical(session, _identity.authenticatedLocalSession)
          ? result
          : const <String>{};
    } on Object {
      return const <String>{};
    }
  }
}

final class _Stage093ScheduledReportSnapshot {
  const _Stage093ScheduledReportSnapshot({
    required this.result,
    this.referenceLabels,
    required this.context,
    required this.columns,
    required this.title,
    required this.filterLabels,
    required this.bundle,
    required this.pdfContentMode,
    required this.pdfChartId,
    required this.referenceFieldNames,
    required this.groupKeyIsReference,
    required this.aggregateTotals,
  });

  final LocalSampleReportResult result;
  final Stage086ReferenceLabels? referenceLabels;
  final LocalReportCsvExportContext context;
  final List<LocalReportCsvColumn> columns;
  final String title;
  final Map<String, String> filterLabels;
  final ExtensionBundle bundle;
  final String pdfContentMode;
  final String? pdfChartId;
  final Set<String> referenceFieldNames;
  final bool groupKeyIsReference;
  final Map<String, LocalReportPdfAggregateTotal> aggregateTotals;
}

enum Stage093ReportExecutionState { pending, running, retry, completed, failed }

final class Stage093ReportExecutionListing {
  Stage093ReportExecutionListing({
    required List<Stage093ReportExecutionSnapshot> executions,
    required this.truncated,
  }) : executions = List.unmodifiable(executions);

  final List<Stage093ReportExecutionSnapshot> executions;
  final bool truncated;
}

final class Stage093ReportScheduleListing {
  Stage093ReportScheduleListing({
    required List<LocalScheduleSnapshot> schedules,
    required this.truncated,
  }) : schedules = List.unmodifiable(schedules);

  final List<LocalScheduleSnapshot> schedules;
  final bool truncated;
}

final class Stage093ReportExecutionSnapshot {
  const Stage093ReportExecutionSnapshot({
    required this.eventId,
    required this.scheduleId,
    required this.state,
    required this.attemptCount,
    required this.createdAtUtc,
    required this.updatedAtUtc,
    required this.nextAttemptAtUtc,
    required this.outputFormat,
    required this.lastErrorCode,
  });

  final String eventId;
  final String scheduleId;
  final Stage093ReportExecutionState state;
  final int attemptCount;
  final DateTime createdAtUtc;
  final DateTime updatedAtUtc;
  final DateTime? nextAttemptAtUtc;
  final String outputFormat;
  final String? lastErrorCode;

  factory Stage093ReportExecutionSnapshot.fromRow(Map<String, Object?> row) {
    final outputName = row['output_name'];
    final eventId = row['event_id'];
    final scheduleId = row['schedule_id'];
    final createdAt = row['created_at_utc'];
    final updatedAt = row['updated_at_utc'];
    final stateValue = row['state'];
    final attempts = row['attempt_count'];
    if (outputName is! String ||
        !RegExp(r'^scheduled-[a-f0-9]{64}\.(csv|pdf)$').hasMatch(outputName) ||
        eventId is! String ||
        scheduleId is! String ||
        createdAt is! String ||
        updatedAt is! String ||
        stateValue is! String ||
        attempts is! int) {
      throw const LocalJobHandlerFailure('SCHEDULE_REPORT_STATE_INVALID');
    }
    final parsedState = switch (stateValue) {
      'PENDING' when attempts > 0 && row['next_attempt_at_utc'] is String =>
        Stage093ReportExecutionState.retry,
      'PENDING' => Stage093ReportExecutionState.pending,
      'PUBLISHING'
          when row['claim_at_utc'] == null &&
              row['next_attempt_at_utc'] is String =>
        Stage093ReportExecutionState.retry,
      'PUBLISHING' => Stage093ReportExecutionState.running,
      'COMPLETED' => Stage093ReportExecutionState.completed,
      'FAILED' => Stage093ReportExecutionState.failed,
      _ => throw const LocalJobHandlerFailure('SCHEDULE_REPORT_STATE_INVALID'),
    };
    final nextAttempt = row['next_attempt_at_utc'];
    final lastError = row['last_error_code'];
    return Stage093ReportExecutionSnapshot(
      eventId: eventId,
      scheduleId: scheduleId,
      state: parsedState,
      attemptCount: attempts,
      createdAtUtc: DateTime.parse(createdAt).toUtc(),
      updatedAtUtc: DateTime.parse(updatedAt).toUtc(),
      nextAttemptAtUtc: nextAttempt is String
          ? DateTime.parse(nextAttempt).toUtc()
          : null,
      outputFormat: outputName.endsWith('.csv') ? 'csv' : 'pdf',
      lastErrorCode: lastError is String ? lastError : null,
    );
  }
}

final class _Stage093ReportQueueHandler implements LocalJobHandler {
  const _Stage093ReportQueueHandler(this._store);

  final LocalExtensionStore _store;

  @override
  Future<void> executeWithin(
    Transaction transaction,
    LocalDurableJob job, {
    required String idempotencyKey,
  }) => _store._recordScheduledReportEffectWithin(
    transaction,
    job,
    idempotencyKey,
  );
}

final class _LocalCurrencyAuthorizationAdapter
    implements LocalCurrencyAuthorizationPort {
  const _LocalCurrencyAuthorizationAdapter(this._identity);

  final LocalIdentityRepository _identity;

  @override
  String? get localAuditActorUserId => _identity.localAuditActorUserId;

  @override
  Future<void> requirePermission(
    DatabaseExecutor executor,
    String permission,
  ) => _identity.requireLocalPermissionWithin(executor, permission);
}

final class _LocalAggregateReadSnapshotAdapter
    implements LocalAggregateReadSnapshotPort {
  const _LocalAggregateReadSnapshotAdapter(this._store);
  final LocalExtensionStore _store;

  @override
  Future<T> read<T>(
    Future<T> Function(LocalDataAggregationService service) action,
  ) => _store._readAuthorizedSnapshot((transaction) {
    final records = _store._recordRepository.readSnapshotView(transaction);
    return action(
      LocalDataAggregationService(
        records: records,
        fieldAuthorization: _LocalAggregateFieldAuthorizationAdapter(
          _store._identity,
          _store._recordFieldPermissions,
          transaction: transaction,
          records: records,
        ),
        metadata: _LocalAggregateMetadataAdapter(
          _store,
          transaction: transaction,
        ),
      ),
    );
  });
}

final class _LocalAggregateFieldAuthorizationAdapter
    implements LocalAggregateFieldAuthorizationPort {
  const _LocalAggregateFieldAuthorizationAdapter(
    this._identity,
    this._fieldPermissions, {
    this.transaction,
    this.records,
  });

  final LocalIdentityRepository _identity;
  final LocalRecordFieldPermissionsRepository _fieldPermissions;
  final Transaction? transaction;
  final LocalRecordRepository? records;

  @override
  Future<void> requireReadableFields({
    required String moduleId,
    required String docTypeName,
    required RecordScope scope,
    required Set<String> fieldNames,
  }) async {
    final tx = transaction;
    if (tx != null) {
      final readable = await records!.readableFieldPathsWithin(
        tx,
        moduleId: moduleId,
        docTypeName: docTypeName,
      );
      if (!readable.containsAll(fieldNames)) {
        throw const ExtensionStoreException(
          'LOCAL_FIELD_PERMISSION_DENIED',
          'The requested local field operation is unavailable.',
        );
      }
      for (final fieldName in fieldNames) {
        if (!await _fieldPermissions.allowsFieldWithin(
          tx,
          moduleId: moduleId,
          docTypeName: docTypeName,
          fieldPath: fieldName,
          operation: 'read',
        )) {
          throw const ExtensionStoreException(
            'LOCAL_FIELD_PERMISSION_DENIED',
            'The requested local field operation is unavailable.',
          );
        }
      }
      return;
    }
    await _identity.requireLocalPermission('platform.records.read');
    for (final fieldName in fieldNames) {
      if (!await _fieldPermissions.allowsField(
        moduleId: moduleId,
        docTypeName: docTypeName,
        fieldPath: fieldName,
        operation: 'read',
      )) {
        throw const ExtensionStoreException(
          'LOCAL_FIELD_PERMISSION_DENIED',
          'The requested local field operation is unavailable.',
        );
      }
    }
  }
}

/// Resolves aggregate sources from active installed metadata and dependencies.
final class _LocalAggregateMetadataAdapter
    implements LocalAggregateMetadataPort, LocalReportAggregateMetadataPort {
  const _LocalAggregateMetadataAdapter(this._store, {this.transaction});

  final LocalExtensionStore _store;
  final Transaction? transaction;

  Future<void> _requirePermission(String permission) {
    final tx = transaction;
    return tx == null
        ? _store._identity.requireLocalPermission(permission)
        : _store._identity.requireLocalPermissionWithin(tx, permission);
  }

  Future<LocalExtension?> _extension(String moduleId) {
    final tx = transaction;
    return tx == null
        ? _store.getExtension(moduleId)
        : _store._getExtensionWithin(tx, moduleId);
  }

  Future<ExtensionBundle> _bundle(String moduleId) {
    final tx = transaction;
    return tx == null
        ? _store.readInstalledBundle(moduleId)
        : _store._readInstalledBundleWithin(tx, moduleId);
  }

  Future<T> _withExecutor<T>(Future<T> Function(DatabaseExecutor) action) {
    final tx = transaction;
    return tx == null
        ? _store._transactions.withDatabaseExecutor(action)
        : action(tx);
  }

  @override
  Future<LocalResolvedAggregateMetadata> resolve({
    required String moduleId,
    required String docTypeName,
    required RecordScope scope,
    required AggregateQueryPlan plan,
  }) => _resolve(
    moduleId: moduleId,
    docTypeName: docTypeName,
    scope: scope,
    plan: plan,
  );

  @override
  Future<LocalResolvedAggregateMetadata> resolveReport({
    required String moduleId,
    required String docTypeName,
    required RecordScope scope,
    required AggregateQueryPlan plan,
    required ReportDefinition report,
  }) => _resolve(
    moduleId: moduleId,
    docTypeName: docTypeName,
    scope: scope,
    plan: plan,
    report: report,
  );

  Future<LocalResolvedAggregateMetadata> _resolve({
    required String moduleId,
    required String docTypeName,
    required RecordScope scope,
    required AggregateQueryPlan plan,
    ReportDefinition? report,
  }) async {
    _store._ensureOpen();
    scope.validate();
    await _requirePermission('platform.extensions.read');
    await _requirePermission('platform.records.read');
    final extension = await _extension(moduleId);
    if (extension == null ||
        !extension.isInstalled ||
        extension.state != ExtensionState.active) {
      throw const ContractError(
        'INVALID_AGGREGATE',
        'Aggregate source metadata is unavailable.',
      );
    }
    final bundle = await _bundle(moduleId);
    if (bundle.moduleId != moduleId ||
        bundle.version != extension.version ||
        !bundle.docTypes.any((item) => item.name == docTypeName)) {
      throw const ContractError(
        'INVALID_AGGREGATE',
        'Aggregate source metadata is unavailable.',
      );
    }
    final installedModuleVersions = <String, String>{moduleId: bundle.version};
    final dependencyDocTypes = <String, Set<String>>{};
    final dependencyBundles = <String, ExtensionBundle>{};
    final referencedModules = <String, Set<String>>{};
    if (report != null) {
      final installedReports = bundle.reports
          .where((item) => item.id == report.id)
          .toList(growable: false);
      if (report.moduleId != moduleId ||
          report.docType != docTypeName ||
          installedReports.length != 1 ||
          canonicalJson(installedReports.single.toJson()) !=
              canonicalJson(report.toJson())) {
        throw const ContractError(
          'INVALID_AGGREGATE',
          'The report is not the exact active installed definition.',
        );
      }
      for (final join in report.relationshipJoins) {
        for (final endpoint in [
          (join.fromModuleId, join.fromDocType),
          (join.toModuleId, join.toDocType),
        ]) {
          referencedModules
              .putIfAbsent(endpoint.$1, () => <String>{})
              .add(endpoint.$2);
        }
      }
      final externalModules =
          referencedModules.keys.where((id) => id != moduleId).toList()..sort();
      for (final dependencyId in externalModules) {
        final minimum = report.dependencyVersions[dependencyId];
        if (minimum == null ||
            bundle.dependencyVersions[dependencyId] != minimum ||
            !bundle.manifest.dependencies.contains(dependencyId)) {
          throw const ContractError(
            'INVALID_AGGREGATE',
            'A report relationship is outside its declared package dependencies.',
          );
        }
        final dependency = await _extension(dependencyId);
        if (dependency == null ||
            !dependency.isInstalled ||
            dependency.state != ExtensionState.active) {
          throw const ContractError(
            'INVALID_AGGREGATE',
            'A report relationship dependency is not active.',
          );
        }
        final dependencyBundle = await _bundle(dependencyId);
        if (dependencyBundle.moduleId != dependencyId ||
            dependencyBundle.version != dependency.version ||
            compareSemver(dependencyBundle.version, minimum) < 0) {
          throw const ContractError(
            'INVALID_AGGREGATE',
            'A report relationship dependency version is incompatible.',
          );
        }
        final referencedTypes = referencedModules[dependencyId]!;
        if (referencedTypes.any(
          (name) => !dependencyBundle.manifest.docTypes.contains(name),
        )) {
          throw const ContractError(
            'INVALID_AGGREGATE',
            'A report relationship DocType is not declared by its dependency.',
          );
        }
        dependencyDocTypes[dependencyId] = referencedTypes;
        dependencyBundles[dependencyId] = dependencyBundle;
        installedModuleVersions[dependencyId] = dependencyBundle.version;
      }
    }
    final packages = <String, ExtensionBundle>{
      moduleId: bundle,
      ...dependencyBundles,
    };
    final requested = <String, Set<String>>{
      moduleId: report == null
          ? bundle.docTypes.map((item) => item.name).toSet()
          : <String>{
              docTypeName,
              for (final join in report.relationshipJoins)
                if (join.fromModuleId == moduleId) join.fromDocType,
              for (final join in report.relationshipJoins)
                if (join.toModuleId == moduleId) join.toDocType,
            },
      ...dependencyDocTypes,
    };
    final definitions = await _withExecutor((executor) async {
      final loaded = <DocTypeDefinition>[];
      for (final entry in requested.entries) {
        final package = packages[entry.key]!;
        for (final name in entry.value) {
          final declared = package.docTypes
              .where((item) => item.name == name)
              .toList(growable: false);
          if (declared.length != 1 ||
              !package.manifest.docTypes.contains(name)) {
            throw const ContractError(
              'INVALID_AGGREGATE',
              'A report relationship DocType is not declared by its package.',
            );
          }
          final activeJson = await _store._schema.loadActiveDocType(
            executor,
            entry.key,
            name,
          );
          final definition = DocTypeDefinition.fromJson(activeJson);
          if (definition.moduleId != entry.key ||
              definition.name != name ||
              canonicalJson(activeJson) !=
                  canonicalJson(
                    package.docTypeJson.singleWhere(
                      (json) => json['name'] == name,
                    ),
                  )) {
            throw const ContractError(
              'INVALID_AGGREGATE',
              'Active DocType metadata does not match its installed package.',
            );
          }
          loaded.add(definition);
        }
      }
      return loaded;
    });
    final definitionsByEndpoint = {
      for (final definition in definitions)
        '${definition.moduleId}/${definition.name}': definition,
    };
    if (definitionsByEndpoint.length != definitions.length ||
        !definitionsByEndpoint.containsKey('$moduleId/$docTypeName')) {
      throw const ContractError(
        'INVALID_AGGREGATE',
        'Aggregate source metadata is unavailable.',
      );
    }
    final tableByEndpoint = <String, String>{};
    final tableDefinitions = <AggregateTableDefinition>[];
    final fieldNamesByEndpoint = <String, Map<String, String>>{};
    for (final definition in definitions) {
      final endpoint = '${definition.moduleId}/${definition.name}';
      final tableName = definition.moduleId == moduleId
          ? _aggregateTableName(definition.name)
          : 'dep_${sha256.convert(utf8.encode(endpoint)).toString().substring(0, 24)}';
      if (!RegExp(r'^[a-z][a-z0-9_]{0,63}$').hasMatch(tableName) ||
          tableByEndpoint.values.contains(tableName)) {
        throw const ContractError(
          'INVALID_AGGREGATE',
          'Active DocType names collide in the aggregate schema.',
        );
      }
      final fields = <AggregateFieldDefinition>[];
      final fieldNames = <String, String>{};
      for (final field in definition.fields) {
        final type = _aggregateFieldType(field.type);
        if (type == null || field.childDocType != null) continue;
        final aggregateName = _aggregateFieldName(field.name);
        if (!RegExp(r'^[a-z][a-z0-9_]{0,63}$').hasMatch(aggregateName)) {
          continue;
        }
        if (fieldNames.containsKey(aggregateName)) {
          throw const ContractError(
            'INVALID_AGGREGATE',
            'Active field names collide after aggregate normalization.',
          );
        }
        fields.add(
          AggregateFieldDefinition(
            name: aggregateName,
            type: type,
            decimalScale: type == AggregateFieldType.decimal
                ? field.precision
                : null,
          ),
        );
        fieldNames[aggregateName] = field.name;
      }
      if (fields.isEmpty) continue;
      tableByEndpoint[endpoint] = tableName;
      tableDefinitions.add(
        AggregateTableDefinition(name: tableName, fields: fields),
      );
      fieldNamesByEndpoint[endpoint] = fieldNames;
    }
    final sourceTable = tableByEndpoint['$moduleId/$docTypeName'];
    if (sourceTable == null || plan.sourceTable != sourceTable) {
      throw const ContractError(
        'INVALID_AGGREGATE',
        'Aggregate source table is not declared by the active local adapter.',
      );
    }
    final joins = <AggregateJoinDefinition>[];
    if (report != null) {
      for (final binding in report.relationshipJoins) {
        final fromEndpoint = '${binding.fromModuleId}/${binding.fromDocType}';
        final toEndpoint = '${binding.toModuleId}/${binding.toDocType}';
        final fromTable = tableByEndpoint[fromEndpoint];
        final toTable = tableByEndpoint[toEndpoint];
        final fromFields = fieldNamesByEndpoint[fromEndpoint];
        final toFields = fieldNamesByEndpoint[toEndpoint];
        final fromField = _aggregateFieldName(binding.fromField);
        final toField = binding.toField == aggregateRecordIdJoinKey
            ? aggregateRecordIdJoinKey
            : _aggregateFieldName(binding.toField);
        if (fromTable == null ||
            toTable == null ||
            fromFields == null ||
            toFields == null ||
            !fromFields.containsKey(fromField) ||
            (toField != aggregateRecordIdJoinKey &&
                !toFields.containsKey(toField))) {
          throw const ContractError(
            'INVALID_AGGREGATE',
            'A report relationship field is not present in the trusted schema.',
          );
        }
        joins.add(
          AggregateJoinDefinition(
            id: binding.id,
            fromTable: fromTable,
            fromField: fromField,
            toTable: toTable,
            toField: toField,
            maxMatches: 1,
          ),
        );
      }
    } else {
      for (final definition in definitions) {
        final endpoint = '${definition.moduleId}/${definition.name}';
        final fromTable = tableByEndpoint[endpoint];
        final fromFields = fieldNamesByEndpoint[endpoint];
        if (fromTable == null || fromFields == null) continue;
        for (final field in definition.fields.where(
          (field) => field.type == 'reference' && field.referenceTo != null,
        )) {
          final targetModuleId = field.referenceModuleId ?? definition.moduleId;
          final targetEndpoint = '$targetModuleId/${field.referenceTo}';
          final targetTable = tableByEndpoint[targetEndpoint];
          if (targetTable == null) continue;
          final digest = sha256
              .convert(
                utf8.encode('$endpoint.${field.name}->${field.referenceTo}'),
              )
              .toString();
          final fromField = _aggregateFieldName(field.name);
          if (!fromFields.containsKey(fromField)) continue;
          joins.add(
            AggregateJoinDefinition(
              id: 'ref_${digest.substring(0, 32)}',
              fromTable: fromTable,
              fromField: fromField,
              toTable: targetTable,
              toField: aggregateRecordIdJoinKey,
              maxMatches: 1,
            ),
          );
        }
      }
    }
    return LocalResolvedAggregateMetadata(
      schema: AggregateSchema(tables: tableDefinitions, joins: joins),
      sources: [
        for (final definition in definitions)
          if (tableByEndpoint['${definition.moduleId}/${definition.name}']
              case final tableName?)
            LocalAggregateSourceBinding(
              tableName: tableName,
              moduleId: definition.moduleId,
              docTypeName: definition.name,
              scope: scope,
              fieldNames:
                  fieldNamesByEndpoint['${definition.moduleId}/${definition.name}']!,
            ),
      ],
      tablesByModuleAndDocType: tableByEndpoint,
      installedModuleVersions: installedModuleVersions,
    );
  }

  static AggregateFieldType? _aggregateFieldType(String type) => switch (type) {
    'text' ||
    'long_text' ||
    'enum' ||
    'date' ||
    'datetime' ||
    'reference' => AggregateFieldType.text,
    'integer' => AggregateFieldType.integer,
    'decimal' => AggregateFieldType.decimal,
    'boolean' => AggregateFieldType.boolean,
    'currency' => AggregateFieldType.money,
    _ => null,
  };

  static String _aggregateFieldName(String name) => name
      .replaceAllMapped(
        RegExp(r'[A-Z]'),
        (match) => '_${match[0]!.toLowerCase()}',
      )
      .toLowerCase();

  static String _aggregateTableName(String docTypeName) =>
      docTypeName.toLowerCase();
}
