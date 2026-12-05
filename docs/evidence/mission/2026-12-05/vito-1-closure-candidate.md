# VITO 1.0 — engineering closure candidate

Status: implementation candidate; verification NOT_RUN; do not merge or authorize Wave02 on the basis of this document alone.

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
