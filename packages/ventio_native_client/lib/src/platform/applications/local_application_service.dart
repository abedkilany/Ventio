import 'dart:io';

import 'package:sqflite_common/sqlite_api.dart';
import 'package:ventio_core/ventio_core.dart';

import '../../application_manager/local_extension_store.dart';
import '../../database/app_database.dart';
import '../../diagnostics/local_diagnostics.dart';
import '../attachments/local_record_attachment_service.dart';
import '../backup/local_workspace_backup_service.dart';
import '../backup/local_workspace_restore_service.dart';

/// Application-facing boundary for local extension and record use cases.
/// Persistence and transaction rules remain in [LocalExtensionStore].
class LocalApplicationService {
  const LocalApplicationService(this._repository, {this.diagnosticEventSource});

  final LocalExtensionStore _repository;
  final DiagnosticEventSource? diagnosticEventSource;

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

  ExtensionBundle parseLocalPackage(Map<String, dynamic> source) =>
      _repository.parseLocalPackage(source);

  Future<ExtensionBundle> readInstalledBundle(String moduleId) => _observe(
    LocalDiagnosticOperation.packageRead,
    () => _repository.readInstalledBundle(moduleId),
  );

  Future<void> installBundle(ExtensionBundle bundle) => _observe(
    LocalDiagnosticOperation.packageWrite,
    () => _repository.installBundle(bundle),
  );

  Future<void> installLocalPackage(Map<String, dynamic> source) => _observe(
    LocalDiagnosticOperation.packageWrite,
    () => _repository.installLocalPackage(source),
  );

  Future<LocalPackageUpdatePreview> previewLocalPackageUpdate(
    Map<String, dynamic> source,
  ) => _observe(
    LocalDiagnosticOperation.packageRead,
    () => _repository.previewLocalPackageUpdate(source),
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
    final attachments = await LocalRecordAttachmentService.openDefault(
      records: _repository,
    );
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
    int limit = 200,
    Set<String>? readableFields,
  }) => _observe(
    LocalDiagnosticOperation.recordRead,
    () => _repository.listRecords(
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

  Future<void> deleteLocalRecord({
    required String moduleId,
    required String docTypeName,
    required String recordId,
    required RecordScope scope,
  }) => _observe(
    LocalDiagnosticOperation.recordWrite,
    () => _repository.deleteLocalRecord(
      moduleId: moduleId,
      docTypeName: docTypeName,
      recordId: recordId,
      scope: scope,
    ),
  );
}
