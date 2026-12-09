# D-REGRESSION-DEC09-R2 — TEAM A final report

## Mission and timing

- Repository: `abedkilany/Ventio`
- Delivery branch: `repair/dec09-team-a-r2`
- Pinned starting SHA: `bc27e6cf3c681736f3145b0fb397a81f04471d58`
- Product baseline: `3dc70f7738312f3d89478cd8d1c40409ed231113`
- R1 branch state at R2 start, including the grant-order repair: `7ef8c4dbba0a375e6a24a81746fcf12ebdbccc5e`
- Environment preflight: approximately 2026-12-09 13:12:14–13:19:07 UTC (6m53s, within the 20-minute allowance). The earliest recorded timestamp is the official archive response at 13:12:14 UTC.
- Repair window: 2026-12-09 13:19:07–14:19:07 UTC (60 minutes).
- Closeout began after the repair cutoff. No tests or new repairs were run during closeout.
- Requested model policy: gpt-6-luna / high for manager and all four workers. Runtime model identity was **UNVERIFIED** for every participant.

## Environment preparation

Cloud VM was Linux x86_64 with a 32 GB filesystem and about 30 GB free. Flutter was absent at intake. Installed the official stable Flutter 3.44.1 archive, which bundles Dart 3.12.1:

- Archive: `https://storage.googleapis.com/flutter_infra_release/releases/stable/linux/flutter_linux_3.44.1-stable.tar.xz`
- Official `releases_linux.json` metadata: Flutter 3.44.1 stable, Dart 3.12.1, framework revision `924134a44c189315be2148659913dda1671cbe99`.
- Verified SHA-256: `287937458126a53284ed112c8c7dbc647bea2d09ab65d46e2d5cf94e901aac69`.
- Verified executable output: Flutter 3.44.1 stable; Dart 3.12.1 stable (`linux_x64`).
- `PUB_CACHE=/workspace/work/pub-cache /workspace/work/flutter/bin/flutter pub get --enforce-lockfile` succeeded in each of the four worker worktrees. Each worker independently confirmed the SDK versions and Native `.dart_tool/package_config.json`. No tracked manifest or lockfile changed.

## Integration

Manager reviewed each scoped worker diff and integrated clean commits by cherry-pick. `git diff --check` passed across the integrated product diff. Local product integration SHA before this report commit: `4bb3f36aa992d9291266e5bce0289983a114a919`.

| Lane | Worker commit(s) | Integrated commit(s) | Changed files |
|---|---|---|---|
| A1 | `05194035b24cb9124f10b9de59b9e28422bff62f` | `d8bae333...` | `test/records/stage101_permission_memory_profile_test.dart` |
| A2 | `2fd7cd8cdbcb6af48ca64b58fd177011f1ce7b4e` | `1bd91df7...` | `lib/src/records/local_condition_action_models.dart`; eight assigned event/record tests listed below |
| A3 | `7fabd52dfc058a601ec34487bec7f5ca2f73f221` | `ade4fea1...` | Three assigned source files and ten assigned tests listed below |
| A4 | `4b361b19af623f68c70902502190c07824cbdbb0`, follow-ups `d0024f0019eb3b81abe84ed6904f571b6d3c12f3`, `f4bb18ef28f77f84f5d437db74576222d272dc0c` | `6126cc34...`, `b6dc958e...`, `4bb3f36a...` | `lib/src/application_manager/local_extension_store.dart`; six assigned tests |

A1 verified the inherited R1 grant-order change (`5e5138bd...`) with its assigned sharing test. The two A4 follow-ups standardize the aggregate field-denial code and generic message while leaving authorization checks unchanged. A1 cherry-picked those commits in its isolated verification branch; the manager integrated the original A4 commits once. All worktrees were clean at handoff. No conflicts or unmerged implementation branches remain. No product code was authored by the manager. The HTTPS `git push` was rejected because this environment has no Git credential prompt. During the one final publication phase, the complete integrated file tree and this report will be published as one GitHub API commit parented directly to the pinned R2 starting SHA; the local worker/integration SHAs above remain provenance references, but are not that remote commit’s ancestry.

## Assigned test outcomes

The inventory remains 41 files (A1 10, A2 9, A3 11, A4 11). Historical baseline status was FAIL for all 41. Current individual results classify **25 files PASS** and **16 files BLOCKED_DEPENDENCY** at file level; several blocked files had passing cases before reaching the recorded dependency. No full regression was run.

### A1 — authorization, confidentiality, sharing (10 files)

Command pattern: from `packages/ventio_native_client`, `/workspace/work/flutter/bin/flutter test --no-pub --reporter expanded --timeout {5m|3m} <path>`. The three follow-up files were rerun after A4's denial-contract fixes with `--timeout 3m`.

