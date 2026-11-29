# Stage 030 — Data Protection on Removal

**Status:** `IMPLEMENTED_WINDOWS_PENDING` — focused SQLite/attachment/backup checks passed on Linux. This is branch-level evidence, not central `AUTO-VERIFIED` status.
**Roadmap contract:** S030, reference 118, Essential / Local; prerequisites S015, S023, S025 and S029.

## Stable assertions

| Assertion | Result | Evidence |
|---|---|---|
| S030-AC01: Removal impact accurately previews local records, schema history, releases, recovery points and dependents. | PASS | `previewExtensionRemoval` reads the application and related SQLite state; the service adds attachment count from the authenticated local attachment store. Tests assert record and attachment counts and dependent module IDs. |
| S030-AC02: Disable/removal retains business data by default. | PASS | Disable only changes application state; record remains present in the impact preview. Existing `remove` still rejects applications with records. |
| S030-AC03: Purge is separate, explicitly confirmed and blocked while dependencies or attachments remain. | PASS | Purge requires explicit `confirmed: true`, a disabled application, no dependents and zero attached files. Dependency and attachment blockers are tested. |
| S030-AC04: Purge failure preserves current business records. | PASS | Service creates a complete local workspace archive, verifies the manifest and restore preflight, then purges records in one SQLite transaction. Injected delete trigger aborts the transaction and test confirms original records remain; retry succeeds. |
| S030-AC05: Attachments remain protected and are included in recovery archives. | PASS | Test attaches bytes, confirms attachment impact and purge blocker, creates a backup and verifies it with the restore preflight. Direct S020 restore regression passes the package/record/attachment round trip. Attachment deletion remains a separate record-scoped operation. |

## Implementation

`LocalExtensionRemovalImpact` provides one shared data/dependency summary. `LocalApplicationService` adds authenticated attachment counts and an explicit purge operation. Purge is denied until the application is disabled, dependents are removed, attached files are handled separately, and the caller confirms. A full workspace backup is created before mutation and its restore preflight verifies it. The actual record delete checks the reviewed count again, rejects stale impact, blocks dependents and runs transactionally. It preserves application definitions, package/version/recovery metadata and schema history; it removes only business records after authorization. Failure leaves SQLite records untouched and the already verified archive available.

Changed paths:

- `packages/ventio_native_client/lib/src/application_manager/local_extension_store.dart`
- `packages/ventio_native_client/lib/src/platform/applications/local_application_service.dart`
- `packages/ventio_native_client/lib/src/platform/attachments/local_record_attachment_service.dart`
- `packages/ventio_native_client/lib/src/platform/attachments/local_attachment_store.dart`
- `packages/ventio_native_client/test/application_manager/stage030_removal_data_protection_test.dart`

## Focused verification

Commands ran from `packages/ventio_native_client`; transcripts are in `docs/evidence/stage030/2026-11-29/`.

| Command | Exit | Result |
|---|---:|---|
| `/workspace/.tools/flutter/bin/flutter test test/application_manager/stage030_removal_data_protection_test.dart --reporter expanded` | 0 | 3 passed, 0 failed, 0 skipped |
| `/workspace/.tools/flutter/bin/flutter test test/platform/backup/local_workspace_restore_service_test.dart --reporter expanded` | 0 | 4 passed, 0 failed, 0 skipped; direct archive attachment/restore regression |
| `/workspace/.tools/flutter/bin/flutter analyze --no-pub` | 0 | No issues found |
| `/workspace/.tools/flutter/bin/dart format --output=none --set-exit-if-changed lib/src/application_manager/local_extension_store.dart lib/src/platform/applications/local_application_service.dart lib/src/platform/attachments/local_record_attachment_service.dart lib/src/platform/attachments/local_attachment_store.dart test/application_manager/stage030_removal_data_protection_test.dart` | 0 | 5 files, 0 changed |
| `git diff --check` | 0 | Clean |

Distinct focused tests: 7 passed, 0 failed, 0 skipped. A first fixture placed its archive destination inside the SQLite data root and was rejected by the existing backup path guard; fixtures now use isolated sibling roots. No path safety or backup assertions were relaxed. No broad regression suite or Release build was run.

## Windows verification and later obligations

- `S030-WINDOWS_VERIFICATION_PENDING`: targeted Windows commands, prerequisites, source/test paths and expected results are tracked at [issue #18](https://github.com/abedkilany/Ventio/issues/18).
- S031 owns the lifecycle UI that calls this policy; it must not implement another purge path. Attachment removal stays record-scoped. S019/S020 backup/restore retain archives; S031 must preserve reinstall data and pending-command safety.

**Checkpoint:** `1ff2282231073475cda6965ed53f1aae79af722d` (`feat(stage030): protect local data on removal`), pushed to `codex/cloud-implementation-through-s036`.
