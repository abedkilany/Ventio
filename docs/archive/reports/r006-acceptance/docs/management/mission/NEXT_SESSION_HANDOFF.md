# Next session handoff — 2026-12-01

## Authority and current checkpoint
Project Owner approved R006 acceptance, merge and dashboard update explicitly. ChatGPT is Project Lead. R001–R006 architectural refactoring is closed; PR #28 merged into main at 722d2e484b08aca3ca7190fe68d019d9038c5b28. Main after documentation/dashboard checkpoint: c247609dd029d188373ef69017de0ec9bf2dbcfb. Read current remote head before any new action. Tested product source: 745226d84695b4dc9bbb03956105fe91da975199 (worker/r006-d007-lockfix). Post-merge comparison confirms only documentation/policy/dashboard paths differ, no product/test changes. No new tests/build/workflows or Release after final gate. Preserve report branch separately.

## Accepted verification
B1 final actual local Windows: 654 passed, 0 failed, 2 allowed real Host/PostgreSQL skips, exit 0; Core 87, declarative contracts 31, Native 534, SQLite integration 1, Builder integration 1. Native formatter/analyzer and Core formatter passed. B2 and B3 retained earlier exact-source passing evidence. B4 real executable restore, owner identity/reauthentication, pending markers/queue, interrupted recovery, disk capacity and two-process lock denial passed. Lock denial exit 1, unchanged target/backup, holder survival, successful reacquisition. Owner supplied final evidence ZIP; final report records review and limitations. Do not repeat accepted verification. B4 temporary Flutter runtime adapter and shared-read hashing correction were not applied to tracked runbook/harness; keep these as tooling follow-up, not product acceptance failures. First restore process exit code unavailable; postchecks passed.

## Read before resuming
- main: AGENTS.md
- main: VENTIO_ROADMAP.md
- main: docs/verification/LOCAL_STAGE_VERIFICATION_POLICY.md
- main: docs/evidence/integration-mission/2026-12-01/r006-final-acceptance.md
- main: tools/progress/progress-data.json and Progress.html
- reports/r006-acceptance: docs/management/mission/LEAD_DIRECTIVES.md (D-013/D-014) and DECISION_LOG.md
- main: docs/management/WORKER_REPORTING_PROTOCOL.md

## Next task — not yet assigned
Resume approved roadmap in dependency order. First review earlier unresolved acceptance/prerequisite obligations; then plan S013 Calculations (currently BLOCKED because existing bounded multiply/sum ADR-012 contract does not satisfy full roadmap, including typed conditions, division/divide-by-zero, and rounding). Read exact roadmap requirements and existing code/test evidence before deciding scope or assigning worker. S020 Windows smoke passed; S019 prerequisite review and post-S045 permissions/reauthentication regression remain open, so do not prematurely close S020. Preserve all other open obligations. Dashboard reports 15 of 99 local capabilities verified (15.2%), 84 local remaining, 23 deferred; S000 separate. R006 acceptance alone does not increase capability count. No new worker has been assigned; previous worker released. 

## Operating rules
Use private GitHub connector for source and records, not public web. Keep reports on separate WRMP branch and Lead alone updates central dashboard. Owner prefers concise Lebanese Arabic, actionable PowerShell/worker instructions only when needed. Write tests alongside development, defer execution until authorized major batch, Linux-first portable targeted checks during authorized phase, Windows-specific checks on Windows, focused fixes only, no duplicate successful checks. No live data, credentials, Host/PostgreSQL deployment or intermediate Release; no automatic CI. Do not reset/force-push or change scope/acceptance to inflate progress. Owner gives human acceptance; Lead performs engineering review and integration. Start next conversation by reading this handoff, current main and official policies; do not reopen R006 or ask Owner to repeat prior results.