| Test file | Current result |
|---|---|
| `test/records/stage098_local_record_sharing_test.dart` | PASS; inherited R1 ordering repair verified |
| `test/records/stage101_permission_memory_profile_test.dart` | PASS after fixture repair; 72 queries, 208440 hits, 648 admissions, 0 bypasses/evictions, 72 disposals |
| `test/security/stage044_direct_navigation_permissions_test.dart` | BLOCKED_DEPENDENCY; 2 passed, 7 failed waiting for B1/B2 protected/report UI |
| `test/security/stage044_local_report_filter_edge_test.dart` | BLOCKED_DEPENDENCY; `LOCAL_REPORT_UNAVAILABLE` from A3 report service |
| `test/security/stage044_local_report_permissions_test.dart` | PASS after A4 adapter denial-code fix; 7 cases |
| `test/security/stage044_local_report_projection_test.dart` | PASS after A4 adapter denial-code fix; 3 cases |
| `test/security/stage044_navigation_report_role_matrix_test.dart` | BLOCKED_DEPENDENCY; 2 passed, 2 failed because B1 report/application widgets were absent |
| `test/security/stage045_local_report_result_sensitivity_test.dart` | BLOCKED_DEPENDENCY; A4 code/message checks now pass, but B1/A3 report result did not render expected `Group: North` widget |
| `test/security/stage045_sensitive_copy_boundary_test.dart` | BLOCKED_DEPENDENCY/TIMEOUT; 60s pump timeout and B2 closed-store callback/SQLite lock |
| `test/security/stage045_sensitive_display_test.dart` | BLOCKED_DEPENDENCY/TIMEOUT; 1 passed, 1 timed out at 60s with same B2 callback/lock trace |

`stage101_permission_memory_profile_test.dart` initially failed after 12s on a nested SQLite `BEGIN IMMEDIATE`; the fixture now passes the separately opened executor directly to preserve the foreign-executor cache-bypass assertions without opening a conflicting transaction. It passed on rerun in 1m09s. Profile output was saved outside the repository at `/workspace/work/a1-r2/permission-profile-cache-on.json`.

The A2 S072 fixture failure was reviewed against A1's identity contract. `platform.records.read/update` are already recognized. The rejected keys are extension-specific local role grants; the identity catalog intentionally does not allow members to create such grants and remains fail-closed. No catalog broadening was made.

### A2 — lifecycle, business rules, action graphs, automation (9 files)

Command pattern: from `packages/ventio_native_client`, `/workspace/work/flutter/bin/flutter test --timeout 2m <path>`.

| Test file | Current result |
|---|---|
| `test/events/stage073_local_lifecycle_store_dispatch_test.dart` | PASS; 4/4 |
| `test/events/stage075_native_execution_safety_test.dart` | BLOCKED_DEPENDENCY; 2 passed, 1 depends on the frozen extension-role permission contract |
| `test/records/stage067_bulk_record_update_test.dart` | BLOCKED_DEPENDENCY/TIMEOUT; 9 passed, bulk UI case timed out at 2m12s |
| `test/records/stage070_document_lifecycle_test.dart` | BLOCKED_DEPENDENCY; 7 passed, 2 B2 UI cases blocked |
| `test/records/stage071_business_rule_execution_test.dart` | BLOCKED_DEPENDENCY; 2 passed, 13 blocked before execution by required auth grant setup |
| `test/records/stage071_business_rule_interpreter_test.dart` | PASS; 9/9 |
| `test/records/stage072_local_record_transaction_action_test.dart` | BLOCKED_DEPENDENCY; 0/11 reached workflow assertions; fixture asks local roles for extension-specific grants, which the frozen identity contract rejects |
| `test/records/stage072_native_execution_test.dart` | BLOCKED_DEPENDENCY; 5 passed, 7 blocked by the same auth-grant setup |
| `test/records/stage075_automatic_binding_activation_test.dart` | PASS; 4/4 |

The previously omitted S072 transaction-action test was run during review: 2m09s, all 11 cases stopped in fixture setup with `Unknown local operation permission key` for extension-specific keys. No identity contract change or fixture permission bypass was made. Other observed cross-lane blockers: S067/S070 UI failures belong to B2; local lifecycle authorization failures require the frozen identity/extension permission contract to be resolved by Lead.

### A3 — mapping, analytics, reports, output services (11 files)

Command pattern: from `packages/ventio_native_client`, `timeout 180s /workspace/work/flutter/bin/flutter test <path>`; each file ran separately.

