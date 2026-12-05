import 'package:sqflite_common/sqlite_api.dart';
import 'package:ventio_core/ventio_core.dart';

import 'local_data_mapping_executor.dart';
import 'local_record_models.dart';

const maxLocalDataMappingLiveSourceTargets = 100;

final _liveMappingRecordId = RegExp(r'^[A-Za-z0-9][A-Za-z0-9_.:-]{0,127}$');
final _liveMappingFieldName = RegExp(r'^[a-z][A-Za-z0-9_]{0,79}$');

/// A metadata-only source change from an authenticated local record mutation.
///
/// Callers must create this from the trusted mutation path; do not construct it
/// by parsing a UI or external event payload. Revisions and schema version are
/// captured by that same mutation transaction. Values are intentionally absent.
class LocalDataMappingSourceChangeEvent {
  factory LocalDataMappingSourceChangeEvent({
    required LocalLifecycleEventEnvelope event,
    required int sourceSchemaVersion,
    required int sourceRevision,
    required Iterable<String> changedFieldNames,
  }) {
    final changed = List<String>.unmodifiable(changedFieldNames);
    if (event.kind != LocalLifecycleEventKind.recordUpdated ||
        !_liveMappingRecordId.hasMatch(event.target.recordId) ||
        sourceSchemaVersion < 1 ||
        sourceRevision < 1 ||
        changed.isEmpty ||
        changed.length > 256 ||
        changed.toSet().length != changed.length ||
        changed.any((field) => !_liveMappingFieldName.hasMatch(field))) {
      throw const LocalDataMappingLiveSourceRefreshException(
        'DATA_MAPPING_EVENT_INVALID',
      );
    }
    return LocalDataMappingSourceChangeEvent._(
      event: event,
      sourceSchemaVersion: sourceSchemaVersion,
      sourceRevision: sourceRevision,
      changedFieldNames: changed,
    );
  }

  const LocalDataMappingSourceChangeEvent._({
    required this.event,
    required this.sourceSchemaVersion,
    required this.sourceRevision,
    required this.changedFieldNames,
  });

  final LocalLifecycleEventEnvelope event;
  final int sourceSchemaVersion;
  final int sourceRevision;
  final List<String> changedFieldNames;

  LocalLifecycleEventTarget get source => event.target;

  RecordScope get scope => RecordScope(
    organizationId: source.organizationId,
    companyId: source.companyId,
    branchId: source.branchId,
  );
}

/// One currently active mapping/target pair discovered by the trusted resolver.
/// The expected target revision and scope are captured in [transaction].
class LocalDataMappingLiveSourceTarget {
  const LocalDataMappingLiveSourceTarget({
    required this.mapping,
    required this.targetRecordId,
    required this.expectedTargetRevision,
    required this.scope,
    required this.sourceSchemaVersion,
  });

  final DataMappingDefinition mapping;
  final String targetRecordId;
  final int expectedTargetRevision;
  final RecordScope scope;

  /// Current source schema version resolved in the caller's transaction.
  final int sourceSchemaVersion;
}

/// Supplies current active mapping definitions and target bindings without
/// opening another database connection. It must return only installed,
/// activated mappings whose reference currently names this exact source record
/// in the requested scope. The executor still rechecks that reference, row,
/// permissions, schema, and revisions before writing.
abstract interface class LocalDataMappingLiveSourceResolverPort {
  Future<List<LocalDataMappingLiveSourceTarget>> resolveActiveTargetsWithin(
    Transaction transaction,
    LocalDataMappingSourceChangeEvent event,
  );
}

/// Re-establishes the actor from the event against current local identity and
/// permission state. It must use [transaction] only and fail closed on mismatch.
abstract interface class LocalDataMappingSourceChangeAuthorizationPort {
  Future<void> reauthorizeWithin(
    Transaction transaction,
    LocalDataMappingSourceChangeEvent event,
  );
}

/// Advances a live binding after a successful refresh so a later source event
/// can still use the target's current revision. Implementations receive the
/// same transaction as the record update and must fail closed on stale state.
abstract interface class LocalDataMappingLiveBindingRevisionPort {
  Future<void> recordMappingRefreshWithin(
    Transaction transaction, {
    required RecordScope scope,
    required LocalDataMappingExecutionResult result,
    required int sourceSchemaVersion,
  });
}

/// Routes one exact-scope source change through active live mappings.
///
/// This component owns no event subscription, transaction, timer, database
/// connection, persistence, or network path. The caller must propagate any
/// thrown failure out of its transaction so earlier mapping updates roll back.
class LocalDataMappingLiveSourceRefresh {
  LocalDataMappingLiveSourceRefresh({
    required LocalDataMappingExecutor executor,
    required LocalDataMappingLiveSourceResolverPort resolver,
    required LocalDataMappingSourceChangeAuthorizationPort authorization,
    required LocalDataMappingLiveBindingRevisionPort bindingRevision,
  }) : _executor = executor,
       _resolver = resolver,
       _authorization = authorization,
       _bindingRevision = bindingRevision;

  final LocalDataMappingExecutor _executor;
  final LocalDataMappingLiveSourceResolverPort _resolver;
  final LocalDataMappingSourceChangeAuthorizationPort _authorization;
  final LocalDataMappingLiveBindingRevisionPort _bindingRevision;

