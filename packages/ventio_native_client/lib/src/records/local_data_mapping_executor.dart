import 'package:sqflite_common/sqlite_api.dart';
import 'package:ventio_core/ventio_core.dart';

import '../local_data/local_store_contracts.dart';
import 'local_record_models.dart';

const maxLocalDataMappingCopyFields = 32;

final _mappingRecordId = RegExp(r'^[A-Za-z0-9][A-Za-z0-9_.:-]{0,127}$');
final _mappingDate = RegExp(r'^\d{4}-\d{2}-\d{2}$');

enum LocalDataMappingRefreshTrigger {
  referenceSelection,
  sourceChange,
  manualRefresh,
}

/// Trusted active schemas and current per-field authorization facts read inside
/// the same transaction that performs the mapping.
class LocalDataMappingAuthorizedCatalog {
  LocalDataMappingAuthorizedCatalog({
    required Iterable<DataMappingResourceDefinition> resources,
    required Map<String, int> schemaVersionsByAlias,
  }) : resources = List.unmodifiable(resources),
       schemaVersionsByAlias = Map.unmodifiable(schemaVersionsByAlias) {
    if (this.resources.isEmpty ||
        this.resources.length > maxDataMappingResources ||
        this.resources.map((item) => item.recordAlias).toSet().length !=
            this.resources.length ||
        this.resources.any(
          (item) =>
              this.schemaVersionsByAlias[item.recordAlias] == null ||
              this.schemaVersionsByAlias[item.recordAlias]! < 1,
        ) ||
        this.schemaVersionsByAlias.length != this.resources.length) {
      throw const LocalDataMappingException(
        'DATA_MAPPING_UNAVAILABLE',
        'Current mapping metadata is unavailable.',
      );
    }
  }

  final List<DataMappingResourceDefinition> resources;
  final Map<String, int> schemaVersionsByAlias;
}

/// A projection returned by the transaction adapter. Values must contain only
/// the requested, currently readable fields and must be scoped to this row.
class LocalDataMappingProjection {
  LocalDataMappingProjection({
    required this.moduleId,
    required this.docTypeName,
    required this.recordId,
    required this.scope,
    required this.schemaVersion,
    required this.revision,
    required Map<String, Object?> values,
  }) : values = Map.unmodifiable(values);

  final String moduleId;
  final String docTypeName;
  final String recordId;
  final RecordScope scope;
  final int schemaVersion;
  final int revision;
  final Map<String, Object?> values;
}

/// Adapter for the existing authorized local record and schema use cases.
/// Implementations receive the caller's executor and must not open another DB,
/// issue unscoped/raw table reads, bypass repository authorization, retain the
/// executor, or broaden the requested field mask.
abstract interface class LocalDataMappingTransactionPort {
  Future<LocalDataMappingAuthorizedCatalog> loadCurrentCatalog(
    Transaction transaction,
    DataMappingDefinition mapping,
  );

  /// Must recheck `platform.records.read`, current row policy, active schema,
  /// and field-level access in this transaction. An empty [fieldNames] requests
  /// identity/revision only and returns no record values.
  Future<LocalDataMappingProjection?> readAuthorizedProjection(
    Transaction transaction, {
    required String moduleId,
    required String docTypeName,
    required String recordId,
    required RecordScope scope,
    required Set<String> fieldNames,
  });

  /// Must apply the reference (when supplied) and copied fields as one ordinary
  /// authorized partial update in this same transaction. Recheck current
  /// update permission, row policy, active schema, and field-level write access
  /// for [referenceFieldName] when writing it and for every key in
  /// [copiedValues], as well as [expectedRevision].
  /// A null result means stale, missing, deleted, or inaccessible target.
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
  });
}

/// Executes one explicit reference selection or refresh in a single local
/// write transaction. It supplies no trigger subscription or automatic work.
class LocalDataMappingExecutor {
  LocalDataMappingExecutor({
    required LocalStoreTransactionBoundary transactions,
    required LocalDataMappingTransactionPort adapter,
  }) : _transactions = transactions,
       _adapter = adapter;

  final LocalStoreTransactionBoundary _transactions;
  final LocalDataMappingTransactionPort _adapter;

  Future<LocalDataMappingExecutionResult> selectReference(
    LocalDataMappingExecutionRequest request,
  ) {
    if (request.trigger != LocalDataMappingRefreshTrigger.referenceSelection) {
      throw ArgumentError.value(request.trigger, 'trigger');
    }
    return execute(request);
  }

