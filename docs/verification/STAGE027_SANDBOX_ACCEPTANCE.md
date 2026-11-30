# Stage 027 — Sandbox

**Status:** `WINDOWS_FOCUSED_TESTS_PASSED` — six Windows tests passed on the integration candidate, including the exclusive OS lock and Studio UI isolation assertions. Central closure and cross-capability acceptance review remain pending.

## Assertions

| Assertion | Result | Evidence |
|---|---|---|
| S027-AC01: Test extensions use a separate local workspace, package store, queue, files and owner identity. | PASS | The SQLite acceptance test creates and runs a sandbox application/record; the independent main workspace retains its own identity, extension and record. |
| S027-AC02: Test-data copy policy is explicit and no business data is copied by default. | PASS | UI notice and ownership marker state `EMPTY_WORKSPACE_NO_RECORDS_OR_FILES`; new sandbox begins empty. Importing a declarative package into the sandbox remains user initiated. |
| S027-AC03: Sandbox data/files cannot mutate the main workspace. | PASS | Test compares SHA-256 snapshots of the main database/WAL and attachment fixture before/after sandbox create, record writes, file writes, reset and delete; also queries the unchanged main record. SQLite `-shm` is excluded because it is transient connection coordination memory. |
| S027-AC04: Reset/delete can only remove the owned sandbox; invalid scope/ownership fails closed. | PASS | Reset creates a new empty identity and removes prior sandbox files; delete preserves a sibling owner file and main data. Tampered marker blocks deletion. |
| S027-AC05: Preview and acceptance automation can use the sandbox. | PASS | Sandbox launches the existing standalone Extension Studio over its isolated store; its existing generated preview flow (S026) remains available. |
| S027-AC06: Real external integrations and cross-workspace writes are blocked. | PASS | Sandbox Studio receives only the isolated store/queue, no Host profile or credentials. Sandbox mode hides Host settings, synchronization, device-global settings, diagnostics, backup and restore actions. Main-vs-sandbox persistence assertion verifies isolation. |
| S027-AC07: Failed startup and process crash leftovers are cleaned safely. | PASS | Injected database startup failure removes only its partial sandbox; stale marked sandbox is removed at next creation while the active sandbox remains locked and preserved. |

## Implementation

- `LocalSandboxService` creates a random-ID directory under the app-support `sandboxes` root; each session has its own schema-v22 SQLite extension store, command queue database, attachment database/files directory, owner identity, and exclusive active lock.
- The sandbox starts empty. No data or attachment copy operation exists. Package import is user initiated from the sandbox Studio.
- Reset and delete validate directory containment, exact generated ID and ownership marker before recursive removal. Startup cleanup only considers generated directory names and valid markers; active sandbox lock/session IDs protect live workspaces from cleanup.
- Startup initialization failure closes opened stores and removes the partial directory. On a later sandbox launch, crash leftovers whose OS lock is released are removed.
- Standalone Extension Studio adds a disposable sandbox entry point and sandbox mode that withholds Host integration and global data/settings services.

Changed implementation/test paths:

- `packages/ventio_native_client/lib/src/platform/workspaces/local_sandbox_service.dart`
- `packages/ventio_native_client/lib/src/application_builder/parts/local_sandbox.part.dart`
- `packages/ventio_native_client/lib/src/application_builder/parts/studio_shell.part.dart`
- `packages/ventio_native_client/lib/src/application_builder/extension_studio_page.dart`
- `packages/ventio_native_client/test/platform/workspaces/stage027_sandbox_test.dart`

## Focused verification

From `packages/ventio_native_client`:

| Command | Exit | Result |
|---|---:|---|
| `/workspace/.tools/flutter/bin/flutter test test/platform/workspaces/stage027_sandbox_test.dart --reporter expanded` | 0 | 4 passed, 0 failed, 0 skipped |
| `/workspace/.tools/flutter/bin/flutter analyze --no-pub` | 0 | No issues found |
| `/workspace/.tools/flutter/bin/dart format --output=none --set-exit-if-changed lib/src/platform/workspaces/local_sandbox_service.dart lib/src/application_builder/extension_studio_page.dart lib/src/application_builder/parts/studio_shell.part.dart lib/src/application_builder/parts/local_sandbox.part.dart test/platform/workspaces/stage027_sandbox_test.dart` | 0 | 5 files, 0 changed |
| `git diff --check` | 0 | Clean |

Transcripts: `docs/evidence/stage027/2026-11-29/{sandbox-test.log,analyze.log,format.log,diff-check.log}`.

An initial draft of the SQLite/filesystem test compared SQLite `-shm` bytes and failed because those transient bytes changed while the live database remained unchanged. The final assertion snapshots the durable database, WAL and attachment files, and independently queries the live record. An exploratory widget harness for the nested Studio shell did not settle under `pumpAndSettle` and was removed; it is not counted as an acceptance pass. UI visibility and OS locking remain part of Windows follow-up.

## Windows verification and later obligations

- Windows test command: `flutter test test/platform/workspaces/stage027_sandbox_test.dart --reporter expanded` from `packages/ventio_native_client`; expect 4 passed, 0 failed, 0 skipped. Also run analyzer and formatter commands above. Tracked at [issue #15](https://github.com/abedkilany/Ventio/issues/15), which records the checkpoint and source/test paths.
- Status: `WINDOWS_VERIFICATION_PENDING`; Windows file-lock and Flutter standalone integration are not claimed as passed. The issue will contain checkpoint SHA, changed paths and commands.
- Existing S026 preview remains on the isolated app store. Recheck sandbox app-update and rollback flows after S028/S029 and permission-sensitive paths at S042.
- No comprehensive suite or Windows Release build was run.

**Checkpoint:** `766762c86c5b7d4c6ffabcdfb50207b6bb0222ad` (`feat(stage027): add isolated local sandbox workspaces`), pushed to `codex/cloud-implementation-through-s036`.


## Integrated Windows evidence — 2026-11-30

- Tested commit: `d96c052aa17c02c515d0153da4ca153f866b74d2`.
- [GitHub Actions run 46387731203](https://github.com/abedkilany/Ventio/actions/runs/46387731203), completed successfully at 2026-11-30T09:11:33Z.
- Operation: `test-file`; path: `test/platform/workspaces/stage027_sandbox_test.dart`. Exit 0; 6 passed, 0 failed, 0 skipped.
- All reported tests passed: separate sandbox identity/SQLite/queue/files and empty reset; invalid ownership marker blocks deletion; failed startup cleanup; crash leftover recovery preserving active sandboxes; Windows exclusive file lock protects an active sandbox; Studio hides shared workspace and Host controls.
- [Evidence artifact](https://github.com/abedkilany/Ventio/actions/runs/46387731203/artifacts/15360983576).
- This supersedes the earlier pending Windows lock and UI test statements above. The focused operation did not rerun the analyzer or formatter. Cross-capability update/rollback and later S042 permission checks remain subject to their acceptance obligations. No Release build or central stage closure is claimed.


## Integrated Windows evidence and central decision — 2026-11-30

See [merged acceptance reconciliation](../evidence/integration-mission/2026-11-30/main-merge-and-acceptance-review.md). The integrated Windows suite on the exact merged tree passed. Earlier Windows-pending text is historical. All six Sandbox cases, including Windows OS lock and UI isolation, passed in the final integrated run; Native formatter and analyzer also passed. Central acceptance remains dependent on S020 and cross-capability review.
