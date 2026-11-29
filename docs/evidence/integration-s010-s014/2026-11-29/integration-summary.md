# S010 + S014 Integration Verification

Date: 2026-11-29 (Asia/Beirut)

## Git integration

- Base: `734fb7ab55e9f8aa6120d1e6833172d9c03cb5eb`
- S010 delivery: `45562ec53aed143eb1a394f8662d1fd43c0d1e6a`
- S014 delivery: `302b382d2bf56568e7a1cb84b061aee886ec977d`
- Integration branch: `codex/integration-s010-s014`
- The new worktree resolved to `C:/Users/User/Desktop/Ventio-Integration-S010-S014`; it was clean at creation and has no `core.worktree` override.
- Both deliveries were merged with merge commits. The only content conflict was in `local_extension_store.dart`; both relationship and numbering parts are retained. `doctype_builder.part.dart` and `dynamic_record_pages.part.dart` auto-merged without markers.

## Changes

- Coordinated the SQLite schema at version 19. Fresh creation creates both tables. Upgrade handling checks actual table presence, upgrades relationship-link identity where needed, and creates missing numbering storage idempotently.
- Added lineage tests for existing version 16, S010-only version 17, S014-only version 17, S010-only version 18, and reopening version 19. Existing records survive the tested downgrade/reopen matrix.
- Preview and allocation now share candidate selection, so both skip occupied display values without preview advancing the counter.
- Rejected `LOCAL-` as an official numbering prefix to keep reserved provisional values from bypassing legacy collision checks.
- Added a signed-in standalone `DynamicRecordFormPage` test that verifies preview and saved assignment through the authenticated local UI path.
- Updated schema-version expectations from 18/17 to 19.

## Verification

| Command / suite | Result |
| --- | --- |
| S010 relationships | 18 passed, exit 0 |
| Integrated migration matrix | 1 test passed; all five version lineages reached schema 19 with both feature tables; exit 0 |
| S014 acceptance suite | 15 passed, 1 failed: `S014-AC03` timed out after 30 seconds amid repeated SQLite LOCKED warnings; exit 1 |
| S014 occupied-number preview + allocation | 1 passed; exit 0 |
| Authenticated standalone number preview + assignment | 1 passed; exit 0 |
| S003 transaction safety | 5 passed; exit 0 |
| S009 constraints | 7 passed; exit 0 |
| S015 attachment store | 16 passed; exit 0 |
| S015 record attachment service | 6 passed; exit 0 |
| Builder numbering UI tests | 2 passed; exit 0 |
| Core contract runner | 86 passed, 0 failed; exit 0 |
| Core analyze | no issues; exit 0 |
| Native analyze | no issues; exit 0 |
| Dart formatter check on changed source/test files | unchanged; exit 0 |
| `git diff --cached --check` on changed source/test files | clean; exit 0 |

The standalone Builder baseline was reproduced independently on Windows: `pumpAndSettle timed out` in `_openWorkspaceSection` at `extension_studio_test.dart:279`, called by the standalone Builder test at line 5721. This is recorded separately from the authenticated numbering UI test, which passed.

The full staged whitespace check returns exit 2 only because three imported S014 raw worker transcripts contain trailing spaces. They are retained byte-for-byte as delivery evidence; the source/test whitespace check passes.

Raw integration logs and exit codes are in this directory. The S014 run log records the concurrency failure. Existing worker evidence remains under `docs/evidence/stage010/` and `docs/evidence/stage014/`.

## Delivery state

Stages S010 and S014 remain subject to project-lead review. The S014 concurrency failure is unresolved, so this integration is not marked AUTO-VERIFIED. No roadmap, central dashboard, `main`, or central integration branch was changed.