  Future<LocalDataMappingExecutionResult> refresh(
    LocalDataMappingExecutionRequest request,
  ) {
    if (request.trigger == LocalDataMappingRefreshTrigger.referenceSelection) {
      throw ArgumentError.value(request.trigger, 'trigger');
    }
    return execute(request);
  }

  /// Runs all catalog, projection and update operations with one transaction.
  Future<LocalDataMappingExecutionResult> execute(
    LocalDataMappingExecutionRequest request,
  ) {
    _transactions.ensureOpen();
    return _transactions.runRetryingWrite(
      (transaction) => executeWithin(transaction, request),
    );
  }

  /// Use when an existing caller already owns the enclosing transaction.
  Future<LocalDataMappingExecutionResult> executeWithin(
    Transaction transaction,
    LocalDataMappingExecutionRequest request,
  ) async {
    _transactions.ensureOpen();
    request.scope.validate();
    if (request.targetRecordId.isEmpty ||
        !_mappingRecordId.hasMatch(request.targetRecordId) ||
        request.expectedTargetRevision < 1 ||
        request.expectedSourceRevision < 1 ||
        request.mapping.rules.isEmpty ||
        request.mapping.rules.length > maxLocalDataMappingCopyFields) {
      throw _unavailable();
    }

    final firstRule = request.mapping.rules.first;
    final reference = firstRule.reference;
    final target = firstRule.target;
    if (request.mapping.rules.any(
      (rule) =>
          !_sameFieldReference(rule.reference, reference) ||
          rule.target.recordAlias != target.recordAlias ||
          rule.target.moduleId != target.moduleId ||
          rule.target.docTypeName != target.docTypeName ||
          rule.source.moduleId != firstRule.source.moduleId ||
          rule.source.docTypeName != firstRule.source.docTypeName,
    )) {
      throw _unavailable();
    }

    final selectedRecordId = _resolveSelectedRecordId(request);
    final catalog = await _adapter.loadCurrentCatalog(
      transaction,
      request.mapping,
    );
    final plan = DataMappingValidator(catalog.resources).validate(
      request.mapping,
    );
    final referenceResource = _resourceFor(catalog.resources, reference);
    final referenceField = referenceResource.field(reference.fieldName);
    if (referenceField == null ||
        referenceField.type != 'reference' ||
        referenceField.relatedModuleId != firstRule.source.moduleId ||
        referenceField.relatedDocTypeName != firstRule.source.docTypeName) {
      throw _unavailable();
    }
    if (request.trigger == LocalDataMappingRefreshTrigger.referenceSelection &&
        !referenceField.writable) {
      throw const LocalDataMappingException(
        'DATA_MAPPING_REFERENCE_NOT_WRITABLE',
        'The selected reference cannot be changed under current permissions.',
      );
    }
    if (request.trigger != LocalDataMappingRefreshTrigger.referenceSelection &&
        !referenceField.readable) {
      throw _unavailable();
    }

    final targetSchemaVersion = catalog.schemaVersionsByAlias[target.recordAlias];
    if (targetSchemaVersion == null) throw _unavailable();
    final targetProjection = await _adapter.readAuthorizedProjection(
      transaction,
      moduleId: target.moduleId,
      docTypeName: target.docTypeName,
      recordId: request.targetRecordId,
      scope: request.scope,
      fieldNames: request.trigger == LocalDataMappingRefreshTrigger.referenceSelection
          ? const <String>{}
          : {reference.fieldName},
    );
    _requireProjection(
      targetProjection,
      moduleId: target.moduleId,
      docTypeName: target.docTypeName,
      recordId: request.targetRecordId,
      scope: request.scope,
      schemaVersion: targetSchemaVersion,
      expectedRevision: request.expectedTargetRevision,
      requestedFields: request.trigger == LocalDataMappingRefreshTrigger.referenceSelection
          ? const <String>{}
          : {reference.fieldName},
    );
    final referenceRecordId =
        request.trigger == LocalDataMappingRefreshTrigger.referenceSelection
        ? selectedRecordId
        : _readReferenceId(targetProjection!, reference.fieldName);
    if (request.trigger != LocalDataMappingRefreshTrigger.referenceSelection &&
        request.selectedReferenceRecordId != null &&
        request.selectedReferenceRecordId != referenceRecordId) {
      throw _staleTarget();
    }

    final copiedValues = <String, Object?>{};
    for (final validatedRule in plan.rules) {
      final rule = validatedRule.definition;
      if (!_refreshAllowed(rule, request.trigger)) {
        throw const LocalDataMappingException(
          'DATA_MAPPING_REFRESH_NOT_ALLOWED',
          'The configured mapping refresh policy does not allow this operation.',
        );
      }
      final sourceSchemaVersion =
          catalog.schemaVersionsByAlias[rule.source.recordAlias];
      if (sourceSchemaVersion == null) throw _unavailable();
      final sourceProjection = await _adapter.readAuthorizedProjection(
        transaction,
        moduleId: rule.source.moduleId,
        docTypeName: rule.source.docTypeName,
        recordId: referenceRecordId,
        scope: request.scope,
        fieldNames: {rule.source.fieldName},
      );
      _requireProjection(
        sourceProjection,
        moduleId: rule.source.moduleId,
        docTypeName: rule.source.docTypeName,
        recordId: referenceRecordId,
        scope: request.scope,
        schemaVersion: sourceSchemaVersion,
        expectedRevision: request.expectedSourceRevision,
        requestedFields: {rule.source.fieldName},
        source: true,
      );
      final value = sourceProjection!.values[rule.source.fieldName];
      final targetField = _resourceFor(catalog.resources, rule.target)
          .field(rule.target.fieldName);
      if (targetField == null ||
          !_matchesValue(validatedRule.valueType, value, targetField)) {
        throw _unavailable();
      }
      copiedValues[rule.target.fieldName] = value;
    }
    if (copiedValues.isEmpty || copiedValues.length > maxLocalDataMappingCopyFields) {
      throw _unavailable();
    }

    final revision = await _adapter.applyAuthorizedUpdate(
      transaction,
      moduleId: target.moduleId,
      docTypeName: target.docTypeName,
      recordId: request.targetRecordId,
      scope: request.scope,
      schemaVersion: targetSchemaVersion,
      expectedRevision: request.expectedTargetRevision,
      referenceFieldName: reference.fieldName,
      referenceRecordIdToWrite:
          request.trigger == LocalDataMappingRefreshTrigger.referenceSelection
          ? selectedRecordId
          : null,
      expectedReferenceRecordId:
          request.trigger == LocalDataMappingRefreshTrigger.referenceSelection
          ? null
          : referenceRecordId,
      copiedValues: Map.unmodifiable(copiedValues),
    );
    // The ordinary record-update path suppresses audit/history/revision for a
    // semantic no-op. Preserve that behavior while rejecting a missing or
    // regressing target revision.
    if (revision == null || revision < request.expectedTargetRevision) {
      throw _staleTarget();
    }
    return LocalDataMappingExecutionResult(
      mappingId: request.mapping.id,
      targetModuleId: target.moduleId,
      targetDocTypeName: target.docTypeName,
      targetRecordId: request.targetRecordId,
      targetRevision: revision,
      referenceRecordId: referenceRecordId,
      copiedFieldNames: copiedValues.keys,
      trigger: request.trigger,
    );
  }

