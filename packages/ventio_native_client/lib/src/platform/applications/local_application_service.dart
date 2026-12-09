import 'dart:io';

import 'package:sqflite_common/sqlite_api.dart';
import 'package:ventio_core/ventio_core.dart';

import '../../application_manager/local_customization_package.dart';
import '../../application_manager/local_application_templates.dart';
import '../../application_manager/local_application_cloning.dart';

import '../../application_manager/local_extension_store.dart';
import '../../applications/local_application_navigation_catalog.dart';
import '../../database/app_database.dart';
import '../../diagnostics/local_diagnostics.dart';
import '../../records/local_record_models.dart';
import '../../records/local_business_rule_models.dart';
import '../attachments/local_record_attachment_service.dart';
import '../backup/local_workspace_backup_service.dart';
import '../backup/local_workspace_restore_service.dart';
import '../../records/local_record_condition.dart';
import '../../records/local_data_mapping_executor.dart';
import 'local_sample_report_service.dart';

class LocalApplicationRemovalPreview {
  const LocalApplicationRemovalPreview({
    required this.impact,
    required this.attachmentCount,
  });

  final LocalExtensionRemovalImpact impact;
  final int attachmentCount;

  bool get canPurgeRecords =>
      impact.state != ExtensionState.active &&
      !impact.hasDependents &&
      attachmentCount == 0;
}

class LocalApplicationPurgeResult {
  const LocalApplicationPurgeResult({
    required this.purgedRecordCount,
    required this.verifiedArchive,
  });

  final int purgedRecordCount;
  final LocalWorkspaceBackupResult verifiedArchive;
}

/// Application-facing boundary for local extension and record use cases.
/// Persistence and transaction rules remain in [LocalExtensionStore].
class LocalApplicationService {
  const LocalApplicationService(
    this._repository, {
    this.diagnosticEventSource,
    this.databaseFactory,
    this.attachmentRoot,
    this.supportDirectory,
  }) : _trustedPageRoute = null;

  LocalApplicationService.forTrustedLocalPageRoute(
    LocalExtensionStore repository, {
    required LocalTrustedPageRouteContext pageContext,
    this.diagnosticEventSource,
  }) : _repository = repository,
       databaseFactory = null,
       attachmentRoot = null,
       supportDirectory = null,
       _trustedPageRoute = pageContext;

  final LocalExtensionStore _repository;
  final DiagnosticEventSource? diagnosticEventSource;
  final DatabaseFactory? databaseFactory;
  final Directory? attachmentRoot;
  final Directory? supportDirectory;
  final LocalTrustedPageRouteContext? _trustedPageRoute;

  Future<LocalRecordAttachmentService> _openAttachmentService() {
    final factory = databaseFactory;
    final root = attachmentRoot;
    if (factory != null && root != null) {
      return LocalRecordAttachmentService.open(
        records: _repository,
        factory: factory,
        root: root,
      );
    }
    return LocalRecordAttachmentService.openDefault(records: _repository);
  }

  Future<T> _observe<T>(
    LocalDiagnosticOperation operation,
    Future<T> Function() action,
  ) async {
    try {
      return await action();
    } on Object catch (failure, stackTrace) {
      await recordLocalDiagnosticFailure(
        source: diagnosticEventSource,
        operation: operation,
        failure: failure,
        stackTrace: stackTrace,
      );
      Error.throwWithStackTrace(failure, stackTrace);
    }
  }

  Future<List<LocalExtension>> listExtensions() => _observe(
    LocalDiagnosticOperation.applicationRead,
    _repository.listExtensions,
  );

  Future<LocalExtension?> getExtension(String moduleId) => _observe(
    LocalDiagnosticOperation.applicationRead,
    () => _repository.getExtension(moduleId),
  );

  /// Explicitly recovers a bounded batch of pending local lifecycle events.
  /// Callers decide when to invoke this; it is never run on store open or by a
  /// background worker.
  Future<LocalLifecycleRecoverySummary> recoverPendingLifecycleEvents({
    required int maxDeliveries,
  }) => _observe(
    LocalDiagnosticOperation.recordWrite,
    () => _repository.recoverPendingLifecycleEvents(
      maxDeliveries: maxDeliveries,
    ),
  );

