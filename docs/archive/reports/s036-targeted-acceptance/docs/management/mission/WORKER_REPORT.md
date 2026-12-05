# Worker report — S036-TARGETED-ACCEPTANCE

## Current status

2026-12-01T20:10:20+02:00 — ACTIVE, inventory prepared; no test, analyzer, formatter, build or workflow has run in this mission. Baseline `62ec72cb852436c2a2bca9db062b285b5db6426e`, tree `c9e256d514c6ab3878c44ac6aeb1144a0fe8977f`; work branch `worker/s036-targeted-acceptance`; report branch `reports/s036-targeted-acceptance`. Implementation checkout is clean. This report checkout began at remote report SHA `e4c2036e7c22e6b0633879261450e3d701e6fae6`.

## Directive acknowledgements

| Directive | Observed report SHA | Time | Disposition | Effect |
|---|---|---|---|---|
| D-001 | e4c2036e7c22e6b0633879261450e3d701e6fae6 | 2026-12-01T20:10:20+02:00 | ACKNOWLEDGED/APPLIED | Owner-authorized isolated Windows targeted batch only. Inventory first; reuse valid evidence; no full regression, Release, main merge or S037+ work. |

## Deduplicated acceptance inventory (prepared before execution)

**Candidate/evidence anchors:** exact candidate/tree above. Existing Windows evidence from PR #25 synthetic merge `85d426945297cf3a47273d9c6ed04e315553911b` has the exact main tree `f3029a33b6ba1afb2048877e11b8eeaa51d83aec`: Native 522 passed, 0 failed, 2 allowed skips; SQLite 1/0/0; Builder 1/0/0; Core run 87+31 passed and native formatter/analyzer passed. Preserve `docs/evidence/integration-mission/2026-11-30/main-merge-and-acceptance-review.md` and its cited artifact; do not repeat the full suite. Windows evidence is historical to that tree, not the S013 candidate. R006 B1 654/0/2 and B2/B3/B4 evidence in `docs/evidence/integration-mission/2026-12-01/r006-final-acceptance.md` is retained; no B4 or Release rerun.

The integrated review supplies prior direct-test coverage and outstanding criterion mapping for 35 in-scope stages: S001–S003, S004–S009, S010–S012, S013, S014–S033, S035–S036. S034 is excluded by dependency order. Retain accepted unaffected evidence for S001–S012, S014–S015, S018, S021–S027, S030–S033, S035–S036; retain their open prerequisite/trace items as stated in that review. S019/S020 retain historical direct tests and B4; no B4 rerun. Stage inventory/direct tests in the review explicitly map S011–S013, S016–S017 and S019–S036. S001–S010, S014–S015 and S018 retain their existing stage records; no blanket rerun.

**New/affected S013 candidate coverage (one deduplicated set):**

