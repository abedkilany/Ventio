# Stage 073 — Events and triggers

**Stage:** S073 Events and triggers (LOCAL)  
**Roadmap reference:** 43  
**Prerequisites:** S003, S046, S070, S071, S072  
**Work package:** W02-S073-LOCAL-EVENT-CONTRACT/1  
**Source starting point:** `b7da680b952015b4b880723fceb61ad529810b0d` (tree `00096364aacfcad2fa87712d1e0f4f3be4b90535`)  
**Status:** Core catalog, Native before-commit execution, after-commit outbox/binding repositories, event-actor reauthorization, S075 transaction-bound executor, and explicit manual store recovery are source-composed; all S073 cases remain NOT_RUN. There is no automatic worker, timer, startup dispatch, or acceptance claim.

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
- **Delete visibility:** Native does not activate `record.deleted` at
  `afterCommit`: the envelope deliberately contains no record snapshot and the
  deleted target is unavailable to the current record reader. Deletion
  automations must use `beforeCommit`, while the authorized target is still
  visible. Unsupported or corrupted post-commit deletion bindings fail closed.
- Generate or reuse the logical event and operation correlation IDs before
  entering a retryable write callback. The event actor comes from the
  authenticated local operation, never a rule/UI-supplied actor field.
- The event envelope contains only actor, logical/correlation IDs, catalog kind,
  and target/scope identity metadata. It has no arbitrary payload or record
  values. A handler must reauthorize before reading records.
- Trigger ancestry is ordered, cycle-free and bounded to eight trigger IDs.
  Repeated trigger IDs and attempts to exceed depth eight fail closed.

The Core file does not enforce identity provenance, run handlers, persist event
rows, or schedule delivery. Native builds before-commit envelopes from the
authenticated operation and runs approved handlers inside the active record
transaction; failure aborts the source mutation. Native inserts after-commit
work in the source transaction and exposes explicit bounded manual recovery
through the composed store. Automatic scheduling remains outside this slice.

## Criteria trace

