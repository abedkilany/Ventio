# Stage 001 — Local Windows Verification Gate

**Status:** Automatically verified on 2026-11-28. The full gate passed with two allowed out-of-scope skips, and the disposable failure-propagation probe passed. This is engineering verification, not owner acceptance.
**Roadmap stage:** S001 · reference 92 · local · prerequisite S000.
**Scope:** Native Windows app and reusable local Core contracts. Host services, PostgreSQL services, Android, installers, and human acceptance are outside this gate.

**Current use:** The [deferred and batched verification policy](LOCAL_STAGE_VERIFICATION_POLICY.md) governs execution. Use this runner only in an owner-authorized acceptance batch. The current runner defaults to no Release and supports focused operations; explicit `-IncludeRelease` is final-only after completion of all 99 local capabilities. The acceptance trace and old completed run below remain historical evidence, not instructions to execute every stage.

## Acceptance trace

| Assertion | Requirement | Runtime, data, and test trace | Planned command and evidence |
|---|---|---|---|
| S001-AC01 | Verify the pinned Windows toolchain before executing tests. | Flutter 3.44.1 stable supplies Dart 3.12.1. The Native Client `pubspec.lock` is the test dependency authority; Core runners consume its package configuration. The Core formatter's language metadata is prepared locally with offline `dart pub get`. | `tools/verification/Invoke-LocalWindowsVerification.ps1`; record actual versions and preflight status in `summary.json`. |
| S001-AC02 | One documented command executes local Core, SQLite, Flutter unit/widget, native integration, and Windows Release packaging gates. | Core's existing 81-case harness and 31-case Wave 2 contract harness; offline Core formatter metadata setup; all native client unit/widget tests; Windows platform SQLite stores; the local Extension Builder application flow; Release executable and runtime payload. Persistence tests use disposable SQLite paths and reopen them where applicable. | Same command; per-suite command lines and results in `summary.json` and individual logs. |
| S001-AC03 | Failures return nonzero. Results distinguish passed, failed, skipped, and not-run work. | Parse Core's explicit pass/fail output and Flutter JSON `testDone` plus `done.success` events. A failed mandatory suite stops the gate and prevents packaging from being represented as run. | Gate exit code plus machine-readable suite counters and status. The process exit is recorded independently from test counts. |
| S001-AC04 | Tests do not touch user or installed data; test time is deterministic where time affects assertions. | The Windows platform SQLite integration test and Builder integration test create unique `Directory.systemTemp` fixtures. Existing persistence/time tests inject fixed UTC clocks (for example `local_command_queue_test.dart`, `extension_store_test.dart`, `local_diagnostics_test.dart`, and `synchronization_page_test.dart`). The gate redirects `TEMP`/`TMP` for child test processes to a unique run directory and restores the caller's environment. | Verify the run temp root, fixture paths, cleanup, fixed-clock coverage and summary evidence. No production database, app installation, service or OS/network setting is changed. |
| S001-AC05 | Protected Host and PostgreSQL tests remain out of scope and are never counted as passing. | Do not invoke Host, Host API, PostgreSQL package suites; live Host/PostgreSQL integration tests; Android synchronization; or the prepared Wave 2 Host acceptance fixture. Environment-gated tests encountered in the native unit suite must remain explicitly skipped with their skip reason and a separate skip count. | Source/command inventory and parsed Flutter JSON events in the run evidence. Unknown skip reasons fail the gate. |
| S001-AC06 | Prove failure propagation by running a seeded failing test in a disposable checkout/copy. | Create a detached temporary Git worktree at the committed gate revision; add only a failing probe test there; run the gate; assert its child process exits nonzero and reports a failed test; remove the probe and worktree. Never seed a test in the active source checkout. | `Invoke-LocalWindowsVerification.ps1 -VerifyFailurePropagation`; retain a probe result JSON/log in the active checkout's evidence directory. |
| S001-AC07 | Verify Windows Release packaging without installing or launching an installer. | Build the native Windows Release app and inspect the expected executable, Flutter runtime, SQLite/PDF/printing dependencies, and Flutter assets for presence and nonzero size. | `flutter build windows --release --no-pub` plus read-only artifact checks; record each checked path in `summary.json`. |
| S001-AC08 | Document one reproducible local command and its evidence protocol. | Repository guidance names the same script, pinned versions, included and excluded test scopes, isolated storage, result semantics, and rerun instructions. | This document and the gate script; machine-readable run evidence is committed under `docs/evidence/stage001/`. |

## Included local test inventory

- Core: `packages/ventio_core/test/all_tests.dart` and `test/wave2_contracts_test.dart`.
- Flutter unit and widget suite: `packages/ventio_native_client/test/`.
- Windows SQLite platform integration: `integration_test/database/app_database_platform_test.dart`.
- Native declarative Builder flow: `integration_test/application_builder/extension_builder_app_test.dart`. It uses temporary local databases and no credential backend or live Host service.
- Windows Release build and payload inspection. The installer is not executed.

The native unit suite may contain explicit environment-gated Host/PostgreSQL cases. The gate clears their opt-in and connection variables only in child-process environments, parses their skip events, records those cases as skipped, and fails on an unapproved skip. It does not claim those tests passed.

## Toolchain and baseline evidence

