# Ventio restructuring map

## Source baseline and copy policy

- Source checkout: `W:\`, branch `feature/auth-session-redesign`, commit `1b36c28`.
- Copy the branch history and preserve only this branch as the working branch in `C:\Ventio`.
- Copy every tracked file and the three non-ignored local files at its original relative path before restructuring.
- Keep local modified files byte-for-byte as modified. Preserve `q` as a patch artifact; do not apply it because its changes overlap the current worktree. Preserve the two empty PNG files unchanged.
- Do not copy the 6,516 ignored files: Dart/Flutter and .NET caches/build output, local evidence/output folders, and other ignored machine-local files. Keep generated output out of the new repository.
- Exclude the source worktree's `.git` pointer. The new local checkout receives its own Git metadata and the new private repository as `origin`.

## Existing package boundaries retained

| Source | Destination | Responsibility / decision |
|---|---|---|
| `packages/ventio_core/**` | same relative paths | Core contracts, models, metadata, validation, permissions, and shared services. |
| `packages/ventio_postgres/**`, `migrations/postgres/**`, `security/postgres/**` | same relative paths | Database Engine. Do not rename, edit, renumber, or regenerate published migration files/checksums. |
| `packages/ventio_host/**`, `packages/ventio_host_api/**` | same package boundaries | Host command processing, API, identity, recovery, administration, and extension services. |
| `installer/windows/**` | same relative paths | Windows Host and setup infrastructure; retain project references and payload paths. |
| `packages/ventio_native_client/**` | same package boundary | Platform plus application tools, administration, Host integration, and synchronization. Organize its `lib/src` internals by responsibility below. |
| `packages/**/test/**`, `packages/**/integration_test/**`, `installer/**/*.tests/**` | retain with corresponding packages | Keep component tests with their implementation and update only imports/test paths required by the move. |
| `.github/**`, `scripts/**`, `contracts/**`, `spec/**`, `fixtures/**`, `docs/**`, `localization/**`, `examples/**`, `proof/**`, `diagrams/**`, `decisions/**` | same relative paths | Existing automation, public contracts, evidence policy, and project documentation. |

## Native client module moves

All paths in the first column are under `packages/ventio_native_client/lib/src/`;
all destinations are under `packages/ventio_native_client/lib/src/`.

| Source files | Destination |
|---|---|
| `app_localization.dart`, `native_english_messages.dart` | `platform/localization/` |
| `ventio_theme.dart` | `platform/appearance/` |
| `unified_workspace_shell.dart` | `platform/navigation/` |
| `first_run_setup_page.dart`, `onboarding_progress.dart` | `platform/onboarding/` |
| `workspace_page.dart`, `document_activity_page.dart` | `platform/workspaces/` (workspace page split into Dart parts) |
| `app_database.dart`, `workspace_store.dart`, `local_command_queue.dart`, `queued_record_reconciliation.dart` | `database/` |
| `extension_studio_page.dart` | `application_builder/extension_studio_page.dart`; focused Dart parts for studio/catalog, Host dialogs, extension details, DocType builder, dynamic-record runtime views, reports/print builders, and shared widgets. |
| `extension_store.dart` | `application_manager/local_extension_store.dart`; model declarations and validation helpers separated into library parts, while SQL schema, migrations, and the `LocalExtensionStore` class API remain unchanged. |
| `host_extension_packages.dart`, `host_extension_review_page.dart` | `application_manager/` |
| `print_format_renderer.dart` | `application_runtime/` |
| `account_sign_in.dart`, `device_management_page.dart`, `diagnostics_center_page.dart`, `maintenance_request_page.dart`, `platform_administration_page.dart`, `role_administration_page.dart`, `users_permissions_page.dart` | `administration/` |
| `client_credential_reissue.dart`, `host_credentials.dart`, `host_device_management.dart`, `host_diagnostics.dart`, `host_lan_info.dart`, `host_operations_page.dart`, `host_operations_windows.dart`, `host_organization_initializer.dart`, `host_overview_page.dart`, `host_readiness.dart`, `host_settings_page.dart`, `host_setup.dart`, `host_setup_identifiers.dart`, `host_setup_page.dart`, `host_setup_sidebar.dart`, `host_setup_windows.dart`, `host_transport.dart`, `host_user_management.dart`, `platform_host_credentials.dart` | `host/` |
| `client_pairing.dart`, `client_pairing_page.dart`, `command_id.dart`, `host_sync_service.dart`, `synchronization_page.dart` | `synchronization/` |
| `local_diagnostics.dart`, `performance_probe.dart` | `diagnostics/` |
| `transport_fixture.dart` | `testing/` |

The package barrel and in-repository Dart imports will point at the canonical
paths. Tests will move into matching component folders under `test/` and
`integration_test/`. The Host packages, SQL security files, published migration
paths, and installer boundaries are retained.

### Native client test destinations

Paths below are relative to `packages/ventio_native_client/`.

| Original `test/` files | Destination folder |
|---|---|
| `account_gate_test.dart`, `account_sign_in_test.dart`, `durable_logout_integration_test.dart`, `durable_logout_storage_test.dart`, `maintenance_request_page_test.dart`, `role_administration_page_test.dart`, `session_race_test.dart` | `test/administration/` |
| `extension_studio_test.dart` | `test/application_builder/` |
| `extension_store_test.dart`, `host_extension_packages_test.dart`, `host_extension_review_page_test.dart` | `test/application_manager/` |
| `host_backed_extension_flow_test.dart`, `print_format_renderer_test.dart` | `test/application_runtime/` |
| `app_database_test.dart`, `local_command_queue_test.dart`, `official_inventory_host_sqlite_integration_test.dart`, `wave2_offline_integration.dart`, `wave2_workspace_store_test.dart` | `test/database/` |
| `local_diagnostics_test.dart` | `test/diagnostics/` |
| `client_credential_reissue_test.dart`, `host_credentials_test.dart`, `host_device_management_test.dart`, `host_diagnostics_test.dart`, `host_organization_initializer_test.dart`, `host_readiness_test.dart`, `host_settings_page_test.dart`, `host_setup_draft_test.dart`, `host_setup_migration_test.dart`, `host_setup_test.dart`, `host_setup_windows_status_test.dart`, `host_tls_probe_test.dart`, `host_transport_test.dart`, `host_user_management_test.dart` | `test/host/` |
| `app_localization_test.dart`, `first_run_setup_page_test.dart`, `metadata_customization_editor_test.dart`, `unified_workspace_shell_test.dart` | `test/platform/` (`metadata_customization_editor_test.dart` is under `test/platform/workspaces/`) |
| `client_pairing_test.dart`, `synchronization_page_test.dart` | `test/synchronization/` |
| `app_database_platform_test.dart` | `integration_test/database/` |
| `extension_builder_app_test.dart` | `integration_test/application_builder/` |
| `host_administration_ui_test.dart`, `host_client_enrollment_ui_test.dart`, `host_diagnostics_ui_test.dart`, `platform_host_credentials_test.dart` | `integration_test/host/` |
| `wave2_workspace_acceptance_test.dart` | `integration_test/platform/` |
| `android_host_sync_test.dart` | `integration_test/synchronization/` |

Shared test support remains under `test/support/`; references to test files
from the Wave 2 source inventory are updated to their new paths.

## Oversized source files

| Current file | Focused destination sections | Basis |
|---|---|---|
| `lib/src/extension_studio_page.dart` (9,374 lines) | `application_builder/extension_studio_page.dart` plus focused library parts; runtime page parts live under `application_runtime/`. | The file contains independent pages and dialogs; Dart `part` files preserve the shared private library scope and public widget API. |
| `lib/src/extension_store.dart` (3,537 lines) | `application_manager/local_extension_store.dart` plus model/validation-helper parts. | Preserve the versioned SQLite schema, migration sequence, storage security checks, and concrete store API. Keep tightly coupled persistence methods together where extracting repositories would change that API. |
| `lib/src/workspace_page.dart` (3,080 lines) | `platform/workspaces/workspace_page.dart` plus workspace, saved-view/record-view, customization, and import parts. | Distinct workspace tools share private UI state; parts retain library scope while separating file responsibilities. |
| `lib/src/native_english_messages.dart` (1,517 lines) | Keep as one localization resource. | Large but one responsibility. |
| `packages/ventio_host_api/lib/src/host_api.dart` (2,433 lines) | Keep routing/security ordering stable; its route-specific gateways and service implementations already live in focused files. Revisit only if safe extraction is supported by current boundaries. | Central security-sensitive HTTP router; avoid risk-prone redesign during this restructuring. |

### New part files created

| Original file | Destination files |
|---|---|
| `lib/src/extension_studio_page.dart` | `application_builder/extension_studio_page.dart` (entry library); `application_builder/parts/studio_shell.part.dart`; `application_builder/parts/host_dialogs.part.dart`; `application_builder/parts/extension_details.part.dart`; `application_builder/parts/doctype_builder.part.dart`; `application_runtime/parts/dynamic_record_pages.part.dart`; `application_builder/parts/reports_and_widgets.part.dart`. |
| `lib/src/workspace_page.dart` | `platform/workspaces/workspace_page.dart` (entry library); `platform/workspaces/parts/workspace_home.part.dart`; `platform/workspaces/parts/workspace_views.part.dart`; `platform/workspaces/parts/metadata_customization.part.dart`; `platform/workspaces/parts/data_import.part.dart`. |
| `lib/src/extension_store.dart` | `application_manager/local_extension_store.dart` (store and SQL schema); `application_manager/parts/extension_store_models.part.dart`; `application_manager/parts/extension_store_validation.part.dart`. |

## Branch review and excluded changes

- Most local/remote branches are ancestors of the source branch. The older `consolidation/legacy-changes` and `codex/extension-platform` lines contain Owner and extension review changes plus `037`/`038` migrations and a large set of acceptance evidence, database snapshots, and PEM files.
- Those old migration numbers conflict with the source branch's existing `migrations/postgres/037_wave2_platform.sql` through `042_organization_accounts.sql`. Do not cherry-pick, renumber, or overwrite them; doing so could change published checksums and security behavior.
- `codex/fix-host-engineering-gate-after-merge` contains two test-diagnostic commits. Record them for a separate review; they are outside the restructuring baseline.
- Do not import branch-only evidence, database files, or certificates into the new repository.

## Verification results

### Structure and preservation

- All 1,504 tracked source files have a destination; none are missing. The three
  non-ignored local files (`q` and the two empty PNG files) match `W:\` byte for
  byte.
- The five source-local edits outside the moved Flutter suite remain byte for
  byte identical. `test/extension_studio_test.dart` matches the source after
  import URI updates and Dart formatting; its local test changes remain present.
- All 42 PostgreSQL migration files and 22 PostgreSQL security SQL files match
  the source byte for byte. No published migration or security file moved.
- The original `W:\` worktree was not modified by this task.
- Private GitHub repository `abedkilany/Ventio` is configured as `origin` in
  `C:\Ventio`. No commit or push has been made.

### Static analysis, builds, and tests

| Check | Result |
|---|---|
| Local Dart imports, exports, and parts | PASS: 230 Dart files and 1,355 directives; local paths resolve. |
| `dart analyze` — Core, PostgreSQL, Host, Host API | PASS: no issues in all four packages. |
| `flutter analyze` — Native Client | PASS: no issues. |
| Dart formatting | PASS: 116 files checked after formatting 15; final check changed 0. |
| Core tests | PASS: 81 passed, 0 failed. |
| Native Client unit suite | PASS: 319 passed, 0 failed; 2 guarded Windows Host/PostgreSQL tests skipped. |
| Migration checksum test | PASS: stable across Windows and Unix line endings. |
| Windows Debug build | PASS: `build/windows/x64/runner/Debug/ventio_native_client.exe` created locally. |
| Package/schema/contracts validators | PASS: `verify_package.py`, `check_schema_profile.py`, and `validate_contracts.py`. |
| Python contract tests and CI suite selector tests | PASS: 20 + 13 tests. |
| Wave 2 static source inventory | PASS: 164 prepared cases across 22 capabilities; inventory only, executes no cases. Generated matrix and coverage docs were refreshed for new paths. |

The Windows Builder UI acceptance test initially exposed a navigation mismatch: the app starts at Home, while the test searched for Extension Studio actions. The test now opens Extension Studio before searching after each app launch; no app behavior changed and no assertions were removed or weakened. The final Windows run passed (1 test, 0 failures, 43 seconds). Host/PostgreSQL integration cases requiring an explicitly configured disposable database remained guarded and were not run. No commit or push has been made; the prepared result is awaiting user review.


## Final actions and publication review (2026-11-28 10:23:41 Asia/Beirut)

### Windows Builder acceptance

- `packages/ventio_native_client/integration_test/application_builder/extension_builder_app_test.dart` opens **Extension Studio** before looking for the create-extension action after every app launch. Application behavior and all original assertions remain unchanged.
- Command: `flutter test integration_test/application_builder/extension_builder_app_test.dart -d windows --no-pub --reporter expanded`. Result: **PASS**, 1/1 test, 0 failures, 43 seconds.

### TLS test fixture remediation

- The checked-in `localhost.cert.pem` and `public-test-only.key.pem` were removed from the new project worktree. `test/host/host_tls_probe_test.dart` creates a one-day self-signed RSA localhost certificate and key with local OpenSSL in a unique system temporary directory, then removes the directory in `finally` after shutting down sockets and the child process. OpenSSL can be selected through `OPENSSL_BINARY`; Windows also checks the standard Git for Windows location.
- All three original `expect` assertions were compared with the inherited test and are unchanged. The child TLS probe logic is unchanged; its package import path reflects the prior source reorganization. No application code or security behavior changed.
- Only the affected test was rerun: `C:\flutter\bin\flutter.bat test test/host/host_tls_probe_test.dart --no-pub --reporter expanded`. Result: **PASS**, 1/1, in under one second. No other test suites were run for this remediation.

### Fresh `main` and retained inherited history

- The complete inherited history is preserved in local branch `archive/inherited-main-1b36c28` and verified bundle `C:\Users\User\Desktop\Ventio Framework\Ventio-inherited-history-1b36c28.bundle` (7,760,472 bytes). `git bundle verify` confirmed the complete history, including the inherited main ref and `v0.2.0` tag.
- `HEAD` names an unborn local `main`; its index was cleared without changing worktree files. The inherited ref remains separate. The prepared `main` tree is a root snapshot with no inherited parent; pushing only `main` will not send the archive ref or bundle.
- The exact intended tree is staged for review: 1,515 files. The index contains no TLS PEM, `q`, PNG, or generated checksum manifest. No commit or push has been made.
- `origin` remains the private `abedkilany/Ventio` repository and has no remote refs. Its default branch can be established after the first branch is approved and pushed.

### Intended publication snapshot scan

- Gitleaks `v8.30.1` (official Windows release checksum verified) scanned the staged 1,515-file snapshot with full redaction. Result: 7 `generic-api-key` pattern matches and **0 private-key matches**.
- The 7 patterns are in three unit-test data strings and four fixed 64-character hexadecimal schema-profile hashes. No production credential was confirmed; no match values are reproduced. The former TLS test key is absent from the staged tree.
- The snapshot deliberately includes the existing Wave 2 evidence logs that the fresh index would otherwise ignore. `q`, the two empty PNGs, and generated `dist/windows/SHA256SUMS.txt` are excluded locally and remain on disk. No compiled build output, database dump, or archive is in the project snapshot.
- The source inventory contains 1,515 staged project files plus the three local-only items. Earlier structural and package verification remains recorded above; no unrelated tests were rerun for this TLS change.

### Final approval checkpoint

The exact staged tree is ready for review. The next Git action is the initial commit on the fresh `main`; no commit or push will occur until the user gives final approval. The original `W:\` repository remains untouched with its original six modified files and three untracked files.
