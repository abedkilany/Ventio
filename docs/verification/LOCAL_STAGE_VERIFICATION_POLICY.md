# Local Stage Verification Policy

**Authority:** Project owner direction received 2026-11-28. This policy supersedes routine full-regression and Windows Release requirements in earlier stage instructions. It does not reduce any stage's acceptance criteria, security obligations or evidence requirements.

## Routine verification for each stage

For every local roadmap stage:

1. Execute all stage-specific automated acceptance tests.
2. Execute relevant regression tests for components and flows changed by the stage.
3. Run applicable Dart/Flutter formatting checks and static analysis.
4. Exercise real persistence, authorization, transaction, failure recovery and offline paths when required by that stage. Use disposable synthetic data and reopen on-disk SQLite databases for durability claims.
5. If an executable is needed, reuse an existing build only when it contains the tested source revision and is sufficient for the asserted behavior. Otherwise prefer a Windows Debug build. Use Release mode only when the acceptance criterion specifically requires Release behavior.
6. Record exact commands, exit codes, pass/fail/skip counts, evidence paths and any unverified criteria. A skipped test is never a pass. Preserve failures and resolve them without weakening assertions.

Do **not** routinely run the complete platform regression suite or rebuild Windows Release after every stage. The Stage 001 `Invoke-LocalWindowsVerification.ps1` command remains the reproducible comprehensive gate; it is not the default per-stage command.

## Comprehensive verification

Run the comprehensive platform regression suite, cross-capability integration checks, isolated offline startup and Windows Release build after all 99 authorized local capabilities are verified. Run them earlier only when a documented major architectural change genuinely affects broad integration or compatibility. Record why the broad run is needed and its exact scope in `Progress.html` before starting it. Avoid rebuilding if an existing artifact demonstrably satisfies the specific check.

At mission close, verify all applicable regression obligations, the standalone Windows Release build, deferred-scope boundaries, clean evidence and repository checkpoints. Comprehensive automated verification remains engineering evidence; it is not human acceptance or production-readiness approval.

## Stage records and dashboard

Keep the acceptance trace unchanged even when an existing implementation passes without code changes. Never count source inspection, compilation alone, mocks, page refreshes, allowed skips or manual owner actions as automated runtime passes. Update `tools/progress/progress-data.json` and regenerate the root `Progress.html` before meaningful long-running verification, after results or failures, and at stage closure. Dashboard browser-interaction items explicitly marked non-blocking remain outstanding without blocking unrelated platform work.
