// S074 application-service wrappers. Authored source-only; NOT_RUN.
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio_core/ventio_core.dart';
import 'package:ventio_native_client/src/application_manager/local_extension_store.dart';
import 'package:ventio_native_client/src/diagnostics/local_diagnostics.dart';
import 'package:ventio_native_client/src/platform/applications/local_application_service.dart';
import 'package:ventio_native_client/src/records/local_data_mapping_executor.dart';

const _scope = RecordScope(
  organizationId: 's074-service-org',
  companyId: 's074-service-company',
  branchId: 's074-service-branch',
);

DataMappingDefinition _mapping() => DataMappingDefinition.fromJson({
  'id': 'invoice_copy',
  'version': 1,
  'rules': [
    {
      'id': 'customer_name',
      'reference': {
        'record': 'invoice',
        'moduleId': 'com.example.s074_service',
        'docType': 'Invoice',
        'field': 'customer',
      },
      'source': {
        'record': 'customer',
        'moduleId': 'com.example.s074_service',
        'docType': 'Customer',
        'field': 'displayName',
      },
      'target': {
        'record': 'invoice',
        'moduleId': 'com.example.s074_service',
        'docType': 'Invoice',
        'field': 'customerName',
      },
      'cardinality': 'one',
      'semantics': 'snapshot',
      'refresh': 'onReferenceSelection',
    },
  ],
});

LocalDataMappingExecutionResult _result({
  String mappingId = 'invoice_copy',
  String targetRecordId = 'invoice-01',
  int targetRevision = 8,
  LocalDataMappingRefreshTrigger trigger =
      LocalDataMappingRefreshTrigger.referenceSelection,
}) => LocalDataMappingExecutionResult(
  mappingId: mappingId,
  targetModuleId: 'com.example.s074_service',
  targetDocTypeName: 'Invoice',
  targetRecordId: targetRecordId,
  targetRevision: targetRevision,
  referenceRecordId: 'customer-01',
  copiedFieldNames: const ['customerName'],
  trigger: trigger,
);

class _Store implements LocalExtensionStore {
  Object? failure;
  int activateCalls = 0;
  int deactivateCalls = 0;
  int selectCalls = 0;
  int refreshCalls = 0;
  final List<Object?> observedActivationArguments = [];
  final List<Object?> observedDeactivationArguments = [];
  final List<Object?> observedSelectArguments = [];
  final List<Object?> observedRefreshArguments = [];

  @override
  Future<void> activateLocalDataMapping({
    required DataMappingDefinition mapping,
    required RecordScope scope,
  }) async {
    activateCalls++;
    observedActivationArguments.addAll([mapping, scope]);
    final issue = failure;
    if (issue != null) throw issue;
  }

  @override
  Future<void> deactivateLocalDataMapping({
    required String moduleId,
    required String docTypeName,
    required String mappingId,
    required RecordScope scope,
  }) async {
    deactivateCalls++;
    observedDeactivationArguments.addAll([
      moduleId,
      docTypeName,
      mappingId,
      scope,
    ]);
    final issue = failure;
    if (issue != null) throw issue;
  }