  Future<void> createExtension({
    required String moduleId,
    required String displayName,
    required String description,
    String version = '0.1.0',
    Map<String, String> dependencies = const {},
  }) => _observe(
    LocalDiagnosticOperation.applicationWrite,
    () => _repository.createExtension(
      moduleId: moduleId,
      displayName: displayName,
      description: description,
      version: version,
      dependencies: dependencies,
    ),
  );

  Future<void> updateExtensionDetails({
    required String moduleId,
    required String displayName,
    required String description,
    required String version,
    required Map<String, String> dependencies,
  }) => _observe(
    LocalDiagnosticOperation.applicationWrite,
    () => _repository.updateExtensionDetails(
      moduleId: moduleId,
      displayName: displayName,
      description: description,
      version: version,
      dependencies: dependencies,
    ),
  );

  Future<LocalExtensionRelease> releaseExtensionVersion(String moduleId) =>
      _observe(
        LocalDiagnosticOperation.applicationWrite,
        () => _repository.releaseExtensionVersion(moduleId),
      );

  Future<List<LocalExtensionRelease>> listExtensionVersions(String moduleId) =>
      _observe(
        LocalDiagnosticOperation.applicationRead,
        () => _repository.listExtensionVersions(moduleId),
      );

  Future<LocalExtensionRelease?> getExtensionVersion(
    String moduleId,
    String version,
  ) => _observe(
    LocalDiagnosticOperation.applicationRead,
    () => _repository.getExtensionVersion(moduleId, version),
  );

  Future<LocalDependencyPreview> previewDependencyActivation(
    String moduleId, {
    Map<String, String>? dependencies,
  }) => _observe(
    LocalDiagnosticOperation.applicationRead,
    () => _repository.previewDependencyActivation(
      moduleId,
      dependencies: dependencies,
    ),
  );

  Future<List<Map<String, dynamic>>> listDocTypes(String moduleId) => _observe(
    LocalDiagnosticOperation.applicationRead,
    () => _repository.listDocTypes(moduleId),
  );

  Future<Map<String, dynamic>?> getDocType(
    String moduleId,
    String docTypeName,
  ) => _observe(
    LocalDiagnosticOperation.applicationRead,
    () => _repository.getDocType(moduleId, docTypeName),
  );

  Future<void> saveDocType(Map<String, dynamic> metadata) => _observe(
    LocalDiagnosticOperation.applicationWrite,
    () => _repository.saveDocType(metadata),
  );

  Future<LocalSchemaChangePreview> previewDocTypeUpgrade(
    Map<String, dynamic> metadata,
  ) => _observe(
    LocalDiagnosticOperation.applicationRead,
    () => _repository.previewDocTypeUpgrade(metadata),
  );

  Future<void> saveReportDefinition({
    required String moduleId,
    required Map<String, dynamic> metadata,
  }) => _observe(
    LocalDiagnosticOperation.applicationWrite,
    () => _repository.saveReportDefinition(
      moduleId: moduleId,
      metadata: metadata,
    ),
  );

  Future<void> savePrintFormatDefinition({
    required String moduleId,
    required Map<String, dynamic> metadata,
  }) => _observe(
    LocalDiagnosticOperation.applicationWrite,
    () => _repository.savePrintFormatDefinition(
      moduleId: moduleId,
      metadata: metadata,
    ),
  );

  Future<ExtensionBundle> exportBundle(String moduleId) => _observe(
    LocalDiagnosticOperation.packageRead,
    () => _repository.exportBundle(moduleId),
  );

  Future<Map<String, dynamic>> exportLocalPackage(String moduleId) => _observe(
    LocalDiagnosticOperation.packageRead,
    () => _repository.exportLocalPackage(moduleId),
  );

  ExtensionBundle parseLocalPackage(
    Map<String, dynamic> source, {
    bool allowLegacyWithoutChecksum = false,
  }) => _repository.parseLocalPackage(
    source,
    allowLegacyWithoutChecksum: allowLegacyWithoutChecksum,
  );