  String _resolveSelectedRecordId(
    LocalDataMappingExecutionRequest request,
  ) {
    if (request.trigger != LocalDataMappingRefreshTrigger.referenceSelection) {
      return '';
    }
    final selected = request.selectedReferenceRecordId;
    if (selected == null || !_mappingRecordId.hasMatch(selected)) {
      throw _unavailable();
    }
    return selected;
  }

  bool _refreshAllowed(
    DataMappingRule rule,
    LocalDataMappingRefreshTrigger trigger,
  ) => switch (trigger) {
    LocalDataMappingRefreshTrigger.referenceSelection => true,
    LocalDataMappingRefreshTrigger.sourceChange =>
      rule.semantics == DataMappingSemantics.live &&
          rule.refresh == DataMappingRefresh.onSourceChange,
    LocalDataMappingRefreshTrigger.manualRefresh =>
      rule.semantics == DataMappingSemantics.live &&
          rule.refresh == DataMappingRefresh.manual,
  };

  DataMappingResourceDefinition _resourceFor(
    Iterable<DataMappingResourceDefinition> resources,
    BusinessRuleFieldReference field,
  ) {
    DataMappingResourceDefinition? resource;
    for (final candidate in resources) {
      if (candidate.recordAlias == field.recordAlias) {
        resource = candidate;
        break;
      }
    }
    if (resource == null ||
        resource.moduleId != field.moduleId ||
        resource.docTypeName != field.docTypeName) {
      throw _unavailable();
    }
    return resource;
  }

  void _requireProjection(
    LocalDataMappingProjection? projection, {
    required String moduleId,
    required String docTypeName,
    required String recordId,
    required RecordScope scope,
    required int schemaVersion,
    required int expectedRevision,
    required Set<String> requestedFields,
    bool source = false,
  }) {
    if (projection == null ||
        projection.moduleId != moduleId ||
        projection.docTypeName != docTypeName ||
        projection.recordId != recordId ||
        !_sameScope(projection.scope, scope) ||
        projection.schemaVersion != schemaVersion ||
        projection.revision != expectedRevision ||
        projection.values.keys.toSet().difference(requestedFields).isNotEmpty ||
        !projection.values.keys.toSet().containsAll(requestedFields)) {
      if (projection != null && projection.revision != expectedRevision) {
        throw source ? _staleSource() : _staleTarget();
      }
      throw _unavailable();
    }
  }

