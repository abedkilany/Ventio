# Stage 072 Native execution contract — proposal

**Status:** review proposal only; not frozen, implemented, verified, or accepted.
This document proposes a Native boundary for S072's existing versioned Core
graph. It changes no runtime behavior and adds no persistence or schema.
All existing S072 identities remain **NOT_RUN**.

## Scope and compatibility

S072's `ConditionActionGraph` and pure `ConditionActionGraphEvaluator` remain
the declarative and planning contracts. The evaluator selects an ordered list
of reached action nodes from authorized snapshots; it does not authorize,
persist, execute, or message. Native must rebuild the resource catalog from the
current active DocTypes and validate the complete graph before activation and
again before every run. Caller-supplied resource catalogs, permissions,
identity, scope, record values, and transaction handles are never authority.

This proposal fits the existing S071 transaction pattern: the repository owns
the outer write transaction, resolves records and permissions inside it, and
invokes ordinary transaction-scoped create/update use cases. It does not widen
S071's `BusinessRuleDefinition` or `applyBusinessRuleBatch` contract.

## Invocation inputs and alias bindings

An invocation has one validated `RecordScope` and an authenticated local
principal supplied by the application service. Every graph resource alias used
by a condition or existing-record action must have exactly one input binding:

- alias, module ID, and DocType must exactly match the active resource catalog;
- the binding contains an opaque record ID and expected revision;
- two aliases in one invocation may not bind the same physical record;
- every bound row is resolved inside the transaction and checked for current
  scope, existence, deletion, row policy, and expected revision;
- evaluation receives only an immutable projection of fields authorized by the
  current S043 read policy. Unreadable values, guessed values, and write-only
  prior values are absent from that snapshot.

Aliases identify record types as well as invocation bindings. A create action's
target alias identifies the DocType to create; it does not name a preexisting
record or supply an ID. Native generates each new record ID internally.

## Snapshot and action-order semantics

For each invocation, Native loads all required current records and readable
fields from one transaction snapshot, verifies their expected revisions, and
freezes those values for the invocation. Branch conditions, action assignment
expressions, and update record-ID expressions all evaluate against that same
immutable snapshot. An earlier effect does not change what a later expression
or branch reads. This keeps evaluation deterministic and prevents a rule from
reading data introduced by its own writes.

The Core evaluator determines one forward path and returns reached action
nodes in path order. Native applies those actions in that order in the same
transaction. Repeated writes to a prebound record are permitted and ordered;
Native carries forward the transaction's current revision between those writes
and still uses the ordinary update path for each one. Expressions continue to
use the initial frozen snapshot. Each action node is visited at most once by the
forward-only graph; existing Core bounds remain 128 nodes, 32 action nodes,
32 action operations/assignments, and 256 expression nodes at depth 16. A
Native request should retain S071's maximum of 100 invocations.

## Action target rules

**setField.** The target reference must name an input alias and a field that is
still writable under the active DocType and current field policy. Its declared
permission must match the active DocType operation permission. Native rechecks
that permission as the authenticated user inside the transaction, then calls
the normal update use case.

**createRecord.** The target alias must match an active DocType that permits
creation. Native checks `platform.records.create`, the declared action
permission, current row/field policy, lifecycle initialization, required and
calculated fields, references, uniqueness, and ordinary schema validation.
The create path generates the record ID and writes audit/history in the same
transaction. The action returns only a created-record result (action node ID,
opaque record ID, and initial revision) after commit; it returns no record
values. Version 1 has no expression or alias syntax for referring to a newly
created record later in the same graph. A later action may target only a
prebound input record. A future created-record reference feature needs an
explicit versioned Core contract and authorization design.

**updateRecord.** The action target must match a prebound input alias and its
declared active DocType. The `recordId` expression must evaluate to a valid
reference exactly equal to that alias binding's record ID; otherwise the run
fails closed. Native uses the binding's expected revision for the first update
and the transaction-returned revision for any later ordered update to that same
binding. This proposal deliberately disallows expression-directed lookup of an
arbitrary additional row. Native checks `platform.records.update`, the action
permission, active schema, current row/field policy, revision, lifecycle
mutability, pending-command/conflict state, references, and all ordinary update
validation through `updateRecord`.

**showMessage.** For manual runs, this action contributes its stable message
key to ordered response data; it does not directly display or dispatch UI. The
complete graph must be checked against an explicit application localization
allowlist before activation and again before execution. The inspected Core
contract checks a finite key pattern, but this review found no Native allowlist
API; defining and owning that catalog is an implementation prerequisite, not
an existing guarantee. This proposal permits `showMessage` only on manual
runs; all automatic graphs reject it. In particular, automatic after-commit
graphs must reject it until a durable notification sink and acknowledgement
contract exist. Automatic execution does not interpret the key as a manual
response or directly display UI.

## Authorization, transaction, and result semantics

Recheck the authenticated session, `platform.records.read` where snapshots are
needed, the relevant `platform.records.create`/`platform.records.update`
permission, each action's declared permission, current row and field policies,
and current active schemas within the write transaction. A permission string
embedded in a graph is a declaration to compare with the active schema; it is
never itself a grant. Apply effects through the ordinary repository use cases
so lifecycle rules, revision history, audit events, and all existing write
validation remain authoritative.

