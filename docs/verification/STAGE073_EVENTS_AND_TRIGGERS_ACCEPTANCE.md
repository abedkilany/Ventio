# Stage 073 — Events and triggers

**Stage:** S073 Events and triggers (LOCAL)  
**Roadmap reference:** 43  
**Prerequisites:** S003, S046, S070, S071, S072  
**Work package:** W02-S073-LOCAL-EVENT-CONTRACT/1  
**Pinned candidate:** `3d2b00dde972a51070c94fd715938f3b7c5fdf38` (tree `0364fc6fb5c05de29a390033bca7beb394348002`)  
**Status:** Core catalog plus standalone Native outbox repository/test source authored; all S073 cases NOT_RUN. No store composition, dispatcher, lifecycle hooks, or acceptance claim.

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
| Bounded recursion and fail-closed cycle checks | `LocalLifecycleEventChain`, eight-trigger cap; `S073-CORE04` | Source authored; NOT_RUN. Runtime integration remains pending. |
| Authenticated actor and metadata-only event payload | Validated typed envelope and target identity; `S073-CORE02`, `S073-CORE05` | Data shape authored. `S073-CORE05` directly rejects malformed logical event and correlation IDs, empty organization/company/branch scope IDs, invalid actor, invalid record identity, and invalid trigger identity. Native must take actor from the authenticated operation and reauthorize handlers before reads. |
| Restart-safe delivery, transaction rollback and event attribution | Native outbox repository source and `S073-NATIVE01` through `S073-NATIVE04` below | FFI source cases authored, NOT_RUN. Table creation is explicit and transaction scoped; active-store composition, source-mutation enqueue, dispatcher/recovery loop and hook attribution remain pending. |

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

## Remaining S073 obligations

The new table/repository is not yet composed through
`packages/ventio_native_client/lib/src/application_manager/local_extension_store.dart`.
The Coordinator must add that table to the existing transactional open-time
schema creation and construct/register the repository in the store composition;
this task deliberately leaves those shared owner paths unchanged. Source
mutation repositories must later enqueue with their existing transaction, and
a worker must reauthorize the event actor before record reads/effects. Before-
commit hooks, after-commit dispatch/restart recovery and full event attribution
remain unimplemented. Required runtime evidence still needs create/update/
transition triggers, duplicate delivery, rollback, recursive cycle, post-
commit failure/restart recovery and event correlation. S003, S046, S070, S071
and S072 prerequisite acceptance remains independently tracked. No tests,
analyzers, formatter, checks, builds, CI, retries or Wave01 commands were run
for this source slice. Completed and dead-row retention is intentionally not
defined in this foundation and needs an owner-approved lifecycle policy before
production composition. The Core lifecycle types are not yet exported by
`packages/ventio_core/lib/ventio_core.dart`; this repository imports the existing
Core source module directly to avoid duplicating contracts. A public export is
a small shared integration decision, not part of this isolated path set.
