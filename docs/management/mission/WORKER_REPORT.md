# Worker report — R004-RECOVERY

- Mission: R004-RECOVERY
- Assigned worker: Cloud 2
- Status: DELIVERED — implementation and test preparation complete; lead review pending
- Work baseline: 089eb1b20b3d0f134e8c72b40a887436672eb170
- Work branch: codex/refactoring-r004-recovery
- Report branch: reports/r004-recovery
- Worker update / local SHA: 2026-12-01T00:41:41+02:00 / `b101d82d2bdb02885ce591c32cc2f340ada41ff2`
- Verification: NOT_RUN

## Units
- C0 authorization/snapshot/journal/restore source map and assertion inventory: complete; details below.
- C1 typed attachment record/snapshot boundary and frozen-facade adapter: complete at `da28cf0`.
- C2 attachment deletion and workspace restore journal recovery collaborators: complete at `da28cf0` and `b101d82`.
- C3 preservation/negative test preparation and exact future selectors: complete; no verification executed.

## Directive acknowledgements
- D-001 — observed at report SHA `9a1b616ccad3fa1d04aea3e2b17246e04665cd37`; 2026-12-01T00:31:17+02:00; ACKNOWLEDGED. Assigned baseline verified; proceeding within exact mission scope.

## Issues and resolutions
- No mission blocker identified. Windows executable restore/process-lock acceptance is outside this worker checkpoint and remains an R006/S020 obligation.

## Activity history
- 2026-12-01T00:31:17+02:00 — Started mission, fetched assigned refs, verified work branch baseline, and began C0 source mapping. No implementation changes yet. Verification NOT_RUN.

## Delivery
- Status: delivered for lead review; not integrated, not runtime-verified, and not accepted.
- Work branch: `codex/refactoring-r004-recovery`; baseline `089eb1b20b3d0f134e8c72b40a887436672eb170`; delivered commit `b101d82d2bdb02885ce591c32cc2f340ada41ff2` (includes checkpoint `da28cf0`).
- Changed paths: `packages/ventio_native_client/lib/src/platform/attachments/local_attachment_record_access.dart`; `local_attachment_exceptions.dart`; `local_record_deletion_recovery.dart`; `local_record_attachment_service.dart`; `packages/ventio_native_client/lib/src/platform/backup/local_workspace_backup_service.dart`; `local_workspace_restore_contracts.dart`; `local_workspace_restore_recovery.dart`; `local_workspace_restore_service.dart`; `packages/ventio_native_client/test/platform/attachments/local_record_attachment_service_test.dart`.
- Verification status: NOT_RUN. Future focused selector is recorded above and remains pending owner-authorized acceptance. No merges or main/dashboard changes made.

## Startup update — 2026-12-01T00:31:17+02:00
- Directive observed: D-001, report branch SHA `9a1b616ccad3fa1d04aea3e2b17246e04665cd37`.
- Acknowledgement: ACKNOWLEDGED. Verified assigned work branch points to baseline `089eb1b20b3d0f134e8c72b40a887436672eb170`; proceeding on mission scope.
- Current unit: C0 source map and contract tracing. Worktree: `/workspace/Ventio-r004-work`; report changes isolated in `/workspace/Ventio-r004-report`.
- Verification: NOT_RUN. No tests, analyzers, format checks, builds, verification scripts, or Actions executed.
- Status at startup: implementation not yet changed or pushed; acknowledgement published at report commit `301f97ad59882a711d580210dc92fc8fa52933c2`.


