# Stage 011 — Child Tables Acceptance

**Status:** `IMPLEMENTED_WINDOWS_PENDING`  
**Scope:** Standalone local SQLite only. S010/S014 remain centrally `AUTO-VERIFIED`; this delivery does not reopen either stage.  
**Acceptance source:** `VENTIO_ROADMAP.md`, Stage 011; preparation ledger `docs/coordination/STAGE011_CHILD_TABLES_PREPARATION.md` re-audited against the authorized S010/S014 integrated base.

## Stable assertions

| ID | Assertion | Result |
|---|---|---|
| S011-AC01 | Owned typed rows have stable per-parent/per-table IDs, stable order, typed validation and the existing 500-row bound; nested tables remain rejected by Core metadata. | PASS — local create assigns opaque IDs; update verifies IDs belong to that same parent/table, rejects duplicates and unknown IDs, and persists reordered IDs. Empty and 500-row cases pass; 501 is rejected. |
| S011-AC02 | Inline child grid supports add/edit/reorder/remove while retaining row widget identity and row values. | PASS — existing child-grid widget acceptance covers add/edit/reorder/remove and invalid-row feedback; persisted local IDs are covered by the stage SQLite test. |
| S011-AC03 | Parent and child mutations are atomic; invalid child input or stale revision leaves previous values intact. | PASS — invalid quantity update preserved title, child rows, and revision. Record payload and row identities are committed in the same existing SQLite record transaction. |
| S011-AC04 | Child rows cannot be transferred across parents or independently addressed; parent deletion follows the ownership policy. | PASS — client-supplied IDs on create and cross-parent update are rejected. Child values and IDs remain embedded in their parent aggregate; soft deletion makes the parent and its child rows unavailable together. |
| S011-AC05 | Existing local rows receive IDs during migration; values, identity and order survive database close/reopen; empty and bounded lists work. | PASS — v19→v20 on-disk upgrade backfilled two legacy rows and preserved the generated IDs on a second reopen; empty/500/501 cases passed. |
| S011-AC06 | Relevant child-row regressions, SQLite migration, analysis, formatting and repository checks pass; Windows checks are recorded separately. | PASS on Linux for the focused commands below. Windows runtime verification remains pending. |

## Implementation

- `packages/ventio_core/lib/src/metadata.dart` recognizes the reserved internal child-row identity key without treating it as a declared business field.
- `packages/ventio_native_client/lib/src/application_manager/local_extension_store.dart` assigns IDs on standalone local create, validates ownership on update, and adds SQLite v20 migration to backfill legacy standalone rows. The migration is transactional with the database upgrade and skips Host/pending records.
- `packages/ventio_native_client/lib/src/application_runtime/parts/dynamic_record_pages.part.dart` preserves persisted child IDs in form state and uses them as stable row widget keys.
- `packages/ventio_native_client/test/application_manager/stage011_child_tables_test.dart` covers IDs, reorder/edit/reopen, invalid-save rollback, cross-parent and caller-ID rejection, v19 backfill, empty/500/501 bounds and parent soft deletion.
- `packages/ventio_native_client/test/application_manager/s010_s014_schema_migration_test.dart` now validates the integrated database's v20 schema. This was run only because S011 advances the SQLite schema; S010/S014 feature suites were not reopened.

Parent deletion uses the existing soft-delete policy. Child rows are values owned by the parent record, not independently addressable records; they are retained inside the soft-deleted aggregate under the existing record-retention behavior.

## Focused verification results

Commands are shown relative to the repository root unless noted. All commands exited 0.

