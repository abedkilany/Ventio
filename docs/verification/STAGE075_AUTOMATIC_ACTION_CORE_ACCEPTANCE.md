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

All six identities are **NOT_RUN** under D-W02-003. No tests, analyzers,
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