| Test file | Current result |
|---|---|
| `test/application_runtime/stage094_analytics_runner_regression_test.dart` | PASS; 12 tests, 6s |
| `test/final16/c/stage092_host_print_context_source_test.dart` | PASS; 1 test, 4s |
| `test/final16/c/stage092_local_print_authorization_test.dart` | BLOCKED_DEPENDENCY; 4 failures in A4-owned `local_extension_store.dart` draft field-read validation, 44s |
| `test/platform/local_csv_export_service_test.dart` | PASS; 8 tests, 8s |
| `test/platform/stage074_local_application_service_mapping_test.dart` | PASS; 5 tests, 7s |
| `test/platform/stage089_report_csv_export_service_test.dart` | PASS; 29 tests, 5s |
| `test/platform/stage092_report_pdf_export_test.dart` | BLOCKED_DEPENDENCY; 7 pass, 1 fails due RTL Arabic extraction ordering in B4-owned renderer, 6s |
| `test/records/stage074_local_data_mapping_record_integration_test.dart` | BLOCKED_DEPENDENCY; 12 pass, 3 fail because successful record audit events are absent in A2-owned repository, 117s |
| `test/records/stage074_local_data_mapping_reference_binding_repository_test.dart` | PASS; 10 tests, 105s |
| `test/records/stage082_local_multiple_currency_service_test.dart` | PASS; 4 tests, 6s |
| `test/records/stage085_custom_report_runtime_test.dart` | PASS; 2 tests, 15s |

The report CSV tests now check the UTF-8 BOM bytes directly before decoding, preserving BOM behavior. Mapping fixtures now model separate installed modules and declared dependencies. Cross-lane residuals were left intact and reported; no assertions were deleted or skipped.

### A4 — storage, scheduling, tasks, comments, shared composition (11 files)

Command pattern: `/workspace/work/flutter/bin/flutter test --no-pub --reporter expanded --timeout 90s <path>`; S101 used `--timeout 180s`; S093 used `--concurrency=1`.

| Test file | Current result |
|---|---|
| `test/application_manager/extension_store_test.dart` | PASS; 59 tests, about 33s on follow-up verification |
| `test/application_manager/stage093_scheduled_report_effect_test.dart` | BLOCKED_DEPENDENCY; filtered CSV/revoked-permission cases pass; full file fails because B2-owned parser rejects schedule UUIDs beginning with a digit |
| `test/database/local_transaction_safety_test.dart` | PASS; about 11s |
| `test/database/wave2_workspace_store_test.dart` | PASS; 23 cases |
| `test/jobs/stage079_local_schedule_test.dart` | PASS; 15 tests |
| `test/records/s101_query_global_search_benchmark_test.dart` | PASS; about 51s; generated evidence artifacts restored after run |
| `test/records/stage095_record_comments_store_integration_test.dart` | PASS; 5 tests, about 1m19s |
| `test/records/stage095_record_comments_test.dart` | PASS; 10 tests |
| `test/records/stage096_internal_note_repository_test.dart` | PASS; 5 tests |
| `test/records/stage096_internal_note_store_integration_test.dart` | PASS; 4 tests, about 1m21s |
| `test/tasks/stage080_local_task_repository_test.dart` | PASS; 12 tests, about 1m12s |

The A4 source change preserves the immutable installed snapshot when imported packages are in draft state; local authored drafts without a package snapshot still read from local schema tables. Print field rechecks now honor `enforceLocalIdentity`, while enforced-identity paths keep their same field checks. Aggregate field denials use the established generic code and message without changing authorization decisions.

## Residuals and readiness

- File-level counts: 41 assigned = 25 PASS + 16 BLOCKED_DEPENDENCY. The blocked files include tests with partial passing cases; those counts are included above. No test was silently counted as PASS based on a historical run.
- Main unresolved dependencies: B1/B2 report/navigation UI readiness and callbacks; B2 schedule UUID parsing; B4 Arabic PDF rendering/extraction order; A2 success-audit integration; A4 print-field checks against draft schemas; and the intentionally frozen rule disallowing extension-specific member grants. The last item needs an Owner/Lead contract decision; no permission boundary was weakened.
- A1's report denial code/message mismatches were fixed in A4-owned code. The sensitivity test still fails later at presentation. No A/B cross-team communication occurred.
- No full regression, GitHub Actions dispatch, PR, main merge, dashboard, registry, acceptance update, environment repair beyond the approved SDK/dependency preflight, or external coordination was performed.
- Readiness recommendation: **not ready for acceptance**. Resolve the listed ownership/contract dependencies and rerun the affected assigned files in their owning lanes before selective acceptance.
