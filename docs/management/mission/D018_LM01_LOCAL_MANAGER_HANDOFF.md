# D-018-LM01 — Local Manager: S049/S050 record-list and grid repair

**Authority:** Lead, following Owner's explicit request to delegate a group to the local manager.
**Status:** ASSIGNED / awaiting local manager ACK; not ACTIVE until acknowledged.
**Base:** 9bdcff335f6c4213ce3f638dc66dd38dea2604e1
**Exclusive implementation branch:** `local-manager/d018-s049-s050-grid-repair` (created and verified at base).
**Parent mission:** D-018 bounded post-gate repairs. This is a subassignment, not new roadmap-stage acceptance or full-regression authorization.

## Objective and frozen scope

Resolve all 13 original non-success test identities below from interrupted local run 20261203T065659989Z (Native 608 passed, 161 failed; archive SHA-256 541e03b8b24574f0fbe3439256673a10ae7932a66776222640911a0638862e76). Previous Lead evidence provisionally reconciles 88/161; 73 outstanding, of which these 13 belong to LM01 and the other 60 remain Lead-owned.

All paths relative to packages/ventio_native_client/test/:

| File | Original failing case |
|---|---|
| application_manager/stage050_grid_preferences_test.dart | S050 read reprojects preferences after live S043 revocation and schema change |
| application_runtime/dynamic_record_grid_page_test.dart | S050 validates text and numeric edits at the trusted write boundary |
| application_runtime/dynamic_record_grid_page_test.dart | S050 keyboard focus traverses cells and Escape cancels editing |
| application_runtime/dynamic_record_grid_page_test.dart | S050 member grid omits S043-denied field names and values |
| application_runtime/dynamic_record_grid_page_test.dart | S050 child reorder and edits save once through parent aggregate |
| application_runtime/dynamic_record_grid_page_test.dart | S050 uses stable ties and stops at 1,000 with generic lookahead |
| application_runtime/stage049_dynamic_record_list_page_test.dart | S049 local pages are bounded, deterministic and accessible |
| application_runtime/stage049_dynamic_record_list_page_test.dart | S049 detail return keeps page and refresh reconciles delete |
| application_runtime/stage049_dynamic_record_list_acceptance_test.dart | S049 persisted rows reload into the reopened local list |
| application_runtime/stage049_dynamic_record_list_acceptance_test.dart | S049 member list omits denied rows and fields in rendered semantics |
| application_runtime/stage049_dynamic_record_list_acceptance_test.dart | S049 empty and failed queries present safe states |
| application_runtime/stage049_dynamic_record_list_acceptance_test.dart | S049 pagination semantics and keyboard actions work both ways |
| application_runtime/stage049_dynamic_record_list_acceptance_test.dart | S049 detail edit returns changed and reloads the retained page |

## Execution rules

1. Use a separate Git worktree or checkout that does not alter Owner's or Lead's existing checkout or uncommitted work. Fetch exact base and verify branch. Acknowledge LM01 through WRMP before making implementation changes. Do not move or write Lead's branch, main, or any shared integration branch. No merge/rebase of moving Lead head without authorization.
2. Own the four named test files and the narrow S049/S050-specific production grid and grid-preferences modules. Lead reserves all other code, including shared record repository, local store, form/details pages, builder router, shared application service, global test config and workflows. If a real root cause requires editing a reserved path, record exact proposed patch and request Lead clearance before changing it. No broad refactor, dependency changes, security weakening, skipped tests, or global timeout increases.
3. Inspect production DynamicDocTypePage routing: standalone local routes now delegate to DynamicRecordGridPage, while older S049 fixtures target the legacy list buttons. Reconcile test selectors, expected ordering, search submission, authorized field controls, keyboard navigation, detail reopen, empty/error states with current contracts, preserving behavioral intent. Do not alter production purely to satisfy outdated selectors. Prioritize real defects, including the S050 live preference reprojection mismatch; reproduce and diagnose before changing expected outcomes.
4. Use real-async boundaries for actual SQLite/password work in widget tests; bounded readiness rather than blind sleeps. Keep test counts (50-page, 1,000 boundary, all denial cases) and all security assertions. Prefer representative real API-created seed plus batch synthetic bulk fixture where appropriate. Document any per-case timeout and why. Run only focused selectors/files in your own local worktree, sequentially when expensive. Avoid rerunning unchanged passing selectors during iterations. No owner-operated test commands, no full regression, no release/build, no new CI workflow. Do not monopolize resources; keep at most one heavy local suite at a time.
5. If failures are related, repair shared root cause once, then validate the affected set. If blocked, report promptly with precise failure, attempted diagnosis, path and proposed resolution. Continue independent remaining cases where safe; do not wait silently.