## C0 source map — completed 2026-12-01T00:35:47+02:00
- D-001 rechecked from remote report SHA `301f97ad59882a711d580210dc92fc8fa52933c2`; ACKNOWLEDGED remains effective. D-001 requires the exact mission, baseline, checkpoints, and prohibits verification and merge.
- Record authorization chain: `LocalRecordAttachmentService.open/openDefault` requires authenticated owner; `LocalStoreAttachmentRecordAccess.authorize` maps read/export to `platform.records.read`, upload/remove to `platform.records.update`, delete/cleanup to `platform.records.delete`, checks workspace+owner identity, then asks the frozen store permission gate. Each record action calls authenticated owner -> permission -> current `getRecord(moduleId, docTypeName, recordId, RecordScope)` and rejects absent, Host-revision, pending-command, non-`LOCAL_ONLY`, or identity-mismatched snapshots. Source: `lib/src/platform/attachments/local_record_attachment_service.dart`, frozen implementation in `lib/src/application_manager/local_extension_store.dart`.
- Delete/recovery chain: attachment `prepareRecordDeletion` writes an idempotent intent to `attachment_record_cleanup` in the separate attachments DB before `deleteLocalRecord` performs its soft-delete transaction in the workspace DB. On record error the intent remains. On successful delete, remove scoped metadata/managed bytes then complete the journal. Startup recovery selects pending intents scoped to authenticated workspace+owner; `hasActiveLocalRecordForAttachments` decides cancel (active parent) vs remove bytes/metadata then complete (deleted parent). No atomicity across DBs is claimed.
- Snapshot chain: backup `create(records, attachments, ...)` invokes workspace `withBackupSnapshotLock` first (store open check and `platform.extensions.read` permission before callback, shared workspace path queue, file callback, no new DB transaction), then attachment `withBackupSnapshotLock` (same-root attachment write queue). Inside callback it snapshots and validates both DBs and referenced attachment bytes, strips owner credentials, validates hashes/manifests/packages, then publishes staged backup by rename. Preserve lock nesting and all failure cleanup.
- Restore chain: caller preflights backup; startup restore holds `.ventio-workspace.lock` before `recoverInterrupted`, then preflights again, stages and verifies both DBs/attachment bytes, journals prior paths and rollback digests, replaces files, verifies live data and writes commit marker; failures recover from journal, and lock is released in `finally`. Startup recovery occurs before opening DBs. `workspaceLockAlreadyHeld` prevents acquiring the process lock twice. Existing startup wiring is outside assignment and remains unchanged.
- Preserved assertions/selectors (all NOT_RUN): attachment service live-owner/signout authorization; durable deletion; failed SQLite deletion retains intent and active attachment bytes; recovery cancels intent for active parent and deletes after parent deletion; startup retry UI; attachment store AC01–AC06, interrupted write AC04 at `staged/published/metadataInserted`, scoped cascade, path/name/content/quota/hash/destination protections; backup locked dual-snapshot, checksum/manifest/path/credential/package/attachment checks and cancellation; restore preflight, workspace lock, interruption rollback/committed cleanup, rollback digest/path safety, Windows space/lock behavior and owner reauthentication. Existing selector paths: `test/platform/attachments/local_attachment_store_test.dart`, `local_record_attachment_service_test.dart`, `test/platform/backup/local_workspace_backup_service_test.dart`, `local_workspace_restore_service_test.dart`, plus startup wiring in `lib/main.dart`.
- C0 identified no required shared contract/facade change. C1 begins with internal typed adapters confined to allowed attachment/backup paths; tests remain preserved and unexecuted.

## Activity history
- 2026-12-01T00:35:47+02:00 — Completed C0 source mapping. Re-read remote D-001 at SHA `301f97ad59882a711d580210dc92fc8fa52933c2`; proceeding to C1. C0 was read-only. Verification NOT_RUN.

## C1/C2 checkpoint — 2026-12-01T00:38:03+02:00
- Re-read remote D-001 and DECISION_LOG.md at report SHA `4cbb3bbe2093ce63e19f2e2781781e7d7ca507fd`; no new directive. D-001 remains ACKNOWLEDGED.
- Implementation checkpoint `da28cf0` pushed to `codex/refactoring-r004-recovery` from exact assigned baseline. Added typed `LocalAttachmentRecordAccess` and `LocalStoreAttachmentRecordAccess` adapter for owner/permission/current-record/delete/active-record/workspace-snapshot operations; backup still takes workspace snapshot lock before attachment snapshot lock. No LocalExtensionStore facade edits.
- Isolated separately committed record/attachment delete intent and recovery transitions in `LocalRecordDeletionRecovery`; preserved `AttachmentCleanupPendingException` at its old service import path by forwarding export. Added a negative scope assertion to the existing service test. Existing assertions unchanged.
- Changed paths: `lib/src/platform/attachments/local_attachment_record_access.dart`, `local_attachment_exceptions.dart`, `local_record_deletion_recovery.dart`, `local_record_attachment_service.dart`; `lib/src/platform/backup/local_workspace_backup_service.dart`; `test/platform/attachments/local_record_attachment_service_test.dart`.
- Verification NOT_RUN. No tests, analyzers, verification format checks, builds, verification scripts or Actions executed. Next: isolate restore journal recovery internals and add/update preservation coverage as needed.