| Criteria / affected behavior | Unique selector(s) | Why current evidence is needed |
|---|---|---|
| S013-AC01–04: typed metadata, exact arithmetic/rounding, validation, limits, dependencies, legacy and Host rejection | Core `test/all_tests.dart` (indivisible harness) | Candidate changes `exact_decimal.dart`, `metadata.dart`, `host.dart`, Core harness; all newly added Core assertions are within this harness. |
| S013-AC01: expression Builder authoring and preview/save parity | Native `application_builder/extension_studio_test.dart`, exact added cases `DocType Builder can author an integer expression field`; `expression schema preview matches saved recomputation` | Builder file changed; reuses one file execution for both new cases. |
| S013-AC02–04: authoritative recompute, masks, migration persistence and identity | Native `application_manager/stage013_calculations_test.dart`; `application_runtime/dynamic_record_form_page_test.dart` (two added expression cases); `application_manager/extension_store_test.dart` exact added cases `calculation masks hide outputs or reject missing inputs atomically`, `schema migration persists recalculated values and child identities`, `same-type expression edits require a schema version and preview recomputation`, `unsupported expression metadata in a package update fails before writes` | New/expanded S013 cases cover Native service, authorization, persistence, migration, preview and rollback boundaries. Exact existing test names to be confirmed from source before invocation. |
| S013 compatibility with update/rollback | `stage028_application_updates_test.dart`, `stage029_update_rollback_test.dart`, only if candidate diff-added tests/changed source behavior maps there | Those files changed in candidate; reuse direct affected tests, avoiding unrelated cases. |
| S011 child identity regression | `stage011_child_tables_test.dart` only if S013 source assertion does not include the identity behavior; candidate does not change this file | Candidate migration/form recomputation can affect child identity; integrated Windows evidence already covers S011. Avoid rerun unless S013 focused suite exposes dependency risk. |
| S016/S017 schema/migration parity | `s010_s014_schema_migration_test.dart` and relevant exact new store tests above | Candidate changes schema/migration S013 paths; verify parity through new S013 regressions; add migration file only if the focused assertions do not cover its historical path. |
| Formatting/analyzer | Native changed package once; Core changed package once | Candidate changes both packages; run only in authorized phase after source inventory. No Release/build/full suite. |

Execution shall use `Invoke-LocalWindowsVerification.ps1` only with explicit `single-test`/`test-file`/`core`/`analyze`/`format-check` selectors after inspecting parameter behavior. For test files with unrelated cases, prefer exact test-name selectors; indivisible Core harness remains scoped to Core. Keep independent commands going after a failure. Any failure is triaged by root cause and retested narrowly; if a relevant repair changes inputs, consolidate the approved affected inventory once.

**Known acceptance obligations (not silently closed):** The Nov 30 reconciliation records S013 broader roadmap acceptance as open pending implementation; this candidate implements the frozen v1 expression contract, so acceptance must be compared with `docs/coordination/S013_CALCULATIONS_CONTRACT.md` and the actual mission source contract rather than the narrower prior S013 report. S020 actual Windows executable restore/capacity/recovery/two-process lock verification B4 is PASS per R006 and retained without rerun. S019 prerequisite closure and post-S045 regression remain open. S016/S017 lifecycle reviews, and trace/review conditions listed by stage acceptance docs remain lead-owned disposition. S034 stays deferred until S045. No stage closure is inferred from test counts.

## Units

| Unit | Status | Evidence / local or pushed |
|---|---|---|
| Candidate, directives and policy | COMPLETE | Exact candidate/tree and D-001 verified; pinned Windows environment assigned. |
| Deduplicated acceptance inventory | COMPLETE / PRE-RUN | This report commit; zero verification commands executed at inventory time. |
| Focused targeted execution | PENDING | Await inventory publication, then only selectors above. |
| Focused corrections | NOT_STARTED | Only for proven in-scope acceptance defect. |
| Final evidence/delivery | PENDING | Work branch only; no main merge. |

## Issues and resolutions

