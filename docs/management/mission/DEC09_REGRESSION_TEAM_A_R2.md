# D-REGRESSION-DEC09-R2 — Team A independent repair mission

Owner-authorized scope: targeted repair only; supersedes the old D-FINAL16-019 baseline HOLD solely on this named mission branch. This is not release approval, stage acceptance or permission to run a full regression. The other team is completely independent.

## Immutable starting point and timing
- Repository: abedkilany/Ventio; product baseline `3dc70f7738312f3d89478cd8d1c40409ed231113` (main on 2026-12-09). R2 resumes Team A's existing branch at 7ef8c4dbba0a375e6a24a81746fcf12ebdbccc5e; retain prior work and history.
- **Mandatory environment preflight before the 60-minute repair clock.** Manager must arrange installation and dependency resolution in the cloud environment, not on the Owner PC. Allow up to 20 minutes for setup, separately from the 60-minute execution period. Start the 60-minute clock when setup succeeds or the setup limit expires; record both UTC periods. Stop development at minute 60 of repair, with at most 10 additional minutes for saving, clean integration and final report. No new repairs/tests during closeout. Do not finish merely because an SDK is initially absent.
- Manager is coordinator/reviewer only, NEVER author or edit product/test code, resolve conflicts by editing code, or take an implementation lane. Four workers operate concurrently, one fixed lane each; no replacement assignments, no additional workers, no reassignment to other team's files. Manager may integrate clean commits and write final report. If a conflict cannot merge cleanly, preserve both local candidates and document it for Lead. No waiting for external decisions.
- Requested model policy: gpt-6-luna / high for manager and all 4 workers; record observed runtime identity or UNVERIFIED (do not invent). Do not consume repair time changing model access; if worker capacity unavailable, record unavailable lane, no manager substitution.


