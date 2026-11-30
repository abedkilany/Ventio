# Windows Cloud Verification through S036

## Progress

- **Current operation:** Wait for the application worker's corrected integration commit before starting final verification.
- **Completed:** Confirmed the isolated branch starts at baseline `6bcf15b59961acc90bbd3efff8f67f6a51999e55`; added and pushed the hosted Windows workflow, focused mode for the existing script, run metadata, isolated evidence/artifact collection, and a marked-commit trigger for the final run.
- **Successful Windows checks:** Hosted toolchain preflight on Windows Server 2025 x64: PowerShell `7.6.10`, Flutter `3.44.1`, Dart `3.12.1`. Flutter SDK and pub dependency caches restored successfully. Preflight was repeated after removing an unsupported action input; final preflight emitted no configuration warnings. No application tests ran.
- **Failed checks:** None yet.
- **Pending:** Await corrected integration candidate; execute Native Client Windows tests, Windows SQLite and Builder integrations, Windows file-lock and offline coverage, Release build, and payload inspection once on that candidate.
- **Blockers:** Final verification awaits the application worker's corrected integration commit. Workflow trigger, runner, and result retrieval are available.
- **Tested commit SHA:** No application candidate tested. Latest workflow preflight passed on `cd3b0d39b59bebbd3a43a8c96513b1f31aa51cb9`; inspected baseline: `6bcf15b59961acc90bbd3efff8f67f6a51999e55`.
- **GitHub Actions run links:** [Preflight 46329099795](https://github.com/abedkilany/Ventio/actions/runs/46329099795) — latest success; [46328737005](https://github.com/abedkilany/Ventio/actions/runs/46328737005) — success with no configuration warnings; [46328507721](https://github.com/abedkilany/Ventio/actions/runs/46328507721) — success. Earlier run [46328215315](https://github.com/abedkilany/Ventio/actions/runs/46328215315) succeeded and exposed the subsequently fixed unsupported cache input.

## Execution constraints

Verification runs only on `windows-latest`. The cloud mode reuses `tools/verification/Invoke-LocalWindowsVerification.ps1`, including its disposable test-data isolation, failure handling, Windows SQLite and Builder integration tests, standalone Release build, and payload inspection. Native Client's Windows test suite includes the stage-level file-lock and offline acceptance tests. The Core harnesses, Native Client analyzer, and formatters are omitted in this mode because their relevant unchanged results are already recorded in the existing verification evidence. Generated evidence and Release files are uploaded as a run artifact and are not committed to the repository.

To run the expensive suite after the corrected integration source is present on this isolated branch, push a checkpoint commit whose message starts `Run Windows verification:`. This launches the full acceptance path against that exact branch SHA. A manual `workflow_dispatch` with `operation: verify` also runs the suite; its checkout is the selected branch SHA.

This report records infrastructure and execution evidence only. It does not claim engineering acceptance of S001–S036.