  @override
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
  }) async {
    selectCalls++;
    observedSelectArguments.addAll([
      mappingId,
      mappingVersion,
      moduleId,
      docTypeName,
      targetRecordId,
      scope,
      expectedTargetRevision,
      expectedSourceRevision,
      selectedReferenceRecordId,
    ]);
    final issue = failure;
    if (issue != null) throw issue;
    return _result(
      mappingId: mappingId,
      targetRecordId: targetRecordId,
      targetRevision: expectedTargetRevision + 1,
    );
  }

  @override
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
  }) async {
    refreshCalls++;
    observedRefreshArguments.addAll([
      mappingId,
      mappingVersion,
      moduleId,
      docTypeName,
      targetRecordId,
      scope,
      expectedTargetRevision,
      expectedSourceRevision,
      selectedReferenceRecordId,
    ]);
    final issue = failure;
    if (issue != null) throw issue;
    return _result(
      mappingId: mappingId,
      targetRecordId: targetRecordId,
      targetRevision: expectedTargetRevision + 1,
      trigger: LocalDataMappingRefreshTrigger.manualRefresh,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _DiagnosticSource implements DiagnosticEventSource {
  LocalDiagnosticInput? input;

  @override
  Future<ManagementDiagnosticEvent> record(LocalDiagnosticInput input) async {
    this.input = input;
    throw StateError('recording fake deliberately stops at captured input');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test(
    'S074-NATIVE24 activation forwards an explicit definition and diagnoses store failure',
    () async {
      final repository = _Store();
      final diagnostics = _DiagnosticSource();
      final service = LocalApplicationService(
        repository,
        diagnosticEventSource: diagnostics,
      );
      final mapping = _mapping();

      await service.activateLocalDataMapping(mapping: mapping, scope: _scope);

      expect(repository.activateCalls, 1);
      expect(repository.observedActivationArguments, [mapping, _scope]);

      repository.failure = const ExtensionStoreException(
        'DATA_MAPPING_ACTIVATION_DENIED',
        'private mapping activation detail',
      );
      await expectLater(
        service.activateLocalDataMapping(mapping: mapping, scope: _scope),
        throwsA(isA<ExtensionStoreException>()),
      );
      expect(repository.activateCalls, 2);
      expect(diagnostics.input?.code, 'DATA_MAPPING_ACTIVATION_DENIED');
      expect(diagnostics.input?.component, 'local.database.application');
      expect(diagnostics.input?.safeExplanation, isNot(contains('private')));
    },
  );

  test(
    'S074-NATIVE25 deactivation forwards the exact active mapping key and diagnoses failure',
    () async {
      final repository = _Store()
        ..failure = const ExtensionStoreException(
          'DATA_MAPPING_DEACTIVATION_DENIED',
          'private mapping deactivation detail',
        );
      final diagnostics = _DiagnosticSource();
      final service = LocalApplicationService(
        repository,
        diagnosticEventSource: diagnostics,
      );

      await expectLater(
        service.deactivateLocalDataMapping(
          moduleId: 'com.example.s074_service',
          docTypeName: 'Invoice',
          mappingId: 'invoice_copy',
          scope: _scope,
        ),
        throwsA(isA<ExtensionStoreException>()),
      );

      expect(repository.deactivateCalls, 1);
      expect(repository.observedDeactivationArguments, [
        'com.example.s074_service',
        'Invoice',
        'invoice_copy',
        _scope,
      ]);
      expect(diagnostics.input?.code, 'DATA_MAPPING_DEACTIVATION_DENIED');
      expect(diagnostics.input?.component, 'local.database.application');
      expect(diagnostics.input?.safeExplanation, isNot(contains('private')));
    },
  );

  test(
    'S074-NATIVE21 selection delegates active mapping identity and revisions',
    () async {
      final repository = _Store();
      final service = LocalApplicationService(repository);

      final result = await service.selectLocalDataMappingReference(
        moduleId: 'com.example.s074_service',
        docTypeName: 'Invoice',
        mappingId: 'invoice_copy',
        mappingVersion: 4,
        targetRecordId: 'invoice-01',
        scope: _scope,
        expectedTargetRevision: 7,
        expectedSourceRevision: 11,
        selectedReferenceRecordId: 'customer-01',
      );

      expect(repository.selectCalls, 1);
      expect(repository.observedSelectArguments, [
        'invoice_copy',
        4,
        'com.example.s074_service',
        'Invoice',
        'invoice-01',
        _scope,
        7,
        11,
        'customer-01',
      ]);
      expect(result.mappingId, 'invoice_copy');
      expect(result.targetRevision, 8);
      expect(result.trigger, LocalDataMappingRefreshTrigger.referenceSelection);
    },
  );

  test(
    'S074-NATIVE22 refresh delegates the active identity and optional selected reference',
    () async {
      final repository = _Store();
      final service = LocalApplicationService(repository);

      final result = await service.refreshLocalDataMapping(
        moduleId: 'com.example.s074_service',
        docTypeName: 'Invoice',
        mappingId: 'invoice_copy',
        mappingVersion: 4,
        targetRecordId: 'invoice-01',
        scope: _scope,
        expectedTargetRevision: 7,
        expectedSourceRevision: 11,
      );

      expect(repository.refreshCalls, 1);
      expect(repository.observedRefreshArguments, [
        'invoice_copy',
        4,
        'com.example.s074_service',
        'Invoice',
        'invoice-01',
        _scope,
        7,
        11,
        null,
      ]);
      expect(result.mappingId, 'invoice_copy');
      expect(result.trigger, LocalDataMappingRefreshTrigger.manualRefresh);
    },
  );

  test(
    'S074-NATIVE23 mapping failures retain the safe diagnostic operation path',
    () async {
      final repository = _Store()
        ..failure = const LocalDataMappingException(
          'DATA_MAPPING_STALE_SOURCE',
          'private source-value sentinel',
        );
      final diagnostics = _DiagnosticSource();
      final service = LocalApplicationService(
        repository,
        diagnosticEventSource: diagnostics,
      );

      await expectLater(
        service.refreshLocalDataMapping(
          moduleId: 'com.example.s074_service',
          docTypeName: 'Invoice',
          mappingId: 'invoice_copy',
          mappingVersion: 4,
          targetRecordId: 'invoice-01',
          scope: _scope,
          expectedTargetRevision: 7,
          expectedSourceRevision: 11,
          selectedReferenceRecordId: 'customer-01',
        ),
        throwsA(isA<LocalDataMappingException>()),
      );

      expect(repository.refreshCalls, 1);
      expect(diagnostics.input?.code, 'LOCAL_RUNTIME_OPERATION_FAILED');
      expect(diagnostics.input?.component, 'local.runtime.record');
      expect(diagnostics.input?.safeExplanation, isNot(contains('private')));
      expect(diagnostics.input?.recommendedAction, isNot(contains('sentinel')));
    },
  );
}
