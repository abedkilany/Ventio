# D-REGRESSION-DEC09-B-CONT — Team B continuation
Owner-authorized continuation of the existing Team B, on `repair/dec09-team-b` only, product starting SHA `f9bae7e7c337d304cca9bd0341e57ad0f3f2ac66` (includes Lead's S074 duplicate-reference repair and S074-REG01). Preserve all previous commits. Do not use the unused R2 branch. Read this active directive and the [prior final report](DEC09_REGRESSION_TEAM_B_FINAL.md) once; use the [original mission](DEC09_REGRESSION_TEAM_B.md) only for ownership and standing technical restrictions, not its superseded timing, environment, or test-execution instructions.

## Clock and environment
Reuse Flutter 3.44.1/Dart 3.12.1 at /tmp/ventio-flutter-sdk/bin if available; ensure PATH and locked package dependencies in every isolated worktree. If missing, install official pinned SDK and resolve dependencies (flutter pub get --enforce-lockfile where supported) in cloud only. No tracked lockfile changes. Before the repair clock, allow at most 20 minutes for necessary environment preparation, preferably reuse previous setup. Record duration; if blocked, proceed with source diagnosis using prior report and historical failure evidence, do not quit early solely because SDK is absent.
60 minutes maximum for execution including review. Stop repairs and tests at minute 60. If unfinished, allow up to 10 additional minutes solely for local integration, saving commits, final report and publication. No new repairs or tests in closeout. If completed earlier, publish and stop. Record UTC deadlines and actual durations.

## Mandatory single-case testing — no batches
- Run exactly ONE named test case per invocation, in exactly ONE test file. For example from packages/ventio_native_client: `flutter test --no-pub --reporter expanded test/path.dart --plain-name 'full unique test case name'`. If the filter could match more than one case, use an exact anchored, escaped `--name` regex and verify only one case executed. Do not use a group name or shared prefix. Never run a whole file, folder, suite, or multiple cases in one command. No VITO, Actions, full regression, or grouped reruns. No shell loop that indiscriminately runs cases.
- Identify individual failing/unverified case names from historical evidence and source. Diagnose and repair each specific error; rerun only the affected case. Already-passing cases stay out of scope unless specifically affected by a new repair; justify any such rerun. Cases may run concurrently in separate worker worktrees, but each invocation is isolated and single-case. Bound each run (e.g. GNU timeout 90s where applicable; a justified case-specific bound is permitted); do not repeatedly hang or increase timeouts to conceal hangs. Record exact name, command, tested commit, exit, duration and outcome. No PASS if zero or more than one case selected, no file-level PASS unless all its cases have credible evidence. Compile/setup blockers distinct from test failures. Keep assertions and authorization intact.
- For unverified files, use historical [baseline VITO evidence](https://github.com/abedkilany/Ventio/actions/runs/48173128230) and source to identify cases, then execute one at a time. Do not rediscover failures by running files in bulk. Tests unsupported on Linux (including two Windows integration tests) deferred to Lead/Owner with exact commands. No setup changes to Owner PC.

## Fixed assignments
Four parallel workers B1–B4, original exclusive source and test ownership. Manager coordinates, reviews, integrates clean commits and reports only, never codes. Requested model policy gpt-6-luna / high; record UNVERIFIED if not observable. No extra workers, cross-team communication, polling, intermediate pushes/reports, changes to dashboard/registry or main merge. Original ownership constraints remain; backend/Core owned by A, no changes there. Within B, B1 may diagnose B2-owned issue and report to local manager; B2 may repair its own dynamic_record_details_page.dart async teardown issue as explicitly assigned below; B1 retains its original test file and any rerun. No edits to other lanes' test files. Cross-team blockers remain handoff only.

### B1 (9 outstanding files)
- test/application_builder/extension_studio_test.dart — isolate print editor fields, Open records hit-testing, async close and authorization failure; coordinate B2-owned async close via manager; A4 authorization denial remains fail-closed.
- test/application_builder/stage057_drag_drop_builder_test.dart — S057-FIELD-DRAG01 and other historical failing/unverified cases.
- test/application_builder/stage058_custom_interface_builder_test.dart
- test/application_builder/stage071_business_rule_run_page_test.dart
- test/application_builder/stage072_condition_action_graph_editor_test.dart
- test/application_builder/stage074_data_mapping_editor_test.dart
- test/application_builder/stage075_lifecycle_recovery_action_test.dart
- test/application_builder/stage084_report_builder_test.dart
- test/workflows/stage076_workflow_builder_test.dart

### B2 (6 outstanding files + S074 new case)
- test/application_runtime/stage058_custom_interface_renderer_test.dart — RUNTIME02 only, preserve protected data assertions.
- test/application_runtime/stage060_global_search_page_test.dart — REOPEN01 hang; other cases without credible evidence only.
- test/application_runtime/stage063_kanban_view_test.dart — BOARD01, MOVE01, STALE01, STATUS01 individually.
- test/application_runtime/stage079_schedule_controls_test.dart — duplicate report.generate finder, recurrence and creation keys.
- test/application_runtime/stage095_record_comments_panel_test.dart — isolate each failed case, not all 7 together.
- test/application_runtime/stage097_mention_edit_panels_test.dart — comment and internal-note edit cases separately.
- test/application_runtime/s074_dynamic_record_form_mapping_action_test.dart — verify new S074-REG01 existing reference has one hidden placeholder while loading, then only individually identified cases affected by the Lead repair if needed. Preserve explicit authorization and no duplicate values.
- B2 owns source diagnosis/repair for dynamic_record_details_page.dart async close reported by B1; B1 runs its corresponding test case. No change of backend permissions.

### B3 (3 outstanding files)
- test/application_builder/stage071_business_rule_route_test.dart — isolate ROUTE01 temp-directory/async fixture hang, then each remaining affected case separately.
- test/application_builder/stage083_report_detail_preview_test.dart — identify historical timed-out or unverified cases and isolate.
- test/application_runtime/stage066_tree_view_test.dart — IDENTITY-002 and BEHAVIOR-002 separately; preserve real behavior instead of deleting stale assertions.
- Windows integration remains deferred if Linux. Do not consume the hour on Windows setup.

### B4 (1 blocked file + S062 partial verification; scoped quality)
- test/platform/workspaces/stage059_workspace_builder_test.dart — only failing S059-WORKSPACE02 case; persistence source belongs A4, report blocker if unchanged. No weakening test.
- test/platform/appearance/stage062_theme_mode_test.dart — S062-UI01 previously passed; verify remaining cases without credible evidence individually, never run file as group.
- Prioritize scoped source fixes for analyzer findings in B4-owned presentation paths, from existing diagnostics. No repository-wide test or formatter execution, no global suppression, no mass formatting. Only format changed owned files; targeted analysis of owned paths if needed. Do not re-run the previously passing B4 suite.

## Delivery
19 previously unresolved Native files (9+6+3+1); S074 new case and S062 residual verification are two additional specific verification items, not 21 failed files. Preserve the historical report and new S074 commits. Reconcile file and case status separately. State exact completed cases, remaining failed/unverified/timeout/blocked cases, all changed paths/commits, tests not run, actual timings and evidence, and dependency handoffs. Do not claim release/acceptance. All commits [skip ci]. No workflow changes, PR, main merge, dashboard or registry changes. Single final publication to this branch: `docs/management/mission/DEC09_REGRESSION_TEAM_B_CONTINUATION_FINAL.md`. Retain unmerged candidate commits if clean integration fails; no manager code edits to resolve conflicts. Stop at deadline.
