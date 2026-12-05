# Stage 073 — Events and triggers

**Stage:** S073 Events and triggers (LOCAL)  
**Roadmap reference:** 43  
**Prerequisites:** S003, S046, S070, S071, S072  
**Work package:** W02-S073-LOCAL-EVENT-CONTRACT/1  
**Pinned candidate:** `3d2b00dde972a51070c94fd715938f3b7c5fdf38` (tree `0364fc6fb5c05de29a390033bca7beb394348002`)  
**Status:** Core catalog, standalone Native outbox and automation-binding repositories, and manual one-item dispatcher/recovery source authored; all S073 cases NOT_RUN. No store composition, lifecycle hooks, automatic worker, or acceptance claim.

## Frozen local event contract

The pure Core catalog admits exactly `record.created`, `record.updated`,
`record.deleted`, and `record.transitioned`. Each kind may have a
`beforeCommit` or `afterCommit` handler. A logical transition is represented by
`record.transitioned`, not by an extra `record.updated` for the same mutation.
No clock/scheduler event type is in this slice.

- **beforeCommit:** deterministic, local-only handler work runs in the active
  mutation transaction and may veto that mutation. It must not perform external
  effects. A veto aborts the mutation transaction.
- **afterCommit:** enqueue durable handler work in the same transaction as the
  source mutation. Delivery is at least once; handlers use
  `(logicalEventId, triggerId)` as the stable idempotency pair.
- Generate or reuse the logical event and operation correlation IDs before
  entering a retryable write callback. The event actor comes from the
  authenticated local operation, never a rule/UI-supplied actor field.
- The event envelope contains only actor, logical/correlation IDs, catalog kind,
  and target/scope identity metadata. It has no arbitrary payload or record
  values. A handler must reauthorize before reading records.
- Trigger ancestry is ordered, cycle-free and bounded to eight trigger IDs.
  Repeated trigger IDs and attempts to exceed depth eight fail closed.

The Core file does not enforce identity provenance, run handlers, persist event
rows, schedule delivery, or provide transaction recovery. Native must enforce
the actor/authorization boundary, invoke before-commit handlers within the
source transaction, insert after-commit work in that transaction, and process
it at least once with the frozen idempotency key. The Native outbox source below
implements transaction-scoped persistence primitives only; it is not composed
into the application store and does not dispatch or execute handlers.

## Criteria trace

| Roadmap criterion | Source and authored case | Status / boundary |
| --- | --- | --- |
| Finite local lifecycle event catalog | `packages/ventio_core/lib/src/local_lifecycle_events.dart`; `S073-CORE01` | Source authored; NOT_RUN. Four record lifecycle event kinds only. |
| Deterministic before/after semantics | Phase-to-boundary mapping in Core; `S073-CORE01` | Contract only; Native transactional hooks and durable publisher remain unimplemented. |
| Stable logical event delivery and idempotency | Metadata envelope and `LocalLifecycleEventDeliveryKey`; `S073-CORE02`, `S073-CORE03`; `packages/ventio_native_client/lib/src/events/local_lifecycle_event_outbox_repository.dart` | Repository source adds idempotent enqueue, leased claims, bounded retry, and completion over a caller transaction. No store open-time table creation or runtime caller is wired; all tests NOT_RUN. |
| Manual after-commit dispatch and current-actor authorization | `packages/ventio_native_client/lib/src/events/local_lifecycle_event_dispatcher.dart`; `S073-NATIVE06` through `S073-NATIVE10` | Explicit one-item dispatch resolves the current trigger/scope, reauthorizes the recorded event actor, and executes effects plus lease-guarded acknowledgement in one transaction. It passes the S075 versioned event/trigger/automation/graph key to the executor; the existing outbox row retains its `(logicalEventId, triggerId)` primary key. No self-starting worker, timer, or store composition is added. |
| Resolve approved S072 graph/version and enumerate active after-commit triggers in the current event scope | `packages/ventio_native_client/lib/src/events/local_lifecycle_automation_binding_repository.dart`; `S073-NATIVE18` through `S073-NATIVE23` | New transaction-scoped table/repository implements the dispatcher resolver port and exposes a bounded immutable trigger-ID lookup for mutation hooks. It persists enabled after-commit bindings only when the supplied approval identity matches the definition and revalidates the persisted binding/event/scope on resolution. S072 activation must call it transactionally after verifying the current installed graph; store composition remains pending. |
| Bounded recursion and fail-closed cycle checks | `LocalLifecycleEventChain`, eight-trigger cap; `S073-CORE04` | Source authored; NOT_RUN. Runtime integration remains pending. |
| Authenticated actor and metadata-only event payload | Validated typed envelope and target identity; `S073-CORE02`, `S073-CORE05` | Data shape authored. `S073-CORE05` directly rejects malformed logical event and correlation IDs, empty organization/company/branch scope IDs, invalid actor, invalid record identity, and invalid trigger identity. Native must take actor from the authenticated operation and reauthorize handlers before reads. |
| Restart-safe delivery, transaction rollback and event attribution | Native outbox repository source and `S073-NATIVE01` through `S073-NATIVE04` below | FFI source cases authored, NOT_RUN. Table creation is explicit and transaction scoped; active-store composition, source-mutation enqueue, automatic worker/restart scheduling and hook attribution remain pending. |

