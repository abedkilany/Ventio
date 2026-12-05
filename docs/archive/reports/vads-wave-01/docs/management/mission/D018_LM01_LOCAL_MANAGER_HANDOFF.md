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


## Lead directive LM01-C02-GH - resume focused verification on GitHub-hosted Windows - 2026-12-03

**Effective routing correction under the existing Owner-authorized focused verification.** Lead takes responsibility for removing the avoidable execution restriction. This directive supersedes the local-machine-only requirement and the prohibition on Actions in LM01-C02, LM01-C02-V, and LM01-C02-R1 **only for the bounded C02 follow-up below**. Other wave, full-regression, integration, merge, release, and acceptance holds remain unchanged. No further Owner command relay or approval round is required for this scope.

The existing manual workflow `.github/workflows/windows-cloud-verification.yml` is active and runs on `windows-latest`. Directly inspected historical evidence includes successful run [47021979902](https://github.com/abedkilany/Ventio/actions/runs/47021979902) with an actual Windows test PASS, and failed run [47030900470](https://github.com/abedkilany/Ventio/actions/runs/47030900470) with an actual test assertion failure. A Linux authoring session without local Flutter does not prevent dispatching that hosted Windows workflow.

### Ownership and source preparation

LM01 is the execution coordinator for this bounded post-delivery follow-up. ACK LM01-C02-GH on GitHub and proceed without waiting for another Coordinator assignment. Continue the existing implementation branch `local-manager/d018-s049-s050-grid-repair`, currently observed at `2b4962688e881c713866ff0c602d20d79c57a34d`.

First complete the already authorized C02-R1 fixture isolation: make the overlapping child `name` field opt-in for the dedicated regression, retain the original common fixture and all existing assertions, and keep the new child overlap/exclusion/revoke/regrant coverage. Do not change production preference semantics to accommodate a test fixture.

The two product/test paths for scoped verification remain:

- `packages/ventio_native_client/lib/src/records/local_grid_preferences_repository.dart`
- `packages/ventio_native_client/test/application_manager/stage050_grid_preferences_test.dart`

For the same hosted job, LM01 may make a minimal branch-local amendment to the existing manual workflow solely to run formatter/analyzer checks on those two paths and retain their logs. Gate those added steps on `operation == 'test-file'` and the exact preference test path below. Preserve manual-only triggers, pinned SDK, permissions, checkout behavior, and evidence upload. Preserve each command's real failure exit; never mask a failing check. This is narrow runner wiring, not permission to create a new workflow or enable automatic CI. If no amendment is needed with existing authenticated execution tooling, use that tooling and preserve the same exact path scope. Whole-package `analyze` or `format-check` operations are not a substitute for these scoped checks.

Publish the final source/workflow commit and tree, record the focused diff against the delivered C02 baseline, and freeze that candidate while its checks run.

### Exact execution scope

The preference test file currently contains exactly these three directly affected tests:

1. `S050 preferences clamp widths, retain order, and isolate local users`
2. `S050 read reprojects preferences after live S043 revocation and schema change`
3. `S050 child preferences retain child exclusions and live field projection`

Run them together once using the existing workflow's `test-file` operation. If the file inventory changes, keep execution limited to these names using `single-test` and `test_name` instead.

Known workflow dispatch inputs:

| Input | Value |
|---|---|
| Workflow | `windows-cloud-verification.yml` |
| Ref | `local-manager/d018-s049-s050-grid-repair`, frozen at the final delivered candidate |
| `operation` | `test-file` |
| `test_path` | `test/application_manager/stage050_grid_preferences_test.dart` |
| `test_name` | Omit for this three-test file run |

Example for the Manager's existing authenticated GitHub CLI:

```bash
gh workflow run windows-cloud-verification.yml --repo abedkilany/Ventio --ref local-manager/d018-s049-s050-grid-repair -f operation=test-file -f test_path=test/application_manager/stage050_grid_preferences_test.dart
```

The workflow checks out `github.sha`. Confirm the created run's `head_sha` and recorded `testedCommit` equal the frozen candidate; do not attribute a run on an older or different revision to this repair. Reuse an already active matching run rather than dispatching a duplicate. The runner supplies Windows, Flutter, and Dart; local Windows installation is not a prerequisite to submitting the workflow.

Scoped formatter and analyzer commands, from `packages/ventio_native_client`, are:

```text
dart format --output=none --set-exit-if-changed lib/src/records/local_grid_preferences_repository.dart test/application_manager/stage050_grid_preferences_test.dart
flutter analyze --no-pub lib/src/records/local_grid_preferences_repository.dart test/application_manager/stage050_grid_preferences_test.dart
```

Run `git diff --check` for the committed C02 repair range and these two paths where the required commit objects are present; record the base/head. This Git-only check can use the Manager's authoring environment. Do not broaden the test suite to obtain static checks.

### Evidence and failure handling

Report the source candidate/tree, actual run URL, hosted Windows environment, exact check scope, actual named-test counts, exits, durations, and raw evidence through WORKER_REPORT.md and existing telemetry under WRMP. Record ACKNOWLEDGED, DISPATCHED, RUNNING, PASS, FAIL, or BLOCKED only when directly supported. Publication of this directive alone is not evidence of a run.

If a check fails, preserve the actual failure, diagnose within the existing owned paths, and report before any production-behavior change. Subsequent verification is limited to failed or directly affected checks. If Actions dispatch is unavailable, report the actual API/CLI permission or tool error; do not report a missing local Windows/Flutter installation as the hosted-runner blocker.

Earlier 13/13 results remain evidence only for `33b017b00303e91be2ebcb3626bcaea838dc8f5f`. No new acceptance credit, full regression, integration run, main modification, merge, or release is authorized. English only for engineering artifacts and GitHub communication.


## Lead directive LM01-C02-FMT — formatter-only closure — 2026-12-03

Owner authorizes this bounded follow-up. ACK immediately through WRMP. The exact candidate `5bc43b056167af81e2d8c8e2143053339ce0fe0f` was tested in [run 47156206442](https://github.com/abedkilany/Ventio/actions/runs/47156206442): three focused tests PASS, scoped analyzer PASS, formatter FAIL only. Preserve all existing revision-scoped evidence, including the original 13/13 result. Do not dispatch a third test-file run or repeat passing tests/analyzer merely to repair whitespace.

1. Use an isolated checkout of the existing LM01 branch and the actual pinned Dart 3.12.1 formatter (Flutter 3.44.1). Prefer a locally available toolchain; if the authoring executor lacks it, obtain the pinned Dart SDK there if permitted, or coordinate an available isolated Windows execution route. Do not assume access to the Owner's office computer, change the Lead checkout, or ask the Owner to relay routine engineering commands. Report a concrete blocker if no authorized executor can run the formatter.
2. From packages/ventio_native_client, execute the formatter in write mode on the failing file only: `dart format test/application_manager/stage050_grid_preferences_test.dart`. Inspect the exact resulting diff; do not hand-guess formatting. Verify the two scoped files with `dart format --output=none --set-exit-if-changed lib/src/records/local_grid_preferences_repository.dart test/application_manager/stage050_grid_preferences_test.dart`. Run `git diff --check`. Verify that the change is formatter-only, with no semantic or assertion change. If a local formatter is genuinely unavailable, report before seeking a narrowly scoped hosted formatter-only route; no new test-file dispatch.
3. Commit/push only the formatting correction to the existing LM01 branch. Record the exact predecessor/successor SHAs, SDK version, commands, exits, diff and evidence in WORKER_REPORT.md and reconcile LM01 telemetry without overwriting Lead counters. Preserve test/analyzer evidence at its actual tested SHA; any carry-forward is explicitly dependent on Lead review of the formatting-only diff, not a claim of execution on the successor.
4. If any non-formatting change is needed, stop and request Lead review. Otherwise deliver for Lead review and stop. Lead retains integration and final acceptance. No full regression, new tests, merge, release, main modification, or change to production/security behavior is authorized.

This directive narrows the follow-up under LM01-C02-GH after the two formatter-only failures. All other holds remain in force.


## Lead review LM01-C03 — restore stable child-row identity proof

Owner requested delivery acceptance and integration. Lead inspected the seven-file LM01 delta from 9bdcff3 to 67588b5, the original 13/13 local evidence at 33b017b, Windows C02 evidence at 5bc43b0, and the final formatter-only delta at 67588b5. PR #30 targets only the Lead D-018 branch (base 66fee5f); no main merge. Branch changes do not overlap since 9bdcff3. C02 formatter-only closure is accepted; no repetition of its passing tests or analyzer is needed.

One original coverage gap blocks the final delivery merge: in `test/application_runtime/dynamic_record_grid_page_test.dart`, selector `S050 child reorder and edits save once through parent aggregate`, the original assertions checking each stable `childRowIdentityKey` after reorder were replaced by SKU and quantity assertions. The new value and revision assertions are useful but do not prove stable row identity. The projected record intentionally omits internal identifiers; do not expose them through product read APIs.

Restore the before/after row identity proof using the actual persisted child-row data in the disposable test database (use existing internal test fixture access and the established S047 persisted-identity test pattern). Check that the initial two distinct nonempty row IDs survive in reversed order after the successful aggregate save, with no ID substitution; preserve the existing invalid-edit, rollback, revision, SKU and quantity assertions. If supported, also verify row identity/order is unchanged after the failed write. Restrict changes to this one test file; no production or security changes. Run only this single original selector and format/diff checks on the affected file using the pinned SDK. No full suite, no repeat of C02 or the other twelve passing original selectors. Use existing authorized local execution; report any actual executor blocker before requesting a narrowly scoped alternative.

Publish exact candidate SHA and evidence via WRMP. Lead will complete review and merge PR #30 only after this coverage gap is resolved. All original 13 pass records are preserved at their actual SHA; do not claim they prove the removed assertion. No final stage acceptance or new test-file dispatch is authorized.

## Lead directive LM01-C03-TAKEOVER — 2026-12-03

Owner transfers C03 to Lead. LM01 delivery is frozen at 67588b5e3d02a34fc0c8d8c9fb8ef02b4e3982f4. Stop further LM01 source changes or test dispatches; no additional work or ACK is required from the Manager. Lead alone owns C03 correction and the one focused verification, using an isolated checkout or separate repair branch. Preserve all existing evidence and holds. PR #30 remains unmerged until the coverage gap is closed. This supersedes the C03 assignment to LM01, not its test requirements.


## Lead C03 production root cause — 2026-12-03

Owner's focused Windows run on b006edb plus local Dart formatting failed in 7 seconds: after the reordered child row was edited and the aggregate saved, its persisted identity was replaced while the unchanged row retained its identity. The added rollback and value/revision assertions reached the final identity assertion. This is a real behavior failure, not an invalid expectation.

Source review: direct record projection strips internal child row IDs, the edit form initializes rows from projected values, and the repository's implicit content/position matching cannot reliably identify a row that was both moved and edited. Lead published a narrow production correction on the isolated `lead/d018-lm01-c03-closure` branch: da3db42 (internal transient identity sidecar), 9fa071d (associate only nonempty authorized local projected rows in direct session-bound reads), 2cf6dbb (recover only exact projected row identities within the same local session in the form). No row ID is added to projected business values; no authorization or write-time parent/revision/identity validation changes. Host and compatibility paths retain their existing behavior. Final scoped verification is NOT_RUN; the single C03 selector must pass without weakening any assertion, followed by scoped format/diff checks. No full regression, merge, or acceptance.
