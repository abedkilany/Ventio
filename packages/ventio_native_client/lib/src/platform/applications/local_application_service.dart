import 'package:ventio_core/ventio_core.dart';

import '../../application_manager/local_extension_store.dart';

/// Application-facing boundary for local extension and record use cases.
/// Persistence and transaction rules remain in [LocalExtensionStore].
class LocalApplicationService {
  const LocalApplicationService(this._repository);

  final LocalExtensionStore _repository;

  Future<List<LocalExtension>> listExtensions() => _repository.listExtensions();

  Future<LocalExtension?> getExtension(String moduleId) =>
      _repository.getExtension(moduleId);

  Future<void> createExtension({
    required String moduleId,
    required String displayName,
    required String description,
    String version = '0.1.0',
    Map<String, String> dependencies = const {},
  }) => _repository.createExtension(
    moduleId: moduleId,
    displayName: displayName,
    description: description,
    version: version,
    dependencies: dependencies,
  );

  Future<void> updateExtensionDetails({
    required String moduleId,
    required String displayName,
    required String description,
    required String version,
    required Map<String, String> dependencies,
  }) => _repository.updateExtensionDetails(
    moduleId: moduleId,
    displayName: displayName,
    description: description,
    version: version,
    dependencies: dependencies,
  );

  Future<List<Map<String, dynamic>>> listDocTypes(String moduleId) =>
      _repository.listDocTypes(moduleId);

  Future<Map<String, dynamic>?> getDocType(
    String moduleId,
    String docTypeName,
  ) => _repository.getDocType(moduleId, docTypeName);

  Future<void> saveDocType(Map<String, dynamic> metadata) =>
      _repository.saveDocType(metadata);

  Future<void> saveReportDefinition({
    required String moduleId,
    required Map<String, dynamic> metadata,
  }) =>
      _repository.saveReportDefinition(moduleId: moduleId, metadata: metadata);

  Future<void> savePrintFormatDefinition({
    required String moduleId,
    required Map<String, dynamic> metadata,
  }) => _repository.savePrintFormatDefinition(
    moduleId: moduleId,
    metadata: metadata,
  );

  Future<ExtensionBundle> exportBundle(String moduleId) =>
      _repository.exportBundle(moduleId);

  Future<ExtensionBundle> readInstalledBundle(String moduleId) =>
      _repository.readInstalledBundle(moduleId);

  Future<void> installBundle(ExtensionBundle bundle) =>
      _repository.installBundle(bundle);

  Future<void> activate(String moduleId) => _repository.activate(moduleId);

  Future<void> disable(String moduleId) => _repository.disable(moduleId);

  Future<void> remove(String moduleId) => _repository.remove(moduleId);

  Future<LocalExtensionRecord?> getRecord({
    required String moduleId,
    required String docTypeName,
    required String recordId,
    required RecordScope scope,
  }) => _repository.getRecord(
    moduleId: moduleId,
    docTypeName: docTypeName,
    recordId: recordId,
    scope: scope,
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
  }) => _repository.listRecords(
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

  Future<LocalExtensionRecord> createRecord({
    required String moduleId,
    required String docTypeName,
    required RecordScope scope,
    required Map<String, dynamic> values,
    required String recordId,
    Iterable<String>? readableFields,
    Iterable<String>? writableFields,
    Iterable<String>? creatableFields,
  }) => _repository.createRecord(
    moduleId: moduleId,
    docTypeName: docTypeName,
    scope: scope,
    values: values,
    recordId: recordId,
    readableFields: readableFields,
    writableFields: writableFields,
    creatableFields: creatableFields,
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
  }) => _repository.updateRecord(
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

  Future<void> deleteLocalRecord({
    required String moduleId,
    required String docTypeName,
    required String recordId,
    required RecordScope scope,
  }) => _repository.deleteLocalRecord(
    moduleId: moduleId,
    docTypeName: docTypeName,
    recordId: recordId,
    scope: scope,
  );
}
