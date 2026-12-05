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
writable field/type compatibility, assignment uniqueness within each
create/update action, update ID reference type, and permission string shape.
The pure evaluator in
`packages/ventio_core/lib/src/condition_action_graph_evaluator.dart` revalidates
the graph against the supplied resource catalog, accepts bounded typed
snapshots, follows true/false/null edges with deterministic path and expression
budgets, and returns only the selected ordered action-node plan. It performs no
authorization, persistence, messaging, or other side effects.
Nullable Boolean field values route to `whenNull`; logical `and`/`or`/`not`
with null operands fail closed, matching the S071 expression evaluator.

The corresponding authored cases are in
`packages/ventio_core/test/stage072_condition_action_graph_test.dart`:

- `S072-CORE01` bounded graph round-trip, explicit branch paths, action order.
- `S072-CORE02` cycle, unreachable/unknown/unsafe graph rejection.
- `S072-CORE03` typed create/update targets, wrong type, protected field, and
  undeclared target rejection.
- `S072-CORE04` assignment and total operation budget rejection.
- `S072-CORE05` stable message-key-only contract.
- `S072-CORE06` duplicate physical field assignment within one record action is
  rejected. The existing `_requireAssignmentsTarget` validator enforces unique
  target field names for each create/update action; this case directly covers
  that contract. Ordered writes in separate action nodes remain valid.

Every case is **NOT_RUN** under D-W02-003. No test, analyzer, formatter,
build, check, product command, or CI command was run for this delivery.

The pure evaluator cases are in
`packages/ventio_core/test/stage072_condition_action_graph_evaluator_test.dart`:

- `S072-EVAL01` nested branches return selected action nodes in path order.
- `S072-EVAL02` true, false, and null values choose their declared edges.
- `S072-EVAL03` missing, undeclared, and type-invalid snapshot data fails
  closed.
- `S072-EVAL04` reevaluation with a changed resource schema rejects a removed
  field and a changed branch-field type.
- `S072-EVAL05` an oversized graph is rejected by the public graph contract
  before the evaluator can be called.

All five Core evaluator identities are **NOT_RUN**. Evaluation returns an inert
action plan; it does not execute any listed action.

Nested branch planning is already implemented in the Core evaluator's bounded
node walk and selected-action collection. `S072-EVAL01` and `S072-EVAL02`
exercise nested true/false/null outcomes and verify the returned action order;
this gap-closure task adds no evaluator behavior.

The evaluator's node/visit bound is 128 and its expression-node bound is 256,
matching the public `ConditionActionGraph` constructor's limits. Since graph
instances are immutable and the constructor rejects oversized input before an
instance exists, the evaluator's own over-budget rejection branch cannot be
directly reached through the current public contract. `S072-EVAL05` documents
that upstream rejection boundary; it is not a direct evaluator budget-overflow
case. A future direct guard test needs a public construction seam that does not
bypass the graph's validation contract.

## Deliberately pending Native integration

The Stage 072 roadmap still requires execution and effects. The Core evaluator
does not resolve row scope, authorize a user, activate a rule, persist a graph,
execute create/update/message operations, deduplicate triggers, or provide
rollback. The Native lane must validate the full graph before activation,
reauthorize every read and effect, evaluate only authorized current snapshots,
and commit all effects atomically under the current principal. Failure of a
later action must roll back earlier effects. Permission denial, duplicate
triggers, Native null-condition handling, action order, and transaction
rollback therefore still require Native integration tests before acceptance.

S071-owned `business_rules.dart`, metadata/package persistence, Native runtime,
facade, transaction, and repository paths were not changed. The additional
runtime test identities remain proposals for that integration: `S072-NATIVE01`
true/false/null and nested branch decisions; `S072-NATIVE02` action order and
bounded visit behavior; `S072-NATIVE03` invalid graph rejected before
activation; `S072-NATIVE04` transaction rollback when the second action fails;
`S072-NATIVE05` authorization denial and duplicate-trigger deduplication.