## Mandatory environment preflight (R2 overrides all earlier no-install wording)
- Check OS, architecture, network capability, disk and `command -v flutter` / `dart` (or Windows equivalents). Use the repository-pinned Flutter 3.44.1 stable and its bundled Dart 3.12.1; verify exact versions, do not upgrade product dependencies. If missing, install the official matching SDK in writable cloud/cache storage from the official Flutter release archive or official Flutter GitHub repository, checking published checksums where available. Official Flutter/GitHub and pub.dev dependency downloads are permitted, including required platform build prerequisites if supported. Do not bypass sandbox/network restrictions or access secrets. No user-machine installs.
- Resolve existing locked dependencies in each required package (`flutter pub get --enforce-lockfile` where supported; use the repository's pinned lockfile procedure otherwise). Do not edit tracked manifests or lockfiles. Verify SDK executables and dependencies in every worker environment; if isolated, each worker must install/use the shared SDK independently in parallel. No product tests during preflight. Document actual versions, setup commands, connectivity errors and setup duration. Do not repeatedly retry blocked downloads; stop setup after 20 minutes, then proceed with source repairs.
- Launch four workers in their original lanes, preserving prior clean commits. During repair, read the supplied [historical failure excerpts](DEC09_REGRESSION_TEAM_A_R2_EVIDENCE.md) and assigned test/source. Review the original failing assertion/stack trace, identify shared root causes within ownership, apply justified changes and run individual tests when feasible. Historical excerpts are clues, not proof that errors persist. If no reproducible failure is available, report the precise source investigation and blocker. No speculative edits, no weakening tests, no fake passes. Missing Flutter/Dart is not by itself a reason to stop the mission.
- Linux cloud may support unit/widget tests but not genuine Windows desktop integration; defer only incompatible tests to Owner + Lead on GitHub. Do not attempt to install Windows or change target OS. Keep no-progress-report and no-cross-team-coordination policies. End only when scope genuinely completed or time exhausted, after meaningful source review of unresolved lanes.

## Execution and ownership
- Work from the designated branch and exact pinned instructions; do not poll main, issues, dashboard, report branches, instructions or other team's work. No communication or coordination through GitHub, no cross-team requests, no progress reports, no intermediary pushes. Local manager-to-worker coordination is allowed only for initial dispatch, review and collecting final outputs; no extra tasks or scope churn. Baseline job log links below are read-only historical evidence, not a communication channel; read once at intake if needed.
- Each worker creates a separate local branch/worktree from the mission tip. No workers share a working tree. Assigned test paths are exclusive. All source paths below are ownership boundaries, not instructions to edit every file. A team owns backend and Core, B team owns UI and Windows integration harness; cross-boundary fixes are BLOCKED_DEPENDENCY with exact file, line/symbol, observed evidence and suggested contract change, not edits. Shared localization catalogs, pubspec/lockfiles, CI/VITO tooling, dashboard/registry, migration schema version changes, and all unassigned paths are frozen unless specifically named. If ownership is ambiguous, leave unchanged and report. Intra-team overlaps: explicit named owner takes precedence; no two workers edit the same file. Workers may read dependencies without modifying them. Only the owner of a source file may fix it.
- Fix proven root causes, preserve real assertions and security boundaries; no blanket permission grants, no fixture bypass of auth, no deletion/skip/weakening to make tests green, no broad refactor. Retain local SQLite/transaction/rollback guarantees and approved UI/localization architecture. No production data, secrets, new third-party dependencies, Host deployment, live services, installer or release build. Existing synthetic fixtures are allowed. Do not change frozen authorization semantics to force a pass; record any unresolved grant-model design for Lead.
- Targeted individual tests only, within each worker's available environment, ideally pinned Flutter 3.44.1 / Dart 3.12.1. No full test/regression, no Actions dispatch, no remote runs. SDK installation and locked dependency resolution are explicitly authorized in the mandatory preflight. Use bounded per-file execution; stop a hanging test rather than retrying indefinitely. If setup genuinely fails after documented attempts or an OS-specific test cannot execute, mark NOT_RUN_ENV (not PASS), record exact command and blocker for Owner + Lead. Continue source-level diagnosis and repairs using the bundled historical failure traces; unavailable execution alone is not grounds to terminate. Record exact SHA, test path, observed result, command, duration/exit and key output. Source-only repairs are NOT_VERIFIED. A worker may validate a shared dependency's assigned file only by reading; no out-of-lane test execution. Preserve baseline evidence and distinguish new failures from historic ones.
- No manual dashboard, acceptance registry, VITO history or workflow edits; no automatic CI; all commits use [skip ci]. No main merge, PR, force push, branch deletion or external changes.

## Final delivery (one publication phase only)
Each worker saves all work as clean scoped commits locally and hands manager commit SHA(s), file list, validation evidence, residual blockers and exact unrun commands. Manager reviews scope/diff, cleanly integrates into its mission branch (no code editing) and publishes once during final closeout. Push team branch and any necessary unmerged worker branch references only in this single publication phase; if clean integration is impossible preserve those refs, do not discard work. Final report at the team-specific path below, committed on the team branch with [skip ci]. Record baseline and final product commit SHA (before report commit), actual start/end and elapsed time, worker/model availability, per-file baseline/current status (PASS/FAIL/TIMEOUT/NOT_RUN_ENV/NOT_VERIFIED/BLOCKED_DEPENDENCY), per-worker commits and exact changed files, evidence/commands/exit codes, tests not run and why, remaining quality issues, security caveats and cross-team dependencies (report only, no messages), conflict/unmerged refs and readiness recommendation. Include counts reconciled against assigned inventory; no invented success. Preserve original instructions and do not publish intermediate reports. Lead/Owner will merge code selectively later; mission AGENTS and report files are administrative, not product changes.

## Evidence snapshot
R2 historical traces are bundled at `docs/management/mission/DEC09_REGRESSION_TEAM_A_R2_EVIDENCE.md`; each lane has exact original GitHub job links in its inventory. Retain the existing A1 ordering change from 5e5138bd0fb6631cb5737b878f9684dc76e5f470 and verify it; the prior report remains historical and all 41 assigned files remain in scope.

Baseline: [VITO full standalone run 48173128230](https://github.com/abedkilany/Ventio/actions/runs/48173128230), 237 Native files: 159 PASS, 75 FAIL, 3 TIMEOUT. Seven of those failing files subsequently passed in targeted runs [18](https://github.com/abedkilany/Ventio/actions/runs/48260660651), [20](https://github.com/abedkilany/Ventio/actions/runs/48266103526), [21](https://github.com/abedkilany/Ventio/actions/runs/48277015275), [24](https://github.com/abedkilany/Ventio/actions/runs/48293418822). Remaining historical outstanding inventory: 68 FAIL + 3 TIMEOUT = 71 distinct Native files; not a current full-run result. Core base 130/130, supplemental 23/23 cumulative; Windows 3/5; baseline format failures (197 Native files / 43 Core files changed by check) and 370 analyzer issues are historical, not current recount. Do not rerun the seven closed files unnecessarily. S072 manual path still needs independent validation; S073-NATIVE44 passed after local-only bundle parser, active owner guard and declared permission forwarding. Existing owner-only guard is an interim fail-closed design, not approval of a new permanent role-grant model. S072 member authorization contract needs careful review; don't silently redefine it. Host-only integration test fixtures in named scope may be inspected; no live Host execution.

Closed from baseline (do not assign):
- `test/application_runtime/stage094_analytics_runtime_test.dart`
- `test/notifications/stage081_notification_store_integration_test.dart`
- `test/application_runtime/stage098_accepted_record_sharing_route_test.dart`
- `test/records/stage083_local_aggregate_metadata_integration_test.dart`
- `test/application_runtime/stage098_non_owner_accepted_share_route_test.dart`
- `test/records/stage098_sharing_authorization_integration_test.dart`
- `test/events/stage073_local_lifecycle_event_store_integration_test.dart`

## Source ownership shared by both teams
All Native source ownership patterns are relative to packages/ventio_native_client/lib/src; Core patterns to packages/ventio_core/lib/src. Tests below are relative to packages/ventio_native_client. Explicit exclusive ownership overrides broad patterns. Unlisted/ambiguous paths frozen. Backend/UI boundary: product logic, persistence and service contracts belong A; UI presentation belongs B. A4 owns shared schema and local_application_service; A2 owns local_record_repository; no B4 repository-wide writes. A1 owns permission enforcement, not lifecycle action code. Existing standing technical rules of the pinned [original guide](https://github.com/abedkilany/Ventio/blob/3dc70f7738312f3d89478cd8d1c40409ed231113/AGENTS.md) remain except for this narrow mission authorization; do not follow the obsolete baseline mission.

- **A1** — Native identity/**, security/**, records/*permission*, *sharing*, *share*, *access*, *policy* (except lifecycle and A3 report/data policies), dedicated security services; matching Core permission/security contracts. No local_record_repository.dart or local_extension_store.dart edits.
- **A2** — Native records/local_record_repository.dart (exclusive), local_record_deletion_repository.dart, records/*business_rule*, *condition_action*, *bulk*, *automatic_binding*, events/**; Core document_lifecycle.dart, business_rules.dart, condition_action_graph.dart, automatic action and lifecycle event contracts. No identity, schema, or local_extension_store.dart edits.
- **A3** — Native reporting/**, reports/**, analytics/**, data_mapping/**, records/*report*, *aggregate*, *data_mapping*, *currenc*, *print*, *export*, platform report/CSV/PDF/print service implementation and final16/c backend print context; Core analytics/report/mapping/currency/output contracts. A4 exclusively owns shared local_application_service.dart and store; B4 owns print editor/renderer UI.
- **A4** — Native application_manager/** including local_extension_store.dart (exclusive), schema/**, local_data/**, database/**, tasks/**, jobs/**, notifications/**, scheduling/**, records/*comment*, *internal_note*, *query*, platform/applications/local_application_service.dart (exclusive). Core metadata.dart, extension_bundle.dart, contracts.dart and other shared schema contracts (exclusive). No A1/A2/A3-owned implementation.
- **B1** — Native application_builder/** and authoring UI, workflows/** UI only, except B3 preview/route and B4 dashboard/print/workspace overrides. No backend, Core, localization catalogs, generated registry or shared store changes.
- **B2** — Native application_runtime/** and runtime presentation only, except B3 tree/route/preview and B4 dashboard/print/appearance/workspace overrides. No backend, Core, localization catalogs, generated registry or shared store changes.
- **B3** — Only three assigned timeout tests, narrowly scoped UI files for report detail preview, tree view and business rule route, plus two named integration_test files and exclusive Windows integration harness code (not VITO/workflows). Diagnose backend blockers without backend edits.
- **B4** — Native UI appearance/theme/workspace presentation, stage088 dashboard composition/editor UI, stage090 print-layout editor and stage092 renderer presentation. Repository-wide static analysis and formatting diagnostics are READ ONLY; format only B4-owned files. No global formatter write, analysis suppressions or shared implementation edits.

## TEAM A — executable assignment

- Delivery branch: `repair/dec09-team-a-r2`.
- Exactly four workers: A1, A2, A3, A4.
- Assigned Native test inventory: **41 files** (41 historical FAIL, 0 TIMEOUT).
- Final report: `docs/management/mission/DEC09_REGRESSION_TEAM_A_R2_FINAL.md`.
- Never inspect or modify the other team's branch or instructions during execution. Shared ownership table above is sufficient.

### Worker A1 — Authorization, confidentiality, sharing (10 Native files)

Native identity/**, security/**, records/*permission*, *sharing*, *share*, *access*, *policy* (except lifecycle and A3 report/data policies), dedicated security services; matching Core permission/security contracts. No local_record_repository.dart or local_extension_store.dart edits.

| Baseline | Exact test file | Baseline evidence |
|---|---|---|
| FAIL | `test/records/stage098_local_record_sharing_test.dart` | [job 147857691239](https://github.com/abedkilany/Ventio/actions/runs/48173128230/job/147857691239) |
| FAIL | `test/records/stage101_permission_memory_profile_test.dart` | [job 147857691304](https://github.com/abedkilany/Ventio/actions/runs/48173128230/job/147857691304) |
| FAIL | `test/security/stage044_direct_navigation_permissions_test.dart` | [job 147857691245](https://github.com/abedkilany/Ventio/actions/runs/48173128230/job/147857691245) |
| FAIL | `test/security/stage044_local_report_filter_edge_test.dart` | [job 147857691239](https://github.com/abedkilany/Ventio/actions/runs/48173128230/job/147857691239) |
| FAIL | `test/security/stage044_local_report_permissions_test.dart` | [job 147857691269](https://github.com/abedkilany/Ventio/actions/runs/48173128230/job/147857691269) |
| FAIL | `test/security/stage044_local_report_projection_test.dart` | [job 147857691242](https://github.com/abedkilany/Ventio/actions/runs/48173128230/job/147857691242) |
| FAIL | `test/security/stage044_navigation_report_role_matrix_test.dart` | [job 147857691633](https://github.com/abedkilany/Ventio/actions/runs/48173128230/job/147857691633) |
| FAIL | `test/security/stage045_local_report_result_sensitivity_test.dart` | [job 147857691245](https://github.com/abedkilany/Ventio/actions/runs/48173128230/job/147857691245) |
| FAIL | `test/security/stage045_sensitive_copy_boundary_test.dart` | [job 147857691239](https://github.com/abedkilany/Ventio/actions/runs/48173128230/job/147857691239) |
| FAIL | `test/security/stage045_sensitive_display_test.dart` | [job 147857691239](https://github.com/abedkilany/Ventio/actions/runs/48173128230/job/147857691239) |

### Worker A2 — Lifecycle, business rules, action graphs and automation (9 Native files)

Native records/local_record_repository.dart (exclusive), local_record_deletion_repository.dart, records/*business_rule*, *condition_action*, *bulk*, *automatic_binding*, events/**; Core document_lifecycle.dart, business_rules.dart, condition_action_graph.dart, automatic action and lifecycle event contracts. No identity, schema, or local_extension_store.dart edits.

| Baseline | Exact test file | Baseline evidence |
|---|---|---|
| FAIL | `test/events/stage073_local_lifecycle_store_dispatch_test.dart` | [job 147857691242](https://github.com/abedkilany/Ventio/actions/runs/48173128230/job/147857691242) |
| FAIL | `test/events/stage075_native_execution_safety_test.dart` | [job 147857691217](https://github.com/abedkilany/Ventio/actions/runs/48173128230/job/147857691217) |
| FAIL | `test/records/stage067_bulk_record_update_test.dart` | [job 147857691242](https://github.com/abedkilany/Ventio/actions/runs/48173128230/job/147857691242) |
| FAIL | `test/records/stage070_document_lifecycle_test.dart` | [job 147857691217](https://github.com/abedkilany/Ventio/actions/runs/48173128230/job/147857691217) |
| FAIL | `test/records/stage071_business_rule_execution_test.dart` | [job 147857691239](https://github.com/abedkilany/Ventio/actions/runs/48173128230/job/147857691239) |
| FAIL | `test/records/stage071_business_rule_interpreter_test.dart` | [job 147857691245](https://github.com/abedkilany/Ventio/actions/runs/48173128230/job/147857691245) |
| FAIL | `test/records/stage072_local_record_transaction_action_test.dart` | [job 147857691269](https://github.com/abedkilany/Ventio/actions/runs/48173128230/job/147857691269) |
| FAIL | `test/records/stage072_native_execution_test.dart` | [job 147857691633](https://github.com/abedkilany/Ventio/actions/runs/48173128230/job/147857691633) |
| FAIL | `test/records/stage075_automatic_binding_activation_test.dart` | [job 147857691269](https://github.com/abedkilany/Ventio/actions/runs/48173128230/job/147857691269) |

Prioritize shared S070–S073/S075 authorization and graph engine issues; validate active bundle + schema + declared action permissions, platform gates and row/field permissions. Manual S072 setField permission forwarding changed at 99faece9 but manual tests were not rerun. Preserve the existing fail-closed actor boundary and lifecycle locks. Any cross-lane dependency must be documented without touching its source.

### Worker A3 — Mapping, analytics, reports and output services (11 Native files)

Native reporting/**, reports/**, analytics/**, data_mapping/**, records/*report*, *aggregate*, *data_mapping*, *currenc*, *print*, *export*, platform report/CSV/PDF/print service implementation and final16/c backend print context; Core analytics/report/mapping/currency/output contracts. A4 exclusively owns shared local_application_service.dart and store; B4 owns print editor/renderer UI.

| Baseline | Exact test file | Baseline evidence |
|---|---|---|
| FAIL | `test/application_runtime/stage094_analytics_runner_regression_test.dart` | [job 147857691217](https://github.com/abedkilany/Ventio/actions/runs/48173128230/job/147857691217) |
| FAIL | `test/final16/c/stage092_host_print_context_source_test.dart` | [job 147857691451](https://github.com/abedkilany/Ventio/actions/runs/48173128230/job/147857691451) |
| FAIL | `test/final16/c/stage092_local_print_authorization_test.dart` | [job 147857691217](https://github.com/abedkilany/Ventio/actions/runs/48173128230/job/147857691217) |
| FAIL | `test/platform/local_csv_export_service_test.dart` | [job 147857691245](https://github.com/abedkilany/Ventio/actions/runs/48173128230/job/147857691245) |
| FAIL | `test/platform/stage074_local_application_service_mapping_test.dart` | [job 147857691242](https://github.com/abedkilany/Ventio/actions/runs/48173128230/job/147857691242) |
| FAIL | `test/platform/stage089_report_csv_export_service_test.dart` | [job 147857691451](https://github.com/abedkilany/Ventio/actions/runs/48173128230/job/147857691451) |
| FAIL | `test/platform/stage092_report_pdf_export_test.dart` | [job 147857691217](https://github.com/abedkilany/Ventio/actions/runs/48173128230/job/147857691217) |
| FAIL | `test/records/stage074_local_data_mapping_record_integration_test.dart` | [job 147857691239](https://github.com/abedkilany/Ventio/actions/runs/48173128230/job/147857691239) |
| FAIL | `test/records/stage074_local_data_mapping_reference_binding_repository_test.dart` | [job 147857691245](https://github.com/abedkilany/Ventio/actions/runs/48173128230/job/147857691245) |
| FAIL | `test/records/stage082_local_multiple_currency_service_test.dart` | [job 147857691633](https://github.com/abedkilany/Ventio/actions/runs/48173128230/job/147857691633) |
| FAIL | `test/records/stage085_custom_report_runtime_test.dart` | [job 147857691217](https://github.com/abedkilany/Ventio/actions/runs/48173128230/job/147857691217) |

### Worker A4 — Storage, scheduling, tasks, comments and shared composition (11 Native files)

Native application_manager/** including local_extension_store.dart (exclusive), schema/**, local_data/**, database/**, tasks/**, jobs/**, notifications/**, scheduling/**, records/*comment*, *internal_note*, *query*, platform/applications/local_application_service.dart (exclusive). Core metadata.dart, extension_bundle.dart, contracts.dart and other shared schema contracts (exclusive). No A1/A2/A3-owned implementation.

| Baseline | Exact test file | Baseline evidence |
|---|---|---|
| FAIL | `test/application_manager/extension_store_test.dart` | [job 147857691242](https://github.com/abedkilany/Ventio/actions/runs/48173128230/job/147857691242) |
| FAIL | `test/application_manager/stage093_scheduled_report_effect_test.dart` | [job 147857691451](https://github.com/abedkilany/Ventio/actions/runs/48173128230/job/147857691451) |
| FAIL | `test/database/local_transaction_safety_test.dart` | [job 147857691245](https://github.com/abedkilany/Ventio/actions/runs/48173128230/job/147857691245) |
| FAIL | `test/database/wave2_workspace_store_test.dart` | [job 147857691245](https://github.com/abedkilany/Ventio/actions/runs/48173128230/job/147857691245) |
| FAIL | `test/jobs/stage079_local_schedule_test.dart` | [job 147857691269](https://github.com/abedkilany/Ventio/actions/runs/48173128230/job/147857691269) |
| FAIL | `test/records/s101_query_global_search_benchmark_test.dart` | [job 147857691633](https://github.com/abedkilany/Ventio/actions/runs/48173128230/job/147857691633) |
| FAIL | `test/records/stage095_record_comments_store_integration_test.dart` | [job 147857691239](https://github.com/abedkilany/Ventio/actions/runs/48173128230/job/147857691239) |
| FAIL | `test/records/stage095_record_comments_test.dart` | [job 147857691245](https://github.com/abedkilany/Ventio/actions/runs/48173128230/job/147857691245) |
| FAIL | `test/records/stage096_internal_note_repository_test.dart` | [job 147857691269](https://github.com/abedkilany/Ventio/actions/runs/48173128230/job/147857691269) |
| FAIL | `test/records/stage096_internal_note_store_integration_test.dart` | [job 147857691633](https://github.com/abedkilany/Ventio/actions/runs/48173128230/job/147857691633) |
| FAIL | `test/tasks/stage080_local_task_repository_test.dart` | [job 147857691217](https://github.com/abedkilany/Ventio/actions/runs/48173128230/job/147857691217) |
