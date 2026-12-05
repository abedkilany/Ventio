# VITO 1.0 — engineering closure candidate

Status: PLAN_ONLY_PASS for the archive/repair implementation; engineering integration approved, end-to-end product execution pending. Wave02 launch requires separate authorization.

Base: main at aed6744e2477aa15d55f34efdf9567dae9ea1a12 (Wave01 reconciled closure).
No product source or product test files changed. No Wave01 product test execution, no release authorization, no automatic worker launch.

## Scope and operating policy
- Manual workflow only. Default mode plan-only; no Flutter product test in plan-only. Explicit authorization string AUTHORIZE_PRODUCT_TESTS required for any execution.
- Native inventory is tracked paths pinned to the checkout commit; balancing uses historical cumulative case time, not claimed wall time. Resource-sensitive suites retain serial isolation.
- Targeted and repair modes require explicit comma-separated Native test file paths; repair records the source Actions run ID supplied by the operator (provenance is not independently fetched/verified).
- Full regression is a separate opt-in mode: Native shards, Core quality, Windows integrations. Scoped results never grant full acceptance. Even a successful full execution does not grant owner stage acceptance.
- Evidence reconciliation rejects wrong revisions, missing artifacts, manifest mismatch, invalid skips, missing or duplicate cases, and reduced protected counts. A failed/incomplete execution emits a conservative retry manifest: fully validated shards are excluded, other files are unresolved, not necessarily failed. Review the raw logs to select exact failed/affected files; do not repeat unaffected successful tests.
- Successful executions publish a revision/run-bound timing candidate; unaffected history rows are retained. Artifacts are retained for 90 days. Canonical history and dashboard acceptance are not automatically mutated; permanent promotion is a separate reviewed task.
- Historical Wave01 closure remains intact; no rerun for VITO validation.

## Acceptance gate
1. GitHub Actions > VITO standalone regression (manual) > Run workflow, select branch lead/vito-1-closure and mode plan-only. Keep files, source_run and authorization blank. Choose six runners.
2. Require successful Python synthetic tests, PowerShell parser validation and actual pinned inventory plan; execute and aggregate jobs must remain skipped. Inspect plan artifact and ensure exact assignment of tracked files.
3. Review results. A synthetic/plan pass does not prove the product execution and aggregation pipeline end-to-end; validate that during the next separately authorized Wave02 targeted run, not by rerunning Wave01.
4. Do not merge the candidate or mark VITO fully accepted until reviewed. Full gate and canonical archive promotion remain explicit decisions.

Limitations: file-level scoped execution (not arbitrary case-level retry); no automatic cross-run repair provenance verification; no automated canonical timing history promotion; no fresh end-to-end product test evidence. The original Wave01 reconciled acceptance and 55/99 credit are unchanged.

## Plan-only verification evidence — 2026-12-05
- GitHub Actions run [47492730474](https://github.com/abedkilany/Ventio/actions/runs/47492730474), tested revision e63c44bbb4326240135b9f091b39384c21542d01: completed SUCCESS.
- Plan job 145588920148: Python orchestration tests 14/14 PASS (0.009 seconds for unittest execution); PowerShell syntax parsing, authorization guard, pinned inventory planning and artifact upload all SUCCESS.
- Execute and aggregate jobs SKIPPED as intended. Zero product tests dispatched.
- Plan artifact 15921670917 (vito-plan), generated for tested SHA; archive bytes were not independently inspected, but validate_plan ran successfully in the planning command.
- This evidence update is documentation only. Canonical archive promotion, independent repair provenance verification and the first authorized end-to-end targeted execution remain outstanding. PR #32 remains a candidate, not a declaration of full VITO acceptance.

## Archive and repair follow-up
- Permanent archive initialized at reports/vito-timing-history; planner reads the archive on each dispatch. Successful aggregate on main or lead/vito-1-closure automatically promotes newer validated per-file rows to that branch only. Other branches retain result artifacts, without permanent promotion. No dashboard or main write, no product test trigger, no force push.
- Repair mode now validates the original failed workflow run ID, same workflow identity, revision-bound retry manifest, and selected unresolved file scope. Repairs remain file-level and do not imply that previously successful files are unaffected by a source edit; use explicit targeted testing for additional affected files.
- Two additional synthetic tests added. Current revision needs plan-only verification; archive write and repair artifact retrieval remain end-to-end NOT_RUN. Do not merge before plan-only validation. No new product tests dispatched.

## Second plan-only acceptance — 2026-12-05
- Run [47494127618](https://github.com/abedkilany/Ventio/actions/runs/47494127618), revision 7ebc3afd0196a7474bab4b854fd301132ec050fd: SUCCESS. All 16 synthetic tests passed, including archive promotion and repair provenance checks. PowerShell parse, archive read, pinned planning and artifact upload succeeded. Execute, aggregate and archive jobs skipped as designed; zero product tests.
- Engineering disposition: integrate tooling into main through PR #32; no product code changed. Manual-only policy retained. The archive write, actual failed-run artifact retrieval and full product execution pipeline remain end-to-end unverified; verify on an authorized Wave02 targeted run when appropriate. No reopening of Wave01. No automatic launch.
