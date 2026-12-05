import 'package:ventio_core/ventio_core.dart';

import 'local_record_models.dart';

/// One alias-to-record binding used by a bounded Native rule invocation.
class LocalBusinessRuleRecordBinding {
  const LocalBusinessRuleRecordBinding({
    required this.moduleId,
    required this.docTypeName,
    required this.recordId,
    required this.expectedRevision,
  });

  final String moduleId;
  final String docTypeName;
  final String recordId;
  final int expectedRevision;
}

/// The record bindings for one evaluation of a rule.
class LocalBusinessRuleInvocation {
  LocalBusinessRuleInvocation({
    required Map<String, LocalBusinessRuleRecordBinding> recordsByAlias,
  }) : recordsByAlias = Map.unmodifiable(recordsByAlias);

  final Map<String, LocalBusinessRuleRecordBinding> recordsByAlias;
}

/// A single-scope, bounded batch. Native must revalidate [definition] against
/// active schemas and live permissions inside one write transaction.
class LocalBusinessRuleBatchRequest {
  LocalBusinessRuleBatchRequest({
    required this.definition,
    required this.scope,
    required Iterable<LocalBusinessRuleInvocation> invocations,
  }) : invocations = List.unmodifiable(invocations);

  final BusinessRuleDefinition definition;
  final RecordScope scope;
  final List<LocalBusinessRuleInvocation> invocations;
}

class LocalBusinessRuleInvocationResult {
  const LocalBusinessRuleInvocationResult({
    required this.index,
    required this.status,
    this.errorCode,
    this.changedRecords = 0,
  });

  final int index;

  /// SUCCEEDED, CONDITION_FALSE, FAILED, or ROLLED_BACK.
  final String status;
  final String? errorCode;
  final int changedRecords;
}

/// All-or-nothing batch result; a failure never reports partial effects.
class LocalBusinessRuleBatchReport {
  const LocalBusinessRuleBatchReport({
    required this.attempted,
    required this.succeeded,
    required this.skipped,
    required this.failed,
    required this.committed,
    required this.rows,
  });

  final int attempted;
  final int succeeded;
  final int skipped;
  final int failed;
  final bool committed;
  final List<LocalBusinessRuleInvocationResult> rows;
}