| Roadmap criterion | Source and authored case | Status / boundary |
| --- | --- | --- |
| Finite local lifecycle event catalog | `packages/ventio_core/lib/src/local_lifecycle_events.dart`; `S073-CORE01` | Source authored; NOT_RUN. Four record lifecycle event kinds only. |
| Deterministic before/after semantics | `packages/ventio_native_client/lib/src/events/local_lifecycle_before_commit_handler.dart`, `local_record_repository.dart`, and `local_record_deletion_repository.dart`; `S073-CORE01`, `S073-NATIVE39` through `S073-NATIVE42` | Before-commit handlers resolve and execute in the caller-owned record transaction with current actor authorization, approved graph revalidation, idempotency receipts, and bounded ancestry. Any handler failure propagates and rolls back the source transaction; cases remain NOT_RUN. |
| Delete target visibility | `local_condition_action_models.dart`, `local_lifecycle_automation_binding_repository.dart`; `S073-NATIVE43`, `S073-NATIVE44` | Native permits delete automation only at before-commit, while the target is visible in the caller transaction. After-commit delete activation is rejected; corrupted bindings fail closed. Cases remain NOT_RUN. |
| Stable logical event delivery and idempotency | Metadata envelope and `LocalLifecycleEventDeliveryKey`; `S073-CORE02`, `S073-CORE03`; `packages/ventio_native_client/lib/src/events/local_lifecycle_event_outbox_repository.dart`, `local_extension_store.dart` | Repository adds idempotent enqueue, leased claims, bounded retry, and completion over caller transactions. Store open creates the outbox table transactionally without a schema-version bump, and explicit recovery is exposed through the store; all cases remain NOT_RUN. |
| Manual after-commit dispatch and current-actor authorization | `packages/ventio_native_client/lib/src/events/local_lifecycle_event_dispatcher.dart`, `local_lifecycle_event_reauthorization.dart`, and `local_extension_store.dart`; `S073-NATIVE06` through `S073-NATIVE14`, `S073-NATIVE32` through `S073-NATIVE34` | `LocalExtensionStore.recoverPendingLifecycleEvents(maxDeliveries:)` exposes an explicit bounded facade over one-item dispatch. Store construction composes the current binding resolver, event-actor reauthorization adapter, transaction-bound S075 executor, and recovery facade. Calls require identity enforcement and a current local session. No open-time dispatch, timer, isolate, or background worker is started. |
| Resolve approved S072 graph/version and enumerate active triggers in the current event scope | `packages/ventio_native_client/lib/src/events/local_lifecycle_automation_binding_repository.dart`, `packages/ventio_native_client/lib/src/records/local_record_repository.dart`; `S073-NATIVE18` through `S073-NATIVE23`, `S073-NATIVE42` | Transaction-scoped binding storage implements phase-specific resolution and bounded immutable trigger lookup. S072 activation validates and writes approved definitions through `LocalRecordRepository.activateLocalConditionActionGraph` in the same graph transaction; each execution resolves the current phase/event/scope binding. |
| Bounded recursion and fail-closed cycle checks | `LocalLifecycleEventChain`, eight-trigger cap; `S073-CORE04` | Source authored; NOT_RUN. Runtime integration remains pending. |
| Authenticated actor and metadata-only event payload | Validated typed envelope and target identity; `S073-CORE02`, `S073-CORE05` | Data shape authored. `S073-CORE05` directly rejects malformed logical event and correlation IDs, empty organization/company/branch scope IDs, invalid actor, invalid record identity, and invalid trigger identity. Native must take actor from the authenticated operation and reauthorize handlers before reads. |
| Restart-safe delivery, transaction rollback and event attribution | Native outbox repository source and `S073-NATIVE01` through `S073-NATIVE05`, `S073-NATIVE24` through `S073-NATIVE27`, `S073-NATIVE35` below | FFI source cases authored, NOT_RUN. The outbox and binding tables are created transactionally on store open without a SQLite version bump. Mutation hooks enqueue only active scoped trigger IDs in the source mutation transaction. Delivery remains an explicit caller-triggered recovery operation, with durable leases surviving store reopen. |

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
- `packages/ventio_native_client/test/events/stage073_local_lifecycle_event_terminal_test.dart::S073-NATIVE15 current unexpired lease transitions to DEAD and clears lease fields` — NOT_RUN.
- `packages/ventio_native_client/test/events/stage073_local_lifecycle_event_terminal_test.dart::S073-NATIVE16 mismatched token and expired lease cannot mark delivery DEAD` — NOT_RUN.
- `packages/ventio_native_client/test/events/stage073_local_lifecycle_event_terminal_test.dart::S073-NATIVE17 malformed terminal failure code is rejected` — NOT_RUN.
- `packages/ventio_native_client/test/events/stage073_local_lifecycle_automation_binding_repository_test.dart::S073-NATIVE18 resolves the enabled approved binding for the exact event and target scope` — NOT_RUN.
- `packages/ventio_native_client/test/events/stage073_local_lifecycle_automation_binding_repository_test.dart::S073-NATIVE19 disabled, missing, wrong-event, wrong-workspace, and wrong-scope bindings fail closed` — NOT_RUN.
- `packages/ventio_native_client/test/events/stage073_local_lifecycle_automation_binding_repository_test.dart::S073-NATIVE20 graph approval mismatch and malformed persisted rows do not resolve` — NOT_RUN.
- `packages/ventio_native_client/test/events/stage073_local_lifecycle_automation_binding_repository_test.dart::S073-NATIVE21 activation is transaction scoped and rolls back atomically` — NOT_RUN.
- `packages/ventio_native_client/test/events/stage073_local_lifecycle_automation_binding_repository_test.dart::S073-NATIVE22 lists only immutable active triggers for the current scope and event kind` — NOT_RUN.
- `packages/ventio_native_client/test/events/stage073_local_lifecycle_automation_binding_repository_test.dart::S073-NATIVE23 trigger lookup rejects an active binding count above its fixed bound` — NOT_RUN.
- `packages/ventio_native_client/test/events/stage073_local_lifecycle_before_commit_test.dart::S073-NATIVE39 before-commit action failure rolls its effect and source mutation back together` — NOT_RUN.
- `packages/ventio_native_client/test/events/stage073_local_lifecycle_before_commit_test.dart::S073-NATIVE40 before-commit execution uses one stable key and bounded trigger ancestry` — NOT_RUN.
- `packages/ventio_native_client/test/events/stage073_local_lifecycle_before_commit_test.dart::S073-NATIVE41 before-commit ancestry rejects a repeated trigger before effects` — NOT_RUN.
- `packages/ventio_native_client/test/events/stage073_local_lifecycle_automation_binding_repository_test.dart::S073-NATIVE42 before-commit activation and lookup stay exact to event scope` — NOT_RUN.
- `packages/ventio_native_client/test/events/stage073_local_lifecycle_automation_binding_repository_test.dart::S073-NATIVE43 after-commit delete bindings are rejected and corrupted rows fail closed` — NOT_RUN.
- `packages/ventio_native_client/test/events/stage073_local_lifecycle_event_store_integration_test.dart::S073-NATIVE44 composed before-commit hooks cover create update transition delete and rollback` — NOT_RUN.
- `packages/ventio_native_client/test/events/stage073_local_lifecycle_event_recovery_test.dart::S073-NATIVE28 recovery dispatches sequentially and stops at no work with bounded summary` — NOT_RUN.
- `packages/ventio_native_client/test/events/stage073_local_lifecycle_event_recovery_test.dart::S073-NATIVE29 recovery stops immediately on reentry or lease loss` — NOT_RUN.
- `packages/ventio_native_client/test/events/stage073_local_lifecycle_event_recovery_test.dart::S073-NATIVE30 recovery never exceeds requested delivery bound` — NOT_RUN.
- `packages/ventio_native_client/test/events/stage073_local_lifecycle_event_recovery_test.dart::S073-NATIVE31 recovery rejects bounds outside 1..100 before dispatch` — NOT_RUN.
- `packages/ventio_native_client/test/events/stage073_local_lifecycle_event_store_integration_test.dart::S073-NATIVE24 LocalExtensionStore emits metadata-only after-commit events for configured mutation kinds` — NOT_RUN.
- `packages/ventio_native_client/test/events/stage073_local_lifecycle_event_store_integration_test.dart::S073-NATIVE25` through `S073-NATIVE27` — denied/rolled-back mutations, binding overflow, and nested ancestry; NOT_RUN.
- `packages/ventio_native_client/test/events/stage073_local_lifecycle_store_dispatch_test.dart::S073-NATIVE32 store exposes explicit bounded recovery and stops on no work` — NOT_RUN.
- `packages/ventio_native_client/test/events/stage073_local_lifecycle_store_dispatch_test.dart::S073-NATIVE33 store recovery rejects bounds outside the dispatcher cap` — NOT_RUN.
- `packages/ventio_native_client/test/events/stage073_local_lifecycle_store_dispatch_test.dart::S073-NATIVE34 compatibility mode cannot dispatch lifecycle work` — NOT_RUN.
- `packages/ventio_native_client/test/events/stage073_local_lifecycle_store_dispatch_test.dart::S073-NATIVE35 store open leaves pending events untouched until explicit recovery` — NOT_RUN.