## Deliverable and gate

Push the implementation branch. For each of 13 original cases, record actual PASS/FAIL/BLOCKED/NOT_RUN, exact candidate SHA, selector, command, duration, test count and evidence location. Preserve raw logs; no sensitive material in public output. Include source/fixture classification, changed files, outstanding risks, and final scoped analyzer/format evidence. Publish checkpoint/ACK and final report on reports/vads-wave-01 via WRMP, appending evidence without overwriting Lead's work or changing global acceptance counts; refetch before updates and reconcile concurrent writes. Return candidate SHA and evidence to Lead; only Lead integrates. Local manager may delegate bounded tasks internally if actually available; no invented worker status.

**STOP at focused delivery. Full regression remains HOLD.**


## Lead decision LM01-C01 — SQLite reopen blocker clearance — 2026-12-03

**APPROVED: bounded investigation; no blanket production rewrite.** This responds to the LM01 clearance request following the 12:00:30 Beirut checkpoint. The local manager retains ownership of all 13 assigned cases and now exclusively owns investigation of the reopen blocker, including read/diagnostic access to `packages/ventio_native_client/lib/src/application_manager/local_extension_store.dart` and `packages/ventio_native_client/lib/src/local_data/local_store_transaction.dart`. Lead reserves both paths from concurrent edits while this decision is active. The rest of LM01 and the full-gate HOLD are unchanged.

Evidence: the original S049 fixture opens the store in setUp, then closes/reopens it inside testWidgets while the original grid is mounted. Prior successful S054-HIDE-01 (32s on 6fb6163) unmounts the form, then performs close, reopen, reauthentication and persisted reads inside tester.runAsync with the same no-isolate factory. S047 backup/reopen and v28 migration checks also succeeded. Source inspection shows LocalExtensionStore.open awaits factory.openDatabase (including WAL, foreign keys, synchronous FULL, busy_timeout) and then a post-open schema transaction; close signs out and awaits coordinator/database close. No exact stalled await is established. LM01's current modified source has not been pushed, so its reported diagnosis is not independently source-verified. Do not infer a general SQLite production defect.

1. Immediately commit/push the existing focused repair checkpoint on the assigned branch (clean, scoped files only; record each PASS as reported on the exact revision if reproducible; otherwise distinguish pre-commit working-tree evidence). Do not repeat the failed 180s experiments.
2. For the existing S049 persistence test: explicitly unmount the grid and settle/dispose pending UI work, drain fixture-owned operations, then perform real close/open/auth/read in one tester.runAsync boundary, using the original factory, exact same path and original persisted data. Do not await a Navigator route's completion from inside the opening callback. Check the actual persisted values before remount, then verify all original UI page assertions. Never substitute a copied or fresh database to satisfy same-path persistence.
3. If still blocked, use a minimal non-widget test with the same factory, file, schema, real workspace/session and representative record, close and reopen same path, reauthenticate/read. Add bounded diagnostic milestones distinguishing raw factory open, onConfigure PRAGMAs, post-open transaction, authentication, and any outstanding handle or queue. Compare with existing transaction/reopen cases. Run only these targeted local diagnostics; use a short per-operation diagnostic deadline with safe cleanup, not repeated 180s hangs.
4. **Conditional production-edit clearance:** only if the independent non-widget reproduction establishes a production defect, narrowly edit the two above files and a targeted regression test (new dedicated test or existing local_transaction_safety_test.dart, reserved to LM01 for this blocker). Report root cause, proposed invariant, exact diff and before/after evidence. If the minimal test passes, fix the widget fixture only; do not change production to compensate for fake-clock/zone behavior. Preserve WAL, foreign keys, transaction serialization, authentication, schema compatibility and durable data; no disabling locks, arbitrary delay, dependency change, timeout inflation, or bypass. If evidence remains inconclusive, checkpoint BLOCKED with exact stalled await and continue other independent cases. Escalate beyond these paths before editing.
5. Continue all remaining independent LM01 cases without waiting for Lead. Update WRMP promptly and publish candidate/evidence; do not run full regression, GitHub Actions, integration or release. Lead reviews and integrates.

ACK LM01-C01 in WORKER_REPORT.md and update telemetry's LM01 status/evidence without claiming final acceptance.


## Lead review LM01-C02 — focused preference projection follow-up — 2026-12-03

Owner requested transmission of this review. Reviewed candidate 33b017b00303e91be2ebcb3626bcaea838dc8f5f against 9bdcff335f6c4213ce3f638dc66dd38dea2604e1: three commits, six authorized paths, recorded focused evidence 13 PASS / 0 FAIL / 0 skipped. Preserve this evidence; integration remains HOLD pending review closure.