The whole submitted invocation batch is one atomic unit. False and null branch
values select their explicit graph edges; they do not imply a failed
condition. A path with no action nodes reports `NO_ACTIONS`. A path containing
only `showMessage` actions is a successful manual invocation whose ordered keys
are included in the response after the transaction commits. Other valid
invocations may commit. Any
malformed graph/binding, permission or projection denial, stale revision,
invalid target/value, lifecycle denial, or effect failure aborts the
transaction. Earlier effects and success audit/history roll back, the failing
invocation reports a bounded failure, prior attempted invocations report rolled
back, and later invocations report not run. Deferred authorization-denial audit
events may be persisted only after rollback using the frozen approved denial
vocabulary and a safe opaque/null target ID.

On commit, the bounded manual-run result preserves invocation and action order
and includes statuses, stable error codes where applicable, revision/change
metadata, created-record result IDs, and ordered stable message keys. Message
ordinals are contiguous across the receipt, ordered first by invocation order
and then by action path order. It never
includes record field values. The UI may resolve and display allowlisted keys
only from a committed result. If any action fails, message keys and
created-record results from the rolled-back transaction are discarded. A
retry after a commit-but-lost-response returns the prior committed result with
the same keys and receipt ID, without repeating effects. UI display is not
exactly once: clients should deduplicate each key using `(receiptId,
messageOrdinal)` where possible, but the contract does not promise that display
and receipt acknowledgement are atomic.

## Activation and idempotency

The current S072 local draft store is explicitly not an activation or execution
store. `LocalExtensionStore` owns the single workspace SQLite database, opened
at schema version 28 in `local_extension_store.dart:945-963`. Its existing
post-open initializer registers additive local tables inside a transaction
(`local_extension_store.dart:1360-1367`); an S072-owned receipt repository and
table should be composed there, through the store, rather than using a second
database or the audit log. Whether registration requires a version bump or a
versioned migration must be frozen by the store owner before implementation.

`installed_bundle_json` is the current install snapshot stored with the
extension row (`local_extension_store.dart:973-987`), not an active graph
registry. Activation and apply must require the extension row to be in active
local state, have `installation_state = INSTALLED`, and contain a non-null
stored `installed_bundle_json`. A missing stored snapshot fails closed; do not
treat `readInstalledBundle`'s draft/legacy fallback to `exportBundle` as
installed-package evidence. Native must parse the stored snapshot and repeat
the existing consistency checks against installed version, extension metadata,
and current DocType rows (`local_extension_store.dart:2099-2144`), then hash its
canonical representation. It is not sufficient to hash the raw JSON text.

At activation, read and validate the stored snapshot, compute the agreed
fingerprint, and persist the active graph in the same transaction. At apply,
re-read state, stored snapshot and current DocType metadata, validate and
recompute the fingerprint in the same write transaction as permission checks
and effects. Do not call a helper that opens its own transaction and then rely
on that result for the later mutation transaction; that leaves a time-of-check
to time-of-use gap. A changed snapshot or fingerprint fails closed pending
reactivation. Activation ownership and the full set of inputs to an
active-graph fingerprint remain open; candidate inputs include the revalidated
install snapshot and current effective DocType metadata. Apply-time graph,
schema, message-key, and permission validation remains mandatory regardless of
any stored fingerprint.

Proposed manual-run receipt storage is a new S072-owned additive table and
repository exposed through `LocalExtensionStore`. A receipt key is the tuple
`(workspaceId, userId, moduleId, docType, graphId, graphVersion,
executionId)`. Workspace/user come from the live authenticated session inside
the transaction; module, DocType, graph ID and graph version come from the
current trusted active graph. Store a canonical request hash plus a bounded
versioned result payload (including receipt ID, ordered message keys, and
ordered effect results). The request hash covers the canonical graph payload,
scope, and ordered alias bindings including record IDs and expected revisions.
A repeated key with the same hash returns that stored result as a replay; the
same key with a different request hash fails closed with
`IDEMPOTENCY_KEY_CONFLICT`. Generate the execution ID before entering any
retryable write callback. Insert the
success receipt in the same transaction as graph effects, revision history,
and success audit, so neither effects without a receipt nor a receipt without
effects can commit. A failure rolls the transaction back and does not create a
success receipt; deferred denial audit remains post-rollback. A replay still
revalidates the live session, current module/install state, and current
permissions before returning the saved result; revoked or invalid scope fails
closed without reapplying effects or disclosing the prior result.

`local_audit_events` is not suitable as a receipt store: its event schema has
no request hash or result payload (`local_audit_event_repository.dart:170-200`)
and its retention prunes events older than 365 days and keeps at most 10,000
rows (`local_audit_event_repository.dart:317-333`). Receipt retention/eviction,
module-uninstall behavior, and backup/restore compatibility remain open and
must be settled before promising replay protection across those boundaries.

