# D-017 — Parallel repair mission / exclusive file ownership

Owner approval: 2026-12-03T00:29:36+02:00. Fresh Coordinator may now start only this bounded source repair mission; previous Coordinator session and old workers remain stopped. D-016 Lead-managed verification remains in force. D-017 supersedes the prior launch HOLD only for this assignment.

## Baseline and objective

Repository abedkilany/Ventio; exact shared base `3911dea68fca4bfd711da6b215222daad1f3169e` / tree `f92f7153fd28e0b7e2f25f15640fbea25dbfe7cc`. Canonical `worker/vads-wave-01` stays frozen until Lead integration. Branches created at the same baseline: Lead `lead/vads-wave-01-repair`; Coordinator `coordinator/vads-wave-01-repair`. Workers use separate branches off the Coordinator branch/base, with disjoint file ownership; Coordinator alone integrates their deliveries into its repair branch. No force pushes, no main merge, no integration into canonical product branch by Coordinator. Do not use old session context or stale worktrees as inputs.

GitHub Core operation run 46982581835 on 3911dea68fca4bfd711da6b215222daad1f3169e: SUCCESS; actual Windows job log 143827480671 confirms 91 Core unit + 31 Wave2 + 8 S034 Core = 130 passed, 0 failed, 0 skipped. https://github.com/abedkilany/Ventio/actions/runs/46982581835. Do not duplicate unchanged Core verification. This is harness evidence, not 130 matched wave-case ledger entries or stage acceptance.

Local analyzer report: [VADS_WAVE_01_ANALYZER_BASELINE.md](VADS_WAVE_01_ANALYZER_BASELINE.md). Source diagnostic only; 94 errors, 37 warnings, 184 infos; all errors in 24 test files; lib/ has zero errors. Lead share 54 errors, 15 warnings, 118 infos; Coordinator share 40 errors, 22 warnings, 66 infos. Counts are the baseline, not predicted post-fix counts. Do not claim repaired/pass without evidence.

## Exclusive path ownership (relative to repository root)

Lead exclusively owns all production code in every package, all Core files including Core tests, shared tooling/workflows/dependencies/lockfiles/config, and these eight Native test files (paths relative to packages/ventio_native_client):
- `test/application_manager/stage049_record_pagination_test.dart`
- `test/application_manager/stage050_grid_preferences_test.dart`
- `test/application_runtime/dynamic_record_grid_page_test.dart`
- `test/application_runtime/stage049_dynamic_record_list_acceptance_test.dart`
- `test/application_runtime/stage049_dynamic_record_list_page_test.dart`
- `test/application_runtime/stage053_sorting_grouping_grid_test.dart`
- `test/records/stage052_search_filters_test.dart`
- `test/records/stage053_sorting_grouping_test.dart`

Additionally reserve any Native test or integration_test file with basename starting stage049_, stage050_, stage052_, stage053_ to Lead even if no diagnostic is listed. All other existing Native test/ and integration_test/ Dart files are Coordinator-owned, including formatting-only files outside the analyzer list. No Coordinator edits outside this boundary. Shared test helpers may be edited only if under Coordinator ownership and not used by Lead-owned tests in a way that changes their contract; if uncertain or cross-owned change needed, report blocker to Lead before editing. No source production changes from Coordinator, even if needed; report exact request and rationale. Lead handles all lib/ warnings/infos and Core formatter-only cleanup, preserving successful Core behavior. Coordinator handles remaining test diagnostics and formatting within its own scope only.

## Execution rules

Acknowledge D-017 immediately through WRMP. Use up to three fresh independent workers with established Luna/High configuration, disjoint files, one coherent source repair per root cause. Read the analyzer baseline, ownership rules, relevant current source and acceptance traces on demand; do not ingest the entire historical report. Fix actual imports, types, constructor arguments, fixture contracts, void misuse, UI/semantics APIs and transaction fakes as applicable. Preserve original assertions, expected security denials, test meaning, test counts/coverage, and data isolation. No skipping/deleting tests, disabling lints, broad ignore directives, changing expectations simply for green, or weakening production contracts. Apply normal Dart formatting only to owned Dart source files as an editing operation; no formatting verification gate, analyzer, test execution, builds, GitHub workflow dispatch or reruns by Coordinator/workers. Owner/Lead alone runs diagnosis and verification; only Lead may authorize a later specific exception. No new development, release, Wave 02, or central stage acceptance.

## Delivery and reporting

Coordinator maintains WRMP task queue, worker report, telemetry and heartbeat per existing rules; actual worker/manager state only after observed start. Keep existing 20/20 source delivery and all central acceptance pending. Record exact worker IDs, paths, fixes, base/commit/tree and remaining blockers. Use separate reporting branch reports/vads-wave-01; do not overwrite Lead records. Stop at reviewed integrated Coordinator repair branch with exact SHA/tree, list of changed files, diagnostic-to-fix mapping, assertion-preservation statement, unresolved shared requests and NOT_RUN status. Lead reviews and merges two branches into canonical worker/vads-wave-01, performs local diagnosis and authorized GitHub verification. Do not wait for Lead work or launch additional verification on your own. D-017 is a bounded source repair assignment, not final acceptance authority.
