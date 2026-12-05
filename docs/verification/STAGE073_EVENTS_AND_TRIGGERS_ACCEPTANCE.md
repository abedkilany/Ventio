# Stage 073 — Events and triggers

**Stage:** S073 Events and triggers (LOCAL)  
**Roadmap reference:** 43  
**Prerequisites:** S003, S046, S070, S071, S072  
**Work package:** W02-S073-LOCAL-EVENT-CONTRACT/1  
**Pinned candidate:** `3d2b00dde972a51070c94fd715938f3b7c5fdf38` (tree `0364fc6fb5c05de29a390033bca7beb394348002`)  
**Status:** Pure Core catalog and authored test source only; all S073 Core cases NOT_RUN. No dispatcher, outbox, hooks, or acceptance claim.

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
it at least once with the frozen idempotency key. No Native, schema, migration,
repository, facade, or export-barrel paths were changed in this work package.

## Criteria trace

| Roadmap criterion | Source and authored case | Status / boundary |
| --- | --- | --- |
| Finite local lifecycle event catalog | `packages/ventio_core/lib/src/local_lifecycle_events.dart`; `S073-CORE01` | Source authored; NOT_RUN. Four record lifecycle event kinds only. |
| Deterministic before/after semantics | Phase-to-boundary mapping in Core; `S073-CORE01` | Contract only; Native transactional hooks and durable publisher remain unimplemented. |
| Stable logical event delivery and idempotency | Metadata envelope and `LocalLifecycleEventDeliveryKey`; `S073-CORE02`, `S073-CORE03` | Contract only; after-commit outbox/delivery behavior remains unimplemented. |
| Bounded recursion and fail-closed cycle checks | `LocalLifecycleEventChain`, eight-trigger cap; `S073-CORE04` | Source authored; NOT_RUN. Runtime integration remains pending. |
| Authenticated actor and metadata-only event payload | Validated typed envelope and target identity; `S073-CORE02`, `S073-CORE05` | Data shape authored. `S073-CORE05` directly rejects malformed logical event and correlation IDs, empty organization/company/branch scope IDs, invalid actor, invalid record identity, and invalid trigger identity. Native must take actor from the authenticated operation and reauthorize handlers before reads. |
| Restart-safe delivery, transaction rollback and event attribution | Native store/outbox/hooks required | Not covered by this Core-only slice. |

## Authored test identities

- `packages/ventio_core/test/stage073_local_lifecycle_events_test.dart::S073-CORE01 Event catalog is finite and phases have fixed transaction semantics` — NOT_RUN.
- `packages/ventio_core/test/stage073_local_lifecycle_events_test.dart::S073-CORE02 Event envelope round-trips metadata and rejects arbitrary payloads` — NOT_RUN.
- `packages/ventio_core/test/stage073_local_lifecycle_events_test.dart::S073-CORE03 Delivery identity is the logical event and trigger pair` — NOT_RUN.
- `packages/ventio_core/test/stage073_local_lifecycle_events_test.dart::S073-CORE04 Trigger ancestry rejects cycles and chains beyond depth eight` — NOT_RUN.
- `packages/ventio_core/test/stage073_local_lifecycle_events_test.dart::S073-CORE05 Actor, event IDs, target scope, and trigger ancestry are bounded` — NOT_RUN; directly asserts malformed logical/correlation IDs and invalid organization/company/branch scope values.

## Remaining S073 obligations

The Native event catalog persistence, before/after hooks, transactional outbox,
at-least-once delivery, idempotency storage, restart/recovery and runtime
authorization are not implemented here. Required runtime evidence still needs
create/update/transition triggers, duplicate delivery, rollback, recursive
cycle, post-commit failure/restart recovery and event correlation. S003, S046,
S070, S071 and S072 prerequisite acceptance remains independently tracked.
No tests, analyzers, formatter, checks, builds, CI, retries or Wave01 commands
were run for this source slice.