  Future<ExtensionBundle> readInstalledBundle(String moduleId) => _observe(
    LocalDiagnosticOperation.packageRead,
    () => _repository.readInstalledBundle(moduleId),
  );

  Future<ExtensionBundle> previewCustomizationImport(
    Map<String, dynamic> source,
  ) => _observe(LocalDiagnosticOperation.packageRead, () async {
    final package = LocalCustomizationPackage.fromJson(source);
    final base = await _repository.readInstalledBundle(
      package.overlay.moduleId,
    );
    return package.previewApply(base);
  });

  Future<LocalCustomizationEntry> importCustomization(
    Map<String, dynamic> source,
  ) => _observe(
    LocalDiagnosticOperation.packageWrite,
    () => _repository.importCustomization(source),
  );

  Future<List<LocalCustomizationEntry>> listCustomizations(String moduleId) =>
      _observe(
        LocalDiagnosticOperation.packageRead,
        () => _repository.listCustomizations(moduleId),
      );

  Future<void> setCustomizationEnabled({
    required String moduleId,
    required String customizationId,
    required bool enabled,
  }) => _observe(
    LocalDiagnosticOperation.packageWrite,
    () => _repository.setCustomizationEnabled(
      moduleId: moduleId,
      customizationId: customizationId,
      enabled: enabled,
    ),
  );

  Future<void> installBundle(ExtensionBundle bundle) => _observe(
    LocalDiagnosticOperation.packageWrite,
    () => _repository.installBundle(bundle),
  );

  Future<void> instantiateTemplate({
    required String templateId,
    required String moduleId,
    required String displayName,
  }) {
    final bundle = LocalApplicationTemplateCatalog.byId(
      templateId,
    ).instantiate(moduleId: moduleId, displayName: displayName);
    return _observe(
      LocalDiagnosticOperation.packageWrite,
      () => _repository.installBundle(bundle, requireNewApplication: true),
    );
  }

  Future<LocalApplicationCloneResult> previewApplicationClone({
    required String sourceModuleId,
    required String moduleId,
    required String displayName,
  }) => _observe(LocalDiagnosticOperation.packageRead, () async {
    final source = await _repository.exportBundle(sourceModuleId);
    final overlays = await _repository.listCustomizations(sourceModuleId);
    return LocalApplicationCloner.clone(
      source: source,
      moduleId: moduleId,
      displayName: displayName,
      unsupportedMappings: overlays.isEmpty
          ? const []
          : const [
              'Customization overlays are stored separately and must be exported/reimported through the S032 overlay flow.',
            ],
    );
  });

  Future<LocalApplicationCloneResult> cloneApplication({
    required String sourceModuleId,
    required String moduleId,
    required String displayName,
  }) async {
    final result = await previewApplicationClone(
      sourceModuleId: sourceModuleId,
      moduleId: moduleId,
      displayName: displayName,
    );
    await _observe(
      LocalDiagnosticOperation.packageWrite,
      () =>
          _repository.installBundle(result.bundle, requireNewApplication: true),
    );
    return result;
  }

  Future<void> installLocalPackage(
    Map<String, dynamic> source, {
    bool allowLegacyWithoutChecksum = false,
  }) => _observe(
    LocalDiagnosticOperation.packageWrite,
    () => _repository.installLocalPackage(
      source,
      allowLegacyWithoutChecksum: allowLegacyWithoutChecksum,
    ),
  );

  Future<LocalPackageUpdatePreview> previewLocalPackageUpdate(
    Map<String, dynamic> source, {
    bool allowLegacyWithoutChecksum = false,
  }) => _observe(
    LocalDiagnosticOperation.packageRead,
    () => _repository.previewLocalPackageUpdate(
      source,
      allowLegacyWithoutChecksum: allowLegacyWithoutChecksum,
    ),
  );

  Future<LocalExtensionUpdateRecoveryPoint?> getLatestUpdateRecoveryPoint(
    String moduleId,
  ) => _observe(
    LocalDiagnosticOperation.packageRead,
    () => _repository.getLatestUpdateRecoveryPoint(moduleId),
  );