- Workflow pin: `.github/workflows/native-flutter-client.yml` specifies Flutter 3.44.1 stable; the machine reports Dart 3.12.1 bundled with that Flutter SDK.
- `packages/ventio_native_client/pubspec.lock` supplies the pinned dependency graph; dependency preparation must use `flutter pub get --enforce-lockfile --offline`.
- The repository intentionally ignores `packages/ventio_core/pubspec.lock`. The gate runs `dart pub get --offline` in Core to prepare `.dart_tool/package_config.json` for the formatter's Dart language version; Core contract harnesses use the Native Client package configuration and tracked lock, not Core's locally resolved transitive graph.
- `.gitattributes` pins Dart files to LF so `dart format --set-exit-if-changed` sees the same source in Windows checkouts even when Git has `core.autocrlf=true`.
- Before gate implementation, Core `all_tests.dart` passed 81/81, Core `wave2_contracts_test.dart` passed 31/31, and a Flutter JSON reporter probe passed 5/5 visible tests. Evidence is under `docs/evidence/stage001/2026-11-28/`.
- The last completed native client regression suite passed 325 tests, failed 0, and skipped 2, exit 0. The skipped cases remain separate from passes and require the real Windows Host integration runner or an explicitly enabled disposable loopback PostgreSQL database; both are outside this local gate. See `docs/evidence/stage000/2026-11-28/flutter-native-full-tests-rerun.log`.

## Runner reference (owner-authorized verification phase only)

From the repository root in PowerShell 7, the non-Release comprehensive operation is:

```powershell
pwsh -NoLogo -NoProfile -File .\tools\verification\Invoke-LocalWindowsVerification.ps1
```

The runner records one `summary.json` plus a log per command under `docs/evidence/stage001/<local-date>/run-<UTC-run-id>/`. The historical runner stopped at the first failed mandatory step. The current policy requires independent suites to continue and dependent work to remain explicitly NOT_RUN when prerequisites fail. Read the current runner's supported operation and result semantics. `passed`, `failed`, and `skipped` remain separate; only explicit passing test events contribute to `passed`. The two known Host/PostgreSQL environment-gated cases are allowlisted as skipped with their exact file and reason; an unknown skip fails the gate. A skipped test is never considered successful.

The historical failure-propagation probe is reproducible with the command below; rerun only if its behavior is affected and specifically included in an authorized gate:

```powershell
pwsh -NoLogo -NoProfile -File .\tools\verification\Invoke-LocalWindowsVerification.ps1 -VerifyFailurePropagation
```

This probe writes a formatter-compliant deliberate failing test only into a short, uniquely named system-temp worktree, runs the same gate there, and checks nonzero child exit plus the exact failure identity. It archives child logs and JSON evidence outside the disposable checkout before force-removing that checkout, including generated files created by dependency resolution. The short checkout path accommodates the repository's existing deeply nested evidence paths under Windows' legacy path limit. It refuses to run when tracked source changes are present in the active checkout.

The first baseline recorded before gate implementation (81 Core tests, 31 Wave 2 contracts, and 5 Flutter JSON reporter tests) is design evidence only; it is distinct from the completed full gate run below.

## Completed full-gate run

On 2026-11-28, the documented command completed on Windows x64 with Flutter 3.44.1 stable, Dart 3.12.1 and PowerShell 7.6.9. The latest overall machine summary reports `PASS_WITH_ALLOWED_SKIPS`, exit 0, **439 passed, 0 failed, 2 skipped, 441 total**:

| Suite / check | Result |
|---|---|
| Core unit harness | 81 passed, 0 failed, 0 skipped |
| Core declarative contract harness | 31 passed, 0 failed, 0 skipped |
| Native Client unit/widget suite | 325 passed, 0 failed, 2 skipped |
| Windows platform SQLite integration | 1 passed, 0 failed, 0 skipped |
| Windows declarative Builder integration | 1 passed, 0 failed, 0 skipped |
| Windows Release build | exit 0 |
| Release executable/runtime/assets | 8 of 8 present and nonempty |

The two skipped Native Client cases are `test/application_runtime/host_backed_extension_flow_test.dart` (needs a real Windows Host process runner) and `test/database/official_inventory_host_sqlite_integration_test.dart` (needs an explicitly enabled disposable loopback PostgreSQL database). Both remain skipped and excluded from the pass count. No Host, PostgreSQL, Android, installer, or human acceptance test was run.

The authoritative rerun, including offline Core formatter setup in the same gate, records per-run `TEMP`/`TMP` isolation and confirms the temporary data root was removed after success. Full command transcripts and artifact paths are under `docs/evidence/stage001/2026-11-28/run-20261128T173524782Z/summary.json`. The first full run at `run-20261128T170151183Z` is retained as historical evidence. The disposable failure-propagation probe subsequently passed as recorded below; no Stage 001 acceptance item remains open.

The fresh-checkout correction was confirmed both independently and in the authoritative full rerun: `dart pub get --offline` exited 0 and Core formatting reported 27 files with 0 changes. The Core runtime harnesses still consume the Native Client package configuration generated from the tracked lock. See `docs/evidence/stage001/2026-11-28/core-offline-package-config.log` and the rerun summary.

The setup failures and recovered logs from earlier probe attempts are retained under `docs/evidence/stage001/2026-11-28/`. The final probe passed from committed base `e188fbfc42a98a4f728fc269c37703e0e067c76c`: the exact seeded test `Stage 001 failure propagation probe must fail deliberately` produced a Flutter failure event; the child gate exited 1 with 437 passed, 1 failed, and 2 allowed skipped tests. The parent probe exited 0, archived the child summary and logs, confirmed the active checkout was untouched, and removed the disposable worktree. Evidence is `docs/evidence/stage001/2026-11-28/run-20261128T174035346Z/summary.json` and its `failure-probe-child/run-20261128T174038103Z/summary.json`.

All eight S001 acceptance criteria are now automatically verified. The two Host/PostgreSQL cases listed above remain explicit out-of-scope skips. Owner acceptance and human usability evaluation remain reserved for the project owner.
