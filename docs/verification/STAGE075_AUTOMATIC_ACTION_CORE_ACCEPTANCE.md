# Stage 075 — Core automatic action identity contract

Status: pure Core contract and authored cases only; every case below is
**NOT_RUN**. This slice does not claim automatic action dispatch, durable
execution, runtime acceptance, or S075 acceptance.

## Roadmap criteria and trace

Roadmap S075 is `VENTIO_ROADMAP.md:972-981`, with prerequisites S071, S072,
S073, and S074. The S075 source-only Core contract is
`packages/ventio_core/lib/src/automatic_actions.dart`, exported through
`packages/ventio_core/lib/ventio_core.dart`. It binds an automation revision to
an approved S072 graph identity and one S073 local event kind/phase, specifies
an event-actor execution identity, and carries deterministic idempotency,
retry, disabled, and visible-failure contracts.

| Roadmap requirement | Core contract coverage | Authored case |
| --- | --- | --- |
| Connect approved rules to local events | Strict finite event catalog kind and phase plus exact approved graph identity match. | `S075-CORE01` |
| Define execution identity | Only `eventActor` is representable; Native must take the actor from the authenticated S073 event and reauthorize each effect. | `S075-CORE06` |
| Define idempotency key | Stable key contains logical event ID, trigger ID, automation ID/version, and graph ID/version. | `S075-CORE02` |
| Define bounded retries | Maximum four total attempts (initial plus at most three retries), exponential delay starting at 2 seconds in the fixture, and fixed 60-second initial/300-second delay ceilings. | `S075-CORE03` |
| Make failure visible | Failure projection has a bounded safe code, attempt, and `retryScheduled` or terminal `failed` status; no raw exception message field. | `S075-CORE05` |
| Support durable post-commit actions where needed | Uses S073's fixed `beforeCommit` / `afterCommit` phase contract; after-commit denotes its existing durable post-commit boundary. Durable queueing/recovery remains Native work. | `S075-CORE01` |
| Disabled rule behavior | Disabled binding validates as inert, does not produce a dispatch key, and cannot create an execution failure record. | `S075-CORE04` |

## Conservative contract choices

The roadmap does not prescribe retry numbers or exact key encoding. This
contract chooses a small fixed policy: `maxAttempts` is 1–4 including the
initial attempt; initial retry delay is 1–60 seconds; the maximum delay is
1–300 seconds and must be at least the initial delay. Retries double the delay
per attempt and cap at the declared maximum. These limits bound repeated local
effects and do not introduce a clock, scheduler, callback, or network API into
Core. A `beforeCommit` binding must have exactly one attempt: it remains inside
the S073 mutation transaction and cannot start an independent retry loop.
Retries are available only for `afterCommit` durable post-commit work.

The graph `id`/`version` refers to an approved authored graph revision. It is
separate from `ConditionActionGraph.version`, which identifies the S072 wire
contract. Core validates exact identity against an externally supplied
approved-graph catalog entry; Native must resolve that revision, revalidate
the graph against active schema/permissions, and execute it within the current
principal and transaction boundary.

Only `eventActor` is permitted. There is no implicit system/elevated identity.
The key includes the logical event, trigger, automation revision, and graph
revision so a new approved definition has its own idempotency namespace. Safe
failure codes use a strict identifier grammar; raw exceptions, payloads, and
record values are not representable in the failure projection.

## Authored case inventory

Cases are in `packages/ventio_core/test/stage075_automatic_action_identity_test.dart`:

- `S075-CORE01` strict binding round-trip, catalogued event, and approved graph
  revision match/mismatch.
- `S075-CORE02` stable full idempotency key and non-collision across event and
  automation/graph revisions; event mismatch rejection.
- `S075-CORE03` attempt/delay limits and deterministic capped backoff.
- `S075-CORE04` disabled binding has no dispatch key or failure record.
- `S075-CORE05` safe visible failure status and retry exhaustion behavior.
- `S075-CORE06` authenticated event actor identity only; elevated identity
  rejected.
- `S075-CORE07` a before-commit failure is terminal even when the adapter
  marks it retryable, preserving the caller transaction boundary.

All seven identities are **NOT_RUN** under D-W02-003. No tests, analyzers,
formatter, checks, builds, CI, retries, or Wave01 tests were run for this
delivery.

## Prerequisites and Native work still required

S071, S072, S073, and S074 are roadmap prerequisites; this Core contract does
not assert that their runtime behavior is centrally accepted. Native must
persist approved automation definitions and delivery keys, resolve active
graph revisions, evaluate event filters, reauthorize under the authenticated
actor, and execute S072 effects atomically. For `afterCommit`, it must durably
enqueue work and recover after restart. It must enforce disabled state before
enqueue/dispatch, preserve idempotency across duplicate delivery/crash/retry,
record safe terminal failure status for inspection, and contain failures. The
minimum roadmap create/update, duplicate delivery, crash-before/after,
permission-change, and transaction-failure runtime cases remain pending.

## Native source slice (authored, NOT_RUN)

The isolated Native implementation slice adds
`packages/ventio_native_client/lib/src/events/local_lifecycle_action_executor.dart`
and a transaction-scoped S072 runner method in
`packages/ventio_native_client/lib/src/records/local_record_repository.dart`.
Activation replaces the active graph and its S073 graph bindings in one
transaction through `LocalLifecycleAutomationBindingRepository`; an empty
automatic-action list clears the graph's prior bindings. Runtime execution
rechecks the current event actor and scope, the active graph revision, current
installed package/schema fingerprints, graph permissions, field access, and
the unique target alias before applying effects. S072 receipts are keyed by a
bounded deterministic projection of the complete S075 idempotency key, and
nested record mutations inherit the trusted S073 delivery ancestry.

