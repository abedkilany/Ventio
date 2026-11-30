# Local Stage Verification Policy

**Authority:** Project owner direction received 2026-11-28, revised 2026-11-29 to authorize work packages and periodic comprehensive milestones. This policy supersedes routine full-regression and Windows Release requirements in earlier stage instructions. It does not reduce any stage's acceptance criteria, security obligations or evidence requirements.

## Routine verification for each stage

For every local roadmap stage:

1. Execute all stage-specific automated acceptance tests.
2. Execute relevant regression tests for components and flows changed by the stage.
3. Run applicable Dart/Flutter formatting checks and static analysis.
4. Exercise real persistence, authorization, transaction, failure recovery and offline paths when required by that stage. Use disposable synthetic data and reopen on-disk SQLite databases for durability claims.
5. If an executable is needed, reuse an existing build only when it contains the tested source revision and is sufficient for the asserted behavior. Otherwise prefer a Windows Debug build. Use Release mode only when the acceptance criterion specifically requires Release behavior.
6. Record exact commands, exit codes, pass/fail/skip counts, evidence paths and any unverified criteria. A skipped test is never a pass. Preserve failures and resolve them without weakening assertions.

Do **not** routinely run the complete platform regression suite or rebuild Windows Release after every stage. The Stage 001 `Invoke-LocalWindowsVerification.ps1` command remains the reproducible comprehensive gate; it is not the default per-stage command.

## Work-package integration

- Assign dependency-consistent packages, normally 3–5 stages when eligible; smaller packages are allowed. One stage at a time per worker; a passing focused gate and pushed checkpoint permits the next assigned stage on that branch. External prerequisites must have approved integrated evidence.
- Each worker keeps stage-specific evidence on its own branch. The project lead owns central progress, reviews and acceptance. Worker results do not by themselves count toward AUTO-VERIFIED.
- Integrate packages promptly, earlier if a shared migration, security contract or cross-worker dependency requires it. The office Windows integration worker runs combined focused acceptance and affected regressions, migration/reopen/rollback and other mandatory Windows-specific checks. Do not repeat unaffected tests simply because another stage has completed. Do not defer merges until twenty stages accumulate.
- No reduction of mandatory tests: any failing or unexecuted required assertion stays open. Preserve existing tests and evidence. The current S010/S014 integration retains all previously specified targeted gates.

## Comprehensive verification

Run the comprehensive platform regression suite, cross-capability integration checks, isolated offline startup and Windows Release gate at major milestones of 20, 40, 60, 80 and final 99 integrated local capabilities (S000 and deferred capabilities excluded). Use the existing comprehensive Windows script and add applicable cross-capability obligations. Run additional comprehensive gates earlier only when a documented major architectural, security or data-integrity change genuinely affects broad integration or compatibility. Record why the broad run is needed and its exact scope in `Progress.html` before starting it. Avoid rebuilding if an existing artifact demonstrably satisfies the specific check.

At mission close, verify all applicable regression obligations, the standalone Windows Release build, deferred-scope boundaries, clean evidence and repository checkpoints. Comprehensive automated verification remains engineering evidence; it is not human acceptance or production-readiness approval.

## Stage records and dashboard

Keep the acceptance trace unchanged even when an existing implementation passes without code changes. Never count source inspection, compilation alone, mocks, page refreshes, allowed skips or manual owner actions as automated runtime passes. The project lead updates `tools/progress/progress-data.json` and regenerates the root `Progress.html` before meaningful long-running verification, after results or failures, and at stage closure; isolated workers report evidence without modifying central progress files. Dashboard browser-interaction items explicitly marked non-blocking remain outstanding without blocking unrelated platform work.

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