## Authored test identities

- `packages/ventio_core/test/stage073_local_lifecycle_events_test.dart::S073-CORE01 Event catalog is finite and phases have fixed transaction semantics` — NOT_RUN.
- `packages/ventio_core/test/stage073_local_lifecycle_events_test.dart::S073-CORE02 Event envelope round-trips metadata and rejects arbitrary payloads` — NOT_RUN.
- `packages/ventio_core/test/stage073_local_lifecycle_events_test.dart::S073-CORE03 Delivery identity is the logical event and trigger pair` — NOT_RUN.
- `packages/ventio_core/test/stage073_local_lifecycle_events_test.dart::S073-CORE04 Trigger ancestry rejects cycles and chains beyond depth eight` — NOT_RUN.
- `packages/ventio_core/test/stage073_local_lifecycle_events_test.dart::S073-CORE05 Actor, event IDs, target scope, and trigger ancestry are bounded` — NOT_RUN; directly asserts malformed logical/correlation IDs and invalid organization/company/branch scope values.
- `packages/ventio_native_client/test/events/stage073_local_lifecycle_event_outbox_test.dart::S073-NATIVE01 enqueues metadata with authenticated actor and stable-key idempotency` — NOT_RUN.
- `packages/ventio_native_client/test/events/stage073_local_lifecycle_event_outbox_test.dart::S073-NATIVE02 expired leases retry, reject stale completion, and complete once` — NOT_RUN.
- `packages/ventio_native_client/test/events/stage073_local_lifecycle_event_outbox_test.dart::S073-NATIVE03 enqueue shares caller transaction rollback and validates bounded ancestry` — NOT_RUN.
- `packages/ventio_native_client/test/events/stage073_local_lifecycle_event_outbox_test.dart::S073-NATIVE04 pending delivery survives database close and authenticated reopen` — NOT_RUN.
- `packages/ventio_native_client/test/events/stage073_local_lifecycle_event_outbox_test.dart::S073-NATIVE05 exhausted delivery attempts become terminal` — NOT_RUN.
- `packages/ventio_native_client/test/events/stage073_local_lifecycle_event_dispatcher_test.dart::S073-NATIVE06 dispatches one item manually after current trigger and actor reauthorization` — NOT_RUN.
- `packages/ventio_native_client/test/events/stage073_local_lifecycle_event_dispatcher_test.dart::S073-NATIVE07 permission revocation dead-letters before action effects` — NOT_RUN.
- `packages/ventio_native_client/test/events/stage073_local_lifecycle_event_dispatcher_test.dart::S073-NATIVE08 expired lease cannot acknowledge or commit stale action effects` — NOT_RUN.
- `packages/ventio_native_client/test/events/stage073_local_lifecycle_event_dispatcher_test.dart::S073-NATIVE09 unsafe port failure codes are reduced to a bounded visible code` — NOT_RUN.
- `packages/ventio_native_client/test/events/stage073_local_lifecycle_event_dispatcher_test.dart::S073-NATIVE10 retryable action failure rolls back effects and schedules one bounded retry` — NOT_RUN.
- `packages/ventio_native_client/test/events/stage073_local_lifecycle_automation_binding_repository_test.dart::S073-NATIVE18 resolves the enabled approved binding for the exact event and target scope` — NOT_RUN.
- `packages/ventio_native_client/test/events/stage073_local_lifecycle_automation_binding_repository_test.dart::S073-NATIVE19 disabled, missing, wrong-event, wrong-workspace, and wrong-scope bindings fail closed` — NOT_RUN.
- `packages/ventio_native_client/test/events/stage073_local_lifecycle_automation_binding_repository_test.dart::S073-NATIVE20 graph approval mismatch and malformed persisted rows do not resolve` — NOT_RUN.
- `packages/ventio_native_client/test/events/stage073_local_lifecycle_automation_binding_repository_test.dart::S073-NATIVE21 activation is transaction scoped and rolls back atomically` — NOT_RUN.
- `packages/ventio_native_client/test/events/stage073_local_lifecycle_automation_binding_repository_test.dart::S073-NATIVE22 lists only immutable active triggers for the current scope and event kind` — NOT_RUN.
- `packages/ventio_native_client/test/events/stage073_local_lifecycle_automation_binding_repository_test.dart::S073-NATIVE23 trigger lookup rejects an active binding count above its fixed bound` — NOT_RUN.

