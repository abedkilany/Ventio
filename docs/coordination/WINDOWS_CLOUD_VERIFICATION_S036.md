# Windows Cloud Verification through S036

> Historical coordination record for the former integration branch. The push/marked-commit trigger and intermediate Release instructions below are retired. Current main uses manual-only Actions; execute only an authorized batch under [the current verification policy](../verification/LOCAL_STAGE_VERIFICATION_POLICY.md). See the final integration evidence at `docs/evidence/integration-mission/2026-11-30/main-merge-and-acceptance-review.md`.

## Progress

- **Current operation:** Wait for the application worker's corrected integration commit before starting final verification.
- **Completed:** Confirmed the isolated branch starts at baseline `6bcf15b59961acc90bbd3efff8f67f6a51999e55`; added and pushed the hosted Windows workflow, focused mode for the existing script, run metadata, isolated evidence/artifact collection, and a marked-commit trigger for the final run.
- **Successful Windows checks:** Hosted toolchain preflight on Windows Server 2025 x64: PowerShell `7.6.10`, Flutter `3.44.1`, Dart `3.12.1`. Flutter SDK and pub dependency caches restored successfully. Preflight was repeated after removing an unsupported action input; final preflight emitted no configuration warnings. No application tests ran.
- **Failed checks:** None yet.
- **Pending:** Await corrected integration candidate; execute Native Client Windows tests, Windows SQLite and Builder integrations, Windows file-lock and offline coverage, Release build, and payload inspection once on that candidate.
- **Blockers:** Final verification awaits the application worker's corrected integration commit. Workflow trigger, runner, and result retrieval are available.
- **Tested commit SHA:** No application candidate tested. Latest workflow preflight passed on `a688436351166fa4af014dc502747170338eba81`; inspected baseline: `6bcf15b59961acc90bbd3efff8f67f6a51999e55`.
- **GitHub Actions run links:** [Preflight 46329524743](https://github.com/abedkilany/Ventio/actions/runs/46329524743) — latest success against the current workflow; [46329464249](https://github.com/abedkilany/Ventio/actions/runs/46329464249) — success; [46329099795](https://github.com/abedkilany/Ventio/actions/runs/46329099795) — success. Earlier run [46328215315](https://github.com/abedkilany/Ventio/actions/runs/46328215315) succeeded and exposed the subsequently fixed unsupported cache input.

## Execution constraints

Verification runs only on `windows-latest`. The cloud mode reuses `tools/verification/Invoke-LocalWindowsVerification.ps1`, including its disposable test-data isolation, failure handling, Windows SQLite and Builder integration tests, standalone Release build, and payload inspection. Native Client's Windows test suite includes the stage-level file-lock and offline acceptance tests. The Core harnesses, Native Client analyzer, and formatters are omitted in this mode because their relevant unchanged results are already recorded in the existing verification evidence. Generated evidence and Release files are uploaded as a run artifact and are not committed to the repository.

Historical trigger: the old isolated branch used a marked commit or manual dispatch. Do not use the retired trigger or old operation. Current main requires explicit authorization and manual dispatch with a supported operation; Release remains final-only.

This report records infrastructure and execution evidence only. It does not claim engineering acceptance of S001–S036.