Finding: LocalGridPreferencesRepository._run derives schemaFieldNames from parent definition.fields even when childTableFieldName is supplied, whereas _effectiveFields projects the child definition. Exclusion markers may therefore be discarded or incorrectly applied for child layouts, including overlapping parent/child names. This is a source-review finding, not a reproduced runtime failure. Investigate also whether temporary permission denial or fail-closed projection should persist exclusions under the existing S050 contract; do not change semantics without evidence.

ACK LM01-C02 in WORKER_REPORT.md. Continue on the existing LM01 branch from the delivered candidate. Inspect S050 requirements and existing tests, reproduce with distinct parent/child field names and overlapping names, verify saved layout and live revoke/regrant behavior for child and parent independently. If confirmed, narrowly correct schema-name derivation to use the selected grid schema independently of authorization, preserving live permission filtering, user isolation, JSON compatibility and no schema migration. Add focused regression in the assigned preference test file; preserve all existing assertions. Run only new/directly affected focused selectors and scoped format/analyzer checks; no broad reruns, release, Actions, merge or main edits. Report exact candidate, diff, commands, exits and evidence; if contract ambiguity or reserved-path change is needed, escalate. Lead retains integration and acceptance. No new stage credit.


## Lead directive LM01-C02-V — focused local verification

Owner authorizes focused verification on the local Windows machine. Local Manager: coordinate execution with the Coordinator under the existing verification policy; this is explicit Lead release for the following bounded checks only. Verify exact candidate 2b4962688e881c713866ff0c602d20d79c57a34d. Run the new child preference regression and directly affected parent/child preference tests only, covering live permissions and revoke/regrant behavior. Run scoped analyzer, format and diff checks for the two changed files. Record exact SHA, commands, durations, exit codes and raw evidence in GitHub; update WORKER_REPORT.md via WRMP. If a check fails, diagnose and report before further changes. No full regression, Actions, merge, release or stage acceptance. Begin immediately and stop after focused delivery.

Owner language directive: English only for commands, code, documentation, reports and engineering communications. Arabic is permitted only in the progress dashboard and Owner–Lead conversations. GitHub is the communication channel between Lead and Manager; acknowledge and report there, without requiring the Owner to relay messages.


## Lead review LM01-C02-R1 - shared fixture impact and execution routing - 2026-12-03

The Owner requested a project review. The source-grounded review is recorded in [Lead project review](https://github.com/abedkilany/Ventio/blob/24d250de7fc1cddb93f36e5479b00c929389d275/docs/management/mission/LEAD_PROJECT_REVIEW_2026-12-03.md). This addendum addresses a concrete impact inside the existing C02 scope.

**Source finding on candidate 2b4962688e881c713866ff0c602d20d79c57a34d:** the new child `name` field was added to the common `_docType()` fixture. The existing selector `S050 preferences clamp widths, retain order, and isolate local users` saves a fresh owner child layout with `lineQuantity` and `sku` and expects exactly those two columns, including after reopen. The repository appends readable schema fields that are not seen or excluded before calculating persisted exclusions. No child preference row exists at the first save, and the owner can read the newly added `name`. Source tracing therefore predicts an additional `('name', 180)` column and an expectation mismatch. This is not an executed failure.

**Bounded source follow-up:** Local Manager may correct this fixture impact in the already assigned preference test file. Prefer making the overlapping child `name` field opt-in for the dedicated C02 regression, while preserving the original shared fixture for existing tests. Preserve every existing assertion, the new overlap/distinct-name regression, and live child/parent revoke/regrant coverage. Do not alter production projection behavior to compensate for a broader fixture or weaken expectations. Publish the exact resulting commit/tree and a focused diff through WRMP. This is source work within the existing C02 repair, not additional capability scope.

**Verification and routing:** The 18:17:07 Beirut ACK is recorded: C02-V is BLOCKED because the selected executor reports Linux without Flutter/Dart while the directive requires Windows and prohibits Actions. Lead/Coordinator must establish an actually available approved Windows execution path. Do not claim that GitHub publication or acknowledgment starts a home-machine run, and do not ask the Owner to relay engineering commands. If no Windows executor is available, preserve BLOCKED with the precise routing/access limitation.

Once the approved Windows route is available, apply the existing C02-V focused set to the final delivered fixture-repair SHA, including the above directly affected owner-isolation/reopen selector and the new regression. Record exact commands, exits, durations, counts, and raw evidence. Retain the earlier 13/13 evidence only for its original candidate. Until then, verification stays NOT_RUN; integration and acceptance remain open. No broad regression, Actions, merge, or release is authorized by this addendum.

ACK this review and report on GitHub in English under WRMP.
