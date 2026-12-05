# Stage 071 — Native execution contract

**Scope:** Local Native rule execution adapter only. The Core typed definition and validator remain the frozen S071 Core contract.

## Typed boundary

`LocalBusinessRuleBatchRequest` carries one Core `BusinessRuleDefinition`, one validated `RecordScope`, and at most 100 invocations. Each invocation binds every declared record alias to a module, DocType, record ID, and expected revision. Each invocation has the same alias/schema catalog. The definition is submitted as strict declarative data and must be revalidated against the current active schemas on every apply; Native does not trust a previously validated plan or caller-supplied resource catalog.

The Core validator's maximum of 32 aliases and finite operation/expression limits apply. Within an invocation, two aliases cannot bind the same physical record. A physical target may occur only once across a batch, avoiding ambiguous revision composition. Ordered `setField` operations compose in declaration order; a later operation to the same alias/field determines the final value.

## Atomic execution semantics

The entire batch executes in one local write transaction, including multiple modules and DocTypes. Native resolves each alias from current scoped storage, checks row and field read access for referenced values, compares every expected revision, evaluates the validated expression against those authorized snapshots, and validates every effect against the current schema. Each `setField` operation's declared permission is checked against the active identity inside the transaction; ordinary update permission, row/field write policy, lifecycle mutability, conflict/pending-command guards, reference constraints, and record validation also apply.

All writes, revision-history entries and success audit events commit together. Any malformed binding, unavailable/read-denied source, permission denial, stale revision, invalid effect, locked lifecycle state, or persistence failure rolls back every write in the batch. A false top-level condition skips that invocation without writes. Other invocations may proceed; if any invocation fails, earlier successful invocations are reported `ROLLED_BACK`. Results distinguish `SUCCEEDED`, `CONDITION_FALSE`, `FAILED`, and `ROLLED_BACK`; there is no partial success.

S071 supports only the Core `assert` and `setField` operation catalog. No scripts, SQL, dynamic functions, arbitrary executor callbacks, or direct database handles cross the contract. The current local API has no persisted active-rule registry; a future builder may submit a declarative definition, but Native must repeat all schema and authorization checks at apply time.

## Ownership and required evidence

Coordinator owns the shared adapter seam in `local_store_contracts.dart`, `local_extension_store.dart`, `local_application_service.dart`, and `local_record_repository.dart`. A Native interpreter/evaluator may be authored in new paths and tested independently against immutable record snapshots. The repository applies its returned per-invocation patches through the ordinary `updateRecord` policy path using a transaction-scoped repository, so audit/history and lifecycle rules remain in the active transaction.

Required authored Native evidence includes correct and incorrect expressions, authorized multi-record effects with different per-invocation values, false-condition skip, unknown/malformed rules, stale revisions, permission denial, lifecycle denial, failed later invocation rollback of earlier writes and audit/history, and deterministic replay. All new cases remain **NOT_RUN** while D-W02-003 is active.
