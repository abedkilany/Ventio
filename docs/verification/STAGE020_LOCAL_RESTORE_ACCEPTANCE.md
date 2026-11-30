# Stage 020 — Local Restore Acceptance

**Status:** `IMPLEMENTED_WINDOWS_PENDING`
**Roadmap contract:** S020, reference 87, Essential / Local; prerequisite S019.
**Focused evidence:** `docs/evidence/stage020/2026-11-29/`.

## Stable assertions

- `S020-AC01`: restoring a verified backup replaces both local databases and attachment files with equivalent installed packages, records, schemas and attachment bytes.
- `S020-AC02`: preflight checks backup format and checksum, every listed file hash, database integrity and foreign keys, package snapshots, attachment metadata/bytes, exact supported schema, safe paths and estimated staging space.
- `S020-AC03`: corrupt, incompatible, unsafe or inaccessible backups fail before live workspace replacement; the existing target database digest remains unchanged.
- `S020-AC04`: restore runs before workspace stores open. The app holds an exclusive workspace process lock; the operation stages and verifies both data sets and clears stale SQLite sidecars before replacement.
- `S020-AC05`: a durable restore journal and retained rollback copy preserve the previous workspace until replacement verification. Startup recovery restores the previous files after an interrupted replacement; a durable commit marker distinguishes verified completion.
- `S020-AC06`: local owner verifiers are absent from S019 backups. The restored-workspace gate requires a new owner display name, username and password, reusing the workspace and owner IDs.
- `S020-AC07`: pending Host markers are restored unchanged, the existing Host queue file is untouched, normal restore startup uses the standalone in-memory queue, and restore cannot be combined with `--host-setup`.

## Implementation

`LocalWorkspaceRestoreService` verifies the S019 manifest before touching the target, checks supported local schema versions 22 through 24 and computes a conservative staging requirement from the backup and current local workspace files. It copies the extension DB and attachment tree into a same-volume staging folder, validates both SQLite databases, and checks that attachment rows and blob files agree. On Windows, `GetDiskFreeSpaceEx` must report enough caller-available bytes for the staged backup, existing workspace rollback copy and safety margin; other platforms rely on write failures being detected before replacement. The old databases and attachment tree are copied to rollback storage before the journal is flushed. The staged extension DB, its WAL/SHM/journal sidecars, and the full attachment tree are then replaced under the exclusive lock. Any pre-commit error rolls back; startup calls `recoverInterrupted` before opening the workspace databases.

The standalone home offers restore preflight and displays the Windows startup command after verification. The app accepts `--restore-local-backup <folder>` at startup. The command must run after all Ventio windows close. After restore, the normal local owner gate presents a credential reconfiguration form; it inserts the new verifier against the original workspace/owner IDs. Restore never opens the durable Host command queue. The Host queue and OS credential-store data are outside the backup/restore payload.

## Verification results

| Command (from `packages/ventio_native_client`) | Exit | Result |
|---|---:|---|
| `/workspace/.tools/flutter/bin/flutter test test/platform/backup/local_workspace_restore_service_test.dart --reporter expanded` | 0 | 4 passed, 0 failed, 0 skipped: package/record/attachment/pending-marker round trip, owner reconfiguration and login, invalid/tampered/incompatible/unsafe/inaccessible backup rejection, insufficient-space rejection, no live-target change on invalid backup, and interrupted-restore rollback. |
| `/workspace/.tools/flutter/bin/flutter analyze --no-pub` | 0 | No issues found. |
| `/workspace/.tools/dart-sdk/bin/dart format --output=none --set-exit-if-changed lib/main.dart lib/src/platform/backup/local_workspace_restore_service.dart lib/src/application_manager/local_extension_store.dart lib/src/platform/workspaces/local_workspace_service.dart lib/src/platform/onboarding/local_workspace_gate_page.dart lib/src/platform/applications/local_application_service.dart lib/src/application_builder/parts/studio_shell.part.dart test/platform/backup/local_workspace_restore_service_test.dart` | 0 | 8 files, 0 changes. |
| `git diff --check` | 0 | Clean. |

**Distinct S020 focused tests:** 4 passed, 0 failed, 0 skipped. Exact test, analyzer and formatter transcripts are in `docs/evidence/stage020/2026-11-29/`.

A prior development test attempt failed while its fixture reopened a local store without restoring the authenticated session; the fixture now keeps the authenticated source handle open, and the final complete command above passes. An earlier widget-test iteration used `pumpAndSettle` while the progress indicator remained active and was stopped; the final widget test uses the app's deterministic pump pattern and passes. An incidental analyzer invocation from the repository root (instead of the Native Client package) exited 1 with unresolved sibling-package imports; the applicable package-root analyzer command above exits 0. None of these development attempts are counted in the S020 focused result.

All data was disposable. No S010/S014 tests, comprehensive regression suites, or Windows Release builds were run.

## Windows verification

`S020-WINDOWS_VERIFICATION_PENDING`: Windows x64 execution is required for `GetDiskFreeSpaceEx`, `RandomAccessFile` lock semantics, same-volume replacement and rollback behavior, startup argument handling, and filesystem rename behavior. The packaged executable is `ventio_native_client.exe`. The exact Windows automated commands, startup smoke prerequisites and assertions are tracked at [issue #13](https://github.com/abedkilany/Ventio/issues/13), against checkpoint `0f6ba2c4b6eee92d983d149aa35f852ccbb648b4`.

## S028 compatibility regression

S028 raised the current extensions database schema to 23; S031 raises it to 24. This directly affected S020 restore-compatibility check was rerun on 2026-11-29 with `flutter test test/platform/backup/local_workspace_restore_service_test.dart --reporter expanded` from `packages/ventio_native_client`: exit 0, 4 passed, 0 failed, 0 skipped. Transcript: `docs/evidence/stage028/2026-11-29/stage020-regression.log`. The restore preflight accepts schema 22 historical backups and schemas 23–25 current workspaces. This focused regression does not rerun unrelated S020 criteria; Windows checks at issue #13 remain pending.

## Later obligations

- After S045, re-open a restored database and verify effective user permissions, owner reauthentication and preserved Host markers before central closure.
- S028/S029 must retain update rollback journal safety and immutable package/version identity.
- S030/S031 must retain application records, migration history, attachments and backup files under their approved protection/removal rules.
- Restore handles only the two local workspace data roots. It intentionally leaves diagnostics, durable Host queue files, Host credentials and other app-support state untouched.

S033 raised the SQLite schema to v25 for independent customization overlays. The S020 restore test was rerun directly on 2026-11-29 and passed 4/4 with v25 workspace fixtures; transcript is in `docs/evidence/stage033/2026-11-29/focused-results.txt`.