## Activity history
- 2026-12-01T00:38:03+02:00 — C1 typed adapter and attachment delete recovery checkpoint pushed at `da28cf0`; re-read D-001 at report SHA `4cbb3bbe2093ce63e19f2e2781781e7d7ca507fd`; proceeding to workspace restore recovery internals. Verification NOT_RUN.

## C2/C3 checkpoint — 2026-12-01T00:41:01+02:00
- Re-read remote D-001 and DECISION_LOG.md at report SHA `af8bb005aabea72584288c4e74377d6ae1383ceb`; no new directive. D-001 remains ACKNOWLEDGED.
- Workspace restore journal recovery checkpoint `b101d82d2bdb02885ce591c32cc2f340ada41ff2` pushed to `codex/refactoring-r004-recovery`. Moved interrupted journal rollback/committed cleanup and its shared filesystem integrity helpers into `LocalWorkspaceRestoreRecovery`; `LocalWorkspaceRestoreService.recoverInterrupted`, restore/constructor options and old exception/probe import names remain forwarded through `local_workspace_restore_service.dart`. Lock acquisition, restore sequence, journal layout, marker handling, file replacement/rollback order and error codes/messages were copied without intended behavior change.
- Changed paths for this checkpoint: `lib/src/platform/backup/local_workspace_restore_contracts.dart`, `local_workspace_restore_recovery.dart`, `local_workspace_restore_service.dart`.
- C3 preservation mapping: attachment test `record access rejects a snapshot outside its current scope` is new negative coverage. Retain existing attachment `AC01`–`AC06`, interrupted write points `staged`, `published`, `metadataInserted`, record deletion journal active/deleted-parent outcomes, attachment authorization, content/path/quota/SHA checks; retain backup `backs up active writes as a verified package, record and attachment snapshot`; retain restore `round-trips packages, records, attachments, pending markers and owner setup`, `preflight rejects tampering, incompatible schema, unsafe and inaccessible paths`, and interrupted restore/rollback tests. No existing assertions were removed or weakened.
- Future focused selector (from `packages/ventio_native_client`; NOT_RUN): `flutter test --no-pub --reporter expanded test/platform/attachments/local_attachment_store_test.dart test/platform/attachments/local_record_attachment_service_test.dart test/platform/backup/local_workspace_backup_service_test.dart test/platform/backup/local_workspace_restore_service_test.dart`.
- Outstanding: no Windows restore executable/process-lock acceptance claim; S020 real Windows executable restore and lock check remain open for R006. All verification remains NOT_RUN pending owner-authorized batch. No test, analyzer, verification formatter, build, script or Actions execution occurred. No current blocker identified.

## Activity history
- 2026-12-01T00:41:01+02:00 — C2 workspace journal recovery checkpoint pushed at `b101d82d2bdb02885ce591c32cc2f340ada41ff2`; re-read D-001 at report SHA `af8bb005aabea72584288c4e74377d6ae1383ceb`; C3 coverage mapping and exact future selector recorded. Verification NOT_RUN.


## Final delivery — 2026-12-01T00:41:41+02:00
- Remote D-001 re-read and unchanged at report SHA `9bd845bc5608a9e8d314ed443bdb5d5635f6b7e2`; acknowledgement remains ACKNOWLEDGED.
- Implementation branch delivered at `b101d82d2bdb02885ce591c32cc2f340ada41ff2`; report-only delivery update is being published independently. Implementation code is pushed; it is not merged/integrated or verified.
- C0–C3 assignment items are complete within allowed paths. Verification NOT_RUN, as required. No blocker; S020/Windows runtime acceptance and broader R006 acceptance remain outstanding.
