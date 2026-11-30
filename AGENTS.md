# Repository instructions for Codex

## Product and scope

- Treat `VENTIO_ROADMAP.md` as the official capability specification and `docs/STANDALONE_ARCHITECTURE.md` as the current native standalone architecture.
- The owner authorized all 99 local capabilities in the roadmap's corrected order in the 2026-11-28 autonomous mission. Continue without per-stage approval within a lead-assigned work package, subject to prerequisite and focused gate success. Keep all 23 deferred capabilities out of implementation scope.
- Preserve the native Windows Flutter application, SQLite as authoritative local storage, English product content, and historical Host/Client/PostgreSQL/synchronization source. Do not modify production data, installations, services or network/OS settings.
- Preserve all original capability IDs, classifications, dependencies and approved execution order. Never weaken acceptance criteria or count skipped, mocked-only or unexecuted tests as successful.
- Codex performs engineering verification. Do not request or claim manual usability checks or owner acceptance during development.

## Mandatory Development Control Center

- Root `Progress.html` is the official owner-facing dashboard. Its structured source is `tools/progress/progress-data.json`; maintain the Arabic RTL interface and fully offline direct-file behavior.
- The project lead updates the central progress record for the active task; isolated workers record stage-level activity in their own evidence and report it to the lead. Regenerate `Progress.html` whenever a meaningful task changes state, before lengthy operations, after receiving their results, after failures/recovery, and at stage closure:

  ```powershell
  python .\tools\progress\build_dashboard.py
  ```

- Record current-stage acceptance criteria and actual status, active task, completed and remaining work, exact commands and exits, pass/fail/skip counts, evidence paths, current/resolved blockers, activity, last update time, next action, and local/remote Git checkpoint identities.
- Use real ISO 8601 timestamps with offset. Use `null` when an event time, count, hash or evidence path is unknown. Never fabricate activity, tests or progress. Page auto-refresh is only a reload of saved data.
- Keep Stage 000 separate from the 99-local and 23-deferred stage counts. Calculate progress only from stages whose mandatory checks have passing evidence.
- Preserve historical records. A later change that invalidates an acceptance check reopens the affected stage and updates its evidence.

## Stage workflow

- Execute one stage at a time within the project lead's assigned work package, in dependency order. Read its full specification and prerequisites, inventory existing implementation, baseline and tests, and define measurable stable assertion IDs before implementation.
- Implement only missing local behavior, then integrate and run meaningful automated tests with disposable local data. Check normal, invalid, boundary, persistence, authorization and recovery paths as applicable.
- Record exact reproducible commands, exit codes, counts and evidence. A documentation assertion, compile, mock, source inspection, dashboard refresh or old build output does not prove runtime behavior.
- Create and push each stage-specific checkpoint on the assigned worker branch after its focused gate passes. A worker's passing checkpoint is a delivery, not central AUTO-VERIFIED status; the lead closes the stage only after integrated evidence. Preserve branch protection and security controls; never force-push or bypass required review/checks. Keep exact local and remote commit identities in the progress data.
- Keep the Windows standalone app buildable. Generated Flutter build state, temporary databases, local credentials and secret material must not enter commits.

## Owner-approved work-package policy (2026-11-29)

- ChatGPT is project lead and owns the central progress files, dependency scheduling, reviews and closure. Cloud workers receive explicitly bounded work packages, normally 3–5 stages when prerequisites allow; fewer stages are valid. Each works on its own branch. The office Codex Local worker performs coordinated integration and Windows gates in isolated worktrees.
- A worker may continue within its assigned package after the prior stage's mandatory focused tests, affected regressions, formatter and analyzer pass, with its checkpoint pushed. Prerequisites outside that package must already have approved integrated evidence. Do not start unassigned work, skip dependencies or wait unnecessarily for per-stage owner approval within an authorized package.
- Integrate at package boundaries (normally 3–5 stages), earlier for shared schemas, migrations, security contracts, overlapping changes or a prerequisite needed by another worker. Do not accumulate 20 unmerged stages. Review changes and run only affected cross-package acceptance/regression checks at routine integration.
- Workers maintain their own stage evidence, not the central dashboard or integration/main branches. The lead updates the central dashboard at meaningful delivery, blocker, integration and verification events. A local worker must not overwrite an active checkout or discard user changes. No force-push.
- Keep mandatory stage acceptance and security coverage intact. Do not rerun unaffected suites routinely, duplicate the same suite for both workers at the same integrated revision, or build Release for every stage. Record every mandatory check and unresolved obligation. Windows-specific runtime assertions must be exercised on Windows before central closure.
- Comprehensive integrated Windows milestones: 20, 40, 60, 80 and final 99 local stages (excluding S000 and deferred stages). These are major checkpoints, not permission to postpone routine integration. Use the existing comprehensive gate including Release at those major checkpoints, and earlier only when justified. Final human acceptance remains owner-only.
- Current exception: complete the already assigned S010/S014 integration and its targeted migration/numbering/relationship/attachment gates before releasing S011/S013 and S012 packages. Do not drop outstanding correction findings under this policy.

