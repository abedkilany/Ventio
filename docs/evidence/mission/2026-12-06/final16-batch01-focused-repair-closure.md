# FINAL16 Batch 01 Focused Repair Closure — D-FINAL16-006

## Execution

- Actual dispatch/start observed: `2026-12-06T13:40:20Z` (terminal clock at task start).
- Closure preparation time: `2026-12-06T13:54:30Z`; final stop time will be recorded after push.
- Maximum authorized window: 45 minutes, ending no later than `2026-12-06T14:25:20Z`.
- Repair branch: `final16/batch01-focused-repair`, based on fetched main `69938fd94c567777bbb0f434bf286fd41e865e8f`.
- Work was performed by the dispatched manager only. No worker team was formed.
- Product tests, analyzer, formatter, build, profiling, CI, release and dashboard/telemetry operations were not run.
- Regression definitions were authored but remain `NOT_RUN`.
- Registry remains unchanged at r35: 88/99 delivered, 55/99 accepted. No delivery events were added and no prior closure/candidate files were edited.

## Repair dispositions

### R01 — S079/S078 transaction-bound enqueue: RESOLVED (source; NOT_RUN)

`packages/ventio_native_client/lib/src/jobs/local_job_queue.dart` now exposes `enqueueWithin(Transaction, ...)`. Public `enqueue` retains ownership of `runRetryingWrite`; the new method uses only the caller's transaction. Both route through one validation and insertion path preserving the handler allowlist, payload/key/attempt bounds, live actor binding, idempotency conflict checks, pending-queue bound and durable insertion/readback. This makes schedule enqueue and occurrence advancement share the caller's transaction and roll back together.

Regression sources: `test/jobs/stage078_local_job_queue_test.dart`, `S079-R01-QUEUE01` (public duplicate, conflict, actor binding, outer transaction rollback) and `S079-R01-QUEUE02` (queue capacity). Existing S078 tests cover retry behavior. All are `NOT_RUN` as ordered.

### R02 — S079 failure isolation: RESOLVED (source; NOT_RUN)

`packages/ventio_native_client/lib/src/jobs/stage079_local_schedule.dart` now pins the selected live actor, queries due rows for that actor before applying the limit, and revalidates actor and ownership within each write. Schedule-local malformed/denied requests and queue-capacity failures quarantine only the affected schedule as PAUSED without advancing its occurrence. A redacted `last_error_code` is exposed to its owner; resume clears it and cancel remains available. Authorization revocation and unknown queue/storage failures stop the pass without advancing the current schedule. `builder_studio_shell.dart` stops foreground polling on global failure and presents an explicit retry action, preventing automatic retry storms.

Regression sources: `test/jobs/stage079_local_schedule_test.dart`, `S079-R02-ISOLATION01`, `S079-R02-SESSION01`, and `S079-R02-QUEUEFULL01`. All are `NOT_RUN`.

### R03 — S085 authorized aggregate snapshot: BLOCKED

No source change was made to `records/local_data_aggregation_service.dart`. The current report path fetches endpoints sequentially and re-reads them sequentially; it does not provide one consistent authorized snapshot. Source inspection found no transaction-aware record projection API: `LocalRecordRepository._queryRecords` resolves active schema, field authorization, and rows through multiple transaction-boundary calls, and `LocalAggregateMetadataAdapter._resolve` similarly resolves identity, installed bundles and dependencies using independent calls. Calling these existing APIs inside an outer transaction would nest transactions and is not a safe snapshot implementation.

A correct repair requires a narrowly designed trusted transaction-aware store interface that resolves the exact installed report/dependency graph, schema, actor, field and row policy, and bounded endpoint projections inside one read transaction. This is not safely implementable as a small adapter change in the remaining window. Existing re-read/fail-closed behavior remains, but it is explicitly not claimed to be atomic. Required cross-endpoint consistency, actor revocation, hidden row/field, positive result and snapshot tests were not added because no snapshot implementation exists to validate; `NOT_RUN`.

### R04 — S090 preview authorization: PARTIAL (source; NOT_RUN)

`stage090_print_layout_editor.dart` reloads the authorized projection after current field permissions resolve and rejects changed projection data before rendering. `extension_details_page.dart` pins the preview to the original authenticated session, module and scope; the same record ID must remain authorized across both reads. Empty or changed record identity is rejected. The dialog result is discarded if identity/module/scope changed before save. Existing context/request-token checks continue to discard stale completions and clear preview on new requests.

Regression source `test/application_builder/stage090_print_layout_editor_test.dart`, `S090-R04-EDITOR01`, simulates row revocation between the initial read and display and expects the preview to be discarded. It is `NOT_RUN`.

Limitation: the existing list/read API does not expose a single transaction-bound preview snapshot. The added reread narrows the authorization race and pins the selected row but does not prove atomicity against a policy change after the final read. R04 is therefore partial pending a trusted snapshot-capable preview API and a source-level identity/scope/child-row regression through that API.

## Source review and publishing

- Reviewed impacted queue/scheduler callers, transaction boundary, schedule-management display/retry controls, preview loader/editor callbacks, and authored regression definitions by source inspection only.
- No test execution, analyzer, formatter, build, or automated verification was performed.
- `git diff --check` reported no whitespace errors (ordinary source diff inspection; not a product test).
- Immutable commit/tree, final stop time, and remote push result are recorded in the appended publication receipt below.
- Because R03 remains blocked and R04 is partial, this is a repair-branch handoff, not a claim that all four repairs are complete. Reopen R03 and R04 to the Lead for a transaction-aware design/review. Do not advance to Batch 02 without Lead review and separate Owner authorization.

## Publication receipt

- Actual stop/push time: `2026-12-06T13:55:35Z` (elapsed `15m15s` from observed start).
- Source and closure commit: `620d8bf609a4dc22f693933469f4d3e4094e5716`.
- Tree: `ee28416b0ec625c686dcd3e92c3d970cccd85e9f`.
- Published successfully to `origin/final16/batch01-focused-repair`; remote ref observed at the same commit.
- `origin/main` remained `69938fd94c567777bbb0f434bf286fd41e865e8f`; no main or registry change was pushed.
- Working tree was clean after the published commit.
