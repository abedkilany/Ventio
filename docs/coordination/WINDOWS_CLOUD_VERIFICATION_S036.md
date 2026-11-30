# Windows Cloud Verification through S036

## Progress

- **Current operation:** Prepare the hosted Windows workflow and focused mode for the existing verification script.
- **Completed:** Confirmed the isolated branch starts at baseline `6bcf15b59961acc90bbd3efff8f67f6a51999e55`; added a Windows hosted runner workflow with Flutter 3.44.1 / Dart 3.12.1, PowerShell 7, isolated runner-temp evidence, and artifact upload; added `-WindowsCloudOnly` to omit unchanged Core tests, analysis, and formatting; verified the hosted environment preflight.
- **Successful Windows checks:** Hosted toolchain preflight on Windows Server 2025 x64: PowerShell `7.6.10`, Flutter `3.44.1`, Dart `3.12.1`. Flutter SDK and pub dependency caches restored successfully. This was infrastructure-only; no application tests ran.
- **Failed checks:** None yet.
- **Pending:** Push checkpoint; hosted runner preflight; await corrected integration candidate; execute Native Client Windows tests, Windows SQLite and Builder integrations, Windows file-lock and offline coverage, Release build, and payload inspection once on that candidate.
- **Blockers:** Final verification awaits the application worker's corrected integration commit. No GitHub Actions run link yet.
- **Tested commit SHA:** None. Baseline inspected: `6bcf15b59961acc90bbd3efff8f67f6a51999e55`.
- **GitHub Actions run links:** [Preflight run 46328215315](https://github.com/abedkilany/Ventio/actions/runs/46328215315) — success. The run emitted a warning for the unsupported `pub-cache` action input; removed in the follow-up checkpoint.

## Execution constraints

Verification runs only on `windows-latest`. The cloud mode reuses `tools/verification/Invoke-LocalWindowsVerification.ps1`, including its disposable test-data isolation, failure handling, Windows SQLite and Builder integration tests, standalone Release build, and payload inspection. Native Client's Windows test suite includes the stage-level file-lock and offline acceptance tests. The Core harnesses, Native Client analyzer, and formatters are omitted in this mode because their relevant unchanged results are already recorded in the existing verification evidence. Generated evidence and Release files are uploaded as a run artifact and are not committed to the repository.

To run the expensive suite after the corrected integration source is present on this isolated branch, push a checkpoint commit whose message starts `Run Windows verification:`. This launches the full acceptance path against that exact branch SHA. A manual `workflow_dispatch` with `operation: verify` also runs the suite; its checkout is the selected branch SHA.

This report records infrastructure and execution evidence only. It does not claim engineering acceptance of S001–S036.
