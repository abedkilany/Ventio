# S036 integration merge and acceptance reconciliation — 2026-11-30

## Immutable engineering evidence

- PR [#25](https://github.com/abedkilany/Ventio/pull/25) merged to main at `1d54f462ef7a7bdc76cf3b8ddfa36b4698d21eed`. PR head `c8658a75654a79a80c3490acb4c9c04263bff3e9`.
- Main's two prior commits introduced the manual Windows workflow; both sides had the identical workflow blob. No merge conflict. GitHub reports 156 PR commits and 681 changed files.
- Native CI [run 46435753358](https://github.com/abedkilany/Ventio/actions/runs/46435753358), job 141907265140, artifact [15387801602](https://github.com/abedkilany/Ventio/actions/runs/46435753358/artifacts/15387801602). Downloaded ZIP and inspected summary.json and per-test JSON events, not just the green check.
- Actual PR checkout was synthetic merge `85d426945297cf3a47273d9c6ed04e315553911b`. Its Git tree SHA and the final main merge tree are IDENTICAL: `f3029a33b6ba1afb2048877e11b8eeaa51d83aec`. All tested file contents therefore match the merged checkpoint.
- Native command: flutter test --no-pub --reporter=json test, exit 0, 522 passed / 0 failed / 2 allowed skips. Windows SQLite integration: 1/0/0, exit 0. Windows Builder integration: 1/0/0, exit 0. Total 524/0/2, no unexpected skip. The two skips require real Host integration and enabled disposable PostgreSQL, not standalone acceptance. Do not count skips as passes.
- Pinned dependency resolution, contract validation, localization gate and tests, Native formatter and analyzer, Windows Debug and Android Debug builds passed. Core run [46435753246](https://github.com/abedkilany/Ventio/actions/runs/46435753246) passed Core format, analyzer, unit harness and contract checks. Ten of ten PR workflow checks succeeded; historical Host investigation and Release packaging are policy-deferred gates, not executed acceptance suites.
- Earlier Windows Core evidence: docs/evidence/stage001/2026-11-29/run-20261129T212755980Z/summary.json records 87 Core + 31 Wave2 contracts passing and Core format passing. Historical run as a whole failed; do not treat it as green. Current Core CI independently passed. No repeated execution of unaffected tests is claimed.
- S027's six earlier runner failures (run 46423105690) are reconciled by the same six tests passing in this integrated run. The runner inherited a Windows short TEMP path RUNNER~1; isolated TEMP/TMP fixed the environment without changing application path security. Historical failures are retained.
- Windows/Android Release builds and Release payload verification were not executed; deferred until the complete 99-capability local application. Post-merge push checks were initiated; their outcome is separate from this pre-merge evidence.

## Stage-specific Windows evidence

Counts below are selected, overlapping cases from the same 522-case passing Native unit/widget suite. Do not add them together or claim that each listed original filtered command was rerun independently. The current suite includes the expanded regressions. Native analysis and format checks were executed on the tested tree. The exact historical git diff --check commands for #2–#6 were not independently executed on a local checkout in this review; earlier stage evidence records them. The review checked relevant PR code additions for trailing whitespace and inspected complete current large source files when GitHub omitted patches. This is a targeted source audit, not a line-by-line review of all 681 files.

| Stage | Windows issue | Direct passing test evidence | Central disposition |
|---|---|---|---|
| S011 Child tables | #2 | 6 child-table + 1 typed child-grid + 1 child-store + 6 schema migration = 14 passing cases; 0 failed, 0 skipped | AUTO-VERIFIED: direct criteria and correction regressions reviewed. |
| S012 Hierarchical data | #3 | 8 hierarchy cases, including package round-trip, concurrency and scope/depth; 0 failed, 0 skipped | AUTO-VERIFIED: direct criteria and correction regressions reviewed. |
| S013 Calculations | #4 | 4 calculation + 6 child-table + 1 child-store + 1 Builder = 12 passing cases for the existing bounded contract; 0 failed, 0 skipped | Roadmap S013 is broader than the October Wave 1 ADR-012: current metadata accepts only multiply/sum, rejects inexact precision instead of defining rounding, and has no typed conditional calculation or division/divide-by-zero acceptance. Implement the approved roadmap scope and targeted tests; no scope reduction. |
| S016 Schema changes | #5 | 7 named store/Builder cases; 0 failed, 0 skipped | Direct acceptance tests passed; closure depends on S013 and final review of preview/save validation parity. |
| S017 Data migrations | #6 | 5 named store + 6 migration + 1 v19 child identity = 12 passing cases; 0 failed, 0 skipped | Direct acceptance tests passed, including migration history; closure depends on S016 and review of all package lifecycle migration paths. |
| S019 Backup | #12 | 3 backup + 16 attachment store + 6 attachment service = 25 passing cases; 0 failed, 0 skipped | Direct backup and attachment cases passed; closure requires upstream S017/S025 acceptance. |
| S020 Restore | #13 | 7 restore cases, including manifest/recovery/credential gate; 0 failed, 0 skipped | Automated restore cases passed. Issue #13 still explicitly requires Windows executable startup restore, GetDiskFreeSpaceEx and a separate live-process lock conflict on disposable workspaces. |
| S021 Application creation | #7 | 3 creation + 1 cold standalone startup = 4 passing cases; 0 failed, 0 skipped | Direct application creation and no-network tests passed; prerequisite S017 closure remains. |
| S022 Application versions | #8 | 5 version + 1 history UI + 1 fresh v25 schema = 7 passing cases; 0 failed, 0 skipped | Direct version and history cases passed; fresh-schema assertion now targets integrated v25 rather than historical v22; prerequisite S021 closure remains. |
| S023 Extension dependencies | #9 | 3 dependency + 2 preview + 2 named store + 1 version UI = 8 passing cases; 0 failed, 0 skipped | Direct dependency/preview tests passed; broader lifecycle and dependent removal review remains, plus prerequisite S022. |
| S024 Version compatibility | #10 | 3 compatibility + 2 package preview = 5 passing cases; 0 failed, 0 skipped | Direct compatibility tests passed; prerequisite S023 closure remains. |
| S025 Application installation | #11 | 5 install + 1 install UI + 2 dependency/compatibility preview = 8 passing cases; 0 failed, 0 skipped | Direct install and package review tests passed; prerequisite S017/S023/S024 closure remains. |
| S026 Application preview | #14 | 1 preview widget case; 0 failed, 0 skipped | Direct preview widget case passed. Roadmap also asks for crash cleanup and full side-effect isolation evidence; review this trace before final closure. |
| S027 Sandbox | #15 | 6 sandbox cases including Windows exclusive file lock and UI isolation; 0 failed, 0 skipped | All six Windows sandbox tests passed, including real lock. Prerequisite S020 restore closure and cross-capability install/update isolation review remain. |
| S028 Application updates | #16 | 4 update cases; 0 failed, 0 skipped | Direct update and recovery tests passed; prerequisite S017/S019/S020/S027 closure remains. |
| S029 Update rollback | #17 | 5 rollback cases; 0 failed, 0 skipped | Direct rollback tests passed; prerequisite S020/S028 closure remains. |
| S030 Data protection on removal | #18 | 5 removal/purge + 7 restore = 12 passing cases; 0 failed, 0 skipped | Direct archive/purge and restore tests passed; prerequisite S029 closure remains. |
| S031 Application removal | #19 | 2 removal + 1 named pending-command UI + 1 v21 upgrade + 7 restore = 11 passing cases; 0 failed, 0 skipped | Direct removal/reinstall, migration, restore and pending-command checks passed; prerequisite S030 closure and service/persistence boundary review remain. |
| S032 Customization import/export | #20 | 3 customization cases; 0 failed, 0 skipped | Direct overlay package tests passed; prerequisite S025 closure remains. |
| S033 Application extension/inheritance | #21 | 4 inheritance + 3 customization + 2 removal + 1 v21 upgrade + 7 restore + 1 pending-command UI = 18 passing cases; 0 failed, 0 skipped | Direct overlay, rebase, security and related regression tests passed; prerequisite S028/S032 closure and final overlay review remain. |
| S035 Application templates | #22 | 4 template cases; 0 failed, 0 skipped | Direct template tests passed; prerequisite S025/S032 and template-selector acceptance trace remain. |
| S036 Application cloning | #23 | 4 clone cases; 0 failed, 0 skipped | Direct clone tests passed; prerequisite S035/S032 and clone UI acceptance trace remain. |

## Review decisions

S011 and S012 substantive acceptance is approved: the correction ledger A1/A2 establishes the row-identity and hierarchy serialization repairs, the integrated Windows suite executes all current related tests, and earlier stage evidence plus current formatting and targeted source review support repository hygiene. Retain the older individual Windows command tracking issues #2–#6 for their exact outstanding command documentation where applicable; no unexecuted command is represented as executed. The previously approved 13 local stages are retained. New central count: 15/99, plus S000.

S013 is not closed. The current source in packages/ventio_core/lib/src/metadata.dart accepts only multiply and sum; the accepted 2026-10-28 ADR-012 describes Wave 1 F02, not an amendment to the 2026-11-28 local roadmap. The roadmap explicitly calls for typed arithmetic/conditional expressions, explicit rounding and divide-by-zero tests. Do not redefine this requirement to match the narrower passing tests. Complete it or obtain an explicit owner-approved scope decision.

S020 is not closed. The actual executable restore smoke and independent process-lock assertion in issue #13 are distinct from the seven passing automated service/widget tests. Use only disposable data and a Debug executable if needed. No production state is authorized.

Later stages are integrated and have passing direct Windows tests, but their central acceptance depends on the outstanding prerequisite/criterion reviews recorded above. Do not mark 35/99 merely from an aggregate green CI result. S034 remains scheduled after S045. Resume at S037 only after the prerequisite gaps and outstanding acceptance trace are resolved or the owner explicitly approves a dependency-safe revised plan. The 20-capability milestone has not yet been reached in central approval; retain this exact integrated regression evidence for the milestone, rerunning only affected suites in accordance with the owner policy.

## Evidence retention

The original artifact remains on GitHub and its summary and per-test logs were inspected. Preserve it before retention expires. This report provides permanent summarized evidence without adding credentials, databases, build binaries, or production data. The individual acceptance reports' earlier Windows-pending statements are historical; this report supersedes them for the direct automated Windows cases only.