  Future<LocalExtensionRollbackPreview> previewLocalExtensionRollback(
    String moduleId, {
    String? recoveryId,
  }) => _observe(
    LocalDiagnosticOperation.packageRead,
    () => _repository.previewLocalExtensionRollback(
      moduleId,
      recoveryId: recoveryId,
    ),
  );

  Future<void> rollbackLocalExtensionUpdate(
    String moduleId, {
    required String recoveryId,
  }) => _observe(
    LocalDiagnosticOperation.packageWrite,
    () => _repository.rollbackLocalExtensionUpdate(
      moduleId,
      recoveryId: recoveryId,
    ),
  );

  Future<LocalWorkspaceBackupResult> createLocalBackup({
    required Directory destinationParent,
    DatabaseFactory? databaseFactory,
  }) => _observe(LocalDiagnosticOperation.applicationWrite, () async {
    final attachments = await _openAttachmentService();
    try {
      return await LocalWorkspaceBackupService(
        factory: databaseFactory ?? databaseFactoryForCurrentPlatform(),
      ).create(
        records: _repository,
        attachments: attachments,
        destinationParent: destinationParent,
      );
    } finally {
      await attachments.close();
    }
  });

  Future<void> rebaseCustomizations(String moduleId) => _observe(
    LocalDiagnosticOperation.packageWrite,
    () => _repository.rebaseCustomizations(moduleId),
  );

  Future<void> preflightLocalRestore({
    required Directory backup,
    DatabaseFactory? databaseFactory,
  }) => _observe(LocalDiagnosticOperation.applicationRead, () async {
    _repository.requireAuthenticatedLocalOwner();
    final supportDirectory = await ventioApplicationSupportDirectory();
    await LocalWorkspaceRestoreService(
      factory: databaseFactory ?? databaseFactoryForCurrentPlatform(),
    ).preflight(backup: backup, supportDirectory: supportDirectory);
  });

  Future<void> activate(String moduleId) => _observe(
    LocalDiagnosticOperation.packageWrite,
    () => _repository.activate(moduleId),
  );

  Future<void> disable(String moduleId) => _observe(
    LocalDiagnosticOperation.packageWrite,
    () => _repository.disable(moduleId),
  );

  Future<void> remove(String moduleId) => _observe(
    LocalDiagnosticOperation.packageWrite,
    () => _repository.remove(moduleId),
  );

  Future<void> uninstall(String moduleId) => _observe(
    LocalDiagnosticOperation.packageWrite,
    () => _repository.uninstall(moduleId),
  );

  Future<LocalApplicationRemovalPreview> previewExtensionRemoval(
    String moduleId,
  ) => _observe(LocalDiagnosticOperation.applicationRead, () async {
    final impact = await _repository.previewExtensionRemoval(moduleId);
    final attachments = await _openAttachmentService();
    try {
      return LocalApplicationRemovalPreview(
        impact: impact,
        attachmentCount: await attachments.countForApplication(moduleId),
      );
    } finally {
      await attachments.close();
    }
  });