  String _readReferenceId(
    LocalDataMappingProjection projection,
    String fieldName,
  ) {
    final value = projection.values[fieldName];
    if (value is! String || !_mappingRecordId.hasMatch(value)) {
      throw _unavailable();
    }
    return value;
  }

  bool _matchesValue(
    BusinessRuleValueType type,
    Object? value,
    DataMappingFieldDefinition target,
  ) {
    if (value == null) return true;
    final valid = switch (type) {
      BusinessRuleValueType.boolean => value is bool,
      BusinessRuleValueType.integer =>
        value is int && value.abs() <= 1000000000000,
      BusinessRuleValueType.decimal =>
        value is num && value.isFinite && value.abs() <= 1000000000000,
      BusinessRuleValueType.text || BusinessRuleValueType.longText =>
        value is String && value.length <= 4096,
      BusinessRuleValueType.date => value is String && _validDate(value),
      BusinessRuleValueType.datetime =>
        value is String &&
            value.length <= 40 &&
            DateTime.tryParse(value) != null,
      BusinessRuleValueType.enumeration =>
        value is String &&
            value.length <= 128 &&
            target.enumValues.contains(value),
      BusinessRuleValueType.reference => false,
    };
    return valid;
  }

  bool _validDate(String value) {
    if (!_mappingDate.hasMatch(value)) return false;
    final parts = value.split('-').map(int.tryParse).toList(growable: false);
    if (parts.any((part) => part == null)) return false;
    final date = DateTime.utc(parts[0]!, parts[1]!, parts[2]!);
    return date.year == parts[0] &&
        date.month == parts[1] &&
        date.day == parts[2];
  }

  bool _sameScope(RecordScope left, RecordScope right) =>
      left.organizationId == right.organizationId &&
      left.companyId == right.companyId &&
      left.branchId == right.branchId;

  bool _sameFieldReference(
    BusinessRuleFieldReference left,
    BusinessRuleFieldReference right,
  ) =>
      left.recordAlias == right.recordAlias &&
      left.moduleId == right.moduleId &&
      left.docTypeName == right.docTypeName &&
      left.fieldName == right.fieldName;

  LocalDataMappingException _staleTarget() =>
      const LocalDataMappingException(
        'DATA_MAPPING_STALE_TARGET',
        'The selected records changed or are no longer available.',
      );

  LocalDataMappingException _staleSource() =>
      const LocalDataMappingException(
        'DATA_MAPPING_STALE_SOURCE',
        'The selected records changed or are no longer available.',
      );

  LocalDataMappingException _unavailable() =>
      const LocalDataMappingException(
        'DATA_MAPPING_UNAVAILABLE',
        'The selected records or mapping are unavailable under current permissions.',
      );
}

class LocalDataMappingExecutionRequest {
  const LocalDataMappingExecutionRequest({
    required this.mapping,
    required this.targetRecordId,
    required this.scope,
    required this.expectedTargetRevision,
    required this.expectedSourceRevision,
    required this.trigger,
    this.selectedReferenceRecordId,
  });

  final DataMappingDefinition mapping;
  final String targetRecordId;
  final RecordScope scope;
  final int expectedTargetRevision;
  final int expectedSourceRevision;
  final LocalDataMappingRefreshTrigger trigger;
  final String? selectedReferenceRecordId;
}

class LocalDataMappingExecutionResult {
  LocalDataMappingExecutionResult({
    required this.mappingId,
    required this.targetModuleId,
    required this.targetDocTypeName,
    required this.targetRecordId,
    required this.targetRevision,
    required this.referenceRecordId,
    required Iterable<String> copiedFieldNames,
    required this.trigger,
  }) : copiedFieldNames = List.unmodifiable(copiedFieldNames);

  final String mappingId;
  final String targetModuleId;
  final String targetDocTypeName;
  final String targetRecordId;
  final int targetRevision;
  final String referenceRecordId;
  final List<String> copiedFieldNames;
  final LocalDataMappingRefreshTrigger trigger;
}

class LocalDataMappingException implements Exception {
  const LocalDataMappingException(this.code, this.message);

  final String code;
  final String message;

  @override
  String toString() => 'LocalDataMappingException($code)';
}