## Remaining S073 obligations

The outbox, automation binding table/repository and explicit dispatcher are not yet composed through
`packages/ventio_native_client/lib/src/application_manager/local_extension_store.dart`.
The Coordinator must add that table to the existing transactional open-time
schema creation and construct/register the repository and dispatcher in the
store composition; this task deliberately leaves those shared owner paths
unchanged. Source mutation repositories must later enqueue with their existing
transaction. The dispatcher remains a manually invoked one-item component;
there is no automatic worker or timer. Before-commit hooks, automatic
after-commit dispatch/restart recovery and full event attribution remain
unimplemented. Required runtime evidence still needs create/update/
transition triggers, duplicate delivery, rollback, recursive cycle, post-
commit failure/restart recovery and event correlation. S003, S046, S070, S071
and S072 prerequisite acceptance remains independently tracked. No tests,
analyzers, formatter, checks, builds, CI, retries or Wave01 commands were run
for this source slice. Because the existing outbox repository has no explicit
non-retryable terminal method, this dispatcher uses a narrow update guarded by
the active lease token and unexpired lease to mark such work DEAD; stale workers
cannot apply this update. Completed and dead-row retention is intentionally not
defined in this foundation and needs an owner-approved lifecycle policy before
production composition. The Core lifecycle catalog is exported by
`packages/ventio_core/lib/ventio_core.dart` as a public contract; the Native
repository consumes that public export. This integration does not add hooks or
dispatch behavior.

The automation binding repository is an isolated additive seam; it is not yet
the S072 activation source of truth. The current Native S072 graph store is
draft-only and does not provide an approved active graph registry. A future
S072 activation/update use case must validate the installed package snapshot,
current graph/schema/permissions, then call `activateApprovedWithin` in that
same transaction and remove a binding on disable, uninstall, revocation, or
replacement. Until that writer is composed, the repository cannot independently
prove that a previously stored approval still matches a changed installed
package; the resolver fails closed for inconsistent persisted rows, while
authoritative freshness remains a composition gate.