  /// Creates and verifies a complete workspace archive before the explicit
  /// business-record purge. Attachments must be separately removed through
  /// their record-scoped workflow; otherwise they remain retained and purge is
  /// refused.
  Future<LocalApplicationPurgeResult> purgeExtensionRecords({
    required String moduleId,
    required Directory archiveParent,
    required bool confirmed,
  }) => _observe(LocalDiagnosticOperation.applicationWrite, () async {
    await _repository.requireLocalOwnerAuthority();
    final preview = await previewExtensionRemoval(moduleId);
    if (!preview.canPurgeRecords) {
      throw ExtensionStoreException(
        preview.impact.hasDependents
            ? 'DEPENDENT_APPLICATIONS'
            : preview.attachmentCount != 0
            ? 'ATTACHMENTS_RETAINED'
            : preview.impact.state == ExtensionState.active
            ? 'DISABLE_BEFORE_PURGE'
            : 'PURGE_BLOCKED',
        'Resolve dependencies, disable the application, and preserve its attachments before purging records.',
      );
    }
    if (!confirmed) {
      throw const ExtensionStoreException(
        'PURGE_CONFIRMATION_REQUIRED',
        'Explicit confirmation is required to purge local application records.',
      );
    }
    final attachments = await _openAttachmentService();
    late final LocalWorkspaceBackupResult archive;
    try {
      archive =
          await LocalWorkspaceBackupService(
            factory: databaseFactory ?? databaseFactoryForCurrentPlatform(),
          ).create(
            records: _repository,
            attachments: attachments,
            destinationParent: archiveParent,
          );
    } finally {
      await attachments.close();
    }
    final supportDirectory =
        this.supportDirectory ?? await ventioApplicationSupportDirectory();
    await LocalWorkspaceRestoreService(
      factory: databaseFactory ?? databaseFactoryForCurrentPlatform(),
    ).preflight(backup: archive.directory, supportDirectory: supportDirectory);
    final attachmentRecheck = await _openAttachmentService();
    try {
      if (await attachmentRecheck.countForApplication(moduleId) != 0) {
        throw const ExtensionStoreException(
          'ATTACHMENTS_RETAINED',
          'Remove application attachments before purging its records.',
        );
      }
    } finally {
      await attachmentRecheck.close();
    }
    final purged = await _repository.purgeExtensionRecords(
      moduleId,
      confirmed: confirmed,
      verifiedArchive: archive.directory,
    );
    return LocalApplicationPurgeResult(
      purgedRecordCount: purged,
      verifiedArchive: archive,
    );
  });

