# Stage 031 — Application Removal

**Status:** `IMPLEMENTED_WINDOWS_PENDING` — focused Linux SQLite and UI acceptance passed. This is branch-level evidence, not central `AUTO-VERIFIED` status.
**Roadmap contract:** S031, reference 79, Essential / Local; prerequisites S023, S025 and S030.

## Stable assertions

| Assertion | Result | Evidence |
|---|---|---|
| S031-AC01: An uninstalled application is absent from the local runtime catalog and cannot be activated. | PASS | Store acceptance asserts catalog hiding, disabled lifecycle state and `APPLICATION_UNINSTALLED` enforcement; compatible package import is required to reinstall. |
| S031-AC02: Compatible reinstall restores access to retained application records. | PASS | SQLite acceptance uninstalls, closes/reopens the database, authenticates owner, reinstalls the compatible package and reads the retained record after activation. |
| S031-AC03: Dependent applications are not silently affected. | PASS | Uninstall is rejected with `EXTENSION_IS_DEPENDENCY`; both applications remain visible and the target remains installed. |
| S031-AC04: Pending local Host commands block the UI uninstall action. | PASS | Existing Extension Studio regression queues an unresolved command and verifies the blocker message while preserving the application. |
| S031-AC05: Explicit destructive data disposition reuses the S030 archive-and-purge policy. | PASS | The details flow first shows S030's impact preview, retains data by default, and offers explicit archive/purge only where S030 reports it safe. Purge is performed through `LocalApplicationService.purgeExtensionRecords`; removal then uses the same uninstall operation. S030 focused acceptance covers archive, confirmation and transactional failure recovery. |
| S031-AC06: Catalog state is restart-consistent and a legacy schema upgrades without data loss. | PASS | Store reopen/reinstall acceptance passes. Historical schema v21→current migration regression passes with expected schema version 24. |

## Implementation

Schema v24 adds `local_extensions.installation_state`, defaulting existing rows to `INSTALLED`. The store now separates installed and retained-but-uninstalled catalog listings. Uninstall disables runtime access while preserving metadata, schemas, records and package state; active dependents block the operation. Activation rejects uninstalled rows, dependency checks reject uninstalled dependencies, and importing the same compatible package reinstalls the retained app as a draft. Extension Details presents impact, blocks unresolved queued Host commands, defaults to retaining data, and delegates explicit archived record purge to the shared S030 service.

Changed paths:

- `packages/ventio_native_client/lib/src/application_manager/local_extension_store.dart`
- `packages/ventio_native_client/lib/src/application_manager/parts/extension_store_models.part.dart`
- `packages/ventio_native_client/lib/src/platform/applications/local_application_service.dart`
- `packages/ventio_native_client/lib/src/application_builder/parts/extension_details.part.dart`
- `packages/ventio_native_client/lib/src/platform/backup/local_workspace_restore_service.dart`
- `packages/ventio_native_client/test/application_manager/stage031_application_removal_test.dart`
- `packages/ventio_native_client/test/application_builder/extension_studio_test.dart`
- `packages/ventio_native_client/test/application_manager/stage022_application_versions_test.dart`
- `docs/verification/STAGE020_LOCAL_RESTORE_ACCEPTANCE.md`

## Focused verification

Commands ran from `packages/ventio_native_client`; transcripts are in `docs/evidence/stage031/2026-11-29/`.

| Command | Exit | Result |
|---|---:|---|
| `/workspace/.tools/flutter/bin/flutter test test/application_manager/stage031_application_removal_test.dart --reporter expanded` | 0 | 2 passed, 0 failed, 0 skipped |
| `/workspace/.tools/flutter/bin/flutter test test/application_builder/extension_studio_test.dart --plain-name 'Removal is blocked by unresolved extension commands' --reporter expanded` | 0 | 1 passed, 0 failed, 0 skipped |
| `/workspace/.tools/flutter/bin/flutter test test/application_manager/stage022_application_versions_test.dart --plain-name 'schema v21 upgrades to current schema without data loss' --reporter expanded` | 0 | 1 passed, 0 failed, 0 skipped |
| `/workspace/.tools/flutter/bin/flutter test test/platform/backup/local_workspace_restore_service_test.dart --reporter expanded` | 0 | 4 passed, 0 failed, 0 skipped; direct S020 schema 24 compatibility regression |
| `/workspace/.tools/flutter/bin/flutter analyze --no-pub` | 0 | No issues found |
| `/workspace/.tools/flutter/bin/dart format --output=none --set-exit-if-changed …` | 0 | 8 files, 0 changed |
| `git diff --check` | 0 | Clean |

Distinct focused tests: 8 passed, 0 failed, 0 skipped (2 S031 store + 1 pending-command UI + 1 migration + 4 S020 restore). One initial UI test attempt failed because the test viewport did not scroll far enough to reach the uninstall control; the fixture viewport was corrected and the final targeted run passed. Assertions were not weakened.

## Windows verification and later obligations

`S031-WINDOWS_VERIFICATION_PENDING`: run the stage SQLite and Extension Studio targeted tests on Windows, including migration/reopen consistency and the pending-command blocker. Exact commands, prerequisites, expected assertions and paths are tracked at [issue #19](https://github.com/abedkilany/Ventio/issues/19). Recheck install-state migration, navigation catalog and retained data under Windows filesystem/database behavior before central closure. S030 owns purge safety; this stage does not add a second deletion policy.

**Checkpoint:** `63bb278fe6453ef20a0a168388091ecd35a8663b` (`feat(stage031): implement safe application uninstall`), pushed to `codex/cloud-implementation-through-s036`.
