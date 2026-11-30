# Windows Cloud Verification through S036

## Progress

- **Current operation:** Prepare the hosted Windows workflow and focused mode for the existing verification script.
- **Completed:** Confirmed the isolated branch starts at baseline `6bcf15b59961acc90bbd3efff8f67f6a51999e55`; added a Windows hosted runner workflow with Flutter 3.44.1 / Dart 3.12.1, PowerShell 7, isolated runner-temp evidence, and artifact upload; added `-WindowsCloudOnly` to omit unchanged Core tests, analysis, and formatting.
- **Successful Windows checks:** None yet.
- **Failed checks:** None yet.
- **Pending:** Push checkpoint; hosted runner preflight; await corrected integration candidate; execute Native Client Windows tests, Windows SQLite and Builder integrations, Windows file-lock and offline coverage, Release build, and payload inspection once on that candidate.
- **Blockers:** Final verification awaits the application worker's corrected integration commit. No GitHub Actions run link yet.
- **Tested commit SHA:** None. Baseline inspected: `6bcf15b59961acc90bbd3efff8f67f6a51999e55`.
- **GitHub Actions run links:** Pending.

## Execution constraints

Verification runs only on `windows-latest`. The cloud mode reuses `tools/verification/Invoke-LocalWindowsVerification.ps1`, including its disposable test-data isolation, failure handling, Windows SQLite and Builder integration tests, standalone Release build, and payload inspection. Native Client's Windows test suite includes the stage-level file-lock and offline acceptance tests. The Core harnesses, Native Client analyzer, and formatters are omitted in this mode because their relevant unchanged results are already recorded in the existing verification evidence. Generated evidence and Release files are uploaded as a run artifact and are not committed to the repository.

This report records infrastructure and execution evidence only. It does not claim engineering acceptance of S001–S036.
