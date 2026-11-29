# Stage 029 — Update Rollback

**Status:** `IMPLEMENTED_WINDOWS_PENDING` — safe rollback and fail-closed SQLite recovery focused tests passed on Linux. This is branch-level evidence, not central `AUTO-VERIFIED` status.
**Roadmap contract:** S029, reference 116, Essential / Local; prerequisites S020, S022 and S028.

## Stable assertions

| Assertion | Result | Evidence |
|---|---|---|
| S029-AC01: Rollback restores the previous release plus compatible schema and data. | PASS | The reversible fixture restores v0.1.0 package metadata, original DocType schema, original record values, disabled pre-update state, and consumes the recovery point in a single transaction. |
| S029-AC02: Loss window is shown and unsafe rollback is refused without changing current state. | PASS | Preview reports the recovery point and detects changed post-update records. Rollback returns `POST_UPDATE_CHANGES_REQUIRE_BACKUP`; current v0.2.0 and new records remain intact. UI shows the point timestamp and blocks restore while later state differs. |
| S029-AC03: Missing, corrupt or incompatible recovery state fails closed. | PASS | Missing point, invalid digest and mismatched installed version are rejected before data mutation. Dependency compatibility with prior release is rechecked inside the rollback transaction. |
| S029-AC04: Interrupted rollback is atomic and recoverable. | PASS | Injected SQLite trigger aborts restoration; current v0.2.0 state and recovery point remain. Removing the trigger permits a successful retry. |
| S029-AC05: Writes since update are not silently discarded. | PASS | Any difference in package data, records, schemas, migration history or numbering counters from the verified post-update baseline blocks rollback, preserving those writes. Recovery requires a verified workspace backup and explicit reconciliation/restore workflow. |

## Implementation

S028 recovery points now also retain a checksummed snapshot of the exact post-update state. S029 compares current state with that baseline, ignoring only runtime state and update timestamp; changes to extension content, schemas, records, migration history or numbering state are blockers. Rollback requires the caller to identify the recovery point, verifies its checksum and module/version identity, rechecks prior dependency compatibility, then restores extension metadata, DocTypes, records, migration history and numbering counters in one SQLite transaction. It consumes that recovery point on success.

Extension details display rollback point versions/time and whether the loss window is safe. The confirmation dialog names the old/new release, included data/schema restore and time range. If later state exists or no verified baseline exists, the action is disabled and the backup/recovery route is explained; no overwrite is offered.

Changed paths:

- `packages/ventio_native_client/lib/src/application_manager/local_extension_store.dart`
- `packages/ventio_native_client/lib/src/platform/applications/local_application_service.dart`
- `packages/ventio_native_client/lib/src/application_builder/parts/extension_details.part.dart`
- `packages/ventio_native_client/test/application_manager/stage029_update_rollback_test.dart`

## Focused verification

Commands ran from `packages/ventio_native_client`; exact transcripts are in `docs/evidence/stage029/2026-11-29/`.

| Command | Exit | Result |
|---|---:|---|
| `/workspace/.tools/flutter/bin/flutter test test/application_manager/stage029_update_rollback_test.dart --reporter expanded` | 0 | 5 passed, 0 failed, 0 skipped, including extension-details widget flow |
| `/workspace/.tools/flutter/bin/flutter test test/application_manager/stage028_application_updates_test.dart --reporter expanded` | 0 | 4 passed, 0 failed, 0 skipped; direct regression for finalized recovery baseline |
| `/workspace/.tools/flutter/bin/flutter analyze --no-pub` | 0 | No issues found |
| `/workspace/.tools/flutter/bin/dart format --output=none --set-exit-if-changed lib/src/application_manager/local_extension_store.dart lib/src/platform/applications/local_application_service.dart lib/src/application_builder/parts/extension_details.part.dart test/application_manager/stage029_update_rollback_test.dart` | 0 | 4 files, 0 changed |
| `git diff --check` | 0 | Clean |

Distinct focused tests: 9 passed, 0 failed, 0 skipped (5 S029, 4 direct S028). An initial test tried to read a restored record while the intentionally restored pre-update extension was disabled; the fixture now confirms disabled state and reactivates it before using the normal active-only record API. No acceptance was weakened. No broad suite or Release build was run.

## Windows verification and later obligations

- `S029-WINDOWS_VERIFICATION_PENDING`: Windows x64 execution of `flutter test test/application_manager/stage029_update_rollback_test.dart --reporter expanded` is tracked at [issue #17](https://github.com/abedkilany/Ventio/issues/17); this command includes the SQLite and extension-details confirmation acceptance.
- S030/S031 must share this rollback/data-retention behavior without purging update recovery history prematurely. S019/S020 backup must preserve recovery data and baseline integrity. Windows process, SQLite and UI behavior remain pending.

**Checkpoint:** `8991197b9eae8f8f7c999313cf936ae359e696b3` (`feat(stage029): add safe local update rollback`), pushed to `codex/cloud-implementation-through-s036`.
