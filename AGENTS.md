# Repository instructions for Codex

## Product and scope

- Treat `VENTIO_ROADMAP.md` as the official capability specification and `docs/STANDALONE_ARCHITECTURE.md` as the current native standalone architecture.
- The owner authorized all 99 local capabilities in the roadmap's corrected order in the 2026-11-28 autonomous mission. Continue between those stages without requesting per-stage approval. Keep all 23 deferred capabilities out of implementation scope.
- Preserve the native Windows Flutter application, SQLite as authoritative local storage, English product content, and historical Host/Client/PostgreSQL/synchronization source. Do not modify production data, installations, services or network/OS settings.
- Preserve all original capability IDs, classifications, dependencies and approved execution order. Never weaken acceptance criteria or count skipped, mocked-only or unexecuted tests as successful.
- Codex performs engineering verification. Do not request or claim manual usability checks or owner acceptance during development.

## Mandatory Development Control Center

- Root `Progress.html` is the official owner-facing dashboard. Its structured source is `tools/progress/progress-data.json`; maintain the Arabic RTL interface and fully offline direct-file behavior.
- Before changing project state, update the progress record for the active task. Regenerate `Progress.html` whenever a meaningful task changes state, before lengthy operations, after receiving their results, after failures/recovery, and at stage closure:

  ```powershell
  python .\tools\progress\build_dashboard.py
  ```

- Record current-stage acceptance criteria and actual status, active task, completed and remaining work, exact commands and exits, pass/fail/skip counts, evidence paths, current/resolved blockers, activity, last update time, next action, and local/remote Git checkpoint identities.
- Use real ISO 8601 timestamps with offset. Use `null` when an event time, count, hash or evidence path is unknown. Never fabricate activity, tests or progress. Page auto-refresh is only a reload of saved data.
- Keep Stage 000 separate from the 99-local and 23-deferred stage counts. Calculate progress only from stages whose mandatory checks have passing evidence.
- Preserve historical records. A later change that invalidates an acceptance check reopens the affected stage and updates its evidence.

## Stage workflow

- Open one stage at a time in the roadmap's authorized order. Read its full specification and prerequisites, inventory existing implementation, baseline and tests, and define measurable stable assertion IDs before implementation.
- Implement only missing local behavior, then integrate and run meaningful automated tests with disposable local data. Check normal, invalid, boundary, persistence, authorization and recovery paths as applicable.
- Record exact reproducible commands, exit codes, counts and evidence. A documentation assertion, compile, mock, source inspection, dashboard refresh or old build output does not prove runtime behavior.
- Create and push each verified checkpoint through the repository's permitted workflow. Preserve branch protection and security controls; never force-push or bypass required review/checks. Keep exact local and remote commit identities in the progress data.
- Keep the Windows standalone app buildable. Generated Flutter build state, temporary databases, local credentials and secret material must not enter commits.

## Stage 001 local Windows test gate

- Follow `docs/verification/LOCAL_STAGE_VERIFICATION_POLICY.md` for verification frequency. The Stage 001 command below is a comprehensive local regression and Windows Release gate; it is not the routine test command for every stage. Run comprehensive regression after all 99 local stages, or earlier only when a documented major architectural change genuinely requires it.
- For each stage, run its acceptance tests, relevant regressions for affected components, formatter and static analysis. Build Windows Debug only when executable behavior is needed and the existing artifact is insufficient; do not rebuild when a suitable build already verifies the change. Never reduce acceptance or security coverage to save time.
- Use `pwsh -NoLogo -NoProfile -File .\tools\verification\Invoke-LocalWindowsVerification.ps1` from the repository root when a comprehensive gate is warranted. It covers local Core, Flutter, SQLite integration, and Windows Release packaging. It requires Flutter 3.44.1 stable, Dart 3.12.1, PowerShell 7+, and Windows x64.
- Preserve LF line endings for Dart files through `.gitattributes`; Windows Git `core.autocrlf` settings must not make formatter results differ between an existing checkout and a fresh worktree.
- The gate resolves the tracked Native Client lockfile offline and prepares Core formatter package metadata with `dart pub get --offline`. Core contract runners still consume the package configuration generated from the Native lockfile. It records individual command logs and machine-readable pass/fail/skip counts, and keeps Host/PostgreSQL, Android synchronization, installer execution, and human acceptance outside its scope. Unknown skips are failures.
- The Stage 001 disposable failure-propagation probe is already verified; rerun it only if the shared gate implementation changes or failure propagation itself needs revalidation. It uses a disposable detached worktree and must leave the active checkout untouched.
- Store reproducible evidence under `docs/evidence/stageNNN/<date>/` for its stage. Commit relevant test transcripts and result summaries as evidence; never commit generated builds, temporary databases, credentials, or secret material. Preserve failed-run transcripts when they explain a corrected issue; never include temporary database contents or disposable worktrees.