| Native requirement | Source anchor | Authored case |
| --- | --- | --- |
| Adapt only a current enabled after-commit binding and pass the caller transaction/key | `local_lifecycle_action_executor.dart`; `LocalRecordRepository.executeLocalLifecycleConditionActionWithin` | `S075-NATIVE01` |
| Stable bounded receipt identity for duplicate deliveries | `LocalLifecycleActionReceiptIdentity.fromKey`; transaction-scoped `findReceipt`/`insertReceipt` | `S075-NATIVE02` |
| Disabled and mismatched event/trigger/graph bindings fail closed | Executor validation and current active binding checks | `S075-NATIVE03`, `S075-NATIVE05`, `S075-NATIVE06` |
| Reauthorize event actor and require exact workspace/tenant scope | Executor checks plus `platform.records.read` and per-effect permissions in repository | `S075-NATIVE04` |
| Atomically clear prior graph bindings, including when the new set is empty | `LocalRecordRepository.activateLocalConditionActionGraph`; `LocalLifecycleAutomationBindingRepository.removeGraphBindingsWithin` | `S075-NATIVE11` exercises the clear API; activation callsite remains source-only |
| Reject unsafe multi-alias or automatic message behavior | Repository requires exactly one target alias and rejects `ConditionActionShowMessage`; deterministic rejections become terminal safe dispatcher failures in `LocalLifecycleActionExecutor` | `S075-NATIVE13` |
| Preserve ancestry for nested effects and transaction rollback/idempotency | Scoped repository uses `LocalLifecycleMutationContext.fromDelivery`; effects, nested outbox rows, receipt, and acknowledgement share the dispatcher transaction | `S075-NATIVE14`, `S075-NATIVE15` |
| Contain deterministic graph, capability, and authorization failures | The S075 executor maps known permanent graph/capability/permission failures and `ContractError` to bounded nonretryable codes; transient/unclassified failures still propagate for dispatcher retry handling | `S075-NATIVE12`, `S075-NATIVE13`, `S075-NATIVE15` |

Native case source:
`packages/ventio_native_client/test/events/stage075_local_lifecycle_action_executor_test.dart`
`packages/ventio_native_client/test/events/stage075_local_lifecycle_binding_replacement_test.dart`,
`packages/ventio_native_client/test/events/stage075_native_execution_safety_test.dart`,
and
`packages/ventio_native_client/test/records/stage075_automatic_binding_activation_test.dart`.
`S075-NATIVE01`–`S075-NATIVE15` are authored only and **NOT_RUN**. The new safety cases cover
terminal classification, dead-letter containment for multi-alias/message
graphs, nested trigger ancestry, transaction rollback after a later field
denial, and no duplicate execution on a subsequent recovery call.

## Reachable app dispatch and outcome visibility (R2, authored NOT_RUN)

`ExtensionDetailsPage` now exposes the explicit, bounded “Process pending
automations” action only for an installed active local application. It calls
`LocalApplicationService.recoverPendingLifecycleEvents(maxDeliveries: 25)`;
the existing outbox dispatcher still claims and reauthorizes each event and
keeps effects, receipt, and acknowledgement in its transaction. This is an
on-demand app caller for the durable recovery path; it adds no timer, background
worker, scheduler, or elevated identity.

The page reports only aggregate completed, disabled, retry-scheduled, and
dead-lettered counts. If the local identity is unavailable or recovery fails,
the page shows a bounded localized message and does not expose exception text,
event payloads, or record values. `S075-APP01` covers the reachable bounded
caller and empty-queue result; `S075-APP02` covers identity-loss handling and
safe failure visibility. Both are in
`packages/ventio_native_client/test/application_builder/stage075_lifecycle_recovery_action_test.dart`
and remain **NOT_RUN** under D-W02-003.

The approved graph/event binding UI and lifecycle transaction integration are
integrated in the R2 candidate through S072/S073. S075 programming delivery is
complete on this source candidate; central acceptance and product verification
remain pending.

## Closure coverage map (all source only, NOT_RUN)

The integrated source suite has authored coverage for the closure matrix:

| Obligation | Source cases |
| --- | --- |
| Duplicate logical delivery and stable execution receipt | `S073-NATIVE01`, `S073-NATIVE02`, `S075-NATIVE02`, `S075-NATIVE14` |
| Durable outbox recovery after store reopen | `S073-NATIVE04`, `S073-NATIVE35`, `S075-NATIVE14` |
| Bounded retry and retry exhaustion | `S073-NATIVE05`, `S073-NATIVE10`, `S075-CORE03`, `S075-CORE05` |
| Disabled/revoked binding and current actor reauthorization | `S073-NATIVE07`, `S073-NATIVE19`, `S075-NATIVE03`, `S075-NATIVE04`, `S075-NATIVE09`, `S075-NATIVE11` |
| Transaction rollback, no partial effects, and failure visibility | `S073-NATIVE03`, `S073-NATIVE25`, `S073-NATIVE44`, `S075-NATIVE13`, `S075-NATIVE15`, `S075-APP02` |
| Explicit reachable dispatch with bounded status output | `S075-APP01`, `S075-APP02` |

These tests are authored source, not execution evidence. All listed cases remain
**NOT_RUN** under D-W02-003. The final candidate remains on HOLD for Lead review;
no central acceptance or Owner verification is claimed.