Each explicit manual run carries an opaque execution ID generated once before
the repository's retryable transaction callback. A durable receipt uses the
exact composite key `(workspaceId, userId, moduleId, docType, graphId,
graphVersion, executionId)`; its canonical request hash prevents reuse of that
key with different graph payload, scope, or bindings.
The successful result receipt and all effects commit atomically. Repeating the
same key and request returns the prior result without effects; the same key
with a different request hash fails with bounded code
`IDEMPOTENCY_KEY_CONFLICT`.
Receipt persistence must be owned and reviewed with the Native store/schema
owner before runtime work; it is not present in the S071 batch contract.
The stored response marks replay explicitly and returns the same message keys.
The client may suppress a repeat display by deduplicating `(receiptId,
messageOrdinal)`; absent that client behavior, duplicate display is possible.

S072 does not subscribe to or dispatch automatic record triggers. Automatic
before/after-commit behavior remains gated on S073 Native event hooks, outbox,
and recovery. Automatic after-commit graphs reject `showMessage` until a
durable notification sink and acknowledgement contract exist. When enabled
later, S073's trusted delivery supplies
`(logicalEventId, triggerId)` as the idempotency key; the handler receipt and
rule effects must be atomic with one another, use the authenticated event
actor, honor the frozen event scope, and enforce S073's ancestry/cycle bounds.
After-commit delivery is at least once, so a trigger may be delivered again but
must not reapply committed rule effects. S072 manual execution IDs and S073
event-delivery keys are distinct namespaces; callers cannot supply an actor or
forge an event key through a rule graph.

## Review decisions still required

These are explicit implementation seams, not claims that current APIs already
provide the behavior:

- The current device-local graph store is draft-only. The owner of extension
  activation/package persistence must choose the compatible active-graph
  storage location. Require active-local and installed state plus a non-null
  stored installed bundle snapshot; reject the legacy/draft export fallback as
  package evidence. Revalidate and canonical-hash that snapshot inside the same
  transaction as graph activation and again inside the effect transaction to
  prevent TOCTOU. The complete graph fingerprint inputs are not frozen; agree
  whether current metadata, custom fields, permissions, and localization
  catalog version are included. Apply-time revalidation remains mandatory.
- `LocalExtensionStore` is the version-28 workspace database owner and has an
  existing additive table-registration transaction. Propose a new S072 receipt
  table/repository there, with the live
  workspace/user/module/DocType/graph-ID/graph-version/execution-ID key and
  canonical request hash described above. A hash mismatch for the same key
  returns `IDEMPOTENCY_KEY_CONFLICT`. The S071 API has no receipt store. Freeze table
  migration/version strategy, retention and eviction, uninstall behavior, and
  backup/restore compatibility before implementation; do not reuse
  `local_audit_events` for replay state.
- Core validates message-key syntax, but the inspected Native code has no
  stable key allowlist port. Assign a catalog owner and define localization
  lookup behavior for unknown keys; unknown keys must fail closed before
  activation and execution.
- Manual response delivery cannot guarantee exactly-once UI display across a
  lost reply or process restart. The response carries receipt ID and contiguous
  message ordinals; the client should deduplicate by `(receiptId,
  messageOrdinal)` where possible. Automatic `showMessage` actions remain
  disallowed until a durable notification sink and acknowledgement contract
  exists.
- The existing update action permits a typed reference expression, while this
  proposal requires it to equal a prebound alias ID. Review whether that
  intentionally narrow v1 target rule meets the S072 authoring goal; broader
  target lookup needs explicit row bindings, revision capture, and authorization
  semantics before it is allowed.
- This proposal defines created-record results as response-only. If the product
  needs later graph actions to refer to records created earlier in the same
  run, add a versioned result-reference type and prove its scope, projection,
  and revision semantics before execution support.

## Required Native evidence before acceptance

In addition to the existing S072 Core identities, author NOT_RUN Native cases
for input alias/schema/scope/revision binding; permitted projection and field
denial; true, false, null, nested branches and deterministic action order;
create result generation and the absence of created-record references in v1;
update ID-to-binding mismatch; lifecycle and permission denial; duplicate
manual execution ID returning the same ordered message keys without repeating
effects; client message-key deduplication by receipt and ordinal; rejection of
`showMessage` in automatic after-commit mode until a durable sink/ack exists;
duplicate S073 delivery-key replay when that integration exists; later-action
rollback of writes, revisions, success audit and message results; and stale
schema/permission rejection before activation and at apply time.
No source case is considered executed by this proposal.

## Source references

- `VENTIO_ROADMAP.md:939-959` — S072 execution and S073 trigger requirements.
- `packages/ventio_core/lib/src/condition_action_graph.dart` — bounded graph,
  action kinds, explicit targets, and static validator.
- `packages/ventio_core/lib/src/condition_action_graph_evaluator.dart` — pure
  ordered action-path planner over supplied snapshots.
- `docs/verification/STAGE071_NATIVE_EXECUTION_CONTRACT.md` — existing S071
  bound aliases, transaction, permission, audit/history, and result semantics.
- `docs/verification/STAGE073_EVENTS_AND_TRIGGERS_ACCEPTANCE.md` — frozen
  event key, actor, delivery, and recursion semantics; Native runner remains
  pending.
