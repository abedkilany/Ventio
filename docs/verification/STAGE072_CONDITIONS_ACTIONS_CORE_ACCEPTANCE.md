# Stage 072 Core condition/action graph contract

Status: source and authored cases only; all cases are **NOT_RUN**. This file does
not claim Stage 072 runtime or acceptance.

## Scope and source trace

Roadmap criteria are in `VENTIO_ROADMAP.md:940-951`. This slice provides the
bounded, pure Core graph contract in
`packages/ventio_core/lib/src/condition_action_graph.dart`, exported by
`packages/ventio_core/lib/ventio_core.dart`. Conditions use the frozen typed
`BusinessRuleExpression` contract from
`packages/ventio_core/lib/src/business_rules.dart`.

The version-1 graph admits only branch, action, and end nodes. Nodes have stable
unique IDs; the entry is the first declared node; every edge points forward;
all nodes must be reachable and the graph must have an end. Limits are 128
nodes, 32 action nodes, 32 deterministic action operations/field assignments,
and the inherited 256 expression nodes at depth 16. Unknown keys and action
kinds are rejected. Action nodes carry explicit record/module/DocType targets
and finite set-field, create-record, update-record, or stable message-key
payloads. Validation checks condition types, declared resource identity,
writable field/type compatibility, assignment uniqueness, update ID reference
type, and permission string shape. It emits a validation-plan wrapper and has
no evaluator or side effects.

The corresponding authored cases are in
`packages/ventio_core/test/stage072_condition_action_graph_test.dart`:

- `S072-CORE01` bounded graph round-trip, explicit branch paths, action order.
- `S072-CORE02` cycle, unreachable/unknown/unsafe graph rejection.
- `S072-CORE03` typed create/update targets, wrong type, protected field, and
  undeclared target rejection.
- `S072-CORE04` assignment and total operation budget rejection.
- `S072-CORE05` stable message-key-only contract.

Every case is **NOT_RUN** under D-W02-003. No test, analyzer, formatter,
build, check, product command, or CI command was run for this delivery.

## Deliberately pending Native integration

The Stage 072 roadmap also requires actual branch evaluation and effects. Those
remain gated on the S071 Native transaction contract and its review. This Core
slice does not execute true/false/null branches, resolve row scope, authorize a
user, activate a rule, persist a graph, invoke create/update/message operations,
deduplicate triggers, or provide rollback. The Native lane must validate the
full graph before activation, evaluate it with a deterministic visit/action
budget, and commit all effects atomically under the current principal. Failure
of a later action must roll back earlier effects. Permission denial, duplicate
triggers, null-condition execution, action order, and transaction rollback
therefore still require Native integration tests before acceptance.

S071-owned `business_rules.dart`, metadata/package persistence, Native runtime,
facade, transaction, and repository paths were not changed. The additional
runtime test identities remain proposals for that integration: `S072-NATIVE01`
true/false/null and nested branch decisions; `S072-NATIVE02` action order and
bounded visit behavior; `S072-NATIVE03` invalid graph rejected before
activation; `S072-NATIVE04` transaction rollback when the second action fails;
`S072-NATIVE05` authorization denial and duplicate-trigger deduplication.