| Time | Issue ID | Open/resolved | Description, effect, remedy and evidence |
|---|---|---|---|
| 2026-12-01T20:10:20+02:00 | S036-A01 | OPEN | Nov 30 integrated Windows results are on the pre-S013 candidate tree. Retain unaffected evidence; execute only S013 candidate assertions and directly affected checks. |
| 2026-12-01T20:10:20+02:00 | S036-A02 | OPEN | Mission says no new stage development; repair authority is limited to proven corrections necessary to this acceptance batch. Any wider missing capability is a lead/owner scope decision, not worker scope expansion. |`n| 2026-12-01T20:10:20+02:00 | S036-A03 | RESOLVED | Initial pre-run draft placed two stage013 migration/preview tests under extension_store_test.dart. Source inspection corrected inventory: both are in stage013_calculations_test.dart; package mask case remains in extension_store_test.dart. No verification had run before correction. |

## Activity history

| Time | Event | Result / next action |
|---|---|---|
| 2026-12-01T20:10:20+02:00 | Startup and baseline review | Read repository instructions, mission, D-001, decision log, WRMP and verification policy; exact candidate/tree and clean worktree verified. |
| 2026-12-01T20:10:20+02:00 | Historical evidence and changed paths review | Existing integrated Windows artifact and R006 evidence retained; S013 changed source/test paths identified; no verification run. |
| 2026-12-01T20:10:20+02:00 | Inventory prepared | Deduplicated selectors and stage evidence dispositions documented above before any execution; source inspection corrected two test paths before any verification. |

## Delivery

Not delivered yet. Tests/analyzer/formatter NOT_RUN. Next: publish this pre-run report on the report branch, re-fetch latest directives, confirm selected operation semantics and SDK versions, then begin the authorized targeted Windows batch. Candidate work branch remains unchanged and clean.


## Verification progress and focused corrections

2026-12-01T20:19:22+02:00 — The candidate calculation file ran on Windows: first attempt 5 passed / 1 failed / 0 skipped, exit 1. The migration fixture assigned an inferred List<dynamic> to a List<String> UI field. Corrected to List<String>.from; exact single-test retest passed 1/0/0, exit 0, and corrected S013 file run passed 6/0/0, exit 0. Evidence: stage013-calculations/summary.json, stage013-migration-retest/summary.json, stage013-calculations-corrected/summary.json.

2026-12-01T20:19:22+02:00 — Core harness initial run exited 255: 89 passed / 2 failed. Both failures were new assertion-fixture defects: invalid camel-case fixture message key produced INVALID_FIELD before the intended protected-binding check; Host test targeted nonexistent approvedRate in the actual fixture. Corrected the fixture label key and used the existing decimal-compatible field with expression metadata; child-field permission assertion now verifies the existing inherited access boundary. Re-run on the same indivisible Core harness passed 91/0, exit 0. Evidence: core-all-tests.log and core-all-tests-corrected.log. No product implementation changes made.

2026-12-01T20:19:22+02:00 — Initial Windows compile of dynamic_record_form_page_test.dart failed before tests because Flutter 3.44.1 TextFormField has no public decoration or readOnly getters. Replaced introspection with label widget finders and descendant EditableText.readOnly. Targeted file retest is running; original failing transcript is preserved at runtime-form/.

D-002 ACKNOWLEDGED at the next safe boundary: retain R006 B4 PASS and do not repeat it; S019 and post-S045 remain open; run the exact affected S028 and S029 checks once; HOME is the correct environment. The D-002 acknowledgement applies no extra scope.

Test-source corrections are in the implementation checkout; initial failures remain preserved. Because relevant test inputs changed, a final consolidated run of the approved affected inventory is still required after remaining selectors and static checks.

## Final targeted acceptance results

2026-12-01T21:05:00+02:00 — Completed the deduplicated targeted Windows batch on source candidate `17ab557cdad6100708c684333d64ddc3e3b67abe`, tree `f1b90acb6866c3dd312e6fb0badfe77da6f9f035`, descended from the assigned initial candidate/tree. Exact final Native test selectors total 15 passed / 0 failed / 0 skipped. The indivisible Core `test/all_tests.dart` harness passed 91 / 0 / 0. Combined targeted test count: 106 passed / 0 failed / 0 skipped. Native and Core analyzers passed; affected Native and Core format checks passed; `git diff --check` passed. Commands and per-run exit codes/counts are preserved in `docs/evidence/integration-mission/2026-12-01/s036-targeted/acceptance-summary.json` and the adjacent logs.

The final Native checks were: S013 calculation file 6/0/0; dynamic record expression form 2/0/0; Builder expression authoring 1/0/0; Builder preview parity 1/0/0; extension mask 1/0/0; S028 unsupported-expression package-update rejection 1/0/0; S029 rollback restoration 1/0/0; S036 clone identity/dependency/record exclusion 1/0/0; S036 Extension Details clone draft UI flow 1/0/0. Full test transcripts include initial failures and focused corrections. Initial failures came from test fixture/API assumptions; the focused source/test corrections are part of the candidate commit. The isolated runtime attempt that hit a temporary run-directory collision executed zero tests; its serial retry passed, and both transcripts are retained.

Criterion-level worker dispositions for all 35 in-scope stages are in `docs/evidence/integration-mission/2026-12-01/s036-targeted/criterion-dispositions.md`. Historical evidence was reused for unaffected requirements. R006 B4 remains PASS and was not repeated. S019 prerequisite closure and post-S045 regression remain open; S034 remains outside this mission. This report makes no central AUTO-VERIFIED or stage-closure claim. No full regression, Release build, or main merge was performed.

The worker branch contains the tested candidate commit followed by an evidence-only commit. The tested source candidate remains `17ab557cdad6100708c684333d64ddc3e3b67abe` / tree `f1b90acb6866c3dd312e6fb0badfe77da6f9f035`; branch-head evidence commit and report-branch head are recorded after push below.

## Final delivery and activity

| Item | Result |
|---|---|
| Targeted acceptance | PASS: 106 passed / 0 failed / 0 skipped, plus analyzer/formatter/diff checks |
| Source candidate | `17ab557cdad6100708c684333d64ddc3e3b67abe`, tree `f1b90acb6866c3dd312e6fb0badfe77da6f9f035` |
| Worker branch | `worker/s036-targeted-acceptance`; evidence-only follow-up commit recorded after push |
| Report branch | `reports/s036-targeted-acceptance`; final report commit recorded after push |
| Scope limits | No full regression, Release, main merge, or changes to other worktrees |
| Remaining lead obligations | S019 prerequisite closure, post-S045 regression, and central stage disposition |

## D-003 follow-up — targeted permission review and evidence handoff

Published at Git committer time `2026-12-01T21:00:48+02:00` — D-003 observed on remote report branch at `9c62828704626fa59f9d5232472213b78fe6a8f1`; **ACKNOWLEDGED/APPLIED**. Applied its exact permission review, transcript publication, acceptance trace, timestamp correction, no-rerun-for-evidence, and no-stage-closure requirements. Latest remote evidence head is worker SHA `0757e528cd43b5df998f6c27ed56fe6ccd93b9a8`, tree `ebdc42b24cc06def6a42af44fa0204aeb6a7f95a`. Its Git committer timestamp is `2026-12-01T21:01:23+02:00`.

The transitive read-permission concern was confirmed by source review: `_validateExpression` only checked the bound field's own permission, while legacy parent `sum` metadata can reference a permission-protected table. A readable expression could therefore bind an unprotected legacy sum result over that protected table. No runtime exploit was demonstrated. The worker added a narrow validation-time recursive dependency check in `packages/ventio_core/lib/src/metadata.dart` and a regression in `packages/ventio_core/test/all_tests.dart`. It follows legacy sum table/value inputs, legacy multiply operands, and expression dependencies, rejecting protected ancestry with `INVALID_CALCULATION`. It preserves legacy JSON and evaluator semantics and does not add S045 behavior.

After the final implementation refinement, the indivisible Core harness passed **91/0/0**, including the new expression → legacy sum → protected table case. Core analysis reported no issues; formatter check had zero changed files. Captured output is in `docs/evidence/integration-mission/2026-12-01/s036-targeted/d003-core-all-tests.log`, `d003-core-analyze.log`, `d003-core-format.log`, and `d003-core-format-check.log`. No Native test was rerun because no Native source changed.

Published the existing sanitized transcript files previously omitted by Git ignore rules: Native final test and dependency-resolution logs for all nine final selectors; the final Native analyzer log; Core final test/analyzer/formatter logs; and the diff-check log. These logs were committed from existing local artifacts without rerunning their commands. D-003 result and trace detail: `docs/evidence/integration-mission/2026-12-01/s036-targeted/d003-follow-up-result.json` and `d003-review-and-trace.md`.

Criterion trace references now cover S016/S017 lifecycle history, S023 dependent removal/update, S026 preview isolation/cleanup, S027 sandbox/crash cleanup, S031 service/persistence, S033 overlays, S035 template selection, and the S019 two-package/active-write backup assertion. The trace explicitly records that S026 has no process-kill injection test; the existing preview assertion checks disposal and unchanged live data, while source and S026 acceptance evidence establish that preview creates no persistent preview files or database objects. Stage/lead acceptance decisions remain open; no stage was closed.

**Timestamp correction:** The prior `2026-12-01T21:05:00+02:00` line was not based on a captured clock; treat that event time as unknown. Git records the prior final report publication commit `9d6aab0ebc21f0df2557a0b20ea1544dcbc9de92` at `2026-12-01T20:46:14+02:00` and evidence publication commit `1341c1f2861c586e3032d9bbed7d00df655b1f47` at `2026-12-01T20:45:51+02:00`. These are commit publication times only. Initial targeted test completion time and D-003 harness completion time were not persisted and are marked unknown, not inferred. The D-003 acknowledgment/report update was published at Git committer time `2026-12-01T21:00:48+02:00`; the follow-up evidence commit was published at `2026-12-01T21:01:23+02:00`.

### D-003 delivery identity

| Item | Value |
|---|---|
| Tested correction and evidence commit | `f369012f88766d48d0b9c061c8b3d86535fdfff5` |
| Worker tree | `682bc25eeeab30eac71a254f8e49fc836f77c26c` |
| Worker remote | `origin/worker/s036-targeted-acceptance` at the same SHA; pushed, not merged |
| D-003 tests | Core 91 passed / 0 failed / 0 skipped; analysis and formatting passed |
| Scope | No full regression, Release build, main merge, or unrelated stage development |
| Remaining | Project Lead acceptance; existing S019 prerequisite and post-S045 obligations remain lead-owned |
## D-004 — final S026 targeted verification

2026-12-01T21:25:07+02:00 — **ACKNOWLEDGED/APPLIED**. D-004 was explicitly issued in the user message. The latest fetched report head at review was `6df7242429a2dd9e371a47a8c9b587d8289bb5f8`; its `LEAD_DIRECTIVES.md` had not yet recorded D-004, so the acknowledgment and bounded work are recorded here without editing the Lead-owned directive file.

Added one S026 acceptance regression in `packages/ventio_native_client/test/application_builder/stage026_application_preview_test.dart`: it snapshots the disposable workspace resource paths and all fixture Note/Target record identity, revision, schema version, values, and update times; opens the app preview and generated form; edits only the synthetic value; then replaces the root widget tree while both preview routes remain open, skipping normal route navigation. It verifies live record snapshots and workspace resource paths remain unchanged after teardown and asserts no widget exception. Existing in-memory preview architecture required no production changes.

The exact new selector passed **1/0/0** (exit 0). The test formatter check passed (0 changed); `git diff --check` returned exit 0. The success transcript and summary are in `docs/evidence/integration-mission/2026-12-01/s036-targeted/d004-s026/`. An initial diagnostic attempt that read the open SQLite/WAL file bytes stalled; it produced no test count and was not treated as a pass or failure. The test now compares resource paths and authoritative record snapshots. A later first assertion run exposed the viewport omission in the new test; matching the existing S026 widget viewport corrected it, and the final run passed. No successful test was repeated.

Final worker candidate: `5170b844b209bfb087921c03a39fc4aaa86a2baf`, tree recorded in Git as `135dfd92b3fc590b42becc09bc1028bce0a666f5`. Pushed to `origin/worker/s036-targeted-acceptance`; no main merge. No full regression or Release build. No S026 stage closure is claimed; central acceptance remains with the Project Lead.