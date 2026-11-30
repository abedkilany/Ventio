# Stage 015 — Files and attachments

Status: **AUTO-VERIFIED** on the integrated Windows branch. All seven acceptance assertions pass. The verified implementation checkpoint `99f47462998cba99a4b1bb973b821cad2eb6a338` was pushed normally; local and remote branch heads matched after the push, and `origin/main` remained `10479eb7b017b91b0952b43dc7a95bd1031457ee`.

Roadmap reference 13, Essential, LOCAL. Prerequisites S003 and S004 are AUTO-VERIFIED. Authoritative specification: `VENTIO_ROADMAP.md`, Stage 015.

## Acceptance assertions

| ID | Result | Evidence |
| --- | --- | --- |
| S015-AC01 | PASS | Real SQLite persistence/reopen, exact bytes, SHA-256 and scope: `lead-windows-attachment-tests-final-3.log`; the authoritative worker suite also covered metadata and reopen at commit `1790de1499f5988a1f253c921b8dcba30631700c`. |
| S015-AC02 | PASS | Traversal/reserved names, MIME/content mismatch, executable bytes, per-file and total quotas and concurrent quota: `lead-windows-attachment-tests-final-3.log`. |
| S015-AC03 | PASS | Low-level deny policy for every action, cross-scope isolation, and owner-session invalidation after sign-out: `lead-windows-attachment-tests-final-3.log`. Future role-specific regressions remain an S042 obligation. |
| S015-AC04 | PASS | Interrupted writes at all storage points, actual SQLite abort, reconciliation, active-record preservation, deleted-record cleanup and retry: `lead-windows-attachment-tests-final-3.log`. |
| S015-AC05 | PASS | Missing, truncated, expanded and modified bytes return integrity errors: `lead-windows-attachment-tests-final-3.log`. |
| S015-AC06 | PASS | Scoped individual removal, record deletion journal, ambiguous SQLite delete failure, restart recovery and startup retry UI: `lead-windows-attachment-tests-final-3.log`; actual Windows UI deletion removes managed bytes: `lead-windows-native-attachments-5.log`. |
| S015-AC07 | PASS | Explicit export, safe selected destination, no overwrite and no automatic file/process launch: storage tests in `lead-windows-attachment-tests-final-3.log`; Windows UI exported a file and verified its bytes in `lead-windows-native-attachments-5.log`. |

All evidence paths above are relative to `docs/evidence/stage015/2026-11-29/`.

## Verification performed

Commands ran from `packages/ventio_native_client` on Windows, using temporary directories and disposable SQLite databases:

| Command | Exit | Result |
| --- | ---: | --- |
| `flutter test --no-pub test/platform/attachments --reporter expanded --timeout 180s` | 0 | 22 passed, 0 failed, 0 skipped. |
| `flutter test --no-pub integration_test/platform/record_attachments_windows_test.dart -d windows --reporter expanded --timeout 240s` | 0 | 1 passed, 0 failed, 0 skipped; Windows Debug executable built. |
| `dart format --output=none --set-exit-if-changed lib/src/platform/attachments lib/src/application_builder/extension_studio_page.dart lib/src/application_builder/parts/studio_shell.part.dart lib/src/application_manager/local_extension_store.dart lib/src/application_runtime/parts/dynamic_record_pages.part.dart test/platform/attachments integration_test/platform/record_attachments_windows_test.dart` | 0 | 10 files, 0 changes. |
| `flutter analyze --no-pub` | 0 | No issues found. |

The Windows Debug integration used actual Windows files and SQLite. It opened a standalone local record without Host, uploaded a file through the detail UI, previewed it, exported another attachment to the explicitly selected directory, removed one attachment, deleted the record and verified managed bytes were cleaned while the exported copy remained.

The final focused suite includes a version-1 database migration check. Existing attachment metadata and bytes stayed readable after upgrading to schema version 2, and the new record-deletion journal became usable.

Earlier failed attempts and their corrections remain in the evidence directory. The final passing command logs above are authoritative. No full platform regression suite or Windows Release build was run, consistent with `docs/verification/LOCAL_STAGE_VERIFICATION_POLICY.md`; neither was required by this isolated change. No manual usability review or owner acceptance is claimed.

## Design, scope and remaining obligations

- The application-support attachment repository derives workspace, owner, application, DocType and record scope from the authenticated local session and revalidated local-only record. The existing business-record schema is unchanged.
- Record deletion first persists a separate cleanup intent, then deletes the record, then removes attachment metadata and managed bytes. If the record transaction reports an error, the intent remains until recovery checks the committed record state. A failed deletion preserves an active record's files; a completed deletion removes them on retry/startup.
- Uploads accept bounded PDF, PNG, JPEG and UTF-8 text. Filenames never determine managed paths. Reads verify size and SHA-256. Export is explicit and never opens a process, shell or network connection.
- The current UI asks the user to enter an absolute local source path and export directory; a graphical file picker is not included. Text and images preview in the application; PDF content is integrity-checked and exported for explicit external use rather than rendered inline.
- Type/signature checks are bounded validation, not malware scanning or full PDF/image parsing. Physical storage damage is surfaced as missing/corrupt data.
- After Stage 042, rerun actual role/record permission regressions for upload, read, export, remove, delete cleanup and multi-owner cleanup. Reopen S015 if they fail.
- Backup/restore, extension removal and broader workspace disposition must include this separate metadata/byte store under their own roadmap policies.
- The project owner's human acceptance remains outstanding and is not represented by these automated checks.

The original worker handoff and owner-run results are retained as historical records: `docs/evidence/stage015/2026-11-29/owner-verification-pending.md` and `windows-focused-results.md`. The lead's machine-readable final summary is `lead-windows-acceptance-summary.json`.

Git checkpoint evidence: `docs/evidence/stage015/2026-11-29/git-remote-checkpoint.log`.
