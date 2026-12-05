import 'local_business_rule_models.dart';

/// Typed seam for Native rule execution. Implementations revalidate the rule,
/// resolve current records, authorize every effect, and apply one atomic batch.
abstract interface class LocalBusinessRuleExecutionPort {
  Future<LocalBusinessRuleBatchReport> applyBusinessRuleBatch({
    required LocalBusinessRuleBatchRequest request,
  });
}