  Future<LocalExtensionRecord?> getRecord({
    required String moduleId,
    required String docTypeName,
    required String recordId,
    required RecordScope scope,
  }) => _observe(
    LocalDiagnosticOperation.recordRead,
    () => _repository.getRecord(
      moduleId: moduleId,
      docTypeName: docTypeName,
      recordId: recordId,
      scope: scope,
    ),
  );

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
  }) => _observe(
    LocalDiagnosticOperation.recordRead,
    () => _repository.listLocalRecordPage(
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
    ),
  );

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
  }) => _observe(
    LocalDiagnosticOperation.recordRead,
    () => _repository.queryLocalRecordPage(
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
    ),
  );

  /// Returns the current local S043 read policy's readable top-level fields.
  ///
  /// The policy is evaluated by the store using its authenticated identity;
  /// callers cannot provide an actor or a caller-computed mask. An unknown
  /// policy is omitted by the internal store bridge.
  Future<Set<String>> listReadableLocalFields({
    required String moduleId,
    required String docTypeName,
  }) => _observe(
    LocalDiagnosticOperation.recordRead,
    () => _repository.readableLocalFieldNames(
      moduleId: moduleId,
      docTypeName: docTypeName,
    ),
  );

  /// Recheck current field policy before exposing a report filter or result.
  /// Record a sanitized denial even when the UI stops before report execution.
  Future<Set<String>> requireReadableReportFields({
    required String moduleId,
    required String docTypeName,
    required Iterable<String> requiredFields,
  }) => _observe(LocalDiagnosticOperation.recordRead, () async {
    final fields = List<String>.of(requiredFields);
    final readable = await _repository.readableLocalFieldNames(
      moduleId: moduleId,
      docTypeName: docTypeName,
    );
    if (fields.any((field) => !readable.contains(field))) {
      throw const ExtensionStoreException(
        'LOCAL_FIELD_PERMISSION_DENIED',
        'The requested local field operation is unavailable.',
      );
    }
    return Set<String>.unmodifiable(readable);
  });

  Future<LocalSampleReportResult> runLocalReport({
    required String moduleId,
    required String reportId,
    required RecordScope scope,
    Map<String, Object?> filters = const {},
  }) => _observe(
    LocalDiagnosticOperation.recordRead,
    () => LocalSampleReportService(_repository).run(
      moduleId: moduleId,
      reportId: reportId,
      scope: scope,
      filters: filters,
    ),
  );

  Future<List<LocalExtensionRecord>> getHierarchyDescendants({
    required String moduleId,
    required String docTypeName,
    required String recordId,
    required RecordScope scope,
    Set<String>? readableFields,
  }) => _observe(
    LocalDiagnosticOperation.applicationRead,
    () => _repository.getHierarchyDescendants(
      moduleId: moduleId,
      docTypeName: docTypeName,
      recordId: recordId,
      scope: scope,
      readableFields: readableFields,
    ),
  );

  Future<List<LocalExtensionRecord>> listHierarchyParentCandidates({
    required String moduleId,
    required String docTypeName,
    required RecordScope scope,
    String? currentRecordId,
  }) => _observe(
    LocalDiagnosticOperation.applicationRead,
    () => _repository.listHierarchyParentCandidates(
      moduleId: moduleId,
      docTypeName: docTypeName,
      scope: scope,
      currentRecordId: currentRecordId,
    ),
  );

  Future<LocalExtensionRecord> createRecord({
    required String moduleId,
    required String docTypeName,
    required RecordScope scope,
    required Map<String, dynamic> values,
    required String recordId,
    Iterable<String>? readableFields,
    Iterable<String>? writableFields,
    Iterable<String>? creatableFields,
  }) => _observe(
    LocalDiagnosticOperation.recordWrite,
    () => _repository.createRecord(
      moduleId: moduleId,
      docTypeName: docTypeName,
      scope: scope,
      values: values,
      recordId: recordId,
      readableFields: readableFields,
      writableFields: writableFields,
      creatableFields: creatableFields,
    ),
  );

  Future<String?> previewDocumentNumber({
    required String moduleId,
    required String docTypeName,
    required RecordScope scope,
    DateTime? at,
  }) => _observe(
    LocalDiagnosticOperation.recordRead,
    () => _repository.previewDocumentNumber(
      moduleId: moduleId,
      docTypeName: docTypeName,
      scope: scope,
      at: at,
    ),
  );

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
  }) => _observe(
    LocalDiagnosticOperation.recordWrite,
    () => _repository.updateRecord(
      moduleId: moduleId,
      docTypeName: docTypeName,
      recordId: recordId,
      scope: scope,
      expectedRevision: expectedRevision,
      values: values,
      readableFields: readableFields,
      writableFields: writableFields,
      creatableFields: creatableFields,
    ),
  );

  Future<LocalBulkRecordUpdateReport> applyBulkRecordUpdate({
    required LocalBulkRecordUpdateRequest request,
    Iterable<String>? readableFields,
    Iterable<String>? writableFields,
    Iterable<String>? creatableFields,
  }) => _observe(
    LocalDiagnosticOperation.recordWrite,
    () => _repository.applyBulkRecordUpdate(
      request: request,
      readableFields: readableFields,
      writableFields: writableFields,
      creatableFields: creatableFields,
    ),
  );

  Future<LocalBusinessRuleBatchReport> applyBusinessRuleBatch({
    required LocalBusinessRuleBatchRequest request,
  }) => _observe(
    LocalDiagnosticOperation.recordWrite,
    () => _repository.applyBusinessRuleBatch(request: request),
  );

  /// Observes one atomic S072 graph activation, including any explicitly
  /// scoped S073 after-commit definitions in the request.
  Future<void> activateLocalConditionActionGraph({
    required LocalConditionActionActivationRequest request,
  }) => _observe(
    LocalDiagnosticOperation.applicationWrite,
    () => _repository.activateLocalConditionActionGraph(request: request),
  );

  Future<LocalConditionActionRunReport> runLocalConditionActionGraph({
    required LocalConditionActionRunRequest request,
  }) => _observe(
    LocalDiagnosticOperation.recordWrite,
    () => _repository.runLocalConditionActionGraph(request: request),
  );

  /// Explicitly activates a declarative mapping for the requested local scope.
  Future<void> activateLocalDataMapping({
    required DataMappingDefinition mapping,
    required RecordScope scope,
  }) => _observe(
    LocalDiagnosticOperation.applicationWrite,
    () => _repository.activateLocalDataMapping(
      mapping: mapping,
      scope: scope,
    ),
  );

  /// Removes the active mapping for one module, DocType, and local scope.
  Future<void> deactivateLocalDataMapping({
    required String moduleId,
    required String docTypeName,
    required String mappingId,
    required RecordScope scope,
  }) => _observe(
    LocalDiagnosticOperation.applicationWrite,
    () => _repository.deactivateLocalDataMapping(
      moduleId: moduleId,
      docTypeName: docTypeName,
      mappingId: mappingId,
      scope: scope,
    ),
  );

  Future<List<DataMappingDefinition>> listActiveLocalDataMappings({
    required String moduleId,
    required String docTypeName,
    required RecordScope scope,
  }) => _observe(
    LocalDiagnosticOperation.recordRead,
    () => _repository.listActiveLocalDataMappings(
      moduleId: moduleId,
      docTypeName: docTypeName,
      scope: scope,
    ),
  );

  /// Selects a reference using a versioned mapping resolved as active by store.
  /// This API takes identity only; it never reads a local draft file.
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
  }) => _observe(
    LocalDiagnosticOperation.recordWrite,
    () => _repository.selectLocalDataMappingReference(
      moduleId: moduleId,
      docTypeName: docTypeName,
      mappingId: mappingId,
      mappingVersion: mappingVersion,
      targetRecordId: targetRecordId,
      scope: scope,
      expectedTargetRevision: expectedTargetRevision,
      expectedSourceRevision: expectedSourceRevision,
      selectedReferenceRecordId: selectedReferenceRecordId,
    ),
  );

  /// Refreshes a versioned active mapping through the authorized local store.
  Future<LocalDataMappingExecutionResult> refreshLocalDataMapping({
    required String moduleId,
    required String docTypeName,
    required String mappingId,
    required int mappingVersion,
    required String targetRecordId,
    required RecordScope scope,
    required int expectedTargetRevision,
    required int expectedSourceRevision,
    String? selectedReferenceRecordId,
  }) => _observe(
    LocalDiagnosticOperation.recordWrite,
    () => _repository.refreshLocalDataMapping(
      moduleId: moduleId,
      docTypeName: docTypeName,
      mappingId: mappingId,
      mappingVersion: mappingVersion,
      targetRecordId: targetRecordId,
      scope: scope,
      expectedTargetRevision: expectedTargetRevision,
      expectedSourceRevision: expectedSourceRevision,
      selectedReferenceRecordId: selectedReferenceRecordId,
    ),
  );

  Future<void> deleteLocalRecord({
    required String moduleId,
    required String docTypeName,
    required String recordId,
    required RecordScope scope,
    int? expectedRevision,
  }) => _observe(
    LocalDiagnosticOperation.recordWrite,
    () => _repository.deleteLocalRecord(
      moduleId: moduleId,
      docTypeName: docTypeName,
      recordId: recordId,
      scope: scope,
      expectedRevision: expectedRevision,
    ),
  );

  /// Invokes a target-owned operation using only the source page context
  /// captured when this internal service was composed. Scope and identity
  /// cannot be selected by an individual invocation.
  Future<LocalSharedOperationResult> invokeSharedOperation({
    required String targetModuleId,
    required String targetDocTypeName,
    required String operationId,
    required int operationVersion,
    required String recordId,
    int? expectedRevision,
    Map<String, dynamic> values = const {},
  }) {
    final route = _trustedPageRoute;
    if (route == null || !route.belongsTo(_repository)) {
      throw const ExtensionStoreException(
        'SHARED_OPERATION_UNAVAILABLE',
        'The local operation is unavailable for the current workspace policy.',
      );
    }
    return _observe(
      expectedRevision == null
          ? LocalDiagnosticOperation.recordRead
          : LocalDiagnosticOperation.recordWrite,
      () => invokeLocalSharedOperationForTrustedPage(
        store: _repository,
        sourceModuleId: route.moduleId,
        sourceDocTypeName: route.docTypeName,
        targetModuleId: targetModuleId,
        targetDocTypeName: targetDocTypeName,
        operationId: operationId,
        operationVersion: operationVersion,
        recordId: recordId,
        scope: route.scope,
        expectedRevision: expectedRevision,
        values: Map<String, dynamic>.unmodifiable(values),
      ),
    );
  }
}