| Command | Result | Evidence |
|---|---|---|
| From `packages/ventio_native_client`: `flutter test test/application_manager/stage011_child_tables_test.dart --reporter expanded` | 6 passed, 0 failed, 0 skipped | `docs/evidence/stage011/2026-11-29/child-tables-acceptance.log` |
| From `packages/ventio_native_client`: `flutter test test/application_builder/extension_studio_test.dart --plain-name 'Typed child grid edits rows and queues the parent atomically' --reporter expanded` | 1 passed, 0 failed, 0 skipped | Command output recorded during execution; widget result summarized here. |
| From `packages/ventio_native_client`: `flutter test test/application_manager/extension_store_test.dart --plain-name 'Typed child rows validate references and survive SQLite restart' --reporter expanded` | 1 passed, 0 failed, 0 skipped | `docs/evidence/stage011/2026-11-29/child-store-regression.log` |
| From `packages/ventio_native_client`: `flutter test test/application_manager/s010_s014_schema_migration_test.dart --reporter expanded` | 5 passed, 0 failed, 0 skipped | Command output recorded during execution; v16/v17/v18→v20 cases passed. This is an affected schema-upgrade regression only. |
| From `packages/ventio_core`: `dart test/all_tests.dart` | 86 passed, 0 failed | Existing Core contract suite, run because Core metadata validation changed. |
| From `packages/ventio_native_client`: `flutter analyze --no-pub` | 0 issues found | `docs/evidence/stage011/2026-11-29/flutter-analyze-final.log` |
| From `packages/ventio_core`: `dart analyze` | 0 issues found | `docs/evidence/stage011/2026-11-29/core-analyze.log` |
| `dart format --output=none --set-exit-if-changed` on the five changed Dart files | 5 files, 0 changed | Exit 0. |
| `git diff --check` | clean | Exit 0. |

The focused stage tests use disposable temporary on-disk SQLite databases and reopen them. No production data was used. Flutter 3.44.1 and Dart 3.12.1 were used.

## Windows verification pending

Linux cannot execute the Windows-native runtime gate. Keep S011 at `IMPLEMENTED_WINDOWS_PENDING` until the following are run on Windows x64 with Flutter 3.44.1/Dart 3.12.1:

```powershell
Push-Location packages/ventio_native_client
flutter test test/application_manager/stage011_child_tables_test.dart --reporter expanded
flutter test test/application_builder/extension_studio_test.dart --plain-name 'Typed child grid edits rows and queues the parent atomically' --reporter expanded
flutter test test/application_manager/extension_store_test.dart --plain-name 'Typed child rows validate references and survive SQLite restart' --reporter expanded
flutter test test/application_manager/s010_s014_schema_migration_test.dart --reporter expanded
flutter analyze --no-pub
Pop-Location
Push-Location packages/ventio_core
dart test/all_tests.dart
dart analyze
Pop-Location
dart format --output=none --set-exit-if-changed packages/ventio_core/lib/src/metadata.dart packages/ventio_native_client/lib/src/application_manager/local_extension_store.dart packages/ventio_native_client/lib/src/application_runtime/parts/dynamic_record_pages.part.dart packages/ventio_native_client/test/application_manager/stage011_child_tables_test.dart packages/ventio_native_client/test/application_manager/s010_s014_schema_migration_test.dart
git diff --check
```

Windows verification issue: [abedkilany/Ventio#2](https://github.com/abedkilany/Ventio/issues/2). It includes the S011 ID, source/test paths, this exact command set, expected assertions and implementation commit `ad6ffc6`. Do not interpret this pending check as an implementation failure.

## Limitations and later obligations

- IDs are reserved internal metadata in the embedded child row map, rather than a separate relational table; `FieldDefinition` explicitly excludes them from declarative field validation and the local store owns assignment/authorization.
- The persisted ID is only trustworthy when the local store validates it against the exact parent and table during update. Other trust boundaries must not treat the JSON key alone as authorization.
- S013 must retain child IDs when recomputing row calculations. S016/S017 must retain or deterministically remap IDs through schema/data migrations. S020/S028/S029 backup, restore, update and rollback must preserve child IDs with the owning parent. S042 must later verify child access filtering. These are cross-stage obligations, not claimed complete here.


## Integrated Windows evidence and central decision — 2026-11-30

See [merged acceptance reconciliation](../evidence/integration-mission/2026-11-30/main-merge-and-acceptance-review.md). The integrated Windows suite on the exact merged tree passed. Earlier Windows-pending text is historical. Central S011 automated acceptance is approved: six child-table tests, named child grid and store cases, six schema migration cases, and corrected row-identity regression evidence. Historical command-specific documentation is retained.
