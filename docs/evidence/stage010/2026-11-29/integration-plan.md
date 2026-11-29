# S010/S014 Windows Integration Plan

**Integration base:** 63ad0fbc5b07f3cbc0df65b598970988a8f52301
**Delivery commits:** S010 45562ec53aed143eb1a394f8662d1fd43c0d1e6a; S014 302b382d2bf56568e7a1cb84b061aee886ec977d
**Integration branch:** codex/integration-s010-s014
**Environment:** Windows x64, Flutter 3.44.1 stable, Dart 3.12.1; disposable local SQLite and attachment data only.

## Stable integration assertions

| ID | Assertion |
|---|---|
| S010-S014-INT-DB01 | Fresh database creation lands at SQLite schema 19 with both relationship identity storage and automatic-number counter storage. |
| S010-S014-INT-DB02 | Upgrade from v16 to v19 preserves existing local extensions, DocTypes, records, counters where present, attachment metadata and managed bytes; missing feature tables are created. |
| S010-S014-INT-DB03 | Upgrade from the independent S010 v17 layout migrates relationship identity without losing links, then adds S014 counters. |
| S010-S014-INT-DB04 | Upgrade from the independent S014 v17 layout preserves configured counters and adds final S010 relationship storage. |
| S010-S014-INT-DB05 | Upgrade from S010-only v18 preserves relationships and attachment references/bytes while adding numbering storage at v19. |
| S010-S014-INT-NUM01 | Preview with occupied values returns the same next value as allocation without consuming a counter; scope and reset-period boundaries remain isolated. |
| S010-S014-INT-NUM02 | Metadata update/import validates allocation history, rejects unsafe series/date/config changes, and never silently renumbers existing records. |
| S010-S014-INT-UI01 | An automated Windows standalone flow creates and authenticates a local owner, authors or loads a declarative DocType with relationships and numbering, previews without consumption, saves, and verifies allocated/displayed values after reopening local SQLite. |
| S010-S014-INT-REG01 | S003 transaction/recovery, S009 constraints/uniqueness, and S015 attachment cleanup/recovery regressions pass on the integrated schema. Preserve S015's later authorization recheck after S042. |
| S010-S014-INT-CORE01 | Core contracts, affected Native tests, formatter and analyzer pass with no unreported skips. |

## Verification boundary

Run S010/S014 acceptance tests, integrated migration tests, directly affected regressions, Core contracts, static analysis and formatting. Do not run the comprehensive platform gate or a routine Release build. Use a Windows Debug executable only if required for the automated standalone UI path and no suitable artifact exists. Record each exact command, exit code, pass/fail/skip count and evidence path in the final summary.