## Remaining S073 obligations

The store now composes outbox and binding repositories, current event-actor
reauthorization, the S075 transaction-bound action executor, and an explicit
bounded recovery facade. The outbox and binding tables are added inside the
existing post-open schema transaction without advancing SQLite's user
version. Source mutations enqueue only active, approved after-commit trigger
IDs in their mutation transaction. `recoverPendingLifecycleEvents` is callable
only when identity enforcement is enabled and a local session is active; it
dispatches sequentially up to the caller's 1..100 bound. The store never calls
it during open and creates no timer or background worker. The authored
`S073-NATIVE35` case seeds a pending row, reopens the store, and maps pending
state before explicit recovery to show the open path does not claim or dispatch
it; that case remains NOT_RUN.

Before-commit handler execution is source-composed, with authored rollback,
idempotency-key, ancestry, and binding-resolution cases still NOT_RUN. No
automatic after-commit dispatch or recovery is scheduled after restart; callers must explicitly invoke the
bounded method. Required runtime evidence still needs create/update/transition
dispatch through the composed graph executor, duplicate delivery, permission
revocation, rollback, recursive-cycle rejection, post-commit failure/restart
recovery and event correlation. S003, S046, S070, S071 and S072 prerequisite
acceptance remains independently tracked. No tests, analyzers, formatter,
checks, builds, CI, retries or Wave01 commands were run for this source slice.
Because the existing outbox repository has no explicit
non-retryable terminal method, this dispatcher uses a narrow update guarded by
the active lease token and unexpired lease to mark such work DEAD; stale workers
cannot apply this update. Completed and dead-row retention is intentionally not
defined in this foundation and needs an owner-approved lifecycle policy before
production composition. The Core lifecycle catalog is exported by
`packages/ventio_core/lib/ventio_core.dart` as a public contract; the Native
repository consumes that public export. This source slice adds synchronous
before-commit hooks to create, update, transition, and delete mutations; it
adds no automatic after-commit dispatch behavior.

S072 activation writes approved definitions to the binding repository in the
same transaction as the active graph, using an explicit tenant scope. Its
request validator accepts either supported phase, rejects duplicate trigger
identities, and delegates the single-attempt before-commit retry constraint to
the Core validator.
Reactivation clears prior rows for that graph before adding the requested
enabled definitions, including an empty binding set. The Native binding
repository accepts both phases. The resolver fails closed on inconsistent
persisted rows; the S075 executor rechecks the current active graph, installed
package/schema fingerprints, and current permissions before effects. The
before-commit source tests cover handler rollback, stable event identity,
ancestry, exact-scope resolution, the four composed store mutation hooks, and
an atomic failure path; all remain NOT_RUN. Native explicitly supports delete
automation only before commit, when the target remains visible. It rejects
post-commit delete bindings because the metadata-only envelope does not retain
record values and the current record reader excludes deleted targets.
Central S072/S073 acceptance and integrated runtime evidence remain pending.