## Stage 001 local Windows test gate

- Follow `docs/verification/LOCAL_STAGE_VERIFICATION_POLICY.md` for verification frequency. The Stage 001 command below is a comprehensive local regression and Windows Release gate; it is not the routine test command for every stage. Run comprehensive Windows milestone gates at 20, 40, 60, 80 and 99 integrated local capabilities, or earlier when a documented major architectural/security/data-integrity change genuinely requires it.
- For each stage, run its acceptance tests, relevant regressions for affected components, formatter and static analysis. Build Windows Debug only when executable behavior is needed and the existing artifact is insufficient; do not rebuild when a suitable build already verifies the change. Never reduce acceptance or security coverage to save time.
- Use `pwsh -NoLogo -NoProfile -File .\tools\verification\Invoke-LocalWindowsVerification.ps1` from the repository root when a comprehensive gate is warranted. It covers local Core, Flutter, SQLite integration, and Windows Release packaging. It requires Flutter 3.44.1 stable, Dart 3.12.1, PowerShell 7+, and Windows x64.
- Preserve LF line endings for Dart files through `.gitattributes`; Windows Git `core.autocrlf` settings must not make formatter results differ between an existing checkout and a fresh worktree.
- The gate resolves the tracked Native Client lockfile offline and prepares Core formatter package metadata with `dart pub get --offline`. Core contract runners still consume the package configuration generated from the Native lockfile. It records individual command logs and machine-readable pass/fail/skip counts, and keeps Host/PostgreSQL, Android synchronization, installer execution, and human acceptance outside its scope. Unknown skips are failures.
- The Stage 001 disposable failure-propagation probe is already verified; rerun it only if the shared gate implementation changes or failure propagation itself needs revalidation. It uses a disposable detached worktree and must leave the active checkout untouched.
- Store reproducible evidence under `docs/evidence/stageNNN/<date>/` for its stage. Commit relevant test transcripts and result summaries as evidence; never commit generated builds, temporary databases, credentials, or secret material. Preserve failed-run transcripts when they explain a corrected issue; never include temporary database contents or disposable worktrees.

## Owner-approved testing policy (2026-11-30)

This policy supersedes all conflicting earlier verification
and Release build instructions.

- After each development task, run new acceptance tests and
  existing tests directly affected by the changes.
- Do not routinely repeat successful, unaffected tests.
- When a test fails, diagnose the cause, implement the necessary
  correction, and rerun the individual failing test first.
- Independent test suites must continue despite failures in
  other suites. Prerequisite failures may block dependent tests.
- Never weaken assertions, hide failures, or count unexecuted
  tests as passing.
- GitHub Actions must support targeted test execution by
  individual test name, file, directory, or test suite.
- Display test progress, results, and failure details live.
  Preserve complete logs and machine-readable evidence.
- Run comprehensive integrated regression tests at milestones
  20, 40, 60, 80 and 99 verified local capabilities, and earlier
  only when significant cross-cutting risks justify them.
- Use Windows Debug builds only when runtime verification
  requires them.
- Windows Release builds and Release payload verification
  are deferred until implementation of the complete approved
  99-capability local application is finished.
- Do not automatically build Release during development,
  routine integration, or intermediate milestones.
- Record deferred Release verification as outstanding,
  never as passed.
- Preserve all mandatory acceptance, security, and data
  integrity requirements.

## Owner directive — manual-only verification (2026-11-30)

This latest directive overrides all earlier verification execution schedules.

- Do not start automated or manual tests, regression suites, verification builds, or milestone gates without an explicit new instruction from the project owner.
- Allow already-running GitHub Actions jobs to finish; do not cancel or rerun them.
- GitHub verification workflows must not trigger on pushes, pull requests, merges, schedules, or completion of other workflows. Retain explicit `workflow_dispatch` entry points and reusable `workflow_call` helpers for owner-authorized manual execution only.
- Do not treat unexecuted verification as passing. Preserve existing tests, evidence, acceptance criteria, and unresolved obligations. Do not change branch protection or bypass required reviews or checks.
