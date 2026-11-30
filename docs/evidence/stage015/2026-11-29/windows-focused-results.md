# S015 — Owner-run Windows focused verification

> Historical report of the ChatGPT Worker’s service-only verification. The Local Lead subsequently integrated the service and completed application, startup recovery, SQLite migration, and Windows Debug UI verification; see `docs/verification/STAGE015_ATTACHMENTS_ACCEPTANCE.md` and `lead-windows-acceptance-summary.json`. The 15-test worker result below remains valid for the worker's original source revision.

Date: 2026-11-29 (project conversation).
Source: owner-provided PowerShell console transcript and subsequent S015-Format.patch, reviewed by ChatGPT Worker. This record transcribes reported command output; the contributor did not execute Windows commands independently.

## Tested source

- Exact original test revision: 91c46c430b0518a1b54da9a39ab4341a78e6a976
- Worktree: separate detached checkout; lead checkout was not switched.
- Base: 9c72b69a749fc5ed9260b18c918bb9a6a512af1b
- Branch: codex/chatgpt-s015-local-attachments

| Command (native client directory unless stated) | Exit | Observed result |
| --- | --- | --- |
| flutter pub get --offline --enforce-lockfile | 0 | Dependencies resolved. |
| dart format --output=none --set-exit-if-changed lib/src/platform/attachments test/platform/attachments | 1 | 2 files would change. |
| flutter test --no-pub test/platform/attachments --reporter expanded --timeout 180s | 0 | 15 passed, 0 failed, 0 skipped; All tests passed! |
| flutter analyze --no-pub | 0 | No issues found! (ran in 9.6s) |
| git diff --check 9c72b69a749fc5ed9260b18c918bb9a6a512af1b (isolated worktree root) | 0 | No diff-check errors. Generated Windows plugin file line-ending warnings observed; no generated files committed by this contributor. |

## Actual reported test output

```text
00:00 +0: AC01: on-disk upload, metadata and SHA-256 survive reopen
00:00 +1: AC02: rejects traversal, reserved names and invalid Windows names
00:00 +2: AC02: rejects unsupported types and disguised executable bytes
00:00 +3: AC02: per-file and aggregate quota include exact boundary and all scopes
00:00 +4: AC02: concurrent upload cannot oversubscribe committed quota
00:00 +5: AC03: service authorization fails closed for every operation
00:00 +6: AC03: identical record IDs cannot cross owner or record scope
00:00 +7: AC04: rollback and recovery after AttachmentWritePoint.staged
00:00 +8: AC04: rollback and recovery after AttachmentWritePoint.published
00:00 +9: AC04: rollback and recovery after AttachmentWritePoint.metadataInserted
00:00 +10: AC04: real SQLite trigger abort rolls back published attachment
00:00 +11: AC04: startup removes crash remnants but preserves valid and unknown files
00:00 +12: AC05: detects missing, truncated, expanded and modified files
00:00 +13: AC06: remove and record cascade are scoped and persistent
00:01 +14: AC07: export is explicit, bounded and refuses overwrite/storage
00:01 +15: (tearDownAll)
00:01 +15: All tests passed!
TEST_EXIT=0
```

## Formatting failure and correction

Owner subsequently ran:
```text
dart format lib/src/platform/attachments test/platform/attachments
Formatted 2 files (2 changed) in 0.03 seconds.
dart format --output=none --set-exit-if-changed lib/src/platform/attachments test/platform/attachments
Formatted 2 files (0 changed) in 0.03 seconds.
```

The second formatter check reported zero changes; its numeric exit code was not separately printed in the supplied console excerpt. Owner exported a two-file unified diff. The worker checked the allowed paths, original blob IDs, every hunk's original context, line counts, and resulting Git blob IDs, and applied the exact formatter output to the branch:
- implementation blob: 4cf32da321c83ea34cec2ff1a96acb0345fe067d
- test blob: 35ea63122ece72b98be631f15fa3c24779d19205
- formatting checkpoint: b05d833c523731ad5cc4cef76db266673157a352

The actual test, analyzer and git diff-check results above apply to the original revision, before formatting-only changes. No post-format repeat of those commands is claimed. The exact post-format source has a clean owner-reported formatter result. Recheck changed-code and integration regressions on the lead's eventual integration revision as required.

## Acceptance status

AC01–AC07: all authored service-level focused tests passed. This does not establish application-level wiring, actual future role enforcement, backup/restore compatibility, or owner acceptance. The full stage remains pending Local Lead review, integration and any necessary integration verification. No Release build or comprehensive regression run was requested. See STAGE015_ATTACHMENTS_ACCEPTANCE.md and the original pending handoff record for explicit scope/limitations.
