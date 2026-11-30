# Stage 019 — Local Backup Acceptance

**Status:** `IMPLEMENTED_WINDOWS_PENDING`
**Roadmap contract:** S019, reference 86, Essential / Local; prerequisites S003, S015, S017, S018 and S025.
**Focused evidence:** `docs/evidence/stage019/2026-11-29/`.

## Stable assertions

- `S019-AC01`: backup creates per-database SQLite snapshots under a new staged destination and publishes the directory only after all files, packages and hashes verify.
- `S019-AC02`: backup includes installed declarative package snapshots, local records, both local databases, attachment metadata and every referenced attachment byte with SHA-256 hashes.
- `S019-AC03`: snapshots exclude the local owner password verifier; the versioned manifest explicitly states that owner reauthentication is required after restore.
- `S019-AC04`: backup holds the application write queue and attachment mutation queue during snapshotting; concurrent application writes and attachment uploads wait until the backup is complete.
- `S019-AC05`: a corrupt file/manifest, missing attachment bytes, invalid package metadata, inaccessible/unsafe destination, cancellation or failed write cannot be reported as a completed backup; failed partial output is removed.
- `S019-AC06`: backups are local-only. They exclude the durable Host command queue, secure credential-store material and network services.

## Baseline audit and implementation

No standalone workspace backup service existed; the existing backup/recovery page is Host-specific and remains untouched. The new `LocalWorkspaceBackupService` snapshots `ventio_extensions.sqlite3` and `ventio_attachments/attachments.sqlite3` with SQLite `VACUUM INTO`, runs `integrity_check` and `foreign_key_check` against each snapshot, copies only metadata-referenced attachment blobs, validates installed package manifests and records file/package SHA-256 values in a version-1 manifest with a separate manifest checksum. It stages in a hidden sibling directory, re-verifies before atomic directory rename, and removes staging output on all failures. A destination must be an existing non-link folder outside Ventio application data.

The backup acquires the same per-database write queues as local application writes and attachment mutations, documenting and enforcing a short maintenance lock while the app stays open. Owner credentials are removed from the snapshot copy only; the live workspace stays unchanged. The standalone workspace home now offers a local backup action with a destination path prompt and a verified result summary.

The checksums detect uncoordinated content changes but are not digital signatures or proof of author identity. The durable Host command queue and secrets in the OS credential store are excluded. Because owner password verifiers are excluded, S020 restore must require explicit credential reconfiguration.

## Verification results

| Command (from `packages/ventio_native_client`) | Exit | Result |
|---|---:|---|
| `/workspace/.tools/flutter/bin/flutter test test/platform/backup/local_workspace_backup_service_test.dart --reporter expanded` | 0 | 2 passed, 0 failed, 0 skipped; two installed packages/records/attachment, concurrent application and attachment writes blocked through snapshot, live database unchanged, credential verifier excluded, tamper detection, cancellation, disk-write failure and inaccessible destination. |
| `/workspace/.tools/flutter/bin/flutter test test/platform/attachments/local_attachment_store_test.dart --reporter expanded` | 0 | 16 passed, 0 failed, 0 skipped; direct regression for mutation serialization, attachment durability, authorization, quotas, rollback, recovery and verification. |
| `/workspace/.tools/flutter/bin/flutter test test/platform/attachments/local_record_attachment_service_test.dart --reporter expanded` | 0 | 6 passed, 0 failed, 0 skipped; ownership, cleanup-intent and record detail regressions. |
| `/workspace/.tools/flutter/bin/flutter analyze --no-pub` | 0 | No issues found. |
| `/workspace/.tools/dart-sdk/bin/dart format --output=none --set-exit-if-changed lib/src/platform/attachments/local_attachment_store.dart lib/src/platform/attachments/local_record_attachment_service.dart lib/src/application_manager/local_extension_store.dart lib/src/platform/backup/local_workspace_backup_service.dart lib/src/platform/applications/local_application_service.dart lib/src/application_builder/extension_studio_page.dart lib/src/application_builder/parts/studio_shell.part.dart test/platform/backup/local_workspace_backup_service_test.dart` | 0 | 8 files, 0 changes. |
| `git diff --check` | 0 | Clean. |

**Distinct S019 focused tests:** 2 passed, 0 failed, 0 skipped. The 22 attachment regression tests ran once and are tracked separately. Exact transcripts are in `docs/evidence/stage019/2026-11-29/`.

All files and SQLite databases were disposable. The disk failure was injected at the backup write boundary; the test confirms staging cleanup. No S010/S014 feature tests, comprehensive suites or Release builds were run.

## Windows verification

`S019-WINDOWS_VERIFICATION_PENDING`: run on Windows x64 with Flutter 3.44.1 stable and Dart 3.12.1, from `packages/ventio_native_client`, with dependencies resolved and disposable SQLite/attachment data:

- `flutter test test/platform/backup/local_workspace_backup_service_test.dart --reporter expanded`
- `flutter test test/platform/attachments/local_attachment_store_test.dart --reporter expanded`
- `flutter test test/platform/attachments/local_record_attachment_service_test.dart --reporter expanded`
- `flutter analyze --no-pub`
- `dart format --output=none --set-exit-if-changed lib/src/platform/attachments/local_attachment_store.dart lib/src/platform/attachments/local_record_attachment_service.dart lib/src/application_manager/local_extension_store.dart lib/src/platform/backup/local_workspace_backup_service.dart lib/src/platform/applications/local_application_service.dart lib/src/application_builder/extension_studio_page.dart lib/src/application_builder/parts/studio_shell.part.dart test/platform/backup/local_workspace_backup_service_test.dart`

Expected: 24 tests pass, 0 fail, 0 skip across the three test files (2 S019 tests plus 22 directly affected regressions); analyzer and formatter pass. Windows execution is tracked at [issue #12](https://github.com/abedkilany/Ventio/issues/12), which identifies checkpoint `9bdc23e361e5e6869b0c19bdd8048df4b34e8bb3`, source/test paths and exact commands.

## Later obligations

- S020 must preflight and restore both databases and attachment files, preserve the source state on failure, and require owner credential reconfiguration.
- S030/S031 removal must account for package snapshots and attachments retained in backups.
- This format intentionally does not preserve the Host command queue; S020 must keep Host-pending markers out of local replay/transmission.