  Future<LocalDataMappingLiveSourceRefreshResult> refreshWithin(
    Transaction transaction,
    LocalDataMappingSourceChangeEvent event,
  ) async {
    event.scope.validate();
    await _authorization.reauthorizeWithin(transaction, event);
    final candidates = await _resolver.resolveActiveTargetsWithin(
      transaction,
      event,
    );
    if (candidates.length > maxLocalDataMappingLiveSourceTargets) {
      throw const LocalDataMappingLiveSourceRefreshException(
        'DATA_MAPPING_TARGET_LIMIT',
      );
    }

    final matched = <LocalDataMappingLiveSourceTarget>[];
    final identities = <String>{};
    for (final candidate in candidates) {
      _requireScope(candidate.scope, event.scope);
      if (candidate.sourceSchemaVersion != event.sourceSchemaVersion ||
          candidate.expectedTargetRevision < 1 ||
          !_liveMappingRecordId.hasMatch(candidate.targetRecordId)) {
        throw const LocalDataMappingLiveSourceRefreshException(
          'DATA_MAPPING_STALE_SOURCE',
        );
      }
      final mapping = candidate.mapping;
      if (mapping.rules.isEmpty ||
          mapping.rules.length > maxLocalDataMappingCopyFields) {
        throw const LocalDataMappingLiveSourceRefreshException(
          'DATA_MAPPING_INVALID',
        );
      }
      final affected = mapping.rules.any(
        (rule) =>
            rule.source.moduleId == event.source.moduleId &&
            rule.source.docTypeName == event.source.docTypeName &&
            event.changedFieldNames.contains(rule.source.fieldName),
      );
      if (!affected) continue;
      _validateLiveMapping(mapping, event);
      final target = mapping.rules.first.target;
      final key =
          '${target.moduleId}/${target.docTypeName}/${candidate.targetRecordId}';
      if (!identities.add(key)) {
        throw const LocalDataMappingLiveSourceRefreshException(
          'DATA_MAPPING_TARGET_AMBIGUOUS',
        );
      }
      matched.add(candidate);
    }

    matched.sort((left, right) {
      final leftTarget = left.mapping.rules.first.target;
      final rightTarget = right.mapping.rules.first.target;
      final module = leftTarget.moduleId.compareTo(rightTarget.moduleId);
      if (module != 0) return module;
      final docType = leftTarget.docTypeName.compareTo(rightTarget.docTypeName);
      if (docType != 0) return docType;
      final mapping = left.mapping.id.compareTo(right.mapping.id);
      if (mapping != 0) return mapping;
      return left.targetRecordId.compareTo(right.targetRecordId);
    });

    final results = <LocalDataMappingExecutionResult>[];
    for (final candidate in matched) {
      final result = await _executor.executeWithin(
        transaction,
        LocalDataMappingExecutionRequest(
          mapping: candidate.mapping,
          targetRecordId: candidate.targetRecordId,
          scope: candidate.scope,
          expectedTargetRevision: candidate.expectedTargetRevision,
          expectedSourceRevision: event.sourceRevision,
          trigger: LocalDataMappingRefreshTrigger.sourceChange,
          selectedReferenceRecordId: event.source.recordId,
        ),
      );
      await _bindingRevision.recordMappingRefreshWithin(
        transaction,
        scope: candidate.scope,
        result: result,
        sourceSchemaVersion: event.sourceSchemaVersion,
      );
      results.add(result);
    }
    return LocalDataMappingLiveSourceRefreshResult(results);
  }

  void _validateLiveMapping(
    DataMappingDefinition mapping,
    LocalDataMappingSourceChangeEvent event,
  ) {
    final first = mapping.rules.first;
    if (mapping.rules.any(
      (rule) =>
          rule.semantics != DataMappingSemantics.live ||
          rule.refresh != DataMappingRefresh.onSourceChange ||
          rule.cardinality != DataMappingCardinality.one ||
          rule.source.moduleId != event.source.moduleId ||
          rule.source.docTypeName != event.source.docTypeName ||
          !_liveMappingFieldName.hasMatch(rule.source.fieldName) ||
          rule.reference.recordAlias != rule.target.recordAlias ||
          rule.reference.moduleId != rule.target.moduleId ||
          rule.reference.docTypeName != rule.target.docTypeName ||
          rule.reference.recordAlias != first.reference.recordAlias ||
          rule.reference.moduleId != first.reference.moduleId ||
          rule.reference.docTypeName != first.reference.docTypeName ||
          rule.reference.fieldName != first.reference.fieldName ||
          rule.target.moduleId != first.target.moduleId ||
          rule.target.docTypeName != first.target.docTypeName ||
          rule.target.recordAlias != first.target.recordAlias ||
          rule.source.moduleId != first.source.moduleId ||
          rule.source.docTypeName != first.source.docTypeName,
    )) {
      throw const LocalDataMappingLiveSourceRefreshException(
        'DATA_MAPPING_INVALID',
      );
    }
  }

  void _requireScope(RecordScope actual, RecordScope expected) {
    actual.validate();
    if (actual.organizationId != expected.organizationId ||
        actual.companyId != expected.companyId ||
        actual.branchId != expected.branchId) {
      throw const LocalDataMappingLiveSourceRefreshException(
        'DATA_MAPPING_SCOPE_MISMATCH',
      );
    }
  }
}

class LocalDataMappingLiveSourceRefreshResult {
  LocalDataMappingLiveSourceRefreshResult(
    Iterable<LocalDataMappingExecutionResult> executions,
  ) : executions = List.unmodifiable(executions);

  final List<LocalDataMappingExecutionResult> executions;
}

class LocalDataMappingLiveSourceRefreshException implements Exception {
  const LocalDataMappingLiveSourceRefreshException(this.code);

  final String code;

  @override
  String toString() => 'LocalDataMappingLiveSourceRefreshException($code)';
}
