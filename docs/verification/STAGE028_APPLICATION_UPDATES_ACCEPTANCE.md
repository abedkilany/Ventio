# Stage 028 — Application Updates

**Status:** `IMPLEMENTED_WINDOWS_PENDING` — SQLite update preflight, durable recovery point, schema/data migration and atomic activation focused tests passed on Linux. This is branch-level evidence, not central `AUTO-VERIFIED` status.
**Roadmap contract:** S028, reference 80, Essential / Local; prerequisites S017, S019, S020, S022, S023, S024, S025 and S027.

## Stable assertions

| Assertion | Result | Evidence |
|---|---|---|
| S028-AC01: Update preflight stages version 2 and reports dependency, compatibility and schema migration impact before mutation. | PASS | `previewLocalPackageUpdate` validates package digest/platform compatibility, installed version, dependency graph and dependents, DocType removal, migration path/history and disabled dependency requirements. Preview test confirms populated records are unchanged. |
| S028-AC02: A valid populated v1→v2 update migrates the record and activates the candidate atomically. | PASS | SQLite test updates `Asset.name` to `Asset.title`, preserves record identity/value, and checks active v2 state. |
| S028-AC03: Update retains a durable recovery point. | PASS | Recovery snapshot captures installed bundle metadata, DocTypes, records, migration history and numbering counters; SHA-256 and module/version identity validated after closing/reopening the SQLite database. Repeated identical package does not create another checkpoint. |
| S028-AC04: Migration or activation failure preserves v1 and existing records and leaves no recovery point. | PASS | Injected migration trigger and activation trigger fail inside transaction; tests check v1 metadata, disabled state/record values and absence of recovery point. |
| S028-AC05: Incompatible, tampered, missing-dependency or unsafe downgrade/repeated-version input is blocked. | PASS | Preflight/package tests assert checksum mismatch, unavailable dependency, version conflict and unsupported migration rejection. No silent downgrade path is accepted. |

## Implementation

The local extensions schema is now v23 with `local_extension_update_recovery_points`. Installation of an update validates preconditions, stores and hashes the recovery snapshot, updates package identity/state, applies supported migrations and commits within the same SQLite write transaction. A failed migration/activation rolls back both the snapshot and package/data changes. New installation behavior remains draft-only. The Studio update review now displays installed version, migration impact and blockers before enabling installation. S020 restore preflight accepts historical schema 22 and current schema 23; its focused regression is recorded in the S020 acceptance report.

Changed implementation/test paths:

- `packages/ventio_native_client/lib/src/application_manager/local_extension_store.dart`
- `packages/ventio_native_client/lib/src/platform/applications/local_application_service.dart`
- `packages/ventio_native_client/lib/src/application_builder/parts/studio_shell.part.dart`
- `packages/ventio_native_client/lib/src/platform/backup/local_workspace_restore_service.dart`
- `packages/ventio_native_client/test/application_manager/stage028_application_updates_test.dart`

## Focused verification

Commands ran from `packages/ventio_native_client` on Flutter 3.44.1 / Dart 3.12.1. Full transcripts are under `docs/evidence/stage028/2026-11-29/`.

| Command | Exit | Result |
|---|---:|---|
| `/workspace/.tools/flutter/bin/flutter test test/application_manager/stage028_application_updates_test.dart --reporter expanded` | 0 | 4 passed, 0 failed, 0 skipped |
| `/workspace/.tools/flutter/bin/flutter test test/application_manager/stage025_application_installation_test.dart --reporter expanded` | 0 | 4 passed, 0 failed, 0 skipped; direct install regression |
| `/workspace/.tools/flutter/bin/flutter test test/platform/backup/local_workspace_restore_service_test.dart --reporter expanded` | 0 | 4 passed, 0 failed, 0 skipped; direct schema/restore regression |
| `/workspace/.tools/flutter/bin/flutter analyze --no-pub` | 0 | No issues found |
| `/workspace/.tools/flutter/bin/dart format --output=none --set-exit-if-changed lib/src/application_manager/local_extension_store.dart lib/src/platform/applications/local_application_service.dart lib/src/application_builder/parts/studio_shell.part.dart lib/src/platform/backup/local_workspace_restore_service.dart test/application_manager/stage028_application_updates_test.dart` | 0 | 5 files, 0 changed |
| `git diff --check` | 0 | Clean |

Distinct focused test total for this stage and direct regressions: 12 passed, 0 failed, 0 skipped. Repeated executions during development are not included in this total. An initial activation-injection test left its SQLite trigger active before the post-failure record read; the fixture now drops the trigger after verifying rollback. No assertion was weakened.

## Windows verification and later obligations

- `S028-WINDOWS_VERIFICATION_PENDING`: execute the stage-specific SQLite update test on Windows x64. The exact command, prerequisites, source/test paths, expected assertions and checkpoint SHA are tracked at [issue #16](https://github.com/abedkilany/Ventio/issues/16).
- No Windows Release build, comprehensive regression run, manual acceptance or central closure was performed.
- S029 must consume these durable recovery points and prove safe rollback with verified snapshot/migration compatibility; S030/S031 retain extension records and recovery/package history on removal; S019/S020 retain the recovery table through backup/restore.

**Checkpoint:** `7eba78e1d1804b9832e71b9ec2649d4c975258ff` (`feat(stage028): implement safe local application updates`), pushed to `codex/cloud-implementation-through-s036`.
